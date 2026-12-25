import AppKit
import CleanKit
import SwiftUI

/// What AI tools keep on this Mac, one click from Clean. One flat list: every group is one row
/// (tick, title, one grey line, size, chevron), opened in place. Caches and old versions are Clean's own items,
/// ticked as on Clean; chats list only once their row is opened or an age is picked there; models, leftovers and settings
/// entries are the user's pick; the last rows are kept, read-only. One button moves what is ticked to the Trash;
/// Ollama's models have a button of their own inside their row.
struct AIToolsView: View {
    /// Under a list when a folder could not be read.
    static let partialNote = "Some folders couldn't be read, so this may be incomplete."

    @Environment(AppModel.self) private var app
    @State private var question: ListedQuestion?
    /// A removal that just landed, or its undo, confirmed at the foot of the page. The list stays.
    @State private var success: SuccessNotice?

    var body: some View {
        @Bindable var clean = app.clean
        let model = app.aiTools
        let safe = clean.aiItems
        // The bar stands whenever the page has rows, ticked or not: "Nothing is selected" beside a disabled
        // Move button teaches the flow before the first tick, as on Orphans.
        let hasContent =
            model.phase == .loaded && !(safe.isEmpty && AIToolsModel.isEmpty(model) && reviewGroups.isEmpty)
        list(model, safe: safe)
            .pageWaits(model.phase != .loaded ? "Looking at what AI tools keep" : nil)
            .listPage(shown: hasContent) { bar(model, safe: safe) }
            .successToast($success, overBar: hasContent)
            .onChange(of: model.removed) {
                // Looked again: nothing here to undo any more.
                if model.removed == nil { success = nil }
                guard let line = model.movedLine else { return }
                success = SuccessNotice(text: line, undo: { @MainActor in _ = Task { await model.undo() } })
            }
            .onChange(of: model.undoNotes == nil) {
                if let line = model.undoneLine { success = SuccessNotice(text: line) }
            }
            .undoKey(when: model.canUndo) { await model.undo() }
            .page("AI Tools") { RefreshButton(busy: model.phase == .loading || model.working) { await model.reload() } }
            .sheet(item: $question) { ConfirmSheet(question: $0) }
            .alert(
                "Couldn’t Finish",
                isPresented: Binding(
                    get: { model.failure != nil || clean.failure != nil }, set: { if !$0 { model.failure = nil; clean.failure = nil } })
            ) {
                Button("OK") {}
            } message: {
                Text(model.failure ?? clean.failure ?? "")
            }
            .task { await model.load() }
    }

