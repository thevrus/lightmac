import CleanKit
import Foundation

/// What a fresh look said about the recently used rows the user kept ticked: the rows that may go (`named`), the warm
/// items in and under them the remover may take as picks, and why the others stay.
struct RecentCheck: Sendable {
    var named: Set<String> = []
    var picked: Set<String> = []
    var refused: [Refusal] = []
}

// Recently used caches in Clean: the ones Deep Clean would select start ticked in Ready to clean. Hot, review and
// protected items are never among them (`DeepClean.why`), and `Tier.autoCleanable` is unchanged: a warm row moves only
// as a pick, only when the scan made right before the move still offers it the same.
extension CleanModel {
    /// The group key of these rows in Ready to clean, for their one plain line (`Bucket`).
    nonisolated static let recentBucket = "recent"
    /// Their group when they start unticked: slow to come back, a step of your own, or Xcode is open.
    nonisolated static let recentSlowBucket = "recentslow"

    /// The offer's folder, with the size of all of it, in its own group.
    nonisolated static func recentRow(_ top: Item, _ offer: DeepClean.Offer, off: String? = nil) -> Item {
        var row = top
        row.bucket = off == nil ? recentBucket : recentSlowBucket
        row.measure.bytes = offer.bytes
        if let off { row.reasons = [off, offer.back] }
        return row
    }

    /// Clean's items with the recent rows, each byte once: a row inside what Clean takes anyway is not added, and what
    /// Clean takes inside a row is counted in the row, which moves it along.
    /// A row in `off` starts unticked: what Clean takes inside it stays its own row, and the row counts only the rest.
    nonisolated static func withRecent(_ items: [Item], _ rows: [Item], off: Set<String> = []) -> [Item] {
        guard !rows.isEmpty else { return items }
        let planned = Set(items.map(\.path))
        let added = rows.filter { !Paths.isIn(planned, $0.path) }.map { row in
            guard off.contains(row.path) else { return row }
            var rest = row
            let inside = items.filter { $0.path.hasPrefix(row.path + "/") }.reduce(UInt64(0)) { $0 + $1.bytes }
            rest.measure.bytes = row.bytes - min(row.bytes, inside)
            return rest
        }
        let folded = Set(added.map(\.path)).subtracting(off)
        return items.filter { !Paths.isIn(folded, $0.path) } + added
    }

    /// The only way a recently used item gets into Clean's move: warm, and a row the fresh look let go.
    nonisolated static func mayTakeRecent(_ item: Item, _ check: RecentCheck) -> Bool {
        item.tier == .warm && check.named.contains(item.path) && check.picked.contains(item.path)
    }

    /// Judges the rows again from `all`, a scan made now: Deep Clean's own rules (in use, changed, ignored, holds
    /// something that stays), and Xcode's folders stay while Xcode is open.
    nonisolated static func recheck(
        _ asked: [DeepClean.Offer], all: [Item], ignore: IgnoreList, xcodeIsOpen: Bool, home: String
    ) -> RecentCheck {
        let xcode = Set(asked.filter { xcodeIsOpen && $0.isXcodes }.map(\.path))
        let (items, stay) = DeepClean.going(asked.filter { !xcode.contains($0.path) }, now: all, ignore: ignore, home: home)
        let refused =
            stay + asked.filter { xcode.contains($0.path) }.map { Refusal(path: $0.path, reason: "Xcode is open and may need it") }
        let stays = Set(refused.map(\.path))
        return RecentCheck(
            named: Set(asked.map(\.path)).subtracting(stays), picked: Set(items.filter { $0.tier == .warm }.map(\.path)),
            refused: refused)
    }

    /// Scans once, judges the rows, then plans Clean's tiers and the rows' picks in one remover plan.
    nonisolated static func planWithRecent(
        _ asked: [DeepClean.Offer], services: Services, xcodeIsOpen: @MainActor @Sendable () -> Bool, home: String
    ) async -> (RemovalPlan, RecentCheck) {
        let all = await services.scanForClean { _ in }.all.items
        // Read after the scan: the last word on Xcode before anything moves.
        let xcodeIsOpen = asked.contains(where: \.isXcodes) ? await xcodeIsOpen() : false
        let check = await Background.run {
            recheck(
                asked, all: all, ignore: services.ignored(at: asked.map { Paths.expand($0.path) }), xcodeIsOpen: xcodeIsOpen, home: home)
        }
        let remover = services.remover
        let plan = await Background.run { remover.plan(all, maxTier: .idle, picked: check.picked) }
        return (plan, check)
    }
}
