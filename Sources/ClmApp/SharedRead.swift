/// One read at a time: a second caller waits for the read already running instead of starting another. The read is not
/// cancelled when a caller leaves; what it finds is kept for the next visit.
@MainActor
final class SharedRead {
    private var running: Task<Void, Never>?

    func run(_ work: @escaping @MainActor () async -> Void) async {
        if let running { return await running.value }
        let task = Task {
            await work()
            // Cleared by the read itself, so nobody joins a read that has already finished.
            running = nil
        }
        running = task
        await task.value
    }

    /// Reads until `done`: a caller that cleared its state while an older read ran (a reload) reads again after joining
    /// it. `work` must make `done` true.
    func run(until done: @MainActor () -> Bool, _ work: @escaping @MainActor () async -> Void) async {
        while !done() { await run(work) }
    }
}
