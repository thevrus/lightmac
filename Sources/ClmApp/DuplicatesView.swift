import AppKit
import CleanKit
import SwiftUI

/// Duplicate files, one click from Clean: one row per file worth removing, with one checkbox for its extra copies (the
/// copy that stays is never offered). Where the copies are opens under the row, and there another copy can be picked to
/// stay. Small duplicates are hidden and counted.
/// The bar shows once something is selected; its button moves the selected copies after a question that names each.
/// The words and numbers come from the model.
struct DuplicatesView: View {
    @Environment(AppModel.self) private var app
    @State private var question: ListedQuestion?
    @State private var deck: ReviewDeck?
    @State private var going: [String]?
    /// The selection before the deck changed it, until its question is answered. Put back if it is cancelled.
    @State private var beforeDeck: Set<String>?

    var body: some View {
        @Bindable var model = app.duplicates
        let bar = offers(model) && (!model.ticked.isEmpty || model.working)
        form(model).listPage(shown: bar) { footer(model) }
            .undoToast(model, overBar: bar)
            .page("Duplicates") {
                Button("Add folder…", systemImage: "folder.badge.plus") { addFolder(model) }
                    .help("Also look in a folder of your own. Library, apps and git repositories are left out.")
                    .disabled(model.phase == .looking || model.working)
                if offers(model) {
                    Button("Review one by one", systemImage: "rectangle.stack") { deck = ReviewDeck(model.deckCards) }
                        .help("Keep or Trash each copy in turn.")
                        .disabled(model.working)
                }
                RefreshButton(busy: model.phase == .looking || model.working) { await model.reload() }
                    .disabled(model.phase == .asking)
            }
            .sheet(item: $deck, onDismiss: { applyDeck(model) }) { deck in
                ReviewDeckView(deck: deck, title: "Duplicate files") { going = $0 }
            }
            .sheet(item: $question, onDismiss: { cancelDeck(model) }) { ConfirmSheet(question: $0) }
            .failureAlert($model.failure)
            .task { await model.load() }
            .onChange(of: model.phase, initial: true) { propose(model) }
            .onChange(of: model.proposing) { propose(model) }
    }

    /// The list is read and has copies that may move. The bar shows only while some are selected.
    private func offers(_ model: DuplicatesModel) -> Bool {
        if case .loaded = model.phase { return model.groups.contains { !DuplicatesModel.movable($0).isEmpty } }
        return false
    }

    private func looking(_ model: DuplicatesModel) -> Bool {
        switch model.phase {
        case .idle, .looking: true
        case .asking, .loaded: false
        }
    }

    private func propose(_ model: DuplicatesModel) {
        guard model.proposing, model.phase == .loaded else { return }
        model.proposing = false
        if !model.ticked.isEmpty { question = ask(model) }
    }

    /// The deck closed with copies marked Trash: they become the selection, and the page's own question opens.
    private func applyDeck(_ model: DuplicatesModel) {
        guard let paths = going, !paths.isEmpty else { return }
        going = nil
        let before = model.select(only: paths)
        if model.ticked.isEmpty {
            model.restore(selection: before)
        } else {
            beforeDeck = before
            question = ask(model)
        }
    }

    /// The question after the deck closed without moving: the page's selection is what it was before the deck.
    private func cancelDeck(_ model: DuplicatesModel) {
        guard let before = beforeDeck else { return }
        beforeDeck = nil
        model.restore(selection: before)
    }

    private func ask(_ model: DuplicatesModel) -> ListedQuestion {
        let rows = model.questionRows.map { ListedQuestion.Row(path: $0.path, note: $0.note, size: $0.size) }
        return ListedQuestion(title: model.confirmTitle, message: model.confirmMessage, rows: rows, button: "Move to Trash") {
            beforeDeck = nil
            Task { await model.remove(Set(rows.map(\.path))) }
        }
    }

