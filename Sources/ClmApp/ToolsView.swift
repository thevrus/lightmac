import AppKit
import SwiftUI

/// The Tools page, laid out as Raycast lays out a grid command: a search field on top, the tools in named groups with
/// their counts, and no bar at the foot: a tile is its own button. Type to filter,
/// arrows to move, Return to run; the pointer chooses as it passes, as in Raycast. Settings, updates and About stay
/// where a Mac app keeps them (the app menu, the logo menu, ⌘,), not on this page.
struct ToolsView: View {
    @Environment(AppModel.self) private var app
    @State private var query = ""
    /// The chosen tile's id. Nil: the first one shown.
    @State private var chosenID: String?
    @State private var gridWidth: CGFloat = 0
    @Environment(\.pageActive) private var active

    var body: some View {
        @Bindable var tools = app.tools
        let groups = shown
        let chosen = chosen(in: groups)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.section) {
                    if groups.isEmpty {
                        Text(L10n.t("No tool matches “%@”.", query)).foregroundStyle(Look.warmMuted)
                    }
                    ForEach(groups, id: \.title) { group in
                        section(group, chosen: chosen?.id)
                    }
                }
                .pageColumn(alignment: .topLeading)
                .padding(.top, Space.pair)
                .padding(.bottom, Space.lead * 2)
            }
            .topFade()
            // The header field carries the keys: it takes them on appearing, arrows walk the tiles,
            // Return runs the chosen one. Both work out the tiles as they are at the press: a word typed and Return
            // may arrive before the page is drawn again.
            .pageSearch(
                $query, prompt: L10n.t("Search tools"), takesKeys: true,
                onSubmit: { self.chosen(in: shown)?.action() },
                onArrowKey: { walk($0, proxy) })
        }
        .onChange(of: query) { chosenID = nil }
        .onAppear { app.tools.refresh() }
        .successToast($tools.notice)
        // No action bar: a tile is the button, and Return runs the chosen one.
        .dashboardPage()
    }

    /// The tools the typed words leave.
    private var shown: [Group] { Self.shown(Self.groups(app), matching: query) }

    /// The tile Return runs: the one a key or the pointer chose while it is on show, else the first.
    private func chosen(in groups: [Group]) -> Tool? {
        let flat = groups.flatMap(\.tools)
        return flat.first { $0.id == chosenID } ?? flat.first
    }

    private func walk(_ key: ArrowKey, _ proxy: ScrollViewProxy) -> KeyPress.Result {
        let groups = shown
        let from = chosen(in: groups)?.id
        switch key {
        case .down: return step(Self.vertical(1, in: Self.rows(groups, columns: columns), from: from), proxy)
        case .up: return step(Self.vertical(-1, in: Self.rows(groups, columns: columns), from: from), proxy)
        // Among typed words the side arrows are the field's.
        case .right, .left:
            guard query.isEmpty else { return .ignored }
            return step(Self.sideways(key == .right ? 1 : -1, in: groups.flatMap(\.tools), from: from), proxy)
        }
    }

    /// Chooses the tile a key moved to and brings it into view; a key with nowhere to go is still the page's.
    private func step(_ id: String?, _ proxy: ScrollViewProxy) -> KeyPress.Result {
        guard let id else { return .ignored }
        chosenID = id
        proxy.scrollTo(id)
        return .handled
    }

    private func section(_ group: Group, chosen: String?) -> some View {
        VStack(alignment: .leading, spacing: Space.item) {
            // Every tile is in view, so only a search's results are counted.
            SectionHeader(title: group.title, count: query.isEmpty ? nil : group.tools.count)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Look.toolTileMinWidth), spacing: Space.item)], spacing: Space.item) {
                ForEach(group.tools) { tool in
                    ToolTile(
                        symbol: tool.symbol, hue: tool.hue, title: tool.title, line: tool.line, on: tool.on, keys: tool.keys,
                        busy: tool.busy, isChosen: tool.id == chosen, action: tool.action
                    )
                    .id(tool.id)
                    .onHover { inside in if inside { chosenID = tool.id } }
                }
            }
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: {
                gridWidth = $0
            }
        }
    }

    /// Tiles in a row at the grid's width, so Up and Down move a whole row as in Raycast's grid.
    private var columns: Int {
        let step = Look.toolTileMinWidth + Space.item
        return max(1, Int((gridWidth + Space.item) / step))
    }

    /// The tiles as the grid lays them out: each group's tools in rows of `columns`, every group starting a row.
    static func rows(_ groups: [Group], columns: Int) -> [[String]] {
        groups.flatMap { group in
            stride(from: 0, to: group.tools.count, by: max(1, columns)).map { start in
                group.tools[start..<min(start + max(1, columns), group.tools.count)].map(\.id)
            }
        }
    }

    /// The tile one row up or down, in the same column or the row's last when the row is shorter.
    static func vertical(_ step: Int, in rows: [[String]], from id: String?) -> String? {
        guard let first = rows.first?.first else { return nil }
        guard let id, let row = rows.firstIndex(where: { $0.contains(id) }), let column = rows[row].firstIndex(of: id)
        else { return first }
        let next = row + step
        guard rows.indices.contains(next) else { return id }
        return rows[next][min(column, rows[next].count - 1)]
    }

    /// The tile before or after, in reading order.
    static func sideways(_ step: Int, in flat: [Tool], from id: String?) -> String? {
        guard !flat.isEmpty else { return nil }
        let now = id.flatMap { id in flat.firstIndex { $0.id == id } } ?? 0
        return flat[min(max(0, now + step), flat.count - 1)].id
    }

    // MARK: The tools

    /// One tile's words and what it does. `on` is a switch's state; nil for a tool that is not a switch.
    struct Tool: Identifiable {
        var id: String
        var symbol: String
        var hue: Color
        var title: String
        var line: String
        var on: Bool?
        var keys: String?
        var busy = false
        /// Other words for it, searched but never shown.
        var keywords = ""
        var action: () -> Void
    }

    struct Group {
        var title: String
        var tools: [Tool]
    }

    static func groups(_ app: AppModel) -> [Group] {
        [
            Group(title: L10n.t("Quick tools"), tools: quick(app)),
            Group(title: L10n.t("More tools"), tools: places(app)),
        ]
    }

    /// Every group while the field is empty; typed words make one group of the matches, best first, as the command
    /// bar ranks them.
    static func shown(_ groups: [Group], matching query: String) -> [Group] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return groups }
        typealias Scored = (tool: Tool, order: Int, score: Int)
        var scored: [Scored] = []
        for (order, tool) in groups.flatMap(\.tools).enumerated() {
            let points = PaletteSearch.score(needle, title: tool.title, hint: tool.line, keywords: tool.keywords)
            if points > 0 { scored.append((tool, order, points)) }
        }
        let ranked = scored.sorted { (a: Scored, b: Scored) -> Bool in
            a.score != b.score ? a.score > b.score : a.order < b.order
        }.map(\.tool)
        return ranked.isEmpty ? [] : [Group(title: L10n.t("Results"), tools: ranked)]
    }

    /// The switches and one-shot tools: each does one thing a person needs.
    static func quick(_ app: AppModel) -> [Tool] {
        let awake = KeepAwake.shared
        let tools = app.tools
        return [
            Tool(
                id: "awake", symbol: "cup.and.saucer", hue: Hue.indigo, title: L10n.t("Keep Screen On"),
                line: L10n.t("Stops the screen from going dark."), on: awake.isOn, keywords: "awake caffeine sleep"
            ) { awake.toggle() },
            Tool(
                id: "speed", symbol: "speedometer", hue: Hue.teal, title: L10n.t("Internet Speed"),
                line: tools.testingSpeed
                    ? L10n.t("Testing, about 15 seconds…")
                    : tools.speed?.figures ?? L10n.t("Tests how fast your internet is right now."),
                busy: tools.testingSpeed, keywords: "speed test wifi network download upload slow internet"
            ) { tools.testSpeed() },
            Tool(
                id: "eject", symbol: "eject", hue: Hue.green, title: L10n.t("Eject All Disks"),
                line: L10n.t("Safely ejects USB drives, cards and disk images, so you can unplug."), busy: tools.ejecting,
                keywords: "usb drive unmount external card"
            ) { tools.ejectDisks() },
            Tool(
                id: "wipe", symbol: "paintbrush", hue: Hue.sky, title: L10n.t("Clean Screen"),
                line: L10n.t("Blacks out the screen and locks the keys, so you can wipe both."),
                keywords: "wipe dust black keyboard clean keys"
            ) { ScreenWipe.shared.start() },
            Tool(
                id: "icons", symbol: "menubar.dock.rectangle", hue: Hue.purple, title: L10n.t("Hide Desktop Icons"),
                line: L10n.t("Hides the icons on your desktop, for a screen share."), on: tools.desktopHidden,
                keywords: "desktop clutter presentation"
            ) { tools.askDesktop() },
        ]
    }

    /// The pages opened from here, each with the ⌘ digit it already has. AI Tool Cleanup only where AI tools are on
    /// this Mac.
    static func places(_ app: AppModel) -> [Tool] {
        var out = [
            Tool(
                id: "ask", symbol: "bubble.left", hue: Hue.blue, title: L10n.t("Ask AI"), line: L10n.t("Ask anything about your Mac."),
                keys: "⌘\(Area.askKey)", keywords: "question help chat"
            ) { app.spot = Spot(place: .ask) },
            Tool(
                id: "speedUp", symbol: Area.speedUp.symbol, hue: Hue.lime, title: Area.speedUp.title,
                line: L10n.t("Quick fixes that keep your Mac running well."), keys: "⌘\(Area.speedUp.key)",
                keywords: "slow fast maintenance"
            ) { app.choose(.speedUp) },
            Tool(
                id: "startup", symbol: Area.startup.symbol, hue: Hue.pink, title: Area.startup.title,
                line: L10n.t("Choose what opens when your Mac starts."), keys: "⌘\(Area.startup.key)",
                keywords: "login items boot"
            ) { app.choose(.startup) },
        ]
        if app.showsAITools {
            out.append(
                Tool(
                    id: "ai", symbol: "brain", hue: Hue.purple, title: L10n.t("AI Tools"),
                    line: L10n.t("Clears what AI apps leave behind."),
                    keywords: "claude chatgpt cursor"
                ) { app.go(.clean, route: [.page(.ai)]) })
        }
        out.append(
            Tool(
                id: "history", symbol: "clock", hue: Hue.green, title: L10n.t("History"),
                line: L10n.t("See what was cleaned, and put it back."),
                keywords: "undo restore trash"
            ) { app.showHistory() })
        return out
    }
}
