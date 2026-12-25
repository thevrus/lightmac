import AppKit
import CleanKit
import SwiftUI

/// Build folders and unused packages, one click from Clean: a row per project, nothing selected, and one button that
/// moves what was selected to the Trash after a question. The words and the numbers come from the model.
struct DeveloperView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var model = app.deps
        list(model)
            .pageWaits(waiting(model))
            .listPage(shown: offers(model)) { footer(model) }
            .undoToast(model, overBar: offers(model), keyOn: model.search.isEmpty)
            .page("Developer") { RefreshButton(busy: model.phase == .loading || model.working) { await model.reload() } }
            .sheet(item: $model.question) { ConfirmSheet(question: $0) }
            .failureAlert($model.failure)
            // Leaving the page cancels this, and the reading with it.
            .task { await model.open() }
            .onDisappear { model.builds.stopChecking() }
    }

    private func list(_ model: DependenciesModel) -> some View {
        List {
            Group {
                switch model.phase {
                case .idle, .loading: EmptyView()
                case .loaded:
                    FolderList(model: model).settles()
                    GetBack(model: model)
                }
                DockerRow(shown: model.phase == .loaded)
            }
            // No rules: rows and sections are told apart by space.
            .noRules()
        }
        .table()
        // On the list, not on the row: the row has no view to carry it until Docker has answered.
        .task { await app.docker.load() }
        .pageSearch(Bindable(model).search, prompt: L10n.t("Search projects"))
        // Command A ticks every project and build folder that may move.
        .onKeyPress("a", phases: .down) { press in
            guard press.modifiers.contains(.command) else { return .ignored }
            if !model.working { model.tickShown() }
            return .handled
        }
        // Rows leave after Move to Trash, and return after Undo, with a fade instead of a jump.
        .moves(with: model.shownProjects.map(\.id))
    }

    private func waiting(_ model: DependenciesModel) -> String? {
        switch model.phase {
        case .idle, .loading: "Looking for build folders and installed packages"
        case .loaded: nil
        }
    }

    /// The bar shows once something is selected, or while a removal runs: never an empty bar with a dead button.
    private func offers(_ model: DependenciesModel) -> Bool {
        if case .loaded = model.phase { return model.working || !model.nothingSelected }
        return false
    }

    @ViewBuilder private func footer(_ model: DependenciesModel) -> some View {
        if model.working {
            Spinner()
            BarNote(model.asking ? "Checking them again" : "Checking once more, then moving")
            QuietButton(title: "Stop") { model.stopChecking() }
                .help("Build folders not fully checked stay where they are.")
        } else {
            BarNote(model.totalLine).help(model.totalNote).settles()
        }
        Spacer()
        PrimaryPillButton(title: "Move to Trash…", busy: model.working, trashKey: true) { await model.ask() }
            .disabled(model.nothingSelected)
    }
}

private struct FolderList: View {
    var model: DependenciesModel

    var body: some View {
        let projects = model.shownProjects, leftOut = model.leftOut, builds = model.builds
        if !model.stayed.isEmpty {
            Section { Stayed(refusals: model.stayed, title: model.stayedTitle) }
        }
        if let checking = builds.checking {
            Section {
                LabeledContent {
                    Button("Stop") { builds.stopChecking() }
                } label: {
                    Text("Checking build folders, \(checking.done) of \(checking.total)").monospacedDigit()
                    Text("Each one is read in full for keys and your own files before it can be selected.")
                }
            }
        } else if builds.folders.contains(where: { $0.state == .unchecked }) {
            Section {
                LabeledContent {
                    Button("Check") { Task { await builds.checkAll() } }
                } label: {
                    Text("Some build folders were not checked")
                    Text("They cannot be selected until they were read in full.")
                }
            }
        }
        if projects.isEmpty, !model.developerProjects.isEmpty {
            NoMatch(search: model.search)
        } else if projects.isEmpty {
            Section {
                Text(leftOut.isEmpty ? "No build folder or installed package was found." : "Nothing can be selected right now.")
                    .foregroundStyle(Look.muted)
            }
        } else {
            // The head is the section's first row, not its header: a list's header sticks to the top on a filled band.
            Section {
                Text(
                    "Select projects you no longer work on, then click Move to Trash. Installing or building again brings the folders back."
                )
                .foregroundStyle(Look.muted).fixedSize(horizontal: false, vertical: true)
                SectionHeader(title: "Projects") {
                    SelectAllButton(allSelected: model.allSelected) {
                        if model.allSelected { model.untickAll() } else { model.tickShown() }
                    }
                    .disabled(model.working)
                }
                ForEach(projects) { ProjectRow(project: $0, model: model) }
            }
        }
        if !leftOut.isEmpty {
            // Nothing here can be done, so it is one quiet line until asked for, as System Data folds what macOS manages.
            let open = model.fold("left")
            Section {
                SectionHeader(title: "Left alone", count: leftOut.reduce(0) { $0 + $1.folders.count }) {
                    Button(open.wrappedValue ? "Hide" : "Show") { open.wrappedValue.toggle() }
                        .inlineLink()
                        .accessibilityLabel(open.wrappedValue ? "Hide Left alone" : "Show Left alone")
                }
                if open.wrappedValue {
                    ForEach(leftOut) { LeftOut(group: $0, model: model) }
                }
            } footer: {
                if open.wrappedValue {
                    Footnote("Nothing here can be selected. Used recently, not yet checked, or might be your files: these stay.")
                }
            }
            .moves(with: open.wrappedValue, Motion.quick)
        }
    }
}

