import AppKit
import SwiftUI

// The Settings window's look, laid out like System Settings: a full-height sidebar of tiles with a search field over
// it, and the page's rows in rounded cards. The whole window is the app's glass, smoked. Liquid Glass is every piece that
// floats or presses: the sidebar's panel, Back and Forward, and in the cards each button and dropdown. Glass never lies
// on glass, so the cards under those, and the search field and the lit row on the sidebar, are fills. What the pages hold is in SettingsView.swift
// and HelperSettingsView.swift; every size and colour is a `Look` token.

/// A page's row in the sidebar. `terms` are the names of the settings on the page, so searching for one finds it.
struct SettingsItem<ID: Hashable>: Identifiable {
    var id: ID
    var title: String
    var symbol: String
    var tint: Tint
    var terms: [String] = []
    /// A quiet word at the row's right edge (the main window's sidebar shows what Clean would free there).
    var detail: String? = nil

    func matches(_ words: String) -> Bool {
        ([title] + terms).contains { $0.localizedStandardContains(words) }
    }
}

/// A row at the sidebar's foot: something the app asks of the person, which leads out of the page.
struct SidebarFootRow: Identifiable {
    var title: String
    var symbol: String
    var tint: Tint
    var help = ""
    var action: () -> Void
    var id: String { title }
}

/// What a sidebar search finds beyond pages (the main window's apps): a row of its own, opening
/// wherever its action opens. Settings searches pages only, so it never draws these.
struct SidebarExtra: Identifiable {
    var id: String
    var title: String
    var symbol: String
    var tint: Tint
    var detail = ""
    var action: () -> Void
}

extension Notification.Name {
    /// Asks the main window's sidebar search for the keys: the header posts it (⌘F) where a page has
    /// no search field of its own to take them.
    static let clmFocusSidebarSearch = Notification.Name("clmFocusSidebarSearch")
}

struct SettingsItemGroup<ID: Hashable>: Identifiable {
    var title = ""
    var items: [SettingsItem<ID>]
    var id: ID? { items.first?.id }
}

/// The page shown and the pages been to, as a browser keeps them: a new page clears what was ahead.
struct SettingsTrail<ID: Hashable> {
    private(set) var page: ID
    private(set) var back: [ID] = []
    private(set) var ahead: [ID] = []

    init(_ page: ID) { self.page = page }

    mutating func go(_ next: ID) {
        guard next != page else { return }
        back.append(page)
        ahead = []
        page = next
    }

    mutating func goBack() {
        guard let last = back.popLast() else { return }
        ahead.append(page)
        page = last
    }

    mutating func goForward() {
        guard let next = ahead.popLast() else { return }
        back.append(page)
        page = next
    }
}

/// The header's three pieces, as a Mac toolbar sets them: Back and Forward, the page's name right after them, and the
/// page's controls at the far edge. The name starts at the same place whatever the controls do.
private struct HeaderRow: Layout {
    var gap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let natural = sizes.map(\.width).reduce(0, +) + gap * 2
        return CGSize(
            width: proposal.replacingUnspecifiedDimensions(by: CGSize(width: natural, height: 0)).width,
            height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let steps = subviews[0].sizeThatFits(.unspecified)
        let titleNatural = subviews[1].sizeThatFits(.unspecified).width
        // The trailing edge never covers Back and Forward: it is capped to the room the title's
        // minimum leaves beside the steps, and squeezed inside that cap.
        let titleMinimum = min(titleNatural, Look.headerTitleMinimum)
        let trailingCap = max(0, bounds.width - steps.width - gap * 2 - titleMinimum)
        let trailingNatural = subviews[2].sizeThatFits(.unspecified).width
        var trailing = min(trailingNatural, trailingCap)
        // Still too narrow with its search opened: the title steps aside, and comes back as the search folds.
        if subviews[2].sizeThatFits(ProposedViewSize(width: trailing, height: nil)).width > trailing {
            trailing = min(trailingNatural, max(0, bounds.width - steps.width - gap))
        }
        // A title too long for the room left is cut with an ellipsis, never laid over the controls.
        let room = max(0, bounds.width - steps.width - trailing - gap * 2)
        let title = min(titleNatural, room)
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: .unspecified)
        subviews[1].place(
            at: CGPoint(x: bounds.minX + steps.width + gap, y: bounds.midY), anchor: .leading,
            proposal: ProposedViewSize(width: title, height: nil))
        subviews[2].place(
            at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: ProposedViewSize(width: trailing, height: nil))
    }
}

