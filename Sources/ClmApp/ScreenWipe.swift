import AppKit
import SwiftUI

/// Every screen black, so smudges show and can be wiped. Holding Esc for a second ends it; other keys and clicks do
/// nothing, so wiping the keyboard and the trackpad is safe too. It also ends itself: nobody is stranded on a black
/// screen because Esc did nothing (a disconnected keyboard, another window taking key), and the cursor hides so it
/// cannot smudge the reading.
@MainActor
final class ScreenWipe {
    static let shared = ScreenWipe()
    private var windows: [NSWindow] = []
    private var limit: Task<Void, Never>?
    private var cursorHidden = false
    nonisolated static let hold: TimeInterval = 1
    /// How long the black screens stay up without Esc. Long enough to wipe a MacBook, short enough to never trap.
    nonisolated static let limitSeconds: TimeInterval = 120

    private final class Sheet: NSWindow {
        override var canBecomeKey: Bool { true }
        private var escSince: Date?
        override func keyDown(with event: NSEvent) {
            guard event.keyCode == 53 else { return }
            if !event.isARepeat { escSince = Date() }
            if let since = escSince, Date().timeIntervalSince(since) >= ScreenWipe.hold { ScreenWipe.shared.stop() }
        }
        override func keyUp(with event: NSEvent) { if event.keyCode == 53 { escSince = nil } }
        override func mouseDown(with event: NSEvent) {}
        override func rightMouseDown(with event: NSEvent) {}
    }

    func start() {
        guard windows.isEmpty else { return }
        windows = NSScreen.screens.map { screen in
            let w = Sheet(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.level = .screenSaver
            w.backgroundColor = .black
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let hint = NSTextField(labelWithString: "Hold Esc to finish")
            hint.textColor = .init(white: 1, alpha: 0.6)
            hint.sizeToFit()
            hint.setFrameOrigin(NSPoint(x: (screen.frame.width - hint.frame.width) / 2, y: 48))
            w.contentView?.addSubview(hint)
            w.setFrame(screen.frame, display: true)
            w.orderFrontRegardless()
            // The hint would hide a smudge: it goes once it was read.
            Task { [weak hint] in
                try? await Task.sleep(for: .seconds(4))
                hint?.isHidden = true
            }
            return w
        }
        NSApp.activate()
        windows.first?.makeKey()
        NSCursor.hide()
        cursorHidden = true
        limit = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.limitSeconds))
            if !Task.isCancelled { self?.stop() }
        }
    }

    func stop() {
        limit?.cancel()
        limit = nil
        if cursorHidden { NSCursor.unhide(); cursorHidden = false }
        windows.forEach { $0.close() }
        windows = []
    }
}
