import Foundation

/// Runs `brew` with an argument vector. There is no shell anywhere: arguments reach brew exactly
/// as given, so a cask token can never be read as a command.
///
/// brew starts in its own process group, so stopping it reaches everything it started (curl,
/// `sudo installer`), not only brew itself.
public struct BrewRunner: Sendable {
    public var brew: URL
    public var environment: [String: String]
    /// How long each stop signal gets before the next, stronger one (SIGINT, SIGTERM, SIGKILL).
    public var stopGrace: Duration

    public init(brew: URL, environment: [String: String], stopGrace: Duration = .seconds(2)) {
        self.brew = brew
        self.environment = environment
        self.stopGrace = stopGrace
    }

    /// Runs one brew command, calling `onLine` for each output line (stdout and stderr together,
    /// in the order brew wrote them). Returns the exit status. Cancelling the task stops brew's
    /// whole process group.
    ///
    /// `terminal`: brew writes to a pseudo-terminal instead of a pipe. Only then does it show how far a download is
    /// (Homebrew's download queue draws progress only on a terminal, and makes curl silent otherwise). Its frames are
    /// redrawn in place, so each `\r` ends a line too. Input stays /dev/null: nothing can be asked.
    public func run(_ arguments: [String], onLine: @Sendable (String) -> Void) async throws -> Int32 {
        try await run(arguments, terminal: false, onLine: onLine)
    }

    public func run(_ arguments: [String], terminal: Bool, onLine: @Sendable (String) -> Void) async throws -> Int32 {
        let (pid, output) = try spawn(arguments, mergeErrors: true, terminal: terminal)
        let group = ProcessGroup(pid: pid, grace: stopGrace)
        let handle = FileHandle(fileDescriptor: output, closeOnDealloc: true)
        return try await withTaskCancellationHandler {
            do {
                for try await line in handle.bytes.lines {
                    let clean = BrewOutput.clean(line)
                    if !(terminal && clean.isEmpty) { onLine(clean) }
                }
            } catch let error as POSIXError where terminal && error.code == .EIO {
                // A terminal says EIO, not end of file, once brew has closed it.
            }
            return await group.exitStatus()
        } onCancel: {
            group.stop()
        }
    }

    /// Runs one read-only brew command and returns what it wrote to stdout. Warnings go to stderr,
    /// which is dropped so it never ends up inside the JSON.
    public func capture(_ arguments: [String]) async throws -> (status: Int32, output: Data) {
        let (pid, output) = try spawn(arguments, mergeErrors: false, terminal: false)
        let group = ProcessGroup(pid: pid, grace: stopGrace)
        let handle = FileHandle(fileDescriptor: output, closeOnDealloc: true)
        let result = await withTaskCancellationHandler {
            let data = await withCheckedContinuation { c in
                DispatchQueue.global().async { c.resume(returning: (try? handle.readToEnd()) ?? Data()) }
            }
            return (status: await group.exitStatus(), output: data)
        } onCancel: {
            group.stop()
        }
        try Task.checkCancellation()
        return result
    }

    /// Starts brew in a new process group with stdin from /dev/null and stdout on a pipe, with
    /// stderr on the same pipe (`mergeErrors`) or dropped. Every other descriptor is closed in the
    /// child. Returns the pid and the read end.
    private func spawn(_ arguments: [String], mergeErrors: Bool, terminal: Bool) throws -> (pid_t, Int32) {
        var fds: [Int32] = [0, 0]
        if terminal {
            var size = winsize(ws_row: UInt16(Self.rows), ws_col: UInt16(Self.columns), ws_xpixel: 0, ws_ypixel: 0)
            var (main, side): (Int32, Int32) = (0, 0)
            guard openpty(&main, &side, nil, nil, &size) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            fds = [main, side]
        } else {
            guard pipe(&fds) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        }
        let (readEnd, writeEnd) = (fds[0], fds[1])

        var actions = posix_spawn_file_actions_t(nil as OpaquePointer?)
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, writeEnd, 1)
        if mergeErrors {
            posix_spawn_file_actions_adddup2(&actions, writeEnd, 2)
        } else {
            posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        }

        var attr = posix_spawnattr_t(nil as OpaquePointer?)
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        // Own process group; every other descriptor closed; signals back to defaults and unblocked,
        // since ignored or blocked signals would otherwise carry over and make brew unstoppable.
        posix_spawnattr_setflags(
            &attr, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))
        posix_spawnattr_setpgroup(&attr, 0)
        var none = sigset_t()
        sigemptyset(&none)
        posix_spawnattr_setsigmask(&attr, &none)
        var all = sigset_t()
        sigfillset(&all)
        posix_spawnattr_setsigdefault(&attr, &all)

        let argv = [brew.path] + arguments
        var env = environment
        if terminal {
            // brew reads the width from `tput cols`, since its input is not the terminal. No colours to strip.
            env["TERM"] = "xterm-256color"
            env["COLUMNS"] = String(Self.columns)
            env["LINES"] = String(Self.rows)
            env["HOMEBREW_NO_COLOR"] = "1"
            env["HOMEBREW_NO_EMOJI"] = "1"
        }
        let envp = env.map { "\($0.key)=\($0.value)" }
        var pid: pid_t = 0
        let rc = withCStrings(argv) { a in
            withCStrings(envp) { e in posix_spawn(&pid, brew.path, &actions, &attr, a, e) }
        }
        close(writeEnd)
        guard rc == 0 else {
            close(readEnd)
            throw POSIXError(POSIXErrorCode(rawValue: rc) ?? .EIO)
        }
        return (pid, readEnd)
    }
}