struct SettingsShell<ID: Hashable, Page: View>: View {
    var groups: [SettingsItemGroup<ID>]
    /// Pages with no row of their own (About, under General): search finds them.
    var hidden: [SettingsItem<ID>]
    @Binding var trail: SettingsTrail<ID>
    /// The sidebar row lit for the page shown.
    var lit: ID
    var title: String
    /// What stands at the header's right edge (the main window's page controls). Settings has none.
    var trailing: AnyView? = nil
    /// Back and Forward from outside (the main window's own history); nil keeps this shell's trail.
    var history: (canBack: Bool, canForward: Bool, back: () -> Void, forward: () -> Void)? = nil
    /// A row was chosen, to act on every time; nil keeps the trail's own walk, as Settings does.
    var choose: ((ID) -> Void)? = nil
    /// Whether the header's trailing edge folds (search to its icon, tabs to small words) beside a panel this wide.
    /// Asked with the width under the pointer too, so nothing is pushed out of the header while the edge is dragged.
    var trailingFolds: ((CGFloat) -> Bool)? = nil
    /// The panel's width, dragged at its right edge (the main window only); nil keeps the standard width.
    var sidebarWidth: Binding<CGFloat>? = nil
    /// Clamps a dragged width to what the window beside the panel can spare; the binding's owner sets it.
    var widthClamp: ((CGFloat) -> CGFloat)? = nil
    /// The panel foot's rows (the main window's Disk Access); Settings has none.
    var sidebarFoot: [SidebarFootRow] = []
    /// What the sidebar search finds beyond pages; nil searches pages only, as Settings does.
    var sidebarExtras: ((String) -> [SidebarExtra])? = nil
    @ViewBuilder var content: () -> Page
    @State private var dragStart: CGFloat?
    /// The width under the pointer while the edge is dragged; saved to the binding when it ends.
    @State private var liveWidth: CGFloat?

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(
                groups: groups, hidden: hidden, page: trail.page, home: lit,
                foot: sidebarFoot.isEmpty ? nil : AnyView(footRows), extras: sidebarExtras
            ) { id in
                if let choose { choose(id) } else { trail.go(id) }
            }
            .frame(width: panelWidth)
            .overlay(alignment: .trailing) {
                if let sidebarWidth { widthHandle(sidebarWidth) }
            }
            .padding([.leading, .vertical], Look.settingsPanelInset)
            // The header floats: rows pass under it and show through the glass of Back and Forward.
            ZStack(alignment: .top) {
                content().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                header
            }
        }
        .background { WindowWash().ignoresSafeArea() }
        .background { Look.settingsPage.ignoresSafeArea() }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: Look.settingsWindowMin.width, minHeight: Look.settingsWindowMin.height)
        .background { GlassBackdrop() }
        .background { RoomyTitleBar() }
    }

    private var panelWidth: CGFloat { liveWidth ?? sidebarWidth?.wrappedValue ?? Look.settingsSidebarWidth }
    private var trailingFolded: Bool { trailingFolds?(panelWidth) ?? false }

    private var header: some View {
        HeaderRow(gap: Space.item) {
            steps
            // Whole, else cut with an ellipsis, else (no room for even that) not drawn.
            ViewThatFits(in: .horizontal) {
                titleText
                titleText.frame(minWidth: Space.section, idealWidth: Space.section, alignment: .leading)
                Color.clear.frame(width: 0, height: 0)
            }
            HStack(spacing: 0) {
                if let trailing { trailing.environment(\.headerFolded, trailingFolded) }
            }
            .background { StillGround() }
        }
        .padding(.horizontal, Space.item)
        .frame(height: Look.settingsHeader)
        .background { HeaderGround() }
    }

    private var titleText: some View {
        Text(title).font(Type.headerTitle).foregroundStyle(Look.warmInk).lineLimit(1).accessibilityAddTraits(.isHeader)
    }

    private var steps: some View {
        HStack(spacing: 0) {
            step(L10n.t("Back"), "chevron.left", key: "[", enabled: history?.canBack ?? !trail.back.isEmpty) {
                if let history { history.back() } else { trail.goBack() }
            }
            Rectangle().fill(Look.inkHairline).frame(width: 1, height: Look.menuSymbol)
            step(L10n.t("Forward"), "chevron.right", key: "]", enabled: history?.canForward ?? !trail.ahead.isEmpty) {
                if let history { history.forward() } else { trail.goForward() }
            }
        }
        .modifier(HeaderGroup())
    }

    private func step(_ title: String, _ symbol: String, key: KeyEquivalent, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(HeaderButtonStyle())
            .environment(\.headerIcon, true)
            .keyboardShortcut(key, modifiers: .command)
            .disabled(!enabled)
            .help(title)
    }

    /// The panel foot's rows, in the sidebar's own row style: a tile and its word, chosen never.
    private var footRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(sidebarFoot) { foot in
                Button(action: foot.action) {
                    HStack(spacing: Space.pair) {
                        Tile(symbol: foot.symbol, tint: foot.tint)
                        Text(foot.title).font(Type.body).lineLimit(1)
                        Spacer(minLength: Space.pair)
                    }
                }
                .buttonStyle(SettingsSideStyle(isChosen: false))
                .help(foot.help)
            }
        }
        // Clear of the last group, which scrolls right above in a small window: these are not its rows.
        .padding(.top, Space.item)
        .padding(.bottom, Space.group)
    }

    /// The panel edge's grab strip: eight points either side of the edge, invisible, following the
    /// pointer 1:1 in global coordinates. StillGround keeps a press there from moving the window,
    /// though the panel reaches into the title bar's band. The live width stands in state while
    /// dragging and is saved to the binding — clamped and remembered by its owner — when it ends;
    /// a double tap beside the drag puts the standard width back.
    @ViewBuilder private func widthHandle(_ width: Binding<CGFloat>) -> some View {
        let clamp = widthClamp ?? { $0 }
        Rectangle()
            .fill(Color.clear)
            .frame(width: Space.unit * 4)
            .frame(maxHeight: .infinity)
            .offset(x: Space.unit * 2)
            .contentShape(Rectangle())
            .background { StillGround() }
            .background { ColumnResizeCursor().allowsHitTesting(false) }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        if dragStart == nil { dragStart = width.wrappedValue }
                        liveWidth = clamp((dragStart ?? width.wrappedValue) + (drag.location.x - drag.startLocation.x))
                    }
                    .onEnded { _ in
                        if let liveWidth { width.wrappedValue = liveWidth }
                        liveWidth = nil
                        dragStart = nil
                    }
            )
            .simultaneousGesture(
                TapGesture(count: 2).onEnded {
                    liveWidth = nil
                    width.wrappedValue = clamp(Look.settingsSidebarWidth)
                }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.t("Sidebar width"))
            .accessibilityValue("\(Int(width.wrappedValue.rounded()))")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: width.wrappedValue += Space.section
                case .decrement: width.wrappedValue -= Space.section
                @unknown default: break
                }
            }
            .help(L10n.t("Sidebar width"))
    }
}

