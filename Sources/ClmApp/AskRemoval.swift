import CleanKit
import Observation
import SwiftUI

/// Moving items of an Ask answer to the Trash. The person ticks, presses and says yes; the answer's words never do.
/// Every press starts from a new scan, not from the numbers in the answer, and only the paths the question listed can
/// move. They go through the same remover as every other hand pick, with its refusals, history and Undo.
@MainActor @Observable
final class AskRemoval {
    struct Removal: Identifiable {
        var id: String { record.id }
        var turn: Int
        var record: RemovalRecord
        var undone = false
        /// The Trash was emptied since, so there is nothing to put back.
        var gone = false
    }

    enum Work: Equatable {
        case checking(Int), moving(Int), undoing(Int)
        var turn: Int {
            switch self {
            case .checking(let t), .moving(let t), .undoing(let t): t
            }
        }
    }

    /// Bytes moved so far of the bytes going, while the remover runs.
    struct Moving: Equatable {
        var moved: UInt64
        var total: UInt64
    }

    private(set) var ticked: [Int: Set<String>] = [:]
    private(set) var work: Work?
    /// The fresh scan `look` is taking, as it comes in: the toast and the turn's own line read it while it runs.
    private(set) var scanProgress: ScanProgress?
    /// The move in `carryOut`, as the remover reports it. Nil before the first byte and after.
    private(set) var moveProgress: Moving?
    private(set) var removals: [Removal] = []
    var question: ListedQuestion?
    var failure: String?
    /// Answers whose removal stopped partway: the history knows what moved before that.
    private(set) var interrupted: Set<Int> = []
    /// What the ignore list keeps, by path, with the reason: no button on those rows.
    private(set) var ignored: [String: String] = [:]
    @ObservationIgnored private var shown: [String: [String]] = [:]

    @ObservationIgnored var othersBusy: @MainActor () -> Bool = { false }
    /// Two scans never run at once: waits for the menu bar helper's.
    @ObservationIgnored var waitForBackground: (@MainActor () async -> Void)?

    private let services: Services
    static let name = "ask"
    private let shared: Removals
    init(services: Services, shared: Removals) {
        self.services = services
        self.shared = shared
    }

    var isBusy: Bool { isHeld || othersBusy() }
    /// Something started from an answer is not settled, so the conversation has to stay.
    var isHeld: Bool { work != nil || question != nil }

    /// This turn's removal work is running: its button stays white and turns, never greys as if off.
    func isWorking(in turn: AskModel.Turn) -> Bool { work?.turn == turn.id }

    /// What the running work is doing now, in the words Clean's scan uses: the folders read, the projects
    /// checked, the bytes moved of the bytes going. Nil when nothing runs. Before the scan reports anything
    /// (waiting at the gate, or checked and not yet moving), the words say so without a number.
    var busyLine: String? {
        guard let work else { return nil }
        switch work {
        case .undoing: return L10n.t("Putting back")
        case .checking, .moving:
            if case .moving = work, let moveProgress {
                return L10n.t(
                    "Moving %@",
                    "\(min(moveProgress.moved, moveProgress.total).bytesText) of \(moveProgress.total.bytesText)")
            }
            return scanProgress.map(Self.scanLine) ?? L10n.t("Checking each one again, then moving")
        }
    }

    /// One scan update in words, as `CleanModel.scanLine` says it: searching, projects one by one, then sizes.
    static func scanLine(_ progress: ScanProgress) -> String {
        switch progress.stage {
        case .searching: return L10n.t("Looking for your projects")
        case .projects(let done, let total): return L10n.t("Checking your projects, %lld of %lld", done, total)
        case .measuring: return L10n.t("Adding up sizes, %@", L10n.folders(progress.foldersRead))
        }
    }

    // MARK: What a row offers

    /// Why an item has no button, or nil when the person may pick it. From its tier and its place, nothing else.
    nonisolated static func keeps(_ item: AskItem) -> String? {
        if DependencyGroup.isDependencyFolder(item.path) { return "Project dependencies go from their own list in Clean" }
        return reason(item.verdict)
    }

    /// Why a whole verdict has no button. Its group's header says it already, so a row of that group leaves it out.
    nonisolated static func reason(_ verdict: AskVerdict) -> String? {
        switch verdict {
        case .safe, .decide: nil
        case .inUse: "In use"
        case .keep: "Never removed by LightMac"
        }
    }

    /// The same, with what the ignore list says.
    func stays(_ item: AskItem) -> String? { Self.keeps(item) ?? ignored[item.path] }

