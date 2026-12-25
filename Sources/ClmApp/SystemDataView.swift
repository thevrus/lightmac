import CleanKit
import SwiftUI

/// What is System Data? One verdict and one button on top, the disk in one bar, then what you can free (each row opens
/// the screen that handles it) and, folded away, what macOS manages and the rest of the disk. Read-only.
struct SystemDataView: View {
    /// Help on the button that opens Full Disk Access in System Settings.
    static let fullDiskAccessHelp =
        "Opens System Settings > Privacy & Security > Full Disk Access. LightMac never asks for an admin password."

    @Environment(AppModel.self) private var app
    @State private var showsManaged = false
    @State private var showsRest = false
    @State private var showsBreakdown = false

    var body: some View {
        let model = app.systemData
        Shelves {
            VStack(alignment: .leading, spacing: Space.group) {
                SystemDataHero(model: model)
                if let capacity = model.capacity {
                    VStack(alignment: .leading, spacing: Space.line) {
                        CapacityBar(capacity: capacity, showsLine: showsBreakdown).help(SystemDataModel.purgeableHelp)
                        // The purgeable and unexplained numbers are for the curious: one click away.
                        Button(showsBreakdown ? "Hide breakdown" : "Show breakdown") { showsBreakdown.toggle() }
                            .inlineLink().detail()
                        if showsBreakdown, let remainder = model.remainder {
                            HStack(spacing: Space.item) {
                                // How the remainder is worked out is long: it is the line's help, not a paragraph.
                                Text(remainder).monospacedDigit().help(model.remainderNote ?? "")
                                if model.offersAccessSettings {
                                    Button(L10n.t("Give Full Disk Access")) { model.openAccessSettings() }
                                        .inlineLink()
                                        .help("Opens System Settings > Privacy & Security > Full Disk Access.")
                                }
                            }
                            .detail()
                        }
                    }
                }
            }
            if !model.freeRows.isEmpty {
                VStack(alignment: .leading, spacing: Space.item) {
                    SectionHeader(title: L10n.t("You can free")) { Totals(bytes: model.freeTotal, hasVerbs: true) }
                    ForEach(model.freeRows) { SpaceRow(row: $0, total: model.freeTotal, hasVerbs: true) }
                }
            }
            if !model.managedRows.isEmpty {
                FoldedSection(
                    title: L10n.t("macOS manages"), bytes: model.managedTotal, why: SystemDataModel.managedWhy,
                    note: model.blockedNote, isOpen: $showsManaged
                ) {
                    ForEach(model.managedRows) { SpaceRow(row: $0, total: model.managedTotal) }
                }
            }
            if !model.restRows.isEmpty {
                FoldedSection(
                    title: L10n.t("The rest of your disk"), bytes: model.restTotal, why: SystemDataModel.restWhy, note: nil,
                    isOpen: $showsRest
                ) {
                    ForEach(model.restRows) { SpaceRow(row: $0, total: model.restTotal) }
                }
            }
        }
        .listPage()
        .page(L10n.t("System Data")) { RefreshButton(title: L10n.t("Check again"), busy: model.phase == .measuring) { await model.load() } }
        .task { if model.phase == .idle { await model.load() } }
    }
}

/// The verdict and its one button.
private struct SystemDataHero: View {
    var model: SystemDataModel

    var body: some View {
        let hero = model.hero
        HeroRow {
            HeroTitle(hero.title).contentTransition(.opacity)
            HStack(spacing: Space.pair) {
                if model.phase == .measuring { Spinner() }
                Text(hero.line).foregroundStyle(Look.muted).fixedSize(horizontal: false, vertical: true)
            }
            .reading()
        } action: {
            if let title = hero.buttonTitle {
                PrimaryPillButton(title: title) { model.act() }
                    .help(help(hero))
                    .compactButtons()
            }
        }
        .moves(with: hero, Motion.settle)
    }

    private func help(_ hero: SystemDataModel.Hero) -> String {
        switch hero.act {
        case .fullDiskAccess?: "Opens System Settings > Privacy & Security > Full Disk Access."
        case .open(let a)?: a.help
        case nil: ""
        }
    }
}

/// A group header that folds its rows away: closed by default, one line why under it.
private struct FoldedSection<Rows: View>: View {
    var title: String
    var bytes: UInt64
    var why: String
    var note: String?
    @Binding var isOpen: Bool
    @ViewBuilder var rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: Space.item) {
            VStack(alignment: .leading, spacing: Space.line) {
                SectionHeader(title: title) {
                    Totals(bytes: bytes, fold: $isOpen, foldTitle: title)
                }
                Text(why).detail().reading()
            }
            if isOpen {
                rows
                if let note { Text(note).detail().reading() }
            }
        }
        .moves(with: isOpen, Motion.quick)
    }
}

