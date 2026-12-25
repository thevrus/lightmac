// What Ask may know, and the only ways to read it. Everything here is a value copied at the
// time of the question: the tools read this snapshot and nothing else, so they cannot change
// the disk, run a command or reach the network. Tests/CleanKitTests/AskTests.swift holds that line.
import Foundation

public struct RuleNote: Sendable, Equatable {
    public var id: String
    public var name: String
    public var description: String?
    public var recommend: String?
    public var rebuild: String?
    public var bucket: String?
    public var group: String?

    public init(
        id: String, name: String, description: String? = nil, recommend: String? = nil, rebuild: String? = nil, bucket: String? = nil,
        group: String? = nil
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.recommend = recommend
        self.rebuild = rebuild
        self.bucket = bucket
        self.group = group
    }

    public init(_ rule: Rule) {
        self.init(
            id: rule.id, name: rule.name, description: rule.description, recommend: rule.recommend, rebuild: rule.rebuild,
            bucket: rule.bucket, group: rule.group)
    }

    /// How a row names an item the scan called "what (rule name)": the rule first, so it reads as words.
    /// "2.1.341 (Old Claude Code versions)" is "Old Claude Code version 2.1.341"; a build folder,
    /// "rocket/target (Rust target directories)", is "Rust build folder in rocket". Other names stay.
    public static func label(_ name: String, rule: RuleNote?) -> String {
        guard let rule, name.hasSuffix(" (\(rule.name))") else { return name }
        let what = String(name.dropLast(rule.name.count + 3))
        guard !what.isEmpty else { return name }
        if rule.bucket == "build", let slash = what.lastIndex(of: "/") {
            let kind = rule.group ?? rule.name.split(separator: " ").first.map(String.init) ?? rule.name
            return "\(kind) build folder in \(what[..<slash])"
        }
        return "\(singular(rule.name)) \(what)"
    }

    /// "Old Claude Code versions" to "Old Claude Code version": the last word only.
    static func singular(_ name: String) -> String {
        guard let space = name.lastIndex(of: " ") else { return one(name) }
        return String(name[...space]) + one(String(name[name.index(after: space)...]))
    }

    private static func one(_ word: String) -> String {
        if word.hasSuffix("ies") { return word.dropLast(3) + "y" }
        if word.hasSuffix("ss") || !word.hasSuffix("s") { return word }
        return String(word.dropLast())
    }
}

/// One thing behind its newest version, in the words Ask answers with.
public struct UpdateLine: Sendable, Equatable {
    public var name: String
    public var installed: String
    public var available: String
    public init(name: String, installed: String, available: String) {
        self.name = name
        self.installed = installed
        self.available = available
    }
}

/// What is behind its newest version, in three kinds: apps LightMac can update through Homebrew, apps that
/// update themselves, and command-line tools.
public struct UpdatesSummary: Sendable, Equatable {
    public var brew: [UpdateLine]
    public var elsewhere: [UpdateLine]
    public var tools: [UpdateLine]
    /// What could not be read, in plain words. Nil back from the reader means nothing could be read at all.
    public var problems: [String]
    public init(brew: [UpdateLine] = [], elsewhere: [UpdateLine] = [], tools: [UpdateLine] = [], problems: [String] = []) {
        self.brew = brew
        self.elsewhere = elsewhere
        self.tools = tools
        self.problems = problems
    }
    public var isEmpty: Bool { brew.isEmpty && elsewhere.isEmpty && tools.isEmpty }
}

/// What the Trash holds, and how much of it LightMac moved there and can still put back.
public struct TrashSize: Sendable, Equatable {
    public var bytes: UInt64
    public var undoable: UInt64
    public init(bytes: UInt64, undoable: UInt64 = 0) {
        self.bytes = bytes
        self.undoable = undoable
    }
}

public struct FreshSummary: Sendable, Equatable {
    public var score: FreshScore
    public var top: [FreshFinding]

    public init(score: FreshScore, top: [FreshFinding]) {
        self.score = score
        self.top = top
    }
}