/// An empty toolbar: macOS then stands the traffic lights further in from the corner, level with Back and
/// Forward, and keeps them there as the window resizes.
private struct RoomyTitleBar: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, window.toolbar == nil else { return }
            let toolbar = NSToolbar()
            window.toolbar = toolbar
            window.toolbarStyle = .unified
            window.titlebarSeparatorStyle = .none
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}
}

/// The header's own ground, over the rows passing under it: it moves the window, so a click never lands on a row there,
/// and hands the scroll wheel on to the page.
private struct HeaderGround: NSViewRepresentable {
    final class Ground: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func scrollWheel(with event: NSEvent) {
            let middle = convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil)
            guard let page = window?.contentView.flatMap({ Self.scroll(in: $0, at: middle) }) else {
                return super.scrollWheel(with: event)
            }
            page.scrollWheel(with: event)
        }

        private static func scroll(in view: NSView, at point: NSPoint) -> NSScrollView? {
            if let page = view as? NSScrollView, page.convert(page.bounds, to: nil).contains(point) { return page }
            return view.subviews.lazy.compactMap { scroll(in: $0, at: point) }.first
        }
    }

    func makeNSView(context: Context) -> Ground { Ground() }
    func updateNSView(_ view: Ground, context: Context) {}
}

/// Ground that spans its view with the column-resize cursor (the sidebar panel's drag edge).
private struct ColumnResizeCursor: NSViewRepresentable {
    final class Region: NSView {
        override func resetCursorRects() {
            super.resetCursorRects()
            addCursorRect(bounds, cursor: .resizeLeftRight)
        }
    }

