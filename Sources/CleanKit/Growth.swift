import Foundation


/// What takes more space than in the scan before, one rule at a time.
///
/// Compared by rule and not by item: a cache listed whole in one scan and entry by entry in the next is the same cache.
/// Only scans that looked at the same things are compared (`Report.scope`): a folder no longer hidden, a rule an update
/// changed or a folder macOS now lets us read is newly shown, not grown. A rule the earlier scan found nothing for is left
/// out too.
public struct Growth: Sendable, Equatable {
    public var rule: String
    public var grewBy: UInt64
    /// The rule's biggest item now: where a person goes to look.
    public var item: String

    /// Less than this is everyday noise.
    public static let worthSaying: UInt64 = 1_000_000_000

    /// The rule that grew most, or nil when none grew by `atLeast`. What is in the Trash was thrown away: it counts in neither.
    public static func most(from old: Report, to new: Report, atLeast: UInt64 = worthSaying) -> Growth? {
        guard let scope = new.scope, scope == old.scope else { return nil }
        let before = totals(old), now = totals(new)
        let grown = now.compactMap { rule, held -> Growth? in
            guard let was = before[rule]?.bytes, held.bytes > was, held.bytes - was >= atLeast else { return nil }
            return Growth(rule: rule, grewBy: held.bytes - was, item: held.biggest.path)
        }
        // Equal ones by name, so the same two scans always say the same.
        return grown.max { ($0.grewBy, $1.rule) < ($1.grewBy, $0.rule) }
    }

    private static func totals(_ report: Report) -> [String: (bytes: UInt64, biggest: Item)] {
        var out: [String: (bytes: UInt64, biggest: Item)] = [:]
        for (rule, items) in Dictionary(grouping: report.items.filter { !CleanPlanner.inTrash($0) }, by: \.rule) {
            let paths = Set(items.map(\.path))
            // An item inside another of the same rule is counted with it.
            let own = items.filter { !Paths.isIn(paths, ($0.path as NSString).deletingLastPathComponent) }
            guard let biggest = own.max(by: { $0.bytes < $1.bytes }) else { continue }
            out[rule] = (own.reduce(0) { $0 + $1.bytes }, biggest)
        }
        return out
    }
}
