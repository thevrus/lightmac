import AppKit
import CleanKit
import Quartz
import SwiftUI

/// Review one by one: one card at a time, ← Trash, → Keep, Space Quick Look, ⌘Z takes the last decision back. Nothing
/// moves here. The Trash button hands the paths marked Trash to the list the deck came from, which asks and moves them
/// the way its own button does.
struct ReviewDeckView: View {
    @State var deck: ReviewDeck
    var title: String
    /// Gets the paths marked Trash. Called once, after the sheet is told to close.
    var onApply: ([String]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var preview = PreviewController()

    var body: some View {
        // ConfirmSheet's layout and surface (`Sheet`): the title over one muted line, the content, the buttons at the foot.
        VStack(alignment: .leading, spacing: Space.group) {
            VStack(alignment: .leading, spacing: Space.line) {
                Text(title).font(Type.heading).foregroundStyle(Look.warmInk).accessibilityAddTraits(.isHeader)
                Text(deck.position.isEmpty ? " " : deck.position).font(Type.small).foregroundStyle(Look.warmMuted).monospacedDigit()
            }

            Group {
                if let state = deck.current { CardFace(state: state) } else { finished }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            decisions
            HStack(spacing: Space.pair) {
                Text(deck.summary).font(Type.small).foregroundStyle(Look.warmMuted).monospacedDigit()
                Spacer()
                // Undo only once there is a decision to take back.
                if deck.canUndo {
                    Button("Undo") { deck.undo() }.quietButton().help("Take back the last decision (⌘Z)")
                }
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                // Return never presses it: a held key could answer for cards nobody read.
                RemoveButton(title: "Move to Trash…") { apply() }.disabled(deck.toTrash.isEmpty)
            }
            .buttonGroup()
            .compactButtons()
        }
        .sheetControls()
        // Panel's inset plus a pair: the one sheet's padding (Look.sheetPadding).
        .panel()
        .padding(Space.pair)
        .frame(width: Look.deck.width, height: Look.deck.height)
        .liquidPanel(radius: Look.sheetRadius, fallback: Look.surface)
        .background(
            KeyCatcher(preview: preview) { key in
                if key == .preview {
                    togglePreview()
                    return true
                }
                return deck.handle(key)
            }
        )
        .onChange(of: deck.index, initial: true) { preview.show(deck.current.map { URL(fileURLWithPath: $0.card.path) }) }
        .onDisappear { preview.close() }
    }

    /// The two decisions as one pair of the app's secondary capsules, their keys in the help; Quick Look a quiet icon.
    private var decisions: some View {
        HStack(spacing: Space.pair) {
            Spacer()
            Button("Trash") { deck.decide(.trash) }
                .decisionPill()
                .help("Mark for the Trash (←)")
            Button("Keep") { deck.decide(.keep) }
                .decisionPill()
                .help("Keep it where it is (→)")
            Button {
                togglePreview()
            } label: {
                Image(systemName: "eye").accessibilityLabel("Quick Look")
            }
            .quietButton()
            .help("Quick Look (Space)")
            Spacer()
        }
        .disabled(deck.current == nil)
    }

    private var finished: some View {
        VStack(spacing: Space.pair) {
            Text(deck.cards.isEmpty ? "Nothing to review" : "All \(itemCount(deck.cards.count)) reviewed").font(Type.card)
                .foregroundStyle(Look.warmInk)
            if !deck.cards.isEmpty {
                Text(deck.toTrash.isEmpty ? "Everything stays where it is." : "Move to Trash asks once more and names each item.")
                    .foregroundStyle(Look.cleanMuted)
            }
        }
        .multilineTextAlignment(.center)
    }

    private func togglePreview() {
        guard deck.current != nil else { return }
        preview.toggle()
    }

    private func apply() {
        let paths = deck.toTrash.map(\.path)
        preview.close()
        dismiss()
        onApply(paths)
    }
}

private struct CardFace: View {
    var state: ReviewDeck.CardState

    var body: some View {
        let card = state.card
        VStack(spacing: Space.item) {
            FileIcon(path: card.path, size: Look.deckIcon)
            Text(card.name).font(Type.card).foregroundStyle(Look.warmInk).lineLimit(2).multilineTextAlignment(.center)
            Text(card.bytes.bytesText).font(Type.fact).foregroundStyle(Look.warmInk).monospacedDigit()
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Space.item, verticalSpacing: Space.pair) {
                row("Where", card.place)
                row("Why", card.why)
                row("Changed", card.changed.map { $0.formatted(.relative(presentation: .named)) } ?? "Not known")
            }
            .padding(.top, Space.pair)
            Text(state.decision == .trash ? "Marked for the Trash" : " ")
                .foregroundStyle(Look.cleanMuted)
                .accessibilityHidden(state.decision != .trash)
        }
        // On the sheet's own surface: no second slab under the card.
        .frame(maxWidth: Look.deckCard)
        .accessibilityElement(children: .combine)
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(Look.cleanMuted).gridColumnAlignment(.trailing)
            Text(value).foregroundStyle(Look.warmInk).lineLimit(3).truncationMode(.middle).textSelection(.enabled)
        }
    }
}

