import Foundation

/// What a rule expansion says about one candidate on top of the rule: a project with
/// uncommitted work, a nested repository, a simulator whose runtime is gone.
struct Verdict: Sendable {
    var tier: Tier?
    /// Raises the tier to at least this one: "keep" evidence always beats age.
    var floor: Tier?
    var cost: Cost?
    var label: String?
    var reasons: [String] = []
    /// When the item was last in use, where that is later than its newest write. Age counts from the later of the two.
    var usedAt: Int64?
    var group: String?
    /// An agent worktree's build output, idle by age: still to be checked against the worktrees beside it.
    var worktree: AgentWorktrees.Use?
    /// A keep guard held it (`KeepSafe`, `Scanner.heldByKeepRules`, `Scanner.guardParents`, a LaunchAgent's folder): no
    /// later pass may take it below that hold.
    var guarded = false
    /// Its `review` floor came from a check that `Scanner.rustTargetIdle` makes again in full; nil for any other
    /// `review`, which stays.
    var rechecked: Recheck?
    enum Recheck: Sendable, Equatable {
        case contents
        /// git's answers about the repository (`Git.hasTrackedFiles`, `Git.dirtyFiles`).
        case git
    }
    /// A version of an app's framework older than the one in use (`Providers.versionsIn`): never run again.
    var olderThanInUse = false
    /// Why the item is never ticked, whatever its tier (`Item.projectHold`).
    var neverTick: ProjectHold?
    /// A simulator whose `device.plist` says it never booted (`Providers.simulatorDevices`).
    var neverBooted = false

    /// Holds the item at `tier` or above, with `why` first among the reasons (after them when `first` is false). A
    /// `guarded` hold may not be lifted by a later pass.
    mutating func hold(at tier: Tier, because why: [String], guarded: Bool = true, first: Bool = true) {
        floor = max(floor ?? tier, tier)
        reasons = first ? why + reasons : reasons + why
        if guarded { self.guarded = true }
    }

    mutating func hold(at tier: Tier, because why: String, guarded: Bool = true) { hold(at: tier, because: [why], guarded: guarded) }

    func apply(to base: (tier: Tier, reasons: [String])) -> (tier: Tier, reasons: [String]) {
        var t = tier ?? base.tier
        if let f = floor, f > t { t = f }
        // A verdict's reasons come first: they say why it is not a plain age call. A tier the
        // verdict set outright replaces the age reasons too.
        return (t, reasons + (tier == nil ? base.reasons : []))
    }
    /// Two verdicts for the same path: the first one's call, never below the floor either sets.
    /// `olderThanInUse` and `neverBooted` each let an item past a keep check (`KeepSafe`), so either stays only when
    /// every verdict for the path sets it: a rule that found the path without that evidence holds it.
    static func strictest(_ a: Verdict?, _ b: Verdict?) -> Verdict? {
        let olderThanInUse = a?.olderThanInUse == true && b?.olderThanInUse == true
        let neverBooted = a?.neverBooted == true && b?.neverBooted == true
        guard let b, b.floor != nil || b.tier != nil || b.usedAt != nil else {
            // A second verdict with only words: they still say why.
            guard var a = a ?? b else { return nil }
            a.olderThanInUse = olderThanInUse
            a.neverBooted = neverBooted
            return a
        }
        var v = a ?? b
        // The first rule made its own age call: the second's outright tier only sets a floor under it.
        if a == nil, let t = v.tier {
            v.tier = nil
            v.floor = max(v.floor ?? t, t)
        }
        v.usedAt = [v.usedAt, b.usedAt].compactMap { $0 }.max()
        v.olderThanInUse = olderThanInUse
        v.neverBooted = neverBooted
        // A worktree's build output stays checked against its worktrees whichever rule found it.
        if v.worktree == nil { v.worktree = b.worktree }
        v.guarded = v.guarded || b.guarded
        v.neverTick = v.neverTick ?? b.neverTick
        // A floor only a recheck may lift stays one only while every verdict for the path agrees.
        if a != nil, v.rechecked != b.rechecked { v.rechecked = nil } else { v.rechecked = b.rechecked }
        let other = max(b.floor ?? .junk, b.tier ?? .junk)
        if other > max(v.floor ?? .junk, v.tier ?? .junk) {
            v.floor = max(v.floor ?? .junk, other)
            v.reasons = b.reasons + v.reasons
        }
        return v
    }
}

extension Scanner.Candidate {
    /// This candidate held at `tier` or above (`Verdict.hold`).
    func held(at tier: Tier, because why: String, guarded: Bool = true) -> Scanner.Candidate {
        var c = self
        var v = c.verdict ?? Verdict()
        v.hold(at: tier, because: why, guarded: guarded)
        c.verdict = v
        return c
    }
}
