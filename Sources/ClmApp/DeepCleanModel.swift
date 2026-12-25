import CleanKit
import Foundation
import Observation

/// Deep Clean: the second, quieter offer on Clean. It always asks with the whole list first, moves only rows that
/// list named, and goes through the same remover, Trash and journal as Clean.
@MainActor @Observable
final class DeepCleanModel {
    private(set) var offers: [DeepClean.Offer] = []
    /// Would be offered, but the ignore list keeps them. The question names them, with the reason and no checkbox.
    private(set) var ignored: [(offer: DeepClean.Offer, why: String)] = []
    private(set) var working = false
    /// What this row moved, until the next scan.
    private(set) var record: RemovalRecord?
    /// Read when a scan ends and again for the question: while Xcode is open, its folders do not start ticked.
    private var xcodeIsOpen = false
    /// What an undo did put back, when it could not put back everything.
    private var back: Set<String> = []
    /// What an undo could not put back.
    private(set) var notBack: [Refusal] = []
    /// The Trash was emptied since: there is nothing left to put back.
    private(set) var trashEmptied = false
    var question: ListedQuestion?
    var failure: String?
    /// Something moved or came back: Clean reads the journal again.
    @ObservationIgnored var onChange: (() async -> Void)?
    /// Returns once no other scan runs. Two at once would both write the index.
    @ObservationIgnored var waitForScans: (() async -> Void)?

    /// What the user took out of Clean's list. A folder that holds one of them does not start ticked here either.
    @ObservationIgnored var leftOutOfClean: () -> Set<String> = { [] }
    @ObservationIgnored var readXcodeIsOpen: () -> Bool = { false }
    /// The setting "Empty the Trash after each clean": the next Clean then ends this Undo.
    @ObservationIgnored var cleanEmptiesTrash: () -> Bool = { false }

    private let services: Services
    private let removals: Removals
    private let home: String
    init(services: Services, removals: Removals, home: String = Paths.home) {
        self.services = services
        self.removals = removals
        self.home = home
    }

    // MARK: What the row says

    /// Why a row does not start ticked, or nil.
    private func unselected(_ offer: DeepClean.Offer) -> String? {
        if let hard = offer.hard { return hard }
        if let left = leftOutOfClean().filter({ $0 == offer.path || $0.hasPrefix(offer.path + "/") }).min() {
            return "Not selected: holds \(Paths.tilde(left)), which you left out of Clean"
        }
        return xcodeIsOpen && offer.isXcodes ? "Not selected: Xcode is open and may need it" : nil
    }

    /// What the rows that start ticked add to Clean's own number. What Clean takes by itself is not counted again.
    var bytes: UInt64 { offers.filter { unselected($0) == nil }.reduce(0) { $0 + $1.bytes - $1.alsoInClean } }
    var allBytes: UInt64 { offers.filter { unselected($0) == nil }.reduce(0) { $0 + $1.bytes } }
    /// The rows that start ticked. Only these are Deep Clean's in the numbers on screen; the others stay where they
    /// were counted before, in Clean's number or in Kept.
    var selectedPaths: Set<String> { Set(offers.filter { unselected($0) == nil }.map(\.path)) }
    var isWorthIt: Bool { bytes >= DeepClean.floor }
    /// What Clean lists ticked among its own rows: the offers that start ticked here, before anything Clean's ticks say.
    var startsTicked: [DeepClean.Offer] { DeepClean.ticked(offers, xcodeIsOpen: xcodeIsOpen) }
    /// The other offers, with why each does not start ticked.
    var startsUnticked: [String: String] {
        Dictionary(
            offers.filter { !startsTicked.contains($0) }.map { ($0.path, $0.hard ?? "Not selected: Xcode is open and may need it") },
            uniquingKeysWith: { a, _ in a })
    }

    /// `nothingElse`: Clean has nothing to take, and "nothing to clean" alone would sound like a clean Mac.
    func title(nothingElse: Bool) -> String {
        nothingElse ? "\(bytes.bytesText) can still go to the Trash" : "\(bytes.bytesText) more, used recently"
    }

    func note(nothingElse: Bool) -> String {
        nothingElse
            ? L10n.t("Used recently, so Clean leaves it. Rebuilt or downloaded again when needed, so the next build or start is slower.")
            : L10n.t("Rebuilt or downloaded again when needed, so the next build or start is slower.")
    }

    var resultTitle: String {
        guard let record else { return "" }
        if record.moved.isEmpty { return L10n.t("Nothing moved") }
        let gone = record.moved.filter { !back.contains($0.original) }.reduce(UInt64(0)) { $0 + $1.bytes }.bytesText
        return trashEmptied ? L10n.t("%@ freed", gone) : L10n.t("%@ more in the Trash", gone)
    }

    var resultNote: String {
        guard let record else { return "" }
        if record.moved.isEmpty { return "Everything is where it was." }
        return trashEmptied ? "The Trash was emptied." : "Empty the Trash to get the space. \(untilWhen)"
    }

    private var untilWhen: String {
        cleanEmptiesTrash()
            ? "The next Clean empties it too, and Undo works only until then." : "Until then, Undo puts everything back."
    }

    var canUndo: Bool { !trashEmptied && record?.moved.isEmpty == false }

    /// What is in the Trash now and no longer where the last scan saw it.
    var taken: Set<String> { Set(record?.moved.map(\.original) ?? []).subtracting(back) }

    // MARK: A scan ended

    func adopt(_ items: [Item]) {
        offers = DeepClean.offers(items, home: home)
        ignored = []
        applyIgnores(services.ignore.list())
        xcodeIsOpen = readXcodeIsOpen()
        record = nil
        back = []
        notBack = []
        trashEmptied = false
    }

