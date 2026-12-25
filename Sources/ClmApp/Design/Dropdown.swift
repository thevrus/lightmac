import AppKit
import SwiftUI

// Choosing one value of a few. The closed control is a pill: a warm capsule with the chosen value's symbol, its
// name and up-and-down chevrons. A click opens a glass card over it: one row per value, its symbol and name, a salmon
// check on the chosen one, a warm track on the row under the pointer or the keys. The arrows, Return, Space, Esc and
// typing a name work in it; a click outside closes it. The card floats in its own small window, so it can reach past
// the edge of the window it opens from.

extension EnvironmentValues {
    /// In a page's header: controls there are the header's own buttons, in its glass (`HeaderButtonStyle`).
    @Entry var inToolbar = false
}

/// One of a few values, shown as the chosen one with its symbol and up-and-down chevrons. A click opens the card of all.
/// `title` is read aloud and names the card; the control itself shows only the value. `help` is the tooltip, the
/// title when there is none.
struct Dropdown<Value: Hashable>: View {
    var title: String
    @Binding var selection: Value
    var values: [Value]
    var help: String?
    /// What stands for it in a page's header, where it is a symbol only.
    var toolbarSymbol: String
    var name: (Value) -> String
    var symbol: (Value) -> String?

    init(
        _ title: String, selection: Binding<Value>, of values: [Value], help: String? = nil,
        toolbarSymbol: String = "chevron.up.chevron.down", name: @escaping (Value) -> String,
        symbol: @escaping (Value) -> String? = { _ in nil }
    ) {
        self.title = title
        _selection = selection
        self.values = values
        self.help = help
        self.toolbarSymbol = toolbarSymbol
        self.name = name
        self.symbol = symbol
    }

    @State private var anchor = DropdownAnchor()
    @State private var hovering = false
    @State private var open = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.inToolbar) private var inToolbar
    @Environment(\.inSettingsCard) private var inCard

    var body: some View {
        Group {
            // In the header, its symbol alone, a button like the ones beside it: the words are in its help and its card.
            if inToolbar {
                Button(action: show) {
                    Image(systemName: toolbarSymbol).background(DropdownAnchorView(anchor: anchor, open: show))
                }
                .buttonStyle(HeaderButtonStyle())
                .environment(\.headerIcon, true)
            } else {
                pill
            }
        }
        // Its capsule reaches into the row's own room, so a dropdown's row is as tall as a switch's.
        .padding(.vertical, inCard ? -Space.line : 0)
        .onHover { hovering = $0 }
        .onKeyPress(keys: [.downArrow, .upArrow, .space, .return]) { _ in
            show()
            return .handled
        }
        .help(help ?? title)
        // VoiceOver hears one pop-up button: its name and the value. VO-Space opens the same card a click opens.
        .accessibilityElement(children: .ignore)
        .accessibilityRepresentation {
            Picker(title, selection: $selection) {
                ForEach(values, id: \.self) { Text(name($0)).tag($0) }
            }
            .pickerStyle(.menu)
        }
        .accessibilityLabel(title)
        .accessibilityValue(name(selection))
        .accessibilityAction { show() }
    }

    private var pill: some View {
        Button(action: show) {
            HStack(spacing: Space.pair) {
                if let symbol = symbol(selection) {
                    Image(systemName: symbol).foregroundStyle(Look.warmMuted).imageScale(.medium)
                        .frame(width: DropdownCard.symbolWidth)
                }
                Text(name(selection)).font(Type.body).foregroundStyle(Look.warmInk).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(Type.mark).foregroundStyle(Look.warmMuted)
            }
            .padding(.horizontal, inCard ? Space.item : Space.pair)
            .padding(.vertical, Space.line)
            .modifier(DropdownGround(pill: hovering && !open ? Look.warmTrack : Look.warmSheetPill))
            .contentShape(Capsule())
            .background(DropdownAnchorView(anchor: anchor, open: show))
        }
        // This style also dims it when it is off: dimming it here as well made it unreadable.
        .buttonStyle(.plain)
    }

    private func show() {
        guard isEnabled, !open, let view = anchor.view else { return }
        let rows = values.map { DropdownList.Row(name: name($0), symbol: symbol($0)) }
        let values = values
        let title = title
        let selection = $selection
        let name = name
        // The card takes the pointer's comings and goings, so the box would stay lit after it closes.
        hovering = false
        open = true
        DropdownPopover.open(
            title: title, rows: rows, chosen: values.firstIndex(of: selection.wrappedValue), over: view, below: inToolbar
        ) { picked in
            #if DEBUG
                if Demo.active { print("CLM_PICKED \(title): \(picked.map { name(values[$0]) } ?? "nothing")") }
            #endif
            if let picked { selection.wrappedValue = values[picked] }
            hovering = false
            open = false
        }
    }
}

/// What a dropdown stands on. In a Settings card: Liquid Glass, as the buttons there. On a page: a pill, a warm
/// capsule, warmer under the pointer; while the card is open its chosen row covers it.
private struct DropdownGround: ViewModifier {
    var pill: Color
    @Environment(\.inSettingsCard) private var inCard