    /// An answer lists these: reads what the ignore list says about them, before they show.
    func know(_ items: [AskItem], in report: Report?) async {
        let paths = Set(items.map(\.path))
        for path in paths { shown[path] = [] }
        for item in report?.items ?? [] where paths.contains(item.path) { shown[item.path] = item.reasons }
        await readIgnored()
    }

    private func readIgnored() async {
        let shown = shown, store = services.ignore
        ignored = await Background.run {
            let list = store.list()
            return Dictionary(
                uniqueKeysWithValues: shown.compactMap { path, reasons in list.refusal(path: path, reasons: reasons).map { (path, $0) } })
        }
    }

    /// Waits until nothing is checked or moved from here: two scans never run at once.
    func idle() async { await shared.idle(Self.name) }

    /// It went to the Trash from an answer and is still there.
    func isMoved(_ path: String) -> Bool {
        removals.contains {
            !$0.undone && !$0.gone && $0.record.moved.contains { path == $0.original || path.hasPrefix($0.original + "/") }
        }
    }

    func canPick(_ item: AskItem) -> Bool { stays(item) == nil && !isMoved(item.path) }

    func isTicked(_ path: String, in turn: AskModel.Turn) -> Bool { ticked[turn.id]?.contains(path) == true }

    func tick(_ item: AskItem, in turn: AskModel.Turn) {
        guard canPick(item), turn.items.contains(item), !isHeld else { return }
        ticked[turn.id, default: []].formSymmetricDifference([item.path])
    }

    /// What "Select all" covers: the safe items that can be picked. What needs a decision is ticked one by one, never in bulk.
    func selectable(in turn: AskModel.Turn) -> [AskItem] { turn.items.filter { $0.verdict == .safe && canPick($0) } }

    func allSelected(in turn: AskModel.Turn) -> Bool {
        let all = selectable(in: turn)
        return !all.isEmpty && all.allSatisfy { isTicked($0.path, in: turn) }
    }

    /// Ticks every safe item of the answer, or unticks them when all are ticked. Other ticks stay as they are.
    func selectAll(in turn: AskModel.Turn) {
        guard !isHeld else { return }
        let paths = Set(selectable(in: turn).map(\.path))
        if allSelected(in: turn) { ticked[turn.id, default: []].subtract(paths) } else { ticked[turn.id, default: []].formUnion(paths) }
    }

    /// A new answer's safe list, ticked to start with, as Clean's own list is. Only `.safe` items (tiers junk, cold,
    /// idle: `Tier.autoCleanable`) that can be picked; what needs a decision is never ticked for the person.
    func preselect(_ items: [AskItem], turn: Int) {
        guard !isHeld else { return }
        let safe = items.filter { $0.verdict == .safe && canPick($0) }.map(\.path)
        guard !safe.isEmpty else { return }
        ticked[turn, default: []].formUnion(safe)
    }

    /// The ticked safe items.
    func chosenSafe(in turn: AskModel.Turn) -> [AskItem] { chosen(in: turn).filter { $0.verdict == .safe } }

    func chosen(in turn: AskModel.Turn) -> [AskItem] { turn.items.filter { isTicked($0.path, in: turn) && canPick($0) } }

    /// "2 selected, 82.1 GB".
    func chosenLine(in turn: AskModel.Turn) -> String {
        let items = chosen(in: turn)
        return items.isEmpty ? "Nothing is selected" : "\(items.count) selected, \(items.reduce(0) { $0 + $1.bytes }.bytesText)"
    }

    // MARK: The press

    /// Looks at the items again and asks. Nothing moves here.
    func ask(_ items: [AskItem], in turn: AskModel.Turn) async {
        let items = items.filter { canPick($0) && turn.items.contains($0) }
        guard !isBusy, !items.isEmpty else { return }
        work = .checking(turn.id)
        await waitForBackground?()
        let (plan, _) = await shared.exclusive(name: Self.name) {
            // Cleared before the gate lets a waiter go, or `Removals.idle` would wait forever.
            defer { work = nil }
            return await look(items)
        }
        question = question(plan, in: turn.id)
    }

    /// The scan for the look, with each update kept as it arrives instead of thrown away: a full scan is
    /// the long wait after Clean is pressed, and the page should say how far it has got. Progress arrives
    /// off the main actor; the stream keeps it in order and ends before the items land, as Clean's scan does.
    private func scanFresh() async -> [Item] {
        let (updates, sink) = AsyncStream<ScanProgress>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let scanForClean = services.scanForClean
        let run = Task.detached {
            defer { sink.finish() }
            return await scanForClean { sink.yield($0) }
        }
        for await update in updates { scanProgress = update }
        return await run.value.all.items
    }