// MARK: Quick Look

/// The Quick Look panel's controller for the deck: one file, the card on screen. It sits in the window's responder
/// chain while the deck is open, which is where the panel looks for a controller.
@MainActor final class PreviewController: NSResponder, @preconcurrency QLPreviewPanelDataSource, @preconcurrency QLPreviewPanelDelegate {
    private var url: URL?
    /// Keys pressed while the panel itself is key go to the deck too.
    var onKey: ((NSEvent) -> Bool)?

    func show(_ url: URL?) {
        self.url = url
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible else { return }
        if url == nil { panel.orderOut(nil) } else { panel.reloadData() }
    }

    func toggle() {
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible { panel.orderOut(nil) } else if url != nil { panel.makeKeyAndOrderFront(nil) }
    }

    func close() {
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible else { return }
        panel.orderOut(nil)
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        // Quick Look calls its controller on the main thread; AppKit does not say so to Swift.
        MainActor.assumeIsolated {
            panel.dataSource = self
            panel.delegate = self
        }
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            panel.dataSource = nil
            panel.delegate = nil
        }
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { url == nil ? 0 : 1 }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! { url as NSURL? }

    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard let event, event.type == .keyDown else { return false }
        return onKey?(event) ?? false
    }
}

// MARK: Keys

/// Delivers the deck's keys while its window is key, wherever focus sits in it. Leaves keys alone when a text field is
/// editing or a sheet is up; `DeckKey.of` decides which keys and modifiers count.
/// Adapted from Tidy's `KeyCatcher` (MIT, Sources/Tidy/Cleanup/Deck.swift).
private struct KeyCatcher: NSViewRepresentable {
    var preview: PreviewController
    let handler: (DeckKey) -> Bool

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.preview = preview
        view.handler = handler
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) { view.handler = handler }

    static func dismantleNSView(_ view: CatcherView, coordinator: ()) { view.stop() }

    final class CatcherView: NSView {
        var handler: ((DeckKey) -> Bool)?
        var preview: PreviewController?
        private var monitor: Any?
        private weak var host: NSWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard let window else { return }
            host = window
            if let preview {
                // The Quick Look panel finds its controller up the key window's responder chain.
                preview.nextResponder = window.nextResponder
                window.nextResponder = preview
                preview.onKey = { [weak self] event in self?.handle(event) ?? false }
            }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, event.window === window, window.isKeyWindow, window.attachedSheet == nil,
                    !(window.firstResponder is NSText)
                else { return event }
                return self.handle(event) ? nil : event
            }
        }

        func handle(_ event: NSEvent) -> Bool {
            guard let key = DeckKey.of(keyCode: event.keyCode, modifiers: event.modifierFlags, isRepeat: event.isARepeat) else {
                // A held deck key is swallowed, so a repeat never reaches a focused button either.
                return event.isARepeat && DeckKey.of(keyCode: event.keyCode, modifiers: event.modifierFlags, isRepeat: false) != nil
            }
            return handler?(key) ?? false
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            if let preview, let host, host.nextResponder === preview { host.nextResponder = preview.nextResponder }
            preview?.onKey = nil
            host = nil
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
