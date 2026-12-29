import CleanKit
import SwiftUI

/// Status: the Mac's health and what each app uses, on one page. Eight cards, then the process
/// table. Reads only while open; Quit and Force Quit both ask first.
struct ActivityView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let model = app.activity
        StatusScreen(model: model)
            .confirmationDialog(
                "Quit \(model.quitting?.name ?? "")?",
                isPresented: Binding(get: { model.quitting != nil }, set: { if !$0 { model.quitting = nil } }), presenting: model.quitting
            ) { picked in
                Button(L10n.t("Quit")) { model.quit(picked) }
            } message: { _ in
                Text(L10n.t("It quits the normal way and asks about unsaved work."))
            }
            .confirmationDialog(
                ForceQuitWords.title(model.forceQuitting?.name ?? ""),
                isPresented: Binding(get: { model.forceQuitting != nil }, set: { if !$0 { model.forceQuitting = nil } }),
                presenting: model.forceQuitting
            ) { picked in
                Button(L10n.t("Force Quit"), role: .destructive) { model.forceQuit(picked) }
            } message: { picked in
                Text(ForceQuitWords.message(model.forceQuitPlan(picked)))
            }
            .alert(
                L10n.t("Couldn’t Finish"),
                isPresented: Binding(get: { model.forceQuitFailure != nil }, set: { if !$0 { model.forceQuitFailure = nil } })
            ) {
                Button(L10n.t("OK")) {}
            } message: {
                Text(model.forceQuitFailure ?? "")
            }
            // No header row: sampling is live while the screen is open, so there is nothing to refresh.
            .whileVisible {
                // `CLM_DEMO=status-loading` holds the page before its first reading, for screenshots.
                guard ProcessInfo.processInfo.environment["CLM_DEMO"] != "status-loading" else { return }
                await model.watch()
            }
            // FileVault, the firewall and backups are changed in System Settings: look again when the person comes back.
            // It starts a few macOS tools, so never while the page is hidden.
            .whileVisible {
                await app.mac.load()
                let returns = NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification).map { _ in }
                for await _ in returns { await app.mac.load() }
            }
            .whileVisible { await app.battery.watchCharger() }
            .onAppear { model.setChip(app.mac.snapshot?.identity.chip) }
            .onChange(of: app.mac.snapshot?.identity.chip) { chip in model.setChip(chip) }
    }
}

/// The line under a part of macOS: what it does, when it is one macOS ships and we know.
private func macOSNote(_ app: ActivityApp) -> String { app.macOSSummary ?? "Part of macOS" }

/// At most three words of a longer line, for a table row; the whole line is the row's tooltip.
private func shortSecondary(_ full: String) -> String {
    full.split(separator: " ").prefix(3).joined(separator: " ")
        .trimmingCharacters(in: CharacterSet(charactersIn: ",."))
}

/// The icon an app row shows: the app's own, or a plain one for a part of macOS.
@MainActor private func icon(_ app: ActivityApp) -> some View {
    (app.isMacOS ? RowIcon("gearshape") : RowIcon(AppIcons.face(path: app.bundle, name: app.name)))
        .face(StatusColumns.icon)
        .frame(width: StatusColumns.icon, height: StatusColumns.icon)
}

// MARK: The screen

/// One page: the grid of cards, the process table, then what the old Basic page ended with
/// (apps not used lately, and This Mac), so nothing the screen offered is gone.
/// The process table's one column spec: header and rows both lay out from these widths.
enum StatusColumns {
    static let memory: CGFloat = 76
    static let bar: CGFloat = 48
    static let cpu: CGFloat = 62
    static let power: CGFloat = 52
    static let pid: CGFloat = 94
    static let menu: CGFloat = 30
    static let menuHit: CGFloat = 24
    static let leading: CGFloat = 33
    static let thinBarHeight: CGFloat = 4
    static let accentWidth: CGFloat = 2
    static let accentHeight: CGFloat = 16
    static let rowHeight: CGFloat = 30
    static let icon: CGFloat = 16
    /// The most cards side by side. The eight stand in three rows of three: seven of one column, and Storage of two.
    static let cardColumns = 3
    /// The narrowest card the grid draws: below it the grid drops a column rather than squeeze the words,
    /// so a name, its line and its number always fit side by side.
    static let narrowestCard: CGFloat = 240

