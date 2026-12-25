import CleanKit
import Foundation
import Observation
import Uninstall

/// Left behind by deleted apps: a list of its own with its own button, never part of the one-click Clean.
/// Only items with strong proof start ticked; what stays is not shown and cannot be ticked.
/// What moves is decided by the remover (hand picks of tier `review`), after the list is read again at the press.
@MainActor @Observable
final class OrphansModel: UndoableRemoval {
    enum Phase: Equatable { case idle, loading, loaded }

    private(set) var phase: Phase = .idle
    private(set) var report: OrphanReport?
    private(set) var ticked: Set<String> = []
    /// What the list is narrowed to: an app's name or identifier, or part of a path. The screen only; ticks stay.
    var search = ""

    /// The apps with something to move that the search leaves, each with only its matching items unless the app itself matches.
    var shownGroups: [OrphanGroup] {
        guard let needle = Search.needle(search) else { return offering }
        return offering.compactMap { group in
            if Search.hit(needle, group.name, group.identifier) { return group }
            var narrowed = group
            narrowed.items = group.items.filter { Search.hit(needle, $0.path) }
            return narrowed.items.isEmpty ? nil : narrowed
        }
    }
    private(set) var working = false
    /// The last removal this screen made, until the next one or until the user checks again.
    private(set) var removed: RemovalRecord?
    private(set) var undone: UndoResult?
    /// What Undo puts back: the last removal that moved something. A later one that moved nothing leaves it standing.
    private(set) var undoable: RemovalRecord?
    var failure: String?

    private let services: Services
    private let removals: Removals
    init(services: Services, removals: Removals) {
        self.services = services
        self.removals = removals
    }

    // MARK: What the screen shows

    var groups: [OrphanGroup] { report?.groups ?? [] }
    private var offering: [OrphanGroup] { Self.merged(groups.filter { !$0.items.isEmpty }) }

    /// Said when nothing is offered: found but held back is not the same as not found.
    var emptyLine: String {
        groups.isEmpty ? "No file named after an app that is gone was found." : "Nothing here can be moved right now."
    }

    /// One app under several identifiers (`ai.perplexity.app`, `ai.perplexity.mac`) is one row: the same maker and the
    /// same name, never the maker alone. The screen only; what may move is still decided item by item. The row keeps
    /// its first identifier, so no two rows share an id.
    nonisolated static func merged(_ groups: [OrphanGroup]) -> [OrphanGroup] {
        var out: [OrphanGroup] = []
        var at: [String: Int] = [:]
        for group in groups {
            let key = "\(group.maker ?? group.identifier) \(group.name)".lowercased()
            if let i = at[key] {
                out[i].items += group.items
            } else {
                at[key] = out.count
                out.append(group)
            }
        }
        for i in out.indices { out[i].items.sort { ($1.bytes, $0.path) < ($0.bytes, $1.path) } }
        return out.sorted { ($1.bytes, $0.name, $0.identifier) < ($0.bytes, $1.name, $1.identifier) }
    }

    var hasOffers: Bool { !offering.isEmpty }

    /// One line, however many places could not be read: Full Disk Access answers all of them.
    var accessNote: String? {
        let unread = groups.flatMap(\.kept).contains { $0.reason.contains("grant Full Disk Access") }
        guard unread || report?.notes.isEmpty == false else { return nil }
        return L10n.t("Some folders could not be checked. Allow Full Disk Access to see everything deleted apps left.")
    }

    /// Why an item is on the list. The engine ends some reasons with how it starts; the tick shows how it is now.
    nonisolated static func note(_ item: Leftover) -> String {
        item.reason.replacingOccurrences(of: ", so not selected", with: "").sentence
    }

    private var offered: [Leftover] { report?.items ?? [] }

    /// The line on Clean that opens this screen. Nil until the list is read, or when nothing is offered.
    var entryLine: String? {
        guard let report, !report.items.isEmpty else { return nil }
        return L10n.t("Left behind by deleted apps: %@, %@", itemCount(report.items.count), report.bytes.bytesText)
    }

    var summary: String {
        guard let report, !report.items.isEmpty else { return "" }
        let n = offering.count
        return L10n.t(
            "%@ named after %@ no longer on this Mac, %@ together. Selected at first: only what an app alone makes. Select the rest yourself if you know the app is gone.",
            itemCount(report.items.count), L10n.apps(n), report.bytes.bytesText)
    }

    var tickedBytes: UInt64 { offered.filter { ticked.contains($0.path) }.reduce(0) { $0 + $1.bytes } }

