import AppKit
import CleanKit
import Observation
import SwiftUI

/// Ask: questions about the last scan, answered on this Mac. It suggests only: nothing here ticks an item or cleans.
/// With no scan yet, a question that needs one has Clean make it (`ensureScan`), and is then answered. What the person then moves from an answer is `removal`'s. Questions live in memory until the window closes and are never written anywhere.
@MainActor @Observable
final class AskModel {
    struct Row: Identifiable, Equatable {
        var id: String { path }
        var path: String
        var name: String
        var size: String
        var item: AskItem
    }

    struct Group: Identifiable, Equatable {
        var id: String { title }
        var verdict: AskVerdict
        var title: String
        var rows: [Row]
    }

    /// An installed app an answer names in its words, shown under the answer by its own picture.
    struct MentionedApp: Identifiable, Equatable {
        var id: String { path }
        var name: String
        var path: String
        var token: String?
    }

    struct Turn: Identifiable, Equatable {
        var id: Int
        var question: String
        /// Nil while the facts are being read, and for good when the question was stopped.
        var text: String?
        /// How much of `text` is on screen while it is being written out. Nil: all of it.
        var written: Int?
        /// What Ask is reading now, in words. Shown until the answer is there.
        var status = ""
        var measures = false
        var scans = false
        var stopped = false
        var groups: [Group] = []
        /// Why the on-device model did not answer. Set on the first such answer only.
        var note: String?
        var items: [AskItem] = []
        var facts: String?
        var next: AskNextStep?
        /// The installed apps the answer's words name. Empty when the Installed screen has read none.
        var apps: [MentionedApp] = []
        var canShowInClean: Bool { !items.isEmpty }
        var shown: String { written.map { String((text ?? "").prefix($0)) } ?? text ?? "" }
        var isWriting: Bool { written != nil }
        var isDone: Bool { text != nil && written == nil }
    }

    static let starters = [
        ("trash", examples[0]), ("internaldrive", examples[1]), ("battery.50percent", examples[3]), ("square.grid.2x2", examples[6]),
    ]

    static let examples = [
        "What can I delete safely?", "What is taking the most space?", "What grew since the last scan?", "What's killing my battery?",
        "Which process uses the most CPU or memory?", "What's the heaviest app on my Mac?", "Which apps don't I use?",
        "How is my Mac doing?",
    ]

    static let promise = "Answers stay on this Mac. Nothing moves until you say so."

    var draft = "" {
        didSet {
            guard draft != oldValue else { return }
            chosen = 0
            menuClosed = false
        }
    }
    private(set) var chosen = 0
    private var menuClosed = false
    private(set) var turns: [Turn] = []
    private var reading: Int?
    var asking: Bool { reading != nil }
    var isBusy: Bool { asking || turns.last?.isWriting == true }
    private var noteShown = false
    /// The answer Stop was pressed on: its question does not open by itself.
    @ObservationIgnored private var halted: Int?
    private(set) var cleared: [Turn]?
    @ObservationIgnored var undoTime: Duration = .seconds(8)
    @ObservationIgnored private var forget: Task<Void, Never>?
    /// Never used twice: a late answer to a stopped or cleared question finds nothing to change.
    private var lastID = 0
    @ObservationIgnored var pace: Duration
    /// Reduce Motion is on: an answer appears whole, never word by word. Read at each answer, so a change applies at once.
    @ObservationIgnored var reduceMotion: @MainActor () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// The scan the answer is about, and the one before it. Read at the time of the question.
    @ObservationIgnored var scans: @MainActor () -> (report: Report?, previous: Report?) = { (nil, nil) }
    /// The fresh Mac score as the app already has it. Asking never reads the disk for it.
    @ObservationIgnored var fresh: @MainActor () -> FreshSummary? = { nil }
    @ObservationIgnored var onShow: @MainActor ([AskItem]) -> Void = { _ in }
    /// The apps the Installed screen already read, so a question about apps does not measure them again.
    @ObservationIgnored var knownApps: @MainActor () -> [InstalledApp]? = { nil }
    /// The page an answer points at: goes there, does nothing.
    @ObservationIgnored var onOpen: @MainActor (AskNextStep) -> Void = { _ in }
    /// The Duplicates page's list, read when a question asks about it. Nil back: the user has not agreed to the look yet.
    @ObservationIgnored var duplicates: (@MainActor @Sendable () async -> DuplicateReport?)?
    /// A command whose list another page keeps. Nil: it only prepared the answer the engine gives.
    @ObservationIgnored var onCommand: @MainActor (AskCommand, _ filter: String) async -> AskAnswer? = { _, _ in nil }
    @ObservationIgnored var scanLine: @MainActor () -> String? = { nil }
    enum ScanStep { case waiting, scanning }
    /// Has Clean make the first scan. Tells `step` before each wait, and starts nothing when that says false: the
    /// question was stopped. Back: why there is no scan, or nil.
    @ObservationIgnored var ensureScan: @MainActor (_ step: @MainActor (ScanStep) -> Bool) async -> String? = { _ in nil }
    @ObservationIgnored var systemData: @MainActor () -> SpaceReport? = { nil }
    /// A breakdown measured for a question, handed to the screen so it is not measured twice.
    @ObservationIgnored var onSystemData: @MainActor (SpaceReport) -> Void = { _ in }

