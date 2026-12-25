// The saved index: the last report plus the sizes of big folders and the journal event
// id they were measured at. A rescan replays the journal since then and re-reads only
// changed branches; everything else comes from the index.
import Darwin
import Dispatch
import Foundation

public struct IndexSettings: Sendable {
    /// The index file. Nil: always walk everything and save nothing.
    public var url: URL?
    /// A full walk at least this often catches anything the journal could not tell.
    public var maxAge: Int64 = 86_400
    /// Above this many changed folders, a full walk is cheaper than replaying.
    public var maxChanges = 40_000
    /// Besides item folders, a folder's size is saved when its subtree holds at least
    /// this many files and folders. Smaller ones are cheap to read again; saving only
    /// folders with many subfolders made a change in a wide folder (a package cache
    /// root) re-read every small package below it.
    public var minSavedEntries: UInt64 = 256
    /// False: when only a full walk could answer, measure nothing, keep the saved index, and say
    /// so in `ScanStats.needsFullWalk`. For scans nobody is waiting for.
    public var allowFullWalk = true
    /// The priority of the walk's helper threads. The caller sets the priority of its own thread.
    public var priority: DispatchQoS.QoSClass = .userInitiated
    public var journal: any ChangeJournal

    public init(url: URL?, journal: any ChangeJournal = FSEventsJournal()) {
        self.url = url
        self.journal = journal
    }

    /// `~/Library/Application Support/clmfm/index.json` under `Paths.home`, unless
    /// `CLM_NO_INDEX=1`.
    public static var standard: IndexSettings {
        if ProcessInfo.processInfo.environment["CLM_NO_INDEX"] == "1" { return .off }
        return IndexSettings(url: URL(fileURLWithPath: Paths.supportFolder + "/index.json"))
    }

    public static var off: IndexSettings { IndexSettings(url: nil) }
}

public struct ScanStats: Sendable, Equatable {
    public var full: Bool
    /// Why a full walk happened, or what the incremental one did.
    public var reason: String
    public var foldersRead: Int
    public var changedFolders: Int
    /// Nothing was measured: it takes a full walk, and `IndexSettings.allowFullWalk` was off.
    public var needsFullWalk = false
    /// What went wrong on the side without changing the result: "index could not be saved: <reason>".
    public var notes: [String] = []
}

struct ScanIndex: Codable {
    /// Raise it when the saved form changes, or when a fix changes the facts or advice saved here
    /// (5: folders with only a `.poo.json`, simulators with app data; 6: hand-made tags deep in build folders; 7: package
    /// cache entries, `entries`; 8: hand-made tags at any depth in build folders; 9: other version control folders and
    /// secrets in build folders, `Item.projectHold` on warm items; 10: rule ids renamed): an older file is then neither reused
    /// nor shown.
    static let currentVersion = 10
    var version = currentVersion
    var fingerprint: String
    var journal: String
    var eventID: UInt64
    var fullAt: Int64
    var updatedAt: Int64
    var dirs: [String: SavedDir]
    /// The top-level paths the sizes were measured under. Hard links and clones are counted
    /// per root, so a saved size is only right inside the root it was measured in.
    var roots: [String]
    var report: Report?
    /// Project and git facts from the last scan. Nil in an index written before this was saved.
    var artifacts: Artifacts.Cache? = nil
    /// What the last scan read of each package cache entry (`Scanner.oldCacheEntries`), by path.
    var entries: [String: SavedEntry]? = nil

