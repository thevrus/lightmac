import Foundation
import Observation

/// Waits until `condition` holds, woken by each change Observation reports on what it reads, never by a clock.
/// `limit` only ends a wait that would never end, so a bug fails the test instead of hanging it. A busy Mac can take
/// more than ten seconds for a short wait, so it is a minute.
@MainActor func whenObserved(limit: Duration = .seconds(60), _ condition: @escaping @MainActor () -> Bool) async {
    let deadline = ContinuousClock.now + limit
    while !condition(), ContinuousClock.now < deadline {
        await withCheckedContinuation { (woken: CheckedContinuation<Void, Never>) in
            let once = Once(woken)
            withObservationTracking {
                _ = condition()
            } onChange: {
                once.resume()
            }
            Task { @MainActor in
                try? await Task.sleep(until: deadline, clock: .continuous)
                once.resume()
            }
        }
    }
}

private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?
    init(_ continuation: CheckedContinuation<Void, Never>) { self.continuation = continuation }
    func resume() {
        lock.lock()
        let c = continuation
        continuation = nil
        lock.unlock()
        c?.resume()
    }
}