extension BrewRunner {
    /// Wide enough that brew never cuts a name or a size.
    static let columns = 200
    static let rows = 50
}

/// A NULL-terminated C string array that lives for the length of `body`.
private func withCStrings<R>(_ strings: [String], _ body: ([UnsafeMutablePointer<CChar>?]) -> R) -> R {
    let pointers = strings.map { strdup($0) } + [nil]
    defer { for p in pointers { free(p) } }
    return body(pointers)
}

/// brew's process group: waits for brew to exit and stops the whole group on cancel.
private final class ProcessGroup: @unchecked Sendable {
    let pid: pid_t
    let grace: Duration
    init(pid: pid_t, grace: Duration) {
        self.pid = pid
        self.grace = grace
    }

    /// Anyone left in the group (brew, or a child it started).
    private var alive: Bool { kill(-pid, 0) == 0 }

    /// SIGINT first (brew and curl clean up their partial downloads), then SIGTERM, then SIGKILL.
    func stop() {
        let grace = self.grace
        Task.detached { [self] in
            for sig in [SIGINT, SIGTERM, SIGKILL] {
                guard alive else { return }
                kill(-pid, sig)
                try? await Task.sleep(for: grace)
            }
        }
    }

    func exitStatus() async -> Int32 {
        await withCheckedContinuation { c in
            DispatchQueue.global().async { [pid] in
                var status: Int32 = 0
                while waitpid(pid, &status, 0) == -1 && errno == EINTR {}
                // WIFEXITED / WEXITSTATUS, WIFSIGNALED → 128 + signal, as a shell reports it.
                let low = status & 0x7f
                c.resume(returning: low == 0 ? (status >> 8) & 0xff : 128 + low)
            }
        }
    }
}

/// Reading brew's output: what failed, in words a person can act on.
public enum BrewOutput {
    public static func clean(_ line: String) -> String {
        var out = ""
        var it = line.makeIterator()
        while let c = it.next() {
            if c == "\u{1B}" {
                // CSI: ESC [ params final-byte(@...~)
                guard it.next() == "[" else { continue }
                while let n = it.next(), !("@"..."~").contains(n) {}
                continue
            }
            out.append(c)
        }
        while out.last?.isWhitespace == true { out.removeLast() }
        return out
    }

    /// `Refusing to load cask <name> from untrusted tap <tap>.` (Homebrew 6+ tap trust).
    public static func untrustedTap(in line: String) -> String? {
        guard let r = line.range(of: " from untrusted tap ") else { return nil }
        let rest = line[r.upperBound...]
        let tap = rest.prefix { !$0.isWhitespace }
        let trimmed = tap.hasSuffix(".") ? tap.dropLast() : tap
        return trimmed.isEmpty ? nil : String(trimmed)
    }

    /// sudo wanted a password and had no way to ask (or the user cancelled the dialog).
    public static func passwordFailed(_ line: String) -> Bool {
        let l = line.lowercased()
        return l.hasPrefix("sudo:")
            && (l.contains("password is required") || l.contains("no askpass") || l.contains("terminal is required")
                || l.contains("incorrect password") || l.contains("askpass"))
    }

    /// The text after `Error: `, Homebrew's own one-line reason.
    public static func error(in line: String) -> String? {
        line.hasPrefix("Error: ") ? String(line.dropFirst(7)) : nil
    }
}

struct FailureReader {
    var untrustedTap: String?
    var passwordFailed = false
    var lastError: String?

    mutating func read(_ line: String) {
        if untrustedTap == nil, let tap = BrewOutput.untrustedTap(in: line) { untrustedTap = tap }
        if BrewOutput.passwordFailed(line) { passwordFailed = true }
        if let e = BrewOutput.error(in: line) { lastError = e }
    }

    func message(token: String, status: Int32, action: BrewJob.Action = .install) -> String {
        if let tap = untrustedTap {
            return "Homebrew does not trust the tap \(tap), so it did not \(action.rawValue) \(token). "
                + "Only if you trust its publisher, run `brew trust \(tap)` in Terminal and try again."
        }
        if passwordFailed { return "\(token) needs your Mac password to \(action.rawValue), and none was given." }
        if let lastError { return lastError }
        return "brew stopped with status \(status) while \(action.doing) \(token)."
    }
}
