// The interfaces between modules. Each module implements its own; the app and `clm` depend only on
// these, so a module can be built against the fakes in Fakes.swift.
import Foundation

public protocol ScanService: Sendable {
    /// A full or incremental scan. Never changes the disk.
    func scan(progress: (@Sendable (ScanProgress) -> Void)?) async -> Report
}

public struct ScanProgress: Sendable, Equatable {
    public enum Stage: Sendable, Equatable {
        case searching
        case projects(done: Int, total: Int)
        case measuring
    }
    public var stage: Stage
    public var foldersRead: Int
    public var bytesFound: UInt64
    public init(stage: Stage = .measuring, foldersRead: Int, bytesFound: UInt64) {
        self.stage = stage
        self.foldersRead = foldersRead
        self.bytesFound = bytesFound
    }
}

/// "Never show me this." An entry is an absolute path (it hides itself and what is inside it) or
/// a rule id. Every scan and the fresh finder read the list themselves; the app only edits it.
public protocol IgnoreStore: Sendable {
    func list() -> IgnoreList
    func add(_ entry: String) throws
    func remove(_ entry: String) throws
}

/// Why a path was refused. Refusals are never silent: the UI and `clm` show each one.
public struct Refusal: Codable, Sendable, Equatable {
    /// The remover's reason for what another account owns (`RemovalGuard`). The app has its own words for this one.
    public static let notYours = "not owned by you"
    public var path: String
    public var reason: String
    public init(path: String, reason: String) {
        self.path = path
        self.reason = reason
    }
}

/// What a removal would do, decided before anything moves. The executor acts only on
/// exactly this set; if the disk changed since planning, the item is refused, not removed.
public struct RemovalPlan: Codable, Sendable {
    public var items: [Item]
    public var refused: [Refusal]
    public var bytes: UInt64 { items.reduce(0) { $0 + $1.bytes } }
    public init(items: [Item], refused: [Refusal]) {
        self.items = items
        self.refused = refused
    }
}

/// One item moved to the Trash: where it was, where it went.
public struct MovedItem: Codable, Sendable, Equatable {
    public var original: String
    public var trashed: String
    public var bytes: UInt64
    public init(original: String, trashed: String, bytes: UInt64) {
        self.original = original
        self.trashed = trashed
        self.bytes = bytes
    }
}

/// A journal entry, written before the first move and completed after the last.
public struct RemovalRecord: Codable, Sendable, Identifiable {
    public var id: String
    public var date: Date
    public var moved: [MovedItem]
    public var refused: [Refusal]
    public var undone: Bool
    public var bytes: UInt64 { moved.reduce(0) { $0 + $1.bytes } }
    public init(id: String, date: Date, moved: [MovedItem], refused: [Refusal], undone: Bool = false) {
        self.id = id
        self.date = date
        self.moved = moved
        self.refused = refused
        self.undone = undone
    }
}

public struct UndoResult: Codable, Sendable {
    public var restored: [String]
    public var failed: [Refusal]
    public init(restored: [String], failed: [Refusal]) {
        self.restored = restored
        self.failed = failed
    }
}

public protocol Remover: Sendable {
    /// Picks what may go: only tiers up to `maxTier` and never above `.idle` unless the
    /// user picked the item by hand (`picked`). Checks the protected list.
    func plan(_ items: [Item], maxTier: Tier, picked: Set<String>) -> RemovalPlan
    /// Moves the plan's items to the Trash and records the journal. Never deletes.
    func execute(_ plan: RemovalPlan) async throws -> RemovalRecord
    /// The same, telling `progress` the bytes moved so far after each item that moves. Reporting only: what moves,
    /// the journal and the record are exactly as `execute(_:)` makes them; the last report equals the record's bytes.
    /// `progress` runs while the remover holds its locks: it must return at once and never call the remover.
    func execute(_ plan: RemovalPlan, progress: @escaping @Sendable (UInt64) -> Void) async throws -> RemovalRecord
    func undo(_ recordID: String) async throws -> UndoResult
    func history() -> [RemovalRecord]
    /// The Trash folders this remover moves into: what is in them is thrown away already.
    var trashFolders: [String] { get }
}

extension Remover {
    /// Fakes and test doubles move into the home Trash unless they say otherwise.
    public var trashFolders: [String] { [Paths.home + "/.Trash"] }

