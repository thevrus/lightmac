import AppKit
import CleanKit
import SwiftUI

// As System Settings lays its window out: no title bar words and no toolbar, the traffic lights inside a
// floating glass panel at the left, a search field over its rows, and the page under a header with Back and
// Forward, the page's title, and the page's own controls at the right. The panel (SettingsShell, shared with
// Settings) is dragged wider or narrower at its right edge; its width is remembered.

// MARK: - Nav data

// MARK: - Shell

struct Shell<ID: Hashable, Page: View>: View {
    @Binding var place: ID
    @ViewBuilder var page: () -> Page

    @State private var back: [ID] = []
    @State private var forward: [ID] = []
    @State private var travelling = false
    @Environment(AppModel.self) private var model: AppModel?
    @Environment(PageState.self) private var registered: PageState?
    /// The header's trailing edge measured as drawn, full and folded, each tagged with the row it
    /// was measured on: only that row's pages may spend it, so no reset can land after a report.
    @State private var trailingFull: TrailingMeasure?
    @State private var trailingFolded: TrailingMeasure?
    /// The sidebar trail, following the app's page so the panel lights the right row.
    @State private var sidebarTrail = SettingsTrail<Place>(.tab(.clean))
    /// The dragged panel width, remembered; 0 is never-dragged (the standard width).
    @AppStorage("sidebarWidth") private var storedSidebarWidth: Double = 0
    /// The measured narrowest panel width, taken once when the window first shows.
    @State private var measuredMinWidth: CGFloat = Look.settingsSidebarWidth

    var body: some View {
        // Neither depends on the window's size: worked out here, not again for every step of a resize.
        let groups = sidebarGroups, needs = headerNeeds
        GeometryReader { geo in
            // Settings' own shell, as in Settings: its floating panel, its search, its header with
            // Back and Forward driven by this shell's history; the page's controls ride its trailing edge.
            SettingsShell(
                groups: groups,
                hidden: [],
                trail: $sidebarTrail,
                lit: chosenRow ?? sidebarTrail.page,
                title: pageTitle,
                // Keyed by the row's place: a page pushed inside it keeps the same controls.
                trailing: AnyView(
                    SidebarHeaderTrailing(
                        measuredFull: $trailingFull, measuredFolded: $trailingFolded,
                        measuredRow: sidebarHeaderID(model?.spot)
                    )
                    .id(sidebarHeaderID(model?.spot))),
                history: (
                    canBack: canGoBack, canForward: !forward.isEmpty,
                    back: { goBack() }, forward: { travel(&forward, &back) }
                ),
                choose: { place in
                    if let model { sidebarChoose(place, model) }
                },
                trailingFolds: { panel in geo.size.width - Look.settingsPanelInset - panel < needs.full },
                sidebarWidth: widthBinding(windowWidth: geo.size.width, headerNeed: needs.folded),
                widthClamp: { proposed in
                    clampedSidebarWidth(
                        proposed, windowWidth: geo.size.width, minWidth: measuredMinWidth, headerNeed: needs.folded)
                },
                sidebarFoot: sidebarFoot,
                sidebarExtras: { words in sidebarExtras(matching: words) }
            ) {
                page()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .plainSheet()
            }
            .onAppear {
                syncTrail()
                measuredMinWidth = sidebarMinWidth()
            }
            .onChange(of: model?.spot.place) { _, _ in syncTrail() }
            .onChange(of: model?.spot.route) { _, _ in syncTrail() }
        }
        .tint(Look.accent)
        .ignoresSafeArea()
        .onChange(of: place) { old, _ in
            if travelling {
                travelling = false
            } else {
                back.append(old)
                // Back remembers the last 50 places, as a browser's does; older ones fall off.
                if back.count > 50 { back.removeFirst(back.count - 50) }
                forward = []
            }
        }
    }

    // MARK: Sidebar

    /// The rows at the panel's foot: what the app still asks of the person. System Settings keeps its own notices in
    /// the sidebar too, so the header holds only the page's controls.
    private var sidebarFoot: [SidebarFootRow] {
        guard let model else { return [] }
        var rows: [SidebarFootRow] = []
        if model.fullDiskAccess == false {
            rows.append(
                SidebarFootRow(
                    title: L10n.t("Disk Access Off"), symbol: "exclamationmark", tint: .orange,
                    help: L10n.t("Open System Settings to allow Full Disk Access")
                ) { NSWorkspace.shared.open(FullDiskAccess.settingsURL) })
        }
        return rows
    }

    /// The row that looks chosen: every page lights its own row (Startup and Tidy Up included), Ask too,
    /// and a page under another lights the row it came from.
    private var chosenRow: Place? {
        guard let model else { return nil }
        return sidebarLitRow(
            tab: model.tab, cameFrom: model.cameFrom,
            pushedHistory: model.spot.route.contains(.page(.history)))
    }

    /// The page on screen as the sidebar's trail names it.
    private var shownPlace: Place { model?.tab.map(Place.tab) ?? .ask }

    /// Back: the trail's own history first; a page the window opened on (pushed, or sent from another
    /// screen) has no trail behind it, so its route or its sender is what Back leaves to.
    private var canGoBack: Bool {
        !back.isEmpty || model?.cameFrom != nil || !(model?.spot.route.isEmpty ?? true)
    }

    private func goBack() {
        if !back.isEmpty {
            travel(&back, &forward)
            return
        }
        sidebarGoBackFallback(
            before: place, forward: &forward, travelling: &travelling,
            apply: { if let model { sidebarBackFallback(model) } },
            now: { place })
    }

    /// The header's title: the name the page registered with `.page(_:)` when it gave one, else the
    /// page's own name from its place — History and Left Behind included.
    private var pageTitle: String {
        if let name = registered?.title, !name.isEmpty { return name }
        guard let model else { return L10n.t("Clean") }
        if model.spot.route.contains(.page(.history)) { return L10n.t("History") }
        if model.spot.route.contains(.page(.orphans)) { return L10n.t("Left Behind") }
        return model.tab?.title ?? L10n.t("Ask AI")
    }

    /// The dragged panel width: clamped for this window width on every set, remembered between launches.
    /// What the sidebar search finds beyond pages, through the command bar's own finds: installed apps
    /// and apps to install, each opening its page on it. History and Left Behind ride along, as
    /// pages with no row of their own.
    private func sidebarExtras(matching words: String) -> [SidebarExtra] {
        guard let model else { return [] }
        var out: [SidebarExtra] = []
        if L10n.t("History").localizedStandardContains(words) {
            out.append(
                SidebarExtra(id: "history", title: L10n.t("History"), symbol: "clock", tint: .gray) {
                    model.showHistory()
                })
        }
        if L10n.t("Left Behind").localizedStandardContains(words) {
            out.append(
                SidebarExtra(id: "leftovers", title: L10n.t("Left Behind"), symbol: sidebarSymbol(for: .leftovers), tint: .gray) {
                    model.go(.leftovers)
                })
        }
        out += PaletteEntries.found(model, matching: words).map { entry in
            SidebarExtra(
                id: entry.id, title: entry.title,
                symbol: entry.icon.isEmpty ? "shippingbox" : entry.icon,
                tint: entry.group == "Homebrew" ? .teal : .blue, detail: entry.hint, action: entry.action)
        }
        return out
    }

