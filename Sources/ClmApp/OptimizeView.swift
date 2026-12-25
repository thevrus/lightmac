import SwiftUI

/// Optimize: on its neutral warm-grey page a centred symbol,
/// one bold headline, one dotted progress line ("Repair the Finder sidebar and recent lists · 3 / 4"),
/// and one quiet card holding the tasks. One button runs the tasks and Undo puts back what moved. While it runs,
/// only the hero and the tasks' names show. Fix a Problem is one level down (`OptimizeFixesView`).
struct OptimizeView: View {
    /// Said by a setting row when its change did not take.
    static let didNotWorkNote = "That did not work. The setting is as shown."

    @Environment(AppModel.self) private var app

    var body: some View {
        let model = app.optimize
        // The headline sits at one height in every phase, about a third down the window, so nothing jumps
        // while the run goes: the tasks grow downwards under it.
        GeometryReader { window in
            ScrollView {
                VStack(alignment: .center, spacing: Space.section) {
                    head(model)
                    // Done, the tasks are the screen's one group, centred under the headline.
                    if model.phase != .idle || model.isRunning {
                        quietCard {
                            if model.isRunning {
                                ForEach(OptimizeModel.Job.allCases) { RunningJobLine(job: $0, step: model.steps[$0]) }
                            } else {
                                ForEach(OptimizeModel.Job.allCases) { JobLine(job: $0, step: model.steps[$0]) }
                            }
                        }
                    }
                    // Idle, the screen is the hero and its one button; the fixes are one level down.
                    if !model.isRunning, model.phase == .idle {
                        VStack(alignment: .center, spacing: Space.line) {
                            Button("Fix a problem…") { app.open(.fixes) }.bare().foregroundStyle(Look.optimizeMuted)
                            Text("For a website that will not load, search that cannot find a file, or a frozen Dock or Finder.")
                                .font(Type.small).foregroundStyle(Look.optimizeMuted).multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true).heroLine()
                        }
                    }
                }
                .heroPage(centred: true)
                .frame(minHeight: window.size.height)
            }
            .topFade(margin: 0)
        }
        .rowActions()
        .page("Tidy Up")
    }

    /// A quiet group: rows spaced on the page, no card, no edge, no separators. The rows' own width,
    /// centred under the headline, so the block's middle is the headline's middle.
    private func quietCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.pair) { content() }
            .fixedSize(horizontal: true, vertical: false)
            .frame(maxWidth: .infinity)
    }

    /// The hero on the neutral page: a symbol, one rounded headline, one dotted
    /// quiet line, and the one button under them. While it runs there is no button at all: the dotted progress
    /// line and the working task's mark say it is going.
    @ViewBuilder private func head(_ model: OptimizeModel) -> some View {
        VStack(alignment: .center, spacing: Space.item) {
            // In every phase, so the headline does not move; a check once the run is done.
            Image(systemName: model.phase == .done ? "checkmark.circle" : "wand.and.sparkles")
                .font(Type.hero).foregroundStyle(Look.optimizeMuted).accessibilityHidden(true)
            switch model.phase {
            case .idle:
                heroTitle("Clear what apps and Mail leave behind")
                PrimaryButton(title: "Tidy Up") { await model.run() }
            case .running:
                heroTitle("Running maintenance")
                if !model.progressLine.isEmpty {
                    HStack(spacing: Space.pair) {
                        Image(systemName: "circle.fill").font(Type.mark).foregroundStyle(Look.optimizeMuted)
                            .accessibilityHidden(true)
                        Text(model.progressLine).font(Type.small).monospacedDigit().foregroundStyle(Look.optimizeMuted)
                    }
                    .accessibilityElement(children: .combine)
                }
            case .done:
                heroTitle("Maintenance complete")
                Text(model.resultLine).font(Type.small).monospacedDigit().foregroundStyle(Look.optimizeMuted)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).heroLine()
                if model.undoing {
                    QuietButton(title: "Putting back", busy: true) {}
                } else if model.canUndo {
                    QuietButton(title: "Undo", undoKey: true) { await model.undo() }
                } else {
                    PrimaryButton(title: "Run again") { await model.run() }
                }
            }
            if let failure = model.failure { Caution(failure) }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.group)
    }

    /// The hero's one big line, SF bold in the page's ink.
    private func heroTitle(_ text: String) -> some View {
        Text(text).font(Type.hero).foregroundStyle(Look.warmInk)
            .lineLimit(1).minimumScaleFactor(0.6).multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Optimize's Fix a Problem, one level under its hero: each fix runs only when clicked, and what deleted apps left behind.
struct OptimizeFixesView: View {
    @Environment(AppModel.self) private var app
    @State private var showsLeftOut = false
    @State private var showsSnapshots = false
    @State private var question: ListedQuestion?

    var body: some View {
        let model = app.optimize
        ScrollView {
            VStack(alignment: .leading, spacing: Space.section) {
                group {
                    SectionHeader(title: "Fix a problem")
                    // What fixes a real problem first, then the small restarts and the one setting.
                    ForEach([OptimizeModel.Fix.dns, .spotlight]) { FixLine(fix: $0, model: model) }
                    MailIndexLine()
                    snapshots(model)
                    ForEach(model.failedBackups) { backup in
                        VStack(alignment: .leading, spacing: Space.line) {
                            Text(backup.line).foregroundStyle(Look.warmInk)
                            Text(FailedBackup.note).font(Type.small).foregroundStyle(Look.optimizeMuted)
                        }
                        .help(backup.path)
                    }
                    ForEach([OptimizeModel.Fix.dock, .finder, .previews]) { FixLine(fix: $0, model: model) }
                }
                // Terminal-level settings: only on a Mac that already has developer tools.
                if app.showsDeveloper {
                    group {
                        SectionHeader(title: "For developers")
                        NetworkStoresLine(model: model)
                        TouchIDLine(model: model)
                    }
                }
                group {
                    Button {
                        app.go(.startup)
                    } label: {
                        HStack(alignment: .top, spacing: Space.item) {
                            VStack(alignment: .leading, spacing: Space.line) {
                                Text("Left behind by deleted apps").foregroundStyle(Look.warmInk)
                                Text("Startup items whose app is gone are on the Startup page.")
                                    .font(Type.small).foregroundStyle(Look.optimizeMuted)
                            }
                            Spacer(minLength: Space.item)
                            Mark("chevron.right")
                        }
                    }
                    .bare()
                    Fold(isOpen: $showsLeftOut) {
                        ForEach(OptimizeModel.leftOut, id: \.task) { item in
                            UnderRow {
                                VStack(alignment: .leading, spacing: Space.line) {
                                    Text(item.task).foregroundStyle(Look.warmInk)
                                    Text(item.why).font(Type.small).foregroundStyle(Look.optimizeMuted)
                                }
                            }
                        }
                    } label: {
                        Text("What LightMac leaves out, and why").foregroundStyle(Look.warmInk)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .listPage()
        }
        .topFade()
        .rowActions()
        .page("Fix a problem")
        .sheet(item: $question) { ConfirmSheet(question: $0) }
        .task { await model.readFailedBackups() }
    }

    /// A quiet group: rows spaced on the page, no card, no edge, no separators.
    private func group<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.item) { content() }.frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Local Time Machine backups older than a day, each deleted on its own after a question.
    private func snapshots(_ model: OptimizeModel) -> some View {
        Fold(isOpen: $showsSnapshots) {
            if !model.snapshotsRead {
                UnderRow {
                    HStack(spacing: Space.pair) {
                        Spinner()
                        Text("Reading the local backups").foregroundStyle(Look.optimizeMuted)
                    }
                    .accessibilityElement(children: .combine)
                }
            } else if let dates = model.snapshots {
                if dates.isEmpty {
                    UnderRow { Text("No local backup is older than a day.").font(Type.small).foregroundStyle(Look.optimizeMuted) }
                }
                ForEach(dates, id: \.self) { date in
                    UnderRow {
                        HStack(spacing: Space.item) {
                            Text(OptimizeModel.snapshotTitle(date)).foregroundStyle(Look.warmInk)
                            Spacer(minLength: Space.item)
                            switch model.deleting[date] {
                            case .running: Spinner("Deleting")
                            case .failed: Text("That did not work").foregroundStyle(Look.warmInk)
                            case .cancelled: Text("Not deleted").foregroundStyle(Look.optimizeMuted)
                            default: EmptyView()
                            }
                            Button("Delete…", role: .destructive) { question = ask(date, model) }
                                .disabled(model.deleting[date] == .running)
                        }
                    }
                }
            } else {
                UnderRow { Text("The local backups could not be read.").font(Type.small).foregroundStyle(Look.optimizeMuted) }
            }
        } label: {
            VStack(alignment: .leading, spacing: Space.line) {
                Text("Delete old local Time Machine backups").foregroundStyle(Look.warmInk)
                Text("The disk is full and local backups hold the space.")
                    .font(Type.small).foregroundStyle(Look.optimizeMuted)
            }
            // The chevron stands at the far edge, under the other rows' buttons.
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: showsSnapshots) { if showsSnapshots, !model.snapshotsRead { await model.readSnapshots() } }
    }

    private func ask(_ date: String, _ model: OptimizeModel) -> ListedQuestion {
        ListedQuestion(
            title: "Delete the \(OptimizeModel.snapshotTitle(date).lowercased())?",
            message: "This cannot be undone. macOS also removes these by itself when space runs low. "
                + "Your Time Machine disk keeps its own backups. macOS asks for your password.",
            rows: [], button: "Delete Backup"
        ) { Task { await model.delete(snapshot: date) } }
    }
}

/// One task while the run goes: its mark and its name, nothing else. How it went is said once it is done.
private struct RunningJobLine: View {
    var job: OptimizeModel.Job
    var step: OptimizeModel.Step?

    var body: some View {
        let state = step?.state ?? .waiting
        HStack(spacing: Space.item) {
            StepMark(step: StepMark.Step(state))
            Text(job.title)
                .foregroundStyle(state == .working || state == .failed ? Look.warmInk : Look.optimizeMuted)
        }
        .padding(.vertical, Space.line)
        .accessibilityElement(children: .combine)
    }
}

/// One task of the button at rest and done: its name in the page's ink, how it went in the quiet words under it.
private struct JobLine: View {
    var job: OptimizeModel.Job
    var step: OptimizeModel.Step?

    var body: some View {
        HStack(alignment: .top, spacing: Space.item) {
            StepMark(step: StepMark.Step(step?.state ?? .waiting))
            VStack(alignment: .leading, spacing: Space.line) {
                Text(job.title).foregroundStyle(Look.warmInk)
                Text(step?.line ?? job.what).font(Type.small).foregroundStyle(Look.optimizeMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, Space.line)
        .accessibilityElement(children: .combine)
    }
}

extension StepMark.Step {
    fileprivate init(_ state: OptimizeModel.State) {
        switch state {
        case .waiting: self = .waiting
        case .working: self = .working
        case .done: self = .done
        case .skipped: self = .skipped
        case .failed: self = .failed
        }
    }
}

private struct FixLine: View {
    var fix: OptimizeModel.Fix
    var model: OptimizeModel
    @State private var asking = false

    var body: some View {
        HStack(alignment: .top, spacing: Space.item) {
            VStack(alignment: .leading, spacing: Space.line) {
                Text(fix.title).foregroundStyle(Look.warmInk)
                Text(fix.symptom).font(Type.small).foregroundStyle(Look.optimizeMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Space.item)
            HStack(spacing: Space.pair) {
                switch model.fixes[fix] {
                case .done: Text(fix.doneLine).foregroundStyle(Look.warmInk).settles()
                case .cancelled: Text("Not done").foregroundStyle(Look.optimizeMuted).settles()
                case .failed: Text("That did not work").foregroundStyle(Look.warmInk).settles()
                case .running: Spinner()
                case nil: EmptyView()
                }
                Button(fix.button) {
                    // Finder may be in the middle of a copy, and Spotlight is down for hours; the rest interrupt nothing.
                    if fix == .finder || fix == .spotlight { asking = true } else { Task { await model.run(fix) } }
                }
                .disabled(model.fixes[fix] == .running)
            }
        }
        .confirmationDialog(fix == .finder ? "Restart Finder?" : "Rebuild the Spotlight index?", isPresented: $asking) {
            Button(fix == .finder ? "Restart Finder" : "Rebuild") { Task { await model.run(fix) } }
        } message: {
            Text(
                fix == .finder
                    ? "A copy or move Finder is making now will stop."
                    : "Search finds less until it is done, and the Mac is slower for a few hours. macOS asks for your password.")
        }
    }
}

/// A name with its quiet line under it, in ink and muted words: the label half of several rows below.
/// Beside a switch, the switch carries the name, so the name here stays out of VoiceOver's way.
private struct WarmLabel: View {
    var title: String
    var note: String
    var hidesTitle = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.line) {
            Text(title).foregroundStyle(Look.warmInk).accessibilityHidden(hidesTitle)
            Text(note).font(Type.small).foregroundStyle(Look.optimizeMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Apple's own setting, as a switch, so macOS's default can come back.
private struct NetworkStoresLine: View {
    var model: OptimizeModel

    var body: some View {
        HStack(alignment: .top, spacing: Space.item) {
            WarmLabel(
                title: "No .DS_Store files on network disks",
                note:
                    model.networkStoresFailed
                    ? OptimizeView.didNotWorkNote
                    : "Others see .DS_Store files on a shared drive. Applies after you log out and back in.",
                hidesTitle: true)
            Spacer(minLength: Space.item)
            Toggle(
                "No .DS_Store files on network disks",
                isOn: Binding(
                    get: { model.networkStoresOff ?? false },
                    set: { off in Task { await model.setNetworkStores(off: off) } })
            )
            .labelsHidden()
            .disabled(model.networkStoresOff == nil)
        }
        .task { await model.readNetworkStores() }
    }
}

/// Touch ID for `sudo` in Terminal. Hidden on a Mac without a sensor; shown but fixed when another tool set it up.
private struct TouchIDLine: View {
    var model: OptimizeModel

    var body: some View {
        Group {
            switch model.touchID {
            case .off, .on:
                HStack(alignment: .top, spacing: Space.item) {
                    WarmLabel(title: "Touch ID for sudo in Terminal", note: note, hidesTitle: true)
                    Spacer(minLength: Space.item)
                    Toggle(
                        "Touch ID for sudo in Terminal",
                        isOn: Binding(
                            get: { model.touchID == .on },
                            set: { on in Task { await model.setTouchID(on: on) } })
                    )
                    .labelsHidden()
                }
            case .onElsewhere:
                HStack(alignment: .top, spacing: Space.item) {
                    WarmLabel(
                        title: "Touch ID for sudo in Terminal",
                        note: "Turned on by another tool.")
                    Spacer(minLength: Space.item)
                    Text("On").foregroundStyle(Look.optimizeMuted)
                }
            case .unavailable, nil:
                EmptyView()
            }
        }
        .task { await model.readTouchID() }
    }

    private var note: String {
        switch model.touchIDOutcome {
        case .failed: OptimizeView.didNotWorkNote
        case .cancelled, .done, nil:
            "Use your fingerprint instead of typing your password. Kept through macOS updates. Asks for your password once."
        }
    }
}

/// Mail keeps its search index inside its own folder, which LightMac never touches. Mail rebuilds it itself.
private struct MailIndexLine: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        Button {
            app.openURL(URL(fileURLWithPath: "/System/Applications/Mail.app"))
        } label: {
            HStack(alignment: .top, spacing: Space.item) {
                WarmLabel(
                    title: "Rebuild Mail’s search index",
                    note: "Search misses mail you can see. In Mail, select the mailbox, then choose Mailbox > Rebuild.")
                Spacer(minLength: Space.item)
                Mark("arrow.up.right")
            }
        }
        .bare()
    }
}
