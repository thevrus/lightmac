import CleanKit
import Foundation

/// One install or update, for one cask, or for one formula when `formula` says so.
struct BrewJob: Sendable {
    enum Action: String, Sendable {
        case install, update
        var doing: String { self == .install ? "installing" : "updating" }
        var command: String { self == .install ? "install" : "upgrade" }
    }

    struct Outcome: Sendable, Equatable {
        var ok: Bool
        var message: String?
    }

    var token: String
    var name: String
    var action: Action
    /// A command-line tool from a formula: `--formula` instead of `--cask`.
    var formula = false
    /// What the catalog, as it is now, says of the cask's `container type` (`CaskOnly.verdict`). Nil: nobody said, and
    /// a queue held to casks only does not run the job.
    var declared: [String?]?
    /// A reason means: do not run it, say this instead. Asked before the download and again right
    /// before brew touches the app, since a download takes long enough for the answer to change.
    var refusal: @Sendable () -> String?
    /// Asked after brew reports success, with whether brew also said it did the work.
    var outcome: @Sendable (_ brewSaidDone: Bool) -> Outcome

    init(
        token: String, name: String? = nil, action: Action, formula: Bool = false, declared: [String?]? = nil,
        refusal: @escaping @Sendable () -> String?, outcome: @escaping @Sendable (Bool) -> Outcome = { _ in Outcome(ok: true) }
    ) {
        self.declared = declared
        self.token = token
        self.name = name ?? token
        self.action = action
        self.formula = formula
        self.refusal = refusal
        self.outcome = outcome
    }

    /// What its events carry: the token, or `formula:` and the token, so a tool never shares a cask's state.
    var key: String { formula ? "formula:" + token : token }
    private var kind: String { formula ? "--formula" : "--cask" }
    var fetch: [String] { ["fetch", kind, token] }
    var apply: [String] { [action.command, kind, token] }
}

/// Runs installs and updates one at a time, with progress, plain failure messages and stopping.
///
/// Each job downloads first (`brew fetch`), which can be stopped at any moment, and then changes
/// the Mac, which cannot: brew moves the old app away before it puts the new one in place and does
/// not undo that when it is interrupted, and an interrupted install can leave half an app. A stop
/// during that step takes effect after it, before the next job.
struct BrewQueue: Sendable {
    var runner: BrewRunner
    /// Set, every job is held to casks only (see `CaskOnly`). `clm` always sets it.
    var caskOnly: CaskOnly?

    /// The output line sent when a stop has to wait for the current app.
    static func finishingLine(_ name: String) -> String { "Finishing \(name), then stopping." }

    /// The second step must use the version just downloaded, so brew does not refresh its catalog again.
    static func applyEnvironment(_ environment: [String: String]) -> [String: String] {
        environment.filter { $0.key != "HOMEBREW_FORCE_API_AUTO_UPDATE" }
    }

    func run(_ jobs: [BrewJob], events: @escaping @Sendable (InstallEvent) -> Void) async throws {
        // Set once Homebrew installed something nobody agreed to: nothing more is started.
        var breach: String?
        for job in jobs {
            try Task.checkCancellation()
            events(.started(token: job.key))
            if let breach {
                events(.finished(token: job.key, ok: false, message: "Not started. " + breach))
                continue
            }
            let before = caskOnly?.inventory()
            // However the job ended, stopped too: what is on the Mac now is what counts.
            func unplanned() -> String? {
                guard let caskOnly, let before, case let extra = caskOnly.unplanned(since: before, token: job.token), !extra.isEmpty
                else { return nil }
                let line = CaskOnly.breach(extra)
                events(.output(token: job.key, line: line))
                return line
            }
            var outcome: BrewJob.Outcome
            do {
                outcome = try await run(job, events: events)
            } catch is CancellationError {
                events(
                    .finished(token: job.key, ok: false, message: (["Stopped."] + [unplanned()].compactMap { $0 }).joined(separator: " ")))
                throw CancellationError()
            } catch {
                outcome = .init(ok: false, message: "Could not run brew: \(error.localizedDescription)")
            }
            if let line = unplanned() {
                breach = line
                let own = outcome.ok ? "\(job.name) itself went through. " : (outcome.message.map { $0 + " " } ?? "")
                outcome = .init(ok: false, message: own + line)
            }
            events(.finished(token: job.key, ok: outcome.ok, message: outcome.message))
        }
    }

