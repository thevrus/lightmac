import BrewKit
import CleanKit
import Foundation

/// Runs Homebrew's work for a command and keeps what came of each app.
final class BrewSteps: @unchecked Sendable {
    private let lock = NSLock()
    private let total: Int, progress: Bool, talk: Bool
    private var ended: [String: (ok: Bool, message: String?)] = [:]
    private var needsPassword: Set<String> = []

    /// `talk` prints what brew says, for a person.
    init(total: Int, progress: Bool, talk: Bool) { (self.total, self.progress, self.talk) = (total, progress, talk) }

    /// Control-C or a closed terminal stops a download; an app that brew is already putting in
    /// place is finished first. brew runs in a process group of its own, so without this it would go on alone.
    func run(_ work: @escaping @Sendable (@escaping @Sendable (InstallEvent) -> Void) async throws -> Void) throws {
        // Nobody reading any more must not end clm halfway.
        signal(SIGPIPE, SIG_IGN)
        let failure: (any Error)? = blocking { [self] in
            let task = Task { try await work { self.take($0) } }
            let stops = [SIGINT, SIGTERM, SIGHUP].map { number in
                signal(number, SIG_IGN)
                let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
                source.setEventHandler { task.cancel() }
                source.resume()
                return source
            }
            defer { for s in stops { s.cancel() } }
            do { try await task.value } catch { return error }
            return nil
        }
        if let failure, !(failure is CancellationError) { throw CLIError.failed("\(failure)") }
        if progress { Progress.report(done: total, total: total, "Finished") }
    }

    private func take(_ event: InstallEvent) {
        lock.withLock {
            switch event {
            case .started(let token):
                if progress { Progress.report(done: ended.count, total: total, "Working on \(token)") }
                if talk { say(token) }
            case .output(let token, let line):
                if BrewOutput.passwordFailed(line) { needsPassword.insert(token) }
                if talk { say("  \(line)") }
            case .finished(let token, let ok, let message): ended[token] = (ok, message)
            // A download's share is for the app's bar; the lines above already say what brew is doing.
            case .progress: break
            }
        }
    }

    private func say(_ line: String) { FileHandle.standardError.write(Data((line + "\n").utf8)) }

    /// Why it did not happen, or nil when it did.
    func failure(_ token: String) -> String? {
        lock.withLock {
            guard let end = ended[token] else { return "Stopped before it started." }
            if end.ok { return nil }
            if needsPassword.contains(token) { return "needs an administrator password; install or update it from the app" }
            return end.message ?? "Homebrew did not say why."
        }
    }
    func note(_ token: String) -> String? { lock.withLock { ended[token]?.message } }
}

/// One JSON line per step on stderr: `{"progress": {"done": 3, "total": 5, "message": "..."}}`. `total` is left out when
/// nobody knows it. The error object, if any, still comes last.
enum Progress {
    private struct Line: Encodable {
        struct Body: Encodable {
            var done: Int
            var total: Int?
            var message: String
        }
        var progress: Body
    }

    static func report(done: Int, total: Int? = nil, _ message: String) {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? e.encode(Line(progress: .init(done: done, total: total, message: message))) else { return }
        let line = data + Data("\n".utf8)
        // Written past FileHandle, which stops the program when nobody reads any more: work in hand must go on.
        _ = line.withUnsafeBytes { write(STDERR_FILENO, $0.baseAddress, $0.count) }
    }
}
