import CleanKit
import SwiftUI
import Uninstall

struct UninstallView: View {
    @Environment(AppModel.self) private var app
    @State private var question: ListedQuestion?
    /// The permission check before the question may take a moment: one press at a time.
    @State private var asking = false
    @State private var quitting = false
    /// Pressed, but nothing could go: the app did not quit.
    @State private var stayed: String?
    /// The app whose details were asked for, while its plan is still being read: the toast says so, and the popover
    /// opens by itself once the plan lands. Cleared when the popover closes or this page leaves the screen, so a
    /// late plan never opens a popover over whatever the user has moved on to.
    @State private var wantsDetails: InstalledApp.ID?

    var body: some View {
        @Bindable var batch = app.batch
        let model = app.uninstall
        let apps = batch.list(model.apps).filter(batch.listed)
        list(apps, batch, loaded: model.loaded)
            // Only with no rows: a refresh keeps the apps on screen and the Refresh button shows the work.
            .pageWaits(apps.isEmpty ? waiting(batch, loaded: model.loaded) : nil)
            .listPage(shown: !batch.ticked.isEmpty || !batch.justRemoved.isEmpty) { bar(app.uninstall, batch) }
            .page("", subtitle: "") {
                // The sort stands in the header before Refresh, as Finder's does.
                HStack(spacing: 0) {
                    Dropdown(
                        "Sort", selection: Bindable(batch).sort, of: UninstallBatch.Sort.allCases,
                        help: "Sort the list: now by \(batch.sort.title)", toolbarSymbol: "arrow.up.arrow.down", name: \.title)
                    RefreshButton(busy: !model.loaded || batch.working) {
                        await model.reload(); await batch.readDates(model.apps)
                    }
                }
                .modifier(HeaderGroup())
            }
            .task {
                await model.load()
                await batch.readDates(model.apps)
            }
            .toast(shown: checkingDetails, text: "Checking what can go")
            // The bar under the list says what moved, with its Undo: no toast saying it again.
            // A kept page coming back on screen reads when each app was last used again, as a new one would.
            .onPage { page, active in
                page
                    .onChange(of: active) { _, on in
                        if on {
                            Task { await batch.readDates(model.apps) }
                        } else {
                            wantsDetails = nil
                        }
                    }
                    .sheet(item: $question.onScreen(active)) { ConfirmSheet(question: $0) }
                    .alert(
                        "Could not uninstall",
                        isPresented: Binding(get: { active && failure != nil }, set: { if !$0 { clearFailure() } })
                    ) {
                        Button("OK") {}
                    } message: {
                        Text(failure ?? "")
                    }
            }
    }

    /// Details were asked for and the plan has not landed yet: the toast stands in for the popover until it does.
    private var checkingDetails: Bool {
        guard let wantsDetails else { return false }
        return app.batch.sessions[wantsDetails]?.plan == nil
    }

    private var failure: String? { stayed ?? app.uninstall.failure ?? app.batch.failure }
    private func clearFailure() {
        stayed = nil
        app.uninstall.failure = nil
        app.batch.failure = nil
    }

