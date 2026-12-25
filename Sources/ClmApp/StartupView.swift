import CleanKit
import SwiftUI

/// Startup: what starts by itself, one row per app with its icon and one plain line, leftovers first. A row opens to its
/// details (label, file, who it runs as, when) and Open Login Items. The user's own items have Stop Starting or Let It
/// Start; an item whose app is gone has Move to Trash…, which asks first. The words come from the model.
struct StartupView: View {
    /// Help on the button that opens the system's list of login items.
    static let loginItemsHelp = "Opens System Settings > General > Login Items."

    @Environment(AppModel.self) private var app
    @State private var question: ListedQuestion?
    @State private var open: Set<String> = []

    var body: some View {
        let model = app.startup
        Shelves {
            VStack(alignment: .leading, spacing: Space.item) {
                LabeledContent {
                    Button("Open Login Items") { model.openLoginItems() }
                        .help(StartupView.loginItemsHelp)
                } label: {
                    Text(model.intro)
                    Text(model.hint)
                }
                if model.loading && model.report == nil { Waiting("Reading") }
                if let line = model.emptyLine { Text(line) }
                if let line = model.message { Caution(line).textSelection(.enabled) }
                if let line = model.resultLine {
                    LabeledContent {
                        if model.canUndo { QuietButton(title: "Undo", busy: model.working, undoKey: true) { await model.undo() } }
                    } label: {
                        Text(line)
                    }
                }
            }
            ForEach(model.sections, id: \.section) { part in
                VStack(alignment: .leading, spacing: Space.item) {
                    SectionHeader(title: part.section.title)
                    ForEach(part.rows) { row in
                        StartupRowView(model: model, row: row, isOpen: binding(row.id)) { question = model.question(row) }
                    }
                }
            }
            if let list = model.list, let line = list.managedLine {
                VStack(alignment: .leading, spacing: Space.item) {
                    Fold(isOpen: binding("managed")) {
                        ForEach(list.managed, id: \.self) { label in
                            UnderRow { Text(label).detail().textSelection(.enabled) }
                        }
                        UnderRow { Text("Your organization or macOS set these up. Only an administrator can change them.").detail() }
                    } label: {
                        LabeledContent {
                        } label: {
                            Text(line)
                        }
                    } icon: {
                        RowIcon("building.2")
                    }
                    footnote(model)
                }
            } else if !model.footLines.isEmpty {
                footnote(model)
            }
            // Only when Homebrew is on this Mac: its services are the list's last group, one click less than a page.
            if app.brewServices.linkTitle != nil { BrewServicesGroup() }
        }
        .listPage()
        .pageSearch(Bindable(model).search, prompt: "Search Startup Items")
        // A reading takes the place of its spinner in one fade, keyed on that alone: nothing moves while it arrives.
        .moves(with: model.report == nil)
        .onPage { page, active in page.sheet(item: $question.onScreen(active)) { ConfirmSheet(question: $0) } }
        // Stop, Start and Restart of a Homebrew service ask first, as they did on their own page.
        .alert(
            app.brewServices.confirm?.title ?? "",
            isPresented: Binding(get: { app.brewServices.confirm != nil }, set: { if !$0 { app.brewServices.confirm = nil } }),
            presenting: app.brewServices.confirm
        ) { confirm in
            Button(confirm.button, role: confirm.action == .start ? nil : .destructive) { Task { await app.brewServices.run(confirm) } }
            Button("Cancel", role: .cancel) {}
        } message: { confirm in
            Text(confirm.message)
        }
        .page(L10n.t("Startup")) {
            // One refresh for the page: the startup items and the Homebrew services below them.
            RefreshButton(title: "Read again", busy: model.loading || model.working || app.brewServices.loading) {
                await model.reload()
                await app.brewServices.load()
            }
        }
        .task {
            if model.report == nil { await model.load() }
            if app.brewServices.state == nil { await app.brewServices.load() }
        }
    }

    private func footnote(_ model: StartupModel) -> some View {
        // On the page's own edge: these rows stand in no card.
        Text(model.footLines.joined(separator: "\n")).detail().reading()
    }

    private func binding(_ id: String) -> Binding<Bool> {
        Binding(get: { open.contains(id) }, set: { if $0 { open.insert(id) } else { open.remove(id) } })
    }
}

private struct StartupRowView: View {
    var model: StartupModel
    var row: StartupRow
    @Binding var isOpen: Bool
    var ask: () -> Void

    var body: some View {
        ActionFold(isOpen: $isOpen) {
            ForEach(row.items) { item in
                UnderRow {
                    LabeledContent {
                    } label: {
                        Text(item.label)
                        Text("Runs as: \(item.runsAs). \(item.when).")
                        Text(Paths.tilde(item.record))
                    }
                    .textSelection(.enabled)
                    .help(item.program.map { "Starts \(Paths.tilde($0))" } ?? "")
                    .contextMenu { FileActions(path: item.record) }
                }
            }
            UnderRow {
                LabeledContent {
                    Button("Open Login Items") { model.openLoginItems() }
                        .help(StartupView.loginItemsHelp)
                } label: {
                    Text(model.settingsLine(row))
                }
            }
        } label: {
            LabeledContent {
            } label: {
                Text(row.name)
                if let line = row.line { Text(line) }
            }
        } icon: {
            RowIcon(AppIcons.face(path: row.app, name: row.name))
        } action: {
            switch model.action(for: row) {
            case .toggle:
                HStack(spacing: Space.pair) {
                    if model.acting == row.id { Spinner() }
                    Toggle(
                        "Starts by Itself",
                        isOn: Binding(get: { model.isOn(row) }, set: { on in Task { await model.set(row, on: on) } })
                    )
                    .labelsHidden()
                    // A switch, as macOS's own Login Items list draws each one.
                    .switches()
                    .statusToggle()
                    .help(
                        model.isOn(row)
                            ? "Turn off: it will not start until you turn it on again." : "Turn on: it starts again at your next login."
                    )
                    .disabled(model.working)
                }
            case .trash:
                Button("Move to Trash…", role: .destructive) { ask() }
                    .help("Moves its startup file to the Trash, with Undo.")
                    .disabled(model.working)
            case .settings:
                Button {
                    model.openLoginItems()
                } label: {
                    HStack(spacing: Space.line) {
                        Text("Change in Settings")
                        Image(systemName: "arrow.up.right").accessibilityHidden(true)
                    }
                }
                .inlineLink()
                .help("Only System Settings can turn this one off. Opens Login Items.")
            }
        }
    }
}
