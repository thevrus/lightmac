import CleanKit
import Foundation
import Testing

@testable import BrewKit

/// What would undo Homebrew's lock on its formulae, and what the queue does about it: Homebrew's `brew.env` files, a
/// `homebrew/core` tap copied from somewhere else, a download step that ran without the lock, and a job stopped halfway.
/// Read at Homebrew/brew 9e3fd98: `bin/brew:128-176`, `tap.rb:172` and `:1022`, `git_repository.rb:148`.
@Suite struct CaskLockTests {
    /// A prefix with a stand-in brew: `fetch` writes a zip's first bytes, `--cache` says where, `install` leaves the
    /// caskfile. Each step's environment is kept.
    private struct Mac {
        static let script = #"""
            #!/bin/sh
            root="$(cd "$(dirname "$0")/.." && pwd)"
            printf '%s\n' "$*" >> "$root/log"
            env > "$root/env-$1"
            case "$1" in
              fetch)
                printf 'PK\003\004' > "$root/download"
                case "$3" in
                  sneaky) mkdir -p "$root/Cellar/xz/5.8.1"; : > "$root/fetching"; exec sleep 30 ;;
                  slow) : > "$root/fetching"; exec sleep 30 ;;
                  rewrites) mkdir -p "$root/.homebrew"; echo 'HOMEBREW_FORBIDDEN_TAPS=acme/tools' > "$root/.homebrew/brew.env" ;;
                esac ;;
              --cache) echo "$root/download" ;;
              install) mkdir -p "$root/Caskroom/$3/.metadata/1/2/Casks"; : > "$root/Caskroom/$3/.metadata/1/2/Casks/$3.json" ;;
            esac
            exit 0
            """#
        let root: URL
        var homebrew: Homebrew { Homebrew(brew: root.appendingPathComponent("bin/brew")) }
        var rule: CaskOnly { CaskOnly(homebrew: homebrew, systemRoot: root.path) }
        /// What brew is about to get: the home is the prefix itself here.
        var environment: [String: String] { ["HOME": root.path] }

        init() throws {
            root = try tempDir()
            try put("bin/brew", Self.script)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path + "/bin/brew")
        }
        func put(_ path: String, _ text: String = "") throws {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        func take(_ path: String) { try? FileManager.default.removeItem(at: root.appendingPathComponent(path)) }
        func cleanUp() { try? FileManager.default.removeItem(at: root) }
        var calls: [String] {
            ((try? String(contentsOf: root.appendingPathComponent("log"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        }
        func env(_ step: String) -> [String] {
            ((try? String(contentsOf: root.appendingPathComponent("env-" + step), encoding: .utf8)) ?? "").split(separator: "\n")
                .map(String.init)
        }
        var queue: BrewQueue {
            BrewQueue(runner: BrewRunner(brew: homebrew.brew, environment: environment, stopGrace: .milliseconds(100)), caskOnly: rule)
        }
        func job(_ token: String, declared: [String?]? = [nil]) -> BrewJob {
            BrewJob(token: token, action: .install, declared: declared, refusal: { nil })
        }
    }

    // MARK: brew.env

    /// `export_homebrew_env_file`: which lines of a file bin/brew exports, and as what.
    @Test func aSettingsFileWithWindowsLineEndingsIsReadLineByLine() {
        // Swift reads "\r\n" as one character; bash splits on the newline byte and keeps the "\r" in the value.
        let text = "# managed\r\nHOMEBREW_FORBIDDEN_TAPS=evil/tap\r\nHOMEBREW_API_DOMAIN=https://mirror\r\n"
        #expect(
            CaskOnly.settings(in: text) == [
                .init(name: "HOMEBREW_FORBIDDEN_TAPS", value: "evil/tap\r"),
                .init(name: "HOMEBREW_API_DOMAIN", value: "https://mirror\r"),
            ])
        let config = "[core]\r\n\tbare = false\r\n[remote \"origin\"]\r\n\turl = https://github.com/Homebrew/homebrew-core\r\n"
        #expect(CaskOnly.originURL(config: config) == "https://github.com/Homebrew/homebrew-core")
    }

    @Test func aSettingsFileIsReadAsBinBrewReadsIt() {
        let text = """
            # a comment
            export HOMEBREW_NO_ANALYTICS=1
            \t  HOMEBREW_CASK_OPTS=--appdir=/tmp/a b  \t
            HOMEBREW_FORBIDDEN_TAPS+=x
            HOMEBREW_EMPTY=
            HOMEBREW_BARE
            HOMEBREW_PREFIX=/elsewhere
            HOMEBREW_LIBRARY
            HOMEBREW_PREFIXED=1
            HOMEBREW_EXPERIMENTAL_RUST_FRONTEND=1
            SUDO_ASKPASS=/tmp/ask
            SUDO_ASKPASS_NOT=1
            https_proxy=http://p:1
            HTTPS_PROXY=http://p:2
            PATH=/tmp
            HOMEBREW_\0NUL=1
            HOMEBREW_LAST=no newline
            """
        #expect(
            CaskOnly.settings(in: text) == [
                .init(name: "HOMEBREW_CASK_OPTS", value: "--appdir=/tmp/a b"),
                .init(name: "HOMEBREW_FORBIDDEN_TAPS", adds: true, value: "x"),
                .init(name: "HOMEBREW_EMPTY", value: ""),
                // Only the five names bin/brew sets itself are skipped, by the whole name.
                .init(name: "HOMEBREW_PREFIXED", value: "1"),
                .init(name: "SUDO_ASKPASS", value: "/tmp/ask"),
                .init(name: "https_proxy", value: "http://p:1"),
                .init(name: "HOMEBREW_NUL", value: "1"),
                .init(name: "HOMEBREW_LAST", value: "no newline"),
            ])
        #expect(CaskOnly.settings(in: "") == [] && CaskOnly.settings(in: "\n\n# x\n") == [])
        // Bash appends to a variable the five-name rule does not catch.
        #expect(CaskOnly.settings(in: "HOMEBREW_PREFIX+=/x\n") == [.init(name: "HOMEBREW_PREFIX", adds: true, value: "/x")])
        // What bash would not export, this does not guess at.
        #expect(CaskOnly.settings(in: "HOMEBREW_A[0]=1\n") == nil && CaskOnly.settings(in: "HOMEBREW_A B=1\n") == nil)
    }

    /// bin/brew:156-176: the system's file, the prefix's, then the user's, which is under `XDG_CONFIG_HOME`, else
    /// `HOMEBREW_XDG_CONFIG_HOME`, else `~/.homebrew`.
    @Test func theSettingsFilesAreTheOnesBinBrewReads() throws {
        let mac = try Mac()
        defer { mac.cleanUp() }
        let root = mac.root.path, system = root + "/etc/homebrew/brew.env"
        // Here the system's file and the prefix's are the same one; each is asked once.
        #expect(mac.rule.envFiles(environment: ["HOME": "/Users/x"]) == [system, "/Users/x/.homebrew/brew.env"])
        #expect(
            mac.rule.envFiles(environment: ["HOME": "/Users/x", "XDG_CONFIG_HOME": "/cfg", "HOMEBREW_XDG_CONFIG_HOME": "/other"])
                == [system, "/cfg/homebrew/brew.env"])
        #expect(
            mac.rule.envFiles(environment: ["HOME": "/Users/x", "XDG_CONFIG_HOME": "", "HOMEBREW_XDG_CONFIG_HOME": "/other"])
                == [system, "/other/homebrew/brew.env"])
        // The real one.
        let real = CaskOnly(homebrew: Homebrew(brew: URL(fileURLWithPath: "/opt/homebrew/bin/brew")))
        #expect(
            real.envFiles(environment: ["HOME": "/Users/x"]).prefix(2) == ["/etc/homebrew/brew.env", "/opt/homebrew/etc/homebrew/brew.env"])
        // A brew reached through a link: bin/brew takes the prefix from where the linked folder really is.
        let fm = FileManager.default, linked = mac.root.appendingPathComponent("linked")
        try fm.createDirectory(at: linked, withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: linked.path + "/bin", withDestinationPath: root + "/bin")
        let through = CaskOnly(homebrew: Homebrew(brew: linked.appendingPathComponent("bin/brew")), systemRoot: "/sys")
        let files = through.envFiles(environment: ["HOME": "/h"])
        #expect(files.count == 4 && files[1] == linked.path + "/etc/homebrew/brew.env" && files[2].hasSuffix("/etc/homebrew/brew.env"))
        #expect(
            URL(fileURLWithPath: files[2]).resolvingSymlinksInPath().path == URL(fileURLWithPath: system).resolvingSymlinksInPath().path)
    }

    static let places = ["etc/homebrew/brew.env", ".homebrew/brew.env", "xdg/homebrew/brew.env", "hxdg/homebrew/brew.env"]

    /// Homebrew exports what its files say over the environment it is given. Whichever file it is: a list of forbidden
    /// taps without `homebrew/core`, or a setting clm keeps out of the environment, and nothing is installed.
    @Test(arguments: places) func aSettingsFileThatWouldUndoTheLockStopsEverything(_ place: String) throws {
        let mac = try Mac()
        defer { mac.cleanUp() }
        var env = mac.environment
        if place.hasPrefix("xdg") { env["XDG_CONFIG_HOME"] = mac.root.path + "/xdg" }
        if place.hasPrefix("hxdg") { env["HOMEBREW_XDG_CONFIG_HOME"] = mac.root.path + "/hxdg" }
        #expect(mac.rule.lockProblem(environment: env) == nil)

        let undone = [
            "HOMEBREW_FORBIDDEN_TAPS=acme/tools", "HOMEBREW_FORBIDDEN_TAPS=", "HOMEBREW_FORBIDDEN_TAPS=homebrew/core-extra",
            "HOMEBREW_FORBIDDEN_TAPS+= acme/tools", "HOMEBREW_FORBIDDEN_TAPS=https://github.com/Homebrew/homebrew-core",
        ]
        for line in undone {
            try mac.put(place, "# mine\n\(line)\n")
            let why = try #require(mac.rule.lockProblem(environment: env), "\(line)")
            #expect(why.contains(mac.root.path + "/" + place) && why.contains("HOMEBREW_FORBIDDEN_TAPS without homebrew/core"), "\(why)")
        }
        let dropped = [
            "HOMEBREW_CASK_OPTS=--appdir=/tmp/elsewhere", "HOMEBREW_API_DOMAIN=https://mirror.example",
            "HOMEBREW_ARTIFACT_DOMAIN=https://mirror.example", "HOMEBREW_NO_INSTALL_FROM_API=1", "HOMEBREW_CURL_PATH=/tmp/curl",
            "HOMEBREW_CACHE=/tmp/c", "HOMEBREW_DEVELOPER=1", "HOMEBREW_NO_REQUIRE_TAP_TRUST=1", "HOMEBREW_XDG_CONFIG_HOME=/tmp/cfg",
            // Loaded again last, over the user's files: still a setting clm does not run Homebrew with.
            "HOMEBREW_SYSTEM_ENV_TAKES_PRIORITY=1",
            // Ours, with another value: the file's would win.
            "HOMEBREW_NO_AUTO_UPDATE=", "HOMEBREW_NO_ASK=0", "HOMEBREW_NO_ANALYTICS+=1",
            // The step that changes the Mac runs without it, so that it installs what was downloaded and read.
            "HOMEBREW_FORCE_API_AUTO_UPDATE=1",
            "HOMEBREW_PREFIX+=/x", "SUDO_ASKPASS=/tmp/ask", "HOMEBREW_A[0]=1",
        ]
        for line in dropped {
            // After a line that is fine: every line is read, not the first.
            try mac.put(place, "HOMEBREW_FORBIDDEN_TAPS=homebrew/core\n  \(line)")
            let why = try #require(mac.rule.lockProblem(environment: env), "\(line)")
            #expect(why.contains(mac.root.path + "/" + place) && why.contains("in Terminal with brew"), "\(why)")
            if !line.contains("[") { #expect(why.contains(String(line.prefix { $0 != "=" && $0 != "+" })), "\(why)") }
        }
        // What only makes Homebrew refuse more, what clm sets to the same value anyway, a proxy, and what bin/brew skips.
        let fine = """
            HOMEBREW_FORBIDDEN_TAPS=acme/tools Homebrew/Core
            HOMEBREW_FORBIDDEN_CASKS=evil
            HOMEBREW_FORBIDDEN_FORMULAE=wget
            HOMEBREW_ALLOWED_TAPS=homebrew/cask
            HOMEBREW_FORBID_CASKS=
            HOMEBREW_FORBIDDEN_CASK_ARTIFACTS=pkg installer
            HOMEBREW_CASK_OPTS_REQUIRE_SHA=1
            HOMEBREW_REQUIRE_TAP_TRUST=1
            HOMEBREW_FORBID_PACKAGES_FROM_PATHS=1
            HOMEBREW_NO_INSECURE_REDIRECT=1
            HOMEBREW_NO_ANALYTICS=1
            HOMEBREW_NO_AUTO_UPDATE=1
            HOMEBREW_NO_ENV_HINTS=1
            HOMEBREW_NO_INSTALL_CLEANUP=1
            https_proxy=http://proxy.example:8080
            HOMEBREW_PREFIX=/elsewhere
            HOMEBREW_CASK_OPTS
            HOMEBREW_EXPERIMENTAL_RUST_FRONTEND=1
            PATH=/tmp
            # HOMEBREW_CASK_OPTS=--appdir=/tmp

            """
        try mac.put(place, fine)
        #expect(mac.rule.lockProblem(environment: env) == nil)
        // bin/brew reads nothing from a folder of that name, and a file too large to be a settings file is not guessed at.
        mac.take(place)
        try mac.put(place + "/x")
        #expect(mac.rule.lockProblem(environment: env) == nil)
        mac.take(place)
        try mac.put(place, String(repeating: "# padding\n", count: 120_000))
        #expect(mac.rule.lockProblem(environment: env)?.contains("could not read") == true)
    }

    /// With `XDG_CONFIG_HOME` set bin/brew does not read `~/.homebrew/brew.env` at all.
    @Test func onlyTheUsersFileThatBinBrewReadsCounts() throws {
        let mac = try Mac()
        defer { mac.cleanUp() }
        try mac.put(".homebrew/brew.env", "HOMEBREW_CASK_OPTS=--appdir=/tmp\n")
        #expect(mac.rule.lockProblem(environment: mac.environment) != nil)
        #expect(mac.rule.lockProblem(environment: mac.environment.merging(["XDG_CONFIG_HOME": mac.root.path + "/xdg"]) { $1 }) == nil)
    }

    // MARK: The tap

    private func tap(_ mac: Mac, under: String = "", config: String?) throws {
        let dir = under + "Library/Taps/homebrew/homebrew-core"
        mac.take(dir)
        try mac.put(dir + "/Formula/x/xz.rb")
        if let config { try mac.put(dir + "/.git/config", config) }
    }
    private func origin(_ url: String) -> String {
        "[core]\n\trepositoryformatversion = 0\n[remote \"origin\"]\n\turl = \(url)\n\tfetch = +refs/heads/*:refs/remotes/origin/*\n"
            + "[branch \"main\"]\n\tremote = origin\n"
    }

    /// `Tap#matches_reference?`: the name `homebrew/core` matches the tap only on its default GitHub remote.
    @Test func aCoreTapCopiedFromAMirrorStopsEverything() throws {
        let mac = try Mac()
        defer { mac.cleanUp() }
        // No tap folder (Homebrew reads its formulae from the API), and a folder that is no Git checkout.
        #expect(mac.rule.coreTapProblem() == nil)
        try tap(mac, config: nil)
        #expect(mac.rule.coreTapProblem() == nil)

        for url in [
            "https://github.com/Homebrew/homebrew-core", "https://github.com/Homebrew/homebrew-core.git",
            "https://github.com/homebrew/homebrew-core/", "git@github.com:Homebrew/homebrew-core.git",
            "ssh://git@github.com/Homebrew/homebrew-core", "git://github.com/Homebrew/homebrew-core.git",
        ] {
            try tap(mac, config: origin(url))
            #expect(mac.rule.coreTapProblem() == nil, "\(url)")
            #expect(mac.rule.lockProblem(environment: mac.environment) == nil)
        }
        for url in [
            "https://mirrors.example.edu/git/homebrew/homebrew-core.git", "https://github.com/acme/homebrew-core",
            "https://github.com.evil.example/Homebrew/homebrew-core", "https://gitlab.com/Homebrew/homebrew-core",
            "/Users/Shared/homebrew-core", "https://github.com:8443/Homebrew/homebrew-core",
            "https://example.com/github.com/Homebrew/homebrew-core",
        ] {
            try tap(mac, config: origin(url))
            let why = try #require(mac.rule.coreTapProblem(), "\(url)")
            #expect(why.contains("is a copy from \(url)") && why.contains("Library/Taps/homebrew/homebrew-core"), "\(why)")
            #expect(mac.rule.lockProblem(environment: mac.environment) == why)
        }
        // Where Homebrew gives up on the file and asks Git, this refuses: an include, two urls, none, a quoted one,
        // a header written another way, and a `.git` that is a file.
        let good = origin("https://github.com/Homebrew/homebrew-core")
        for config in [
            good + "[include]\n\tpath = ~/.gitconfig-mirror\n", good + "[includeIf \"gitdir:~/\"]\n\tpath = x\n",
            good + "[remote \"origin\"]\n\turl = https://mirror.example/core\n", "[core]\n\tbare = false\n",
            origin("\"https://github.com/Homebrew/homebrew-core\""),
            good.replacingOccurrences(of: "[remote \"origin\"]", with: "[remote  \"origin\"]"),
            good.replacingOccurrences(of: "[remote \"origin\"]\n\turl", with: "[remote \"origin\"] url"),
        ] {
            try tap(mac, config: config)
            #expect(mac.rule.coreTapProblem()?.contains("could not tell") == true, "\(config)")
        }
        try tap(mac, config: nil)
        try mac.put("Library/Taps/homebrew/homebrew-core/.git", "gitdir: /elsewhere/.git/worktrees/core\n")
        #expect(mac.rule.coreTapProblem()?.contains("could not tell") == true)
    }

    /// On an Intel Mac `bin/brew` is a link into `Homebrew/`, and the taps are beside the file it points to.
    @Test func theTapIsLookedForWhereBinBrewFindsItsRepository() throws {
        let mac = try Mac()
        defer { mac.cleanUp() }
        let fm = FileManager.default
        try mac.put("Homebrew/bin/brew", Mac.script)
        try fm.createDirectory(at: mac.root.appendingPathComponent("local/bin"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: mac.root.path + "/local/bin/brew", withDestinationPath: "../../Homebrew/bin/brew")
        let rule = CaskOnly(homebrew: Homebrew(brew: mac.root.appendingPathComponent("local/bin/brew")), systemRoot: mac.root.path)
        #expect(rule.coreTapProblem() == nil)
        try tap(mac, under: "Homebrew/", config: origin("https://mirror.example/homebrew-core.git"))
        #expect(rule.coreTapProblem()?.contains("is a copy from https://mirror.example/homebrew-core.git") == true)
        #expect(mac.rule.coreTapProblem() == nil, "another Homebrew's tap is not this one's")
    }

    @Test func aRemoteIsComparedAsHomebrewComparesIt() {
        for (remote, same) in [
            ("  HTTPS://GitHub.com/Homebrew/homebrew-core//  ", true), ("https://github.com/Homebrew/homebrew-core/.git", false),
            ("https://github.com/Homebrew/homebrew-core.git/", true),
            ("https://user:token@github.com/Homebrew/homebrew-core", true), ("git+https://github.com/homebrew/homebrew-core", true),
            ("github.com:homebrew/homebrew-core", true), ("github.com/homebrew/homebrew-core", false),
            ("https://github.com/Homebrew/homebrew-core.git.git", false), ("https://github.com/Homebrew/homebrew-cask", false),
        ] { #expect((CaskOnly.normalized(remote) == CaskOnly.coreRemote) == same, "\(remote)") }
    }

    // MARK: The queue

    /// The download and the question where it is load the cask as the install does, so they run under the lock too.
    @Test func everyStepRunsWithHomebrewsFormulaeForbidden() async throws {
        let mac = try Mac()
        defer { mac.cleanUp() }
        let log = EventLog()
        var queue = mac.queue
        queue.runner.environment["HOMEBREW_FORBIDDEN_TAPS"] = "acme/tools"
        try await queue.run([mac.job("good")]) { log.add($0) }
        #expect(log.finished("good")! == (true, nil))
        #expect(mac.calls == ["fetch --cask good", "--cache --cask good", "install --cask good"])
        for step in ["fetch", "--cache", "install"] {
            #expect(mac.env(step).contains("HOMEBREW_FORBIDDEN_TAPS=acme/tools homebrew/core"), "\(step)")
        }
    }

    @Test func nothingIsAskedOfBrewWhileTheLockWouldNotHold() async throws {
        let mac = try Mac()
        defer { mac.cleanUp() }
        let log = EventLog()
        try mac.put(".homebrew/brew.env", "HOMEBREW_CASK_OPTS=--no-quarantine\n")
        try await mac.queue.run([mac.job("good")]) { log.add($0) }
        #expect(log.finished("good")?.ok == false && log.finished("good")?.message?.contains("HOMEBREW_CASK_OPTS") == true)
        mac.take(".homebrew")
        try tap(mac, config: origin("https://mirror.example/core.git"))
        try await mac.queue.run([mac.job("other")]) { log.add($0) }
        #expect(log.finished("other")?.message?.contains("is a copy from https://mirror.example/core.git") == true)
        #expect(mac.calls.isEmpty)
        // A job nobody gave the catalog's word for downloads, and is not opened.
        mac.take("Library")
        try await mac.queue.run([mac.job("untold", declared: nil)]) { log.add($0) }
        #expect(log.finished("untold")?.message?.contains("was not told what Homebrew's catalog says") == true)
        #expect(mac.calls == ["fetch --cask untold"])
    }

    /// A download takes minutes: a settings file written meanwhile is read before the step that changes the Mac.
    @Test func theLockIsCheckedAgainAfterTheDownload() async throws {
        let mac = try Mac()
        defer { mac.cleanUp() }
        let log = EventLog()
        try await mac.queue.run([mac.job("rewrites")]) { log.add($0) }
        #expect(log.finished("rewrites")?.ok == false)
        #expect(log.finished("rewrites")?.message?.contains("HOMEBREW_FORBIDDEN_TAPS without homebrew/core") == true)
        #expect(mac.calls == ["fetch --cask rewrites", "--cache --cask rewrites"], "never the install")
    }

    /// A stop during the download ends the job at once, and what is on the Mac is still compared: a formula that
    /// appeared meanwhile is said, not passed over.
    @Test(arguments: ["sneaky", "slow"]) func aStoppedJobStillReportsWhatAppeared(_ token: String) async throws {
        let mac = try Mac()
        defer { mac.cleanUp() }
        let log = EventLog(), queue = mac.queue, jobs = [mac.job(token), mac.job("next")]
        let run = Task { try await queue.run(jobs) { log.add($0) } }
        let until = Date().addingTimeInterval(30), started = mac.root.path + "/fetching"
        while !FileManager.default.fileExists(atPath: started), Date() < until { try await Task.sleep(for: .milliseconds(20)) }
        try #require(FileManager.default.fileExists(atPath: started))
        run.cancel()
        await #expect(throws: CancellationError.self) { try await run.value }
        let ended = try #require(log.finished(token))
        if token == "sneaky" {
            let line = CaskOnly.breach(["the command line tool xz"])
            #expect(ended == (false, "Stopped. " + line))
            #expect(log.output(token).contains(line))
            #expect(FileManager.default.fileExists(atPath: mac.root.path + "/Cellar/xz/5.8.1"), "never removed for the user")
        } else {
            #expect(ended == (false, "Stopped."))
        }
        #expect(mac.calls == ["fetch --cask \(token)"] && log.finished("next") == nil)
    }

    // MARK: Reading the download

    /// A tool that never ends, or never stops printing, is cut off: no answer, in bounded time and memory.
    @Test func aSystemToolIsGivenALimitedTimeAndItsOutputIsNotKept() throws {
        var start = Date()
        #expect(DownloadedFile.run("/bin/sleep", ["30"], timeout: 0.3) == nil)
        #expect(Date().timeIntervalSince(start) < 10)
        start = Date()
        #expect(DownloadedFile.run("/usr/bin/yes", [], timeout: 0.5) == nil, "gigabytes of names, none kept")
        #expect(Date().timeIntervalSince(start) < 10)
        #expect(DownloadedFile.run("/no/such/tool", [], timeout: 1) == nil)
        let said = try #require(DownloadedFile.run("/bin/echo", ["hello"], timeout: 30))
        #expect(said.status == 0 && said.head == Data("hello\n".utf8))
        #expect(DownloadedFile.run("/usr/bin/false", [], timeout: 30)?.status == 1)
        // A long list is read to its end and only its start is kept.
        let long = try #require(DownloadedFile.run("/usr/bin/seq", ["1", "300000"], timeout: 60, keep: 16))
        #expect(long.status == 0 && long.head == Data("1\n2\n3\n4\n5\n6\n7\n8\n".utf8))
    }

    /// Against the real `tar`, on files made here: a packed tar lists, a packed text does not, and a file whose tool
    /// gives no answer in time is not read at all.
    @Test func aPackedTarIsToldFromAPackedFileByListingIt() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data(String(repeating: "hello\n", count: 2000).utf8).write(to: dir.appendingPathComponent("a.txt"))
        #expect(DownloadedFile.run("/usr/bin/tar", ["-cjf", dir.path + "/packed", "-C", dir.path, "a.txt"], timeout: 60)?.status == 0)
        #expect(DownloadedFile.run("/usr/bin/bzip2", ["-k", dir.path + "/a.txt"], timeout: 60)?.status == 0)
        let tar = try #require(DownloadedFile(path: dir.path + "/packed")),
            text = try #require(DownloadedFile(path: dir.path + "/a.txt.bz2"))
        #expect(tar.listsAsTar() == true && Unpackers.detect(tar)?.name == "Tar")
        #expect(text.listsAsTar() == false && Unpackers.detect(text)?.name == "Bzip2")
        #expect(DownloadedFile(path: dir.path + "/absent") == nil)
        // No time at all: the listing is cut off, and the file is unread rather than taken for "not a tar".
        let hurried = try #require(DownloadedFile(path: dir.path + "/packed", timeout: 0))
        #expect(hurried.listsAsTar() == nil && Unpackers.detect(hurried) == nil)
        let rule = CaskOnly(homebrew: Homebrew(brew: dir.appendingPathComponent("bin/brew")), systemRoot: dir.path)
        #expect(rule.verdict("app", hurried, declared: [nil]) == .stop(CaskOnly.unread("app")))
        #expect(rule.verdict("app", tar, declared: [nil]) == .go)
    }

    // MARK: Installed

    /// The Store and Updates screens read `InstalledCask.all`; `clm` reads `Homebrew.installedCasks`. One test for both.
    @Test func bothListsOfInstalledCasksUseHomebrewsTest() throws {
        let mac = try Mac()
        defer { mac.cleanUp() }
        try mac.put("Caskroom/figma/.metadata/1.0/20260101000000.000/Casks/figma.json", "{}")
        try mac.put("Caskroom/figma/.metadata/INSTALL_RECEIPT.json", #"{"source": {"tap": "homebrew/cask", "version": "1.0"}}"#)
        // What a failed install leaves: the folder, a version, even a receipt, and no caskfile.
        try mac.put("Caskroom/halfway/2.0/Halfway.app/x")
        try mac.put("Caskroom/receipt/.metadata/INSTALL_RECEIPT.json", #"{"source": {"tap": "homebrew/cask", "version": "1"}}"#)
        try mac.put("Caskroom/.DS_Store")
        let all = InstalledCask.all(prefix: mac.root)
        #expect(all.map(\.token) == ["figma"] && all.first?.version == "1.0" && all.first?.tap == "homebrew/cask")
        #expect(Set(all.map(\.token)) == mac.homebrew.installedCasks())
    }
}
