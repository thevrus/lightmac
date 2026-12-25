import Foundation
import Testing

@testable import CleanKit

/// `LiveCommand.run` backs every real tool call (git checks, System Data, Maintenance, startup files).
/// These pin the contract callers rely on: the output, or nil on a timeout, with the tool always gone.
@Suite(.serialized) struct LiveCommandRunTests {
    /// A Mac this busy has every shared worker thread blocked. A tool that finished must still be
    /// reported as finished, not as a timeout.
    @Test(.timeLimit(.minutes(1))) func aFinishedToolIsSeenWhenEverySharedThreadIsBlocked() {
        let hold = DispatchSemaphore(value: 0)
        let blockers = 1_000
        for _ in 0..<blockers { DispatchQueue.global().async { hold.wait() } }
        defer { for _ in 0..<blockers { hold.signal() } }
        Thread.sleep(forTimeInterval: 1)  // let the pool grow to its limit

        let start = Date()
        let r = LiveCommand.run(["/bin/echo", "hello"], timeout: 5)
        #expect(r == CommandResult(status: 0, output: "hello\n"))
        #expect(Date().timeIntervalSince(start) < 4)
    }

    /// More than a pipe holds: the tool would stall on a full pipe if nobody read while it ran.
    @Test func outputLargerThanThePipeComesBackWhole() {
        let r = LiveCommand.run(["/bin/sh", "-c", "head -c 300000 /dev/zero | tr '\\000' a"], timeout: 20)
        #expect(r?.status == 0)
        #expect(r?.output.utf8.count == 300_000)
        #expect(r?.output.allSatisfy { $0 == "a" } == true)
    }

    @Test func theExitStatusComesBack() {
        #expect(LiveCommand.run(["/bin/sh", "-c", "printf x; exit 3"], timeout: 5) == CommandResult(status: 3, output: "x"))
    }

    @Test func aSlowToolTimesOutAndIsReaped() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let pidFile = dir + "/pid"
        let start = Date()
        let r = LiveCommand.run(["/bin/sh", "-c", "echo $$ > '\(pidFile)'; exec /bin/sleep 5"], timeout: 1)
        #expect(r == nil)
        #expect(Date().timeIntervalSince(start) < 4)
        let pid = try #require(Int32(try String(contentsOfFile: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
        // kill(pid, 0) still succeeds on a zombie, so this also proves the tool was reaped.
        #expect(kill(pid, 0) != 0)
    }

    /// A tool that closes its output early but keeps running is still bound by the timeout.
    @Test func closingOutputEarlyDoesNotEscapeTheTimeout() {
        let start = Date()
        let r = LiveCommand.run(["/bin/sh", "-c", "exec >&-; exec /bin/sleep 5"], timeout: 1)
        #expect(r == nil)
        #expect(Date().timeIntervalSince(start) < 4)
    }

    /// Something the tool started keeps its output open: the tool's own exit ends the wait.
    @Test(arguments: ["sleep 30", "yes"]) func aChildLeftHoldingTheOutputDoesNotDelayTheResult(left: String) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let pidFile = dir + "/pid"
        let start = Date()
        let r = LiveCommand.run(["/bin/sh", "-c", "echo hi; \(left) & echo $! > '\(pidFile)'"], timeout: 20)
        #expect(Date().timeIntervalSince(start) < 5)
        #expect(r?.status == 0)
        #expect(r?.output.hasPrefix("hi\n") == true)
        if left != "yes" { #expect(r?.output == "hi\n") }
        let pid = try #require(Int32(try String(contentsOfFile: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
        kill(pid, SIGKILL)
    }

    @Test func aMissingToolIsNil() {
        #expect(LiveCommand.run(["/nonexistent/tool"], timeout: 1) == nil)
    }
}