    /// A remover that cannot tell as it goes says it once, at the end.
    public func execute(_ plan: RemovalPlan, progress: @escaping @Sendable (UInt64) -> Void) async throws -> RemovalRecord {
        let record = try await execute(plan)
        progress(record.bytes)
        return record
    }
}

public struct InstalledApp: Codable, Sendable, Identifiable, Equatable {
    public var id: String { path }
    public var bundleID: String
    public var name: String
    public var path: String
    public var version: String?
    public var bytes: UInt64
    public var cask: String?
    public init(bundleID: String, name: String, path: String, version: String?, bytes: UInt64, cask: String?) {
        self.bundleID = bundleID
        self.name = name
        self.path = path
        self.version = version
        self.bytes = bytes
        self.cask = cask
    }
}

public enum Confidence: String, Codable, Sendable, Comparable, CaseIterable {
    case certain, likely, possible
    public static func < (a: Confidence, b: Confidence) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }
}

public struct Leftover: Codable, Sendable, Identifiable, Equatable {
    public var id: String { path }
    public var path: String
    public var bytes: UInt64
    public var confidence: Confidence
    /// Plain words: "named after the app's bundle ID", "listed in the cask's zap stanza".
    public var reason: String
    /// Selected by default. For an uninstall: certain, and nothing holds it (`held`). Likely rows are listed unticked.
    public var preselected: Bool
    /// Something holds it back (another app claims it, it holds documents, it could not be read): never ticked. The
    /// recheck before the move refuses a ticked row that became held. Nil when the finder did not say.
    public var held: Bool?
    /// Left behind by an app that may not be gone: it is still in the Trash, or Spotlight could not be asked. A person may
    /// name it by itself; asking for a whole app's leftovers, or all of them, does not take it.
    public var unsure: Bool?
    /// False when part of it could not be read: `bytes` is then only a lower bound; show "unknown".
    public var sizeKnown: Bool
    /// The item on disk when it was listed. The recheck before the move refuses another item at the same path.
    public var disk: DiskID?
    /// The Library folder it was found right inside, when the finder knows it. Its word is `UninstallWords.kind(of:)`.
    public var kind: LeftoverKind?
    public init(path: String, bytes: UInt64, confidence: Confidence, reason: String, preselected: Bool, sizeKnown: Bool = true) {
        self.path = path
        self.bytes = bytes
        self.confidence = confidence
        self.reason = reason
        self.preselected = preselected
        self.sizeKnown = sizeKnown
    }
}

/// A file or folder's device and inode: which item a path held at one moment.
public struct DiskID: Codable, Sendable, Equatable, Hashable {
    public var dev: Int64
    public var ino: UInt64
    public init(dev: Int64, ino: UInt64) {
        self.dev = dev
        self.ino = ino
    }
}

public struct UninstallPlan: Codable, Sendable {
    public var app: InstalledApp
    public var leftovers: [Leftover]
    /// Apps that must quit first, background items to stop.
    public var notes: [String]
    /// What belongs to the app but is never a row: it stays, with the reason (needs a password, shared, part of macOS).
    public var kept: [Refusal]
    public init(app: InstalledApp, leftovers: [Leftover], notes: [String], kept: [Refusal] = []) {
        self.app = app
        self.leftovers = leftovers
        self.notes = notes
        self.kept = kept
    }
}

public protocol Uninstaller: Sendable {
    func installedApps() async -> [InstalledApp]
    /// Leftovers of an installed app, or of apps already deleted (`orphans`).
    func plan(for app: InstalledApp) async -> UninstallPlan
    func orphans() async -> [Leftover]
    /// Right before the move: the picked leftovers of `plan` that may no longer go, each with the reason.
    func recheck(_ plan: UninstallPlan, picked: Set<String>) async -> [Refusal]
}

/// How an app is licensed, from our curated catalog (Homebrew has no license data for casks).
public enum Pricing: String, Codable, Sendable {
    case free, openSource, paid, unknown
}

