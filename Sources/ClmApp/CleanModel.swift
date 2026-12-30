import CleanKit
import Foundation
import Observation

@MainActor @Observable
final class CleanModel {
    enum Phase {
        case idle
        case scanning
        /// The scan is done; the remover is planning from every item the rules find.
        case planning
        case found
        case cleaning
        case cleaned(RemovalRecord)
        case undoing(RemovalRecord)
        case undone(RemovalRecord, UndoResult)
    }

    /// How far a clean has got: the list checked again first, then the bytes moved of the bytes going.
    enum CleanProgress: Equatable {
        case checking
        case moving(moved: UInt64, total: UInt64)
    }

    private(set) var phase: Phase = .idle {
        didSet {
            if case .cleaning = phase {} else { cleanProgress = nil }
            if !isBusy { resumeIdle() }
        }
    }
    /// While Clean runs, what the button shows. Read-only reporting: it changes nothing that moves.
    private(set) var cleanProgress: CleanProgress?
    @ObservationIgnored private var idleWaiters: [CheckedContinuation<Void, Never>] = []
    private(set) var progress: ScanProgress?
    /// What the scan found, for Details. Filtered by size; never the source of a clean plan.
    private(set) var report: Report?
    /// The same scan with the items too small to show, for what must not move whatever its size.
    private(set) var everything: Report?
    /// The report the last scan saved, shown until this launch's scan ends.
    private(set) var previous: Report?
    /// What Clean will move, as the remover planned it from an unfiltered scan. The big number is this plan's size.
    /// Without what Deep Clean moved since: that is not there any more, unless an undo brings it back.
    var plan: RemovalPlan? {
        guard var plan = planned else { return nil }
        if !takenByDeepClean.isEmpty { plan.items.removeAll { Paths.isIn(takenByDeepClean, $0.path) } }
        plan.items = Self.withRecent(plan.items, recentRows.filter { !Paths.isIn(takenByDeepClean, $0.path) }, off: Set(recentOff.keys))
        return plan
    }
    /// The recently used caches Deep Clean offers, as rows of Ready to clean, judged again by `clean()` before anything
    /// moves. Those Deep Clean selects start ticked and counted; the others start unticked. Set when a scan ends.
    private(set) var recent: [DeepClean.Offer] = []
    /// One row per `recent` offer: its folder, with the size of everything in it.
    private(set) var recentRows: [Item] = []
    /// Read right before Clean moves anything: while Xcode is open its folders stay.
    @ObservationIgnored var xcodeIsOpen: @MainActor @Sendable () -> Bool = { false }
    @ObservationIgnored var home = Paths.home
    /// The recent rows that start unticked, with why: slow to come back, or Xcode's while Xcode is open.
    private(set) var recentOff: [String: String] = [:]