extension DependenciesModel {
    fileprivate func fold(_ id: String) -> Binding<Bool> {
        Binding(get: { self.opened.contains(id) }, set: { if $0 { self.opened.insert(id) } else { self.opened.remove(id) } })
    }
}

private struct LeftOut: View {
    var group: DependenciesModel.LeftOut
    var model: DependenciesModel

    var body: some View {
        Fold(isOpen: model.fold("left:" + group.title)) {
            ForEach(group.folders) { folder in
                UnderFile(name: folder.path, note: folder.reason.sentence, size: folder.size, path: folder.path)
            }
        } label: {
            LabeledContent(group.title) { Text(group.countTitle) }
        } tick: {
            // Nothing to choose: only the room, so these line up with the projects above.
            Color.clear
        } icon: {
            FileIcon(path: group.folders.first?.path ?? "", size: FoldColumns.iconWidth)
        }
    }
}

private struct ProjectRow: View {
    var project: DeveloperProject
    var model: DependenciesModel

    var body: some View {
        let shared = project.sharedCautions
        Fold(isOpen: model.fold(project.root)) {
            ForEach(project.folders.filter { !(project.foldsStaying && $0.choice == .stays) }) { folder in
                FolderLine(folder: folder, model: model, said: shared)
            }
            if project.foldsStaying {
                StayingLine(project: project, model: model)
            }
        } label: {
            LabeledContent {
                Text(project.bytes.bytesText)
            } label: {
                Text(project.name)
                Text(project.worked())
                // A warning every folder in it carries is said here once, beside the tick that takes them all.
                ForEach(shared, id: \.self) { Caution($0) }
            }
            // How to get it back is in the question before anything moves, and here on hover.
            .help(project.back.isEmpty ? "" : "To get it back: \(project.back)")
        } tick: {
            if project.folders.contains(where: { $0.choice == .pick }) {
                Tick(state: model.tick(of: project), label: project.name) { model.toggle(project) }.disabled(model.working)
            } else {
                Spinner("Checking")
            }
        } icon: {
            FileIcon(path: project.root, size: FoldColumns.iconWidth)
        }
        .contextMenu { FileActions(path: project.root) }
    }
}

/// One folder under its project, with its tick, or a lock or a clock where it has none.
private struct FolderLine: View {
    var folder: DeveloperFolder
    var model: DependenciesModel
    /// Warnings the project's row already says.
    var said: [String] = []
    /// The folded line above already says why it stays.
    var quiet = false

    var body: some View {
        UnderRow {
            FolderRow(folder: folder, said: said, quiet: quiet)
        } tick: {
            if folder.choice == .pick {
                Tick(state: model.isSelected(folder) ? .on : .off, label: folder.name) {
                    model.select(folder, !model.isSelected(folder))
                }
                .disabled(model.working)
            } else {
                // No checkbox: the slot says it stays, the line beside it says why.
                Image(systemName: folder.choice == .stays ? "lock" : "clock").foregroundStyle(Look.muted)
                    .help(folder.choice == .stays ? "Stays where it is" : "Not checked yet")
                    .accessibilityLabel(folder.choice == .stays ? "Stays" : "Not checked yet")
            }
        } icon: {
            FileIcon(path: folder.path, size: Look.underIcon)
        }
    }
}