/// The trailing columns every row and header here shares: sizes end on one edge, then the verb's pill (one width whatever
/// its word), then the chevron. A section with no verbs has no pill column, in its header or its rows, so its sizes stand
/// by the chevron. Either way a total lines up with the sizes under it.
private enum Columns {
    static let size = Space.unit * 21
    /// The words' own width inside the pill: "Remove Apps", the longest verb, is 86 points in `Type.rowAction`.
    static let verb = Space.unit * 22
    /// The pill: its words and the room `RowActionStyle` puts on each side of them.
    static let action = verb + 2 * Space.group
    static let gap = Space.item
}

/// A header's total in the size column of the rows under it.
private struct Totals: View {
    var bytes: UInt64
    /// The rows under it have a verb each: their column is kept free here.
    var hasVerbs = false
    /// A folded group's chevron, in the column where each row has its own: open and close look the same everywhere.
    var fold: Binding<Bool>? = nil
    /// The group's name, for VoiceOver: "Show macOS manages".
    var foldTitle = ""

    var body: some View {
        HStack(spacing: Columns.gap) {
            Text(SystemDataModel.rough(bytes)).font(Type.small).monospacedDigit().foregroundStyle(Look.faint)
                .frame(width: Columns.size, alignment: .trailing)
            if hasVerbs { Color.clear.frame(width: Columns.action, height: 1) }
            if let fold {
                Button {
                    fold.wrappedValue.toggle()
                } label: {
                    Mark("chevron.right").rotationEffect(.degrees(fold.wrappedValue ? 90 : 0))
                        .moves(with: fold.wrappedValue, Motion.quick).contentShape(Rectangle())
                }
                .bare()
                .frame(width: Look.mark)
                .accessibilityLabel(fold.wrappedValue ? "Hide \(foldTitle)" : "Show \(foldTitle)")
            } else {
                Color.clear.frame(width: Look.mark, height: 1)
            }
        }
        // The rows under it are tiles: their sizes stand in by the tile's own inset.
        .padding(.trailing, Space.item)
    }
}

/// One group: its picture, name and what it is; its size; beside it the verb that opens the screen handling it; a chevron.
/// A click on the name shows what is in it.
private struct SpaceRow: View {
    @Environment(AppModel.self) private var app
    var row: SystemDataModel.Row
    /// Its group's total: how far its hue runs behind it is its share of this.
    var total: UInt64
    /// Its section has a verb on every row. Elsewhere a row that has one (Apps) shows it among its details, so that
    /// section's sizes all stand by the chevron.
    var hasVerbs = false
    @State private var isOpen = false

    var body: some View {
        HStack(spacing: Columns.gap) {
            Button {
                isOpen.toggle()
            } label: {
                HStack(spacing: Space.item) {
                    RowIcon(row.id.symbol, tone: row.id.hue).frame(width: FoldColumns.iconWidth)
                    LabeledContent {
                    } label: {
                        Text(row.title)
                        Text(row.what)
                    }
                }
            }
            .bare()
            .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
            Text(row.size).monospacedDigit().lineLimit(1).help(row.sizeHelp ?? "")
                .frame(width: Columns.size, alignment: .trailing)
            if hasVerbs, let action = row.action { VerbButton(action: action, row: row) }
            Button {
                isOpen.toggle()
            } label: {
                Mark("chevron.right").rotationEffect(.degrees(isOpen ? 90 : 0)).moves(with: isOpen, Motion.quick)
                    .contentShape(Rectangle())
            }
            .bare()
            .accessibilityLabel(isOpen ? "Hide Details" : "Show Details")
        }
        .padding(.vertical, Look.rowPad)
        .rowTile(share: Double(row.bytes) / Double(max(total, 1)), tone: row.id.hue)
        .onAppear { if app.systemData.opened.contains(row.id) { isOpen = true } }
        if isOpen {
            // One block: its rows keep their own rhythm, not the gap between tiles.
            VStack(alignment: .leading, spacing: 0) { RowDetails(row: row, hasVerbs: hasVerbs) }
                .environment(\.foldColumns, FoldColumns(icon: true, step: Space.item))
        }
    }
}

/// The verb that opens the screen handling a group: one line, one width.
private struct VerbButton: View {
    @Environment(AppModel.self) private var app
    var action: SystemDataModel.Action
    var row: SystemDataModel.Row

    var body: some View {
        Button {
            app.systemData.open(action)
        } label: {
            Text(action.verb).lineLimit(1).fixedSize().frame(width: Columns.verb)
        }
        .help(action.help)
        .accessibilityLabel("\(action.verb) \(row.title)")
    }
}

/// The disk as one row of ticks: used, purgeable, free.
private struct CapacityBar: View {
    var capacity: SystemDataModel.Capacity
    var showsLine: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.line) {
            // Used, then what macOS can clear by itself in grey, then free.
            let total = Double(max(capacity.total, 1))
            TickMeter(
                parts: [(Double(capacity.used) / total, Hue.blue), (Double(capacity.purgeable) / total, Look.barPurgeable)],
                height: Look.pageMeterHeight)
            if showsLine {
                Text(SystemDataModel.capacityLine(capacity)).font(Type.small).monospacedDigit().foregroundStyle(Look.muted)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SystemDataModel.capacityLine(capacity))
    }
}