    func body(content: Content) -> some View {
        if inCard {
            content.frame(minHeight: Look.compactPillHeight).liquidCapsule(fallback: Look.track, edge: .clear)
        } else {
            content.background { Capsule().fill(pill) }
        }
    }
}

@MainActor @Observable final class DropdownList {
    struct Row: Equatable {
        var name: String
        var symbol: String?
    }

    enum Key: Equatable {
        case up, down, home, end, pick, space, close
        case type(String)
    }

    enum Outcome: Equatable {
        case stay, pick(Int), close
    }

    let rows: [Row]
    let chosen: Int?
    var lit: Int?
    @ObservationIgnored private var typed = ""
    @ObservationIgnored private var typedAt = Date.distantPast

    static let typingPause: TimeInterval = 1

    init(rows: [Row], chosen: Int?) {
        self.rows = rows
        self.chosen = chosen.flatMap { rows.indices.contains($0) ? $0 : nil }
        lit = self.chosen
    }

    func press(_ key: Key, at now: Date = .now) -> Outcome {
        guard !rows.isEmpty else { return .close }
        switch key {
        case .down: lit = min((lit ?? -1) + 1, rows.count - 1)
        case .up: lit = max((lit ?? rows.count) - 1, 0)
        case .home: lit = 0
        case .end: lit = rows.count - 1
        case .pick: return lit.map(Outcome.pick) ?? .close
        // A space between typed letters is part of a name; on its own it picks, as in every macOS pop-up.
        case .space: return typing(at: now) ? type(" ", at: now) : press(.pick, at: now)
        case .close: return .close
        case .type(let text): return type(text, at: now)
        }
        return .stay
    }

    private func typing(at now: Date) -> Bool { !typed.isEmpty && now.timeIntervalSince(typedAt) < Self.typingPause }

    private func type(_ text: String, at now: Date) -> Outcome {
        typed = typing(at: now) ? typed + text : text
        typedAt = now
        let wanted = typed.lowercased()
        let whole = rows.firstIndex { $0.name.lowercased().hasPrefix(wanted) }
        let word = rows.firstIndex { $0.name.lowercased().split(separator: " ").contains { $0.hasPrefix(wanted) } }
        if let hit = whole ?? word { lit = hit }
        return .stay
    }

    static func key(code: UInt16, characters: String?, modifiers: NSEvent.ModifierFlags) -> Key? {
        if modifiers.contains(.command) { return nil }
        switch code {
        case 125: return .down
        case 126: return .up
        case 115, 116: return .home
        case 119, 121: return .end
        case 36, 76: return .pick
        case 49: return .space
        case 53: return .close
        default: break
        }
        guard let characters, !characters.isEmpty,
            characters.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.union(.punctuationCharacters).contains($0) })
        else { return nil }
        return .type(characters)
    }
}

struct DropdownCard: View {
    var list: DropdownList
    var title: String
    var pick: (Int) -> Void

    static let symbolWidth: CGFloat = Space.group + Space.line

    var body: some View {
        let symbols = list.rows.contains { $0.symbol != nil }
        VStack(spacing: 0) {
            ForEach(list.rows.indices, id: \.self) { index in
                row(index, symbols: symbols)
            }
        }
        .padding(Space.line)
        // A floating card: glass over the window, raised by the shadow macOS gives a window.
        .floatingCard()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private func row(_ index: Int, symbols: Bool) -> some View {
        let row = list.rows[index]
        let chosen = index == list.chosen
        return HStack(spacing: Space.pair) {
            if symbols {
                Image(systemName: row.symbol ?? "circle").foregroundStyle(Look.warmMuted).imageScale(.medium)
                    .opacity(row.symbol == nil ? 0 : 1)
                    .frame(width: Self.symbolWidth)
            }
            Text(row.name).font(Type.body).lineLimit(1)
            Spacer(minLength: Space.section)
            Image(systemName: "checkmark").font(Type.menuCheck).foregroundStyle(chosen ? Look.warmAccent : Color.clear)
        }
        .foregroundStyle(Look.warmInk)
        .padding(.horizontal, Space.pair)
        .padding(.vertical, Space.pair)
        .background {
            // Concentric with the card: its corner less the room between them.
            RoundedRectangle(cornerRadius: Look.cardRadius - Space.line, style: .continuous)
                .fill(list.lit == index ? Look.warmTrack : .clear)
        }
        .contentShape(Rectangle())
        .onHover { inside in if inside { list.lit = index } }
        .onTapGesture { pick(index) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.name)
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { pick(index) }
    }
}

/// The card's window: it takes the keys while open and hands each to the list first.
final class DropdownPanel: NSPanel {
    var onKey: (NSEvent) -> Bool = { _ in false }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKey(event) { return }
        super.sendEvent(event)
    }
}

@MainActor final class DropdownPopover {
    private(set) static var shown: DropdownPopover?

    let list: DropdownList
    let panel: DropdownPanel
    private weak var parent: NSWindow?
    private var monitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var done: ((Int?) -> Void)?

