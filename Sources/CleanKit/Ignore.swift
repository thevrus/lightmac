import Darwin
import Foundation

/// "Never show me this": the paths and rule ids the user chose to hide, kept in
/// `~/Library/Application Support/clmfm/ignore.json`. Scans and the fresh finder drop them.
public struct IgnoreList: Codable, Sendable, Equatable {
    public var paths: [String]
    public var rules: [String]
    /// The file is there but cannot be read, so what the user hid is unknown. Nothing is cleaned
    /// automatically until it is fixed or removed.
    public var damaged = false

    /// Why nothing may be offered or cleaned while the list cannot be read, or nil when it was read. One answer for
    /// CleanPlanner, BuildFolders and Dependencies: what the user hid is unknown, so anything could be it.
    public var damagedRefusal: String? {
        damaged ? "your hidden list can't be read, so nothing is offered" : nil
    }

    /// The rules themselves could not be read, so what the ignored ones cover is unknown. Nothing is picked then.
    var rulesUnknown = false

    enum CodingKeys: String, CodingKey { case paths, rules }

    public init(paths: [String] = [], rules: [String] = []) {
        self.paths = paths
        self.rules = rules
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        paths = try c.decodeIfPresent([String].self, forKey: .paths) ?? []
        // Rule ids that were renamed: what the user hid stays hidden.
        var seen = Set<String>()
        rules = (try c.decodeIfPresent([String].self, forKey: .rules) ?? [])
            .map { $0.hasPrefix("mole.") ? "ported." + $0.dropFirst(5) : $0 }
            .filter { seen.insert($0).inserted }
    }

    public static func url(home: String = Paths.home) -> URL {
        URL(fileURLWithPath: Paths.supportFolder(in: home) + "/ignore.json")
    }

    public static func load(home: String = Paths.home) -> IgnoreList {
        let url = url(home: home)
        guard Paths.exists(url.path) else { return IgnoreList() }
        guard let data = try? Data(contentsOf: url), let list = try? JSONDecoder().decode(IgnoreList.self, from: data) else {
            var list = IgnoreList()
            list.damaged = true
            return list
        }
        return list
    }

    public func save(home: String = Paths.home) throws {
        let url = Self.url(home: home)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try e.encode(self).write(to: url, options: .atomic)
    }

    /// An entry as it is stored: a path (starts with `/` or `~`) made absolute, or a rule id.
    public static func entry(_ raw: String) -> (path: String?, rule: String?) {
        guard raw.hasPrefix("/") || raw.hasPrefix("~") else { return (nil, raw) }
        // Tidied by hand: Foundation's own tidying rewrites `/private/tmp` to `/tmp`, which no scanned path uses.
        var parts: [Substring] = []
        for c in Paths.expand(raw).split(separator: "/") where c != "." {
            if c == ".." { _ = parts.popLast() } else { parts.append(c) }
        }
        return ("/" + parts.joined(separator: "/"), nil)
    }

    static func inside(_ path: String, _ root: String) -> Bool { path == root || path.hasPrefix(root.trimmingSuffix("/") + "/") }
    static func anyInside(_ paths: Set<String>, _ roots: Set<String>) -> Bool { paths.contains { p in roots.contains { inside(p, $0) } } }

    /// The path with symlinks resolved as far as it exists: `/tmp/x` is also `/private/tmp/x`.
    static func real(_ path: String) -> String {
        var head = path, tail: [String] = []
        while head.count > 1 {
            if let r = Paths.real(head) { return ([r] + tail.reversed()).joined(separator: "/") }
            tail.append((head as NSString).lastPathComponent)
            head = (head as NSString).deletingLastPathComponent
        }
        return path
    }

    /// A path as typed and as it really is on disk, so an entry matches through a symlink either way.
    /// Names compare without case: the disk usually does, and hiding one item too many is the safe side.
    static func forms(_ path: String) -> Set<String> { [Paths.fold(path), Paths.fold(real(path))] }

    /// Every ignored path with its forms, worked out once per report.
    private var roots: [(path: String, forms: Set<String>)] { paths.map { ($0, Self.forms($0)) } }

    private static func hidden(_ p: Set<String>, by roots: [(path: String, forms: Set<String>)]) -> Bool {
        roots.contains { r in p.contains { path in r.forms.contains { inside(path, $0) } } }
    }

    /// The ignored path an item holds, if any: cleaning the item would move it.
    private static func held(_ p: Set<String>, of roots: [(path: String, forms: Set<String>)]) -> String? {
        roots.first { r in r.forms.contains { root in p.contains { inside(root, $0) } } }?.path
    }