    func makeNSView(context: Context) -> Region { Region() }
    func updateNSView(_ view: Region, context: Context) {}
}

/// Ground that does not move the window. The header's controls stand in the title bar's band, where macOS takes a press as
/// the start of a drag and the button under it never hears the click.
struct StillGround: NSViewRepresentable {
    final class Ground: NSView {
        override var mouseDownCanMoveWindow: Bool { false }
    }

    func makeNSView(context: Context) -> Ground { Ground() }
    func updateNSView(_ view: Ground, context: Context) {}
}

private struct SettingsSidebar<ID: Hashable>: View {
    var groups: [SettingsItemGroup<ID>]
    var hidden: [SettingsItem<ID>]
    var page: ID
    /// The row lit for a page that has none of its own on show.
    var home: ID
    /// The panel foot's rows (`SidebarFootRow`); nil draws none, as Settings does.
    var foot: AnyView? = nil
    /// What the search finds beyond pages; nil searches pages only, as Settings does.
    var extras: ((String) -> [SidebarExtra])? = nil
    var choose: (ID) -> Void
    @Environment(AppModel.self) private var app: AppModel?
    @State private var query = ""
    @FocusState private var sidebarFocused: Bool

    private var words: String { query.trimmingCharacters(in: .whitespaces) }

    private var lit: ID { shown.contains { $0.items.contains { $0.id == page } } ? page : home }

    private var shown: [SettingsItemGroup<ID>] {
        guard !words.isEmpty else { return groups }
        let found = (groups.flatMap(\.items) + hidden).filter { $0.matches(words) }
        return found.isEmpty ? [] : [SettingsItemGroup(items: found)]
    }