public struct AskContext: Sendable {
    public var report: Report?
    public var previous: Report?
    public var rules: [RuleNote]
    /// Reads the fresh Mac score when a question needs it (it is slow to compute). Read-only.
    public var fresh: (@Sendable () async -> FreshSummary?)?
    public var now: Int64
    /// Live facts about this Mac (processes, battery, apps, memory). Read only when the question
    /// needs them. Nil: questions about them get "not available here".
    public var facts: (any MacFactsProvider)?
    /// The Activity screen's readers, for what apps use now (CPU, memory, energy). Read only when the question needs
    /// them. Nil: those questions get the live facts' answer instead.
    public var activity: ActivityReader?
    /// The System Data breakdown, read only when a question asks about it (it measures for a few
    /// seconds). Nil: the answer points to My Mac.
    public var space: (@Sendable () async -> SpaceReport?)?
    /// What starts with this Mac, read only when a question asks about it. Nil: the answer points to My Mac.
    public var startup: (@Sendable () async -> StartupReport?)?
    /// Duplicate files, read only when a question asks about them, and only after the user agreed to the look. Nil, or
    /// nil back: the answer points to the Duplicates page.
    public var duplicates: (@Sendable () async -> DuplicateReport?)?
    /// Homebrew's services, read only when a question asks about them. Nil: the answer points to My Mac.
    public var brewServices: (@Sendable () async -> BrewServicesState)?
    /// Connected accessories' charges (AirPods buds and case included), read only when a question asks about a
    /// named device's battery. Nil: the answer says so plainly, never with this Mac's battery.
    public var accessories: (@Sendable () async -> [AccessoryBattery])?
    /// This Mac's model, chip and macOS version, read only when a question asks what Mac this is.
    public var identity: (@Sendable () async -> MacIdentity)?
    /// What is behind its newest version, read only when a question asks about updates (it asks Homebrew).
    public var updates: (@Sendable () async -> UpdatesSummary?)?
    /// What LightMac already moved to the Trash, read only when a question asks about a past clean.
    public var history: (@Sendable () async -> [RemovalRecord])?
    /// Measures the Trash. Read only for an answer that leaves out what the scan found in it. Nil, or nil back: what
    /// the scan found there is the number.
    public var trash: (@Sendable () async -> TrashSize?)?
    /// The Trash folders of this user: what is inside them is left out of every answer.
    public var trashFolders: [String] = [Paths.home + "/.Trash"]
    /// Days without opening an app before it counts as unused. The app's Settings pick; 90 until set.
    public var unusedSpan: Int = FactsAnswerer.unusedDays

    public init(
        report: Report?, previous: Report? = nil, rules: [RuleNote] = [],
        fresh: (@Sendable () async -> FreshSummary?)? = nil, now: Int64 = Int64(Date().timeIntervalSince1970),
        facts: (any MacFactsProvider)? = nil
    ) {
        self.report = report
        self.previous = previous
        self.rules = rules
        self.fresh = fresh
        self.now = now
        self.facts = facts
    }

    public init(
        report: Report?, previous: Report? = nil, catalog: Catalog, fresh: (@Sendable () async -> FreshSummary?)? = nil,
        facts: (any MacFactsProvider)? = nil
    ) {
        let notes = catalog.rules.map(RuleNote.init)
        self.init(report: report, previous: previous, rules: notes, fresh: fresh, facts: facts)
    }
}

public enum AskGroup: String, Sendable, CaseIterable {
    case safe, needsDecision, inUse, protected, all

    func holds(_ tier: Tier) -> Bool {
        switch self {
        case .safe: AskVerdict(tier) == .safe
        case .needsDecision: AskVerdict(tier) == .decide
        case .inUse: AskVerdict(tier) == .inUse
        case .protected: AskVerdict(tier) == .keep
        case .all: true
        }
    }
}

/// Every tool the model may call. There is no case that writes, deletes, runs or fetches.
public enum AskToolCall: Sendable, Equatable {
    case listItems(group: AskGroup, limit: Int)
    case explainItem(query: String)
    case describeRule(query: String)
    case whatGrew(limit: Int)
    case freshScore(limit: Int)

    public var name: String {
        switch self {
        case .listItems: "listItems"
        case .explainItem: "explainItem"
        case .describeRule: "describeRule"
        case .whatGrew: "whatGrew"
        case .freshScore: "freshScore"
        }
    }

    public static let names = ["listItems", "explainItem", "describeRule", "whatGrew", "freshScore"]
}