    private func run(_ job: BrewJob, events: @escaping @Sendable (InstallEvent) -> Void) async throws -> BrewJob.Outcome {
        if caskOnly != nil, job.formula { return .init(ok: false, message: CaskOnly.toolLine) }
        if let why = job.refusal() { return .init(ok: false, message: why) }
        let output = JobOutput(
            send: { events(.output(token: job.key, line: $0)) }, progress: { events(.progress(token: job.key, fraction: $0)) })

        // Held to casks, every step runs under Homebrew's own lock, the download too: `brew fetch` and `brew --cache`
        // load the cask as the install does. The lock is checked before each step that could install something.
        var runner = runner
        if let caskOnly {
            if let why = caskOnly.lockProblem(environment: runner.environment) { return .init(ok: false, message: why) }
            runner.environment = CaskOnly.locked(runner.environment)
        }
        // On a terminal, so brew says how far the download is. The download is the step a click may stop.
        let fetched = try await runner.run(job.fetch, terminal: true) { output.readDrawn($0) }
        try Task.checkCancellation()
        guard fetched == 0 else { return .init(ok: false, message: output.failure(job, status: fetched)) }
        if let why = job.refusal() { return .init(ok: false, message: why) }

        var applier = runner
        applier.environment = Self.applyEnvironment(runner.environment)
        if let caskOnly {
            if case .stop(let why) = try await caskOnly.download(of: job.token, declared: job.declared, runner: applier) {
                return .init(ok: false, message: why)
            }
            try Task.checkCancellation()
            // A download takes long enough for a settings file to change.
            if let why = caskOnly.lockProblem(environment: applier.environment) { return .init(ok: false, message: why) }
        }
        let status = try await withTaskCancellationHandler {
            defer { output.close() }
            // Its own task: cancelling this one must not reach brew.
            return try await Task.detached { [applier] in try await applier.run(job.apply) { output.read($0) } }.value
        } onCancel: {
            output.close(last: Self.finishingLine(job.name))
        }
        return status == 0 ? job.outcome(output.saidDone) : .init(ok: false, message: output.failure(job, status: status))
    }
}

/// What one job's brew commands say: passed on line by line, and kept to explain how it ended.
private final class JobOutput: @unchecked Sendable {
    private let lock = NSLock()
    private let send: @Sendable (String) -> Void
    private let progress: @Sendable (Double) -> Void
    private var percent = -1
    private var reader = FailureReader()
    private var closed = false
    private var done = false

    init(send: @escaping @Sendable (String) -> Void, progress: @escaping @Sendable (Double) -> Void = { _ in }) {
        self.send = send
        self.progress = progress
    }

    /// A line from brew on a terminal: a redrawn download line becomes progress, once per whole percent.
    func readDrawn(_ line: String) {
        if let fraction = BrewProgress.fraction(line) {
            let now = Int(fraction * 100)
            let changed = lock.withLock {
                defer { percent = now }
                return now != percent && !closed
            }
            if changed { progress(fraction) }
        } else if !BrewProgress.isFrame(line) {
            read(line)
        }
    }

    func read(_ line: String) {
        lock.withLock {
            reader.read(line)
            if line.contains("was successfully upgraded") { done = true }
            if !closed { send(line) }
        }
    }

    /// Sends nothing more after `last`, so it stays the line on screen, and nothing at all once the job ended.
    func close(last: String? = nil) {
        lock.withLock {
            if let last, !closed { send(last) }
            closed = true
        }
    }

    var saidDone: Bool { lock.withLock { done } }

    func failure(_ job: BrewJob, status: Int32) -> String {
        lock.withLock { reader.message(token: job.token, status: status, action: job.action) }
    }
}

/// What brew draws for a download on a terminal (Homebrew's `DownloadQueue#message_with_progress`):
/// `⠋ Cask obsidian (1.8.10)   ######      Downloading  42.1MB/ 98.3MB`, redrawn in place.
public enum BrewProgress {
    /// Homebrew's `DownloadQueue::Spinner` frames: a download still going.
    static let spinner: Set<Character> = ["⠋", "⠙", "⠚", "⠞", "⠖", "⠦", "⠴", "⠲", "⠳", "⠓"]

    /// How much is in, when brew knows the total. Sizes are in 1000s, as Homebrew's `Formatter` writes them.
    public static func fraction(_ line: String) -> Double? {
        guard let m = line.firstMatch(of: /Downloading\s+([\d.]+)\s*(B|KB|MB|GB)\s*\/\s*([\d.]+)\s*(B|KB|MB|GB)/),
            let got = bytes(m.1, m.2), let total = bytes(m.3, m.4), total > 0
        else { return nil }
        return min(1, max(0, got / total))
    }

    /// A line brew redraws while a download runs: the state of it, not news for the log.
    public static func isFrame(_ line: String) -> Bool {
        guard let first = line.first else { return false }
        return spinner.contains(first)
            || line.contains(/(Preparing|Downloading|Downloaded|Verifying|Verified|Extracting|Extracted)\s+[\d.]+\s*(B|KB|MB|GB)\s*\//)
    }

    private static func bytes(_ number: Substring, _ unit: Substring) -> Double? {
        guard let n = Double(number) else { return nil }
        let powers: [String: Double] = ["B": 0, "KB": 1, "MB": 2, "GB": 3]
        let power = powers[String(unit)] ?? 0
        return n * pow(1000, power)
    }
}
