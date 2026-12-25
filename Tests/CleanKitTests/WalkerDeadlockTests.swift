import Foundation
import Testing
@testable import CleanKit

// Many callers blocking at once used to deadlock `Walker.measure`: each waited on a
// dispatch group for folder reads queued on the global queue, and once the waiting
// callers held every thread the pool would give, nothing ran the reads (0% CPU, forever).
// Each test fails by timeout on the old Walker instead of hanging the suite.
//
// The timeout is on progress, not on wall time: in a full parallel run other synchronous tests
// can hold every cooperative and dispatch thread for tens of seconds (each blocked on a child
// process), so no caller here starts until one is free. That is a slow start, not a deadlock;
// a deadlock never finishes another caller.

private let callers = 300

private func wideTree() throws -> String {
    let root = NSTemporaryDirectory() + "clm-walk-many-" + UUID().uuidString
    for i in 0..<20 {
        for j in 0..<5 {
            let dir = "\(root)/d\(i)/e\(j)"
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try Data(count: 5000).write(to: URL(fileURLWithPath: dir + "/f"))
        }
    }
    return root
}

private final class Results: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [Measure] = []
    func add(_ m: Measure) { lock.withLock { all.append(m) } }
    var measures: [Measure] { lock.withLock { all } }

    /// Waits for `done` while callers keep finishing. False once no caller has finished for
    /// `stall` seconds: the walk is stuck. False as well after `cap` seconds in all, however slowly
    /// callers trickle in. The `.timeLimit` trait only cancels the test's task, which this blocking
    /// loop never looks at, so the loop has to give up by itself.
    func wait(for done: () -> Bool, stall: TimeInterval = 180, cap: TimeInterval = 600) -> Bool {
        var last = -1, since = Date()
        let end = DispatchTime.now() + cap
        while !done() {
            let now = measures.count
            if now != last { last = now; since = Date() }
            if Date().timeIntervalSince(since) > stall || DispatchTime.now() > end { return false }
            usleep(50_000)
        }
        return true
    }
}

@Test(.timeLimit(.minutes(10))) func walkerDoesNotDeadlockWithManyDispatchCallers() throws {
    let root = try wideTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let expected = Walker.measure(root)
    let results = Results()
    let group = DispatchGroup()
    for _ in 0..<callers {
        DispatchQueue.global(qos: .userInitiated).async(group: group) { results.add(Walker.measure(root)) }
    }
    #expect(results.wait(for: { group.wait(timeout: .now()) == .success }), "Walker.measure deadlocked")
    #expect(results.measures.count == callers)
    #expect(results.measures.allSatisfy { $0 == expected })
}

@Test(.timeLimit(.minutes(10))) func walkerDoesNotDeadlockWithManyTasks() throws {
    let root = try wideTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let expected = Walker.measure(root)
    let results = Results()
    let done = DispatchSemaphore(value: 0)
    Task.detached {
        await withTaskGroup(of: Void.self) { g in
            for _ in 0..<callers { g.addTask { results.add(Walker.measure(root)) } }
        }
        done.signal()
    }
    #expect(results.wait(for: { done.wait(timeout: .now()) == .success }), "Walker.measure deadlocked")
    #expect(results.measures.count == callers)
    #expect(results.measures.allSatisfy { $0 == expected })
}