    /// How many cards sit side by side at `width`: three while each keeps `narrowestCard`, then two, then one.
    static func columns(for width: CGFloat) -> Int {
        let fit = Int((width + Space.item) / (narrowestCard + Space.item))
        return min(cardColumns, max(1, fit))
    }
}

private struct StatusScreen: View {
    @Bindable var model: ActivityModel
    @Environment(AppModel.self) private var app
    /// The card grid's width, read from the grid itself: it sets how many cards sit side by side.
    /// Seeded at the page width so the first layout is the wide one; the reading corrects it.
    @State private var gridWidth: CGFloat = Look.pageWidth

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.group) {
                    cardGrid
                    // This Mac right under the cards, above the long process list, so it is seen without scrolling.
                    ThisMacGroup()
                        .card()
                        .id("thisMac")
                    // Its own view: a reading each second redraws the cards, never the table's rows.
                    ProcessTable(model: model)
                    if !model.idleApps.isEmpty {
                        VStack(alignment: .leading, spacing: Space.pair) {
                            Text(L10n.t("Not used lately")).font(Type.heading)
                            IdleAppsList(idle: model.idleApps, model: model)
                        }
                        .card()
                    }
                }
                .coordinateSpace(.named(Look.skeletonSpace))
                .pageColumn(alignment: .topLeading)
                .padding(.top, Space.pair)
                .padding(.bottom, Space.group)
            }
            .topFade()
            .onAppear { scrollToThisMac(proxy) }
            .onChange(of: app.thisMacRequested) { scrollToThisMac(proxy) }
        }
        .dashboardPage()
    }

    /// The cards, three to a row while each keeps its words, two on a smaller window, one on a narrow one: they
    /// reflow and never squeeze. Every card takes its height from the one token.
    private var cardGrid: some View {
        let columns = StatusColumns.columns(for: gridWidth)
        let rows = cardRows(columns: columns)
        let gap = Space.item
        return GeometryReader { box in
            let unit = (box.size.width - gap * CGFloat(columns - 1)) / CGFloat(columns)
            VStack(alignment: .leading, spacing: gap) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: gap) {
                        ForEach(row) { card in
                            // Storage ends the grid and fills what its row has left.
                            let span = card.kind == .disk ? columns - (row.count - 1) : 1
                            Group {
                                if card.kind == .disk {
                                    StorageCard(card: card, wide: span > 1)
                                } else {
                                    MetricCard(card: card, model: model)
                                }
                            }
                            .frame(width: unit * CGFloat(span) + gap * CGFloat(span - 1), height: Look.statusCardHeight)
                        }
                    }
                }
            }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { gridWidth = $0 }
        .frame(height: CGFloat(rows.count) * Look.statusCardHeight + gap * CGFloat(max(0, rows.count - 1)))
    }

    private func cardRows(columns: Int) -> [[ActivityCard]] {
        // Storage last: it is the one card that can be wider than a column.
        let cards = model.cards.filter { $0.kind != .disk } + model.cards.filter { $0.kind == .disk }
        return stride(from: 0, to: cards.count, by: columns).map { start in
            Array(cards[start..<min(start + columns, cards.count)])
        }
    }

    /// "About This Mac" by its old name lands here, scrolled to the last group.
    private func scrollToThisMac(_ proxy: ScrollViewProxy) {
        guard app.thisMacRequested else { return }
        app.thisMacRequested = false
        proxy.scrollTo("thisMac", anchor: .top)
    }
}

// MARK: Process table

