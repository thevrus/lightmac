import AppKit
import Testing

/// Tests run side by side in one process, which has one mouse: a click sent to one window between another's press and
/// release loses that one. A test that sends mouse events waits here for the one before it.
struct ClicksAlone: TestTrait, TestScoping {
    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        await Turn.shared.take()
        do {
            try await function()
        } catch {
            await Turn.shared.pass()
            throw error
        }
        await Turn.shared.pass()
    }

    private actor Turn {
        static let shared = Turn()
        private var taken = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func take() async {
            guard taken else {
                taken = true
                return
            }
            await withCheckedContinuation { waiting.append($0) }
        }

        /// Straight to the next in line, so nobody slips in between.
        func pass() {
            if waiting.isEmpty { taken = false } else { waiting.removeFirst().resume() }
        }
    }
}

/// A click in a window, wherever the window is. Only in a test marked `.clicksAlone`.
@MainActor func click(_ window: NSWindow, at point: NSPoint, count: Int = 1) async throws {
    for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = NSEvent.mouseEvent(
            with: kind, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1)
        window.sendEvent(try #require(event))
        try await Task.sleep(for: .milliseconds(30))
    }
}

extension Trait where Self == ClicksAlone {
    static var clicksAlone: Self { Self() }
}