    private func list(_ apps: [InstalledApp], _ batch: UninstallBatch, loaded: Bool) -> some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                List {
                    Group {
                        if app.fullDiskAccess == false { Section { AccessNote() } }
                        Section {
                            if apps.isEmpty, waiting(batch, loaded: loaded) == nil {
                                Text(empty(batch))
                                    .foregroundStyle(Look.muted)
                            }
                            if loaded, !apps.isEmpty {
                                Text("Select the apps you no longer need, then click Uninstall.").foregroundStyle(Look.muted)
                                SectionHeader(
                                    title: "Installed apps", count: apps.count, bytes: apps.reduce(UInt64(0)) { $0 + $1.bytes })
                            }
                            ForEach(apps) { AppRow(installed: $0, wantsDetails: $wantsDetails).id($0.id) }
                        }
                    }
                    // No rules: rows and sections are told apart by space.
                    .noRules()
                }
                .table()
                // Command A ticks every app on screen that may be ticked.
                .onKeyPress("a", phases: .down) { press in
                    guard press.modifiers.contains(.command) else { return .ignored }
                    guard !batch.working else { return .handled }
                    for app in apps where !batch.isTicked(app) && batch.sessions[app.id]?.appRefusal?.reason != Refusal.notYours {
                        batch.toggle(app)
                    }
                    return .handled
                }
                .pageSearch(Bindable(batch).search, prompt: "Search Apps")
                // Centered when the page opens on an app. A click leaves the row under the pointer, and only scrolls when it is out of sight.
                .onChange(of: batch.expanded, initial: true) { old, id in
                    if let id { proxy.scrollTo(id, anchor: old == id ? .center : nil) }
                }
            }
        }
        .modifier(HeldQuestion(model: batch.expanded.flatMap { batch.sessions[$0] }))
    }

    private func waiting(_ batch: UninstallBatch, loaded: Bool) -> String? {
        if !loaded { return "Looking for apps" }
        return batch.waitsForDates ? "Reading when each app was last used" : nil
    }

    @ViewBuilder private func bar(_ model: UninstallModel, _ batch: UninstallBatch) -> some View {
        if batch.ticked.isEmpty {
            Text("Moved \(count(batch.justRemoved.count)) to the Trash (\(batch.removedBytes.bytesText)).").monospacedDigit()
            Spacer()
            QuietButton(title: "Undo", undoKey: true) {
                await batch.undoAll()
            }
            .disabled(batch.working)
        } else if batch.ready, !batch.working, !quitting, !batch.canPress(model.apps), !batch.stuck(model.apps).isEmpty {
            // Nothing ticked can go: why, and the way that works, in place of a button that does nothing.
            let stuck = batch.stuck(model.apps)
            VStack(alignment: .leading, spacing: 0) {
                Text(UninstallBatch.stuckTitle(stuck))
                    .font(Type.heading).foregroundStyle(Look.warmInk).lineLimit(1)
                Text(UninstallBatch.stuckDetail(stuck)).detail().lineLimit(2)
            }
            Spacer()
            PrimaryPillButton(title: "Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting(stuck.map { URL(fileURLWithPath: $0.app.path) })
            }
        } else {
            // What goes is worked out quietly: the count shows at once, the size joins it when known.
            Text(summary(batch, stuck: batch.stuck(model.apps)))
                .font(Type.heading).foregroundStyle(Look.warmInk).monospacedDigit().lineLimit(1)
            Spacer()
            if !batch.heldBack.isEmpty {
                Button("Include their data…") { question = batch.dataQuestion() }
                    .help("Settings and documents these apps saved. Not selected unless you add them.")
            }
            PrimaryPillButton(
                title: batch.working ? "Uninstalling" : batch.quitFirst(model.apps) ? "Quit and Uninstall" : "Uninstall",
                busy: batch.working || quitting || asking, trashKey: true
            ) {
                // The permission check before the question may take a moment: one press at a time.
                guard !asking else { return }
                asking = true
                defer { asking = false }
                // Pressed before the check is done: it finishes first, then the same question as always.
                for _ in 0..<600 where !batch.ready { try? await Task.sleep(for: .milliseconds(50)) }
                guard batch.canPress(model.apps) else { return }
                quitting = true
                await batch.quitTicked(model.apps)
                await batch.readDates(model.apps)
                quitting = false
                if !batch.going.isEmpty {
                    question = await batch.removeQuestion(model.apps, model: model)
                } else {
                    stayed = batch.stillOpen(model.apps)
                }
            }
            .disabled((batch.ready && !batch.canPress(model.apps)) || batch.working || quitting)
        }
    }

    private func count(_ n: Int) -> String { L10n.apps(n) }

    /// What the button takes, and which ticked apps stay. No size while an open app still has to quit: it is not known.
    private func summary(_ batch: UninstallBatch, stuck: [(app: InstalledApp, why: Refusal)]) -> String {
        var parts = [count(batch.ticked.count - stuck.count)]
        if batch.ready, batch.bytes > 0 { parts.append(batch.bytes.bytesText + batch.filesNote) }
        if let first = stuck.first { parts.append(stuck.count == 1 ? "\(first.app.name) stays" : "\(stuck.count) stay") }
        return parts.joined(separator: " · ")
    }

    private func empty(_ batch: UninstallBatch) -> String {
        if !batch.search.isEmpty { return "No app is called \u{201C}\(batch.search)\u{201D}." }
        return batch.show == .unused ? "Every app was used in the last \(batch.unusedAfter.phrase)." : "No apps found."
    }
}