    private let services: Services
    /// Settings' "Apps count as unused after", for the facts answers and the apps lists. Nil in tests.
    private let settings: AppSettings?
    let removal: AskRemoval
    /// Uninstalling apps from an answer. Its own list and its own question.
    let apps: AskApps
    init(services: Services, removals: Removals, settings: AppSettings? = nil) {
        self.services = services
        self.settings = settings
        removal = AskRemoval(services: services, shared: removals)
        apps = AskApps(services: services, removals: removals, settings: settings)
        let removal = removal
        apps.isBlocked = { removal.isHeld }
        pace = services.system.pace
    }

    private var typed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var canAsk: Bool {
        guard let command = command?.command else { return !asking && !typed.isEmpty }
        return command.kind == .clear ? canClear || turns.isEmpty : !asking
    }

    var menu: [SlashCommand] { matches.map(\.row) }
    private var matches: [AskCommand] { menuClosed ? [] : AskCommand.matching(typed) }

    /// What Return runs: the command picked in the list, or one typed in full. Any other word after a slash is a question.
    private var command: (command: AskCommand, filter: String)? {
        let matches = matches
        return matches.indices.contains(chosen) ? (matches[chosen], "") : AskCommand.parse(typed)
    }

    func choose(_ step: Int) {
        guard !menu.isEmpty else { return }
        chosen = (chosen + step + menu.count) % menu.count
        // The keys stay in the field, so VoiceOver is told where the choice is.
        AccessibilityNotification.Announcement("\(menu[chosen].typed), \(menu[chosen].detail)").post()
    }

    func closeMenu() { menuClosed = true }

    func run(_ row: SlashCommand) async {
        guard let command = AskCommand.all.first(where: { $0.row == row }) else { return }
        await run(command, filter: "")
    }

    private func run(_ command: AskCommand, filter: String) async {
        if command.kind == .clear {
            guard canClear || turns.isEmpty else { return }
            draft = ""
            return clear()
        }
        guard !asking else { return }
        draft = ""
        let id = begin(filter.isEmpty ? command.row.typed : "\(command.row.typed) \(filter)")
        change(id) {
            $0.status = command.status
            $0.scans = command.kind == .scan
        }
        if command.kind == .uninstall {
            let answer = filter.isEmpty ? nil : await apps.answer(filter, names: true, turn: id)
            let hint =
                filter.isEmpty
                ? "Type the app\u{2019}s name after it: /uninstall slack." : "No app called \u{201C}\(filter)\u{201D} is on this Mac."
            return await finishApps(id, answer ?? AskAnswer(text: hint, items: [], source: .rules))
        }
        if command.needsScan, scans().report == nil {
            guard await scanFirst(id) else { return }
            change(id) { $0.status = command.status }
        }
        var answer = command.kind == .help ? AskCommand.help : await onCommand(command, filter)
        guard reading == id else { return }  // stopped or cleared meanwhile
        let (context, scans) = context(fresh: nil)
        if answer == nil, command.kind == .checkup { answer = await AskEngine.checkup(context: context) }
        if answer == nil {
            var topic = AskTopic.clean
            if case .topic(let own) = command.kind { topic = own }
            answer = await AskEngine.answer(topic, filter: filter, context: context)
        }
        if let answer { await finish(id, answer, from: scans.report) }
    }