public struct AskGrowth: Sendable, Equatable {
    public var item: AskItem
    public var grewBy: UInt64
    public var isNew: Bool
}

/// The read-only questions that can be put to a snapshot.
public struct AskTools: Sendable {
    public var context: AskContext

    public init(_ context: AskContext) { self.context = context }

    /// What the scan found, without what is in the Trash: moving that to the Trash frees nothing.
    var items: [Item] { (context.report?.items ?? []).filter { !inTrash($0.path) } }
    /// What the scan found in the Trash.
    var trashed: [Item] { (context.report?.items ?? []).filter { inTrash($0.path) } }

    func inTrash(_ path: String) -> Bool { Self.inTrash(path, folders: context.trashFolders) }

    /// Inside one of `folders`, or inside this user's Trash on another volume (`/Volumes/X/.Trashes/<uid>`). A folder
    /// a project calls `.Trash` is not the Trash.
    public static func inTrash(_ path: String, folders: [String], uid: UInt32 = getuid()) -> Bool {
        if folders.contains(where: { path.hasPrefix($0 + "/") }) { return true }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        return parts.count > 5 && parts[1] == "Volumes" && parts[3] == ".Trashes" && parts[4] == Substring(String(uid))
    }

    /// True when the answer leaves out what the scan found in the Trash, and says how much the Trash holds instead.
    public var findsTrash: Bool { !trashed.isEmpty }

    // MARK: Reads

    public func total(_ group: AskGroup) -> (bytes: UInt64, count: Int) {
        let held = items.filter { group.holds($0.tier) }
        return (held.reduce(0) { $0 + $1.bytes }, held.count)
    }

    public func biggest(_ group: AskGroup, limit: Int) -> [Item] {
        Array(items.filter { group.holds($0.tier) }.sorted { $0.bytes > $1.bytes }.prefix(max(0, limit)))
    }

    public func item(at path: String) -> Item? {
        let wanted = Paths.expand(path.trimmingCharacters(in: .whitespaces)).trimmingSuffix("/")
        return items.first { $0.path == wanted }
    }