    /// Takes Deep Clean's offers as rows of their own; `off` start unticked, with the reason. Called when a scan ends.
    func adoptRecent(_ offers: [DeepClean.Offer], off: [String: String] = [:]) {
        let all = Dictionary(((everything ?? report)?.items ?? []).map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        recent = offers.filter { all[$0.path] != nil }
        recentOff = off.filter { path, _ in recent.contains { $0.path == path } }
        recentRows = recent.compactMap { offer in all[offer.path].map { Self.recentRow($0, offer, off: recentOff[offer.path]) } }
        // The ticks stay the user's: a scan starts the unticked rows off itself (`scan()`), a hidden-list change does not.
    }

    /// The rows that start unticked and are rows of their own: not inside something Clean takes anyway.
    var recentOffShown: Set<String> {
        let planned = Set((planned?.items ?? []).map(\.path))
        return Set(recentOff.keys.filter { !Paths.isIn(planned, $0) })
    }
    private var planned: RemovalPlan?
    private(set) var oldProjects: [OldProject] = []
    /// The latest removal not yet undone, from the remover's journal, so Undo survives a rescan.
    private(set) var undoable: RemovalRecord?
    /// What clmfm moved in the last seven days and did not put back. Zero hides the line.
    private(set) var freedThisWeek: UInt64 = 0
    /// Whether the journal holds anything, so Home can offer History.
    private(set) var hasHistory = false
    /// The last clean also emptied the Trash, so it cannot be undone.
    private(set) var trashEmptied = false
    /// The Trash is being emptied, from here or from History: Undo and Empty Trash wait.
    var emptyingTrash: Bool { removals.emptying }
    /// What Empty Trash freed on the cleaned page, or nil when it was not pressed.
    private(set) var trashFreed: UInt64?
    /// After a clean: the open app whose quitting would free the most more, at least 100 MB. Words only, never an action.
    private(set) var quitHint: QuitHint?
    @ObservationIgnored var runningApps: @Sendable () -> [String: String] = { QuitHint.regularApps() }
    /// The scan before the one on screen, for "what grew?".
    private(set) var earlier: Report?
    /// What grew most since then, by a gigabyte or more. Worked out once, when a scan ends.
    private(set) var growth: Growth?
    @ObservationIgnored private var undosSeen = 0
    @ObservationIgnored private var undoneSeen: Set<String>?

    private func undoneNow() async -> Set<String> {
        let remover = services.remover
        return await Background.run { Set(remover.history().filter(\.undone).map(\.id)) }
    }

    /// "Xcode build files grew by 6 GB since the last scan", and the list that holds it.
    var grewLine: (text: String, list: DetailsFilter, search: String)? {
        guard let growth, let item = report?.items.first(where: { $0.path == growth.item }),
            let list = [DetailsFilter.clean, .review, .kept].first(where: { items($0).contains { $0.path == item.path } })
        else { return nil }
        let name = services.askRules.first { $0.id == growth.rule }?.name ?? item.name
        return (L10n.t("%1$@ grew by %2$@ since the last scan", name, growth.grewBy.bytesText), list, item.name)
    }
    /// Items an answer in Ask pointed at, listed on Clean until dismissed. Looking only: they change no plan.
    var shown: [AskItem] = []
    var details: DetailsFilter? {
        didSet {
            if let details { resultsPill = ResultsPill(filter: details) }
        }
    }
    /// The pill Results remembers in this launch. A route landing (`details`) picks its pill; tapping pills does not
    /// change the route, so Back still leaves Results.
    var resultsPill: ResultsPill = .clean
    /// What the results lists are narrowed to, from their search field or Command K. Only what is shown: Clean still
    /// takes every ticked item, and its bar counts them all.
    var listSearch = ""

    /// The items whose name, folder or kind holds `search`; all of them when it is empty.
    nonisolated static func matching(_ items: [Item], _ search: String) -> [Item] {
        guard let needle = Search.needle(search) else { return items }
        // The kinds' titles are few: matched once, not once per item.
        let kinds = Set(items.map(\.bucket)).filter { Search.hit(needle, Bucket.title($0)) }
        return items.filter { kinds.contains($0.bucket) || Search.hit(needle, $0.name, $0.path) }
    }
    private(set) var unticked: Set<String> = []
    /// What Deep Clean moved since this scan. The scan still lists it; the screen must not.
    var takenByDeepClean: Set<String> = []
    /// What the Trash holds: read again after every scan, clean, undo and Deep Clean, so an emptied Trash says so.
    /// The scan's own measure stands only when the Trash cannot be read. Never an item: it is thrown away already.
    private(set) var trashBytes: UInt64 = 0
    /// How many of LightMac's moves from the last 7 days are in the Trash: Empty Trash ends their Undo, and says so.
    private(set) var trashRecent = 0
    private(set) var disk: (free: UInt64, total: UInt64)?
    @ObservationIgnored var readDisk: @Sendable () -> (free: UInt64, total: UInt64)? = { Disk.read() }
    var failure: String?
    @ObservationIgnored var onScanned: ((Report) -> Void)?
    /// The number Clean shows when a scan ends, for the menu bar to show the same one.
    @ObservationIgnored var onFound: ((UInt64) -> Void)?
    @ObservationIgnored var onCleaned: ((RemovalRecord) async -> Void)?
    @ObservationIgnored var onUndone: ((RemovalRecord) -> Void)?
    @ObservationIgnored var onHistory: (@MainActor () async -> Void)?
    /// Waits for the helper's background scan, so two scans never run (and write the index) at once.
    @ObservationIgnored var waitForBackground: (() async -> Void)?

    private let services: Services
    private let settings: AppSettings
    private let removals: Removals
    init(services: Services, removals: Removals, settings: AppSettings) {
        self.services = services
        self.settings = settings
        self.removals = removals
    }

    var isBusy: Bool {
        switch phase {
        case .scanning, .planning, .cleaning, .undoing: true
        default: false
        }
    }

    /// Waits until no scan, plan, clean or undo runs here.
    func idle() async {
        guard isBusy else { return }
        await withCheckedContinuation { idleWaiters.append($0) }
    }

    private func resumeIdle() {
        let ready = idleWaiters
        idleWaiters = []
        for waiter in ready { waiter.resume() }
    }

    var costGroups: [CostGroup] {
        guard let plan else { return [] }
        return CostGroup.order.compactMap { cost in
            let items = plan.items.filter { $0.cost == cost }.sorted { $0.bytes > $1.bytes }
            return items.isEmpty ? nil : CostGroup(cost: cost, items: items)
        }
    }

    // MARK: Ticks. They can only take items out of the plan, never put one in.

    /// What Clean moves now: the plan without what the user unticked.
    var chosen: [Item] { Self.without(unticked, plan?.items ?? [], open: Set(recentOff.keys)) }
    var chosenBytes: UInt64 { chosen.reduce(0) { $0 + $1.bytes } }

    var oldFolders: Set<String> { Set(oldProjects.flatMap(\.folders)) }

    /// What of the old projects' folders Clean moves now, still ticked and not gone.
    func oldBytes(_ project: OldProject? = nil) -> UInt64 {
        let folders = project.map { Set($0.folders) } ?? oldFolders
        return chosen.filter { folders.contains($0.path) }.reduce(0) { $0 + $1.bytes }
    }

    /// "Old projects: 2.1 GB, rebuilt with one command". Nil when none is in what Clean moves.
    var oldProjectsLine: String? {
        let bytes = oldBytes()
        return bytes > 0 ? L10n.t("Old projects: %@, rebuilt with one command", bytes.bytesText) : nil
    }

    /// Shows what Clean does: an item that stays because of another one is not ticked either.
    func isTicked(_ item: Item) -> Bool { !Self.without(unticked, [item], open: Set(recentOff.keys)).isEmpty }

    /// Only before Clean: once it runs, what goes is settled and a tick would say something untrue.
    var canTick: Bool { if case .found = phase { true } else { false } }

    func tick(_ items: [Item], _ on: Bool) {
        guard canTick else { return }
        let paths = items.map(\.path)
        if on {
            // Taking an item means taking what is in it, so nothing in or around it can stay unticked.
            // A slow row around what is ticked keeps its own tick: only its own box ticks it.
            unticked = unticked.filter { Self.without([$0], items, open: Set(recentOff.keys)).count == items.count }
        } else {
            unticked.formUnion(paths)
        }
    }

    /// Drops each unticked path, what is inside it, and any folder that holds it: a folder must not take along
    /// what the user said to leave.
    /// `open`: rows that start unticked around what Clean takes by itself (slow recent caches). Left unticked, they keep
    /// only themselves: what Clean takes inside them still goes.
    nonisolated static func without(_ unticked: Set<String>, _ items: [Item], open: Set<String> = []) -> [Item] {
        guard !unticked.isEmpty else { return items }
        return items.filter { item in
            !unticked.contains {
                $0 == item.path || $0.hasPrefix(item.path + "/") || (item.path.hasPrefix($0 + "/") && !open.contains($0))
            }
        }
    }

    /// The plan's AI tools share: old versions, caches and logs of coding agents and models.
    /// Empty once they are gone.
    var aiItems: [Item] {
        switch phase {
        case .found, .cleaning: plan?.items.filter { $0.bucket == "ai" } ?? []
        default: []
        }
    }
    /// AI items only the user can judge: sessions, models. Shown, never part of Clean.
    var aiReview: [Item] { reviewItems.filter { $0.bucket == "ai" } }

    /// "9 items in 4 groups", of what is ticked. Groups are the plain names Details uses.
    var foundLine: String {
        let items = chosen
        if items.isEmpty { return L10n.t("Nothing is selected") }
        let groups = Set(items.map(\.bucket)).count
        return L10n.t("%@ in %@", itemCount(items.count), L10n.groups(groups))
    }

    /// The ignore list changed: drop what it hides from what is on screen. The plan can only shrink here, and
    /// Clean plans again before it moves anything.
    func applyIgnores(_ list: IgnoreList) {
        // Slow rows that only now stand on their own (their planned parent went) start unticked, as at a scan.
        let shownBefore = recentOffShown
        if let r = report {
            var kept = r
            kept.items = list.apply(r.items)
            // Without all it found, it is no measure for the next scan (`Growth`).
            if kept.items.count < r.items.count { kept.scope = nil }
            report = kept
        }
        if let p = planned {
            let old = oldFolders
            planned = RemovalPlan(
                items: list.apply(p.items).filter { $0.oneClick || ($0.tier.autoCleanable && old.contains($0.path)) }, refused: p.refused)
            oldProjects = oldProjects.compactMap { project in
                var kept = project
                kept.folders.removeAll { list.hides(path: $0) }
                return kept.folders.isEmpty ? nil : kept
            }
        }
        shown.removeAll { list.hides(path: $0.path) }
        let ruleAt = Dictionary(recentRows.map { ($0.path, $0.rule) }, uniquingKeysWith: { a, _ in a })
        adoptRecent(
            recent.filter { DeepClean.ignored($0.path, [], list) == nil && !list.hides(path: $0.path, rule: ruleAt[$0.path]) },
            off: recentOff)
        unticked.formUnion(recentOffShown.subtracting(shownBefore))
    }

    /// "2.5 GB a fresh Mac wouldn't have", for the link to the findings. Nil when there is no score or nothing found.
    func freshLine(_ score: FreshScore?) -> String? {
        guard let score, score.bytes > 0 else { return nil }
        return L10n.t("Left by apps you deleted (%@)", score.bytes.bytesText)
    }

    /// "33 GB cleaned this week". Nil when nothing was.
    var freedLine: String? { freedThisWeek > 0 ? L10n.t("%@ cleaned this week", freedThisWeek.bytesText) : nil }

    /// Details lists what a scan found and will clean; after a clean that list is stale.
    var hasLiveReport: Bool {
        guard report != nil else { return false }
        if case .found = phase { return true }
        return false
    }

    /// What the last saved scan said could go in one click. A hint while scanning, never a plan.
    var previousBytes: UInt64? {
        previous.map { DeepClean.oneClickBytes($0.items, xcodeIsOpen: xcodeIsOpen(), home: home) }
    }

    var previousDate: Date? { previous.map { Date(timeIntervalSince1970: TimeInterval($0.scannedAt)) } }

    /// Items that need the user's decision. Never part of Clean.
    var reviewItems: [Item] { cleanSees.filter { $0.tier == .review && !movedByHand.contains($0.path) } }

    // MARK: Old macOS installers: review, offered selected, moved only by their own button after a question.

    nonisolated static let installerRule = "clmfm.macos-installers"
    /// Apple's installers for an older macOS, proved by the scan. Never in Clean's plan or its number.
    var oldInstallers: [Item] {
        guard case .found = phase else { return [] }
        return reviewItems.filter { $0.rule == Self.installerRule }
    }
    private(set) var installersLeftOut: Set<String> = []
    /// What a hand pick (the installers' button, the review deck) moved since the scan: no longer listed.
    private(set) var movedByHand: Set<String> = []
    private var handMoves: [RemovalRecord] = []
    private(set) var movingInstallers = false
    func installerTicked(_ installer: Item) -> Bool { !installersLeftOut.contains(installer.path) }
    func tick(installer: Item, _ on: Bool) {
        if on { installersLeftOut.remove(installer.path) } else { installersLeftOut.insert(installer.path) }
    }
    var chosenInstallers: [Item] { oldInstallers.filter(installerTicked) }

    func installerQuestion() -> ListedQuestion {
        let chosen = chosenInstallers
        return ListedQuestion(
            title: L10n.t("Move Old macOS Installers to the Trash?"),
            message: L10n.t(
                "You can download them again from the App Store. Empty the Trash to get the space; until then, Undo puts them back."),
            rows: chosen.map { ListedQuestion.Row(path: $0.path, note: $0.reasons.joined(separator: ", "), size: $0.bytes.bytesText) },
            button: L10n.t("Move to Trash")
        ) { [weak self] in Task { await self?.moveInstallers(chosen.map(\.path)) } }
    }

    /// Hand picks: the remover checks each again (place, owner, open files, unchanged since the scan) and moves only these.
    func moveInstallers(_ paths: [String]) async {
        guard !movingInstallers else { return }
        movingInstallers = true
        defer { movingInstallers = false }
        _ = await moveHandPicked(paths) { $0.rule == Self.installerRule }
    }

    // MARK: Optional: the user's own picks among items Clean never takes.

    /// The Optional list's ticks: opt-in, so none to start, and only `review` items. Apart from `unticked` on purpose:
    /// Clean's plan (`chosen`) never reads them, so a pick here can never ride along with Clean or one-click clean. Only
    /// `moveReviewed`, after its question, moves them.
    private(set) var optionalPicks: Set<String> = []
    /// A demo step's ask: Optional opens with the one-by-one sheet up. Read once by the list.
    var opensDeck = false
    func isPicked(_ item: Item) -> Bool { item.tier == .review && optionalPicks.contains(item.path) }
    func pick(_ items: [Item], _ on: Bool) {
        guard canTick else { return }
        let paths = items.filter { $0.tier == .review }.map(\.path)
        if on { optionalPicks.formUnion(paths) } else { optionalPicks.subtract(paths) }
    }

    // MARK: Review one by one: the user's own decisions on items Clean never takes.

    /// The last move the review deck applied, for its own Undo. Nil once undone (here, by the main Undo or in History)
    /// or after a scan. A second Apply replaces it: the earlier move stays in the journal, undoable from History, and
    /// its items stay out of the list until that undo or the next scan.
    private(set) var reviewed: RemovalRecord?
    private(set) var movingReviewed = false

    /// The deck's Apply: the same hand-pick path as the old installers. Only `review` items, only the paths named.
    func moveReviewed(_ paths: [String]) async {
        guard !movingReviewed else { return }
        movingReviewed = true
        defer { movingReviewed = false }
        if let record = await moveHandPicked(paths, allow: { _ in true }), !record.moved.isEmpty {
            reviewed = record
            optionalPicks.subtract(record.moved.map(\.original))
        }
    }

    /// Puts back what the deck's Apply moved, through the remover's journal.
    func undoReviewed() async {
        guard let record = reviewed, !movingReviewed else { return }
        movingReviewed = true
        defer { movingReviewed = false }
        do {
            let result = try await removals.undo(record.id, with: services.remover)
            movedByHand.subtract(result.restored)
            // What could not go back stays out of the list: it is still in the Trash.
            handMoves.removeAll { $0.id == record.id }
            reviewed = nil
            if !result.restored.isEmpty { services.sounds.play(.undone) }
            if !result.failed.isEmpty { failure = L10n.t("Couldn’t put back: %@", itemCount(result.failed.count)) }
        } catch {
            failure = error.localizedDescription
        }
        await refreshUndoable()
    }

    /// What a hand pick hands the remover: items of the scan that the user named and that need their decision. Nothing
    /// else, whatever the list on screen said.
    nonisolated static func handPicked(_ items: [Item], named: Set<String>, allow: (Item) -> Bool = { _ in true }) -> [Item] {
        items.filter { named.contains($0.path) && $0.tier == .review && allow($0) }
    }

    /// What the remover is shown for a hand pick: the picked items and every item of the scan inside one of them, so its
    /// "holds X, which stays" rule sees a Keep or protected item inside a folder named for the Trash, whatever its size.
    /// Only the picked items are ever executed.
    nonisolated static func planInput(_ items: [Item], picked: [Item]) -> [Item] {
        let roots = picked.map { Paths.expand($0.path) }
        let pickedPaths = Set(picked.map(\.path))
        let inside = items.filter { item in
            guard !pickedPaths.contains(item.path) else { return false }
            let path = Paths.expand(item.path)
            return roots.contains { path.hasPrefix($0.hasSuffix("/") ? $0 : $0 + "/") }
        }
        return picked + inside
    }

    private func moveHandPicked(_ paths: [String], allow: @escaping (Item) -> Bool) async -> RemovalRecord? {
        guard case .found = phase else { return nil }
        let named = Set(paths)
        let all = (everything ?? report)?.items ?? []
        let items = Self.handPicked(all, named: named, allow: allow)
        guard !items.isEmpty else { return nil }
        let shown = Self.planInput(all, picked: items)
        let pickedPaths = Set(items.map(\.path))
        let along = Item.partsGoing(with: items, in: shown)
        let remover = services.remover
        let outcome: Result<RemovalRecord, Error> = await removals.exclusive {
            var plan = await Background.run { remover.plan(shown, maxTier: .idle, picked: pickedPaths.union(along)) }
            plan.items = plan.items.filter { named.contains($0.path) && $0.tier == .review }
            // Only what the user picked is reported: an inner item shown for the "which stays" rule was never asked for.
            plan.refused = plan.refused.filter { pickedPaths.contains($0.path) }
            do { return .success(try await remover.execute(plan)) } catch { return .failure(error) }
        }
        var moved: RemovalRecord?
        switch outcome {
        case .success(let record):
            movedByHand.formUnion(record.moved.map(\.original))
            if !record.moved.isEmpty {
                handMoves.append(record)
                services.sounds.play(.cleaned)
            }
            if let first = record.refused.first { failure = "\(Paths.tilde(first.path)) stayed: \(first.reason)." }
            moved = record
        case .failure(let error): failure = error.localizedDescription
        }
        await refreshUndoable()
        return moved
    }

    /// The Trash rule (Rules/poo/system.toml, junk.trash) lists each thing in the Trash for review. It is thrown away
    /// already: never offered, never in a plan or a total on Clean. Only its size is kept, for its own row.
    nonisolated static func inTrash(_ item: Item) -> Bool { CleanPlanner.inTrash(item) }

    /// What one-click Clean takes, made once for the app and `clm` (CleanPlanner). Reads the ignore list: call it off the main actor.
    private var planner: @Sendable () -> CleanPlanner {
        let rule = services.oldProjects, ignore = services.ignore, folders = services.trash.folders
        return { CleanPlanner(oldProjects: rule, ignore: ignore.list(), trashFolders: folders) }
    }

    /// Items in a temporary folder that is not this account's own. The remover refuses them as outside the home folder, so
    /// Clean never counts or lists them: never show what Clean cannot take.
    nonisolated static func cannotTake(_ item: Item) -> Bool { CleanPlanner.cannotTake(item) }

    /// What the scan found, without the Trash and what Clean cannot take.
    var cleanSees: [Item] { report?.items.filter { !Self.inTrash($0) && !Self.cannotTake($0) } ?? [] }

    /// Kept, as the storage bar counts it (the startup disk only), and the plain reason for the largest share of it.
    /// Nil before a plan exists, or when nothing is kept.
    var heldBack: HeldBack? {
        let kept = items(.kept).filter { $0.bytes > 0 && Disk.onStartupVolume($0.path) }
        var sums: [String: UInt64] = [:]
        for item in kept { sums[Self.hold(item), default: 0] += item.bytes }
        guard let most = sums.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }) else { return nil }
        return HeldBack(bytes: kept.reduce(0) { $0 + $1.bytes }, because: most.key, mixed: sums.count > 1)
    }

    /// "Kept 42 GB because you used it this week", or "Kept 52 GB, most because ..." when there is more than one reason.
    /// The number is Kept's own.
    var heldBackLine: String? {
        switch phase {
        case .found, .cleaning, .cleaned, .undoing, .undone: break
        default: return nil
        }
        guard let heldBack else { return nil }
        return heldBack.mixed
            ? L10n.t("Kept %@, most because %@", heldBack.bytes.bytesText, heldBack.because)
            : L10n.t("Kept %@ because %@", heldBack.bytes.bytesText, heldBack.because)
    }

    var canShowDetails: Bool {
        guard report != nil, plan != nil else { return false }
        switch phase {
        case .found, .cleaning, .cleaned, .undoing, .undone: return true
        default: return false
        }
    }

    var offersEarlierUndo: Bool {
        if case .found = phase, undoable != nil { return true }
        return false
    }

    /// Why this item is not in the one number.
    nonisolated static func hold(_ item: Item) -> String {
        if item.isProjectDependency { return L10n.t("a project still uses it") }
        switch item.tier {
        case .hot:
            if case .open = item.projectHold { return L10n.t("it is open in a terminal or app") }
            if item.reasons.contains(where: { $0.localizedCaseInsensitiveContains("running") }) { return L10n.t("an app is using it") }
            return L10n.t("you used it in the last hour")
        case .warm:
            switch item.projectHold {
            case .unchecked, .unsure: return L10n.t("LightMac could not check what has it open")
            case .worktree, .open: return L10n.t("it is open in a terminal or app")
            case .uncommitted: return L10n.t("a project still uses it")
            case nil: break
            }
            return L10n.t("you used it this week")
        case .review: return L10n.t("you should look at it first")
        case .protected: return L10n.t("it is yours")
        case .junk, .cold, .idle: return L10n.t("it was not safe to move")
        }
    }

    /// The first screen: what the last scan saved, at once, before any disk work.
    func showPrevious() async {
        guard report == nil, previous == nil else { return }
        let last = services.lastReport
        let saved = await Background.run { last() }
        if report == nil { previous = saved }
        if undoneSeen == nil { undoneSeen = await undoneNow() }
        await refreshUndoable()
    }

    var scanLine: String {
        if case .planning = phase { return L10n.t("Checking what can be cleaned") }
        switch progress?.stage {
        case nil, .searching: return L10n.t("Looking for your projects")
        case .projects(let done, let total): return L10n.t("Checking your projects, %lld of %lld", done, total)
        case .measuring: return L10n.t("Adding up sizes, %@", L10n.folders(progress?.foldersRead ?? 0))
        }
    }

    /// How far the part that can be counted is, or nil when the end is not known.
    var scanFraction: Double? {
        guard case .scanning = phase, case .projects(let done, let total) = progress?.stage, total > 0 else { return nil }
        return Double(done) / Double(total)
    }

    /// What the scan has added up so far, or nil before it adds anything.
    var bytesSoFar: UInt64? { progress?.stage == .measuring ? progress?.bytesFound : nil }

    func scan() async {
        guard !isBusy else { return }
        // A new result opens whole: an old search would hide part of what Clean takes.
        listSearch = ""
        if let problem = services.rulesProblem {
            failure = problem
            return
        }
        phase = .scanning
        progress = nil
        failure = nil
        await waitForBackground?()
        // Progress arrives off the main actor; the stream keeps it in order and ends before the report lands.
        let (updates, sink) = AsyncStream<ScanProgress>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let scanForClean = services.scanForClean
        let run = Task.detached {
            defer { sink.finish() }
            return await scanForClean { sink.yield($0) }
        }
        for await update in updates { progress = update }
        let before = report ?? previous
        let scan = await run.value
        // The reports stay whole: Analyze, System Data and Ask read them. Clean's own lists leave the Trash out.
        trashBytes = scan.all.items.filter(Self.inTrash).reduce(0) { $0 + $1.bytes }
        let readDisk = readDisk
        disk = await Background.run { readDisk() }
        report = scan.report
        everything = scan.all
        earlier = before
        let now = scan.report
        // What an undo put back since is bigger again, but it did not grow. `Removals` counts the app's own undos, also those
        // that only half worked; the journal tells of one made with `clm`.
        let undone = await undoneNow()
        let putBack = removals.undos != undosSeen || !undone.isSubset(of: undoneSeen ?? undone)
        (undosSeen, undoneSeen) = (removals.undos, undone)
        growth = putBack ? nil : await Background.run { before.flatMap { Growth.most(from: $0, to: now) } }
        if let report { onScanned?(report) }
        phase = .planning
        // Clean's own plan is junk, cold and idle only (AGENTS.md); the recently used rows are added beside it and judged
        // again before they move (`CleanModel+Recent`). The remover checks again.
        // Planned from this same scan, so the user waits once.
        // A project's dependencies have their own screen and button. Only an old project's are part of this plan,
        // and only junk, cold or idle like the rest: untouched for months, not open, nothing changed since the install (OldProjects).
        let all = await removals.exclusive { await scan.plan(.idle) }
        let planner = planner
        let made = await Background.run { planner().plan(all) }
        // The remover plans from its own scan, Trash included. Clean moves only what it showed (see clean()).
        (planned, oldProjects) = (made.plan, made.projects)
        previous = nil
        // What Deep Clean would not select starts unticked here too.
        unticked = recentOffShown
        installersLeftOut = []
        optionalPicks = []
        movedByHand = []
        handMoves = []
        reviewed = nil
        await refreshUndoable()
        phase = .found
        onFound?(chosenBytes)
        services.analytics.track(.scanFinished(foundBytes: chosenBytes))
    }

    #if DEBUG
        /// Screenshots only (`CLM_DEMO=cleaning`): the page as it stands mid-clean, without moving anything.
        func showCleaning(_ progress: CleanProgress) {
            phase = .cleaning
            cleanProgress = progress
        }
    #endif

    /// Plans again, then moves only what the user saw: another screen's plan may have replaced the
    /// remover's approvals since, and a new plan must never move more than the number on screen.
    /// The Trash is emptied only when the setting is on and `emptyTrashConfirmed` carries the user's yes
    /// from the dialog; `clean()` alone never empties it. `only` narrows it to one screen's items, like the AI tools.
    /// `showsDay`: the caller's result page says when it leaves the Trash. Only then does it (`AppSettings.willExpire`).
    func clean(emptyTrashConfirmed: Bool = false, only: Set<String>? = nil, showsDay: Bool = false) async {
        let chosen = chosen.filter { only?.contains($0.path) ?? true }
        guard case .found = phase, !chosen.isEmpty else {
            // A yes to the question about the Trash is never dropped in silence.
            if emptyTrashConfirmed { failure = L10n.t("Nothing moved because the list changed. Check it and click Clean again.") }
            return
        }
        let leftBehind = Set((plan?.items ?? []).map(\.path)).subtracting(chosen.map(\.path))
        // Recently used rows the user kept ticked: judged again from a scan made now, like Deep Clean's own move.
        let rows = Set(recentRows.map(\.path))
        let asked = recent.filter { offer in chosen.contains { $0.path == offer.path && rows.contains($0.path) } }
        let xcodeIsOpen = xcodeIsOpen, home = home, open = Set(recentOff.keys)
        phase = .cleaning
        cleanProgress = .checking
        await waitForBackground?()
        // Plan and execute as one step: no other screen may plan in between.
        let outcome: Result<RemovalRecord, Error>? = await removals.exclusive {
            // The old-project rule is asked again: a project opened since the scan stays.
            let planner = planner
            let all: RemovalPlan, recheck: RecentCheck
            if asked.isEmpty {
                (all, recheck) = (await services.planClean(.idle), RecentCheck())
            } else {
                // One scan and one plan for both, so the remover approves Clean's items and these rows together.
                (all, recheck) = await Self.planWithRecent(asked, services: services, xcodeIsOpen: xcodeIsOpen, home: home)
            }
            let made = await Background.run { planner().plan(all) }
            let fresh = made.plan, oldFolders = made.oldFolders
            let seen = Set(chosen.map(\.path)).subtracting(rows)
            let recentGoing = all.items.filter { Self.mayTakeRecent($0, recheck) }
            // Refusals the user cares about: what was on screen and stays. Everything else the scan knows
            // was never going to move.
            let going = RemovalPlan(
                // The new plan can name a folder around something left out on screen: that folder stays too.
                items: Self.without(leftBehind, fresh.items.filter { seen.contains($0.path) } + recentGoing, open: open),
                refused: fresh.refused.filter { seen.contains($0.path) } + recheck.refused
                    + all.refused.filter { recheck.named.contains($0.path) })
            // Never trust the plan blindly: one click may only take junk, cold and idle (AGENTS.md), a project's
            // dependencies only when the rule still calls the project old, and a recently used row only as checked now.
            guard
                going.items.allSatisfy({
                    $0.oneClick || ($0.tier.autoCleanable && oldFolders.contains($0.path)) || Self.mayTakeRecent($0, recheck)
                })
            else { return nil }
            // The remover tells each move from its own thread; the stream keeps the order and only the newest counts.
            let total = going.items.reduce(0) { $0 + $1.bytes }
            cleanProgress = .moving(moved: 0, total: total)
            let (told, tell) = AsyncStream.makeStream(of: UInt64.self, bufferingPolicy: .bufferingNewest(1))
            let shows = Task { for await moved in told { cleanProgress = .moving(moved: min(moved, total), total: total) } }
            let result: Result<RemovalRecord, Error>
            do { result = .success(try await services.remover.execute(going) { tell.yield($0) }) } catch { result = .failure(error) }
            tell.finish()
            await shows.value
            return result
        }
        switch outcome {
        case nil:
            failure = L10n.t("The list included items Clean never takes on its own, so nothing moved.")
            phase = .found
        case .failure(let error):
            failure = error.plainText
            phase = .found
        case .success(var record):
            // What this fresh look no longer offered stayed too, and says so.
            let told = Set(record.refused.map(\.path)), moved = Set(record.moved.map(\.original))
            record.refused += chosen.filter { !told.contains($0.path) && !Paths.isIn(moved, $0.path) }
                .map { Refusal(path: $0.path, reason: L10n.t("no longer on the list when Clean checked again. Scan to see why.")) }
            trashEmptied = false
            trashFreed = nil
            if settings.emptyTrashWhenCleaning, emptyTrashConfirmed, !record.moved.isEmpty {
                let trash = services.trash, id = record.id
                // What LightMac moved in the last days (Analyze, Uninstall, an earlier clean) keeps its Undo: the Trash
                // is kept whole then, since Finder can only empty all of it. The executor checks this again.
                let recent = await Background.run { trash.recent(id) }
                let emptied =
                    recent > 0
                    ? nil
                    : await Background.run {
                        Result { try trash.empty(TrashPolicy(emptyWhenCleaning: true, afterClean: id), emptyTrashConfirmed) }
                    }
                switch emptied {
                case nil:
                    failure = L10n.t(
                        "The Trash was not emptied: it holds %@ LightMac moved in the last 7 days, and Undo still works for them.",
                        itemCount(recent))
                case .success(nil): trashEmptied = true
                case .success(let why?): failure = L10n.t("Couldn’t empty the Trash: %@. Items you cleaned may still be in the Trash.", why)
                case .failure(let error):
                    failure = L10n.t(
                        "Couldn’t empty the Trash: %@. Items you cleaned may still be in the Trash.",
                        error.plainText)
                }
            }
            // Its page shows the day it leaves the Trash.
            if showsDay, !trashEmptied { settings.willExpire(record) }
            let held = (everything ?? report)?.items.filter { !Self.inTrash($0) && !Self.cannotTake($0) } ?? []
            // NSWorkspace's list is read on the main thread, where its run loop keeps it current.
            let apps = runningApps(), taken = Set(record.moved.map(\.original))
            quitHint = await Background.run { QuitHint.best(held, maxTier: .idle, apps: apps, taken: taken) }
            phase = .cleaned(record)
            if !record.moved.isEmpty { await onCleaned?(record) }
            await refreshUndoable()
        }
    }

    /// Empties the whole Trash after the user said yes to "Empty the Trash?". Undo stops for everything moved before.
    /// Returns what happened; a result that did not empty everything is for the page to say.
    @discardableResult
    func emptyTrash(confirmed: Bool) async -> TrashEmptyResult {
        let result = await removals.emptyTrash(services.trash, confirmed: confirmed)
        switch result {
        case .notConfirmed, .busy, .failed: break
        case .freed(let bytes), .partly(let bytes, _):
            trashEmptied = true
            trashFreed = bytes
        }
        await refreshUndoable()
        return result
    }

    /// An undo that could not put everything back can be tried again.
    var canRetryUndo: Bool {
        if case .undone(_, let result) = phase { return !result.failed.isEmpty }
        return false
    }

    /// Undoes the clean on screen, or after a rescan the latest removal still in the journal.
    func undo() async {
        // Never while the Trash is emptied: what Undo would put back may be gone the next moment.
        guard !removals.emptying else { return }
        let record: RemovalRecord
        var back: Set<String> = []
        if case .cleaned(let shown) = phase, !trashEmptied {
            record = shown
        } else if case .undone(let shown, let last) = phase, !last.failed.isEmpty {
            record = shown
            back = Set(last.restored)
        } else if !isBusy, let last = undoable {
            record = last
        } else {
            return
        }
        guard removals.mayUndo(record) else { return }
        let before = phase
        var left = record
        left.moved.removeAll { back.contains($0.original) }
        phase = .undoing(left)
        do {
            // The latest removal in the journal can be an uninstall: put back by the remover that may reach a Caskroom.
            let result = try await removals.undo(record.id, with: services.uninstallRemover)
            // The screen tells the whole story of this clean; the totals hear only of what came back now.
            phase = .undone(
                record, UndoResult(restored: record.moved.map(\.original).filter(back.contains) + result.restored, failed: result.failed))
            let now = Set(result.restored)
            left.moved.removeAll { !now.contains($0.original) }
            if !left.moved.isEmpty { onUndone?(left) }
        } catch {
            failure = error.localizedDescription
            phase = before
        }
        await refreshUndoable()
    }

    /// Reads the journal off the main actor. Only a removal that is not undone and still has items in the
    /// Trash can be offered; a clean shown here that was undone on another screen stops offering Undo.
    func refreshUndoable() async {
        await onHistory?()
        let remover = services.remover, stillInTrash = services.stillInTrash
        let history = await Background.run { remover.history() }
        freedThisWeek = Self.freed(history, since: Date().addingTimeInterval(-7 * 86_400))
        hasHistory = history.contains { !($0.undone && WelcomeModel.isTrial($0)) }
        // Newest first, whatever order the remover keeps its history in.
        let newest = history.filter { !$0.undone && !$0.moved.isEmpty && removals.mayUndo($0) }.max { $0.date < $1.date }
        var offer = newest
        if let n = newest, !(await Background.run { stillInTrash(n) }) { offer = nil }
        undoable = offer
        // A hand move undone elsewhere (the main Undo, History): its items are back in the list, and the deck's own
        // Undo has nothing left to put back.
        let live = Set(history.filter { !$0.undone }.map(\.id))
        for record in handMoves where !live.contains(record.id) { movedByHand.subtract(record.moved.map(\.original)) }
        handMoves.removeAll { !live.contains($0.id) }
        if let shown = reviewed, !live.contains(shown.id) { reviewed = nil }
        let trash = services.trash
        if let total = await Background.run({ trash.usage().total }) { trashBytes = total }
        trashRecent = await Background.run { trash.recent(nil) }
        if case .cleaned(let shown) = phase, !trashEmptied {
            if history.first(where: { $0.id == shown.id })?.undone == true {
                phase = .idle
            } else if !(await Background.run { stillInTrash(shown) }) {
                trashEmptied = true
            }
        }
    }
}