public struct CatalogApp: Codable, Sendable, Identifiable, Equatable {
    public var id: String { token }
    public var token: String
    public var name: String
    public var summary: String
    public var homepage: String
    public var pricing: Pricing
    public var installs30d: Int
    public var installed: Bool
    /// The version Homebrew installs today. Nil when it does not say.
    public var version: String?
    /// The oldest macOS it runs on, "14". Nil when Homebrew does not say.
    public var minimumMacOS: String?
    /// Where the app is, when it is on this Mac and Homebrew did not install it. Homebrew neither updates nor removes it.
    public var outsidePath: String?
    /// What Homebrew's cask says beyond its one line. Nil when it was not read.
    public var facts: CaskFacts?
    /// Another edition of this app that is on this Mac: the nightly beside the regular one. Nil when this one is here.
    public var edition: OtherEdition?
    public var isHere: Bool { installed || outsidePath != nil }
    public init(
        token: String, name: String, summary: String, homepage: String, pricing: Pricing, installs30d: Int, installed: Bool,
        version: String? = nil, minimumMacOS: String? = nil, outsidePath: String? = nil, edition: OtherEdition? = nil,
        facts: CaskFacts? = nil
    ) {
        self.facts = facts
        self.token = token
        self.name = name
        self.summary = summary
        self.homepage = homepage
        self.pricing = pricing
        self.installs30d = installs30d
        self.installed = installed
        self.version = version
        self.minimumMacOS = minimumMacOS
        self.outsidePath = outsidePath
        self.edition = edition
    }
}

public struct OtherEdition: Codable, Sendable, Equatable {
    /// As its file is called: "T3 Code (Nightly)".
    public var name: String
    public var path: String
    /// macOS sees one app: both casks go by the same bundle ids, or their files have one name.
    public var sameApp: Bool
    /// Both can be on the Mac: their files have different names.
    public var fitsBeside: Bool
    public init(name: String, path: String, sameApp: Bool, fitsBeside: Bool) {
        self.name = name
        self.path = path
        self.sameApp = sameApp
        self.fitsBeside = fitsBeside
    }
}

/// Facts from one cask, as Homebrew writes them: no text of our own and nothing fetched elsewhere.
public struct CaskFacts: Codable, Sendable, Equatable {
    public enum Chip: String, Codable, Sendable { case intel, arm }
    /// `auto_updates`: the app updates itself.
    public var updatesItself: Bool
    public var downloadHost: String?
    /// The only kind of Mac it runs on, from `depends_on.arch`.
    public var onlyOn: Chip?
    /// `caveats_rosetta`: it runs on Apple silicon through Rosetta.
    public var needsRosetta: Bool
    public var caveats: String?
    public var installs: [String]

    public init(
        updatesItself: Bool = false, downloadHost: String? = nil, onlyOn: Chip? = nil, needsRosetta: Bool = false,
        caveats: String? = nil, installs: [String] = []
    ) {
        self.updatesItself = updatesItself
        self.downloadHost = downloadHost
        self.onlyOn = onlyOn
        self.needsRosetta = needsRosetta
        self.caveats = caveats
        self.installs = installs
    }
}

public struct AppGroup: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var title: String
    public var tokens: [String]
    public var pick: String?
    public init(id: String, title: String, tokens: [String], pick: String?) {
        self.id = id
        self.title = title
        self.tokens = tokens
        self.pick = pick
    }
}

public enum InstallEvent: Sendable, Equatable {
    case started(token: String)
    case output(token: String, line: String)
    /// How much of the download is in, 0...1, when Homebrew knows the total.
    case progress(token: String, fraction: Double)
    case finished(token: String, ok: Bool, message: String?)
}

public protocol AppInstaller: Sendable {
    var homebrewInstalled: Bool { get }
    func catalog() async throws -> [CatalogApp]
    func groups() -> [AppGroup]
    /// Installs casks one at a time. Never runs without an explicit user action.
    func install(_ tokens: [String], events: @escaping @Sendable (InstallEvent) -> Void) async throws
}

extension Item {
    /// An item the user picked by hand outside a scan (an app bundle or a leftover).
    /// Tier is `review`, so it can only be removed through `picked`, never by the one-click clean.
    public static func picked(path: String, bytes: UInt64, name: String, reason: String) -> Item {
        Item(
            path: path, rule: "picked", name: name, group: "", bucket: "picked", cost: .data, tier: .review,
            reasons: [reason], rebuild: nil,
            measure: {
                var m = Measure(); m.bytes = bytes; return m
            }())
    }
}

extension Item {
    /// The rule of an item picked by hand with only the user's choice behind it (Analyze's Space map): no rule and no
    /// finder vouches for what it is. The remover's guard refuses more for these (`RemovalGuard.handPickRefusal`): an
    /// app, a whole app's data folder, a project with unsaved changes.
    public static let handPickRule = "hand-picked"

