// "This should not be here": the report names the item's rule and tier and the shape of its path. The shape keeps
// only what the rule itself spells out and the folders every Mac has; any other name becomes <name>. The real path is
// written only when the user selects the box for it. Nothing here sends anything.
import Darwin
import Foundation

extension ProblemReport {
    public struct ItemFacts: Sendable, Equatable {
        public var rule: String
        public var tier: Tier
        public var path: String
        /// The rule's own paths and names (`~/Library/Caches/*`, `node_modules`). Their plain parts stay in the shape.
        public var patterns: [String]

        public init(rule: String, tier: Tier, path: String, patterns: [String]) {
            self.rule = rule
            self.tier = tier
            self.path = path
            self.patterns = patterns
        }

        public init(item: Item, rule: Rule?) {
            self.init(rule: item.rule, tier: item.tier, path: item.path, patterns: rule.map(ProblemReport.patterns) ?? [])
        }
    }

    /// What stands for a name the shape leaves out.
    public static let placeholder = "<name>"

    /// The rule's paths, its folder names, and any path in its settings.
    public static func patterns(of rule: Rule) -> [String] {
        let params = (rule.params ?? [:]).keys.sorted().flatMap { rule.paramList($0) }
            .filter { $0.hasPrefix("~/") || $0.hasPrefix("/") }
        return (rule.paths ?? []) + (rule.names ?? []) + params
    }

    /// Issue title for a report: names the rule when it is about one item.
    public static func title(_ facts: Facts) -> String {
        guard let item = facts.item else { return "LightMac problem report" }
        return "Should not be here: \(item.rule)"
    }

    /// Folders that are the same on every Mac, so naming them tells nothing about the person.
    static let wellKnown: Set<String> = [
        "Library", "Caches", "Application Support", "Logs", "Containers", "Group Containers", "Preferences",
        "Saved Application State", "HTTPStorages", "WebKit", "Cookies", "Developer", "Xcode", "DerivedData", "Archives",
        "CoreSimulator", "Devices", "iOS DeviceSupport", "Mail", "Messages", "Safari", "LaunchAgents", "LaunchDaemons",
        "Fonts", "Frameworks", "Data", "Mobile Documents", "CloudStorage", "Desktop", "Documents", "Downloads", "Movies",
        "Music", "Pictures", "Public", "Applications", ".Trash", "Users", "private", "var", "folders", "tmp", "System",
        "opt", "homebrew", "usr", "local", "Volumes",
    ]

    /// `~/Library/Caches/<name>`: home as `~`, the rule's plain parts and well-known folders kept, every other name
    /// replaced. A rule's wildcard (`*`) matches a name but never keeps it.
    public static func pathShape(_ path: String, home: String, patterns: [String]) -> String {
        let home = home.trimmingSuffix("/")
        let root: String
        let rest: Substring
        if !home.isEmpty, path == home || path.hasPrefix(home + "/") {
            root = "~"
            rest = path.dropFirst(home.count)
        } else {
            root = ""
            rest = Substring(path)
        }
        let parts = rest.split(separator: "/").map(String.init)

        // A rule path is followed only while it still matches the path, from the same start (`~` or `/`).
        var alive: [[String]] = patterns.compactMap { p in
            if p.hasPrefix("~/") { return root == "~" ? Array(p.dropFirst(2).split(separator: "/").map(String.init)) : nil }
            if p.hasPrefix("/") { return root.isEmpty ? p.split(separator: "/").map(String.init) : nil }
            return nil
        }
        // Names without a slash (an artifact rule's `node_modules`) count at any depth.
        let names = Set(patterns.filter { !$0.contains("/") && !isGlob($0) }.map { $0.lowercased() })

        var out = [root]
        for (depth, part) in parts.enumerated() {
            var keep = wellKnown.contains(part) || names.contains(part.lowercased())
            alive = alive.filter { p in
                guard depth < p.count, matches(p[depth], part) else { return false }
                if !isGlob(p[depth]) { keep = true }
                return true
            }
            out.append(keep ? part : placeholder)
        }
        return out.count == 1 ? (root.isEmpty ? "/" : root) : out.joined(separator: "/")
    }

    /// Braces count too: fnmatch does not expand them, so such a part never matches and nothing is kept by it.
    static func isGlob(_ s: String) -> Bool { Paths.hasGlob(s) }

    static func matches(_ pattern: String, _ name: String) -> Bool {
        fnmatch(pattern, name, FNM_CASEFOLD) == 0
    }

    static func itemSection(_ item: ItemFacts, home: String, sharesPath: Bool) -> [String] {
        var lines = [
            "Should not be here:",
            "Rule: \(item.rule)",
            "Tier: \(item.tier.rawValue)",
            "Path shape: \(pathShape(item.path, home: home, patterns: item.patterns))",
        ]
        if sharesPath {
            let home = home.trimmingSuffix("/")
            let full =
                !home.isEmpty && (item.path == home || item.path.hasPrefix(home + "/")) ? "~" + item.path.dropFirst(home.count) : item.path
            lines.append("Full path: \(full)")
        }
        return lines
    }
}
