import CleanKit
import Foundation
import Testing

@testable import BrewKit

/// A stand-in `brew`: logs its argv and environment, then acts out success, a download failure,
/// an untrusted tap, or a hang, depending on the cask token.
let fakeBrewScript = #"""
    #!/bin/sh
    root="$(cd "$(dirname "$0")/.." && pwd)"
    for a in "$@"; do printf '%s\n' "$a" >> "$root/argv.log"; done
    printf -- '--\n' >> "$root/argv.log"
    [ -f "$root/env.txt" ] || env > "$root/env.txt"
    case "$3" in
      good)
        if [ "$1" = fetch ]; then echo "==> Downloading https://example.org/good.dmg"; exit 0; fi
        printf '\033[34m==>\033[0m Installing Cask good\n'
        echo "good was successfully installed!" >&2
        exit 0 ;;
      drawn)
        # As Homebrew's download queue draws on a terminal: frames redrawn in place after a carriage return.
        if [ "$1" = fetch ]; then
          [ -t 1 ] || { echo "not a terminal"; exit 0; }
          printf '==> Fetching downloads for: drawn\n'
          printf '\033[?25l\033[?7l'
          printf '\033[?2026h\r⠋ Cask drawn (1.0)   Preparing\033[K\033[?2026l'
          printf '\033[?2026h\r⠙ Cask drawn (1.0)   ####        Downloading  42.1MB/100.0MB\033[K\033[?2026l'
          printf '\033[?2026h\r⠚ Cask drawn (1.0)   ####        Downloading  42.4MB/100.0MB\033[K\033[?2026l'
          printf '\033[?2026h\r⠞ Cask drawn (1.0)   ##########  Downloading 100.0MB/100.0MB\033[K\033[?2026l'
          printf '\r✔︎ Cask drawn (1.0)   Downloaded 100.0MB/100.0MB\033[K\n'
          printf '\033[?25h\033[?7h'
          exit 0
        fi
        [ -t 1 ] && echo "install on a terminal"
        echo "==> Installing Cask drawn"
        echo "drawn was successfully installed!"
        exit 0 ;;
      broken)
        echo "==> Downloading https://example.org/broken.dmg"
        echo "Error: Download failed on Cask 'broken' with message: 404" >&2
        exit 1 ;;
      acme/tools/widget)
        echo "Error: Refusing to load cask acme/tools/widget from untrusted tap acme/tools." >&2
        echo "Run \`brew trust --cask acme/tools/widget\` or \`brew trust acme/tools\` to trust it." >&2
        exit 1 ;;
      held)
        [ "$1" = fetch ] && exit 0
        echo "==> Moving App"
        while [ ! -f "$root/release" ]; do sleep 0.05; done
        echo "held was successfully installed!"
        touch "$root/held-done"
        exit 0 ;;
      slow)
        echo "==> Downloading slowly"
        exec sleep 30 ;;
      spawner)
        sleep 300 &
        echo $! > "$root/child.pid"
        echo "==> Downloading with a child"
        wait ;;
    esac
    exit 3
    """#

struct FakeBrew {
    let root: URL
    var brew: URL { root.appendingPathComponent("bin/brew") }

    init() throws {
        root = try tempDir()
        try FileManager.default.createDirectory(at: root.appendingPathComponent("bin"), withIntermediateDirectories: true)
        try Data(fakeBrewScript.utf8).write(to: brew)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: brew.path)
    }

    func installer(allowTaps: Bool = false) -> HomebrewInstaller {
        HomebrewInstaller(
            homebrew: Homebrew(brew: brew),
            cache: APICache(dir: root.appendingPathComponent("api"), fetcher: FakeFetcher([])),
            groupsFile: nil,
            baseEnvironment: [
                "HOME": root.path, "PATH": "/somewhere/else", "SECRET_TOKEN": "x", "HOMEBREW_CASK_OPTS": "--appdir=/tmp/apps",
            ],
            askpassDir: root.appendingPathComponent("support"),
            allowTaps: allowTaps)
    }

    /// Each call's argv, in order.
    func calls() throws -> [[String]] {
        let text = try String(contentsOf: root.appendingPathComponent("argv.log"), encoding: .utf8)
        return text.components(separatedBy: "--\n").dropLast().map { $0.split(separator: "\n").map(String.init) }
    }

    func environment() throws -> [String: String] {
        let text = try String(contentsOf: root.appendingPathComponent("env.txt"), encoding: .utf8)
        var env: [String: String] = [:]
        for line in text.split(separator: "\n") {
            guard let eq = line.firstIndex(of: "=") else { continue }
            env[String(line[..<eq])] = String(line[line.index(after: eq)...])
        }
        return env
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }
}

final class EventLog: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [InstallEvent] = []
    func add(_ e: InstallEvent) { lock.withLock { list.append(e) } }
    var events: [InstallEvent] { lock.withLock { list } }
    func output(_ token: String) -> [String] {
        events.compactMap { if case .output(token, let line) = $0 { line } else { nil } }
    }
    func finished(_ token: String) -> (ok: Bool, message: String?)? {
        for e in events { if case .finished(token, let ok, let message) = e { return (ok, message) } }
        return nil
    }
}

/// Waits until `condition` holds, polling, and fails the test if it never does: a regression fails, it does not hang.
func eventually(within seconds: Double = 30, _ condition: () -> Bool) async throws {
    let until = Date().addingTimeInterval(seconds)
    while !condition(), Date() < until { try await Task.sleep(for: .milliseconds(10)) }
    try #require(condition(), "waited \(seconds) s")
}

@Suite struct InstallTests {
    @Test func theDownloadIsReadOnATerminalAndItsDrawnLinesBecomeProgress() async throws {
        let fake = try FakeBrew()
        defer { fake.cleanUp() }
        let log = EventLog()
        try await fake.installer().install(["drawn"]) { log.add($0) }
        let progress = log.events.compactMap { if case .progress("drawn", let f) = $0 { f } else { nil } }
        #expect(progress == [0.421, 1.0], "once per whole percent")
        // Only news reaches the log: no redrawn frames, no escapes. The install itself runs on a pipe as before.
        #expect(
            log.output("drawn") == ["==> Fetching downloads for: drawn", "==> Installing Cask drawn", "drawn was successfully installed!"])
        #expect(log.finished("drawn")?.ok == true)
    }

    @Test func brewsDrawnDownloadLineSaysHowFarItIs() {
        #expect(BrewProgress.fraction("⠙ Cask obsidian (1.8.10)   ####   Downloading  42.1MB/ 98.3MB")! - 0.4283 < 0.001)
        #expect(BrewProgress.fraction("⠙ Bottle foo (1.0)   Downloading 512.0KB/  2.0MB") == 0.256)
        // No total yet, or past the download: no number to show.
        #expect(BrewProgress.fraction("⠙ Cask obsidian (1.8.10)   Downloading  3.2MB/-------") == nil)
        #expect(BrewProgress.fraction("✔︎ Cask obsidian (1.8.10)   Downloaded  98.3MB/ 98.3MB") == nil)
        #expect(BrewProgress.isFrame("⠋ Cask obsidian (1.8.10)") && BrewProgress.isFrame("✔︎ Cask obsidian   Verified  98.3MB/ 98.3MB"))
        #expect(!BrewProgress.isFrame("==> Installing Cask obsidian") && !BrewProgress.isFrame("Error: Download failed"))
    }

    @Test func installsOneAtATimeWithArgvEnvAndEvents() async throws {
        let fake = try FakeBrew()
        defer { fake.cleanUp() }
        let log = EventLog()
        try await fake.installer(allowTaps: true).install(["good", "-v", "broken", "acme/tools/widget"]) { log.add($0) }

        // argv: the download, then the install, per valid token, in order; "-v" never reaches brew,
        // and a failed download is never installed.
        #expect(
            try fake.calls() == [
                ["fetch", "--cask", "good"], ["install", "--cask", "good"], ["fetch", "--cask", "broken"],
                ["fetch", "--cask", "acme/tools/widget"],
            ])

        // env: ours forced, the user's brew settings kept, everything else dropped, askpass set up.
        let env = try fake.environment()
        for (k, v) in Homebrew.fixedEnvironment { #expect(env[k] == v, "\(k)") }
        #expect(env["HOMEBREW_CASK_OPTS"] == "--appdir=/tmp/apps")
        #expect(env["SECRET_TOKEN"] == nil)
        #expect(env["PATH"]?.hasPrefix(fake.root.appendingPathComponent("bin").path + ":") == true)
        let askpass = try #require(env["SUDO_ASKPASS"])
        #expect(askpass.hasSuffix("support/askpass.js"))
        #expect(FileManager.default.isExecutableFile(atPath: askpass))

        // events: started, output (stdout and stderr, colour stripped), finished.
        #expect(log.events.first == .started(token: "good"))
        #expect(
            log.output("good") == [
                "==> Downloading https://example.org/good.dmg", "==> Installing Cask good", "good was successfully installed!",
            ]
        )
        #expect(log.finished("good")! == (true, nil))

        #expect(log.finished("-v")! == (false, "-v is not a cask name."))

        let broken = try #require(log.finished("broken"))
        #expect(!broken.ok)
        #expect(broken.message == "Download failed on Cask 'broken' with message: 404")

        let widget = try #require(log.finished("acme/tools/widget"))
        #expect(!widget.ok)
        #expect(widget.message?.contains("does not trust the tap acme/tools") == true)
        #expect(widget.message?.contains("brew trust acme/tools") == true)

        // Every token starts before it finishes, and the next starts only after.
        let order = log.events.compactMap { e -> String? in
            switch e {
            case .started(let t): "s:\(t)"
            case .finished(let t, _, _): "f:\(t)"
            case .output, .progress: nil
            }
        }
        #expect(order == ["s:good", "f:good", "s:-v", "f:-v", "s:broken", "f:broken", "s:acme/tools/widget", "f:acme/tools/widget"])
    }

    @Test func thirdPartyTapsAreRefusedByDefault() async throws {
        let fake = try FakeBrew()
        defer { fake.cleanUp() }
        let log = EventLog()
        try await fake.installer().install(["acme/tools/widget", "good"]) { log.add($0) }
        #expect(try fake.calls() == [["fetch", "--cask", "good"], ["install", "--cask", "good"]], "the tap token never reaches brew")
        let widget = try #require(log.finished("acme/tools/widget"))
        #expect(!widget.ok)
        #expect(widget.message == "acme/tools/widget comes from a third-party tap, which setup does not install from.")
    }

    @Test func cancellingStopsBrewsWholeProcessGroup() async throws {
        let fake = try FakeBrew()
        defer { fake.cleanUp() }
        let log = EventLog()
        var installer = fake.installer()
        installer.stopGrace = .milliseconds(200)
        let task = Task { [installer] in try await installer.install(["spawner"]) { log.add($0) } }
        try await eventually { log.output("spawner").contains("==> Downloading with a child") }
        let pidText = try String(contentsOf: fake.root.appendingPathComponent("child.pid"), encoding: .utf8)
        let child = try #require(pid_t(pidText.trimmingCharacters(in: .whitespacesAndNewlines)))
        #expect(kill(child, 0) == 0, "child is running before the cancel")
        // A surviving child holds the output pipe open, so a cancel that misses it never returns.
        let cancelled = Date()
        task.cancel()
        let done = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { kill(child, SIGKILL) }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        done.cancel()
        #expect(Date().timeIntervalSince(cancelled) < 4, "cancel must stop brew's children too")
        var gone = false
        for _ in 0..<100 where !gone {
            gone = kill(child, 0) == -1 && errno == ESRCH
            if !gone { try await Task.sleep(for: .milliseconds(20)) }
        }
        #expect(gone, "brew's child (curl, sudo installer) must not outlive a cancel")
    }

    @Test func cancellingStopsBrew() async throws {
        let fake = try FakeBrew()
        defer { fake.cleanUp() }
        let log = EventLog()
        let installer = fake.installer()
        let start = Date()
        let task = Task { try await installer.install(["slow", "good"]) { log.add($0) } }
        try await eventually { log.output("slow").contains("==> Downloading slowly") }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(Date().timeIntervalSince(start) < 10)
        #expect(log.finished("slow")! == (false, "Stopped."))
        #expect(log.finished("good") == nil, "nothing after a cancel")
    }

    /// An interrupted install can leave half an app, so Stop waits for it and then stops.
    @Test func stoppingLetsTheCurrentInstallFinish() async throws {
        let fake = try FakeBrew()
        defer { fake.cleanUp() }
        let log = EventLog()
        var installer = fake.installer()
        installer.stopGrace = .milliseconds(50)
        let task = Task { [installer] in try await installer.install(["held", "good"]) { log.add($0) } }
        try await eventually { log.output("held").contains("==> Moving App") }
        task.cancel()
        // The cancel reached the queue, and it chose to finish. No event says "brew was not signalled", so the window
        // below is longer than every stop signal together (3 x stopGrace): an interrupted brew would be gone by then.
        // It starts after the cancel was seen, so a slow machine cannot shrink it; it can only pass late, never fail.
        try await eventually { log.output("held").last == "Finishing held, then stopping." }
        try await Task.sleep(for: .milliseconds(400))
        #expect(log.finished("held") == nil, "still installing")
        try Data().write(to: fake.root.appendingPathComponent("release"))
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(FileManager.default.fileExists(atPath: fake.root.appendingPathComponent("held-done").path))
        #expect(log.finished("held")! == (true, nil))
        #expect(log.output("held").last == "Finishing held, then stopping.")
        #expect(try fake.calls() == [["fetch", "--cask", "held"], ["install", "--cask", "held"]], "nothing after it")
    }

    @Test func noHomebrewThrows() async {
        let installer = HomebrewInstaller(
            homebrew: nil, cache: APICache(dir: URL(fileURLWithPath: "/nonexistent"), fetcher: FakeFetcher([])))
        #expect(!installer.homebrewInstalled)
        await #expect(throws: BrewError.homebrewMissing) { try await installer.install(["good"]) { _ in } }
    }
}