    /// Items a path, a name or a rule id points at, biggest first.
    public func find(_ query: String) -> [Item] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard q.count >= 2 else { return [] }
        if let exact = item(at: query) { return [exact] }
        let path = Paths.expand(q).trimmingSuffix("/").lowercased()
        return items.filter {
            $0.path.lowercased().contains(path) || $0.name.lowercased().contains(q) || $0.rule.lowercased() == q
        }.sorted { $0.bytes > $1.bytes }
    }

    public func rules(matching query: String) -> [RuleNote] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard q.count >= 2 else { return [] }
        let exact = context.rules.filter { $0.id.lowercased() == q || $0.name.lowercased() == q }
        return exact.isEmpty ? context.rules.filter { $0.id.lowercased().contains(q) || $0.name.lowercased().contains(q) } : exact
    }

    public func rule(id: String) -> RuleNote? { context.rules.first { $0.id == id } }

    /// What is new or bigger than in the scan before, by how much, most first. Nil: no scan to compare with.
    public func grew(limit: Int) -> [AskGrowth]? {
        guard let old = context.previous, context.report != nil else { return nil }
        let before = Dictionary(old.items.map { ($0.path, $0.bytes) }, uniquingKeysWith: { a, _ in a })
        let grown = items.compactMap { item -> AskGrowth? in
            let was = before[item.path]
            guard item.bytes > was ?? 0 else { return nil }
            return AskGrowth(item: AskItem(item), grewBy: item.bytes - (was ?? 0), isNew: was == nil)
        }
        return Array(grown.sorted { $0.grewBy > $1.grewBy }.prefix(max(0, limit)))
    }

    public func fresh() async -> FreshSummary? { await context.fresh?() }

    // MARK: Words

    static func size(_ bytes: UInt64) -> String {
        bytes.bytesText
    }

    static func words(_ verdict: AskVerdict) -> String {
        switch verdict {
        case .safe: "safe to clean"
        case .inUse: "in use, leave it for now"
        case .decide: "NOT safe by default: needs the user's decision"
        case .keep: "NOT safe: the user's data, never clean"
        }
    }

    public func line(_ item: Item) -> String {
        var s =
            "\(Paths.tilde(item.path)) (\(Self.size(item.bytes)), \(item.name)) is tier \(item.tier.rawValue): \(Self.words(AskVerdict(item.tier)))."
        if !item.reasons.isEmpty { s += " Why: " + item.reasons.joined(separator: "; ") + "." }
        if let back = item.rebuild ?? rule(id: item.rule)?.rebuild { s += " To get it back: \(back)" }
        return s
    }

    /// When the scan was made and how much each group holds.
    public func overview() -> String {
        guard let report = context.report else { return "No scan yet." }
        let hours = max(0, context.now - report.scannedAt) / 3600
        let age = hours < 1 ? "less than an hour ago" : hours < 48 ? "\(hours) hours ago" : "\(hours / 24) days ago"
        var lines = ["Scan from \(age): \(report.items.count) items, \(Self.size(report.items.reduce(0) { $0 + $1.bytes }))."]
        for (group, label) in [
            (AskGroup.safe, "Safe to clean (junk, cold, idle)"), (.needsDecision, "Needs the user's decision (review)"),
            (.inUse, "In use (warm, hot)"), (.protected, "Protected, never cleaned"),
        ] {
            let t = total(group)
            if t.count > 0 { lines.append("\(label): \(Self.size(t.bytes)) in \(t.count) items.") }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: The tools

    /// Runs one tool and returns its text. Reads the snapshot only.
    public func run(_ call: AskToolCall) async -> String {
        guard context.report != nil else { return "No scan yet. Tell the user to scan first." }
        switch call {
        case .listItems(let group, let limit):
            let found = biggest(group, limit: min(max(limit, 1), 10))
            let t = total(group)
            guard !found.isEmpty else { return "No items in group \(group.rawValue)." }
            return (["\(group.rawValue): \(Self.size(t.bytes)) in \(t.count) items. Biggest:"] + found.map(line)).joined(separator: "\n")
        case .explainItem(let query):
            let found = find(query)
            guard !found.isEmpty else { return "Nothing in the scan matches \"\(Self.clip(query, 80))\"." }
            var lines = found.prefix(3).map(line)
            if let note = rule(id: found[0].rule), let text = note.description ?? note.recommend {
                lines.append("About \(note.name): \(Self.clip(text, 300))")
            }
            if found.count > 3 { lines.append("\(found.count - 3) more items match.") }
            return lines.joined(separator: "\n")
        case .describeRule(let query):
            let found = rules(matching: query)
            guard !found.isEmpty else { return "No rule matches \"\(Self.clip(query, 80))\"." }
            return found.prefix(3).map { note in
                var s = "\(note.name) (\(note.id))"
                if let d = note.description { s += ": \(Self.clip(d, 300))" }
                if let r = note.recommend { s += " Advice: \(Self.clip(r, 200))" }
                if let b = note.rebuild { s += " To get it back: \(b)" }
                return s
            }.joined(separator: "\n")
        case .whatGrew(let limit):
            guard let grown = grew(limit: min(max(limit, 1), 10)) else { return "There is no earlier scan to compare with." }
            guard !grown.isEmpty else { return "Nothing grew since the scan before." }
            return grown.map { g in
                let how = g.isNew ? "is new, \(Self.size(g.grewBy))" : "grew by \(Self.size(g.grewBy)) to \(Self.size(g.item.bytes))"
                return "\(Paths.tilde(g.item.path)) (\(g.item.name)) \(how). Tier \(g.item.tier.rawValue): \(Self.words(g.item.verdict))."
            }.joined(separator: "\n")
        case .freshScore(let limit):
            guard let fresh = await fresh() else { return "The fresh Mac score is not available." }
            var lines = [
                "Fresh Mac score: \(Self.size(fresh.score.bytes)) in \(fresh.score.items) items that no installed app or tool owns. These are leftovers to look at, not a list that is safe to delete."
            ]
            lines += fresh.top.prefix(min(max(limit, 0), 5)).map {
                "\(Paths.tilde($0.path)) (\(Self.size($0.bytes))): \(Self.clip($0.reason, 120))"
            }
            return lines.joined(separator: "\n")
        }
    }

    static func clip(_ s: String, _ n: Int) -> String { s.count > n ? s.prefix(n) + "…" : s }
}