    func again(_ turn: Turn) async {
        if let (command, filter) = AskCommand.parse(turn.question) { await run(command, filter: filter) } else { await ask(turn.question) }
    }

    func askDraft() async {
        guard canAsk else { return }  // keep what was typed while another answer is being written
        if let (command, filter) = command { return await run(command, filter: filter) }
        let question = draft
        draft = ""
        await ask(question)
    }

    /// The breakdown being measured for a question, if any. Stopping the question does not stop it, so the next one
    /// that needs it joins it: the disk is never walked twice at once.
    @ObservationIgnored private var measuring: EarlySpace?

    /// How many questions wait for the breakdown being measured.
    var waitingForMeasure: Int { measuring?.askers ?? 0 }

    /// Starts the breakdown, or joins the one running, and returns once its System Data groups are in (a report that is
    /// not complete), or the whole report if it ends first. The whole report goes to the screen when the run ends.
    private func systemDataFirst(_ items: [(path: String, bytes: UInt64)]) async -> SpaceReport {
        if let measuring { return await measuring.first() }
        let early = EarlySpace { title in
            Task { @MainActor [weak self] in
                guard let self, let id = self.reading else { return }
                self.change(id) { if $0.measures { $0.status = "Measured \(title)" } }
            }
        }
        measuring = early
        let measure = services.space
        Task {
            let full = await measure(items) { p in early.add(p) }
            onSystemData(full)
            measuring = nil
            early.finish(full)
        }
        return await early.first()
    }

    func ask(_ raw: String) async {
        let question = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !asking else { return }
        let id = begin(question)
        var (context, scans, route) = read(question, for: id)
        // "Lock my keyboard", "caffeinate my Mac": answered from the words alone, with the button to press.
        // No model, no scan: the wipe and the wakefulness are the app's own tools, not facts about the disk.
        if let action = AskAction.intent(question) {
            await finish(id, action.answer(awake: KeepAwake.shared.isOn), from: scans.report)
            return
        }
        // "Delete Slack and Zoom", "which apps do I barely use?": the installed apps answer, with their own question.
        if apps.mayAnswer(question) {
            change(id) { $0.status = AskStatus.apps }
            let answer = await apps.answer(question, turn: id)
            guard reading == id else { return }  // stopped or cleared meanwhile
            if let answer { return await finishApps(id, answer) }
            change(id) { $0.status = Self.status(route) }
        }
        // No scan yet: Clean makes one, and the same question is answered from it.
        if scans.report == nil, await AskEngine.needsScan(question, context: context, for: .app) {
            guard await scanFirst(id) else { return }
            let facts = context.facts  // a scan changes no app: what was read of them stands
            (context, scans, route) = read(question, for: id)
            context.facts = facts
        }
        // "What is System Data": the screen's finished breakdown, or one measured now (read-only). Answered as soon
        // as the System Data groups are measured; the rest of the disk goes on and reaches the screen when done.
        if route == .systemData {
            var space = systemData()
            if space == nil {
                let items = (scans.report?.items ?? []).map { (path: $0.path, bytes: $0.bytes) }
                space = await systemDataFirst(items)
                guard reading == id else { return }  // stopped or cleared meanwhile
            }
            context.space = { @Sendable [space] in space }
        }
        let brewServices = services.brewServices.list
        context.brewServices = { @Sendable in await brewServices() }
        let answer = await services.asker(context).ask(question)

        await finish(id, answer, from: scans.report)
    }

    /// What the question is answered from now, and where it goes. The turn says what is being read.
    private func read(_ question: String, for id: Int) -> (
        context: AskContext, scans: (report: Report?, previous: Report?), route: AskRoute
    ) {
        let (context, scans) = context(fresh: AskEngine.wantsFresh(question) ? fresh() : nil)
        let route = AskRouter.route(question, tools: AskTools(context))
        change(id) {
            $0.status = Self.status(route)
            $0.measures = route == .systemData
        }
        return (context, scans, route)
    }

