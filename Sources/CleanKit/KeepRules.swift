import Foundation

// Keep rules: a path rule tagged "keep" (`Rules/clmfm/keep.toml`) names a folder a tool runs from or keeps its state in.
// Imported rules stay as they are; a keep rule stands behind them, so whichever rule finds that folder, or something
// inside it, the folder waits for the user, and so does a folder holding it: taking that would take the kept one too.

extension Rule {
    public var keeps: Bool { kind == .path && tags?.contains("keep") == true }

    /// The tier a keep rule holds its folder at: its own tier, never below `review`; `protected` for `cost = "data"`.
    var keepTier: Tier { cost == .data ? .protected : max(tier ?? .review, .review) }
}

extension Scanner {
    /// Every candidate at or inside a folder a keep rule names is held at that rule's tier, with the rule's description
    /// as the reason; one that holds such a folder is held at `review` (`Scanner.guardParents` raises a parent only for
    /// what is `hot` or more). The volume ignores case, so the match does too. When another rule names the same folder,
    /// its item carries the hold and the keep rule's own candidate is dropped: one item per folder.
    static func heldByKeepRules(_ found: [Candidate]) -> [Candidate] {
        let keepers = found.filter { $0.rule.keeps }.map { (folded: $0.path.lowercased(), rule: $0.rule) }
        guard !keepers.isEmpty else { return found }
        let named = Set(found.filter { !$0.rule.keeps }.map { $0.path.lowercased() })
        return found.compactMap { c in
            let p = c.path.lowercased()
            // A keep rule holds its own item too, whatever tier it asks for.
            if c.rule.keeps, named.contains(p) { return nil }
            guard let k = keepers.first(where: { p == $0.folded || p.hasPrefix($0.folded + "/") }) else {
                guard !c.rule.keeps, let inner = keepers.first(where: { $0.folded.hasPrefix(p + "/") }) else { return c }
                let name = inner.rule.name.isEmpty ? (inner.folded as NSString).lastPathComponent : inner.rule.name
                return c.held(
                    at: .review, because: "holds the folder of \(name): " + (inner.rule.description ?? "a tool keeps what it runs there"))
            }
            return c.held(at: k.rule.keepTier, because: k.rule.description ?? "a tool keeps what it runs here")
        }
    }
}