extension CleanModel {
    /// Bytes moved since `start` and not put back.
    nonisolated static func freed(_ history: [RemovalRecord], since start: Date) -> UInt64 {
        history.filter { !$0.undone && $0.date >= start }.reduce(0) { $0 + $1.bytes }
    }
}

struct CostGroup: Identifiable {
    struct Row: Identifiable, Equatable {
        var id: String { path }
        /// The path as stored, for Reveal and for the ignore list.
        var path: String
        var name: String
        var shownPath: String
        var why: String
        var size: String
    }

    static let order: [Cost] = [.none, .rebuild, .redownload, .data]

    var cost: Cost
    var items: [Item]
    var id: String { cost.rawValue }
    var bytes: UInt64 { items.reduce(0) { $0 + $1.bytes } }
    var size: String { bytes.bytesText }
    var countTitle: String { L10n.t("Show %@", itemCount(items.count)) }

    var title: String {
        switch cost {
        case .none: L10n.t("Made again by apps")
        case .rebuild: L10n.t("Rebuilds on the next build")
        case .redownload: L10n.t("Downloads again when needed")
        case .data: L10n.t("Only Undo brings these back")
        }
    }

    var about: String {
        switch cost {
        case .none: L10n.t("Logs, temporary files and caches that apps fill again by themselves.")
        case .rebuild: L10n.t("Build output of your projects. The next build takes longer once, then it is all back.")
        case .redownload:
            L10n.t("Copies of things that live online: packages, simulators, installers. The tool that needs one downloads it again.")
        case .data: L10n.t("Nothing makes these again. They go to the Trash.")
        }
    }