    /// Waits for the first scan. False: the turn is over, because it was stopped or the scan could not run. Stop ends
    /// the answer only; a scan already running goes on for Clean.
    private func scanFirst(_ id: Int) async -> Bool {
        let why = await ensureScan { step in
            guard reading == id else { return false }
            change(id) {
                $0.status = step == .waiting ? "Waiting for Clean to finish" : "Scanning"
                $0.scans = step == .scanning
            }
            return true
        }
        guard reading == id else { return false }
        change(id) { $0.scans = false }
        guard let why else { return true }
        await finish(id, AskAnswer(text: why, items: [], source: .rules), from: nil)
        return false
    }

    /// An answer about removing apps. A clear request goes on to its question once the words are there, unless the
    /// person stopped it, asked something else, or another question is open.
    private func finishApps(_ id: Int, _ answer: AskAnswer) async {
        guard reading == id else { return }
        await finish(id, answer, from: nil)
        guard halted != id, !asking, turns.last?.id == id, !removal.isHeld else { return }
        await apps.openIfClear(id)
    }

    private func begin(_ question: String) -> Int {
        finishWriting()
        cleared = nil
        lastID += 1
        reading = lastID
        turns.append(Turn(id: lastID, question: question))
        return lastID
    }

    /// The Trash as last measured, for one scan and one state of what was moved from here. Stop leaves the measuring
    /// running, and the next answer that needs it waits for that one instead of walking the Trash again.
    @ObservationIgnored private var trashMeasure: (key: String, size: Task<TrashSize?, Never>)?

    /// Measures the Trash, once per scan. Asked for only by the answers that name it.
    private func trashSize(for report: Report?) async -> TrashSize? {
        let key = "\(report?.scannedAt ?? 0)/\(removal.removals.count)/\(removal.removals.filter(\.undone).count)"
        if let known = trashMeasure, known.key == key { return await known.size.value }
        let trash = services.trash
        let size = Task {
            let usage = await Background.run { trash.usage() }
            return usage.total.map { TrashSize(bytes: $0, undoable: usage.fromClmfm) }
        }
        trashMeasure = (key, size)
        return await size.value
    }

    private func context(fresh summary: FreshSummary?) -> (context: AskContext, scans: (report: Report?, previous: Report?)) {
        let scans = scans()
        var context = AskContext(
            report: scans.report, previous: scans.previous, rules: services.askRules,
            fresh: summary.map { s in { @Sendable in s } }, facts: AppsOnce(services.macFacts(knownApps())))
        context.unusedSpan = settings?.unusedAppsDays ?? FactsAnswerer.unusedDays
        context.activity = services.askActivity
        // Accessory batteries (AirPods included) read `system_profiler` for about a second: off the main actor,
        // and only when a question asks about a named device's battery.
        context.accessories = { @Sendable in await Background.run(qos: .utility) { AccessoryBatteries.readAll() } }
        // Identity, updates and history likewise read only when a question asks for them.
        context.identity = { @Sendable in await Background.run(qos: .utility) { SystemMacHealth.identity() } }
        let checkUpdates = services.updates.check
        context.updates = { @Sendable in (try? await checkUpdates())?.updatesSummary }
        let remover = services.remover
        context.history = { @Sendable in await Background.run(qos: .utility) { remover.history() } }
        let startup = services.startup
        context.startup = { @Sendable in await startup() }
        // Only while a module feeds it: without one, Ask never routes a question to duplicates.
        if let duplicates { context.duplicates = { @Sendable in await duplicates() } }
        context.trashFolders = services.trash.folders
        let report = scans.report
        context.trash = { @Sendable [weak self] in await self?.trashSize(for: report) }
        return (context, scans)
    }