/// Asked once for the open app, not once per row: a file that was left out, by name, before it is selected.
private struct HeldQuestion: ViewModifier {
    var model: UninstallModel?
    @Environment(\.pageActive) private var active

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { active && model?.pendingHeld != nil }, set: { if !$0 { model?.pendingHeld = nil } })) {
            // Not an alert: macOS gives an alert's first button to Return, and no question about a removal may have that.
            if let model, let held = model.pendingHeld {
                ConfirmSheet(
                    question: ListedQuestion(
                        title: "Include This Too?", message: "It was left out because it may belong to something else you keep.",
                        rows: [
                            .init(
                                path: held.path, note: held.reason.sentence,
                                size: held.sizeUnknown ? "size unknown" : held.bytes.bytesText)
                        ], button: "Include"
                    ) { model.confirmHeld() })
            }
        }
    }
}

private struct AppRow: View {
    var installed: InstalledApp
    /// The app whose details were asked for, held by the page so its toast can stand in for this row's popover
    /// while the plan is read.
    @Binding var wantsDetails: InstalledApp.ID?
    @Environment(AppModel.self) private var app
    @State private var hovering = false

    /// Why this row's tick does nothing now, in the model's own words; nil while it works.
    private func tickBlock(_ session: UninstallModel?) -> String? {
        if app.batch.working { return "Wait for the current uninstall to finish." }
        if let refusal = session?.appRefusal, refusal.reason == Refusal.notYours, !app.batch.isTicked(installed) {
            return refusal.words(for: installed.name).joined(separator: " ")
        }
        return nil
    }

    /// This row is the one whose details were asked for.
    private var wantsThis: Bool { wantsDetails == installed.id }

    var body: some View {
        let batch = app.batch
        let session = batch.sessions[installed.id]
        // Read in the body, so the row (and its popover) re-renders the moment the plan lands.
        let planReady = session?.plan != nil
        // Two lines: icon, the name over its quiet facts (version, size, activity, source), and the
        // tick at the right. A click on the app shows what goes with it; ticking rows is settled by the bottom bar.
        HStack(spacing: Space.item) {
            Button {
                batch.prepare(installed)
                wantsDetails = installed.id
            } label: {
                HStack(spacing: Space.item) {
                    icon
                    VStack(alignment: .leading, spacing: Space.line) {
                        Text(installed.name).font(Type.toolbar).foregroundStyle(Look.warmInk).lineLimit(1)
                        meta.font(Type.small).lineLimit(1).monospacedDigit()
                            .help(app.batch.use(installed).help)
                    }
                    Spacer(minLength: Space.pair)
                }
                .contentShape(Rectangle())
            }
            .bare()
            .help("What goes with \(installed.name)")
            .disabled(batch.working)
            Tick(state: batch.isTicked(installed) ? .on : .off, label: "Select \(installed.name) to uninstall") {
                batch.toggle(installed)
            }
            // Known to stay (another account's app): it can still be unticked, never ticked. A running app
            // can be ticked: the bottom bar quits it first.
            .disabled(tickBlock(session) != nil)
            .help(tickBlock(session) ?? "")
        }
        .contextMenu { FileActions(path: installed.path) }
        // The list adds its own few points above and below: together, a 61 pt row and 4 pt gap.
        .frame(minHeight: Look.appRowHeight - Space.item)
        .onHover { hovering = $0 }
        .background {
            // Hovered or ticked: a soft band, a row-inset wider than the words, inside the window's margin.
            RoundedRectangle(cornerRadius: Look.rowRadius, style: .continuous)
                .fill(hovering || batch.isTicked(installed) ? Look.warmHoverRow : .clear)
                .padding(.horizontal, -Space.pair)
        }
        // Inside the row, not just inside the list: the band above reaches a pair past the row on each
        // side and the list clips it there, so without this the tick sits flush with the band's edge.
        .padding(.horizontal, Space.pair)
        .padding(.vertical, Space.line)
        // Not presented while the plan is read: the page's toast says so instead, and this opens as it lands.
        .popover(
            isPresented: Binding(
                get: { wantsThis && planReady },
                set: { if !$0 { wantsDetails = nil } })
        ) { details(session) }
    }

