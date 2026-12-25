import CleanKit
import SwiftUI
import Uninstall

/// Left behind by deleted apps, one click from Clean: one folding row per app, each item inside with the
/// reason it is judged a leftover, and one button that moves the ticked ones to the Trash after a confirmation.
/// The words and the numbers come from the model.
struct OrphansView: View {
    @Environment(AppModel.self) private var app
    @State private var question: ListedQuestion?

    var body: some View {
        @Bindable var model = app.orphans
        form(model)
            .pageWaits(waiting(model))
            .listPage(shown: offers(model)) { footer(model) }
            .undoToast(model, overBar: offers(model), keyOn: model.search.isEmpty)
            .page(L10n.t("Left Behind")) { RefreshButton(busy: model.phase == .loading || model.working) { await model.reload() } }
            .sheet(item: $question) { ConfirmSheet(question: $0) }
            .failureAlert($model.failure)
            .task { await model.load() }
    }

    /// Every item that would move, not only how many.
    private func ask(_ model: OrphansModel) -> ListedQuestion {
        let rows = model.questionRows
        return ListedQuestion(title: model.confirmTitle, message: model.confirmMessage, rows: rows, button: "Move to Trash") {
            Task { await model.remove(Set(rows.map(\.path))) }
        }
    }

    private func form(_ model: OrphansModel) -> some View {
        List {
            Group {
                switch model.phase {
                case .idle, .loading: EmptyView()
                case .loaded:
                    if !model.hasOffers {
                        Section {
                            if !model.stayed.isEmpty { Stayed(refusals: model.stayed, title: model.stayedTitle) }
                            Text(model.emptyLine).foregroundStyle(Look.muted)
                            if let note = model.accessNote { Caution(note) }
                        }
                    } else {
                        OrphanList(model: model).settles()
                    }
                }
            }
            // No rules: rows and sections are told apart by space.
            .noRules()
        }
        .table()
        // Command A ticks every leftover on screen that may move: a search leaves the hidden ones as they were.
        .onKeyPress("a", phases: .down) { press in
            guard press.modifiers.contains(.command) else { return .ignored }
            guard !model.working else { return .handled }
            for item in model.shownGroups.flatMap(\.items) { model.set(item.path, ticked: true) }
            return .handled
        }
        // Rows leave after Move to Trash, and return after Undo, with a fade instead of a jump.
        .moves(with: model.shownGroups.map(\.id))
        .pageSearch(Bindable(model).search, prompt: L10n.t("Search apps"))
    }

    private func waiting(_ model: OrphansModel) -> String? {
        switch model.phase {
        case .idle, .loading: "Looking for files of apps that are no longer installed"
        case .loaded: nil
        }
    }

    /// The bar stands only for something selected, as on Uninstall: after a move its place is the toast's.
    private func offers(_ model: OrphansModel) -> Bool {
        model.phase == .loaded && (model.working || !model.ticked.isEmpty)
    }

    @ViewBuilder private func footer(_ model: OrphansModel) -> some View {
        if model.working {
            Spinner()
            BarNote("Checking the list again, then moving")
        } else {
            BarNote(model.totalLine).settles()
        }
        Spacer()
        PrimaryPillButton(title: "Move to Trash…", busy: model.working, trashKey: true) { question = ask(model) }
            .disabled(model.ticked.isEmpty)
    }
}

/// The old pushed page (Clean \u{2192} Left by Deleted Apps), kept so the menu bar's review link and Ask's
/// leftovers answer still arrive: it forwards to the Apps pill once leftovers were found, and shows the list
/// itself while they are still being looked for.
struct LeftoversForward: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if app.tabs(of: .apps).contains(.leftovers) {
            Color.clear
                .onAppear { app.go(.leftovers) }
        } else {
            OrphansView()
        }
    }
}

/// One folding row per app, closed at first: its picture, name and size, and a tick that takes the whole app. What stays
/// is not listed: nothing can be done with it here.
private struct OrphanList: View {
    var model: OrphansModel
    @State private var open: Set<String> = []

    var body: some View {
        Section {
            if !model.stayed.isEmpty { Stayed(refusals: model.stayed, title: model.stayedTitle) }
            Text(model.summary).fixedSize(horizontal: false, vertical: true)
            Text("Select what you no longer need, then click Move to Trash.").foregroundStyle(Look.muted)
            if let note = model.accessNote { Caution(note) }
        }
        Section {
            let shown = model.shownGroups
            if shown.isEmpty { NoMatch(search: model.search) }
            ForEach(shown) { group in
                Fold(isOpen: isOpen(group)) {
                    ForEach(group.items) { item in row(item) }
                } label: {
                    LabeledContent {
                        Text(group.bytes.bytesText)
                    } label: {
                        Text(group.name)
                        // The name is a guess from the identifier, so the identifier stays beside it.
                        Text("\(group.identifier) \u{00B7} \(itemCount(group.items.count))")
                    }
                } tick: {
                    groupTick(group)
                } icon: {
                    // The app is gone: the icon we ship for it, else the system's app picture.
                    ItemIcon(name: group.name)
                }
            }
        }
    }

    private func isOpen(_ group: OrphanGroup) -> Binding<Bool> {
        Binding {
            open.contains(group.id)
        } set: { on in
            if on { open.insert(group.id) } else { open.remove(group.id) }
        }
    }

    private func row(_ item: Leftover) -> some View {
        UnderFile(
            name: Paths.tilde(item.path), note: OrphansModel.note(item), size: item.bytes.bytesText, path: item.path,
            // A folder named com.maker.app is data, not an app bundle.
            isFolder: item.path.hasSuffix(".app") ? true : nil
        ) {
            Tick(state: model.ticked.contains(item.path) ? .on : .off, label: item.path) {
                model.set(item.path, ticked: !model.ticked.contains(item.path))
            }
            .disabled(model.working)
        }
    }

    private func groupTick(_ group: OrphanGroup) -> some View {
        let on = group.items.filter { model.ticked.contains($0.path) }.count
        return Tick(state: on == 0 ? .off : on == group.items.count ? .on : .some, label: group.name) {
            let take = on < group.items.count
            for item in group.items { model.set(item.path, ticked: take) }
        }
        .disabled(model.working)
    }
}