    private func list(_ model: AIToolsModel, safe: [Item]) -> some View {
        List {
            Group {
                if model.phase != .loaded {
                    EmptyView()
                } else if safe.isEmpty && AIToolsModel.isEmpty(model) && reviewGroups.isEmpty {
                    AIToolsNotes(model: model)
                    Section { Text("Nothing from AI tools was found.").foregroundStyle(Look.muted) }
                } else {
                    AIToolsNotes(model: model)
                    // What to do on this page, once, before the rows. Ollama's own removal is named only when it applies.
                    Section {
                        Text(
                            "Open a row to see what is in it, select what you no longer need, then click Move to Trash."
                                + (model.ollama.models.isEmpty ? "" : " Ollama models are removed for good.")
                        )
                        .foregroundStyle(Look.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    // One list, no sections: safe rows, chats, models and leftovers, then what is kept, read-only.
                    Section {
                        ForEach(AIToolsModel.safeRows(safe), id: \.title) { CleanItemsRow(row: $0) }
                        ForEach(ChatSource.allCases.map(model.list).filter { !$0.units.isEmpty || $0.inCloud > 0 }, id: \.source) {
                            ChatRow(model: model, list: $0)
                        }
                        if !model.ollama.models.isEmpty { OllamaRow(model: model) }
                        if !model.leftovers.offered.isEmpty || !model.leftovers.kept.isEmpty { LeftoversRow(model: model) }
                        if !model.configs.offered.isEmpty || !model.configs.kept.isEmpty { ConfigsRow(model: model) }
                        // What the scan found for review that this page does not handle itself: shown, never moved from here.
                        ForEach(reviewGroups) { KeptGroupRow(group: $0) }
                    }
                }
            }
            // No rules: rows and sections are told apart by space.
            .noRules()
        }
        .table()
        // Command A ticks everything on the page that may move.
        .onKeyPress("a", phases: .down) { press in
            guard press.modifiers.contains(.command) else { return .ignored }
            model.tickChats(ChatSource.allCases.flatMap { model.offered($0).map(\.id) }, true)
            model.tickLeftovers(model.leftovers.offered.flatMap(\.items).map(\.path), true)
            model.tickConfigs(model.configs.offered.map(\.id), true)
            model.pickModels(model.ollama.offered.map(\.name), true)
            return .handled
        }
    }

    /// What the scan offers for review in the `ai` bucket, less what this page lists better itself: chats by age,
    /// Ollama's models by name.
    private var reviewGroups: [ItemGroup] { AIToolsModel.reviewGroups(app.clean.aiReview) }

    @ViewBuilder private func bar(_ model: AIToolsModel, safe: [Item]) -> some View {
        let (ticked, bytes, count) = model.selection(safe: safe)
        if model.busyWithClean {
            Spinner()
            BarNote("Checking again, then moving")
        } else {
            BarNote(count == 0 ? "Nothing is selected" : "\(count) selected").settles()
        }
        Spacer()
        PrimaryPillButton(
            title: (bytes > 0 ? "Move \(bytes.bytesText) to Trash" : "Move to Trash") + (model.tickedCount > 0 ? "…" : ""),
            busy: model.busyWithClean, trashKey: true
        ) {
            if await model.press(cleanItems: ticked) { question = ask(model, cleanItems: ticked) }
        }
        .disabled(count == 0 || model.busyWithClean)
    }

    private func ask(_ model: AIToolsModel, cleanItems: [Item]) -> ListedQuestion {
        var rows = cleanItems.map { ListedQuestion.Row(path: $0.path, note: $0.name, size: $0.bytes.bytesText) }
        rows += model.tickedChatUnits.map { ListedQuestion.Row(path: $0.id, note: $0.source.title, size: $0.bytes.bytesText) }
        rows += model.tickedLeftoverParts.map {
            ListedQuestion.Row(path: $0.path, note: "Left by a tool that is gone", size: $0.bytes.bytesText)
        }
        rows += model.tickedConfigEntries.map {
            ListedQuestion.Row(
                path: $0.file, note: "\($0.name): runs \(Paths.tilde($0.missing)), which is gone. A copy goes to the Trash first.")
        }
        let named = model.tickedNames
        let paths = Set(cleanItems.map(\.path))
        return ListedQuestion(
            title: "Move \(itemCount(rows.count)) to the Trash?",
            message: "Nothing is deleted. \(TrashWords.undoPromise("every item"))",
            rows: rows, button: "Move to Trash"
        ) {
            Task { await model.confirm(cleanPaths: paths, named: named) }
        }
    }
}

struct CleanItemsRow: View {
    struct Row {
        var title: String
        var line: String
        var items: [Item]
        var bytes: UInt64 { items.reduce(0) { $0 + $1.bytes } }
    }

    var row: Row
    @State private var opened = false
    @Environment(AppModel.self) private var app

    var body: some View {
        let model = app.clean
        let on = row.items.filter(model.isTicked).count
        Fold(isOpen: $opened) {
            ForEach(row.items, id: \.path) { item in
                UnderFile(
                    name: item.name, place: Paths.tilde(item.path),
                    note: ([SafetyWords.of(item.tier)] + item.reasons).joined(separator: ", "),
                    size: item.bytes.bytesText, path: item.path
                ) {
                    Tick(state: model.isTicked(item) ? .on : .off, label: item.name) { model.tick([item], !model.isTicked(item)) }
                        .disabled(!model.canTick)
                }
            }
        } label: {
            RowWords(
                title: row.title, count: on == row.items.count ? "" : "\(on) of \(row.items.count) selected", line: row.line,
                size: row.bytes.bytesText)
        } tick: {
            Tick(state: on == row.items.count ? .on : on == 0 ? .off : .some, label: row.title) {
                model.tick(row.items, on != row.items.count)
            }
            .disabled(!model.canTick)
        } icon: {
            FileIcon(path: row.items.first?.path ?? "", size: FoldColumns.iconWidth)
        }
    }
}

private struct RowWords: View {
    var title: String
    var count = ""
    var line: String
    var size: String

    var body: some View {
        LabeledContent {
            Text(size).monospacedDigit()
        } label: {
            Text(count.isEmpty ? title : "\(title) · \(count)")
            Text(line).foregroundStyle(Look.muted).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A kept thing under a row: grey, with its reason, and no checkbox.
private struct KeptLine: View {
    var name: String
    var reason: String

    var body: some View {
        UnderRow {
            LabeledContent {
                EmptyView()
            } label: {
                Text(name).lineLimit(1).truncationMode(.middle).help(name)
                Text(reason)
            }
            .foregroundStyle(Look.muted)
        }
    }
}

// MARK: - Chats

extension ChatSource {
    /// The command or app that writes these chats, for its picture.
    fileprivate var tool: String {
        switch self {
        case .claudeCode, .claudeApp: "claude"
        case .codex: "codex"
        case .cursor: "cursor"
        }
    }
}

private struct ChatRow: View {
    var model: AIToolsModel
    var list: ChatList
    @State private var opened = false
    @Environment(\.inTable) private var inTable

    // The age picker stands on the row itself, on its grey line: it is what lists the chats, so it must be
    // reachable without opening the row first. Opening a row with no age picked picks the smallest one, so an
    // opened row is never empty; that only lists, it selects nothing.
    // `Fold` cannot hold it (its label is one button, and a button inside a button does not answer), so this
    // row draws Fold's columns by hand: tick, icon, words, size, chevron.
    var body: some View {
        let age = model.age(list.source)
        let offered = model.offered(list.source)
        let on = offered.filter { model.tickedChats.contains($0.id) }
        let columns = FoldColumns(tick: true, icon: true)
        HStack(spacing: Space.item) {
            Tick(state: on.count == offered.count && !offered.isEmpty ? .on : on.isEmpty ? .off : .some, label: list.source.title) {
                model.tickChats(offered.map(\.id), on.count != offered.count)
            }
            .disabled(model.working || age == .none || offered.isEmpty)
            // A greyed tick says why, and a live one says what it selects: every listed chat, not this row.
            .help(
                age == .none
                    ? "Choose an age first: nothing is listed yet."
                    : offered.isEmpty
                        ? "No chats older than \(age.phrase)."
                        : "Selects every listed chat."
            )
            .frame(width: FoldColumns.tickWidth)

            HStack(spacing: Space.item) {
                // The app that wrote them when it is on this Mac (Claude, Codex, Cursor), else the Terminal's picture.
                ItemIcon(name: list.source.tool, tool: true).frame(width: FoldColumns.iconWidth)
                VStack(alignment: .leading, spacing: Space.line) {
                    Button {
                        toggle()
                    } label: {
                        Text(title(on: on.count, offered: offered.count)).fixedSize(horizontal: false, vertical: true)
                    }
                    .rowButton()
                    .accessibilityValue(opened ? "Expanded" : "Collapsed")
                    HStack(spacing: Space.pair) {
                        Text(line(age, offered)).detail()
                        Dropdown(
                            "List Chats",
                            selection: Binding(
                                get: { age },
                                set: { picked in
                                    model.setAge(picked, for: list.source)
                                    opened = true
                                }),
                            of: ChatAge.allCases.filter { $0 != .none }, help: "Lists chats older than this."
                        ) { $0 == .none ? "Choose an age" : $0.title }
                        .disabled(model.working)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Space.item)
                Text(size(age: age, offered: offered)).foregroundStyle(Look.muted).monospacedDigit()
            }
            Button {
                toggle()
            } label: {
                Mark("chevron.right").rotationEffect(.degrees(opened ? 90 : 0)).moves(with: opened, Motion.quick)
                    .contentShape(Rectangle())
            }
            .bare()
            .accessibilityLabel(opened ? "Hide Details" : "Show Details")
            .accessibilityValue(opened ? "Expanded" : "Collapsed")
        }
        .padding(.vertical, Look.rowPad)
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + columns.words }
        .listRowSeparator(.hidden)
        if opened {
            Group {
                // `.none` here only if the pick was refused because a removal was running.
                if age == .none {
                    UnderRow { Text("Choose an age to list the chats.").detail() }
                } else if offered.isEmpty {
                    UnderRow { Text("No chats older than \(age.phrase)").detail() }
                } else {
                    UnderRow { Text("Moved chats can’t be continued.").detail() }
                }
                ForEach(offered) { unit in
                    UnderFile(
                        name: (unit.id as NSString).lastPathComponent,
                        place: Paths.tilde((unit.id as NSString).deletingLastPathComponent),
                        note: "Last written \(Self.date(unit.newest))", size: unit.bytes.bytesText, path: unit.id
                    ) {
                        Tick(state: model.tickedChats.contains(unit.id) ? .on : .off, label: unit.id) {
                            model.tickChats([unit.id], !model.tickedChats.contains(unit.id))
                        }
                        .disabled(model.working)
                    }
                }
                let newer = list.newer(than: age, now: Date()).count
                if age != .none, newer > 0 {
                    KeptLine(name: plural(newer, "chat"), reason: "Newer than the age you picked")
                }
                if list.inCloud > 0 {
                    KeptLine(name: chats(list.inCloud), reason: "Only in iCloud, not counted")
                }
                if list.partial {
                    UnderRow {
                        Text("Some folders couldn’t be read, so this may be incomplete.").detail()
                    }
                }
            }
            .environment(\.foldColumns, columns)
            // The block ends with a little room, as Fold's does, so the next row is not read as part of it.
            if inTable {
                Color.clear.frame(height: Look.underRowPad).listRowSeparator(.hidden, edges: .top)
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + columns.words }
                    .accessibilityHidden(true)
            }
        }
    }

    private func toggle() {
        if !opened, model.age(list.source) == .none { model.setAge(.days30, for: list.source) }
        opened.toggle()
    }

    private func title(on: Int, offered: Int) -> String {
        on == 0 || on == offered ? list.source.title : "\(list.source.title) · \(on) of \(offered) selected"
    }

    private func size(age: ChatAge, offered: [ChatUnit]) -> String {
        (age == .none ? list.bytes : offered.reduce(UInt64(0)) { $0 + $1.bytes }).bytesText
    }

    private func line(_ age: ChatAge, _ offered: [ChatUnit]) -> String {
        // With nothing picked the size at the right is everything there is, so the line says "in total":
        // after a pick the size is only the listed chats, and the line names the age they are older than.
        if age == .none { return "\(chats(list.units.count)) in total" }
        return offered.isEmpty ? "No chats older than \(age.phrase)" : "\(chats(offered.count)) older than \(age.phrase)"
    }

    private func chats(_ n: Int) -> String { plural(n, "chat") }

    static func date(_ seconds: Int64) -> String {
        Date(timeIntervalSince1970: TimeInterval(seconds)).formatted(date: .abbreviated, time: .omitted)
    }
}

// MARK: - Models and leftovers

private struct OllamaRow: View {
    var model: AIToolsModel
    @State private var opened = false
    @State private var question: ListedQuestion?

    var body: some View {
        let report = model.ollama
        Fold(isOpen: $opened) {
            ForEach(report.offered) { m in
                UnderFile(name: m.name, note: "Downloaded \(ChatRow.date(m.pulled))", size: m.bytes.bytesText, path: m.manifest) {
                    Tick(state: model.pickedModels.contains(m.name) ? .on : .off, label: m.name) {
                        model.pickModels([m.name], !model.pickedModels.contains(m.name))
                    }
                    .disabled(model.working || !report.serverUp)
                }
            }
            ForEach(report.kept, id: \.path) { KeptLine(name: $0.path, reason: $0.reason) }
            UnderRow {
                if let line = model.modelsLine {
                    Text(line).foregroundStyle(Look.muted)
                } else if !report.serverUp {
                    Text("Open Ollama to remove models here.").foregroundStyle(Look.muted)
                } else if !report.offered.isEmpty {
                    Button(removeTitle) { question = ask() }
                        .disabled(model.pickedModels.isEmpty || model.working)
                }
            }
        } label: {
            let n = report.offered.count
            RowWords(
                title: "Ollama models",
                line: n == 0
                    ? "Every model was downloaded in the last 30 days or is in use."
                    : "\(plural(n, "model")) downloaded over 30 days ago. Removed with Ollama, not the Trash.",
                size: report.freed(Set(report.offered.map(\.name))).bytesText)
        } tick: {
            Color.clear
        } icon: {
            ItemIcon(name: "ollama", tool: true)
        }
        .sheet(item: $question) { ConfirmSheet(question: $0) }
    }

    private var removeTitle: String {
        let n = model.pickedModels.count
        return n == 0 ? "Remove Models…" : "Remove \(plural(n, "Model"))…"
    }

    private func ask() -> ListedQuestion {
        let picked = model.ollama.offered.filter { model.pickedModels.contains($0.name) }
        let n = picked.count
        return ListedQuestion(
            title: "Remove \(plural(n, "model")) with Ollama?",
            message:
                "This frees \(model.pickedModelBytes.bytesText) right away. They do not go to the Trash and Undo can’t bring them back. To get one back, download it again.",
            rows: picked.map { ListedQuestion.Row(path: $0.name, note: "ollama rm \($0.name)", size: $0.bytes.bytesText) }, button: "Remove"
        ) {
            let names = Set(picked.map(\.name))
            Task { await model.removeModels(names) }
        }
    }
}

private struct LeftoversRow: View {
    var model: AIToolsModel
    @State private var opened = false

    var body: some View {
        let offered = model.leftovers.offered
        let parts = offered.flatMap(\.items)
        let on = parts.filter { model.tickedLeftovers.contains($0.path) }
        Fold(isOpen: $opened) {
            ForEach(offered) { left in
                ForEach(left.items, id: \.path) { part in
                    UnderFile(name: Paths.tilde(part.path), note: "Left by \(left.tool)", size: part.bytes.bytesText, path: part.path) {
                        Tick(state: model.tickedLeftovers.contains(part.path) ? .on : .off, label: part.path) {
                            model.tickLeftovers([part.path], !model.tickedLeftovers.contains(part.path))
                        }
                        .disabled(model.working)
                    }
                }
            }
            ForEach(model.leftovers.kept, id: \.path) { KeptLine(name: Paths.tilde($0.path), reason: $0.reason) }
        } label: {
            RowWords(
                title: "Leftovers of removed tools",
                count: on.isEmpty || on.count == parts.count ? "" : "\(on.count) of \(parts.count) selected",
                line: line(offered), size: offered.reduce(UInt64(0)) { $0 + $1.bytes }.bytesText)
        } tick: {
            if parts.isEmpty {
                Color.clear
            } else {
                Tick(state: on.count == parts.count ? .on : on.isEmpty ? .off : .some, label: "Leftovers of removed tools") {
                    model.tickLeftovers(parts.map(\.path), on.count != parts.count)
                }
                .disabled(model.working)
            }
        } icon: {
            FileIcon(path: parts.first?.path ?? "", size: FoldColumns.iconWidth)
        }
    }

    private func line(_ offered: [ToolLeftover]) -> String {
        guard !offered.isEmpty else { return "Every tool that left a folder is still on this Mac or was used lately." }
        var tools: [String] = []
        for t in offered.map(\.tool) where !tools.contains(t) { tools.append(t) }
        let names = tools.count > 1 ? tools.dropLast().joined(separator: ", ") + " and " + tools.last! : tools[0]
        let models = offered.reduce(UInt64(0)) { $0 + $1.modelBytes }
        let base = "Folders left by \(names), which \(tools.count == 1 ? "is" : "are") no longer on this Mac."
        return models > 0 ? base + " Includes \(models.bytesText) of downloaded models and your chats." : base
    }
}

private struct ConfigsRow: View {
    var model: AIToolsModel
    @State private var opened = false

    var body: some View {
        let offered = model.configs.offered
        let on = offered.filter { model.tickedConfigs.contains($0.id) }
        Fold(isOpen: $opened) {
            ForEach(offered) { e in
                UnderFile(
                    name: "\(e.tool): \(e.name)", place: Paths.tilde(e.file), note: "Runs \(Paths.tilde(e.missing)), which is gone",
                    path: e.file
                ) {
                    Tick(state: model.tickedConfigs.contains(e.id) ? .on : .off, label: e.name) {
                        model.tickConfigs([e.id], !model.tickedConfigs.contains(e.id))
                    }
                    .disabled(model.working)
                }
            }
            ForEach(model.configs.kept, id: \.path) { KeptLine(name: Paths.tilde($0.path), reason: $0.reason) }
        } label: {
            RowWords(
                title: "Orphaned hooks and MCP servers",
                count: on.isEmpty || on.count == offered.count ? "" : "\(on.count) of \(offered.count) selected",
                line: "Settings that run scripts or programs that are gone.",
                size: plural(offered.count, "entry", "entries"))
        } tick: {
            if offered.isEmpty {
                Color.clear
            } else {
                Tick(state: on.count == offered.count ? .on : on.isEmpty ? .off : .some, label: "Orphaned hooks and MCP servers") {
                    model.tickConfigs(offered.map(\.id), on.count != offered.count)
                }
                .disabled(model.working)
            }
        } icon: {
            FileIcon(path: offered.first?.file ?? "settings.json", isFolder: false, size: FoldColumns.iconWidth)
        }
    }
}

/// A kept group at the end of the list: the same row shape, read-only, opened in place. Nothing here moves
/// from this page; each item keeps the menu it has on the review lists.
private struct KeptGroupRow: View {
    var group: ItemGroup
    @State private var opened = false

    var body: some View {
        Fold(isOpen: $opened) {
            ForEach(group.items, id: \.path) { ReviewItemRow(item: $0, ticks: .none) }
        } label: {
            RowWords(title: group.title, line: group.names, size: group.bytes.bytesText)
        } tick: {
            Color.clear
        } icon: {
            FileIcon(path: group.items.first?.path ?? "", size: FoldColumns.iconWidth)
        }
    }
}

// MARK: - After the button

/// Over the list, only when something did not go as asked: what stayed, or what Undo could not put back.
private struct AIToolsNotes: View {
    var model: AIToolsModel

    var body: some View {
        if !model.stayed.isEmpty {
            Section { Stayed(refusals: model.stayed, title: L10n.t("Left alone")) }
        }
        if let notes = model.undoNotes, !notes.isEmpty {
            Section {
                ForEach(notes, id: \.self) { Caution($0) }
                if !model.keptCopies.isEmpty {
                    Button("Show the Old Copies in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting(model.keptCopies.map { URL(fileURLWithPath: $0) })
                    }
                }
            }
        }
    }
}