    private var extraRows: [SidebarExtra] {
        guard !words.isEmpty, let extras else { return [] }
        return extras(words)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HeaderSearchField(
                text: $query, prompt: L10n.t("Search"),
                width: extras != nil ? .infinity : Look.settingsSidebarWidth - 2 * Space.pair,
                font: Type.body,
                fill: Look.settingsField, promptInk: Look.muted,
                externalFocus: extras != nil ? $sidebarFocused : nil, enabled: extras == nil
            )
            .onSubmit {
                if !words.isEmpty {
                    if let first = shown.first?.items.first { choose(first.id) } else if let first = extraRows.first { first.action() }
                }
            }
            // The arrows walk what the search found while the field still has the keys, as in System Settings. While a
            // word is being composed (Japanese) they belong to its candidates.
            .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                if let words = NSApp.keyWindow?.firstResponder as? NSTextView, words.hasMarkedText() { return .ignored }
                walk(press.key == .upArrow ? .up : .down)
                return .handled
            }
            .padding(.top, Look.settingsHeader - Look.settingsPanelInset)
            ScrollView {
                VStack(alignment: .leading, spacing: Space.line / 2) {
                    ForEach(shown) { group in
                        if !group.title.isEmpty {
                            Text(group.title).font(Type.side).foregroundStyle(Look.warmMuted).accessibilityAddTraits(.isHeader)
                                .padding(.leading, Space.pair).padding(.top, Space.group).padding(.bottom, Space.line)
                        }
                        ForEach(group.items) { item in
                            Button {
                                choose(item.id)
                            } label: {
                                HStack(spacing: Space.pair) {
                                    Tile(symbol: item.symbol, tint: item.tint)
                                    Text(item.title).font(Type.body).lineLimit(1)
                                    if let detail = item.detail {
                                        Spacer(minLength: Space.pair)
                                        Text(detail).font(Type.small).foregroundStyle(Look.warmMuted).lineLimit(1)
                                    }
                                }
                            }
                            .buttonStyle(SettingsSideStyle(isChosen: item.id == lit))
                            .accessibilityAddTraits(item.id == lit ? .isSelected : [])
                        }
                    }
                    ForEach(extraRows) { extra in
                        Button {
                            extra.action()
                        } label: {
                            HStack(spacing: Space.pair) {
                                Tile(symbol: extra.symbol, tint: extra.tint)
                                Text(extra.title).font(Type.body).lineLimit(1)
                                if !extra.detail.isEmpty {
                                    Spacer(minLength: Space.pair)
                                    Text(extra.detail).font(Type.small).foregroundStyle(Look.warmMuted).lineLimit(1)
                                }
                            }
                        }
                        .buttonStyle(SettingsSideStyle(isChosen: false))
                        .accessibilityLabel(extra.title)
                    }
                    if shown.isEmpty && extraRows.isEmpty {
                        Text(L10n.t("No results")).detail().padding(.horizontal, Space.pair)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .topFade(margin: Space.item, edges: foot != nil ? [.top, .bottom] : [.top])
            .scrollBounceBehavior(.basedOnSize)
            .focusable()
            .focusEffectDisabled()
            .onMoveCommand(perform: walk)
            if let foot { foot }
        }
        .padding(.horizontal, Space.pair)
        .frame(maxHeight: .infinity, alignment: .top)
        .environment(\.onGlass, true)
        .liquidPanel(
            radius: Look.settingsPanelRadius, fallback: Look.surface,
            tint: Look.tint(app?.settings.windowColor ?? .none)?.sidebar ?? Look.settingsSidebar
        )
        .onReceive(NotificationCenter.default.publisher(for: .clmFocusSidebarSearch)) { _ in
            if extras != nil { sidebarFocused = true }
        }
    }

    private func walk(_ direction: MoveCommandDirection) {
        let pages = shown.flatMap(\.items).map(\.id)
        guard let here = pages.firstIndex(of: lit) else {
            // A search left the page you are in out: the arrows start at the end they come from.
            if let end = direction == .down ? pages.first : direction == .up ? pages.last : nil { choose(end) }
            return
        }
        switch direction {
        case .up where here > 0: choose(pages[here - 1])
        case .down where here + 1 < pages.count: choose(pages[here + 1])
        default: break
        }
    }
}

/// A sidebar row: filled when it is the page you are in, a breath of the same under the pointer.
private struct SettingsSideStyle: ButtonStyle {
    let isChosen: Bool

    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration, isChosen: isChosen) }

    private struct Row: View {
        let configuration: ButtonStyleConfiguration
        let isChosen: Bool
        @State private var hovered = false

        var body: some View {
            configuration.label
                .foregroundStyle(Look.warmInk)
                .padding(.horizontal, Space.pair)
                .frame(maxWidth: .infinity, minHeight: Look.rowHeightCompact, alignment: .leading)
                .background(
                    isChosen || configuration.isPressed ? Look.settingsChosen : hovered ? Look.warmHoverRow : .clear,
                    in: RoundedRectangle(cornerRadius: Look.rowRadius, style: .continuous)
                )
                .contentShape(Rectangle())
                .onHover { hovered = $0 }
        }
    }
}