    /// The whole answer is there: it goes on the page and is written out. `report` is the scan it was built from, so
    /// what the rows say about the ignore list matches the answer.
    private func finish(_ id: Int, _ answer: AskAnswer, from report: Report?) async {
        if !answer.items.isEmpty { await removal.know(answer.items, in: report) }
        guard reading == id else { return }  // stopped or cleared meanwhile
        reading = nil
        // The safe list starts ticked, as Clean's own list does: junk, cold and idle only, never what needs a decision,
        // is in use, is your data, is ignored or already moved. Nothing moves until the person presses the button.
        removal.preselect(answer.items, turn: id)
        let note = noteShown ? nil : answer.note
        if note != nil { noteShown = true }
        // With Reduce Motion, or no pace, the answer is there whole from its first frame.
        let writesOut = pace > .zero && !reduceMotion()
        change(id) {
            $0.text = answer.text
            $0.written = writesOut ? 0 : nil
            $0.items = answer.items
            $0.groups = Self.groups(answer.items, named: labels(report))
            $0.facts = answer.facts
            // A module's step whose module is not registered has no page to open.
            $0.next = answer.next.flatMap { Self.button($0) == nil ? nil : $0 }
            $0.apps = Self.mentionedApps(in: answer.text, among: knownApps())
            $0.note = note
        }
        AccessibilityNotification.Announcement(answer.text).post()
        if writesOut { await write(id, answer.text) }
    }

    private func change(_ id: Int, _ edit: (inout Turn) -> Void) {
        guard let i = turns.firstIndex(where: { $0.id == id }) else { return }
        edit(&turns[i])
    }

    /// Writes the finished answer out word by word: the app checked or wrote all of it first, so no half-made claim is
    /// ever shown. A long answer takes bigger steps, never more than about two seconds.
    private func write(_ id: Int, _ text: String) async {
        for end in Self.steps(text) {
            guard turns.first(where: { $0.id == id })?.isWriting == true else { return }  // finished early, or cleared
            change(id) { $0.written = end }
            try? await Task.sleep(for: pace)
        }
        change(id) { $0.written = nil }
    }

    /// Where each step of writing `text` out ends, in characters: always after a whole word, the last one at the end. A
    /// number comes with the word after it ("4.2 GB", "8 cores"), so no step shows a number without its unit.
    nonisolated static func steps(_ text: String, atMost limit: Int = 80) -> [Int] {
        var ends: [Int] = []
        var inWord = false
        var last: Character = " "
        for (i, c) in text.enumerated() {
            if c.isWhitespace, inWord, !last.isNumber { ends.append(i) }
            inWord = !c.isWhitespace
            last = c
        }
        ends.append(text.count)
        let stride = max(1, Int((Double(ends.count) / Double(limit)).rounded(.up)))
        return ends.enumerated().filter { ($0.offset + 1) % stride == 0 || $0.offset == ends.count - 1 }.map(\.element)
    }

    private func finishWriting() {
        for i in turns.indices where turns[i].isWriting { turns[i].written = nil }
    }

    /// Stop: a question still being read is given up; an answer being written out is shown whole, because the part
    /// not yet on screen may be the caution.
    func stop() {
        halted = turns.last(where: \.isWriting)?.id ?? halted
        if let id = reading {
            reading = nil
            change(id) { $0.stopped = true }
        }
        finishWriting()
    }

    nonisolated static func status(_ route: AskRoute) -> String {
        switch route {
        case .facts(let topics) where topics.contains { [.heaviestApps, .unusedApps].contains($0) }: AskStatus.apps
        case .facts: AskStatus.health
        case .activity: "Reading what each app uses"
        case .scan, .subject: AskStatus.scan
        case .systemData: "Measuring System Data"
        case .startup: AskStatus.startup
        case .brewServices: "Looking at Homebrew services"
        case .accessories: "Reading accessory batteries"
        case .appInfo: AskStatus.apps
        case .identity: "Reading about this Mac"
        case .updates: "Checking for updates"
        case .history: "Reading your history"
        case .checkup: AskStatus.checkup
        case .duplicates: Modules.module(for: route)?.ask?.status ?? "Thinking"
        case .smallTalk, .notAnswerable: "Thinking"
        }
    }

    /// Goes to Clean with the answer's items on screen. It changes no tick and starts nothing.
    func showInClean(_ turn: Turn) {
        guard turn.canShowInClean else { return }
        onShow(turn.items)
    }

    func status(_ turn: Turn) -> String { turn.scans ? scanLine() ?? turn.status : turn.status }

    /// Opens the page that can act on the answer. Nothing is removed, installed or turned off from here.
    func openNext(_ turn: Turn) {
        if let next = turn.next { onOpen(next) }
    }