    /// The header's need beside the panel: the steps, the title, the trailing edge as it measures
    /// itself drawn (full, and folded to its icons), the gaps and the header's padding. Each measure
    /// counts alone, tagged to this row; the counted estimate stands in for the one still missing
    /// (segment only where lists share a row, sort beside refresh only on Uninstall).
    private var headerNeeds: (full: CGFloat, folded: CGFloat) {
        let estimate = sidebarHeaderNeeds(
            title: pageTitle,
            segment: model?.tab == .uninstall || model?.tab == .leftovers,
            icons: model?.tab == .uninstall ? 2 : 1)
        return sidebarHeaderBudget(
            titleWidth: headerTitleWidth(pageTitle),
            measuredFull: trailingFull.flatMap { $0.row == sidebarHeaderID(model?.spot) ? $0.width : nil },
            measuredFolded: trailingFolded.flatMap { $0.row == sidebarHeaderID(model?.spot) ? $0.width : nil },
            estimate: estimate)
    }

    private func widthBinding(windowWidth: CGFloat, headerNeed: CGFloat) -> Binding<CGFloat> {
        Binding(
            get: {
                resolvedSidebarWidth(
                    stored: storedSidebarWidth, windowWidth: windowWidth, minWidth: measuredMinWidth, headerNeed: headerNeed)
            },
            set: {
                storedSidebarWidth = Double(
                    clampedSidebarWidth($0, windowWidth: windowWidth, minWidth: measuredMinWidth, headerNeed: headerNeed))
            }
        )
    }

    /// The trail follows the app's page, so Settings' sidebar lights the right row however it was reached.
    private func syncTrail() {
        sidebarTrail.go(chosenRow ?? shownPlace)
    }

    /// A section's pages as the sidebar offers them: the header row's tabs, with the page on screen kept.
    private func subs(of area: Area) -> [Tab] {
        guard let model else { return [] }
        let offered = model.tabs(of: area)
        guard let current = model.tab, current.area == area, !offered.contains(current) else { return offered }
        return area.tabs.filter { offered.contains($0) || $0 == current }
    }

    private var storageTabs: [Tab] { subs(of: .storage) }
    /// Apps' pages without Left Behind: it shares Uninstall's row as a segment, never a row of its own.
    private var appsTabs: [Tab] { subs(of: .apps).filter { $0 != .leftovers } }
    /// Mac's rows: Status, Startup (shown by the rule that hides it today), Tidy Up, Tools.
    private var macTabs: [Tab] {
        var tabs: [Tab] = [.activity]
        if model?.offers(.startup) == true || model?.tab == .startup { tabs.append(.startup) }
        tabs += [.speedUp, .toolkit]
        return tabs
    }

    /// Settings' sidebar groups for the main window: Clean first with what it would free and Ask under it, then
    /// Storage's pages, Apps' pages and Mac's, flat and always shown.
    private var sidebarGroups: [SettingsItemGroup<Place>] {
        guard let model else { return [] }
        return sidebarGroupsData(
            cleanDetail: (model.clean.plan?.bytes).flatMap { $0 > 0 ? $0.bytesText : nil },
            storage: storageTabs, apps: appsTabs, mac: macTabs)
    }

    private func travel(_ from: inout [ID], _ to: inout [ID]) {
        guard let next = from.popLast() else { return }
        let here = place
        to.append(here)
        travelling = true
        place = next
        // A page that is gone by now leaves the window where it was.
        if place == here {
            travelling = false
            to.removeLast()
        }
    }
}

/// A tab word at rest: muted, brightening on hover. Only its colour changes: no scale, no movement.
private struct RestingWord: View {
    var configuration: ButtonStyleConfiguration
    var font: Font
    var inset: CGFloat
    var height: CGFloat
    @State private var hovered = false

    var body: some View {
        configuration.label
            .font(font)
            .foregroundStyle(hovered ? Look.warmPrimary : Look.warmPillMuted)
            .padding(.horizontal, inset)
            .frame(height: height)
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onHover { hovered = $0 }
            .moves(with: hovered, Motion.quick)
    }
}

/// The chosen tab's fill: one capsule per row, matched across the row's tabs so it slides to the one picked.
struct ChosenPill: View {
    var fill: Color
    var space: Namespace.ID

    init(fill: Color, in space: Namespace.ID) {
        self.fill = fill
        self.space = space
    }

    var body: some View {
        Capsule().fill(fill)
            .shadow(color: Look.chosenShadow, radius: 1.5, y: 1)
            .matchedGeometryEffect(id: "chosen", in: space)
    }
}

/// The row a page belongs to: Left Behind is a segment of Uninstall, so its row is Uninstall's.
func sidebarMappedTab(_ tab: Tab?) -> Tab? {
    switch tab {
    case .leftovers: .uninstall
    default: tab
    }
}

/// The row lit for the page on screen: its own row (Left Behind's segment is Uninstall's row), History's
/// sender's row, or Ask's. Pure, so the walk is tested without a window.
func sidebarLitRow(tab: Tab?, cameFrom: Tab?, pushedHistory: Bool) -> Place {
    if pushedHistory { return .tab(sidebarMappedTab(cameFrom) ?? .toolkit) }
    guard let tab = sidebarMappedTab(tab) else { return .ask }
    return .tab(tab)
}

/// The sidebar's groups from the pages each section offers: Clean first with what it would free and Ask
/// under it, then Storage's, Apps' and Mac's pages, flat and always shown. Pure: the caller decides which
/// pages are offered, this decides where each stands.
func sidebarGroupsData(
    cleanDetail: String?, storage: [Tab], apps: [Tab], mac: [Tab]
) -> [SettingsItemGroup<Place>] {
    [
        SettingsItemGroup(items: [sidebarItem(.clean, detail: cleanDetail), sidebarAskItem]),
        SettingsItemGroup(title: L10n.t("Storage"), items: storage.map { sidebarItem($0) }),
        SettingsItemGroup(title: L10n.t("Apps"), items: apps.map { sidebarItem($0) }),
        SettingsItemGroup(title: L10n.t("Mac"), items: mac.map { sidebarItem($0) }),
    ]
}

var sidebarAskItem: SettingsItem<Place> {
    SettingsItem(
        id: .ask, title: L10n.t("Ask AI"), symbol: "bubble.left", tint: .purple,
        terms: [PaletteEntries.keywords["ask"] ?? ""])
}

func sidebarItem(_ tab: Tab, detail: String? = nil) -> SettingsItem<Place> {
    var terms = [tab.area?.title ?? ""]
    // The words the command bar already answers to for this page, so the sidebar search finds
    // features by the names people type, not only by the page's name.
    let keywordKey: String? =
        switch tab {
        case .clean: "go-clean"
        case .folders: "go-storage"
        case .duplicates: "tab-duplicates"
        case .systemData: "tab-systemData"
        case .developer: "tab-developer"
        case .uninstall: "go-apps"
        case .leftovers: "tab-leftovers"
        case .updates: "tab-updates"
        case .install: "install-app"
        case .tools: "go-toolkit"
        case .startup: "go-startup"
        case .speedUp: "go-speedUp"
        case .activity: "go-activity"
        case .toolkit: "go-toolkit"
        }
    if let keywordKey, let words = PaletteEntries.keywords[keywordKey] { terms.append(words) }
    if tab == .toolkit {
        terms += [Area.speedUp.title, Area.startup.title, L10n.t("History")]
    }
    return SettingsItem(
        id: .tab(tab), title: tab.title, symbol: sidebarSymbol(for: tab), tint: sidebarTint(for: tab),
        terms: terms, detail: detail)
}

