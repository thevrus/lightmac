import CleanKit
import SwiftUI

/// Ask: a chat about this Mac. Answers suggest; only the person ticks and moves anything.
struct AskView: View {
    @Environment(AppModel.self) private var app
    @FocusState private var typing: Bool
    /// A removal from an answer that just landed, confirmed at the foot of the conversation with its Undo.
    @State private var success: SuccessNotice?

    var body: some View {
        @Bindable var model = app.ask
        @Bindable var removal = app.ask.removal
        @Bindable var apps = app.ask.apps
        ChatPage(
            id: model.turns.last?.id ?? 0, length: model.turns.last.map { $0.shown.count + ($0.isDone ? 1 : 0) } ?? 0,
            toast: removal.busyLine, success: $success
        ) {
            ForEach(model.turns) { turn in
                TurnView(
                    turn: turn, removal: model.removal, apps: model.apps, show: { model.showInClean(turn) },
                    openNext: { model.openNext(turn) },
                    openHistory: app.showHistory, again: { Task { await model.again(turn) } }, status: model.status(turn),
                    canAskAgain: !model.asking)
            }
        } welcome: {
            if model.turns.isEmpty { starters }
        } composer: {
            Composer(
                prompt: "Ask about your Mac", text: $model.draft, focus: $typing, stops: model.isBusy,
                canSend: model.canAsk, send: { Task { await model.askDraft() } }, stop: model.stop
            ) {
                if !model.turns.isEmpty {
                    Button("New chat", systemImage: "square.and.pencil") {
                        model.clear()
                        typing = true
                    }
                    .keyboardShortcut("n", modifiers: .command)
                    .help("New chat")
                    .disabled(!model.canClear)
                }
            }
            .commands(model.menu, chosen: model.chosen, choose: model.choose, run: run, close: model.closeMenu)
            if model.cleared != nil {
                HStack(spacing: Space.pair) {
                    Text("Chat cleared.")
                    Button("Undo", action: model.undoClear).linked()
                }
                .detail()
            } else {
                Text(AskModel.promise).detail()
            }
        }
        .heroPage()
        .page(L10n.t("Ask AI"))
        .onAppear { typing = true }
        .task {
            await model.removal.refresh()
            await model.apps.refresh()
        }
        // The Trash may have been emptied in Finder meanwhile.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task {
                await model.removal.refresh()
                await model.apps.refresh()
            }
        }
        // The confirmation lands with the result, never with the press: a press changes no bytes.
        .onChange(of: removal.removals.last?.id) { old, id in
            guard let id, id != old, let removed = removal.removals.last, !removed.record.moved.isEmpty else { return }
            let undo: (@MainActor () -> Void)? =
                removal.canUndo(removed) ? { @MainActor in Task { await removal.undo(removed) } } : nil
            success = SuccessNotice(text: AskRemoval.line(removed), undo: undo)
        }
        .sheet(item: $removal.question) { ConfirmSheet(question: $0) }
        .failureAlert($removal.failure)
        .sheet(item: $apps.question) { ConfirmSheet(question: $0) }
        .failureAlert($apps.failure)
    }

    private var starters: some View {
        VStack(spacing: Space.section) {
            Image(systemName: "bubble.left.and.bubble.right").font(Type.hero).foregroundStyle(Look.muted)
                .accessibilityHidden(true)
            HeroTitle("Ask about your Mac")
            // Side by side, as many to a line as fit, each line centred under the title.
            MentionedAppsLayout(spacing: Space.pair, centred: true) {
                ForEach(chips, id: \.question) { chip in
                    Starter(text: chip.text) { ask(chip.question) }
                }
            }
            .frame(maxWidth: Look.starterRow)
            .task {
                await app.statusTiles.load()
                await app.mac.load()
            }
        }
    }

    /// Four questions picked from what is true of this Mac now, each with its own number. Only what the app already
    /// holds: no scan or disk read starts from here.
    private var chips: [AskStarter] {
        let days = app.mac.snapshot?.identity.uptime.map { Int($0 / 86_400) }
        return AskStarters.pick(
            AskState(
                safeBytes: app.keep.reclaimable ?? app.clean.previousBytes, freeBytes: app.clean.disk?.free,
                totalBytes: app.clean.disk?.total, unusedApps: app.statusTiles.unused?.count, uptimeDays: days))
    }

    private func run(_ command: SlashCommand) {
        typing = true
        Task { await app.ask.run(command) }
    }

    private func ask(_ question: String) { Task { await app.ask.ask(question) } }
}

private struct TurnView: View {
    var turn: AskModel.Turn
    var removal: AskRemoval
    var apps: AskApps
    var show: () -> Void
    var openNext: () -> Void
    var openHistory: () -> Void
    var again: () -> Void
    var status: String
    var canAskAgain: Bool
    /// The groups nothing can be done with, opened by a click: closed, each is one quiet line.
    @State private var opened: Set<AskVerdict> = []

