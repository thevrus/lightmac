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

    /// The listed rule that grew most, or nil when none grew by `atLeast`.
    public static func most(from old: Report, to new: Report, atLeast: UInt64 = worthSaying) -> Growth? {
        guard let scope = new.scope, scope == old.scope, let before = old.totals, let now = new.totals else { return nil }
        var biggest: [String: Item] = [:]
        for item in new.items where !CleanPlanner.inTrash(item) && item.bytes >= biggest[item.rule]?.bytes ?? 0 {
            biggest[item.rule] = item
        }
        let grown = now.compactMap { rule, bytes -> Growth? in
            guard let was = before[rule], bytes > was, bytes - was >= atLeast, let item = biggest[rule] else { return nil }
            return Growth(rule: rule, grewBy: bytes - was, item: item.path)
        }
        // Equal ones by name, so the same two scans always say the same.
        return grown.max { ($0.grewBy, $1.rule) < ($1.grewBy, $0.rule) }
    }
}