/// A sidebar row was chosen: act every time, even when that row's tab is already underneath (a page
/// pushed on it, History, Clean's results, AI Tools, Left Behind). The row's page fills the window
/// with its route cleared, the store's search clears, and Folders starts its walk again when its own
/// row is chosen while on it — what `AppModel.choose(_:)` did for a section. The trail only mirrors.
/// Back with nothing in the trail behind it: the place left is pushed to Forward first, so Forward
/// returns here and Back does not bounce; if the fallback went nowhere, both are undone.
func sidebarGoBackFallback<Value: Equatable>(
    before: Value, forward: inout [Value], travelling: inout Bool,
    apply: () -> Void, now: () -> Value
) {
    forward.append(before)
    travelling = true
    apply()
    if now() == before {
        forward.removeLast()
        travelling = false
    }
}

/// Back when the trail has nothing behind it — the window opened on a pushed page, or a button sent
/// you here: to the sending screen if there is one, else off the pushed page.
@MainActor func sidebarBackFallback(_ model: AppModel) {
    if let from = model.cameFrom {
        model.cameFrom = nil
        model.go(from)
        return
    }
    guard !model.spot.route.isEmpty else { return }
    model.spot = Spot(place: model.spot.place, route: Array(model.spot.route.dropLast()))
}

@MainActor func sidebarChoose(_ place: Place, _ model: AppModel) {
    switch place {
    case .ask:
        model.spot = Spot(place: .ask)
        model.openMainWindow()
    case .tab(let tab):
        let onFolders = model.tab == .folders
        model.go(tab)
        model.store.search = ""
        if tab == .folders, onFolders, model.analyze.folder != nil { Task { await model.analyze.start() } }
    }
}

/// The sidebar's symbol for a page. Every name here must exist on this macOS;
/// `SidebarSymbolTests` resolves each one, so a missing glyph fails there, not on screen.
func sidebarSymbol(for tab: Tab) -> String {
    switch tab {
    case .clean: Area.clean.symbol
    case .uninstall: Area.apps.symbol
    case .leftovers: "magnifyingglass"
    case .updates: "arrow.clockwise"
    case .install: "square.and.arrow.down"
    case .tools: tab.module?.symbol ?? "terminal"
    case .startup: Area.startup.symbol
    case .speedUp: Area.speedUp.symbol
    case .folders: "folder"
    case .duplicates: tab.module?.symbol ?? "doc.on.doc"
    case .systemData: "internaldrive"
    case .developer: "hammer"
    case .activity: Area.activity.symbol
    case .toolkit: Area.toolkit.symbol
    }
}

/// The sidebar's tile colour for a page: calm, distinct, and never a neighbour's.
private func sidebarTint(for tab: Tab) -> Tint {
    switch tab {
    case .clean: .blue
    case .folders: .teal
    case .duplicates: .purple
    case .systemData: .gray
    case .developer: .green
    case .uninstall: .blue
    case .leftovers: .gray
    case .updates: .green
    case .install: .orange
    case .tools: .graphite
    case .startup: .purple
    case .speedUp: .blue
    case .activity: .teal
    case .toolkit: .orange
    }
}

/// Clamps a dragged panel width: never under the measured longest-row width, never over the widest,
/// and never so wide that the page falls below the width Settings' own page keeps at its smallest
/// window, nor the header below what its folded trailing edge needs.
func clampedSidebarWidth(_ proposed: CGFloat, windowWidth: CGFloat, minWidth: CGFloat, headerNeed: CGFloat = 0) -> CGFloat {
    let pageMin = Look.settingsWindowMin.width - Look.settingsSidebarWidth - 2 * Look.settingsPanelInset
    let room = max(pageMin, headerNeed)
    let ceiling = min(Look.sidebarMaxWidth, max(minWidth, windowWidth - room - 2 * Look.settingsPanelInset))
    return min(max(proposed, minWidth), ceiling)
}

/// The remembered width, or the standard one before a first drag, clamped for this window.
func resolvedSidebarWidth(stored: CGFloat, windowWidth: CGFloat, minWidth: CGFloat, headerNeed: CGFloat = 0) -> CGFloat {
    clampedSidebarWidth(
        stored > 0 ? stored : Look.settingsSidebarWidth, windowWidth: windowWidth, minWidth: minWidth, headerNeed: headerNeed)
}

/// The page's name as the header draws it (`Type.headerTitle`).
func headerTitleWidth(_ title: String) -> CGFloat { measuredWordWidth(title, size: 15, weight: .semibold) }

/// A word's width in a system text style, for the header's budgets.
func measuredWordWidth(_ text: String, size: CGFloat = 13, weight: NSFont.Weight) -> CGFloat {
    (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).width.rounded(.up)
}

/// What the header needs in the window beside the panel: the steps capsule, the title, the trailing
/// edge (measured as drawn, or counted), the gaps at the title's sides and the header's own padding.
/// The trailing edge's identity: its row's place, so a page pushed inside it (Install's shelves,
/// Left Behind under Uninstall) keeps the same controls — and the search field's focus — across it.
func sidebarHeaderID(_ spot: Spot?) -> Place? {
    guard let spot else { return nil }
    if case .tab(let tab) = spot.place, let mapped = sidebarMappedTab(tab) { return .tab(mapped) }
    return spot.place
}

/// A trailing edge's measured width, tagged with the row whose edge it is. A page pushed inside the row keeps the edge,
/// so it keeps the measure too: a guess in between would fold the header around the word being typed.
struct TrailingMeasure: Hashable {
    var row: Place?
    var width: CGFloat
}

/// Each measured width counts alone; the estimate stands in only for the one still missing.
func sidebarHeaderBudget(
    titleWidth: CGFloat, measuredFull: CGFloat?, measuredFolded: CGFloat?,
    estimate: (full: CGFloat, folded: CGFloat)
) -> (full: CGFloat, folded: CGFloat) {
    (
        measuredFull.map { sidebarHeaderNeed(titleWidth: titleWidth, trailingWidth: $0) } ?? estimate.full,
        measuredFolded.map { sidebarHeaderNeed(titleWidth: titleWidth, trailingWidth: $0) } ?? estimate.folded
    )
}

func sidebarHeaderNeed(titleWidth: CGFloat, trailingWidth: CGFloat) -> CGFloat {
    let steps = 2 * Look.settingsStep + 1
    return steps + titleWidth + trailingWidth + Space.item * 4
}

/// The header's needs for the words on screen now: the page's name, the segment's two words with their padding at the
/// size each form draws them, `icons` symbols in one capsule, and the search as a field or its icon.
func sidebarHeaderNeeds(title: String, segment: Bool, icons: Int) -> (full: CGFloat, folded: CGFloat) {
    func words(_ size: CGFloat) -> CGFloat {
        guard segment else { return 0 }
        return [L10n.t("Installed"), L10n.t("Left Behind")].map { measuredWordWidth($0, size: size, weight: .medium) }
            .reduce(Space.item * 4 + Space.line * 3 + Space.pair, +)
    }
    let fixed = CGFloat(icons) * Look.settingsStep + Space.pair
    return (
        sidebarHeaderNeed(titleWidth: headerTitleWidth(title), trailingWidth: words(13) + fixed + Look.searchWidth),
        sidebarHeaderNeed(titleWidth: headerTitleWidth(title), trailingWidth: words(11) + fixed + Look.subNavTrackHeight)
    )
}