    /// `picked`, marked as chosen freely by hand (`handPickRule`).
    public static func handPicked(path: String, bytes: UInt64, name: String, reason: String) -> Item {
        var item = picked(path: path, bytes: bytes, name: name, reason: reason)
        item.rule = handPickRule
        return item
    }
}

extension Remover {
    /// Turns an uninstall into a removal plan: the app bundle plus the leftovers the user ticked.
    /// Goes through `plan(_:maxTier:picked:)`, so the protected list and every guard still apply.
    public func plan(uninstall: UninstallPlan, picked: Set<String>) -> RemovalPlan {
        var items = [Item.picked(path: uninstall.app.path, bytes: uninstall.app.bytes, name: uninstall.app.name, reason: "the app")]
        items += uninstall.leftovers.filter { picked.contains($0.path) }.map {
            Item.picked(path: $0.path, bytes: $0.bytes, name: uninstall.app.name, reason: $0.reason)
        }
        let result = plan(items, maxTier: .idle, picked: Set(items.map(\.path)))
        // All or nothing for the app: if the bundle itself is refused, its leftovers stay too.
        guard result.items.contains(where: { $0.path == uninstall.app.path }) else {
            let bundleRefusal = result.refused.filter { $0.path == uninstall.app.path }
            let held = items.dropFirst().map { Refusal(path: $0.path, reason: "kept because the app itself cannot be removed") }
            return RemovalPlan(items: [], refused: bundleRefusal + held)
        }
        return result
    }
}

/// Settings the executor honours. The Trash is the user's: we never empty it unless asked.
public struct TrashPolicy: Codable, Sendable, Equatable {
    /// "Empty Trash when cleaning". Off by default; some people keep the Trash as a backup.
    public var emptyWhenCleaning: Bool
    /// When emptying, only items trashed at least this many days ago (nil = all).
    public var olderThanDays: Int?
    /// Set when the Trash is emptied after a clean, to that clean's removal ID. Then the Trash is kept whole while it
    /// holds anything else LightMac moved in the last `recentDays` days: Finder can only empty all of it, and Undo
    /// must keep working for those. The clean itself was confirmed as "Clean and Empty Trash".
    public var afterClean: String?
    /// How long what LightMac moved stays safe from emptying after a clean.
    public static let recentDays = 7
    public init(emptyWhenCleaning: Bool = false, olderThanDays: Int? = nil, afterClean: String? = nil) {
        self.emptyWhenCleaning = emptyWhenCleaning
        self.olderThanDays = olderThanDays
        self.afterClean = afterClean
    }
}

/// Who a path belongs to. No owner means it is something a fresh install would not have.
public enum Owner: Codable, Sendable, Equatable {
    case system  // part of a clean macOS (baseline)
    case app(bundleID: String)  // an installed app
    case tool(name: String)  // a command-line tool still installed
    case user  // made by the user: documents, keys, repos, settings of kept apps
    case none  // nobody: a leftover
}

public enum FreshKind: String, Codable, Sendable, CaseIterable {
    case appLeftover, launchItem, loginItem, toolchain, dotfile, aiModel, other
}

public struct FreshFinding: Codable, Sendable, Identifiable, Equatable {
    public var id: String { path }
    public var path: String
    public var bytes: UInt64
    public var kind: FreshKind
    public var owner: Owner
    public var confidence: Confidence
    /// Plain words, shown to the user: "launch agent for an app that is no longer installed".
    public var reason: String
    public init(path: String, bytes: UInt64, kind: FreshKind, owner: Owner, confidence: Confidence, reason: String) {
        self.path = path
        self.bytes = bytes
        self.kind = kind
        self.owner = owner
        self.confidence = confidence
        self.reason = reason
    }
}

/// How far from a fresh install this Mac is: bytes and items with no owner.
public struct FreshScore: Codable, Sendable, Equatable {
    public var bytes: UInt64
    public var items: Int
    public init(bytes: UInt64, items: Int) {
        self.bytes = bytes
        self.items = items
    }
}

public protocol FreshFinder: Sendable {
    /// Everything beyond the baseline, with its owner. Never returns `.user` or `.system` paths as removable.
    func findings() async -> [FreshFinding]
    func score(_ findings: [FreshFinding]) -> FreshScore
}