// MARK: - A page

extension EnvironmentValues {
    /// In a Settings card a dropdown is a glass capsule as tall as the buttons beside it.
    @Entry var inSettingsCard = false
}

/// A page of Settings: its groups in one scrolling column, sliding under the header.
struct SettingsColumn<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.section) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.section)
                .padding(.bottom, Space.section)
        }
        .coordinateSpace(.named(UnderHeader.page))
        .contentMargins(.top, Look.settingsHeader + Space.pair, for: .scrollContent)
        .contentMargins(.top, Look.settingsHeader, for: .scrollIndicators)
        .scrollBounceBehavior(.basedOnSize)
        // Rows dim as they pass under the header, enough for the title to read over them, and fade out at the
        // window's foot. At the end of a page only its bottom margin lies there.
        .mask {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(
                        .linearGradient(
                            stops: [
                                .init(color: .black.opacity(0.08), location: 0), .init(color: .black.opacity(0.25), location: 0.45),
                                .init(color: .black.opacity(0.75), location: 0.8), .init(color: .black, location: 1),
                            ], startPoint: .top, endPoint: .bottom)
                    )
                    .frame(height: Look.settingsHeader)
                Rectangle()
                Rectangle().fill(.linearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom))
                    .frame(height: Space.section)
            }
        }
        .tint(Look.statusToggleOn)
        .environment(\.inSettingsCard, true)
    }
}

/// Under the header a row goes out of focus, more the higher it is, as under Apple's soft scroll edge. That edge
/// itself draws nothing on this window, whose page is see-through.
private struct UnderHeader: ViewModifier {
    static let page = "settingsPage"

    func body(content: Content) -> some View {
        content.visualEffect { row, place in
            let depth = 1 - place.frame(in: .named(Self.page)).midY / Look.settingsHeader
            return row.blur(radius: Look.settingsBlur * min(max(depth, 0), 1))
        }
    }
}

/// A titled card of rows with a hairline between them. Whatever is not a `settingsRow()` (a footnote, a caution)
/// stands under the card, on the rows' own edge.
struct SettingsGroup<Content: View>: View {
    var title: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.pair) {
            if let title {
                Text(title).font(Type.toolbar).foregroundStyle(Look.ink).accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, Look.rowInset)
                    .modifier(UnderHeader())
            }
            Group(subviews: content()) { all in
                let rows = all.filter { $0.containerValues.isSettingsRow }
                if !rows.isEmpty {
                    let shape = RoundedRectangle(cornerRadius: Look.cardRadius, style: .continuous)
                    VStack(spacing: 0) {
                        ForEach(rows) { row in
                            row.modifier(UnderHeader()).overlay(alignment: .bottom) {
                                if row.id != rows.last?.id {
                                    Rectangle().fill(Look.settingsRule).frame(height: 1).padding(.horizontal, Look.rowInset)
                                }
                            }
                        }
                    }
                    .background(Look.cardFill, in: shape)
                    .clipShape(shape)
                    .overlay { shape.strokeBorder(Look.settingsRule, lineWidth: 1).allowsHitTesting(false) }
                }
                ForEach(all.filter { !$0.containerValues.isSettingsRow }) { note in
                    note.padding(.horizontal, Look.rowInset).modifier(UnderHeader())
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The words under a card of Settings rows.
struct SettingsFootnote: View {
    var text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).detail().multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    /// One row of a Settings card.
    func settingsRow() -> some View {
        padding(.horizontal, Look.rowInset)
            .padding(.vertical, Space.item)
            .frame(maxWidth: .infinity, minHeight: Look.settingsRow, alignment: .leading)
            .containerValue(\.isSettingsRow, true)
    }
}

extension ContainerValues {
    @Entry var isSettingsRow = false
}

/// A row that goes somewhere: a grey tile, its name, what is set now, and a chevron. The whole row presses.
struct SettingsLink: View {
    var title: String
    var symbol: String
    var value = ""
    /// Where it goes: another page of Settings, or out of the window.
    var mark = Self.inside
    var action: () -> Void

    static let inside = "chevron.right", outside = "arrow.up.right"

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.pair) {
                RoundedRectangle(cornerRadius: Look.tileRadius, style: .continuous).fill(Look.inkTrack)
                    .frame(width: Look.settingsTile, height: Look.settingsTile)
                    .overlay { Image(systemName: symbol).font(Type.tile).foregroundStyle(Look.warmMuted) }
                    .accessibilityHidden(true)
                Text(title).foregroundStyle(Look.ink)
                Spacer(minLength: Space.item)
                if !value.isEmpty { Text(value).foregroundStyle(Look.warmMuted) }
                Mark(mark)
            }
        }
        .buttonStyle(SettingsLinkStyle())
        .containerValue(\.isSettingsRow, true)
    }
}