    var body: some View {
        Bubble(turn.question)
        answer
    }

    private var answer: some View {
        VStack(alignment: .leading, spacing: Space.group) {
            if let text = turn.text {
                WrittenText(shown: turn.shown, whole: text, writing: turn.isWriting, apps: turn.apps).fades()
                // Still being written: the words alone do not say so when they pause.
                if turn.isWriting { Spinner() }
                if turn.isDone {
                    let named = AnswerText.rowNames(text)
                    let more = turn.apps.filter { !named.contains($0.name) }
                    // An answer with a list of apps shows their pictures there.
                    if !more.isEmpty, apps.listings[turn.id] == nil { MentionedApps(apps: more).fades() }
                    VStack(alignment: .leading, spacing: Space.group) { details }.fades()
                }
            } else if turn.stopped {
                Text("Stopped.").foregroundStyle(Look.muted)
                actions
            } else {
                Thinking(status).settles()
            }
        }
        // The first words take the place of Thinking quickly, so they are not held back.
        .moves(with: turn.text == nil, Motion.quick)
        .moves(with: turn.isDone)
    }

    @ViewBuilder private var details: some View {
        if let listing = apps.listings[turn.id] {
            AskAppsList(listing: listing, apps: apps, isHeld: removal.isHeld || apps.isHeld)
        }
        ForEach(turn.groups) { group in
            let safe = group.verdict == .safe
            // What is in use or yours has nothing to do: one quiet line with its count and size, the rows on a click.
            let folds = group.verdict == .inUse || group.verdict == .keep
            let open = !folds || opened.contains(group.verdict)
            VStack(alignment: .leading, spacing: Space.item) {
                SectionHeader(
                    title: group.title, count: folds ? group.rows.count : nil,
                    bytes: folds ? group.rows.reduce(0) { $0 + $1.item.bytes } : nil
                ) {
                    // Only the safe list: what needs a decision is ticked one at a time.
                    if safe, !removal.selectable(in: turn).isEmpty {
                        SelectAllButton(allSelected: removal.allSelected(in: turn)) { removal.selectAll(in: turn) }
                            .disabled(removal.isHeld)
                    }
                    if folds {
                        Button(open ? "Hide" : "Show") {
                            if open { opened.remove(group.verdict) } else { opened.insert(group.verdict) }
                        }
                        .inlineLink()
                        .accessibilityLabel(open ? "Hide \(group.title)" : "Show \(group.title)")
                    }
                }
                if open { ForEach(group.rows) { ItemRow(row: $0, turn: turn, removal: removal) } }
            }
            .rows()
            .moves(with: open, Motion.quick)
        }
        if turn.canShowInClean {
            // One button, with the size it moves; the same list in Clean is a quiet link beside it.
            HStack(spacing: Space.pair) {
                progress
                Spacer(minLength: Space.item)
                Button("Show in Clean", action: show)
                    .help("Opens Clean with these items listed.")
                    .inlineLink()
                if turn.items.contains(where: removal.canPick) {
                    let chosen = removal.chosen(in: turn)
                    // Busy is the button's own work: it stays white and turns, never greys as if off. Only
                    // nothing ticked, or another page at work, leaves it looking off.
                    RemoveButton(
                        title: chosen.isEmpty ? "Clean" : "Clean \(chosen.reduce(UInt64(0)) { $0 + $1.bytes }.bytesText)",
                        busy: removal.isWorking(in: turn)
                    ) {
                        move(chosen)
                    }
                    .disabled(removal.isBusy || chosen.isEmpty)
                    .help("Checks the selected items again, then asks before anything moves.")
                }
            }
        }
        ForEach(removal.removals(in: turn)) { removed in
            HStack(spacing: Space.pair) {
                Text(AskRemoval.line(removed))
                if removal.canUndo(removed) {
                    Button("Undo") { Task { await removal.undo(removed) } }.disabled(removal.isBusy)
                }
                if !removed.record.refused.isEmpty {
                    Button("\(itemCount(removed.record.refused.count)) stayed…") { removal.showStayed(removed) }.disabled(removal.isHeld)
                }
            }
            .rowActions()
            .settles()
        }
        if removal.interrupted.contains(turn.id) {
            HStack(spacing: Space.pair) {
                Text("Stopped partway. Some items may have moved.")
                Button("Open History", action: openHistory).help("See History for what moved.").rowActions()
            }
        }
        if let next = turn.next, next != .clean { NextButton(step: next, action: openNext) }
        if let facts = turn.facts {
            Reveal("What this is based on") {
                Text(facts).code().foregroundStyle(Look.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(Type.small)
        }
        if let note = turn.note {
            Text(note).detail()
        }
        actions
    }

    @ViewBuilder private var progress: some View {
        switch removal.work {
        case .checking(turn.id): Waiting(removal.busyLine ?? "Checking")
        case .moving(turn.id): Waiting(removal.busyLine ?? "Moving to the Trash")
        case .undoing(turn.id): Waiting("Putting back")
        // What is ticked is on the button: no second count beside it.
        default: EmptyView()
        }
    }

    private func move(_ items: [AskItem]) { Task { await removal.ask(items, in: turn) } }

    private var actions: some View {
        HStack(spacing: Space.item) {
            if let text = turn.text {
                Button("Copy", systemImage: "doc.on.doc") { Pasteboard.copy(text) }.help("Copy the answer")
            }
            Button("Ask again", systemImage: "arrow.clockwise", action: again).help("Ask the same question again").disabled(!canAskAgain)
        }
        .quietAction()
    }
}

/// The apps an answer names in its words, by their own bare pictures: no tile behind them, nothing to press,
/// the path in the help. Quiet, because the words above already said it all.
private struct MentionedApps: View {
    var apps: [AskModel.MentionedApp]

    var body: some View {
        MentionedAppsLayout(spacing: Space.item) {
            ForEach(apps) { app in
                HStack(spacing: Space.pair) {
                    AppPicture(icon: AppIcons.face(path: app.path, token: app.token, name: app.name), size: 24)
                    Text(app.name).detail().lineLimit(1)
                }
                .help(app.path)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(app.name)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One line of mentioned apps after another, as many to a line as the column holds.
private struct MentionedAppsLayout: Layout {
    var spacing: CGFloat
    var centred = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let rows = arranged(subviews, maxWidth: maxWidth)
        let height =
            rows.map { $0.map(\.size.height).max() ?? 0 }.reduce(0, +)
            + spacing * CGFloat(max(0, rows.count - 1))
        let width = rows.map { $0.map(\.size.width).reduce(0, +) + spacing * CGFloat(max(0, $0.count - 1)) }.max() ?? 0
        return CGSize(width: maxWidth.isFinite ? min(width, maxWidth) : width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        var y = bounds.minY
        for row in arranged(subviews, maxWidth: bounds.width) {
            let rowHeight = row.map(\.size.height).max() ?? 0
            let rowWidth = row.map(\.size.width).reduce(0, +) + spacing * CGFloat(max(0, row.count - 1))
            var x = centred ? bounds.minX + max(0, bounds.width - rowWidth) / 2 : bounds.minX
            for entry in row {
                subviews[entry.index].place(
                    at: CGPoint(x: x, y: y + (rowHeight - entry.size.height) / 2), proposal: ProposedViewSize(entry.size))
                x += entry.size.width + spacing
            }
            y += rowHeight + spacing
        }
    }

    private func arranged(_ subviews: Subviews, maxWidth: CGFloat) -> [[(index: Int, size: CGSize)]] {
        var rows: [[(index: Int, size: CGSize)]] = []
        var current: [(index: Int, size: CGSize)] = []
        var width: CGFloat = 0
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if current.isEmpty {
                current.append((index, size))
                width = size.width
            } else if width + spacing + size.width <= maxWidth {
                current.append((index, size))
                width += spacing + size.width
            } else {
                rows.append(current)
                current = [(index, size)]
                width = size.width
            }
        }
        if !current.isEmpty { rows.append(current) }
        return rows
    }
}

private struct NextButton: View {
    var step: AskNextStep
    var action: () -> Void

    var body: some View {
        if let words = AskModel.button(step) { Button(words.title, action: action).help(words.help).ghostCapsule().compactButtons() }
    }
}

/// One item of an answer. What the person may move has a tick; the rest says why it has none. The buttons under the
/// list move what is ticked.
private struct ItemRow: View {
    var row: AskModel.Row
    var turn: AskModel.Turn
    var removal: AskRemoval

    var body: some View {
        let item = row.item
        HStack(spacing: Space.pair) {
            // Every row keeps the checkbox column, with or without a checkbox, so icons and names stay on one grid.
            Group {
                if removal.stays(item) == nil, !moved {
                    Tick(state: removal.isTicked(item.path, in: turn) ? .on : .off, label: "Select \(row.name), \(row.size)") {
                        removal.tick(item, in: turn)
                    }
                    .disabled(removal.isHeld)
                } else {
                    Color.clear.accessibilityHidden(true)
                }
            }
            .frame(width: FoldColumns.tickWidth)
            FileRow(name: row.name, note: note, size: row.size, path: item.path)
                .accessibilityElement(children: .combine)
        }
    }

    private var moved: Bool { removal.isMoved(row.item.path) }

    private var note: String {
        if moved { return "In the Trash" }
        // The group's header already says why a whole verdict stays ("In use, stays for now"): a row says only its own.
        guard let why = removal.stays(row.item), why != AskRemoval.reason(row.item.verdict) else { return row.path }
        return "\(row.path)\n\(why.sentence)"
    }
}
