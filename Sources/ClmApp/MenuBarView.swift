import AppKit
import CleanKit
import SwiftUI

/// The menu bar panel: how the Mac is doing, what can go, and a way into the app.
/// No path here cleans: "Open Clean" opens the window on the result, where the user presses Clean.
/// Laid out as Raycast lays out a menu bar extra (Design/MenuPanel.swift): one sheet of glass, sections of rows split by
/// hairlines, an action bar at the foot.
struct MenuBarView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let keep = app.keep
        let s = app.status
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Space.pair) {
                Header(score: s.score, identity: app.mac.snapshot?.identity, uptime: s.now?.uptime)
                clean(keep, totals: s.totals)
                if !keep.trashedApps.isEmpty {
                    PanelSection {
                        ForEach(keep.trashedApps.prefix(2), id: \.self) { TrashedOffer(path: $0) }
                    }
                }
                Readings(metrics: s.now, history: s.history)
                TopProcesses(model: s)
                Tools()
                // Last: what arrives after the panel opened grows it downwards, and no row above moves.
                NewsRows()
            }
            // The rows' bands sit at Raycast's list padding from the edge; their words line up with the header's.
            .padding(.horizontal, -Look.panelEdge)
            .panel()
            // Raycast's list padding under the last row, as at the sides: 8 pt, not the panel's 16.
            .padding(.bottom, -Look.panelEdge)
            foot
        }
        .frame(width: Look.panelWidth)
        // The action bar's fill keeps to the panel's corners.
        .clipShape(RoundedRectangle(cornerRadius: Look.cardRadius, style: .continuous))
        .menuGlass()
        .onAppear {
            app.openMainWindow = { [openWindow] in Self.show(openWindow) }
        }
        .task {
            await keep.readDisk()
            await keep.pruneTrashed()
        }
        .whileVisible { await s.watch() }
        .task { if app.mac.snapshot == nil { await app.mac.load() } }
    }

    private func clean(_ keep: KeepCleanModel, totals: CleanTotals) -> some View {
        PanelSection {
            VStack(alignment: .leading, spacing: Space.pair) {
                HStack(spacing: Space.item) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(bytes?.bytesText ?? "–").font(Type.reading).monospacedDigit()
                        Text(caption).detail()
                    }
                    Spacer(minLength: Space.pair)
                    PrimaryPillButton(title: "Open Clean") { app.menuCleanNow() }
                        .compactButtons()
                        .help("Opens LightMac on Clean.")
                }
                if let disk = keep.disk, disk.isLow {
                    Caution("Almost full: \(disk.free.bytesText) left").font(Type.small)
                }
                if let done = Self.done(totals) {
                    Text(done).panelNote().lineLimit(1).monospacedDigit()
                }
            }
            .padding(.horizontal, Look.panelEdge)
            .padding(.bottom, Space.line)
        }
    }

    /// What LightMac has done so far, as one line under the number. Nil before the first clean.
    static func done(_ totals: CleanTotals) -> String? {
        var parts: [String] = []
        if totals.bytes > 0 { parts.append("\(totals.bytes.bytesText) cleaned") }
        if totals.appsRemoved > 0 { parts.append("\(totals.appsRemoved) \(totals.appsRemoved == 1 ? "app" : "apps") uninstalled") }
        return parts.isEmpty ? nil : "So far: " + parts.joined(separator: " · ")
    }

    /// Raycast's action bar: the way into the app at the left, Quit at the right. Settings live in the app.
    private var foot: some View {
        PanelActionBar {
            PanelCommand(title: "Open LightMac", keys: "⌘O") { app.menuOpen() }
                .keyboardShortcut("o")
        } trailing: {
            PanelCommand(title: "Quit", keys: "⌘Q") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
    }

    private var bytes: UInt64? {
        // What a scan has measured so far is not what can go.
        if app.clean.isBusy || app.keep.refreshing { return nil }
        if case .found = app.clean.phase, app.clean.plan != nil { return app.clean.chosenBytes }
        return app.keep.reclaimable ?? app.clean.previousBytes
    }

    private var caption: String {
        if app.clean.isBusy || app.keep.refreshing { return "Checking" }
        guard let bytes else { return "Not scanned yet" }
        return bytes == 0 ? "Nothing to clean right now" : "can go safely"
    }

    static func show(_ openWindow: OpenWindowAction) {
        openWindow(id: "main")
        NSApp.activate()
    }
}