    /// Opens over `view` and returns at once. `done` gets the index picked, or nil when the card closed without one.
    @discardableResult
    static func open(
        title: String, rows: [DropdownList.Row], chosen: Int?, over view: NSView, below: Bool = false, done: @escaping (Int?) -> Void
    ) -> DropdownPopover? {
        shown?.close(picking: nil)
        guard let window = view.window else {
            done(nil)
            return nil
        }
        let popover = DropdownPopover(title: title, rows: rows, chosen: chosen, done: done)
        shown = popover
        popover.show(over: view, in: window, below: below)
        return popover
    }

    private init(title: String, rows: [DropdownList.Row], chosen: Int?, done: @escaping (Int?) -> Void) {
        list = DropdownList(rows: rows, chosen: chosen)
        self.done = done
        panel = DropdownPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = true
        panel.animationBehavior = .utilityWindow
        panel.setAccessibilityTitle(title)
        let card = NSHostingView(rootView: DropdownCard(list: list, title: title) { [weak self] in self?.close(picking: $0) })
        panel.contentView = card
        panel.onKey = { [weak self] event in self?.key(event) ?? false }
    }

    /// Where the card goes: the chosen row's words on the control's words, kept on the screen. A card that would run past
    /// the window's right edge lines up with the control's right edge instead, its check where the chevrons were.
    static func frame(card: CGSize, rows: Int, chosen: Int?, control: NSRect, window: NSRect, screen: NSRect) -> NSRect {
        let width = max(card.width, control.width + 2 * Space.line)
        let rowHeight = rows > 0 ? (card.height - 2 * Space.line) / CGFloat(rows) : 0
        // Screen space counts up from the bottom. The chosen row's middle sits on the control's middle.
        let fromTop = Space.line + rowHeight * (CGFloat(chosen ?? 0) + 0.5)
        var top = chosen == nil ? control.minY : control.midY + fromTop
        top = min(top, screen.maxY)
        top = max(top, screen.minY + card.height)
        var x = control.minX - Space.line
        if x + width > window.maxX { x = control.maxX + Space.line - width }
        x = min(x, screen.maxX - width)
        x = max(x, screen.minX)
        return NSRect(x: x, y: top - card.height, width: width, height: card.height)
    }

    /// `below`: under a symbol, as a toolbar's menu opens; otherwise the chosen row over the control's words.
    private func show(over view: NSView, in window: NSWindow, below: Bool) {
        parent = window
        let control = window.convertToScreen(view.convert(view.bounds, to: nil))
        let screen = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? control.insetBy(dx: -2000, dy: -2000)
        panel.appearance = window.effectiveAppearance
        let size = panel.contentView?.fittingSize ?? .zero
        let frame = Self.frame(
            card: size, rows: list.rows.count, chosen: below ? nil : list.chosen,
            control: below ? control.insetBy(dx: 0, dy: -Space.item) : control, window: window.frame, screen: screen)
        panel.setFrame(frame, display: true)
        window.addChildWindow(panel, ordered: .above)
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()

        // A click anywhere else in the app closes the card and does nothing more, as a click outside a menu does.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            guard let self, event.window !== self.panel else { return event }
            self.close(picking: nil)
            return nil
        }
        let center = NotificationCenter.default
        // Another app, another window or the parent going away takes the keys from the card: it closes.
        observers.append(
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.close(picking: nil) }
            })
        observers.append(
            center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.close(picking: nil) }
            })
    }

    private func key(_ event: NSEvent) -> Bool {
        guard let key = DropdownList.key(code: event.keyCode, characters: event.charactersIgnoringModifiers, modifiers: event.modifierFlags)
        else {
            // Tab would move the focus behind the card; the card keeps it.
            return event.keyCode == 48
        }
        switch list.press(key) {
        case .stay: break
        case .pick(let index): close(picking: index)
        case .close: close(picking: nil)
        }
        return true
    }

    func close(picking index: Int?) {
        guard let done else { return }
        self.done = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        if Self.shown === self { Self.shown = nil }
        // The keys go back to the window the card opened from, so its control keeps the focus ring.
        if NSApp.isActive, let parent, parent.isVisible { parent.makeKey() }
        done(index)
    }
}

@MainActor final class DropdownAnchor {
    weak var view: NSView?
}

private struct DropdownAnchorView: NSViewRepresentable {
    var anchor: DropdownAnchor
    var open: () -> Void
    func makeNSView(context: Context) -> DropdownAnchorNSView {
        let view = DropdownAnchorNSView()
        #if DEBUG
            DropdownAnchorNSView.all.add(view)
        #endif
        return view
    }
    func updateNSView(_ view: DropdownAnchorNSView, context: Context) {
        anchor.view = view
        view.open = open
    }
}

final class DropdownAnchorNSView: NSView {
    override var isFlipped: Bool { true }
    var open: () -> Void = {}
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    #if DEBUG
        /// Every control on screen, so `CLM_DEMO` can open one without a click, for screenshots and key checks.
        static let all = NSHashTable<DropdownAnchorNSView>.weakObjects()
        static func openFirst() {
            all.allObjects.filter { $0.window?.isVisible == true }.min {
                $0.convert($0.bounds, to: nil).maxY > $1.convert($1.bounds, to: nil).maxY
            }?.open()
        }
    #endif
}