    private var icon: some View {
        AppPicture(
            icon: AppIcons.face(path: installed.path, token: installed.cask, name: installed.name), size: FoldColumns.iconWidth)
    }

    /// The quiet line under the name: size, then when it was last used ("Active now" in green for a running app).
    /// Where it comes from and what kind of app it is stay out of the way.
    private var meta: Text {
        if app.uninstall.isTrashed(installed) { return Text("In the Trash").foregroundStyle(Look.muted) }
        var parts: [String] = []
        if installed.bytes > 0 { parts.append(installed.bytes.bytesText) }
        var line = Text(parts.joined(separator: " · ")).foregroundStyle(Look.muted)
        func add(_ next: Text) {
            line = parts.isEmpty ? next : Text("\(line)\(Text(" · ").foregroundStyle(Look.muted))\(next)"); parts.append("")
        }
        switch app.batch.use(installed) {
        case .now: add(Text("Active now").foregroundStyle(Look.good))
        case .on(let used, _):
            add(Text("Last used \(used.formatted(.relative(presentation: .named)))").foregroundStyle(Look.muted))
        case .never: break
        }
        return line
    }

    /// What goes with the app, one click away: the plan's list with its ticks, any refusal with its Quit, and one
    /// primary next step at the foot, so what to do here is never left to be guessed from the list alone.
    @ViewBuilder private func details(_ session: UninstallModel?) -> some View {
        VStack(alignment: .leading, spacing: Space.item) {
            Text(installed.name).font(Type.heading).foregroundStyle(Look.warmInk)
            if let session, let plan = session.plan {
                PopoverScroll {
                    AppPlan(
                        plan: plan, model: session, undone: session.undone[installed.id],
                        record: session.removed[installed.id], simple: true)
                }
                footer(session)
            }
        }
        .panel()
        .frame(width: Look.sheetWidth)
    }

    /// The one next step. While the app itself is refused it is the way past the refusal; once nothing stands in
    /// the way it ticks this app for the bottom bar, whose button and question still govern the removal.
    @ViewBuilder private func footer(_ session: UninstallModel) -> some View {
        let batch = app.batch
        if let refusal = session.appRefusal {
            if let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.path == installed.path }),
                refusal.quitMayLift
            {
                PrimaryPillButton(title: "Quit \(installed.name)") {
                    running.terminate()
                    for _ in 0..<50 where !running.isTerminated { try? await Task.sleep(for: .milliseconds(100)) }
                    await session.quitApp()
                }
                .help("Asks \(installed.name) to quit, as Quit in its menu does. It can still ask to save your work.")
            } else {
                PrimaryPillButton(title: "Show in Finder") { Finder.reveal(installed.path) }
            }
        } else if session.removal != nil {
            // Only once the remover has answered: until then a refusal may still be on its way, and this app may
            // not be ticked at all.
            PrimaryPillButton(title: batch.isTicked(installed) ? "Close" : "Select to Uninstall") {
                if !batch.isTicked(installed) { batch.toggle(installed) }
                wantsDetails = nil
            }
            .disabled(batch.working)
        }
    }
}

/// What would go with one app, in the popover its (i) opens: the list with ticks by the things that may stay,
/// refinable from the first look. Decision items start unticked, exactly as the remover planned them.
private struct AppPlan: View {
    var plan: UninstallPlan
    var model: UninstallModel
    var undone: UndoResult?
    var record: RemovalRecord?
    /// In the details popover: listed and picking from the first look, with no sentence or button of its own.
    var simple = false

    @Environment(AppModel.self) private var app
    @State private var listed = false
    @State private var choosing = false
    @State private var asking = false

    private var picking: Bool { choosing || simple }