/// The Mac's readings, one row each: what Status shows as cards, in the room of a menu. A row opens Status.
/// The line under each card's number is the row's tooltip.
private struct Readings: View {
    @Environment(AppModel.self) private var app
    var metrics: LiveMetrics?
    var history: [LiveMetrics]
    /// Only the readings a person acts on. GPU, network and fan are on Status; temperature joins only when macOS
    /// is slowing the Mac to cool it.
    private static let order: [ActivityCard.Kind] = [.cpu, .memory, .disk, .temperature, .battery]

    var body: some View {
        PanelSection {
            if let m = metrics {
                let cards = ActivityCards.make(sample: nil, metrics: m, history: history, readings: 0)
                let shown = Self.order.compactMap { kind in cards.first { $0.kind == kind } }
                    .filter { $0.kind != .battery || m.battery != nil }
                    .filter { $0.kind != .temperature || $0.warns }
                    // A reading with nothing to say (no fan on this Mac) is left out, not shown as a dash.
                    .filter { $0.number != "—" }
                ForEach(shown) { card in
                    ReadingRow(card: card) {
                        app.go(.activity)
                        app.openMainWindow()
                    }
                    if card.kind == .battery { Accessories() }
                }
            } else {
                Waiting("Reading this Mac").font(Type.small).padding(.horizontal, Look.panelEdge).frame(height: Look.panelRow)
            }
        }
    }
}

private struct ReadingRow: View {
    var card: ActivityCard
    var open: () -> Void

    var body: some View {
        PanelRow(title, symbol: card.symbol, hue: card.hue, action: open) { _ in
            PanelReading(value: value, tone: card.warns ? Look.bad : Look.warmInk) {
                switch card.chart {
                case .trend(let values, let top): PanelSpark(values: Array(values.suffix(ActivityModel.kept)), top: top, tone: card.hue)
                case .meter(let v): PanelMeter(value: v, tone: card.hue)
                case .none: Color.clear
                }
            }
        }
        .help([card.badge, card.note].filter { !$0.isEmpty }.joined(separator: " · "))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(value)")
        .accessibilityHint("Opens Status")
    }

    /// The value's column has no room for "free", so the title says it.
    private var title: String { card.kind == .disk ? "Free space" : card.title }

    /// "34%", "195 GB", "4,338 rpm". A unit's trailing words ("GB free") are the row's title's job.
    private var value: String {
        let unit = card.unit.split(separator: " ").first.map(String.init) ?? ""
        return unit.isEmpty ? card.number : unit == "%" ? card.number + "%" : "\(card.number) \(unit)"
    }
}

private struct TopProcesses: View {
    var model: StatusModel
    /// Asked in the row itself: a dialog would close this panel.
    @State private var quitting: (name: String, app: RunningApp)?

    var body: some View {
        let running = RunningApp.byName()
        PanelSection(title: "Top apps") {
            // Before the first reading: three quiet rows where the apps will be, not a spinner.
            if model.processes == nil {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: Look.rowRadius, style: .continuous).fill(Look.cardFill)
                        .frame(height: Look.skeletonRow)
                        .padding(.horizontal, Look.panelEdge)
                        .frame(height: Look.panelRow)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Reading the top apps")
            }
            ForEach(ProcessSort.memory.sorted(model.processes?.rows ?? []).prefix(3), id: \.name) { row in
                if let picked = quitting, picked.name == row.name {
                    QuitAsk(name: row.name) {
                        quitting = nil
                    } quit: {
                        picked.app.quit()
                        quitting = nil
                    }
                } else {
                    TopAppRow(row: row, running: running[row.name]) {
                        if let app = running[row.name] { quitting = (row.name, app) }
                    }
                }
            }
        }
    }
}