    var totalLine: String {
        ticked.isEmpty ? L10n.t("Nothing is selected.") : L10n.t("%@ selected, %@", itemCount(ticked.count), tickedBytes.bytesText)
    }

    var confirmTitle: String { L10n.t("Move %@ to the Trash?", itemCount(ticked.count)) }
    /// Every ticked item, under the app it is listed with. A search narrows the screen, never this.
    var questionRows: [ListedQuestion.Row] {
        offering.flatMap { group in
            group.items.filter { ticked.contains($0.path) }.map {
                ListedQuestion.Row(
                    path: $0.path, note: Self.note($0), size: $0.bytes.bytesText, bytes: $0.bytes,
                    owner: .init(id: group.id, name: group.name, detail: group.identifier),
                    caution: !$0.preselected && !Self.nameOnly($0))
            }
        }
    }
    /// Files matched by name alone are counted here, so the yes knows it while their rows are folded.
    var confirmMessage: String {
        let undo = L10n.t("Nothing is deleted. Undo puts every item back until the Trash is emptied.")
        let guesses = offered.filter { ticked.contains($0.path) && Self.nameOnly($0) }.count
        guard guesses > 0 else { return undo }
        return L10n.t("Matched by name only: %@. Move them only if you no longer use these apps.", itemCount(guesses)) + "\n" + undo
    }

    nonisolated private static func nameOnly(_ item: Leftover) -> Bool { item.reason.contains("its name is the only proof") }

    // MARK: Reading

    /// The list as it is now. What the ignore list covers is named with what stays, never offered.
    private func read() async -> OrphanReport {
        let services = services
        let found = await services.orphans()
        return await Background.run { found.offered(services.ignored(at: found.items.map(\.path))) }
    }

    /// The ignore list changed while this list is known.
    func refresh() async {
        guard !working else { return }
        await reread()
    }

    func load() async {
        guard phase == .idle else { return }
        phase = .loading
        let next = await read()
        report = next
        // Ticked for the user only where the engine found strong proof.
        ticked = Set(next.items.filter(\.preselected).map(\.path))
        phase = .loaded
    }

    private func reread() async {
        guard phase == .loaded else { return }
        let next = await read()
        report = next
        ticked = ticked.intersection(Set(next.items.map(\.path)))
    }

    /// Looks again and forgets the last removal shown here (the journal and History keep it).
    func reload() async {
        guard phase != .loading, !working else { return }
        removed = nil
        undone = nil
        undoable = nil
        phase = .idle
        await load()
    }

    // MARK: Ticking. Only an offered item can be ticked.

    func set(_ path: String, ticked on: Bool) {
        guard !working, offered.contains(where: { $0.path == path }) else { return }
        if on { ticked.insert(path) } else { ticked.remove(path) }
    }

    // MARK: Removing

    /// The button. Reads the list again, then plans and moves as one step behind the gate: the remover runs
    /// only its newest plan, so no other screen may plan in between. Everything goes to the Trash.
    /// `named` is what the question listed: nothing else moves, however the list changed while it was open.
    func remove(_ named: Set<String>) async {
        guard report != nil, !working, !named.isEmpty else { return }
        working = true
        defer { working = false }
        let picked = ticked
        let remover = services.uninstallRemover
        var done: RemovalRecord?
        do {
            done = try await removals.exclusive(name: "orphans") {
                let fresh = await read()
                let (items, gone) = fresh.removalItems(ticked: picked, named: named)
                // Nothing left to move: nothing is planned, so no other screen's plan is replaced.
                guard !items.isEmpty else { return RemovalRecord(id: UUID().uuidString, date: Date(), moved: [], refused: gone) }
                // Leftovers alone, as hand picks: never a plan made for Clean, never anything in a Caskroom.
                let plan = await Background.run { remover.plan(leftovers: items) }
                var record = try await remover.execute(plan)
                record.refused = gone + record.refused
                return record
            }
        } catch {
            failure = error.localizedDescription
        }
        // The list is read before the result is told, so the toast's Undo never lands while this still works.
        await reread()
        guard let done else { return }
        removed = done
        undone = nil
        if !done.moved.isEmpty { undoable = done }
        ticked = []
    }

    /// Puts back what this screen moved, through the remover's history like any other removal.
    func undo() async {
        guard let record = undoable, !working else { return }
        working = true
        defer { working = false }
        var back: UndoResult?
        do {
            back = try await removals.undo(record.id, with: services.uninstallRemover, name: "orphans")
        } catch {
            failure = error.localizedDescription
        }
        await reread()
        guard let back else { return }
        undone = back
        undoable = nil
    }
}