    /// Hiding a rule hides the parts of its items that have a rule of their own (`RuleTraits.partOf`).
    func hides(rule: String) -> Bool {
        rules.contains(rule) || RuleTraits.of(rule).partOf.map(rules.contains) == true
    }

    public func hides(path: String, rule: String? = nil) -> Bool {
        if let rule, hides(rule: rule) { return true }
        // Nothing to compare with: do not resolve the path on disk.
        guard !paths.isEmpty else { return false }
        return Self.hidden(Self.forms(path), by: roots)
    }

    /// The ignored path that `path` holds, if any: moving it would move that one too.
    public func holds(path: String) -> String? { paths.isEmpty ? nil : Self.held(Self.forms(path), of: roots) }

    /// Why a path the user picks by hand stays where it is, or nil. A pick lets a `review` item through, so every
    /// place that takes one asks here too. `reasons` are the scan's: only a scan knows what an ignored rule covers.
    public func refusal(path: String, reasons: [String] = []) -> String? {
        if damaged { return "your hidden list can't be read" }
        if rulesUnknown { return "LightMac can't tell what the rules you chose to hide cover" }
        guard !paths.isEmpty else { return Self.holding(in: reasons) }
        let forms = Self.forms(path), roots = roots
        if Self.hidden(forms, by: roots) { return "you chose to hide it" }
        return Self.held(forms, of: roots).map(Self.holding) ?? Self.holding(in: reasons)
    }

    /// The paths of a long list that `refusal(path:)` would refuse. The hidden list's own paths are resolved once,
    /// not once per path.
    public func refused(_ paths: [String]) -> Set<String> {
        if damaged || rulesUnknown { return Set(paths) }
        let roots = roots
        guard !roots.isEmpty else { return [] }
        return Set(
            paths.filter {
                let forms = Self.forms($0)
                return Self.hidden(forms, by: roots) || Self.held(forms, of: roots) != nil
            })
    }

    public func allowed(_ items: [Item]) -> (items: [Item], refused: [Refusal]) {
        var out: (items: [Item], refused: [Refusal]) = ([], [])
        for item in items {
            if let why = refusal(path: item.path, reasons: item.reasons) {
                out.refused.append(Refusal(path: item.path, reason: why))
            } else {
                out.items.append(item)
            }
        }
        return out
    }

    private static let ignoredInside = ", which you chose to hide"
    static func holding(_ path: String) -> String { "holds \(Paths.tilde(path))\(ignoredInside)" }
    /// What `apply` said about an item that holds a hidden one.
    public static func holding(in reasons: [String]) -> String? { reasons.first { $0.hasSuffix(ignoredInside) } }

    /// Drops hidden items. An item that holds a hidden path, and every item while the list cannot
    /// be read, is left for the user to decide: never part of a one-click clean.
    public func apply(_ items: [Item]) -> [Item] {
        let roots = roots
        // Every folder above an item that is hidden, by its path or its rule: cleaning one would
        // move the hidden item too.
        var holding: [String: String] = [:]
        var shown: [(item: Item, forms: Set<String>)] = []
        for item in items {
            let p = Self.forms(item.path)
            guard hides(rule: item.rule) || Self.hidden(p, by: roots) else { shown.append((item, p)); continue }
            for form in p {
                var up = form
                while let parent = parentFolder(up), holding[parent] == nil { holding[parent] = item.path; up = parent }
            }
        }
        return shown.compactMap { item, p in
            var why: String?
            if damaged {
                why =
                    "your hidden list can't be read, so nothing is cleaned automatically (fix or remove \(Paths.tilde(Self.url().path)))"
            } else if let kept = Self.held(p, of: roots) ?? p.lazy.compactMap({ holding[$0] }).first {
                why = Self.holding(kept)
            }
            // An item that needs a decision anyway is told why too: a hand pick must see it.
            guard let why, item.tier <= .review, !item.reasons.contains(why) else { return item }
            var out = item
            out.tier = .review
            out.reasons.insert(why, at: 0)
            return out
        }
    }

    public func apply(_ findings: [FreshFinding]) -> [FreshFinding] {
        let roots = roots
        return findings.filter {
            let p = Self.forms($0.path)
            return !Self.hidden(p, by: roots) && Self.held(p, of: roots) == nil
        }
    }
}