/// An app: its picture, name and memory. Clicking it opens its actions, as a Raycast row opens its action panel.
private struct TopAppRow: View {
    var row: ProcessRow
    var running: RunningApp?
    var quit: () -> Void
    @State private var hovered = false

    var body: some View {
        Menu {
            ProcessActions(row: row, running: running, quit: quit)
        } label: {
            HStack(spacing: Space.pair) {
                ItemIcon(path: running?.app.bundleURL?.path, name: row.name, tool: running == nil, size: Look.panelIcon)
                    .frame(width: Look.panelIcon, height: Look.panelIcon)
                Text(row.name).foregroundStyle(Look.warmInk).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: Space.pair)
                Text(row.memoryBytes.memoryText).foregroundStyle(Look.warmMuted)
            }
            .monospacedDigit()
            .contentShape(Rectangle())
        }
        .panelMenu()
        .panelBand(hovered: $hovered)
        .help("Quit, show in Finder, or copy its name")
        .accessibilityLabel("\(row.name), \(row.memoryBytes.memoryText)")
    }
}

/// "Quit Xcode?" in the app's own row, with Cancel and Quit at its end.
private struct QuitAsk: View {
    var name: String
    var cancel: () -> Void
    var quit: () -> Void
    @State private var hovered = false

    var body: some View {
        HStack(spacing: Space.item) {
            Text("Quit \(name)?").foregroundStyle(Look.warmInk).lineLimit(1)
            Spacer(minLength: Space.pair)
            Button("Cancel", action: cancel).bare().foregroundStyle(Look.warmMuted)
            Button("Quit", action: quit).bare().foregroundStyle(Look.bad)
        }
        .panelBand(hovered: $hovered)
    }
}

/// The score and its word. What this Mac is (chip, memory, macOS, uptime) is the word's hover.
private struct Header: View {
    var score: HealthScore?
    var identity: MacIdentity?
    var uptime: TimeInterval?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // One large number in the panel, and it is the Clean one: the score reads as a line.
            HStack(alignment: .firstTextBaseline, spacing: Space.line + Space.line / 2) {
                Text(score.map { "\($0.score)" } ?? "–").font(Type.verdict).monospacedDigit()
                Text(score?.word ?? "Reading").foregroundStyle(Look.warmMuted)
                    .help(([facts] + (score?.notes.map(\.text) ?? [])).joined(separator: "\n"))
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, Look.panelEdge)
        .padding(.bottom, Space.line)
    }

    private var facts: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return [
            identity?.chip, identity?.memoryBytes.map(\.memoryText),
            "macOS \(identity?.macOSVersion ?? "\(v.majorVersion).\(v.minorVersion)")",
            uptime.map { "up \(HealthWords.uptime($0))" },
        ].compactMap { $0 }.joined(separator: " · ")
    }
}

private struct Accessories: View {
    @Environment(AppModel.self) private var app
    @State private var list: [AccessoryBattery] = []