/// The narrowest the panel may be dragged: the width at which its longest row still reads — every page
/// title in every language the app ships, with a full size beside Clean — measured with the rows' fonts.
func sidebarMinWidth() -> CGFloat {
    let titleFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
    let detailFont = NSFont.systemFont(ofSize: 11)
    func measured(_ text: String, _ font: NSFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }
    let bundles = sidebarLocalizations()
    func localized(_ key: String, in bundle: Bundle) -> String {
        NSLocalizedString(key, bundle: bundle, value: key, comment: "")
    }
    var longestTitle: CGFloat = 0
    var cleanTitle: CGFloat = 0
    for tab in Tab.allCases {
        for bundle in bundles {
            let width = measured(localized(tab.title, in: bundle), titleFont)
            longestTitle = max(longestTitle, width)
            if tab == .clean { cleanTitle = max(cleanTitle, width) }
        }
    }
    for bundle in bundles { longestTitle = max(longestTitle, measured(localized("Ask AI", in: bundle), titleFont)) }
    var longestDetail: CGFloat = 0
    for unit in ["bytes", "KB", "MB", "GB", "TB", "PB"] {
        for bundle in bundles {
            longestDetail = max(longestDetail, measured("888.8 " + localized(unit, in: bundle), detailFont))
        }
    }
    // The foot's words must read too: each row carries the container's and the style's padding,
    // the gap and the spacer's minimum — one pair more than a plain row.
    var longestFoot: CGFloat = 0
    for bundle in bundles {
        for word in ["Disk Access Off"] {
            longestFoot = max(longestFoot, measured(localized(word, in: bundle), titleFont))
        }
    }
    // The panel's and the row's own padding, the tile, and the pair beside it; Clean's row adds its size.
    let base = Space.pair * 5 + Look.settingsTile
    return max(base + longestTitle, base + cleanTitle + Space.pair + longestDetail, base + Space.pair + longestFoot)
}

/// Where the words the sidebar measures come from: the app's own bundle, in the language it runs in. Never
/// `Bundle.module`: a packaged app has none, and asking for it stops the app.
func sidebarLocalizations() -> [Bundle] { [Bundle.main] }

/// The header's trailing edge, in one order on every page: the list on show, the page's own actions, its search. Each
/// stands in a capsule of the same glass and height as Back and Forward.
private struct SidebarHeaderTrailing: View {
    /// This edge's width at rest, told to the shell for its fold and clamp budgets: full here,
    /// folded in its counterpart, each tagged with the row being measured.
    @Binding var measuredFull: TrailingMeasure?
    @Binding var measuredFolded: TrailingMeasure?
    var measuredRow: Place?
    @Environment(PageState.self) private var state: PageState?
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.headerFolded) private var folded

    var body: some View {
        HStack(spacing: Space.pair) {
            // Everything but the search stands at its own width, and only the search gives way: an opened
            // folded field takes the room that is left, so nothing beside it is pushed out of the header.
            Group {
                segment
                ForEach(Array((state?.trailing ?? []).enumerated()), id: \.offset) { $0.element }
            }
            .modifier(HeaderPart())
            if let search = state?.search {
                search
                    .modifier(HeaderPart(rest: folded ? Look.subNavTrackHeight : Look.searchWidth))
            }
        }
        .onPreferenceChange(HeaderWidth.self) { report($0) }
        // ⌘F where the page has no search of its own goes to the sidebar field, as Finder's does.
        .background {
            if state?.search == nil {
                HiddenKey(title: L10n.t("Search"), key: "f") {
                    NotificationCenter.default.post(name: .clmFocusSidebarSearch, object: nil)
                }
            }
        }
    }

    /// Every control brings its width and the form it was measured in, so a header folding never counts a word it has
    /// already dropped.
    private func report(_ need: HeaderWidth.Value) {
        let width = need.width - Space.pair
        guard width > 0 else { return }
        let measure = TrailingMeasure(row: measuredRow, width: width)
        if need.folded { measuredFolded = measure } else { measuredFull = measure }
    }

    /// One segmented control where lists share a row: Installed | Left Behind. Clean's results pills
    /// and those of Folders, which switch something no row lists, keep the same slot.
    @ViewBuilder private var segment: some View {
        if let app, app.tab == .uninstall || app.tab == .leftovers {
            SubTabTrack(
                tabs: [Tab.uninstall, .leftovers],
                selection: Binding(get: { app.tab == .leftovers ? .leftovers : .uninstall }, set: { app.go($0) }),
                fill: Look.inkTrack
            ) { $0 == .leftovers ? L10n.t("Left Behind") : L10n.t("Installed") }
            .environment(\.subTabFont, folded ? Type.subNav : Type.toolbar)
        } else if app?.tab == .clean || app?.tab == .folders, let pills = state?.pills?.view {
            pills.environment(\.subTabFont, folded ? Type.subNav : Type.toolbar)
        }
    }
}

/// A header control: never narrower than itself, and counted with the gap after it. The search counts as it stands at
/// `rest`, its whole field or its icon, so opening a folded one never asks for more; it alone may be drawn narrower.
private struct HeaderPart: ViewModifier {
    var rest: CGFloat?
    @Environment(\.headerFolded) private var folded

    func body(content: Content) -> some View {
        content
            .fixedSize(horizontal: rest == nil, vertical: false)
            .background {
                GeometryReader {
                    Color.clear.preference(
                        key: HeaderWidth.self, value: .init(width: (rest ?? $0.size.width) + Space.pair, folded: folded))
                }
            }
    }
}

/// The controls' widths added up, and whether they were measured folded.
private struct HeaderWidth: PreferenceKey {
    struct Value: Equatable {
        var width: CGFloat = 0
        var folded = false
    }

    static let defaultValue = Value()
    static func reduce(value: inout Value, nextValue: () -> Value) {
        let next = nextValue()
        value = Value(width: value.width + next.width, folded: value.folded || next.folded)
    }
}

struct Tile: View {
    static let side: CGFloat = 20
    var symbol: String
    var tint: Tint

    var body: some View {
        RoundedRectangle(cornerRadius: Look.tileRadius, style: .continuous).fill(tint.color.gradient)
            .frame(width: Self.side, height: Self.side)
            .overlay { Image(systemName: symbol).font(Type.tile).foregroundStyle(.white) }
            .accessibilityHidden(true)
    }
}

extension EnvironmentValues {
    /// False for a page kept out of sight behind the one on screen: it leaves the title, toolbar and search alone.
    @Entry var pageActive = true
    /// True where the sidebar header folds its trailing edge (search to its icon, tabs to small words):
    /// the edge does not fit the window beside the panel.
    @Entry var headerFolded = false
    /// The words of a sub-tab row: small on a page and in a folded header, the toolbar's own size where the header has room.
    @Entry var subTabFont = Type.subNav
}

extension Binding where Value == Bool {
    /// What a page presents (a sheet, an alert, a question) shows only while the page is on screen. A kept page out of
    /// sight keeps it waiting, and shows it when it comes back.
    func onScreen(_ active: Bool) -> Binding<Bool> { Binding(get: { active && wrappedValue }, set: { wrappedValue = $0 }) }
}

