import AppKit
import BrewKit
import SwiftUI

/// Apps > Updates: one list, as a person reads it. What has a newer version first, each with its button and one
/// Update All; the command-line tools in one line that opens their own list.
struct UpdatesView: View {
    @Environment(AppModel.self) private var app
    /// Casks already confirmed: each finish toasts once, and a run's finishes update one count.
    @State private var success: SuccessNotice?
    @State private var confirmedDone: Set<String> = []
    /// "N apps update another way", open to list them.
    @State private var uncheckedOpen = false

    var body: some View {
        @Bindable var model = app.updates
        Shelves {
            if model.showsHomebrewPanel {
                HomebrewCard(model: model.homebrew, fillsPage: true)
            } else if model.report == nil {
                PageWaiting(model.title)
            } else {
                notes(model)
                // A search that finds no update hides the section, rather than a count over no rows.
                if model.search.isEmpty || !model.found(model.updates + model.others).isEmpty { available(model) }
                if app.showsDeveloper, !model.found(model.tools).isEmpty { toolsLine(model) }
                rest(model)
            }
        }
        // Homebrew installed, or the first check read: the list fades in once. A refresh moves nothing.
        .moves(with: model.showsHomebrewPanel)
        .moves(with: model.report == nil)
        .listPage()
        .page("", subtitle: "") {
            RefreshButton(busy: model.checking || model.running || model.showsHomebrewPanel) { await model.check() }
        }
        .pageSearch($model.search, prompt: "Search Apps")
        .failureAlert($model.failure)
        .successToast($success)
        .onChange(of: model.status) { _, status in confirmUpdates(status) }
        .task { await model.load() }
        .onPage { page, active in page.sheet(isPresented: $model.showsTools.onScreen(active)) { ToolsSheet() } }
        // An app opened or quit while the page shows changes its button at once.
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            model.refreshOpen()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            model.refreshOpen()
        }
    }

    /// An update landing confirms itself once, by name and picture while it is one, by count in a run. No Undo here:
    /// an update has nothing to put back, and the done row already offers Open.
    private func confirmUpdates(_ status: [String: UpdatesModel.Status]) {
        if status.isEmpty {
            confirmedDone = []
            return
        }
        let done = status.filter {
            if case .done = $0.value { return true }; return false
        }
        let fresh = done.keys.filter { !confirmedDone.contains($0) }
        confirmedDone.formUnion(fresh)
        guard !fresh.isEmpty else { return }
        success = app.updates.updatedNotice
    }

    @ViewBuilder private func notes(_ model: UpdatesModel) -> some View {
        if let note = model.homebrew.readyNote { HomebrewNote(text: note) }
        OldVersionsRow()
        if let open = model.openLine { Text(open).detail() }
        ForEach(model.report?.problems ?? [], id: \.self) { Caution($0) }
    }

    private func available(_ model: UpdatesModel) -> some View {
        let ours = model.found(model.updates)
        let others = model.found(model.others)
        return VStack(alignment: .leading, spacing: Space.pair) {
            SectionHeader(
                title: ours.isEmpty && others.isEmpty ? model.title : "Updates available",
                count: ours.isEmpty && others.isEmpty ? nil : ours.count + others.count
            ) {
                // The page's one button, and Stop in its place while it runs, so the line does not jump.
                if model.running {
                    QuietButton(title: "Stop") { model.stop() }
                        .disabled(model.stopping)
                        .help("An app that is being replaced is finished first, so none is left half updated.")
                } else if model.checking {
                    Spinner("Checking")
                } else if !model.pending.isEmpty {
                    RunButton(title: "Update All") { await model.updateAll() }
                        .compactButtons()
                        .disabled(!model.canUpdateAll)
                        .help(model.buttonTitle)
                }
            }
            if !ours.isEmpty || !others.isEmpty {
                RowStack {
                    ForEach(ours) { UpdateRow(update: $0, model: model) }
                    ForEach(others) { other in
                        AppLine(
                            icon: AppIcons.face(path: other.path, token: other.token, name: other.app), name: other.app,
                            bits: model.bits(other)
                        ) {
                            // The App Store updates its own: its Updates page is where that happens.
                            if UpdatesModel.source(other) == "App Store" {
                                Button("Update in App Store") { openAppStore() }.accessibilityLabel("Update \(other.app) in the App Store")
                            } else {
                                Button("Open to Update") { open(other.path) }.accessibilityLabel("Open \(other.app) to update it")
                            }
                        }
                        .help(other.note ?? "")
                    }
                }
            }
        }
    }

    /// The tools in one line, never one row each: they would bury the apps.
    private func toolsLine(_ model: UpdatesModel) -> some View {
        HStack(spacing: Space.item) {
            Button {
                model.showsTools = true
            } label: {
                HStack(spacing: Space.pair) {
                    Text("Command-line tools").font(Type.heading)
                    Text("\(model.tools.count)").foregroundStyle(Look.muted)
                    Image(systemName: "chevron.right").font(Type.caption).foregroundStyle(Look.muted)
                }
            }
            .bare()
            .help("Shows every command-line tool with a newer version.")
            .accessibilityLabel("Command Line Tools, \(model.tools.count) tools. Shows every command-line tool with a newer version.")
            Spacer(minLength: Space.item)
            if let total = model.toolsTotalText {
                Text(total).foregroundStyle(Look.muted)
            }
            // A row's capsule, not a second white Update All: the page has one, the apps'.
            Button("Update \(model.tools.count)") { Task { await model.updateAllTools() } }
                .disabled(!model.canUpdateAllTools)
                .accessibilityLabel("Update all command-line tools")
        }
        // A line of the list: its button is a row's.
        .rowActions()
    }

    @ViewBuilder private func rest(_ model: UpdatesModel) -> some View {
        if !model.unchecked.isEmpty, model.search.isEmpty {
            // Apps this page cannot update (the App Store's, ones Homebrew does not know): one quiet line, the list one
            // click away.
            let count = model.unchecked.reduce(0) { $0 + $1.apps.count }
            Fold(isOpen: $uncheckedOpen) {
                ForEach(model.unchecked) { group in
                    VStack(alignment: .leading, spacing: Space.line) {
                        Text(group.title)
                        Text(group.names).detail().textSelection(.enabled)
                    }
                }
            } label: {
                Text(count == 1 ? "1 app updates another way" : "\(count) apps update another way")
                    .help("LightMac can’t check these for updates. They update themselves or through their own store.")
            }
        }
    }

    private func open(_ path: String) {
        app.openURL(URL(fileURLWithPath: path))
    }

    private func openAppStore() {
        guard let url = URL(string: "macappstore://showUpdatesPage") else { return }
        app.openURL(url)
    }
}