    /// The button that goes there, and what it says it does. Nil for a module's step while its module is not registered:
    /// the answer then has no button.
    nonisolated static func button(_ step: AskNextStep) -> (title: String, help: String)? {
        if step == .screenWipe {
            return ("Clean Screen…", "Black screens so smudges show. Hold Esc for a second to finish.")
        }
        if step == .keepAwake {
            return ("Keep Screen On…", "Keeps the display on until switched off or LightMac quits.")
        }
        guard let place = step.destination else { return Modules.module(for: step)?.ask.map { ($0.button, $0.help) } }
        return (step == .clean ? "Clean…" : "Open \(place.place)", place.help(place.place))
    }

    /// Not while a removal from an answer is being asked about or done.
    var canClear: Bool { !turns.isEmpty && !removal.isHeld && !apps.isHeld }

    /// Empties the conversation and stops an answer on its way. No question first: Undo is offered for a while. It
    /// changes no file and no history, and what is being typed stays.
    func clear() {
        guard canClear else { return }
        stop()
        cleared = turns
        turns = []
        forget?.cancel()
        forget = Task { [undoTime] in
            try? await Task.sleep(for: undoTime)
            if !Task.isCancelled { cleared = nil }
        }
        AccessibilityNotification.Announcement("Chat cleared").post()
    }

    func undoClear() {
        guard let cleared, turns.isEmpty else { return }
        turns = cleared
        self.cleared = nil
        forget?.cancel()
    }

    /// The verdict in words. It comes from `AskItem.verdict`, which comes from the tier and nothing else.
    nonisolated static func title(_ verdict: AskVerdict) -> String {
        switch verdict {
        case .safe: "Safe to clean"
        case .decide: "Needs your decision"
        case .inUse: "In use, stays for now"
        case .keep: "Your data, never cleaned"
        }
    }

    private func labels(_ report: Report?) -> (AskItem) -> String {
        let rules = Dictionary(services.askRules.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let rule = Dictionary((report?.items ?? []).map { ($0.path, $0.rule) }, uniquingKeysWith: { a, _ in a })
        return { item in RuleNote.label(item.name, rule: rule[item.path].flatMap { rules[$0] }) }
    }

    nonisolated static func groups(_ items: [AskItem], named: (AskItem) -> String = \.name) -> [Group] {
        [AskVerdict.safe, .decide, .inUse, .keep].compactMap { verdict in
            let held = items.filter { $0.verdict == verdict }
            guard !held.isEmpty else { return nil }
            return Group(
                verdict: verdict, title: title(verdict),
                rows: held.map { Row(path: Paths.tilde($0.path), name: named($0), size: $0.bytes.bytesText, item: $0) })
        }
    }

    /// The installed apps `text` names, in the order it first names them, at most `limit`.
    /// Matching is plain case-sensitive containment of the app's name, deduplicated by path: a name inside
    /// another word matches too, which is the known limit of so simple a rule. Names under three letters
    /// never match, so a short name cannot turn up inside ordinary words everywhere. Nil or empty `apps`
    /// (the Installed screen has read none) names nothing.
    nonisolated static func mentionedApps(in text: String, among apps: [InstalledApp]?, limit: Int = 6) -> [MentionedApp] {
        guard let apps, !apps.isEmpty, !text.isEmpty, limit > 0 else { return [] }
        var found: [(offset: Int, app: MentionedApp)] = []
        for app in apps where app.name.count >= 3 {
            guard let range = text.range(of: app.name) else { continue }
            let offset = text.distance(from: text.startIndex, to: range.lowerBound)
            found.append((offset, MentionedApp(name: app.name, path: app.path, token: app.cask)))
        }
        found.sort { $0.offset < $1.offset }
        var seen = Set<String>()
        var named: [MentionedApp] = []
        for entry in found where named.count < limit {
            if seen.insert(entry.app.path).inserted { named.append(entry.app) }
        }
        return named
    }
}

/// Lists the installed apps at most once for a question: sizes and last-used dates take seconds to read.
private actor AppsOnce: MacFactsProvider {
    private let facts: any MacFactsProvider
    private var list: Task<AppFacts?, Never>?
    init(_ facts: any MacFactsProvider) { self.facts = facts }

    func apps() async -> AppFacts? {
        let task = list ?? Task { [facts] in await facts.apps() }
        list = task
        return await task.value
    }
    nonisolated func processes() async -> ProcessFacts? { await facts.processes() }
    nonisolated func power() async -> PowerFacts { await facts.power() }
    nonisolated func systemState() async -> SystemFacts { await facts.systemState() }
}

struct FakeMacFacts: MacFactsProvider {
    var now = Date(timeIntervalSince1970: 1_765_000_000)

