import CleanKit
import Darwin
import Foundation

/// The remover behind Uninstall and every Undo, and the one place the uninstall scope is narrowed. Its guard may put things back into a Homebrew `Caskroom`,
/// which an uninstall record can hold; what it may take out of one is decided here, plan by plan: only
/// `<prefix>/Caskroom/<token>` for the cask of the app being uninstalled. It is not a `Remover`, so no
/// screen that cleans can be handed it by mistake.
public struct UninstallRemover: Sendable {
    public static let notThisCask = "in Homebrew’s own app storage (Caskroom), outside this app’s folder there"

    private let inner: any Remover
    public let caskrooms: [String]

    public init(inner: any Remover, caskrooms: [String]) {
        self.inner = inner
        self.caskrooms = caskrooms
    }

    /// The Trash folders the inner remover moves into.
    public var trashFolders: [String] { inner.trashFolders }

    /// The app bundle plus the ticked leftovers, as `Remover.plan(uninstall:picked:)` plans them. A leftover in
    /// a Caskroom is handed on only when it is the folder of this app's own cask; any other stays, with the reason.
    public func plan(uninstall: UninstallPlan, picked: Set<String>) -> RemovalPlan {
        let token = uninstall.app.cask
        // An app that sits in a Caskroom itself is nothing this screen removes.
        guard !reachesCaskroom(uninstall.app.path) else {
            return RemovalPlan(items: [], refused: [Refusal(path: uninstall.app.path, reason: Self.notThisCask)])
        }
        var allowed = uninstall
        var refused: [Refusal] = []
        allowed.leftovers = uninstall.leftovers.filter { leftover in
            let path = leftover.path
            guard picked.contains(path), reachesCaskroom(path), !isFolder(path, ofCask: token) else { return true }
            refused.append(Refusal(path: leftover.path, reason: Self.notThisCask))
            return false
        }
        var plan = inner.plan(uninstall: allowed, picked: picked)
        plan.refused += refused
        return plan
    }

    /// Leftovers alone, for an app that is already in the Trash. Never anything in a Caskroom.
    public func plan(leftovers items: [Item]) -> RemovalPlan {
        let outside = items.filter { !reachesCaskroom($0.path) }
        var plan = inner.plan(outside, maxTier: .idle, picked: Set(outside.map(\.path)))
        plan.refused += items.filter { reachesCaskroom($0.path) }.map { Refusal(path: $0.path, reason: Self.notThisCask) }
        return plan
    }

    /// Every way the disk may name a path: as written, with its folder located, and fully resolved, each in
    /// one letter case. A link on the way into a Caskroom does not hide where the path leads.
    private static func spellings(_ path: String) -> Set<String> {
        var out: Set<String> = [Paths.fold(path)]
        if let parent = Paths.real((path as NSString).deletingLastPathComponent) {
            out.insert(Paths.fold((parent == "/" ? "" : parent) + "/" + (path as NSString).lastPathComponent))
        }
        if let full = Paths.real(path) { out.insert(Paths.fold(full)) }
        return out
    }

    private func reachesCaskroom(_ path: String) -> Bool {
        let rooms = caskrooms.flatMap(Self.spellings)
        return Self.spellings(path).contains { p in rooms.contains { p == $0 || p.hasPrefix($0 + "/") } }
    }

    private func isFolder(_ path: String, ofCask token: String?) -> Bool {
        guard let token, !token.isEmpty, !token.contains("/"), token != ".", token != ".." else { return false }
        let name = "/" + token.precomposedStringWithCanonicalMapping.lowercased()
        let own = Set(caskrooms.flatMap(Self.spellings).map { $0 + name })
        return Self.spellings(path).allSatisfy(own.contains)
    }

    /// What an uninstall moved, and what went although the app itself stayed and could not be put back.
    public struct Outcome: Sendable {
        public var record: RemovalRecord
        public var stranded: [Refusal]
    }

    /// The uninstall, in the one order that keeps an app whole. `plan` plans again right before moving (the remover
    /// runs only its newest plan); `recheck` names the leftovers in that plan that no longer belong to the app, and
    /// they stay. Only what the `shown` plan held goes too: an item kept back on screen never goes because its holder
    /// quit since. Unless the app is already in the Trash (`trashed`), nothing goes without its bundle. `beforeMove`
    /// sees what will go and stops the move by throwing. If the executor still refuses the bundle at the move after
    /// its leftovers went, they are put back at once: an app without its data is the worst outcome.
    public func uninstall(
        app appPath: String, trashed: Bool, shown: RemovalPlan, plan: @Sendable () async -> RemovalPlan,
        recheck: @Sendable (_ leftovers: Set<String>) async -> [Refusal],
        beforeMove: @Sendable (_ going: RemovalPlan) async throws -> Void
    ) async throws -> Outcome {
        let fresh = await plan()
        // After that plan read each item: a leftover that no longer matches the app, or is another item now, stays.
        // One swapped in after this check differs from what the plan read, and the executor refuses it.
        let stale = await recheck(Set(fresh.items.map(\.path)).subtracting([appPath]))
        let seen = Set(shown.items.map(\.path)).subtracting(stale.map(\.path))
        var going = RemovalPlan(items: fresh.items.filter { seen.contains($0.path) }, refused: fresh.refused + stale)
        if !trashed, !going.items.contains(where: { $0.path == appPath }) { going.items = [] }
        try await beforeMove(going)
        let moved = try await execute(going)
        guard !trashed, !moved.moved.isEmpty, !moved.moved.contains(where: { $0.original == appPath }) else {
            return Outcome(record: moved, stranded: [])
        }
        let back = try await undo(moved.id)
        let stuck = Set(back.failed.map(\.path))
        let record = RemovalRecord(
            id: moved.id, date: moved.date, moved: moved.moved.filter { stuck.contains($0.original) }, refused: moved.refused,
            undone: back.failed.isEmpty)
        return Outcome(record: record, stranded: back.failed)
    }

    public func execute(_ plan: RemovalPlan) async throws -> RemovalRecord { try await inner.execute(plan) }
    public func execute(_ plan: RemovalPlan, progress: @escaping @Sendable (UInt64) -> Void) async throws -> RemovalRecord {
        try await inner.execute(plan, progress: progress)
    }
    public func undo(_ recordID: String) async throws -> UndoResult { try await inner.undo(recordID) }
}
