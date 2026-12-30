/// How safe an item is to remove, from least to most to lose. Plans clean up to a tier.
/// NOTICE has the credit for the tiers.
public enum Tier: String, Codable, Sendable, CaseIterable, Comparable {
    case junk, cold, idle, warm, hot, review, protected

    public var rank: Int { Tier.allCases.firstIndex(of: self)! }
    public static func < (a: Tier, b: Tier) -> Bool { a.rank < b.rank }

    public var meaning: String {
        switch self {
        case .junk: "logs, temp files, caches with nothing to rebuild"
        case .cold: "unused for a while, cheap to get back"
        case .idle: "not used for a few days"
        case .warm: "in recent use"
        case .hot: "in use right now"
        case .review: "needs your decision"
        case .protected: "real data, never cleaned"
        }
    }

    /// Nothing at or above `.hot` is ever cleaned without the user picking it.
    public var autoCleanable: Bool { self <= .idle }

    /// Whether a plan up to `maxTier` takes this tier without a hand pick: never more than one click may take
    /// (`autoCleanable`), whatever the plan asks for. The one tier gate of every remover and hint.
    public func goes(upTo maxTier: Tier) -> Bool { self <= maxTier && autoCleanable }
}

public enum Cost: String, Codable, Sendable {
    case none, rebuild, redownload, data
}

public enum Plan: String, Codable, Sendable, CaseIterable {
    case quick, stale, deep

    public var maxTier: Tier {
        switch self {
        case .quick: .junk
        case .stale: .idle
        case .deep: .warm
        }
    }
}

public struct Item: Codable, Sendable, Identifiable {
    public var id: String { path }
    public var path: String
    public var rule: String
    public var name: String
    public var group: String
    public var bucket: String
    public var cost: Cost
    public var tier: Tier
    public var reasons: [String]
    public var rebuild: String?
    public var measure: Measure
    /// Kept only because this one app runs: once it quits, the item would be `tier`. Nil for anything else.
    public var appHold: AppHold? = nil
    /// Kept because something has its project open, or that could not be read (`Scanner.holdOpenProjects`). Nil otherwise.
    public var projectHold: ProjectHold? = nil
    public var bytes: UInt64 { measure.bytes }
}

/// An app whose running alone keeps an item, and the tier the item would have without it.
public struct AppHold: Codable, Sendable, Equatable {
    public var app: String
    public var tier: Tier
    public init(app: String, tier: Tier) {
        self.app = app
        self.tier = tier
    }
}

public struct Report: Codable, Sendable {
    public var version = 1
    public var scannedAt: Int64
    public var seconds: Double
    public var items: [Item]
    /// What the scan looked at and left out (`Scanner.scope`). Two reports with the same one can be compared; nil with none.
    public var scope: String? = nil
    /// Bytes by rule, over all the scan measured but what is hidden or in the Trash: also what is too small or too new to
    /// list. For `Growth`: the items alone would seem to grow when one passes such a line.
    public var totals: [String: UInt64]? = nil

    public func bytes(upTo plan: Plan) -> UInt64 {
        items.filter { $0.tier <= plan.maxTier }.reduce(0) { $0 + $1.bytes }
    }
}