extension SystemDataModel.Row {
    /// "Yes: apps make them again" answers a question the row never asks, so the question goes before it.
    var growsBackLine: String {
        ["Yes", "Only"].contains(where: growsBack.hasPrefix) ? "Comes back? \(growsBack)" : growsBack
    }
}

/// Under a row: whether it grows back, the step in words when no screen handles it, and its biggest parts.
private struct RowDetails: View {
    var row: SystemDataModel.Row
    /// The row above shows its verb. Without that column, the verb is here.
    var hasVerbs: Bool

    /// What `UnderRow` leaves at the end is short of the tile's size edge by this much.
    private static let toSizeEdge = Space.item + Columns.gap - Space.pair

    var body: some View {
        UnderRow {
            LabeledContent {
                if !hasVerbs, let action = row.action { VerbButton(action: action, row: row) }
            } label: {
                Text(row.growsBackLine)
                if let advice = row.advice { Text(advice).textSelection(.enabled) }
            }
            // As tall as a line with a picture, so every line keeps one step.
            .frame(minHeight: Look.fileIcon)
        }
        .padding(.trailing, Self.toSizeEdge)
        ForEach(row.entries) { line in
            UnderRow {
                LabeledContent {
                    Text(line.size).monospacedDigit()
                } label: {
                    Text(line.name)
                    if let note = line.note { Text(note) }
                }
            } icon: {
                EntryIcon(picture: line.picture)
            }
            // Its size stands under the row's size, the verb's column left empty.
            .padding(.trailing, Self.toSizeEdge + (hasVerbs ? Columns.action + Columns.gap : 0))
        }
    }
}

/// A line's picture: its app's icon once found (looked up away from the main thread, once per app), else its own
/// symbol or Finder's picture. Its room is kept while it is looked up, so nothing moves.
private struct EntryIcon: View {
    var picture: EntryPicture
    @State private var found: (picture: EntryPicture, app: String?)?

    var body: some View {
        let app: String?? = found?.picture == picture ? .some(found?.app ?? nil) : EntryApps.known(picture)
        Group {
            if !picture.asksForApp {
                plain
            } else if case .some(.some(let path)) = app {
                ItemIcon(path: path, name: (path as NSString).lastPathComponent, size: Look.fileIcon)
            } else if case .some(.none) = app {
                plain
            } else {
                Color.clear
            }
        }
        .frame(width: Look.fileIcon, height: Look.fileIcon)
        .accessibilityHidden(true)
        .task(id: picture) {
            guard picture.asksForApp, EntryApps.known(picture) == nil else { return }
            let path = await EntryApps.find(picture)
            if !Task.isCancelled { found = (picture, path) }
        }
    }

    @ViewBuilder private var plain: some View {
        switch picture.plain {
        case .symbol(let name): Image(systemName: name).foregroundStyle(Look.muted)
        case .file(let path, let isFolder): FileIcon(path: path, isFolder: isFolder, size: Look.fileIcon)
        }
    }
}

extension SpaceKind {
    /// The colour beside a group's name: the hue of its part in Status's Storage bar where it has one. What macOS
    /// manages stays grey, as nothing there is yours to free.
    fileprivate var hue: Color {
        switch self {
        case .apps, .iCloud, .backups: Hue.blue
        case .aiModels: Hue.purple
        case .developer: Hue.lime
        case .docker, .containers: Hue.sky
        case .homebrew: Hue.indigo
        case .caches: Hue.pink
        case .yourFiles, .appSupport, .library: Hue.teal
        case .mail, .messages: Hue.green
        case .snapshots, .vm, .systemCaches, .sharedLibrary, .macOS, .trash, .otherUsers, .otherVolumes: Look.muted
        }
    }

    /// The symbol beside a group's name.
    fileprivate var symbol: String {
        switch self {
        case .snapshots: "clock.arrow.circlepath"
        case .vm: "memorychip"
        case .caches: "archivebox"
        case .appSupport: "folder"
        case .containers: "shippingbox"
        case .library: "books.vertical"
        case .developer: "hammer"
        case .docker: "cube"
        case .homebrew: "mug"
        case .systemCaches: "gearshape"
        case .sharedLibrary: "building.columns"
        case .aiModels: "cpu"
        case .backups: "iphone"
        case .mail: "envelope"
        case .messages: "message"
        case .macOS: "desktopcomputer"
        case .apps: "square.grid.2x2"
        case .yourFiles: "doc"
        case .iCloud: "icloud"
        case .trash: "trash"
        case .otherUsers: "person.2"
        case .otherVolumes: "externaldrive"
        }
    }
}