    var body: some View {
        let refused = Set(model.removal?.refused.map(\.path) ?? [])
        // Read only when nothing can be chosen: everything it has. Else, not choosing, only what goes.
        let shown =
            !model.offers || picking
            ? plan.leftovers.filter(\.preselected)
            : goingLeftovers(refused)
        let maybe = plan.leftovers.filter { !$0.preselected }
        let kept = plan.leftovers.filter { !model.ticked.contains($0.id) }
        let stays = plan.leftovers.filter { model.ticked.contains($0.id) && refused.contains($0.path) }
        Group {
            if let refusal = model.appRefusal {
                note(lines: refusal.words(for: plan.app.name) + notes) {
                    // The popover's foot has this same button, always on screen.
                    if simple {
                        EmptyView()
                    } else if let running, refusal.quitMayLift {
                        Button("Quit \(plan.app.name)") { model.quit(running) }
                            .help("Asks \(plan.app.name) to quit, as Quit in its menu does. It can still ask to save your work.")
                    } else {
                        Button("Show in Finder") { Finder.reveal(plan.app.path) }
                    }
                }
            } else if !notes.isEmpty {
                note(lines: notes) {
                    if let running {
                        Button("Quit \(plan.app.name)") { model.quit(running) }
                            .help("Asks \(plan.app.name) to quit, as Quit in its menu does. It can still ask to save your work.")
                    } else {
                        Button("Show in Finder") { Finder.reveal(plan.app.path) }
                    }
                }
            }
            if let undone, !undone.failed.isEmpty { UnderRow { RefusalList(refusals: undone.failed) } }
            if let stuck = model.stranded[plan.app.id], !stuck.isEmpty {
                UnderRow {
                    VStack(alignment: .leading, spacing: Space.line) {
                        Text("These leftovers couldn’t be put back. They are still in the Trash:")
                        RefusalList(refusals: stuck)
                    }
                }
            } else if let record, record.moved.isEmpty, !record.refused.isEmpty, model.appRefusal == nil {
                UnderRow { RefusalList(refusals: record.refused) }
            }
            UnderRow { RevealButton(title: title(refused), open: $listed) }
            if listed || simple {
                if !model.isTrashed(plan.app) {
                    PlanRow(
                        choice: .none, title: "The app", place: place(plan.app.path), path: plan.app.path,
                        size: plan.app.bytes.bytesText)
                }
                ForEach(shown) { leftover($0) }
                if !model.offers || picking, !maybe.isEmpty {
                    if model.offers { head("These might not be \(plan.app.name)'s. They stay unless you select them.") }
                    ForEach(maybe) { leftover($0) }
                } else if model.offers && !picking, !kept.isEmpty {
                    head(
                        kept.count == 1
                            ? "1 more thing stays: it might not be \(plan.app.name)'s, or you kept it. Choose Items to look at it."
                            : "\(kept.count) more things stay: they might not be \(plan.app.name)'s, or you kept them. Choose Items to look at them."
                    )
                }
                if !plan.kept.isEmpty || (!picking && !stays.isEmpty) {
                    // What the app's package installed, and what the remover will not take: named with the reason, never a row to tick.
                    head("These stay")
                    if !picking { ForEach(stays) { leftover($0) } }
                    ForEach(plan.kept, id: \.path) { kept in
                        PlanRow(
                            choice: .none, title: UninstallWords.kind(of: kept.path), place: place(kept.path), path: kept.path,
                            note: kept.reason)
                    }
                }
            }
        }
    }

    /// The leftovers that go: ticked, and not refused by the remover. Known while the remover is still answering.
    private func goingLeftovers(_ refused: Set<String>) -> [Leftover] {
        // Once the remover has answered, exactly what it will move.
        if let moving = model.removal.map({ Set($0.items.map(\.path)) }) { return plan.leftovers.filter { moving.contains($0.path) } }
        return plan.leftovers.filter { model.ticked.contains($0.id) && !refused.contains($0.path) }
    }

    /// A list that is all going says so; one that only shows what the app has does not promise anything.
    private func title(_ refused: Set<String>) -> String {
        let app = model.isTrashed(plan.app) ? 0 : 1
        guard model.offers else { return "What it has (\(app + plan.leftovers.count))" }
        return "What gets removed (\(app + goingLeftovers(refused).count))"
    }

