import CleanKit
import SwiftUI

private extension FolderEntry {
    private var isApp: Bool { name.hasSuffix(".app") }
    /// As Finder shows it: an app without its ending.
    var title: String { isApp ? String(name.dropLast(4)) : name }
    /// From the path alone, as every file list: an app shows its own icon only where apps are installed, so a folder of
    /// downloads, a disk image or another account's folder is never read for one. An app is a package, not a folder.
    @MainActor var icon: RowIcon { RowIcon(file: path, isFolder: isApp ? false : isFolder) }
}

/// Folders: the map of one folder at a time, or the biggest files from everywhere in the home folder.
struct AnalyzeView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var model = app.analyze
        Group {
            switch model.pill {
            case .folders: FolderMapView()
            case .biggest: BiggestFilesView(model: app.biggest)
            }
        }
        .sectionTabs(FoldersPill.allCases, selection: $model.pill) { $0.title }
    }
}

/// Analyze: where the space is. A map and a list of one folder; click to go in, hover to select, right click to act.
private struct FolderMapView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var model = app.analyze
        Group {
            if model.folder == nil { front(model) } else { map(model) }
        }
        // No bar before there is a map to act on.
        .splitPage(shown: model.folder != nil) {
            Crumbs(model: model)
            Spacer(minLength: Space.item)
            if let moved = model.moved {
                BarNote("Moved \(moved.bytes.bytesText) to the Trash").layoutPriority(1).settles()
                Button("Undo") { Task { await model.undo() } }.disabled(model.moving).keyboardShortcut("z", modifiers: .command)
            } else {
                RefreshButton(title: "Check again", busy: model.measuring) { await model.refresh() }.environment(\.inToolbar, true)
                if let selected = model.selected {
                    // The row under the pointer is the one it acts on: the button names it, so it is never a guess.
                    BarNote(selected.bytes.bytesText).layoutPriority(1)
                    Button("Move \(selected.name) to Trash…") { model.ask(selected) }
                        .disabled(model.moving || model.measuring)
                        .help("The right-click on the row still works too.")
                } else {
                    BarNote("Right-click to move to Trash").layoutPriority(1)
                }
            }
        }
        .sheet(item: $model.question) { ConfirmSheet(question: $0) }
        .alert("Couldn’t Move It", isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } })) {
            Button("OK") {}
        } message: {
            Text(model.failure ?? "")
        }
    }

    private func front(_ model: AnalyzeModel) -> some View {
        // The mascot over its headline and one button, as Clean's hero composes it.
        VStack(spacing: Space.item) {
            MascotView(kind: app.settings.mascotKind, mood: .idle, width: Look.heroMascotWidth)
            Text("See what takes the space").font(Type.hero).foregroundStyle(Look.warmInk)
                .accessibilityAddTraits(.isHeader)
            Text("This can take half a minute.").foregroundStyle(Look.cleanMuted)
                .fixedSize(horizontal: false, vertical: true).heroLine()
            CleanPrimaryButton(title: "Analyze") { await model.start() }.padding(.top, Space.line)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    /// The list beside the map, as in the owner's picture: what is in this folder, biggest first, and the map of
    /// it filling the rest of the window. A click goes in either pane; a right click acts.
    private func map(_ model: AnalyzeModel) -> some View {
        HStack(alignment: .top, spacing: Space.group) {
            side(model)
            field(model)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .id(model.folder)
        // What Move to Trash took leaves its place, and comes back with Undo. Measuring never moves the rows.
        .moves(with: model.moved?.bytes)
    }

    /// The list's head: the buddy, how much was found, and the rows. Where a folder cannot be read, what stops it.
    private func side(_ model: AnalyzeModel) -> some View {
        VStack(alignment: .leading, spacing: Space.item) {
            if model.unreadable {
                Caution("This folder cannot be read.")
                if app.fullDiskAccess == false { AccessNote() }
            } else if model.entries.isEmpty {
                // The map's half says why there is nothing yet.
                EmptyView()
            } else {
                Text("\(itemCount(model.found)) · \(totalText(model))").detail().monospacedDigit().accessibilityAddTraits(.isHeader)
                ScrollView {
                    LazyVStack(spacing: Space.line) {
                        ForEach(model.entries.prefix(200)) { EntryRow(entry: $0, model: model, total: model.bytes) }
                    }
                }
                .topFade()
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .frame(width: Look.analyzeList)
        .frame(maxHeight: .infinity, alignment: .top)
        .rows()
        .rowActions()
    }

    /// The map alone, under the pill nav with no head of its own: where you are is in the crumbs below, and the
    /// total so far is in the list's head.
    private func field(_ model: AnalyzeModel) -> some View {
        Group {
            if model.entries.isEmpty {
                if model.measuring {
                    Waiting("Measuring").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if !model.unreadable {
                    Text("This folder is empty.").foregroundStyle(Look.muted)
                }
            } else {
                TreemapView(model: model).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The total so far: a lower bound while anything is still being measured.
    private func totalText(_ model: AnalyzeModel) -> String {
        let atLeast = model.measuring || model.entries.contains(where: \.partial)
        return (atLeast ? "≥ " : "") + model.bytes.bytesText
    }

}

/// Where you are, as Finder's path bar shows it.
private struct Crumbs: View {
    var model: AnalyzeModel
    var body: some View {
        let crumbs = model.crumbs
        // Deep folders keep the start and the end; the middle is one step.
        let shown = crumbs.count > 5 ? Array(crumbs.prefix(2)) + Array(crumbs.suffix(2)) : crumbs
        HStack(spacing: Space.line) {
            ForEach(Array(shown.enumerated()), id: \.element.path) { i, c in
                if i > 0 { arrow }
                if i == 2, shown.count < crumbs.count {
                    Text("…").foregroundStyle(Look.muted)
                    arrow
                }
                if c.path == model.folder {
                    Text(c.name).lineLimit(1)
                } else {
                    Button(c.name) { Task { await model.open(c.path) } }.bare().foregroundStyle(Look.muted).lineLimit(1)
                }
            }
        }
    }

    private var arrow: some View {
        Mark("chevron.right")
    }
}

private struct EntryRow: View {
    var entry: FolderEntry
    var model: AnalyzeModel
    var total: UInt64

    var body: some View {
        Group {
            if entry.isFolder {
                OpenRow(title: entry.title, note: note, icon: entry.icon) { open(entry, model) }
            } else {
                LeaveRow(title: entry.title, note: note, icon: entry.icon) { open(entry, model) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(entry.partial ? "Part of it could not be read" : entry.path)
        .onHover { if $0 { model.selected = entry } }
        .contextMenu { EntryActions(entry: entry, model: model) }
    }

    /// Under the name, as the map's list reads there: still sizing while it is a lower bound, else its share.
    private var note: String {
        if entry.partial { return "Sizing · \(entry.bytes.bytesText)" }
        guard total > 0 else { return entry.bytes.bytesText }
        let share = Int((Double(entry.bytes) / Double(total) * 100).rounded())
        return "\(entry.bytes.bytesText) · \(share)%"
    }
}

@MainActor private func open(_ entry: FolderEntry, _ model: AnalyzeModel) {
    if entry.isFolder { Task { await model.open(entry.path) } } else { Finder.reveal(entry.path) }
}

private struct EntryActions: View {
    var entry: FolderEntry
    var model: AnalyzeModel
    var body: some View {
        if entry.isFolder { Button("Open") { Task { await model.open(entry.path) } } }
        FileActions(path: entry.path)
        Divider()
        Button("Move to Trash…", role: .destructive) { model.ask(entry) }.disabled(model.moving || model.measuring)
    }
}

private struct TreemapView: View {
    var model: AnalyzeModel

    var body: some View {
        GeometryReader { box in
            let shown = Treemap.shown(model.entries)
            let weights = shown.tiles.map { Double($0.bytes) } + (shown.rest.map { [Double($0.bytes)] } ?? [])
            // The rest can outweigh a named tile: place by size, remember who is who.
            let order = weights.indices.sorted { weights[$0] > weights[$1] }
            let tiles = Treemap.tiles(order.map { weights[$0] }, in: CGRect(origin: .zero, size: box.size))
            ForEach(tiles, id: \.index) { tile in
                let i = order[tile.index]
                let size = CGSize(width: max(0, tile.rect.width - Space.pair), height: max(0, tile.rect.height - Space.pair))
                Group {
                    if i < shown.tiles.count {
                        EntryTile(entry: shown.tiles[i], tone: .tone(at: i), size: size, model: model)
                    } else if let rest = shown.rest {
                        MapTile(
                            name: plural(rest.count, "more", "more"),
                            value: rest.bytes.bytesText, size: size)
                    }
                }
                .frame(width: size.width, height: size.height)
                .position(x: tile.rect.midX, y: tile.rect.midY)
            }
        }
    }
}

private struct EntryTile: View {
    var entry: FolderEntry
    var tone: MapTone
    var size: CGSize
    var model: AnalyzeModel
    @State private var hovering = false

    var body: some View {
        Button {
            open(entry, model)
        } label: {
            MapTile(
                name: entry.title, value: entry.bytes.bytesText, tone: hovering ? tone.pressed : tone, size: size)
        }
        .bare()
        .onHover {
            hovering = $0; if $0 { model.selected = entry }
        }
        .help("\(entry.name), \(entry.bytes.bytesText)")
        .contextMenu { EntryActions(entry: entry, model: model) }
    }
}