extension Binding {
    func onScreen<T>(_ active: Bool) -> Binding<T?> where Value == T? {
        Binding<T?>(get: { active ? wrappedValue : nil }, set: { wrappedValue = $0 })
    }
}

/// What the page on screen puts in the header row (CONTAINERS.md section 2.2): trailing actions, and a
/// pushed page's own pills. One registry for the window, handed down by the root: a page registers on
/// appearing (only while it is the page on screen) and clears its own on disappearing, so a kept page
/// behind the one showing never lends the header its actions or pills.
@MainActor @Observable final class PageState {
    var trailing: [AnyView] = []
    var trailingOwner: UUID?
    /// The name the page on screen registered with `.page(_:)`; the header shows it.
    var title: String?
    var titleOwner: UUID?

    func setTitle(_ name: String, owner: UUID) {
        title = name
        titleOwner = owner
    }

    func clearTitle(owner: UUID) {
        if titleOwner == owner {
            title = nil
            titleOwner = nil
        }
    }
    var pills: RegisteredPills?
    var pillsOwner: UUID?
    /// What the page on screen picked, for the bottom bar (see `BottomBar` in Glass.swift): the bar
    /// reads it from here, so a screen registers its selection once instead of wiring the bar by hand.
    var bar: BarSelection?
    var barOwner: UUID?

    func setBar(_ selection: BarSelection?, owner: UUID) {
        bar = selection
        barOwner = selection == nil ? nil : owner
    }

    func clearBar(owner: UUID) {
        if barOwner == owner {
            bar = nil
            barOwner = nil
        }
    }
    /// The page's search field, first in the trailing group.
    var search: AnyView?
    var searchOwner: UUID?

    func setSearch(_ view: AnyView?, owner: UUID) {
        search = view
        searchOwner = view == nil ? nil : owner
    }

    func clearSearch(owner: UUID) {
        if searchOwner == owner {
            search = nil
            searchOwner = nil
        }
    }

    func setTrailing(_ views: [AnyView], owner: UUID) {
        trailing = views
        trailingOwner = owner
    }

    func clearTrailing(owner: UUID) {
        if trailingOwner == owner {
            trailing = []
            trailingOwner = nil
        }
    }

    func setPills(_ registered: RegisteredPills?, owner: UUID) {
        if let registered, let current = pills, current.priority > registered.priority, pillsOwner != owner {
            return
        }
        pills = registered
        pillsOwner = owner
    }

    func clearPills(owner: UUID) {
        if pillsOwner == owner {
            pills = nil
            pillsOwner = nil
        }
    }
}

/// What a pushed page puts in the header row's leading slot instead of its section's pills.
struct RegisteredPills {
    var priority: Int
    var view: AnyView
}

/// The handlers a page gives the header, as its latest render has them. The registry keeps what it was given when the
/// page came on screen; a handler that holds a value of the page is read from here at the press instead, or it would act
/// on the page as it was then.
@MainActor private final class Latest<Value> {
    var value: Value?

    /// Called from the page's own body, so it is never a render behind.
    func keep(_ value: Value) { self.value = value }
}

/// A page's actions, registered into the header row's trailing slot: there is no page title and no second
/// row, so the name a page carries is for VoiceOver only now.
private struct PageBar<Actions: View>: ViewModifier {
    var title: String
    var subtitle: String
    var actions: (() -> Actions)?
    @Environment(PageState.self) private var registry: PageState?
    @Environment(\.pageActive) private var active
    @State private var owner = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { update() }
            .onChange(of: active) { update() }
            .onChange(of: title) { update() }
            .onDisappear {
                registry?.clearTrailing(owner: owner)
                registry?.clearTitle(owner: owner)
            }
    }

    private func update() {
        let registry = registry
        guard let registry else { return }
        guard active else {
            registry.clearTrailing(owner: owner)
            registry.clearTitle(owner: owner)
            return
        }
        registry.setTitle(L10n.t(title), owner: owner)
        guard let actions else {
            registry.clearTrailing(owner: owner)
            return
        }
        // Built again on every render inside the wrapper, so a word read from the page's own state
        // (the sort's help, naming the order in force) never stands stale in the header. No label over them all: it
        // would take the place of each button's own, and VoiceOver would read the page's name for every one.
        registry.setTrailing(
            [
                AnyView(
                    RegisteredActions {
                        // A toolbar button is its words or its symbol, never both.
                        HStack(spacing: Space.pair) { actions() }
                            .labelStyle(.titleOnly).environment(\.inToolbar, true).buttonStyle(HeaderButtonStyle())
                    })
            ], owner: owner)
    }
}

/// A page's registered actions, rebuilt as the page's state moves: registration happens once, on
/// appearing, but what the actions read must stay current.
private struct RegisteredActions<Actions: View>: View {
    @ViewBuilder var make: () -> Actions

    var body: some View { make() }
}

/// Reads `pageActive` in a view of its own, so a kept page is not built again each time it goes on or off screen:
/// only what needs to know, such as its sheets, runs again.
struct OnPage<Base: View, Out: View>: View {
    @Environment(\.pageActive) private var active
    let base: Base
    let apply: (Base, Bool) -> Out
    var body: some View { apply(base, active) }
}

extension View {
    func onPage<Out: View>(@ViewBuilder _ apply: @escaping (Self, Bool) -> Out) -> OnPage<Self, Out> {
        OnPage(base: self, apply: apply)
    }
}

/// An arrow key pressed in a page's search field, for pages that walk a list from the field (Tools).
enum ArrowKey {
    case up, down, left, right
}

/// The page's search field, registered into the header row: first in its trailing group, at the same place on
/// every page that searches. Command F focuses it, Escape clears it.
private struct PageSearch: ViewModifier {
    @Binding var text: String
    var prompt: String
    var takesKeys = false
    var onSubmit: (() -> Void)?
    var onArrowKey: ((ArrowKey) -> KeyPress.Result)?
    @Environment(PageState.self) private var registry: PageState?
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.pageActive) private var active
    @State private var owner = UUID()
    @State private var latest = Latest<SearchHandlers>()

    func body(content: Content) -> some View {
        latest.keep(SearchHandlers(submit: onSubmit, arrow: onArrowKey))
        return
            content
            .onAppear { update() }
            .onChange(of: active) { update() }
            .onChange(of: prompt) { update() }
            .onDisappear { registry?.clearSearch(owner: owner) }
    }

    private func update() {
        guard let registry else { return }
        guard active else {
            registry.clearSearch(owner: owner)
            return
        }
        registry.setSearch(
            AnyView(
                HeaderSearchField(text: $text, prompt: prompt, font: Type.body, fill: Look.inkTrack)
                    // One field for one row: lists that share a row (Installed, Left Behind) share it and the keys in
                    // it; another row's page has its own, which starts folded.
                    .id(sidebarHeaderID(app?.spot))
                    .environment(\.searchTakesKeys, takesKeys)
                    .modifier(SearchKeys(latest: latest))),
            owner: owner)
    }
}

/// What a page does with its search field's keys.
private struct SearchHandlers {
    var submit: (() -> Void)?
    var arrow: ((ArrowKey) -> KeyPress.Result)?
}

/// A page search field's own keys: Return and the arrows, attached where the field now stands.
private struct SearchKeys: ViewModifier {
    var latest: Latest<SearchHandlers>