private struct SettingsLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration) }

    private struct Row: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovered = false

        var body: some View {
            configuration.label
                .settingsRow()
                .background(configuration.isPressed ? Look.inkTrack : hovered ? Look.warmHoverRow : .clear)
                .contentShape(Rectangle())
                .onHover { hovered = $0 }
        }
    }
}

/// One Settings row with a grey tile, a name, what it does, and its control at the right. The pages built from
/// the owner's screenshots (Scanning & Safety, Get Help, About's legal rows, General's Utilities) draw every
/// row this way; the older pages keep their plainer rows.
struct TiledRow<Control: View>: View {
    var symbol: String
    var title: String
    var detail: String
    @ViewBuilder var control: () -> Control

    var body: some View {
        LabeledContent {
            control()
        } label: {
            HStack(spacing: Space.pair) {
                RoundedRectangle(cornerRadius: Look.tileRadius, style: .continuous).fill(Look.inkTrack)
                    .frame(width: Look.settingsTile, height: Look.settingsTile)
                    .overlay { Image(systemName: symbol).font(Type.tile).foregroundStyle(Look.warmMuted) }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.line) {
                    Text(title).foregroundStyle(Look.ink)
                    Text(detail).detail()
                }
            }
        }
        .settingsRow()
    }
}

/// A tiled row that goes somewhere: the whole row presses, as a `SettingsLink` does.
struct TiledLinkRow<Control: View>: View {
    var symbol: String
    var title: String
    var detail: String
    @ViewBuilder var control: () -> Control
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            TiledRow(symbol: symbol, title: title, detail: detail) { control() }
        }
        .buttonStyle(TiledLinkRowStyle())
    }
}

private struct TiledLinkRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration) }

    private struct Row: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovered = false

        var body: some View {
            configuration.label
                .background(configuration.isPressed ? Look.inkTrack : hovered ? Look.warmHoverRow : .clear)
                .contentShape(Rectangle())
                .onHover { hovered = $0 }
        }
    }
}

// MARK: - Light or dark, as pictures

/// One of a few looks, each a small picture with its name under it. The chosen one has a ring.
struct PicturePicker<Value: Hashable, Picture: View, Ring: InsettableShape>: View {
    var title: String
    var detail = ""
    @Binding var selection: Value
    var values: [Value]
    var name: (Value) -> String
    /// The ring's own shape, that of the picture.
    var ring: Ring
    @ViewBuilder var picture: (Value) -> Picture