/// The folders of a project that stay, as one line with a lock: "11 folders stay where they are", and why when they
/// all say the same. A click shows them. Nothing in it can be selected, so it never asks to be read row by row.
private struct StayingLine: View {
    var project: DeveloperProject
    var model: DependenciesModel

    var body: some View {
        let open = model.fold(project.root + ":stays")
        let reason = project.stayingReason
        UnderRow {
            Button {
                open.wrappedValue.toggle()
            } label: {
                HStack(spacing: Space.pair) {
                    LabeledContent {
                    } label: {
                        Text("\(project.staying.count) folders stay where they are")
                        if let reason { Text(reason) }
                    }
                    Mark("chevron.right").rotationEffect(.degrees(open.wrappedValue ? 90 : 0)).moves(with: open.wrappedValue, Motion.quick)
                }
                .contentShape(Rectangle())
            }
            .bare()
            .accessibilityValue(open.wrappedValue ? "Expanded" : "Collapsed")
        } tick: {
            Image(systemName: "lock").foregroundStyle(Look.muted).help("Stays where it is").accessibilityHidden(true)
        }
        if open.wrappedValue {
            ForEach(project.staying) { FolderLine(folder: $0, model: model, quiet: reason != nil) }
        }
    }
}

private struct FolderRow: View {
    var folder: DeveloperFolder
    var said: [String] = []
    var quiet = false

    var body: some View {
        LabeledContent {
            HStack(spacing: Space.item) {
                if folder.bytes > 0 { Text(folder.bytes.bytesText) }
                if !folder.command.isEmpty {
                    Button("Copy Command") { Pasteboard.copy(folder.command) }
                        .help(DependenciesModel.shown(folder.command))
                }
            }
        } label: {
            Text(folder.name).lineLimit(1).truncationMode(.middle)
            ForEach(folder.cautions.filter { !said.contains($0) }, id: \.self) { Caution($0) }
            if !quiet { ForEach(folder.lines, id: \.self) { Text($0) } }
        }
        .contentShape(Rectangle())
        .help(([Paths.tilde(folder.path)] + folder.notes).joined(separator: "\n"))
        .contextMenu { FileActions(path: folder.path) }
    }
}

/// What brings back each folder this page moved, in one closed row under the list until it is wanted.
private struct GetBack: View {
    var model: DependenciesModel

    var body: some View {
        let rebuilds = model.rebuilds, reinstalls = model.reinstalls
        let count = rebuilds.count + reinstalls.reduce(0) { $0 + $1.folders.count }
        if count > 0 {
            Section {
                Fold(isOpen: model.fold("back")) {
                    ForEach(rebuilds) { f in
                        UnderFile(name: Paths.tilde(f.path), note: f.rebuild, size: f.bytes.bytesText, path: f.path)
                    }
                    ForEach(reinstalls, id: \.project.id) { item in
                        ForEach(item.folders, id: \.self) { folder in
                            UnderFile(
                                name: Paths.tilde(folder), note: item.project.restore.components(separatedBy: " && ").last ?? "",
                                size: item.folders.count == 1 ? item.project.sizeOnDisk.bytesText : "", path: folder)
                        }
                    }
                    // The exact lines that install the moved packages again.
                    ForEach(model.restoreCommands, id: \.self) { command in
                        UnderRow {
                            LabeledContent {
                                Button("Copy") { Pasteboard.copy(command) }
                            } label: {
                                Text(DependenciesModel.shown(command)).font(Type.code).lineLimit(1).truncationMode(.middle)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                } label: {
                    LabeledContent("To get them back") { Text(count == 1 ? "1 folder" : "\(count) folders") }
                } tick: {
                    Color.clear
                } icon: {
                    let first = rebuilds.first?.path ?? reinstalls.first?.folders.first ?? ""
                    FileIcon(path: first, isFolder: true, size: FoldColumns.iconWidth)
                }
            }
        }
    }
}

/// Docker's own prune: one sentence, one button, a question first. Only while a Docker on this Mac answers.
private struct DockerRow: View {
    var shown: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var docker = app.docker
        Group {
            if shown, docker.shows {
                Section("Docker") {
                    LabeledContent {
                        Button("Remove…", role: .destructive) { docker.ask() }.disabled(docker.working || (docker.reclaimable ?? 0) == 0)
                    } label: {
                        Text(docker.result ?? docker.title)
                        Text(DockerModel.note)
                    }
                }
            }
        }
        .sheet(item: $docker.question) { ConfirmSheet(question: $0) }
    }
}