    func body(content: Content) -> some View {
        // A page that walks no list from the field leaves the arrows to it.
        if latest.value?.arrow != nil {
            content
                .onSubmit { latest.value?.submit?() }
                .onKeyPress(.upArrow, phases: [.down, .repeat]) { _ in walk(.up) }
                .onKeyPress(.downArrow, phases: [.down, .repeat]) { _ in walk(.down) }
                .onKeyPress(.leftArrow, phases: [.down, .repeat]) { _ in walk(.left) }
                .onKeyPress(.rightArrow, phases: [.down, .repeat]) { _ in walk(.right) }
        } else {
            content.onSubmit { latest.value?.submit?() }
        }
    }

    private func walk(_ key: ArrowKey) -> KeyPress.Result { latest.value?.arrow?(key) ?? .ignored }
}

extension EnvironmentValues {
    /// The search field takes the keys as it appears: a field a button opens, so you can type at once.
    @Entry var searchTakesKeys = false
}

/// A compact rounded field: magnifier, the page's prompt, a clear button while it holds words.
struct HeaderSearchField: View {
    @Binding var text: String
    var prompt: String
    var width: CGFloat = Look.searchWidth
    var font = Type.small
    var fill = Look.warmSubNavTrack
    var promptInk = Color(nsColor: .placeholderTextColor)
    /// Focus from outside (the sidebar search, ⌘K); nil keeps the field's own.
    var externalFocus: FocusState<Bool>.Binding?
    /// Whether this field answers ⌘F itself (a page's search does; the sidebar's stands down for it).
    var enabled = true
    @Environment(\.searchTakesKeys) private var takesKeys
    @Environment(\.headerFolded) private var folded
    @FocusState private var focused: Bool
    /// Opened from its icon where the header folds it; folds back empty and unfocused.
    @State private var expanded = false
    /// An expand asked for focus before the field existed; taken when it appears.
    @State private var focusWhenShown = false
    /// The field has held the keys: a page that wants them is given them once, not each time it folds back.
    @State private var hadKeys = false

    init(
        text: Binding<String>, prompt: String, width: CGFloat = Look.searchWidth, font: Font = Type.small,
        fill: Color = Look.warmSubNavTrack, promptInk: Color = Color(nsColor: .placeholderTextColor),
        externalFocus: FocusState<Bool>.Binding? = nil, enabled: Bool = true
    ) {
        _text = text
        self.prompt = prompt
        self.width = width
        self.font = font
        self.fill = fill
        self.promptInk = promptInk
        self.externalFocus = externalFocus
        self.enabled = enabled
    }

    private var focusBinding: FocusState<Bool>.Binding { externalFocus ?? $focused }

    var body: some View {
        // A field with the keys stays one while the header folds around it.
        if folded && !expanded && !focusBinding.wrappedValue && text.isEmpty {
            foldedIcon.onAppear { if takesKeys && !hadKeys { expand() } }
        } else {
            field
        }
    }

    /// The folded field: its icon alone, in the field's capsule. A press opens the field in place.
    private var foldedIcon: some View {
        Button(L10n.t("Search"), systemImage: "magnifyingglass") { expand() }
            .labelStyle(.iconOnly)
            .buttonStyle(HeaderButtonStyle())
            .environment(\.headerIcon, true)
            .help(prompt)
            .background {
                if enabled {
                    HiddenKey(title: L10n.t("Search"), key: "f") { expand() }
                }
            }
    }

    private func expand() {
        expanded = true
        focusWhenShown = true
    }

    private var field: some View {
        // The gap beside the magnifier matches the padding at the pill's ends, so the row reads evenly.
        HStack(spacing: Space.pair) {
            Image(systemName: "magnifyingglass").foregroundStyle(Look.muted).accessibilityHidden(true)
            // The prompt is drawn here, not by the field, so it reads the same while the field holds the
            // keys as while it does not: the caret stands at its start either way, as in a system search field.
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .focused(focusBinding)
                .onExitCommand { text = "" }
                .accessibilityLabel(prompt)
                .background(alignment: .leading) {
                    if text.isEmpty {
                        Text(prompt)
                            .foregroundStyle(promptInk)
                            .accessibilityHidden(true)
                    }
                }
            if !text.isEmpty {
                Button(L10n.t("Clear search"), systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(Look.muted)
                    .buttonStyle(.plain)
            }
        }
        .font(font)
        .padding(.horizontal, Space.pair)
        // Folded open, the field may shrink to what the header can spare; unfolded it is fixed,
        // as the panel's own search (width infinity) always was.
        .modifier(FieldFrame(width: width, flexible: folded))
        .liquidCapsule(fallback: fill)
        .background {
            if enabled {
                HiddenKey(title: L10n.t("Search"), key: "f") { focusBinding.wrappedValue = true }
            }
        }
        .onAppear {
            if (takesKeys && !hadKeys) || focusWhenShown {
                focusBinding.wrappedValue = true
                focusWhenShown = false
            }
        }
        .onChange(of: focusBinding.wrappedValue) { _, isFocused in
            if isFocused { hadKeys = true }
            if folded && !isFocused && text.isEmpty { expanded = false }
        }
    }
}

/// A search field's frame: fixed at its width, or flexible down to what a folded header can spare. One shape for both,
/// so a header folding or unfolding around the field never builds it again under the word being typed.
private struct FieldFrame: ViewModifier {
    var width: CGFloat
    var flexible: Bool

    func body(content: Content) -> some View {
        if width.isFinite {
            content
                .frame(minWidth: flexible ? Space.section * 3 : width, idealWidth: width, maxWidth: width)
                .frame(height: Look.subNavTrackHeight)
        } else {
            content.frame(width: width, height: Look.subNavTrackHeight)
        }
    }
}

/// A page's own pills (Results), registered into the header row's leading slot: the pushed page keeps its
/// pills where the section's were, so the header row is still one row. Priority decides when both speak.
/// `selectionBar`'s registrar: the page's selection, in `PageState` while the page is on screen.
private struct SelectionBarRegistration: ViewModifier {
    var summary: String?
    var secondary: [BarAction]
    var primaryTitle: String?
    var primaryEnabled: Bool
    var primaryBusy: Bool
    var primary: (() -> Void)?
    @Environment(PageState.self) private var state: PageState?
    @Environment(\.pageActive) private var active
    @State private var owner = UUID()
    @State private var latest = Latest<(secondary: [BarAction], primary: (() -> Void)?)>()

    func body(content: Content) -> some View {
        latest.keep((secondary, primary))
        return
            content
            .onAppear { update() }
            .onChange(of: active) { update() }
            .onChange(of: summary) { update() }
            .onChange(of: secondary.map(\.title)) { update() }
            .onChange(of: secondary.map(\.enabled)) { update() }
            .onChange(of: primaryTitle) { update() }
            .onChange(of: primaryEnabled) { update() }
            .onChange(of: primaryBusy) { update() }
            .onDisappear { state?.clearBar(owner: owner) }
    }