    /// The app while it runs: it asks to be quit before it goes.
    private var running: NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first { $0.bundleURL?.path == plan.app.path }
    }

    /// Without Full Disk Access every app would repeat the same line: the page says it once, on top.
    private var notes: [String] {
        UninstallModel.notes(plan.notes, fullDiskAccess: app.fullDiskAccess)
    }

    /// The caution lines with what to do about them under the lines, never squeezed in at the trailing edge.
    @ViewBuilder private func note<Action: View>(lines: [String], @ViewBuilder action: () -> Action) -> some View {
        UnderRow {
            VStack(alignment: .leading, spacing: Space.pair) {
                VStack(alignment: .leading, spacing: Space.line) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                        if i == 0 { Text(line) } else { Text(line).detail() }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                action().rowActions()
            }
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Look.warn).accessibilityLabel("Caution")
        }
    }

    private func head(_ text: String) -> some View { UnderRow { Text(text).detail() } }

    private func place(_ path: String) -> String {
        "\((path as NSString).lastPathComponent) in \(Paths.tilde((path as NSString).deletingLastPathComponent))"
    }

    private func kind(_ path: String, in plan: UninstallPlan) -> String {
        plan.leftovers.first { $0.path == path }.map(UninstallWords.kind(of:)) ?? UninstallWords.kind(of: path)
    }

    private func leftover(_ l: Leftover) -> some View {
        let on = model.ticked.contains(l.id)
        let refusal = on && model.offers ? model.removal?.refused.first { $0.path == l.path }?.reason : nil
        return PlanRow(
            choice: picking && model.offers ? .pick(on: on) { model.set(l, ticked: !on) } : .none,
            title: UninstallWords.kind(of: l), place: place(l.path), path: l.path,
            note: refusal.map { "Left alone: \($0)" } ?? (l.preselected || !picking ? "" : l.reason.sentence),
            size: l.sizeUnknown ? "size unknown" : l.bytes.bytesText, help: "\(l.confidence.title): \(l.reason)")
    }
}

private struct PlanRow: View {
    /// `none`: no tick. The app never has one: it is what the button names.
    enum Choice { case pick(on: Bool, flip: () -> Void), none }
    var choice: Choice
    var title: String
    var place: String
    var path: String
    var note = ""
    var size = ""
    var help = ""

    var body: some View {
        NestedFile(name: title, place: place, note: note, size: size, path: path) {
            switch choice {
            case .pick(let on, let flip): Tick(state: on ? .on : .off, label: "\(title), \(path)", action: flip)
            case .none: Color.clear
            }
        }
        .help(help.isEmpty ? path : help)
    }
}

extension UninstallBatch {
    static func stuckTitle(_ stuck: [(app: InstalledApp, why: Refusal)]) -> String {
        if stuck.count == 1, stuck[0].why.reason == Refusal.itself { return "LightMac can’t uninstall itself" }
        return "LightMac can’t uninstall \(stuck.count == 1 ? stuck[0].app.name : "these \(L10n.apps(stuck.count))")"
    }

    /// The way that works for apps macOS installed for the whole Mac; for anything else, the reason.
    static func stuckDetail(_ stuck: [(app: InstalledApp, why: Refusal)]) -> String {
        if stuck.allSatisfy({ $0.why.reason == Refusal.notYours }) {
            return "Drag \(stuck.count == 1 ? "it" : "them") to the Trash in Finder, which can ask for your password."
        }
        if stuck.count == 1, stuck[0].why.reason == Refusal.itself { return "Quit LightMac and drag it to the Trash in Finder." }
        return stuck.count == 1 ? stuck[0].why.reason.sentence : "Click an app to see why it stays."
    }
}

extension Refusal {
    /// The reason for LightMac's own bundle.
    static let itself = "it is this app"
    /// The reason for what the user protected in Settings.
    static let hidden = "hidden in Settings, so LightMac leaves it alone"

    /// Quitting the app may change the answer. The remover checks these before it looks at open files, so an app
    /// refused for one of them stays whether or not it is open: it is never quit for nothing.
    var quitMayLift: Bool {
        ![
            Self.notYours, Self.itself, "locked or protected by macOS", "on another disk", "a symbolic link", "no longer there",
            "not a file or folder",
        ].contains(reason)
    }

    func words(for app: String) -> [String] {
        if reason == Self.itself { return ["LightMac can’t uninstall itself. Quit it and drag it to the Trash in Finder."] }
        // The remover moves only what the user owns. Finder can ask for a password; we never do.
        guard reason == Refusal.notYours else { return ["LightMac can’t uninstall \(app): \(reason)."] }
        return [
            "LightMac can’t uninstall \(app). It belongs to another account, like apps from the App Store.",
            "Drag it to the Trash in Finder, which can ask for your password.",
        ]
    }
}
