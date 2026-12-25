import AppKit
import SwiftUI

extension View {
    /// Runs `work` only while this view's window is on screen: not minimized, hidden, fully covered or on another
    /// Space, and its scene not in the background. Leaving cancels the work; coming back starts it again.
    func whileVisible(_ work: @escaping @MainActor () async -> Void) -> some View {
        modifier(WhileVisible(work: work))
    }
}

private struct WhileVisible: ViewModifier {
    var work: @MainActor () async -> Void
    @Environment(\.scenePhase) private var phase
    @State private var onScreen = false

    func body(content: Content) -> some View {
        let visible = onScreen && phase != .background
        content
            .background(WindowWatcher(onScreen: $onScreen))
            .task(id: visible) { if visible { await work() } }
    }
}

/// Follows the window's occlusion state: macOS says when any part of it can be seen.
private struct WindowWatcher: NSViewRepresentable {
    @Binding var onScreen: Bool

    func makeNSView(context: Context) -> Probe {
        let probe = Probe()
        probe.report = { seen in
            // Never during a view update: the next turn of the main loop.
            Task { @MainActor in if onScreen != seen { onScreen = seen } }
        }
        return probe
    }

    func updateNSView(_ probe: Probe, context: Context) {}

    final class Probe: NSView {
        var report: (Bool) -> Void = { _ in }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // A selector observer: macOS drops it with the view.
            NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
            guard let window else { return report(false) }
            NotificationCenter.default.addObserver(
                self, selector: #selector(changed), name: NSWindow.didChangeOcclusionStateNotification, object: window)
            changed()
        }

        @objc private func changed() { report(window?.occlusionState.contains(.visible) ?? false) }
    }
}