/// The table of apps, then every process under a fold. It reads only the table's sample, sort and core count, so the
/// one-second card readings never redraw it; its rows are lazy, so only the ones on screen are built and laid out.
private struct ProcessTable: View {
    var model: ActivityModel
    @State private var query = ""
    @State private var showsProcesses = false
    @State private var showsAllProcesses = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            tableHeader
            if model.sample == nil {
                skeletonRows
            } else {
                let cores = model.tableCores
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(model.filteredApps(query)) { a in AppRow(app: a, cores: cores, model: model) }
                }
                Fold(isOpen: $showsProcesses) {
                    let list = model.filteredProcesses(query)
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(showsAllProcesses ? list : Array(list.prefix(100))) { p in ProcessLine(process: p) }
                    }
                    if list.count > 100 {
                        Button(showsAllProcesses ? "Show Fewer" : "Show All \(list.count)") { showsAllProcesses.toggle() }
                            .padding(.vertical, Space.line)
                    }
                } label: {
                    HStack(spacing: Space.item) {
                        VStack(alignment: .leading, spacing: Space.line) {
                            Text(L10n.t("All Processes")).font(Type.body).foregroundStyle(Look.ink).lineLimit(1)
                            Text(L10n.t("Every process on its own, for developers")).detail().lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(model.processes.count)")
                            .font(Type.body).foregroundStyle(Look.ink).monospacedDigit().lineLimit(1)
                    }
                    .frame(minHeight: Look.macRowDetailedHeight)
                }
                TableStatusLine(model: model)
            }
        }
        .card(Space.item)
        // The table's filter stands in the header with every other page's search (Command F).
        .pageSearch($query, prompt: L10n.t("Search"))
    }

    /// The first app reading takes a few seconds: rows of blocks in the table's own columns until then.
    private var skeletonRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<8, id: \.self) { row in
                HStack(spacing: Space.pair) {
                    Color.clear.frame(width: StatusColumns.accentWidth)
                    SkeletonBar(width: StatusColumns.icon, height: StatusColumns.icon)
                    // Names differ in length, so their blocks do too.
                    SkeletonBar(width: Look.skeletonLine.width + CGFloat(row * 37 % 60), height: Look.skeletonLine.height)
                    Spacer(minLength: Space.item)
                    SkeletonBar(width: StatusColumns.bar, height: Look.skeletonLine.height)
                    SkeletonBar(width: StatusColumns.bar, height: Look.skeletonLine.height)
                    Color.clear.frame(width: StatusColumns.menu)
                }
                .frame(height: StatusColumns.rowHeight)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.t("Measuring…"))
    }

    private var tableHeader: some View {
        HStack(spacing: Space.pair) {
            // The heading starts where the rows' icons do.
            Color.clear.frame(width: StatusColumns.accentWidth)
            sortButton(L10n.t("Name (%lld)", model.sample?.apps.count ?? 0), .name, alignment: .leading)
            Spacer(minLength: Space.item)
            sortButton(L10n.t("Memory"), .memory, alignment: .trailing).frame(width: StatusColumns.memory, alignment: .trailing)
            Text(L10n.t("% CPU")).frame(width: StatusColumns.bar + Space.line + StatusColumns.cpu, alignment: .trailing)
            sortButton(L10n.t("Energy"), .energy, alignment: .trailing).frame(width: StatusColumns.power, alignment: .trailing)
            sortButton(L10n.t("Process No."), .pid, alignment: .trailing).frame(width: StatusColumns.pid, alignment: .trailing)
        }
        .statusLabel()
        .foregroundStyle(Look.statusLabelTone)
        .padding(.bottom, Space.pair)
    }

    private func sortButton(_ title: String, _ sort: ActivitySort, alignment: Alignment) -> some View {
        Button {
            model.sort = sort
        } label: {
            HStack(spacing: Space.line) {
                Text(model.sort == sort ? "\(title) \u{2193}" : title).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: alignment)
        }
        .bare()
        .accessibilityLabel(L10n.t("Sort by %@", title))
        .accessibilityAddTraits(model.sort == sort ? [.isSelected] : [])
    }

    // MARK: Rows

    private struct AppRow: View {
        var app: ActivityApp
        /// The Mac's cores, passed in: reading them from the model's live metrics would redraw every row each second.
        var cores: Double
        var model: ActivityModel
        @State private var hovering = false
        /// A row of several processes opens to show them, each on its own line under it.
        @State private var open = false

        /// The most member lines an opened row shows; the rest are in All Processes.
        private static let shownMembers = 50

        /// A whole core kept busy, or a quarter of the Mac: a row worth a look, marked at its left edge.
        private var heavy: Bool { app.cpu >= 100 || app.cpu / (cores * 100) >= 0.25 }

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                row
                if open {
                    let members = model.members(of: app)
                    ForEach(members.prefix(Self.shownMembers)) { p in
                        ProcessLine(process: p).padding(.leading, StatusColumns.icon + Space.pair)
                    }
                    if members.count > Self.shownMembers {
                        Text(L10n.t("The rest are under All Processes"))
                            .detail().lineLimit(1)
                            .padding(.leading, StatusColumns.leading + StatusColumns.icon + Space.pair)
                            .frame(height: StatusColumns.rowHeight)
                    }
                }
            }
        }

        private var row: some View {
            HStack(spacing: Space.pair) {
                RoundedRectangle(cornerRadius: Look.markRadius, style: .continuous)
                    .fill(heavy ? (app.cpu >= 200 ? Look.bad : Look.warn) : Color.clear)
                    .frame(width: StatusColumns.accentWidth, height: StatusColumns.accentHeight)
                icon(app)
                name
                Spacer(minLength: Space.item)
                TableNumbers(cpu: app.cpu, memory: app.memoryBytes, energy: app.energy, cores: cores)
                Text(app.pids.first.map(String.init) ?? "–")
                    .foregroundStyle(Look.statusLabelTone).monospacedDigit().lineLimit(1)
                    .frame(width: StatusColumns.pid, alignment: .trailing).help(L10n.t("Process number"))
                Menu {
                    AppActions(app: app, model: model)
                } label: {
                    Text("…")
                        .frame(width: StatusColumns.menuHit, height: StatusColumns.menuHit)
                        .background(
                            RoundedRectangle(cornerRadius: Look.control, style: .continuous)
                                .fill(hovering ? Look.warmHoverRow : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .bare()
                .onHover { hovering = $0 }
                .frame(width: StatusColumns.menu, alignment: .trailing)
                .accessibilityLabel(L10n.t("More for %@", app.name))
            }
            .frame(height: StatusColumns.rowHeight)
            .contextMenu { AppActions(app: app, model: model) }
        }

        /// The name and its grey line; on a row of several processes, a button that opens it to show them.
        @ViewBuilder private var name: some View {
            let label = Text(nameLine).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            if app.pids.count > 1 {
                Button {
                    open.toggle()
                } label: {
                    HStack(spacing: Space.line) {
                        label.layoutPriority(1)
                        Image(systemName: "chevron.right")
                            .font(Type.small).foregroundStyle(Look.statusLabelTone)
                            .rotationEffect(.degrees(open ? 90 : 0))
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .bare()
                .help(fullSecondary.isEmpty ? L10n.t("Show its processes") : fullSecondary)
                .accessibilityLabel(app.name)
                .accessibilityValue(fullSecondary)
                .accessibilityHint(open ? L10n.t("Hides its processes") : L10n.t("Shows its processes"))
            } else {
                label.help(fullSecondary)
            }
        }

        /// The row's grey line in full: the tooltip when the row shows only its first three words. A row of several
        /// processes counts them; a lone process says what it does only when it is one macOS ships, never a guess.
        private var fullSecondary: String {
            if app.isMacOSGroup || (!app.isMacOS && app.pids.count > 1) { return L10n.processes(app.pids.count) }
            return app.isMacOS ? macOSNote(app) : ""
        }

        private var nameLine: AttributedString {
            var out = AttributedString(app.name)
            let secondary = shortSecondary(fullSecondary)
            if !secondary.isEmpty {
                var tail = AttributedString("  \(secondary)")
                tail.foregroundColor = Look.statusLabelTone
                out += tail
            }
            return out
        }
    }

    private struct ProcessLine: View {
        var process: ActivityProcess

        var body: some View {
            HStack(spacing: Space.pair) {
                Color.clear.frame(width: StatusColumns.accentWidth)
                RowIcon(process.app == process.name ? "gearshape" : "app.dashed")
                    .face(StatusColumns.icon)
                    .frame(width: StatusColumns.icon, height: StatusColumns.icon)
                Text(nameLine).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).help(fullSecondary)
                Spacer(minLength: Space.item)
                TableNumbers(
                    cpu: process.cpu, memory: process.memoryBytes, energy: process.energy,
                    cores: Double(max(1, ProcessInfo.processInfo.activeProcessorCount)))
                Text(String(process.pid)).foregroundStyle(Look.statusLabelTone).monospacedDigit().lineLimit(1)
                    .frame(width: StatusColumns.pid, alignment: .trailing).help(L10n.t("Process number"))
                Color.clear.frame(width: StatusColumns.menu)
            }
            .frame(height: StatusColumns.rowHeight)
            .contextMenu {
                Button(L10n.t("Copy Process Number")) { Pasteboard.copy(String(process.pid)) }
                Button(L10n.t("Copy Name")) { Pasteboard.copy(process.name) }
            }
        }

        /// The row's grey line in full: the tooltip when the row shows only its first three words.
        private var fullSecondary: String {
            process.app != process.name
                ? process.app : (SystemProcesses.entry(name: process.name, path: process.path, pid: process.pid)?.summary ?? "")
        }

        private var nameLine: AttributedString {
            var out = AttributedString(process.name)
            let secondary = shortSecondary(fullSecondary)
            if !secondary.isEmpty {
                var tail = AttributedString("  \(secondary)")
                tail.foregroundColor = Look.statusLabelTone
                out += tail
            }
            return out
        }
    }
}

/// The numbers of a table row: memory, then a thin CPU bar and its share of the whole Mac, then energy impact.
/// Numbers turn orange, then red, only when they are high.
private struct TableNumbers: View {
    var cpu: Double
    var memory: UInt64
    var energy: Double?
    var cores: Double

    var body: some View {
        let share = cpu / (cores * 100)
        HStack(spacing: Space.line) {
            Text(memory.memoryText).frame(width: StatusColumns.memory, alignment: .trailing)
            GeometryReader { box in
                ZStack(alignment: .leading) {
                    Capsule().fill(Look.warmInk.opacity(0.12))
                    Capsule().fill(cpuTone(share)).frame(width: box.size.width * min(1, share))
                }
            }
            .frame(width: StatusColumns.bar, height: StatusColumns.thinBarHeight)
            .accessibilityHidden(true)
            Text(share * 100 >= 99.95 ? "100.0" : (share * 100).formatted(.number.precision(.fractionLength(1))))
                .foregroundStyle(share >= 0.5 ? Look.bad : share >= 0.25 ? Look.warn : Look.statusLabelTone)
                .frame(width: StatusColumns.cpu, alignment: .trailing)
            Text(energy.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "–")
                .foregroundStyle((energy ?? 0) >= 50 ? Look.bad : (energy ?? 0) >= 30 ? Look.warn : Look.statusLabelTone)
                .frame(width: StatusColumns.power, alignment: .trailing)
                .help(L10n.t("Energy use"))
        }
        .foregroundStyle(Look.statusLabelTone)
        .monospacedDigit()
        .lineLimit(1)
    }

    /// The heat bar's fill: grey while a process is ordinary, orange when it is working hard, red when it owns the Mac.
    private func cpuTone(_ share: Double) -> Color {
        share >= 0.5 ? Look.bad : share >= 0.25 ? Look.warn : Look.muted
    }
}

/// Its own view: it reads the one-second metrics, so only this line redraws each second, never the table above it.
private struct TableStatusLine: View {
    var model: ActivityModel

    var body: some View {
        let now = model.now
        Text(
            TableStatus.line(
                apps: model.sample?.apps.count ?? 0, processes: model.processes.count, swap: now?.swapUsed,
                free: now?.diskFree, battery: now?.battery?.chargePercent)
        )
        .detail().monospacedDigit().lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, Space.pair)
    }
}

// MARK: One card

extension ActivityCard {
    /// The colour of what the card measures, on Status and in the menu bar alike; red when it warns.
    var hue: Color {
        if warns { return Look.bad }
        return switch kind {
        case .health: Hue.lime
        case .cpu: Hue.sky
        case .gpu: Hue.purple
        case .memory: Hue.pink
        case .battery: Hue.green
        case .disk: Hue.blue
        case .network: Hue.teal
        case .temperature: Hue.indigo
        }
    }
}

/// One card of the grid: the chart changes by kind, the rest is the card's own words and rows.
private struct MetricCard: View {
    var card: ActivityCard
    var model: ActivityModel
    /// The reading under the pointer on this card's chart, counted back from the newest; nil when the pointer is away.
    @State private var pointed: Int?

    var body: some View {
        StatusCard(
            symbol: card.symbol, title: card.title, subtitle: subtitle, number: card.figure,
            // Health's word has a row of its own.
            unit: card.kind == .health ? "" : card.unit,
            tone: card.warns ? Look.bad : Look.warmInk, hue: card.hue, details: card.details, busy: loading
        ) {
            chart
        } rows: {
            let rows = card.rows(accessories: model.accessories)
            // No app reading yet: blocks, not a card that looks finished and empty.
            if rows.isEmpty, model.sample == nil {
                StatusSkeletonRows()
            } else {
                ForEach(rows) { row in
                    StatusRowLine(
                        name: row.name, value: row.value, help: row.help, tone: row.low ? Look.bad : Look.warmInk, link: quit(row)
                    ) { mark(row) }
                }
            }
        }
        .onAppear {
            // `CLM_DEMO=status-scrub` points twelve seconds back on the CPU chart, for screenshots.
            if ProcessInfo.processInfo.environment["CLM_DEMO"] == "status-scrub", card.kind == .cpu {
                pointed = 12
            }
        }
        .help(
            [
                card.sentence, card.titleNote.isEmpty ? nil : card.titleNote, card.noteMore.isEmpty ? nil : card.noteMore,
                pointable ? L10n.t("Option-click the chart to jump to its busiest moment") : nil,
            ].compactMap { $0 }
                .joined(separator: "\n"))
    }

    /// No number yet, in the first readings: some (CPU, network) need two to compare. After that a dash is the answer.
    private var loading: Bool { card.number == "—" && model.history.count < 3 }

    /// The cards whose chart is a minute of readings to point at.
    private var pointable: Bool { !loading && [.cpu, .gpu, .memory, .network].contains(card.kind) }

    private var subtitle: String {
        if loading { return "" }
        // Pointing at the chart: when, and who made it rise then.
        if let pointed, let moment = model.moment(card.kind, back: pointed) { return moment }
        return card.headline
    }

    /// Quit, on the row of the one app the card blames (asked first). No other row offers it: a list of the
    /// biggest apps is not a list of apps to close.
    private func quit(_ row: StatusCardRow) -> StatusLink? {
        guard let lead = card.lead, row.mark == .app(lead), model.canQuit(lead) else { return nil }
        return StatusLink(title: L10n.t("Quit"), help: L10n.t("Quit %@", lead.name)) { model.askToQuit(lead) }
    }

    @ViewBuilder private func mark(_ row: StatusCardRow) -> some View {
        switch row.mark {
        case .app(let app):
            (app.isMacOS ? RowIcon("gearshape") : RowIcon(AppIcons.face(path: app.bundle, name: app.name)))
                .face(Look.statusRowIcon)
        case .symbol(let name): Image(systemName: name)
        }
    }

    @ViewBuilder private var chart: some View {
        if loading { skeletonChart } else { liveChart }
    }

    /// The chart's place while it is read, in its own shape: a line of words for Health, a thin meter, or a block.
    @ViewBuilder private var skeletonChart: some View {
        switch card.kind {
        case .health: SkeletonBar(height: Look.meterHeight)
        case .disk, .temperature:
            SkeletonBar(height: Look.statusMeterHeight)
        case .cpu, .gpu, .memory, .battery, .network: SkeletonBar(height: Look.statusCardChartHeight)
        }
    }

    @ViewBuilder private var liveChart: some View {
        switch card.kind {
        case .health:
            Meter(value: Double(model.healthScore ?? 0) / 100, tone: card.hue)
        case .cpu:
            // The cores now; pointing turns it into the minute, so there is a moment to point at.
            ChartPointer(values: model.series.cpu, peak: 1, pointed: $pointed) {
                // The two cross-fade, so the bars do not snap into a line under the pointer.
                ZStack {
                    if pointed == nil, let per = model.now?.perCore, !per.isEmpty {
                        CoreBars(values: per, efficiency: model.now?.efficiencyCores ?? 0, tone: card.hue).fades()
                    } else {
                        FadingSparkline(values: model.series.cpu, top: 1, tone: card.hue).fades()
                    }
                }
            }
        case .gpu:
            ChartPointer(values: model.series.gpu, peak: 1, pointed: $pointed) {
                FadingSparkline(values: model.series.gpu, top: 1, tone: card.hue)
            }
        case .memory:
            ChartPointer(values: model.series.memory, peak: 1, pointed: $pointed) {
                FadingSparkline(values: model.series.memory, top: 1, tone: card.hue)
            }
        case .battery:
            FadingSparkline(values: model.series.battery, top: 100, tone: card.hue)
        case .disk:
            // Drawn by `StorageCard`.
            EmptyView()
        case .network:
            ChartPointer(values: model.series.down, peak: model.series.networkPeak, pointed: $pointed) {
                DualSparkline(tone: card.hue, down: model.series.down, up: model.series.up, peak: model.series.networkPeak)
            }
        case .temperature:
            if case .meter(let value) = card.chart {
                TickMeter(parts: [(value, card.hue)]).frame(height: Look.statusMeterHeight)
            }
        }
    }
}

// MARK: Row actions

private struct AppActions: View {
    var app: ActivityApp
    var model: ActivityModel

    var body: some View {
        if model.canQuit(app) { Button(L10n.t("Quit %@…", app.name)) { model.askToQuit(app) } }
        // Below the gentle Quit; for a row that is not an app, it ends the person's own processes of the row.
        if case .refused(let why) = model.forceQuitPlan(app) {
            Text(why)
        } else {
            Button(L10n.t("Force Quit %@…", app.name)) { model.askToForceQuit(app) }
        }
        if let bundle = app.bundle { Button(L10n.t("Show in Finder")) { Finder.reveal(bundle) } }
        Button(L10n.t("Copy Name")) { Pasteboard.copy(app.name) }
    }
}

// MARK: Not used lately

private struct IdleAppsList: View {
    var idle: [(app: ActivityApp, unused: TimeInterval)]
    var model: ActivityModel

    var body: some View {
        ForEach(idle, id: \.app.id) { item in
            HStack(spacing: Space.pair) {
                icon(item.app)
                LabeledContent {
                    Text(item.app.memoryBytes.memoryText).foregroundStyle(Look.statusLabelTone).monospacedDigit()
                } label: {
                    Text(item.app.name).lineLimit(1)
                    Text(IdleApps.describe(item.unused))
                }
                Button(L10n.t("Quit…")) { model.askToQuit(item.app) }
                    .accessibilityLabel(L10n.t("Quit %@", item.app.name))
            }
            .contextMenu { AppActions(app: item.app, model: model) }
        }
    }
}