    private func update() {
        guard let state else { return }
        guard active else {
            state.clearBar(owner: owner)
            return
        }
        state.setBar(
            BarSelection(
                summary: summary,
                secondary: secondary.indices.map { i in
                    BarAction(title: secondary[i].title, enabled: secondary[i].enabled) { [latest] in
                        guard let now = latest.value?.secondary, now.indices.contains(i) else { return }
                        now[i].action()
                    }
                },
                primary: primaryTitle.map {
                    BarPrimaryAction(title: $0, enabled: primaryEnabled, busy: primaryBusy) { [latest] in latest.value?.primary?() }
                }),
            owner: owner)
    }
}

private struct SectionTabs<T: Hashable>: ViewModifier {
    var tabs: [T]
    @Binding var selection: T
    var title: (T) -> String
    @Environment(PageState.self) private var registry: PageState?
    @Environment(\.pageActive) private var active
    @State private var owner = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { update() }
            .onChange(of: active) { update() }
            .onChange(of: tabs) { update() }
            .onDisappear { registry?.clearPills(owner: owner) }
    }

    private func update() {
        guard let registry else { return }
        registry.setPills(
            active && tabs.count > 1
                ? RegisteredPills(
                    priority: 1, view: AnyView(SubTabTrack(tabs: tabs, selection: $selection, fill: Look.inkTrack, title: title)))
                : nil,
            owner: owner)
    }
}

/// One capsule track of sub-tab pills: words only, the tab you are in filled. The arrow keys walk it.
struct SubTabTrack<T: Hashable>: View {
    var tabs: [T]
    @Binding var selection: T
    /// The track before macOS 26; the header's is the one its other capsules stand on.
    var fill = Look.warmSubNavTrack
    var title: (T) -> String
    @Namespace private var pill
    /// In a sheet the chosen tab is the white pill; on a page it is the grey lift.
    @Environment(\.inPanel) private var inPanel