    private func addFolder(_ model: DuplicatesModel) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: Paths.home)
        panel.prompt = "Add"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let why = model.add(folder: url.path) {
            model.failure = "\(url.lastPathComponent) cannot be added: \(why)."
        } else if model.phase != .asking {
            Task { await model.reload() }
        }
    }

    @ViewBuilder private func form(_ model: DuplicatesModel) -> some View {
        if model.phase == .asking {
            hero(title: model.askTitle, text: model.askText) {
                CleanPrimaryButton(title: "Look for duplicates") { await model.agree() }.padding(.top, Space.line)
            }
        } else if model.phase == .loaded, model.stayed.isEmpty, model.groups.isEmpty, model.folders.isEmpty {
            // Nothing worth a decision: a calm line, not a list.
            hero(title: model.emptyTitle, text: model.hiddenLine ?? "") { EmptyView() }
        } else {
            list(model)
        }
    }

    /// A headline and its line, centred in the page. The mascot lives on Clean and Ask only.
    private func hero<Action: View>(title: String, text: String, @ViewBuilder action: () -> Action)
        -> some View
    {
        VStack(spacing: Space.item) {
            Text(title).font(Type.hero).foregroundStyle(Look.warmInk)
                .accessibilityAddTraits(.isHeader)
            if !text.isEmpty {
                Text(text).foregroundStyle(Look.cleanMuted)
                    .fixedSize(horizontal: false, vertical: true).heroLine()
            }
            action()
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private func list(_ model: DuplicatesModel) -> some View {
        List {
            Group {
                switch model.phase {
                case .asking:
                    EmptyView()
                case .idle, .looking:
                    EmptyView()
                case .loaded:
                    DuplicateList(model: model)
                }
                // Not under the wait, which stands in the middle of the page.
                if !looking(model), !model.folders.isEmpty { AddedFolders(model: model) }
            }
            // No rules: rows and sections are told apart by space.
            .noRules()
        }
        .table()
        // Rows leave after Move to Trash, and return after Undo, with a fade instead of a jump.
        .moves(with: model.groups.map(\.files.first?.path))
        .pageWaits(looking(model) ? "Comparing the files in Downloads, Desktop and Documents" : nil) {
            QuietButton(title: "Stop") { model.stop() }
        }
        // Command A ticks every copy that may move.
        .onKeyPress("a", phases: .down) { press in
            guard press.modifiers.contains(.command) else { return .ignored }
            model.tickAll()
            return .handled
        }
    }

    @ViewBuilder private func footer(_ model: DuplicatesModel) -> some View {
        if model.working {
            Spinner()
            BarNote("Comparing each copy again, then moving")
        } else {
            BarNote(model.totalLine).settles()
        }
        Spacer()
        PrimaryPillButton(title: model.buttonTitle, busy: model.working, trashKey: true) { question = ask(model) }
            .disabled(model.ticked.isEmpty)
    }
}

private struct DuplicateList: View {
    var model: DuplicatesModel

    var body: some View {
        // The count, then what to press. What stays, what starts selected and what was left out are the count's help.
        Section {
            if !model.stayed.isEmpty { Stayed(refusals: model.stayed, title: model.stayedTitle) }
            Text(model.headline).lineLimit(1)
                .help(([model.summary] + model.leftOutLines).joined(separator: "\n"))
            if model.groups.contains(where: { !DuplicatesModel.movable($0).isEmpty }) {
                Text(
                    L10n.t("Select the files whose extra copies you want gone, then click Move to Trash.") + " "
                        + L10n.t("Open a file to choose which copy stays.")
                )
                .foregroundStyle(Look.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        Section {
            // Named by its first file, not by the copy that stays: picking another keeps the row open and in place.
            ForEach(model.groups, id: \.files.first?.path) { DuplicateRow(model: model, group: $0) }
        }
        if let hidden = model.hiddenLine {
            Section { Text(hidden).detail() }
        }
    }
}

/// One file saved more than once: its name, how many copies and what the extra ones take, and one checkbox for them.
/// Where each copy is shows only when the row is opened.
private struct DuplicateRow: View {
    var model: DuplicatesModel
    var group: DuplicateGroup
    @State private var isOpen = false

    var body: some View {
        let movable = DuplicatesModel.movable(group)
        let on = model.tickedCount(group)
        Fold(isOpen: $isOpen) {
            ForEach(group.files) { file in
                CopyRow(model: model, group: group, file: file)
            }
            if let left = DuplicatesModel.leftToYou(group) {
                UnderRow {
                    Button("Show in Finder") { Finder.reveal(group.files.first { $0.stays != nil }?.path ?? group.keep) }
                        .help(left)
                }
            }
        } label: {
            // The size is in the detail line ("3.1 GB extra"), so the row carries no second number.
            LabeledContent {
                EmptyView()
            } label: {
                Text(DuplicatesModel.title(group)).lineLimit(1).truncationMode(.middle).help(DuplicatesModel.title(group))
                Text(DuplicatesModel.detail(group)).monospacedDigit()
                if let left = DuplicatesModel.leftToYou(group) { Text(left) }
            }
            .help(Paths.tilde(group.keep))
        } tick: {
            if movable.isEmpty {
                // Nothing here LightMac may move: the column stays, empty, so names line up.
                Color.clear
            } else {
                Tick(state: on == movable.count ? .on : on == 0 ? .off : .some, label: DuplicatesModel.title(group)) {
                    model.set(group: group, ticked: on != movable.count)
                }
                .disabled(model.working)
            }
        } icon: {
            FileIcon(path: group.keep, isFolder: false, size: FoldColumns.iconWidth)
        }
    }
}

/// One copy of an opened file: where it is, what happens to it, and a button that makes it the one that stays. The copy
/// that stays has a check there instead, in the button's room, so nothing shifts when another is picked.
private struct CopyRow: View {
    var model: DuplicatesModel
    var group: DuplicateGroup
    var file: DuplicateFile

    var body: some View {
        UnderRow {
            HStack(spacing: Space.item) {
                FileWords(
                    name: DuplicatesModel.short(file.path), note: model.note(file, in: group),
                    size: file.keep ? "" : file.onDisk.bytesText, path: file.path)
                if model.canChoose(group) {
                    if file.keep {
                        button.hidden().overlay {
                            Image(systemName: "checkmark").foregroundStyle(Look.ink).accessibilityHidden(true)
                        }
                    } else {
                        button
                    }
                }
            }
        } icon: {
            FileIcon(path: file.path, size: Look.underIcon)
        }
    }

    private var button: some View {
        Button(L10n.t("Keep This")) { model.keep(file.path) }
            .rowActions()
            .help(L10n.t("This copy stays and the others become the extra copies. Nothing moves yet."))
            .accessibilityLabel(L10n.t("Keep the copy at %@", Paths.tilde(file.path)))
            .disabled(model.working)
    }
}

private struct AddedFolders: View {
    var model: DuplicatesModel

    var body: some View {
        Section {
            ForEach(model.folders, id: \.self) { folder in
                LabeledContent {
                    Button("Remove") { model.remove(folder: folder) }
                        .help("Stops looking in this folder.")
                        .disabled(model.phase == .looking || model.working)
                } label: {
                    Text(Paths.tilde(folder)).lineLimit(1).truncationMode(.middle).help(Paths.tilde(folder))
                }
            }
        } header: {
            Text("Also looked in")
        }
    }
}