    var body: some View {
        HStack(alignment: .top, spacing: Space.item) {
            PickerTitle(title: title, detail: detail)
            Spacer(minLength: Space.item)
            ForEach(values, id: \.self) { value in
                PictureButton(name: name(value), caption: name(value), isChosen: value == selection, ring: ring) {
                    selection = value
                } picture: {
                    picture(value)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

/// What a row of pictures picks, at its left. VoiceOver reads it once, as the name of the whole row.
struct PickerTitle: View {
    var title: String
    var detail = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Space.line) {
            Text(title)
            if !detail.isEmpty { Text(detail).detail() }
        }
        .accessibilityHidden(true)
    }
}

/// A picture to pick, with room for the ring that marks the chosen one and answers the pointer.
struct PictureButton<Ring: InsettableShape, Picture: View>: View {
    var name: String
    /// The words under the picture, if it needs any.
    var caption: String?
    var isChosen: Bool
    var ring: Ring
    var action: () -> Void
    @ViewBuilder var picture: () -> Picture
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: Space.line) {
                picture()
                    .accessibilityHidden(true)
                    .padding(Space.line)
                    .overlay {
                        ring.strokeBorder(isChosen ? Look.accent : hovered ? Look.inkTrack : .clear, lineWidth: Look.settingsRing)
                    }
                if let caption {
                    Text(caption).font(Type.detail).foregroundStyle(isChosen || hovered ? Look.warmInk : Look.warmMuted)
                }
            }
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// Light or dark: LightMac's window drawn small in each.
struct LookPicker<Value: Hashable>: View {
    var title: String
    @Binding var selection: Value
    var values: [Value]
    var name: (Value) -> String
    /// The schemes a picture shows: one, or two side by side for a look that follows the Mac.
    var schemes: (Value) -> [ColorScheme]

    var body: some View {
        PicturePicker(
            title: title, selection: $selection, values: values, name: name,
            ring: RoundedRectangle(cornerRadius: Look.control + Space.line, style: .continuous)
        ) { picture(schemes($0)) }
    }

    private func picture(_ schemes: [ColorScheme]) -> some View {
        let size = Look.settingsPicture
        let shape = RoundedRectangle(cornerRadius: Look.control, style: .continuous)
        return ZStack(alignment: .leading) {
            ForEach(Array(schemes.enumerated()), id: \.offset) { index, scheme in
                MiniWindow().environment(\.colorScheme, scheme)
                    // Each its own part and no more: one under the other shows as a thread of light at the corners.
                    .mask(alignment: .leading) {
                        let part = size.width / CGFloat(schemes.count)
                        Rectangle().frame(width: part).offset(x: part * CGFloat(index))
                    }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Look.inkHairline, lineWidth: 1) }
    }
}

/// LightMac's own window, very small: the pill nav, the buddy and the one button.
private struct MiniWindow: View {
    var body: some View {
        ZStack {
            Look.black
            VStack(spacing: Space.line) {
                Capsule().fill(Look.warmTrack).frame(width: 34, height: 5)
                Circle().fill(Look.warmMuted).frame(width: 13, height: 13)
                Capsule().fill(Look.primaryFill).frame(width: 22, height: 5)
            }
        }
    }
}

extension Look {
    static let settingsWindow = CGSize(width: 880, height: 632)
    static let settingsWindowMin = CGSize(width: 720, height: 480)
    static let settingsSidebarWidth: CGFloat = 208
    /// The least room the header title keeps beside the steps, whatever the trailing edge wants.
    static let headerTitleMinimum: CGFloat = 56
    /// The sidebar's panel stands off the window's edge, its corner concentric with the window's.
    static let settingsPanelInset: CGFloat = Space.pair
    static let settingsPanelRadius: CGFloat = 18
    /// The band the traffic lights, Back and Forward and the title stand in.
    static let settingsHeader: CGFloat = 52
    /// The blur of a row all the way under the header.
    static let settingsBlur: CGFloat = 8
    static let settingsStep: CGFloat = 34
    static let settingsRow: CGFloat = 44
    static let settingsTile: CGFloat = 24
    static let settingsAppIcon: CGFloat = 40
    /// The icon's art stops short of its edges: zoomed, its body starts on the tiles' edge under it.
    static let settingsIconZoom: CGFloat = 1.2
    static let settingsPicture = CGSize(width: 76, height: 48)
    static let settingsRing: CGFloat = 2
    /// An icon to pick, and the corner of the ring round it.
    static let settingsIconChoice: CGFloat = 48
    static let settingsIconRing: CGFloat = 16
    static let settingsDisc: CGFloat = 24
}