    /// A new scan, and the remover's plan for exactly `items`. The caller holds the gate.
    private func look(_ items: [AskItem]) async -> (plan: RemovalPlan, fresh: [Item]) {
        // The scan is the wait: its progress stands until the look is done, then clears with the work.
        defer { scanProgress = nil }
        if let why = services.rulesProblem {
            return (RemovalPlan(items: [], refused: items.map { Refusal(path: $0.path, reason: why) }), [])
        }
        let fresh = await scanFresh()
        // A pick lets a `review` item through, and that is all an ignored path inside makes of a folder.
        let ignore = services.ignore
        let (found, changed) = Self.going(items, fresh: fresh)
        let (allowed, ignored) = await Background.run { ignore.list().allowed(found) }
        // Project dependencies go from their own list, with its own checks: never along with a folder around them.
        let dependencies = fresh.map(\.path).filter(DependencyGroup.isDependencyFolder)
        var going: [Item] = []
        var refused = changed + ignored
        for item in allowed {
            if dependencies.contains(where: { $0.hasPrefix(item.path + "/") }) {
                refused.append(Refusal(path: item.path, reason: "holds project dependencies, which have their own list in Clean"))
            } else {
                going.append(item)
            }
        }
        guard !going.isEmpty else { return (RemovalPlan(items: [], refused: refused), []) }
        let named = Set(going.map(\.path))
        // With everything the scan found inside them: a folder that holds something to keep stays whole.
        let inside = fresh.filter { item in !named.contains(item.path) && named.contains { item.path.hasPrefix($0 + "/") } }
        let remover = services.remover
        let all = going + inside
        let along = Item.partsGoing(with: going, in: inside)
        let plan = await Background.run { remover.plan(all, maxTier: .idle, picked: named.union(along)) }
        return (
            RemovalPlan(
                items: plan.items.filter { named.contains($0.path) },
                refused: refused + plan.refused.filter { named.contains($0.path) }), going
        )
    }

    nonisolated static func going(_ items: [AskItem], fresh: [Item]) -> (items: [Item], refused: [Refusal]) {
        let now = Dictionary(fresh.map { ($0.path, $0) }, uniquingKeysWith: { $0.tier > $1.tier ? $0 : $1 })
        var going: [Item] = []
        var refused: [Refusal] = []
        for item in items {
            let why: String?
            if let current = now[item.path] {
                let verdict = AskVerdict(current.tier)
                // A yes to something safe is not a yes to something that needs thought.
                why =
                    keeps(AskItem(current)) != nil
                    ? current.reasons.first ?? current.tier.meaning
                    : item.verdict == .safe && verdict == .decide ? "it needs your decision now. Ask again to see why" : nil
                if why == nil { going.append(current) }
            } else {
                why = "a new scan does not find it anymore"
            }
            if let why { refused.append(Refusal(path: item.path, reason: why)) }
        }
        return (going, refused)
    }

    private func question(_ plan: RemovalPlan, in turn: Int) -> ListedQuestion {
        guard !plan.items.isEmpty else {
            return .stayed(plan.refused, plan.refused.count == 1 ? "This stays where it is" : "These stay where they are")
        }
        let one = plan.items.count == 1 ? plan.items[0].name : itemCount(plan.items.count)
        var message =
            "\(plan.bytes.bytesText). The Trash holds \(plan.items.count == 1 ? "it" : "them") until you empty it, and Undo puts back what moved."
        if !plan.refused.isEmpty {
            message +=
                " Not included: " + plan.refused.map { "\(($0.path as NSString).lastPathComponent) (\($0.reason))" }.joined(separator: ", ")
                + "."
        }
        return ListedQuestion(
            title: "Move \(one) to the Trash?", message: message,
            rows: plan.items.map { .init(path: $0.path, note: "\($0.name). \(wayBack($0))", size: $0.bytes.bytesText) },
            button: "Move to Trash"
        ) {
            // Taken at once, so a second yes or a cleared chat cannot come between.
            if self.start(plan.items, in: turn) { Task { await self.carryOut(plan.items, in: turn) } }
        }
    }

    /// How to get an item back once the Trash is empty, from the scan or its rule.
    private func wayBack(_ item: Item) -> String {
        let rule = item.cost == .data ? nil : services.askRules.first { $0.id == item.rule }
        if let way = item.rebuild ?? rule?.rebuild, !way.isEmpty {
            return "To get it back: \(way)"
        }
        return switch item.cost {
        case .none: "It is made again as needed."
        case .rebuild: "It can be built again."
        case .redownload: "It can be downloaded again."
        case .data: "Only Undo or the Trash brings it back."
        }
    }

    /// After the yes. `named` is what the question listed: nothing else moves, and each is looked at once more.
    func move(_ named: [Item], in turn: Int) async {
        if start(named, in: turn) { await carryOut(named, in: turn) }
    }