    func processes() async -> ProcessFacts? {
        ProcessFacts(
            takenAt: now, seconds: 1, cpuBusy: 0.18, processCount: 612,
            rows: [
                ProcessRow(name: "Safari", processes: 9, cpu: 22.5, memoryBytes: 2_400_000_000, energy: 18.2),
                ProcessRow(name: "WindowServer", cpu: 9.1, memoryBytes: 610_000_000, energy: 8.4),
                ProcessRow(name: "Xcode", processes: 4, cpu: 6.3, memoryBytes: 3_100_000_000, energy: 5.9),
                ProcessRow(name: "Music", cpu: 1.2, memoryBytes: 240_000_000, energy: 2.1),
            ])
    }

    func power() async -> PowerFacts {
        var b = BatteryHealth(verdict: .good)
        b.chargePercent = 76
        b.charge = .onBattery
        b.healthPercent = 93
        b.cycles = 212
        b.designCycles = 1000
        return PowerFacts(
            takenAt: now, battery: b, timeRemaining: .minutes(310),
            blockers: [SleepBlocker(process: "Music", what: "system sleep", reason: "Playing audio")])
    }

    func apps() async -> AppFacts? {
        AppFacts(
            takenAt: now,
            apps: [
                AppFact(name: "Xcode", bytes: 12_000_000_000, lastUsed: .date(now.addingTimeInterval(-3_600))),
                AppFact(name: "GarageBand", bytes: 1_900_000_000, lastUsed: .date(now.addingTimeInterval(-400 * 86_400))),
                AppFact(name: "Old Game", bytes: 800_000_000, lastUsed: .unknown),
            ])
    }

    func systemState() async -> SystemFacts {
        var s = SystemFacts(takenAt: now)
        s.memoryTotal = 17_179_869_184
        s.memoryUsed = 11_000_000_000
        s.compressed = 1_200_000_000
        s.swapUsed = 0
        s.pressure = .normal
        s.cpuBusy = 0.18
        s.load1 = 2.1
        s.cores = 8
        s.heat = .nominal
        s.uptime = 3 * 86_400
        s.diskFree = 120_000_000_000
        s.diskTotal = 494_000_000_000
        return s
    }
}

/// Collects a breakdown's progress and hands Ask a System Data-only report the moment that part is done.
/// Progress arrives on any thread; the lock keeps it in order and the answer is given once, to every question waiting for it.
private final class EarlySpace: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: [CheckedContinuation<SpaceReport, Never>] = []
    private var answer: SpaceReport?
    private var volume: VolumeSpace?
    private var groups: [SpaceGroup] = []
    private let start = Date()
    private let measured: @Sendable (String) -> Void

    init(measured: @escaping @Sendable (String) -> Void) { self.measured = measured }

    var askers: Int { lock.withLock { waiting.count } }

    /// The first answer there is: at once for a question that comes after it.
    func first() async -> SpaceReport {
        await withCheckedContinuation { c in
            let known = lock.withLock {
                if answer == nil { waiting.append(c) }
                return answer
            }
            if let known { c.resume(returning: known) }
        }
    }

    func add(_ p: SpaceProgress) {
        if case .group(let g) = p { measured(g.title) }
        let partial: SpaceReport? = lock.withLock {
            switch p {
            case .volume(let v): volume = v
            case .group(let g): groups.append(g)
            case .systemDataDone:
                return SystemDataBreakdown.report(
                    volume: volume, groups: groups, scanItems: [], seconds: Date().timeIntervalSince(start), complete: false)
            }
            return nil
        }
        if let partial { finish(partial) }
    }

    /// Answers everyone waiting. Only the first report counts.
    func finish(_ r: SpaceReport) {
        let held = lock.withLock {
            defer { waiting = [] }
            if answer == nil { answer = r }
            return waiting
        }
        held.forEach { $0.resume(returning: r) }
    }
}