    var body: some View {
        HStack(spacing: Space.line) {
            ForEach(tabs, id: \.self) { tab in
                if tab == selection {
                    Button(title(tab)) { selection = tab }
                        .buttonStyle(.subNavChosen)
                        .background { ChosenPill(fill: inPanel ? Look.navChosen : Look.warmSubNavSelected, in: pill) }
                        .accessibilityAddTraits(.isSelected)
                } else {
                    Button(title(tab)) { selection = tab }
                        .buttonStyle(SubNavPillStyle())
                }
            }
        }
        .padding(Space.line)
        .frame(height: Look.subNavTrackHeight)
        .moves(with: selection, Motion.quick)
        .liquidCapsule(fallback: fill)
        .focusable()
        .focusEffectDisabled()
        .onMoveCommand { direction in
            guard let here = tabs.firstIndex(of: selection) else { return }
            switch direction {
            case .left where here > 0: selection = tabs[here - 1]
            case .right where here + 1 < tabs.count: selection = tabs[here + 1]
            default: break
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }
}

/// One word of the sub-tab row at rest: quiet beside the tab you are in.
struct SubNavPillStyle: ButtonStyle {
    @Environment(\.subTabFont) private var font

    func makeBody(configuration: Configuration) -> some View {
        RestingWord(configuration: configuration, font: font, inset: Space.item, height: Look.subNavHeight)
    }
}

/// One word of the sub-tab row in the tab you are in: filled by the row's sliding `ChosenPill`.
struct SubNavChosenStyle: ButtonStyle {
    /// In a sheet the chosen tab is the white pill with dark words; on a page it is the grey lift.
    @Environment(\.inPanel) private var inPanel
    @Environment(\.subTabFont) private var font

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(font)
            .foregroundStyle(inPanel ? Look.onNavChosen : Look.warmPrimary)
            .padding(.horizontal, Space.item)
            .frame(height: Look.subNavHeight)
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension ButtonStyle where Self == SubNavChosenStyle {
    /// The sub-tab row's chosen word: see `SubNavChosenStyle`.
    static var subNavChosen: Self { SubNavChosenStyle() }
}

/// Where a template's bottom bar comes from: none, the selection registered in `PageState`, or the
/// template's own bar slot. Internal to the templates; screens pick by which initializer they call.
enum BarSlot {
    case hidden
    case registered
    case custom(AnyView, shown: Bool)
}

/// One page's frame: the header row over the column, the column as safe area (a scroll view still fills
/// the window, so its scroller sits at the window's edge while its rows stay in the column), and the
/// floating bar over the end of the content. The templates below differ only in the column's height and
/// alignment and in whether the bar is theirs or the registered selection's.
/// The column shapes the scaffold knows: the hero's centred top, the list's top-leading, and the wide
/// shapes (grid, split) filling what is left. Internal: the public templates are the types above.
enum ColumnShape {
    case hero, list, wide

    var fillsHeight: Bool { self == .wide }
    var heroAligned: Bool { self == .hero }
}

private struct PageScaffold<Content: View>: View {
    var shape: ColumnShape
    var bar: BarSlot
    /// A hero that stands in the middle of the room below the header while it fits. A longer one starts at the top.
    var centred = false
    @ViewBuilder var content: () -> Content
    @Environment(PageState.self) private var state: PageState?
    @State private var width: CGFloat = 0

    var body: some View {
        if shape.heroAligned {
            column.frame(maxHeight: .infinity, alignment: centred ? .center : .top)
        } else {
            column
        }
    }

    @ViewBuilder private var column: some View {
        let base = content()
            .frame(
                maxWidth: .infinity, maxHeight: shape.fillsHeight ? .infinity : nil,
                alignment: shape.heroAligned ? .top : .topLeading
            )
            // The one page column beside the panel (the map fills it too), centred only beyond it.
            .safeAreaPadding(.horizontal, Look.gutter(width))
            // The header floats over the page with no row of its own, so the column starts right below
            // it instead of leaving an empty band where a header row once stood.
            .padding(.top, Look.settingsHeader + Space.pair)
            // Safe area, not padding: a list runs on to the window's edge, under the bar, and its last row still clears it.
            .safeAreaPadding(.bottom, Space.section)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        switch bar {
        case .hidden:
            base
        case .registered:
            base.bottomBar(shown: state?.bar != nil) { BottomBar() }
        case .custom(let view, let shown):
            base.bottomBar(shown: shown) { view }
        }
    }
}

/// A hero page: the centred reading column, mascot or headline over one line and the one capsule button.
struct HeroPage<Content: View>: View {
    var centred: Bool
    var content: Content

    init(centred: Bool = false, @ViewBuilder content: () -> Content) {
        self.centred = centred
        self.content = content()
    }

    var body: some View {
        PageScaffold(shape: .hero, bar: .hidden, centred: centred) { content }
    }
}

/// A list page: the window's width at the one side margin: the Apps lists and every pushed list page.
/// Without a bar slot, the bar is the selection registered in `PageState` (`selectionBar`): it floats
/// over the end of the list while a selection stands. With one, the slot is the bar, states and all.
struct ListPage<Content: View, Bar: View>: View {
    var bar: BarSlot
    var content: Content

    init(bar: BarSlot, content: Content) {
        self.bar = bar
        self.content = content
    }

    var body: some View {
        PageScaffold(shape: .list, bar: bar) { content }
    }
}

extension ListPage where Bar == EmptyView {
    /// The page on its own: the bar, when there is one, is the selection registered in `PageState`.
    init(@ViewBuilder content: () -> Content) {
        self.init(bar: .registered, content: content())
    }
}

extension ListPage {
    /// The page with its own bar slot, shown as drawn.
    init(@ViewBuilder content: () -> Content, @ViewBuilder bar: () -> Bar) {
        self.init(bar: .custom(AnyView(bar()), shown: true), content: content())
    }
}

/// A grid page: the wide column filling the rest of the height: the Status cards. Its bar slots work
/// as `ListPage`'s do.
struct GridPage<Content: View, Bar: View>: View {
    var bar: BarSlot
    var content: Content

    init(bar: BarSlot, content: Content) {
        self.bar = bar
        self.content = content
    }

    var body: some View {
        PageScaffold(shape: .wide, bar: bar) { content }
    }
}

extension GridPage where Bar == EmptyView {
    /// The page on its own: the bar, when there is one, is the selection registered in `PageState`.
    init(@ViewBuilder content: () -> Content) {
        self.init(bar: .registered, content: content())
    }
}

extension GridPage {
    /// The page with its own bar slot, shown as drawn.
    init(@ViewBuilder content: () -> Content, @ViewBuilder bar: () -> Bar) {
        self.init(bar: .custom(AnyView(bar()), shown: true), content: content())
    }
}

/// A split page: the wide column filling the rest of the height, the Analyze map beside its list. Its
/// bar slots work as `ListPage`'s do.
struct SplitPage<Content: View, Bar: View>: View {
    var bar: BarSlot
    var content: Content

    init(bar: BarSlot, content: Content) {
        self.bar = bar
        self.content = content
    }

    var body: some View {
        PageScaffold(shape: .wide, bar: bar) { content }
    }
}

extension SplitPage where Bar == EmptyView {
    /// The page on its own: the bar, when there is one, is the selection registered in `PageState`.
    init(@ViewBuilder content: () -> Content) {
        self.init(bar: .registered, content: content())
    }
}

extension SplitPage {
    /// The page with its own bar slot, shown as drawn.
    init(@ViewBuilder content: () -> Content, @ViewBuilder bar: () -> Bar) {
        self.init(bar: .custom(AnyView(bar()), shown: true), content: content())
    }
}

extension View {
    /// The one page column, `Look.pageWidth` at most, centred, never closer than `Look.margin` to the window's edge.
    /// Every page, the floating bar and Ask sit in it, so every screen has the same edges.
    func pageColumn(alignment: Alignment = .topLeading) -> some View {
        frame(maxWidth: Look.pageWidth, alignment: alignment)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, Look.margin)
    }

    /// A page's own pills in the header's trailing edge: Clean's results and Folders, whose lists the sidebar does not carry.
    func sectionTabs<T: Hashable>(_ tabs: [T], selection: Binding<T>, title: @escaping (T) -> String) -> some View {
        modifier(SectionTabs(tabs: tabs, selection: selection, title: title))
    }

    // The templates as modifiers, for screens not yet on the types above: each is its type with this
    // screen's content in the content slot. New screens write `HeroPage { ... }` (and kin) directly.
    func heroPage(centred: Bool = false) -> some View { HeroPage(centred: centred) { self } }

    func listPage() -> some View { ListPage { self } }

    func listPage<Bar: View>(shown: Bool = true, @ViewBuilder bottomBar: () -> Bar) -> some View {
        PageScaffold(shape: .list, bar: .custom(AnyView(bottomBar()), shown: shown)) { self }
    }

    func dashboardPage() -> some View { GridPage { self } }

    func dashboardPage<Bar: View>(shown: Bool = true, @ViewBuilder bottomBar: () -> Bar) -> some View {
        PageScaffold(shape: .wide, bar: .custom(AnyView(bottomBar()), shown: shown)) { self }
    }

    func splitPage() -> some View { SplitPage { self } }

    func splitPage<Bar: View>(shown: Bool = true, @ViewBuilder bottomBar: () -> Bar) -> some View {
        PageScaffold(shape: .wide, bar: .custom(AnyView(bottomBar()), shown: shown)) { self }
    }

    /// Registers what is picked for the bottom bar: the summary words, any quiet actions, and the one
    /// filled action. The template's `BottomBar` reads it from `PageState`, so the screen never wires
    /// the bar by hand; it re-registers as the summary or the action's words, state or availability
    /// change, and clears when it leaves or another page comes on screen.
    func selectionBar(
        summary: String?, secondary: [BarAction] = [], primaryTitle: String? = nil,
        primaryEnabled: Bool = true, primaryBusy: Bool = false, primary: (() -> Void)? = nil
    ) -> some View {
        modifier(
            SelectionBarRegistration(
                summary: summary, secondary: secondary, primaryTitle: primaryTitle,
                primaryEnabled: primaryEnabled, primaryBusy: primaryBusy, primary: primary))
    }

    /// A page with no surface of its own: see `PlainSheet`, whose shim this is for screens not yet on the type.
    func plainSheet() -> some View { PlainSheet { self } }

    /// Searches what is on the page, with Command F. No field is drawn; a page may focus its own with the key.
    func pageSearch(
        _ text: Binding<String>, prompt: String, takesKeys: Bool = false,
        onSubmit: (() -> Void)? = nil, onArrowKey: ((ArrowKey) -> KeyPress.Result)? = nil
    ) -> some View {
        modifier(PageSearch(text: text, prompt: prompt, takesKeys: takesKeys, onSubmit: onSubmit, onArrowKey: onArrowKey))
    }

    /// A page: its name in the toolbar, and its actions on the right, each with its word as well as its symbol.
    func page<Actions: View>(_ title: String, subtitle: String = "", @ViewBuilder actions: @escaping () -> Actions) -> some View {
        modifier(PageBar(title: title, subtitle: subtitle, actions: actions))
    }

    func page(_ title: String, subtitle: String = "") -> some View {
        modifier(PageBar<EmptyView>(title: title, subtitle: subtitle, actions: nil))
    }
}

/// How a list is ordered, as plain words at the right of its header row: the order in force is bold, the rest quiet.
/// A word may carry an arrow when `arrow` says its order has a direction worth showing.
struct SortHeader<Value: Hashable>: View {
    @Binding var selection: Value
    var values: [Value]
    var arrow: (Value) -> Bool
    var title: (Value) -> String

    init(
        _ selection: Binding<Value>, of values: [Value], arrow: @escaping (Value) -> Bool = { _ in false },
        title: @escaping (Value) -> String
    ) {
        _selection = selection
        self.values = values
        self.arrow = arrow
        self.title = title
    }

    var body: some View {
        HStack(spacing: Space.group) {
            Spacer(minLength: Space.item)
            ForEach(values, id: \.self) { value in
                let chosen = value == selection
                if chosen {
                    // The order in force: its word bold, and which way it runs as a small arrow.
                    Button {
                        selection = value
                    } label: {
                        HStack(spacing: Space.line) {
                            Text(title(value))
                            Image(systemName: arrow(value) ? "arrow.up" : "arrow.down").font(Type.sortArrow)
                        }
                    }
                    .buttonStyle(.sortChosen)
                    .accessibilityLabel(title(value))
                    .accessibilityValue(arrow(value) ? "Oldest first" : "Largest first")
                    .accessibilityAddTraits(.isSelected)
                } else {
                    Button(title(value)) { selection = value }
                        .buttonStyle(SortTabStyle())
                }
            }
        }
    }
}

/// One sort word at rest: quiet beside the order in force.
private struct SortTabStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Type.sortIdle)
            .foregroundStyle(Look.warmMuted)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

/// One sort word in the order in force: bold in the text color.
private struct SortTabChosenStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Type.sortActive)
            .foregroundStyle(Look.warmInk)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

extension ButtonStyle where Self == SortTabChosenStyle {
    /// The sort word in force: see `SortTabChosenStyle`.
    static var sortChosen: Self { SortTabChosenStyle() }
}