    func leaveOut(around moved: [String]) {
        offers.removeAll { offer in moved.contains { $0 == offer.path || $0.hasPrefix(offer.path + "/") } }
    }

    /// Nothing the user ignores, or that holds something they ignore, is offered.
    func applyIgnores(_ list: IgnoreList) {
        // Taken off the list again: the next scan offers it.
        let kept = offers.compactMap { offer in DeepClean.ignored(offer.path, [], list).map { (offer: offer, why: $0) } }
        let paths = Set(kept.map(\.offer.path))
        offers.removeAll { paths.contains($0.path) }
        // "Never show me this" itself is not shown again.
        ignored += kept.filter { !list.hides(path: Paths.expand($0.offer.path)) }
    }

    // MARK: Asking

    /// The button. It only asks: the list, each row with what it costs, and a checkbox.
    func ask() {
        guard !working, record == nil else { return }
        // Read now: it may have changed outside the app since the scan.
        let list = services.ignore.list()
        applyIgnores(list)
        guard !offers.isEmpty else {
            if let first = ignored.first { failure = "Nothing was moved: \(first.why)." }
            return
        }
        xcodeIsOpen = readXcodeIsOpen()
        let asked = offers.filter { unselected($0) == nil } + offers.filter { unselected($0) != nil }
        let staying = ignored.map { ListedQuestion.Row(path: $0.offer.path, note: "Stays: \($0.why)", size: $0.offer.bytes.bytesText) }
        question = ListedQuestion(
            title: "Move Recently Used Caches to the Trash?",
            message: "Apps rebuild or download these again, so the next start or build is slower. "
                + "Empty the Trash to get the space. \(untilWhen)",
            rows: asked.map { Self.row($0, unselected($0)) } + staying, button: "Move to Trash",
            ticked: { [weak self] chosen in Task { await self?.move(asked.filter { chosen.contains($0.path) }) } })
    }

    private static func row(_ offer: DeepClean.Offer, _ unselected: String?) -> ListedQuestion.Row {
        let used = offer.used.map { ", last used \($0.formatted(.relative(presentation: .numeric)))" } ?? ""
        // The plain way back is said once, over the list; a row names only its own command or warning.
        let back = offer.back == DeepClean.refills ? nil : offer.back
        let lines = ["\(offer.name)\(used)", back, unselected].compactMap { $0 }
        return ListedQuestion.Row(
            path: offer.path, note: lines.joined(separator: "\n"), size: offer.bytes.bytesText, bytes: offer.bytes,
            ticked: unselected == nil)
    }

    // MARK: Moving

    /// Scans again, then plans and moves as one step: an item in use by now, changed, or whose app is running stays
    /// and says why. `asked` are the rows the user said yes to, as the question showed them.
    func move(_ asked: [DeepClean.Offer]) async {
        guard !working, !asked.isEmpty, record == nil else { return }
        working = true
        defer { working = false }
        await waitForScans?()
        let scan = services.scanForClean, remover = services.remover, services = services, home = home
        do {
            let done: RemovalRecord = try await removals.exclusive(name: "deep") {
                let all = await scan { _ in }.all.items
                // Read after the scan: the last word before anything moves.
                let (items, stay) = await Background.run {
                    DeepClean.going(asked, now: all, ignore: services.ignored(at: asked.map { Paths.expand($0.path) }), home: home)
                }
                // Nothing left to move: nothing is planned, so no other screen's plan is replaced.
                guard !items.isEmpty else { return RemovalRecord(id: UUID().uuidString, date: Date(), moved: [], refused: stay) }
                // Warm items move only as hand picks. What else is inside a row goes with it or keeps it.
                let picked = Set(items.filter { $0.tier == .warm }.map(\.path))
                let named = Set(asked.map(\.path))
                var plan = await Background.run { remover.plan(items, maxTier: .idle, picked: picked) }
                // When a row itself is refused, the remover may still offer what is inside it. Nobody was asked about that.
                plan.items = plan.items.filter { named.contains($0.path) && $0.tier == .warm }
                plan.refused = stay + plan.refused.filter { named.contains($0.path) }
                return try await remover.execute(plan)
            }
            record = done
            if !done.moved.isEmpty { services.sounds.play(.cleaned) }
        } catch {
            failure = error.localizedDescription
        }
        await onChange?()
    }

    /// Puts back what this row moved. What could not go back can be tried again.
    func undo() async {
        guard let record, canUndo, !working else { return }
        working = true
        do {
            let result = try await removals.exclusive(name: "deep") { try await services.remover.undo(record.id) }
            notBack = result.failed
            back.formUnion(result.restored)
            if !result.restored.isEmpty { services.sounds.play(.undone) }
            // All of it is back: the row offers it again.
            if result.failed.isEmpty { self.record = nil }
        } catch {
            failure = error.localizedDescription
        }
        working = false
        await onChange?()
    }

    /// The journal and the Trash may have changed on another screen, or in Finder.
    func refresh() async {
        guard let shown = record, !shown.moved.isEmpty, !working else { return }
        let remover = services.remover, stillInTrash = services.stillInTrash
        let (undone, there) = await Background.run {
            (remover.history().first { $0.id == shown.id }?.undone == true, stillInTrash(shown))
        }
        guard record?.id == shown.id, !working else { return }
        if undone {
            record = nil
            notBack = []
        } else {
            trashEmptied = !there
        }
    }

    func idle() async { await removals.idle("deep") }
}