private struct ToolsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let model = app.updates
        Sheet(
            title: "Command-Line Tools",
            message: "Homebrew updates them one at a time, after any app before them, and with them any tool they need."
        ) {
            SheetList(count: model.tools.count) {
                ForEach(model.tools) { UpdateRow(update: $0, model: model) }
            }
        } buttons: {
            Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            if model.running {
                Button("Stop") { model.stop() }.disabled(model.stopping)
            }
            PrimaryButton(title: "Update All") { await model.updateAllTools() }.disabled(!model.canUpdateAllTools)
        }
    }
}

private struct UpdateRow: View {
    @Environment(\.pageActive) private var active
    @Environment(AppModel.self) private var app
    var update: AppUpdate
    var model: UpdatesModel
    @State private var asksToQuit = false
    @State private var showsDetails = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.pair) {
            AppLine(
                icon: UpdatesModel.face(update),
                name: update.app, bits: model.bits(update)
            ) { action }
            if let problem { Caution(problem) }
            if let details {
                Fold(isOpen: $showsDetails) {
                    Text(details).detail().textSelection(.enabled)
                } label: {
                    Text(showsDetails ? "Hide Details" : "Show Details").foregroundStyle(Look.muted)
                }
            }
        }
        .confirmationDialog("Quit \(update.app) and update it?", isPresented: $asksToQuit.onScreen(active)) {
            Button("Quit and Update") { Task { await model.quitAndUpdate(update) } }
        } message: {
            Text("It opens again when the update is done.")
        }
    }

    private var problem: String? {
        if case .failed(let message) = model.status[update.key] { return message }
        return nil
    }

    /// Homebrew's own words, only when it failed.
    private var details: String? {
        guard problem != nil, let log = model.log[update.key], !log.isEmpty else { return nil }
        return log.joined(separator: "\n")
    }

    @ViewBuilder private var action: some View {
        switch model.status[update.key] {
        case .updating:
            ProgressRing(
                fraction: model.progress[update.key], label: "Updating \(update.app)",
                stop: model.canStop(update) ? { model.stopDownload(update) } : nil)
        case .waiting:
            if model.quitting.contains(update.path) {
                Spinner("Quitting \(update.app)")
            } else {
                AppButton("Cancel", app: update.app, weight: .quiet) { model.cancel(update.key) }
            }
        // Done: the next thing to do is use it.
        case .done:
            AppButton("Open", app: update.app) {
                app.openURL(URL(fileURLWithPath: update.path))
            }.settles()
        case .failed, nil:
            if model.isOpen(update) {
                AppButton("Quit and Update", app: update.app) { asksToQuit = true }.disabled(!model.canUpdate)
            } else {
                AppButton("Update", app: update.app) { await model.update([update]) }.disabled(!model.canUpdate)
            }
        }
    }
}

/// Homebrew's own cleanup: one sentence, one button, a question first. Only when its preview finds something.
private struct OldVersionsRow: View {
    @Environment(\.pageActive) private var active
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var cleanup = app.brewCleanup
        Group {
            if cleanup.shows {
                HStack(alignment: .firstTextBaseline, spacing: Space.item) {
                    VStack(alignment: .leading, spacing: Space.line) {
                        Text(cleanup.line)
                        Text(BrewCleanupModel.note).detail()
                    }
                    Spacer()
                    if cleanup.working { Spinner() }
                    Button("Remove old versions…", role: .destructive) { cleanup.ask() }
                        .disabled(cleanup.working || app.updates.busy || (cleanup.bytes ?? 0) == 0)
                }
                .rowActions()
            }
        }
        .sheet(item: $cleanup.question.onScreen(active)) { ConfirmSheet(question: $0) }
        .task { await cleanup.load() }
        // A kept page: an install on another tab can leave old versions behind, so look again on return.
        .onChange(of: active) { _, on in if on { Task { await cleanup.load() } } }
    }
}