    static func load(_ url: URL) -> ScanIndex? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ScanIndex.self, from: data)
    }

    /// Writes the index; nil when it was saved, else why not. A failed save only costs the next scan a full walk.
    @discardableResult
    func save(_ url: URL) -> String? {
        do {
            let data = try JSONEncoder().encode(self)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

/// Compact on disk: `[id, bytes, files, dirs, errors, newest]`, then `1` when split, or `0` or `1`
/// then the folders in iCloud when there are any.
extension SavedDir: Codable {
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        id = try c.decode(UInt64.self)
        m = Measure()
        m.bytes = try c.decode(UInt64.self)
        m.files = try c.decode(UInt64.self)
        m.dirs = try c.decode(UInt64.self)
        m.errors = try c.decode(UInt64.self)
        m.newest = try c.decode(Int64.self)
        split = c.isAtEnd ? false : try c.decode(Int.self) == 1
        m.inCloud = c.isAtEnd ? 0 : try c.decode(UInt64.self)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(id)
        try c.encode(m.bytes)
        try c.encode(m.files)
        try c.encode(m.dirs)
        try c.encode(m.errors)
        try c.encode(m.newest)
        if split || m.inCloud > 0 { try c.encode(split ? 1 : 0) }
        if m.inCloud > 0 { try c.encode(m.inCloud) }
    }
}

struct MeasureRun {
    var measures: [Measure]
    var stats: ScanStats
    var index: ScanIndex?
}

/// One read of the journal and the saved index, shared by the project cache and the size walk
/// so a scan does not settle or load twice.
struct MeasurePrep {
    var old: ScanIndex?
    var mark: JournalMark?
    var until: UInt64
    var identity: String
}

enum IndexedMeasure {
    /// Settles the journal and loads the index. `run` does this itself when no prep is passed.
    static func prepare(_ settings: IndexSettings, home: String = Paths.home) -> MeasurePrep {
        let mark = settings.url.flatMap { settings.journal.settle(in: $0.deletingLastPathComponent().path) }
        return MeasurePrep(
            old: settings.url.flatMap(ScanIndex.load), mark: mark, until: settings.journal.currentID(),
            identity: settings.journal.identity(of: home) ?? "")
    }

    /// Measures `paths` (items, possibly nested) with one walk, reusing the saved index
    /// when the journal says what changed since.
    static func run(
        paths: [String], fingerprint: String, settings: IndexSettings, now: Int64,
        progress: (@Sendable (ScanProgress) -> Void)?, prep given: MeasurePrep? = nil, replayed: JournalChanges? = nil,
        replayFailed: Bool = false
    ) -> MeasureRun {
        let trace = Trace()
        let paths = paths.map { $0.count > 1 && $0.hasSuffix("/") ? String($0.dropLast()) : $0 }
        let roots = topLevel(paths)
        let prep = given ?? prepare(settings)
        let mark = prep.mark
        let until = prep.until
        let identity = prep.identity
        var reuse: Reuse?
        var changed = 0
        var reason: String
        let old = prep.old
        trace.mark("load index (\(old?.dirs.count ?? 0) folders)")
        if settings.url == nil {
            reason = "index off"
        } else if let old {
            let decision = decide(
                old, roots: roots, identity: identity, until: until, mark: mark, now: now, settings, replayed: replayed,
                replayFailed: replayFailed)
            switch decision {
            case .full(let why): reason = why
            case .incremental(let changes):
                changed = changes.folders.count
                var dirty = Set<String>()
                // Saving the index changes its folder: that alone is not a change worth re-reading.
                for f in changes.folders where !settings.isOwnFolder(f) {
                    addAncestors(f, to: &dirty)
                }
                for r in changes.rescan { addAncestors(r, to: &dirty) }
                // An item not measured last time must be reached and saved.
                for p in paths where old.dirs[p] == nil { addAncestors(p, to: &dirty) }
                reuse = Reuse(dirs: old.dirs, dirty: dirty, rescan: changes.rescan)
                reason = "\(changed) changed folders since the last scan"
                // Saved folder sizes do not depend on the rules: new rules need only their new
                // item paths read (made dirty above), not a full walk.
                if old.fingerprint != fingerprint { reason = "rules changed, new items read; " + reason }
            }
        } else {
            reason = "no index"
        }

        trace.mark("journal: \(reason)")
        if reuse == nil && !settings.allowFullWalk {
            let stats = ScanStats(full: false, reason: reason, foldersRead: 0, changedFolders: 0, needsFullWalk: true)
            return MeasureRun(measures: [], stats: stats, index: nil)
        }
        let walk = Walk(
            reuse: reuse, wanted: Set(paths), minSavedEntries: settings.minSavedEntries, priority: settings.priority, progress: progress)
        let rootMeasures = walk.run(roots)
        trace.mark("walk \(roots.count) roots, read \(walk.folders.load(ordering: .relaxed)) folders")
        var byRoot: [String: Measure] = [:]
        for (r, m) in zip(roots, rootMeasures) { byRoot[r] = m }
        var dirs = walk.saved
        if let reuse {
            let keys = reuse.dirs.keys.sorted()
            for p in walk.reused { carry(p, from: reuse.dirs, sortedKeys: keys, into: &dirs) }
        }
        let measures = paths.map { p -> Measure in
            if let m = byRoot[p] { return m }
            if let s = dirs[p] { return s.m }
            return Walk(priority: settings.priority).run([p])[0]  // a file item, or a folder the walk could not reach
        }
        trace.mark("carry")
        let stats = ScanStats(
            full: reuse == nil, reason: reason, foldersRead: walk.folders.load(ordering: .relaxed), changedFolders: changed)
        guard settings.url != nil else { return MeasureRun(measures: measures, stats: stats, index: nil) }
        let index = ScanIndex(
            fingerprint: fingerprint, journal: identity, eventID: until, fullAt: reuse == nil ? now : (old?.fullAt ?? now),
            updatedAt: now, dirs: dirs, roots: roots, report: nil)
        return MeasureRun(measures: measures, stats: stats, index: index)
    }

    enum Decision {
        case full(String)
        case incremental(JournalChanges)
    }

    static func decide(
        _ old: ScanIndex, roots: [String], identity: String, until: UInt64, mark: JournalMark?, now: Int64,
        _ settings: IndexSettings, replayed: JournalChanges? = nil, replayFailed: Bool = false
    ) -> Decision {
        if let why = old.whyStale(identity: identity, until: until, now: now, settings) { return .full(why) }
        // A hard link or clone family split over two roots was counted in neither. Under one
        // new root holding both it counts, and reused sizes would miss it.
        let saved = Set(old.roots), current = Set(roots)
        var wrapped = false
        for r in old.roots where !wrapped {
            var p = r
            while let up = parentFolder(p) {
                if current.contains(up) && !saved.contains(up) { wrapped = true; break }
                p = up
            }
        }
        if wrapped { return .full("an item now holds folders measured apart") }
        // Without the mark the newest writes may be missing: a size from before a clean would look right.
        guard let mark else { return .full("the change journal did not confirm the newest writes in time") }
        if replayFailed { return .full("change journal did not answer in time") }
        // A scan replays once, for the project roots and the item paths together, and passes that here.
        let changes: JournalChanges?
        if let replayed {
            changes = replayed
        } else {
            changes = settings.journal.changes(under: roots, since: old.eventID, until: until, after: mark, limit: settings.maxChanges)
        }
        guard let changes else { return .full("change journal did not answer in time") }
        if changes.lost { return .full(changes.lostWhy.map { "change journal: " + $0 } ?? "change journal lost events") }
        if changes.overflow { return .full("more than \(settings.maxChanges) changed folders") }
        return .incremental(changes)
    }

    static func topLevel(_ paths: [String]) -> [String] {
        // "/" sorts as the lowest byte, so a folder comes right before what is inside it. The keys are
        // made once: making them in the comparison cost most of a second on a real scan's 24,000 items.
        let sorted = paths.map { (key: Array($0.utf8).map { $0 == UInt8(ascii: "/") ? 1 : $0 }, path: $0) }
            .sorted { $0.key.lexicographicallyPrecedes($1.key) }.map(\.path)
        var out: [String] = []
        for p in sorted {
            if let last = out.last, p == last || p.hasPrefix(last == "/" ? "/" : last + "/") { continue }
            out.append(p)
        }
        return out
    }

    static func addAncestors(_ p: String, to set: inout Set<String>) {
        var p = p
        while set.insert(p).inserted {
            guard let slash = p.lastIndex(of: "/"), slash > p.startIndex else {
                set.insert("/")
                return
            }
            p = String(p[..<slash])
        }
    }

    /// Keeps a reused folder and the saved folders below it: they are still valid.
    static func carry(_ p: String, from old: [String: SavedDir], sortedKeys keys: [String], into dirs: inout [String: SavedDir]) {
        var lo = 0, hi = keys.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if keys[mid] < p { lo = mid + 1 } else { hi = mid }
        }
        let below = p + "/"
        while lo < keys.count, keys[lo].hasPrefix(p) {
            let k = keys[lo]
            if k == p || k.hasPrefix(below), dirs[k] == nil { dirs[k] = old[k] }
            lo += 1
        }
    }
}