    var rows: [Row] {
        items.map { item in
            var why = item.reasons.joined(separator: ", ")
            if let back = item.rebuild { why += (why.isEmpty ? "" : ". ") + L10n.t("To get it back: %@", back) }
            return Row(path: item.path, name: item.name, shownPath: Paths.tilde(item.path), why: why, size: item.bytes.bytesText)
        }
    }
}

struct HeldBack: Equatable {
    var bytes: UInt64
    var because: String
    /// More than one reason: `because` is the largest share's.
    var mixed: Bool
}

enum DetailsFilter: String, CaseIterable, Identifiable {
    case clean, review, kept
    var id: Self { self }
    var title: String {
        switch self {
        case .clean: L10n.t("Ready to clean")
        case .review: L10n.t("You could also remove")
        case .kept: L10n.t("Left alone")
        }
    }
}

/// One pill of Results: the three lists, and More — the side features, old projects and the Trash, one click away.
enum ResultsPill: CaseIterable, Hashable {
    case clean, review, kept, more

    init(filter: DetailsFilter) {
        switch filter {
        case .clean: self = .clean
        case .review: self = .review
        case .kept: self = .kept
        }
    }

    /// The list behind the pill, nil for More.
    var filter: DetailsFilter? {
        switch self {
        case .clean: .clean
        case .review: .review
        case .kept: .kept
        case .more: nil
        }
    }

    /// The pill's own short name: the list keeps its fuller title in its head.
    var title: String {
        switch self {
        case .clean: L10n.t("Ready to clean")
        case .review: L10n.t("Optional")
        case .kept: L10n.t("Left alone")
        case .more: L10n.t("Other")
        }
    }
}