    private func start(_ named: [Item], in turn: Int) -> Bool {
        // The sheet that asked may still be closing, so only work in progress stands in the way.
        guard work == nil, !named.isEmpty else { return false }
        guard !othersBusy() else {
            failure = "Nothing moved: LightMac is busy on another page. Try again when it is done."
            return false
        }
        work = .moving(turn)
        return true
    }

    private func carryOut(_ named: [Item], in turn: Int) async {
        defer { moveProgress = nil }
        // `work` clears inside the gate (it always runs its block); a clear out here could wipe the next press's.
        await waitForBackground?()
        do {
            let record: RemovalRecord = try await shared.exclusive(name: Self.name) {
                defer { work = nil }
                var (plan, fresh) = await look(named.map(AskItem.init))
                let asked = Dictionary(named.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
                let now = Dictionary(fresh.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
                let changed = plan.items.filter { item in
                    guard let before = asked[item.path], let after = now[item.path] else { return true }
                    return after.measure.newest > before.measure.newest || item.bytes > before.bytes
                }
                plan.items.removeAll { item in changed.contains { $0.path == item.path } }
                plan.refused += changed.map { Refusal(path: $0.path, reason: "it changed since you were asked") }
                // Nothing left to move: the remover is not asked, so its history holds no empty removal.
                guard !plan.items.isEmpty else {
                    return RemovalRecord(id: UUID().uuidString, date: Date(), moved: [], refused: plan.refused)
                }
                // The remover tells each move from its own thread; the stream keeps the order and only the newest counts.
                let total = plan.bytes
                moveProgress = Moving(moved: 0, total: total)
                let (told, tell) = AsyncStream.makeStream(of: UInt64.self, bufferingPolicy: .bufferingNewest(1))
                let shows = Task { for await moved in told { moveProgress = Moving(moved: min(moved, total), total: total) } }
                let moving: Result<RemovalRecord, Error>
                do { moving = .success(try await services.remover.execute(plan) { tell.yield($0) }) } catch { moving = .failure(error) }
                tell.finish()
                await shows.value
                return try moving.get()
            }
            removals.append(Removal(turn: turn, record: record))
            ticked[turn]?.subtract(named.map(\.path))
            AccessibilityNotification.Announcement(Self.line(removals[removals.count - 1])).post()
        } catch {
            // Some of it may be in the Trash already: the history is written before each move.
            interrupted.insert(turn)
            failure =
                "Stopped partway. Some items may have moved. History shows what moved before that, with Undo. (\(error.localizedDescription))"
        }
    }

    // MARK: After it

    func removals(in turn: AskModel.Turn) -> [Removal] { removals.filter { $0.turn == turn.id } }

    nonisolated static func line(_ removal: Removal) -> String {
        let moved = removal.record.moved
        if moved.isEmpty { return "Nothing moved" }
        if removal.undone { return "Put back" }
        return "\(itemCount(moved.count)) moved to the Trash, \(removal.record.bytes.bytesText)"
    }

    func canUndo(_ removal: Removal) -> Bool { !removal.undone && !removal.gone && !removal.record.moved.isEmpty }

    func undo(_ removal: Removal) async {
        guard !isBusy, let i = removals.firstIndex(where: { $0.id == removal.id }), canUndo(removals[i]) else { return }
        work = .undoing(removal.turn)
        do {
            // Cleared at the end of the gate, never out here: that could wipe the next press's.
            let result = try await shared.undo(removal.id, with: services.remover, name: Self.name) { work = nil }
            if result.failed.isEmpty {
                removals[i].undone = true
            } else {
                // What came back is no longer in the Trash; the rest can be tried again.
                removals[i].record.moved.removeAll { result.restored.contains($0.original) }
                question = .stayed(result.failed, "Some items could not go back")
            }
        } catch {
            failure = error.localizedDescription
        }
    }

    func showStayed(_ removal: Removal) {
        guard !isHeld else { return }
        question = .stayed(removal.record.refused, "What stayed where it was")
    }

    /// History can undo a removal too, and the Trash can be emptied: the answers say what is true now.
    func refresh() async {
        if !shown.isEmpty { await readIgnored() }
        guard !removals.isEmpty, work == nil else { return }
        let remover = services.remover, stillInTrash = services.stillInTrash
        let open = removals.filter { canUndo($0) }.map(\.record)
        let (undone, gone) = await Background.run {
            (Set(remover.history().filter(\.undone).map(\.id)), Set(open.filter { !stillInTrash($0) }.map(\.id)))
        }
        for i in removals.indices {
            if undone.contains(removals[i].id) { removals[i].undone = true }
            if gone.contains(removals[i].id) { removals[i].gone = true }
        }
    }
}