/// With `CLM_TRACE=1`, prints how long each step took to stderr.
final class Trace {
    static let enabled = ProcessInfo.processInfo.environment["CLM_TRACE"] == "1"
    private let on = Trace.enabled
    private var last = Date()
    func mark(_ what: @autoclosure () -> String) {
        guard on else { return }
        let now = Date()
        FileHandle.standardError.write(Data(String(format: "%6.0f ms  %@\n", now.timeIntervalSince(last) * 1000, what()).utf8))
        last = now
    }
}

/// `ScanService` backed by the saved index: a full walk the first time, then only what
/// the change journal says changed.
public struct IndexedScanService: ScanService {
    public var catalog: Catalog
    public var options: ScanOptions

    public init(catalog: Catalog, options: ScanOptions = .init()) {
        self.catalog = catalog
        self.options = options
    }

    /// Each scan uses the time it starts at, not `options.now`.
    public func scan(progress: (@Sendable (ScanProgress) -> Void)?) async -> Report {
        await scanAll(progress: progress).report
    }

    /// The report to show and the full item list a clean plan needs, from one walk. Use this
    /// instead of `scan` plus `TrashRemover.plan(scanning:)`, which walks again with an index
    /// of its own: `remover.plan(result.all.items, maxTier:, picked:)`.
    public func scanAll(progress: (@Sendable (ScanProgress) -> Void)?) async -> ScanResult {
        var options = options
        options.now = Int64(Date().timeIntervalSince1970)
        let scanner = Scanner(catalog: catalog, options: options)
        return await withCheckedContinuation { c in
            DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: scanner.runAll(progress: progress)) }
        }
    }

    /// The report the last scan saved, to show at once while a new scan runs. The ignore list is
    /// applied again: it may have changed since. Nil when another version wrote it: its advice may be
    /// what a fix has since corrected.
    public func lastReport() -> Report? {
        guard let saved = options.index.url.flatMap(ScanIndex.load), saved.version == ScanIndex.currentVersion, var report = saved.report
        else { return nil }
        report.items = (options.ignore ?? IgnoreList.load()).apply(report.items)
        return report
    }
}

extension ScanIndex {
    /// Why this saved index may not be reused, or nil when it may: another format, too long since its full walk, or a change
    /// journal that was reset or went back. Both the scan's one journal replay and `IndexedMeasure.decide` ask this.
    func whyStale(identity: String, until: UInt64, now: Int64, _ settings: IndexSettings) -> String? {
        if version != ScanIndex.currentVersion { return "index version \(version)" }
        if now - fullAt > settings.maxAge { return "last full walk \((now - fullAt) / 3600) h ago" }
        if identity.isEmpty || journal != identity { return "change journal was reset" }
        if eventID > until { return "change journal went back" }
        return nil
    }
}

extension IndexSettings {
    /// Whether `path` is the folder the index is saved in, or inside it: every scan writes there, so a change there is
    /// never one to a project or an item.
    func isOwnFolder(_ path: String) -> Bool {
        guard let own = url?.deletingLastPathComponent().path else { return false }
        return path == own || path.hasPrefix(own + "/")
    }
}