    var body: some View {
        ForEach(list) { a in
            // Opens Status, as the readings above it do: a row that lights up does something.
            PanelRow(
                a.name, symbol: symbol(a.name),
                action: {
                    app.go(.activity); app.openMainWindow()
                }
            ) { _ in
                PanelReading(value: "\(a.percent)%") {
                    PanelMeter(value: Double(a.percent) / 100, tone: AccessoryRingBadge.charge(a.percent))
                }
            }
            .help(a.name)
            .accessibilityElement(children: .combine)
        }
        .whileVisible {
            while !Task.isCancelled {
                list = await app.status.accessories()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private func symbol(_ name: String) -> String {
        let n = name.lowercased()
        return n.contains("keyboard")
            ? "keyboard"
            : n.contains("trackpad") ? "rectangle.and.hand.point.up.left" : n.contains("mouse") ? "computermouse" : "battery.75percent"
    }
}

/// Three commands, one row each: the row is the button, as in Raycast's root list.
private struct Tools: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let awake = KeepAwake.shared
        let hidden = app.tools.desktopHidden
        PanelSection {
            PanelRow("Keep screen on", symbol: "cup.and.saucer", action: { awake.toggle() }) { _ in
                PanelSwitch(title: "Keep screen on", isOn: Binding(get: { awake.isOn }, set: { _ in awake.toggle() }))
            }
            .help("Keeps the screen on until you turn it off or quit LightMac.")
            PanelRow("Clean screen", symbol: "paintbrush", action: { ScreenWipe.shared.start() })
                .help("Turns every screen black so you can wipe it. Hold Esc to finish.")
            PanelRow(
                hidden ? "Show desktop icons" : "Hide desktop icons", symbol: "menubar.dock.rectangle",
                action: {
                    app.openMainWindow()
                    app.tools.askDesktop()
                }
            )
            .help(hidden ? "Shows the icons on your desktop again." : "Hides the icons on your desktop.")
        }
    }
}

/// A row the panel shows only when there is something to say.
struct MenuNews: Identifiable, Equatable {
    enum Kind { case updates, protection }
    var id: Kind
    var title: String
    var tab: Tab

    /// From what Updates and Status already hold; nil is not read yet and says nothing. An unread guard is not "off",
    /// and the firewall is off as macOS ships it, so it is not news.
    static func rows(updates: Int?, protection: Protection?) -> [MenuNews] {
        var rows: [MenuNews] = []
        if let n = updates, n > 0 {
            let title = n == 1 ? L10n.t("1 app update") : L10n.t("%lld app updates", n)
            rows.append(MenuNews(id: .updates, title: title, tab: .updates))
        }
        let off = protection?.missing ?? []
        if let first = off.first {
            let only =
                switch first {
                case .fileVault: L10n.t("FileVault is off")
                case .gatekeeper: L10n.t("Gatekeeper is off")
                case .sip: L10n.t("System Integrity Protection is off")
                }
            let title = off.count == 1 ? only : L10n.t("%lld protections are off", off.count)
            rows.append(MenuNews(id: .protection, title: title, tab: .activity))
        }
        return rows
    }

    /// Reads only: no check and no network call starts here.
    @MainActor static func rows(_ app: AppModel) -> [MenuNews] {
        let updates = app.updates
        return rows(
            updates: updates.report.map { _ in updates.pending.count + updates.others.count },
            protection: app.mac.snapshot?.protection)
    }
}

private struct NewsRows: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let rows = MenuNews.rows(app)
        if !rows.isEmpty {
            PanelSection {
                ForEach(rows) { row in
                    PanelRow(
                        row.title, symbol: row.id == .updates ? "arrow.down.circle" : "exclamationmark.shield",
                        action: {
                            app.go(row.tab)
                            app.openMainWindow()
                        }
                    ) { _ in EmptyView() }
                    .help(row.id == .updates ? L10n.t("Opens Updates.") : L10n.t("Opens Status."))
                }
            }
        }
    }
}

/// "Slack is in the Trash", then Review: one click opens Uninstall on it; nothing moves from here.
private struct TrashedOffer: View {
    @Environment(AppModel.self) private var app
    var path: String

    var body: some View {
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        PanelRow("\(name) is in the Trash", symbol: "trash", action: { app.menuLeftovers(path) }) { _ in
            Text("Review leftovers").detail()
        }
        .help("Shows what \(name) left behind.")
        .accessibilityLabel("Review what \(name) left behind")
    }
}

/// The status item. It also hands SwiftUI's `openWindow` to the model, since banners and the Trash
/// watcher need to open the window when no view of it is on screen.
struct MenuBarLabel: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: "internaldrive")
            .task { app.openMainWindow = { [openWindow] in MenuBarView.show(openWindow) } }
    }
}
