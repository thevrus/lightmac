import Darwin
import Dispatch
import Foundation

public struct CommandResult: Sendable, Equatable {
    public var status: Int32
    public var output: String
    public init(status: Int32, output: String) {
        self.status = status
        self.output = output
    }
}

/// Runs an external tool with a time limit and returns its output, or nil when it could not run
/// or ran out of time. Tests swap in a fake; nothing here ever runs a command that changes the disk.
public struct CommandRunner: Sendable {
    public var run: @Sendable (_ argv: [String], _ timeout: TimeInterval) -> CommandResult?
    public init(_ run: @escaping @Sendable ([String], TimeInterval) -> CommandResult?) { self.run = run }

    public static let none = CommandRunner { _, _ in nil }
    public static let live = CommandRunner { argv, timeout in LiveCommand.run(argv, timeout: timeout) }
}

enum LiveCommand {
    /// Where tools live when a GUI app's PATH is bare. `git` is never taken from /usr/bin without
    /// the developer tools: Apple's shim opens an installer prompt when they are missing.
    static func resolve(_ name: String) -> String? {
        if name.contains("/") { return FileManager.default.isExecutableFile(atPath: name) ? name : nil }
        var dirs = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        dirs += Paths.homebrewPrefixes.map { $0 + "/bin" } + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        for d in dirs {
            let p = d + "/" + name
            guard FileManager.default.isExecutableFile(atPath: p) else { continue }
            if p == "/usr/bin/" + name, ["git", "xcrun", "clang", "make"].contains(name), !hasDeveloperTools { continue }
            return p
        }
        return nil
    }

    static var hasDeveloperTools: Bool { DeveloperTools.installed }

    /// The environment for one read-only command. Brew never reports these runs to its analytics,
    /// and does not self-update for a query unless the user chose otherwise.
    static func environment(for argv: [String], base: [String: String]) -> [String: String] {
        var env = base
        // Set when we run from a git hook or alias: they would make git answer for that repository, not the one asked about.
        for name in [
            "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES",
            "GIT_NAMESPACE", "GIT_PREFIX", "GIT_CEILING_DIRECTORIES",
        ] { env[name] = nil }
        env["GIT_OPTIONAL_LOCKS"] = "0"  // reading git state must not write to the repository
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["LC_ALL"] = "C"
        let tool = argv.first.map { ($0 as NSString).lastPathComponent }
        if tool == "git" {
            // A partial clone would fetch what it lacks: no network, and no program its settings name for that. Git before
            // 2.45 does not know the first one; allowing no protocol stops it there. Not for brew, whose own git fetches.
            env["GIT_NO_LAZY_FETCH"] = "1"
            env["GIT_ALLOW_PROTOCOL"] = "none"
        }
        if tool == "brew" {
            env["HOMEBREW_NO_ANALYTICS"] = "1"
            if env["HOMEBREW_NO_AUTO_UPDATE"] == nil { env["HOMEBREW_NO_AUTO_UPDATE"] = "1" }
        }
        return env
    }

    static func run(_ argv: [String], timeout: TimeInterval) -> CommandResult? {
        guard let name = argv.first, let exe = resolve(name) else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = Array(argv.dropFirst())
        p.environment = environment(for: argv, base: ProcessInfo.processInfo.environment)
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        // Read on this thread, never by a block queued on a shared pool: with the pool's threads
        // all busy or blocked (a loaded Mac, many callers at once) that block may not start until
        // long after the tool has exited, and the command would look like a timeout.
        let deadline = uptime() + timeout
        guard let output = readToEnd(pipe.fileHandleForReading.fileDescriptor, of: p, deadline: deadline) else {
            stop(p)
            return nil
        }
        // End of output is not the end of the tool: one that closes its output and keeps running
        // is still bound by the deadline.
        while p.isRunning {
            if uptime() >= deadline {
                stop(p)
                return nil
            }
            usleep(2_000)
        }
        p.waitUntilExit()
        return CommandResult(status: p.terminationStatus, output: String(decoding: output, as: UTF8.self))
    }

    /// Ends a tool that ran past its deadline. One that ignores SIGTERM is killed and reaped,
    /// never left running.
    private static func stop(_ p: Process) {
        p.terminate()
        let grace = uptime() + 2
        while p.isRunning && uptime() < grace { usleep(10_000) }
        if p.isRunning { kill(p.processIdentifier, SIGKILL) }
        p.waitUntilExit()
    }

    /// Seconds on a clock that stops while the Mac sleeps and ignores changes to the system time,
    /// so a nap in the middle of a command does not count against its timeout.
    private static func uptime() -> TimeInterval { TimeInterval(DispatchTime.now().uptimeNanoseconds) / 1e9 }

    /// Everything written to `fd` until end of file or until `p` has exited and the pipe is empty
    /// (something it started may hold the pipe open for much longer). nil when the deadline passes
    /// first or the pipe fails.
    /// Reading while the tool runs keeps a full pipe from stalling it.
    private static func readToEnd(_ fd: Int32, of p: Process, deadline: TimeInterval) -> Data? {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        // What the tool left unread when it exited fits in the pipe, which is never larger than
        // this. Anything past it comes from a process still writing, which must not hold us here.
        var leftover = 64 * 1024
        while true {
            // Asked before the poll: an empty pipe after the exit means everything has been read.
            let exited = !p.isRunning
            let left = deadline - uptime()
            if !exited && left <= 0 { return nil }
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            // Short waits, so an exit that leaves the pipe open is noticed.
            let ready = poll(&pfd, 1, exited ? 0 : Int32((min(left, 0.05) * 1000).rounded(.up)))
            if ready < 0 && (errno == EINTR || errno == EAGAIN) { continue }
            if ready < 0 { return nil }  // never a truncated output passed off as the whole
            if ready == 0 {
                if exited { return data }
                continue
            }
            // Readable, or hung up (the tool closed its end): read either way.
            let n = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
            if n < 0 && (errno == EINTR || errno == EAGAIN) { continue }
            if n < 0 { return nil }
            if n == 0 { return data }
            data.append(contentsOf: buffer[0..<n])
            if exited {
                leftover -= n
                if leftover <= 0 { return data }
            }
        }
    }
}