/// Health and identity of this Mac. Read-only, no root, no network; every value may be missing.
public protocol MacHealth: Sendable {
    func snapshot() async -> MacSnapshot
    /// Only when the user asks to see it. Never log, store or send it.
    func serialNumber() -> String?
}

/// What an answer says about one item. Decided from the item's tier by code, never by the model.
public enum AskVerdict: String, Codable, Sendable, CaseIterable {
    /// junk, cold, idle: the one-click clean may take it.
    case safe
    /// warm, hot: in use, leave it for now.
    case inUse
    /// review: only the user can decide.
    case decide
    /// protected: real data, never cleaned.
    case keep

    public init(_ tier: Tier) {
        if tier.autoCleanable {
            self = .safe
            return
        }
        switch tier {
        case .review: self = .decide
        case .protected: self = .keep
        default: self = .inUse
        }
    }
}

/// One item an answer points at, so the app can offer "Show these in Clean".
public struct AskItem: Codable, Sendable, Equatable, Identifiable {
    public var id: String { path }
    public let path: String
    public let name: String
    public let tier: Tier
    public let bytes: UInt64
    /// Always from the tier: nothing, not even decoded JSON, can set it apart.
    public var verdict: AskVerdict { AskVerdict(tier) }

    public init(path: String, name: String, tier: Tier, bytes: UInt64) {
        self.path = path
        self.name = name
        self.tier = tier
        self.bytes = bytes
    }

    enum CodingKeys: String, CodingKey { case path, name, tier, bytes, verdict }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            path: try c.decode(String.self, forKey: .path), name: try c.decode(String.self, forKey: .name),
            tier: try c.decode(Tier.self, forKey: .tier), bytes: try c.decode(UInt64.self, forKey: .bytes))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(path, forKey: .path)
        try c.encode(name, forKey: .name)
        try c.encode(tier, forKey: .tier)
        try c.encode(bytes, forKey: .bytes)
        try c.encode(verdict, forKey: .verdict)
    }

    public init(_ item: Item) {
        self.init(path: item.path, name: item.name, tier: item.tier, bytes: item.bytes)
    }
}

/// Who wrote an answer: the on-device model, or the built-in rules.
public enum AskSource: String, Codable, Sendable {
    case model, rules
}

public struct AskAnswer: Codable, Sendable, Equatable {
    /// Short and plain. Shown as is.
    public var text: String
    public var items: [AskItem]
    public var source: AskSource
    /// Why the on-device model did not answer, when it did not: "Apple Intelligence is off".
    public var note: String?
    /// The live facts the answer was written from, as compact lines with the time of the sample.
    /// Nil for answers from the scan alone.
    public var facts: String?
    /// A screen that can act on the answer. Ask itself never changes anything.
    public var next: AskNextStep?

    public init(
        text: String, items: [AskItem], source: AskSource, note: String? = nil, facts: String? = nil, next: AskNextStep? = nil
    ) {
        self.text = text
        self.items = items
        self.source = source
        self.note = note
        self.facts = facts
        self.next = next
    }
}

/// Where the user can act on an answer. Opening it changes nothing by itself.
public enum AskNextStep: String, Codable, Sendable {
    /// Clean, with its one button. The answer said what is safe.
    case clean
    /// Analyze: one folder at a time, by size.
    case analyze
    /// The lists of their own: unused projects, files of deleted apps, newer versions, and what was moved.
    case projects, leftovers, updates, history
    /// Apps > Installed, where an app can be uninstalled after a confirmation.
    case uninstall
    /// My Mac > What is System Data?, the read-only breakdown.
    case systemData
    /// My Mac > Starts with your Mac, the read-only list of what launches at login.
    case startup
    /// Clean > Duplicate files, opened on its question about the copies selected at first.
    case duplicates
    /// Activity: what each app uses now, live. Read only; its one action is an app's own Quit, pressed there.
    case activity
    /// Tools > Clean screen: every screen black to wipe, keys and clicks do nothing. The answer's button starts it.
    case screenWipe
    /// Tools > Keep screen on: the display stays on until switched off or LightMac quits. The button switches it on.
    case keepAwake
}

public enum AskAvailability: Sendable, Equatable {
    case available
    case unavailable(String)
}

public protocol Asker: Sendable {
    var availability: AskAvailability { get }
    /// Answers from the last scan. Suggest only: never changes the disk, never uses the network,
    /// never records the question.
    func ask(_ question: String) async -> AskAnswer
}