extension Catalog {
    /// The list with each ignored rule turned into the paths it covers now, at and inside `picked`. A pick made
    /// without a new scan needs it: a scan leaves those paths out, so its report cannot tell. Read-only. Blocks for a
    /// moment, only when a rule is ignored.
    /// `home` is where provider rules look.
    public func resolve(_ list: IgnoreList, at picked: [String], home: String = Paths.home) -> IgnoreList {
        guard !list.rules.isEmpty, !list.damaged else { return list }
        var out = list
        guard problems.isEmpty, !rules.isEmpty else {
            out.rulesUnknown = true
            return out
        }
        let ignored = enabled.filter { list.rules.contains($0.id) }
        let isolated = Paths.isolated
        var found = ignored.filter { $0.kind == .path }.flatMap { Scanner.candidates($0).map(\.path) }
        // Homebrew's and Docker's items are no files a pick could move.
        for rule in ignored where rule.kind == .provider && !["homebrew", "docker"].contains(rule.provider) {
            found += Providers.run(rule, config: expansion, options: ScanOptions(), home: home, isolated: isolated).candidates.map(\.path)
        }
        let matcher = ArtifactMatcher(ignored)
        let picks = Set(picked).map { (path: $0, forms: IgnoreList.forms($0)) }
        if !matcher.rules.isEmpty { found += builds(matcher, at: picks, isolated: isolated) }
        // Only what a pick would take along, or sits in: the rest says nothing about it.
        out.paths += found.filter { path in
            let f = IgnoreList.forms(path)
            return picks.contains { IgnoreList.anyInside(f, $0.forms) || IgnoreList.anyInside($0.forms, f) }
        }
        return out
    }

    /// The build folders `matcher` finds in, at and around the picks. A project root, a link or a person may spell a
    /// folder otherwise than the disk does, so places are compared in every form.
    private func builds(_ matcher: ArtifactMatcher, at picks: [(path: String, forms: Set<String>)], isolated: Bool) -> [String] {
        var found: [String] = []
        for root in expansion.existingRoots(home: Paths.home, isolated: isolated) {
            let rootForms = IgnoreList.forms(root), realRoot = IgnoreList.real(root)
            var whole = false
            for pick in picks where !whole {
                if IgnoreList.anyInside(rootForms, pick.forms) {
                    whole = true
                } else if IgnoreList.anyInside(pick.forms, rootForms) {
                    // Spelled as the disk does, one look along the way is enough.
                    if pick.path.hasPrefix(root + "/"), IgnoreList.real(pick.path) == realRoot + pick.path.dropFirst(root.count) {
                        found += Artifacts.walk(
                            entry: pick.path, root: root, matcher: matcher, maxDepth: expansion.maxDepth, enclosing: true
                        )
                        .map(\.path)
                    } else {
                        whole = true
                    }
                }
            }
            if whole { found += Artifacts.walk(root: root, matcher: matcher, maxDepth: expansion.maxDepth).map(\.path) }
        }
        return found
    }
}

public struct FileIgnoreStore: IgnoreStore {
    public var home: String
    public init(home: String = Paths.home) { self.home = home }

    public func list() -> IgnoreList { IgnoreList.load(home: home) }

    public func add(_ entry: String) throws { try change(entry) { list, value in if !list.contains(value) { list.append(value) } } }
    public func remove(_ entry: String) throws { try change(entry) { list, value in list.removeAll { $0 == value } } }

    private func change(_ raw: String, _ edit: (inout [String], String) -> Void) throws {
        // One writer at a time: the app and `clm` may edit the list at the same moment.
        let dir = IgnoreList.url(home: home).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // No lock, no edit: an unlocked write could drop what another writer just added (as `PlanStore`).
        let lock = open(dir.path, O_RDONLY)
        guard lock >= 0 else { throw IgnoreError.unlocked(dir.path) }
        defer { close(lock) }
        guard flock(lock, LOCK_EX) == 0 else { throw IgnoreError.unlocked(dir.path) }
        defer { flock(lock, LOCK_UN) }
        var list = list()
        // Never write over a file we could not read: it may hold entries we would lose.
        if list.damaged { throw IgnoreError.damaged(IgnoreList.url(home: home).path) }
        let e = IgnoreList.entry(raw)
        if let p = e.path { edit(&list.paths, p) } else if let r = e.rule, !r.isEmpty { edit(&list.rules, r) }
        try list.save(home: home)
    }
}

public enum IgnoreError: Error, CustomStringConvertible {
    case damaged(String)
    case unlocked(String)
    public var description: String {
        switch self {
        case .damaged(let path): "the hidden list at \(path) can't be read; fix or remove it first"
        case .unlocked(let dir): "can't lock \(dir) to change the hidden list; nothing changed"
        }
    }
}

extension String {
    /// An engine's reason, "named after the app", as a line of its own.
    public var sentence: String { prefix(1).uppercased() + dropFirst() }
}
