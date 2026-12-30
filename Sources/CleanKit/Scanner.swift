import Darwin
import Dispatch
import CryptoKit
import Foundation

public struct ScanOptions: Sendable {
    public var minBytes: UInt64 = 1 << 20
    /// Anything touched more recently than this is in use.
    public var hotMinutes = 60
    public var defaultIdleDays = 3
    public var defaultWarmDays = 7
    public var now = Int64(Date().timeIntervalSince1970)
    /// The saved index that makes rescans fast. `.off` walks everything every time.
    public var index = IndexSettings.standard
    /// What the user chose never to see. nil reads `ignore.json` in the home folder at each scan.
    public var ignore: IgnoreList?
    /// The home the safety checks judge against. nil is `Paths.home`. Tests whose fake home is in a temp folder set it, so
    /// their items are not taken for macOS's temporary folder (`KeepSafe.inPerUserTemp`).
    public var home: String?
    /// Each folder a process works in and each file it holds open, with who (`OldProjects.openByProcesses`). nil reads
    /// the live list (none when isolated). Tests give a fixed one: the live list sees other tests' processes.
    public var openByProcesses: (@Sendable () -> [(path: String, by: String)]?)?
    /// The user's processes with their arguments (`Processes.commands`). nil reads the live list.
    public var processCommands: (@Sendable () -> [ProcessCommand]?)?
    /// The names of running processes (`Processes.runningNamesOrNil`), read once per scan; nil inside means the list could
    /// not be read. nil reads the live list. Tests give a fixed one.
    public var runningApps: (@Sendable () -> Set<String>?)?
    public init() {}
}

public struct ScanResult: Sendable {
    /// Items of at least `ScanOptions.minBytes`: what the app shows. The index saves this one.
    public var report: Report
    /// Every item, however small, from the same walk: the input a clean plan needs.
    public var all: Report
    public var stats: ScanStats
}

/// Finds what the rules describe on this Mac, measures it, and gives each item a tier.
/// Read-only but for its own two files: a scan writes the index and rewrites one marker
/// file beside it (`FSEventsJournal.markerName`), nothing else.
public struct Scanner: Sendable {
    public var catalog: Catalog
    public var options: ScanOptions

    public init(catalog: Catalog, options: ScanOptions = .init()) {
        self.catalog = catalog
        self.options = options
    }

    struct Candidate {
        var path: String
        var rule: Rule
        var fromEach: Bool
        var verdict: Verdict? = nil
        var project: String? = nil
    }

    /// The home folder this scan looks in and judges against: `options.home`, else `Paths.home`.
    var home: String { options.home ?? Paths.home }

    public func scan() -> Report { runAll(progress: nil).report }

    /// One walk, both reports: `report` drops items under `options.minBytes` (to show),
    /// `all` keeps every item (what `TrashRemover.plan` needs, see its `plan(scanning:)`).
    public func runAll(progress: (@Sendable (ScanProgress) -> Void)?) -> ScanResult {
        let start = Date()
        let trace = Trace()
        // One journal read for the project cache and the size walk. A second replay was missing the
        // time limit and the scan then walked everything.
        let home = self.home
        let prep: MeasurePrep? = options.index.url == nil ? nil : IndexedMeasure.prepare(options.index, home: home)
        let pathCandidates = Self.pathCandidates(catalog.enabled, home: home)
        trace.mark("path rules \(pathCandidates.count)")
        let (replayed, replayFailed) = replay(prep, paths: pathCandidates.map(\.path))
        let expansion = expand(progress: progress, prep: prep, replayed: replayed, replayFailed: replayFailed)
        trace.mark("expand \(expansion.candidates.count) projects")
        // The LaunchAgents are read here, once, and not saved with the projects: an agent changes no project file.
        var agentsRead: [(path: String, by: String)]?? = nil
        func agents() -> [(path: String, by: String)]? {
            if agentsRead == nil { agentsRead = .some(LaunchAgentRefs.read(home: home)) }
            return agentsRead ?? nil
        }
        let agentsHeld = LaunchAgentRefs.hold(pathCandidates + expansion.candidates, agents: agents)
        // Read before the walk for the holds, and again after it for the tiers and the cache entries (below).
        let readRunning = { options.runningApps.map { $0() } ?? Processes.runningNamesOrNil() }
        let runningBefore = readRunning()
        var found = Self.applyHolds(agentsHeld, home: home, running: runningBefore)
        trace.mark("find \(found.count) candidates")
        let measured = IndexedMeasure.run(
            paths: found.map(\.path), fingerprint: Self.fingerprint(catalog, home: home), settings: options.index, now: options.now,
            progress: progress, prep: prep, replayed: replayed, replayFailed: replayFailed)
        if measured.stats.needsFullWalk {
            let none = Report(scannedAt: options.now, seconds: Date().timeIntervalSince(start), items: [])
            return ScanResult(report: none, all: none, stats: measured.stats)
        }
        var measures = measured.measures
        Self.subtractNested(found.map(\.path), &measures)
        trace.mark("measure")
        // The walk takes a while: an app opened during it is open now, and its items are tiered hot. A list readable
        // before but not now holds its apps' items at review, as one never read does (`heldWhileAppsUnknown`).
        let running = readRunning()
        if runningBefore != nil { found = Self.heldWhileAppsUnknown(found, running: running) }
        var items: [Item] = []
        var shown = Set<String>()  // items at or above their rule's size floor (Self.minBytes)
        var young = Set<String>()  // too new for their rule: never listed, but the ignore list must see them
        for (c, m) in zip(agedWithWholeCache(found, measures, running: running ?? []), measures) {
            if let min = c.rule.min_age_days, m.newest > 0, options.now - m.newest < Int64(min) * 86400 { young.insert(c.path) }
            if m.bytes >= Self.minBytes(c.rule, options) { shown.insert(c.path) }
            items.append(item(for: c, measure: m, running: running ?? []))
        }
        let worktrees = found.compactMap { c in c.verdict?.worktree.map { (c.path, $0) } }
        let worktreeHolds = Self.holdAgentWorktrees(&items, uses: Dictionary(worktrees, uniquingKeysWith: { a, _ in a }), now: options.now)
        // One read of what processes hold open, and only when a check below needs it. An injected list that could not be
        // read stays unread: it never falls back to the live one.
        var openRead: [(path: String, by: String)]?? = nil
        func openNow() -> [(path: String, by: String)]? {
            if openRead == nil {
                if let given = options.openByProcesses {
                    openRead = .some(given())
                } else {
                    openRead = .some(Paths.isolated ? [] : OldProjects.openByProcesses())
                }
            }
            return openRead ?? nil
        }
        let guarded = Set(found.filter { $0.verdict?.guarded == true }.map(\.path)).union(worktreeHolds)
        let rechecked = Dictionary(found.compactMap { c in c.verdict?.rechecked.map { (c.path, $0) } }, uniquingKeysWith: { a, _ in a })
        idleRustTargets(
            &items, open: { Self.projectsOpen(home: home, processes: openNow()) },
            git: Git(runner: catalog.expansion.runner), guarded: guarded, rechecked: rechecked, trace: trace)
        trace.mark("rust targets")
        let projects = Dictionary(found.compactMap { c in c.project.map { (c.path, $0) } }, uniquingKeysWith: { a, _ in a })
        holdOpenProjects(&items, projects: projects, open: { Self.projectsOpen(home: home, processes: openNow()) })
        heldByReads(&items)
        Self.dropUnsureHolds(&items, checkedLater: Set(worktrees.map(\.0)).union(projects.keys))
        // Saved entry reads are reused only when the index replayed the journal: the same conditions as its sizes.
        let memo =
            if !measured.stats.full, let replayed, let saved = prep?.old?.entries {
                EntryMemo(saved: saved, changes: replayed)
            } else {
                EntryMemo()
            }
        let processes = options.processCommands.map { $0() } ?? Processes.commands()
        let kept = found.filter { Self.mustKeep($0, running: running) }.map(\.path)
        let guards = EntryGuards()
        holdWholeCaches(&items, processes: processes, open: openNow, kept: kept, agents: agents, guards: guards)
        trace.mark("whole package caches held")
        let entries = oldCacheEntries(
            &items, processes: processes, open: openNow, memo: memo, kept: kept, agents: agents, guards: guards)
        shown.formUnion(entries.filter { $0.bytes >= options.minBytes }.map(\.path))
        items += entries
        trace.mark("package cache entries \(entries.count)")
        shown.formUnion(expansion.items.filter { $0.bytes >= options.minBytes }.map(\.path))
        items += expansion.items
        Self.holdAtFloor(&items, rules: catalog.enabled)
        let ignore = options.ignore ?? IgnoreList.load()
        items = ignore.apply(items)
        // Summed plainly: what is listed by itself was taken off the folder around it.
        let totals = Dictionary(items.lazy.filter { !CleanPlanner.inTrash($0) }.map { ($0.rule, $0.bytes) }, uniquingKeysWith: +)
        items = items.filter { !young.contains($0.path) }
        items.sort { $0.bytes > $1.bytes }
        let seconds = Date().timeIntervalSince(start)
        let scope = Self.scope(catalog, minBytes: options.minBytes, ignore: ignore, home: home)
        let all = Report(scannedAt: options.now, seconds: seconds, items: items, scope: scope, totals: totals)
        let report = Report(
            scannedAt: options.now, seconds: seconds, items: items.filter { shown.contains($0.path) }, scope: scope, totals: totals)
        var stats = measured.stats
        if var index = measured.index, let url = options.index.url {
            index.report = report
            index.artifacts = expansion.artifactCache
            index.entries = memo.saved
            // `index.eventID` stays the id from before the walk: whatever changed while it ran is
            // replayed next time. This save's own write lands in its folder, which a rescan skips.
            if let why = index.save(url) { stats.notes.append("index could not be saved: \(why)") }
            trace.mark("save index")
        }
        return ScanResult(report: report, all: all, stats: stats)
    }

    /// The journal, once, over the path-rule items and the project roots. Nil when there is nothing to
    /// replay yet; `failed` when it was asked and did not answer in time.
    func replay(_ prep: MeasurePrep?, paths: [String]) -> (JournalChanges?, Bool) {
        guard let prep, let old = prep.old, let mark = prep.mark,
            old.whyStale(identity: prep.identity, until: prep.until, now: options.now, options.index) == nil
        else { return (nil, false) }
        let projects = catalog.expansion.existingRoots(home: home, isolated: Paths.isolated)
        let watch = IndexedMeasure.topLevel(paths + projects)
        if let changes = options.index.journal.changes(
            under: watch, since: old.eventID, until: prep.until, after: mark, limit: options.index.maxChanges)
        {
            return (changes, false)
        }
        return (nil, true)
    }

    /// The smallest item of a rule that is reported. A rule may ask to list smaller items than the
    /// caller's filter (a broken launch agent is a few hundred bytes), never to hide more.
    static func minBytes(_ rule: Rule, _ options: ScanOptions) -> UInt64 {
        min(options.minBytes, rule.min_bytes.map { UInt64(max(0, $0)) } ?? .max)
    }

    /// Changes when a scan would find or show something else on the same disk: other rules or another version, another size floor, another
    /// hidden list, or Full Disk Access given or taken away. Nil when the hidden list cannot be read.
    static func scope(_ catalog: Catalog, minBytes: UInt64, ignore: IgnoreList, home: String) -> String? {
        guard !ignore.damaged else { return nil }
        // Every field of every rule: what a rule finds depends on nearly all of them.
        let rules = Data(catalog.enabled.map(Self.written).joined(separator: "\n").utf8)
        // The app's version: an update can also change what the code finds for a rule.
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let rest = [
            version, "\(minBytes)", "\(ProblemReport.diskAccess(home: home))", ignore.paths.sorted().joined(separator: "\n"),
            ignore.rules.sorted().joined(separator: "\n"),
        ]
        // Hashed: the report is saved and printed as JSON, and the hidden list is nobody else's business.
        return SHA256.hash(data: rules + Data(rest.joined(separator: "\u{0}").utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// A rule in words that are the same at every launch: a dictionary's own order is not. Without the note on how it was
    /// checked, which changes nothing it finds.
    private static func written(_ rule: Rule) -> String {
        var rule = rule
        let contains = (rule.contains ?? [:]).map { "\($0)=\($1)" }.sorted()
        let params = (rule.params ?? [:]).map { "\($0)=\($1)" }.sorted()
        (rule.contains, rule.params, rule.verification) = (nil, nil, nil)
        return "\(rule)\(contains)\(params)"
    }

    /// Changes when the rules that pick paths change, or the home folder does.
    static func fingerprint(_ catalog: Catalog, home: String = Paths.home) -> String {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325  // FNV-1a
        func add(_ s: String) { for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }; h = (h ^ 0x1f) &* 0x100_0000_01b3 }
        add(home)
        add(Paths.isolated ? "isolated" : "")
        for r in catalog.enabled where r.kind == .path {
            add(r.id)
            (r.paths ?? []).forEach(add)
            add("\(r.each ?? false)\(r.files ?? false)")
            (r.extensions ?? []).forEach(add)
            (r.exclude ?? []).forEach(add)
        }
        return String(h, radix: 16)
    }

    /// Decides an item's tier. Order matters: anything that says "keep" wins over age.
    func classify(_ r: Rule, _ m: Measure, running: Set<String>) -> (Tier, [String]) {
        if let app = r.running_apps?.first(where: running.contains) { return (.hot, ["\(app) is running"]) }
        if let own = r.ownCall { return (own.tier, [own.why]) }
        guard m.newest > 0 else { return (.cold, ["empty"]) }
        let age = max(0, options.now - m.newest)
        let used = "last changed \(Self.span(age)) ago"
        if age < Int64(options.hotMinutes) * 60 { return (Self.toolJudgedRules.contains(r.id) ? .warm : .hot, [used]) }
        if age >= Int64(r.warm_days ?? options.defaultWarmDays) * 86400 { return (.cold, [used]) }
        if age >= Int64(r.idle_days ?? options.defaultIdleDays) * 86400 { return (.idle, [used]) }
        return (.warm, [used])
    }

    /// A part of a cache is in use when the cache is: PDM used today leaves files in `http/` from a
    /// year ago untouched. Offered whole, as before those rules, such a cache would wait too.
    func agedWithWholeCache(_ found: [Candidate], _ measures: [Measure], running: Set<String>) -> [Candidate] {
        guard found.contains(where: { $0.rule.traits.partOfCache }) else { return found }
        let byPath = Dictionary(zip(found.map(\.path), measures), uniquingKeysWith: { a, _ in a })
        return zip(found, measures).map { c, m in
            guard c.rule.traits.partOfCache, let whole = byPath[(c.path as NSString).deletingLastPathComponent] else {
                return c
            }
            let (tier, why) = classify(c.rule, whole, running: running)
            guard tier > classify(c.rule, m, running: running).0 else { return c }
            var c = c
            var v = c.verdict ?? Verdict()
            v.hold(at: tier, because: why.map { "the cache it is part of: " + $0 }, guarded: false, first: false)
            c.verdict = v
            return c
        }
    }

    /// What the path rules pick, less the folders that may only be emptied file by file (`KeepSafe.onlyFileByFile`).
    static func pathCandidates(_ rules: [Rule], home: String) -> [Candidate] {
        rules.filter { $0.kind == .path }.flatMap(candidates).filter {
            !KeepSafe.onlyFileByFile($0.path, home: home) && !KeepSafe.folderInOnlyFileByFile($0.path, home: home)
        }
    }

    static func candidates(_ rule: Rule) -> [Candidate] {
        var out: [Candidate] = []
        for raw in rule.paths ?? [] {
            let pattern = Paths.expand(raw)
            if Paths.isolated && !pattern.hasPrefix(Paths.home + "/") { continue }
            let matches = Paths.hasGlob(pattern) ? Paths.glob(pattern) : (Paths.exists(pattern) ? [pattern] : [])
            for m in matches where !Paths.isSymlink(m) {
                if rule.each == true {
                    // The entry kinds come with the names: no stat per entry (`Dir.read`).
                    guard let entries = Dir.read(m) else { continue }
                    for e in entries where e.name != ".DS_Store" && !excluded(e.name, rule) {
                        let name = e.name, p = m + "/" + name
                        if e.isSymlink { continue }
                        if !e.isDir {
                            guard rule.files == true else { continue }
                            if let exts = rule.extensions, !exts.isEmpty,
                                !exts.contains(where: { $0.caseInsensitiveCompare((name as NSString).pathExtension) == .orderedSame })
                            {
                                continue
                            }
                        }
                        out.append(Candidate(path: p, rule: rule, fromEach: true))
                    }
                } else if !excluded((m as NSString).lastPathComponent, rule) {
                    out.append(Candidate(path: m, rule: rule, fromEach: false))
                }
            }
        }
        return out
    }

    static func excluded(_ name: String, _ r: Rule) -> Bool {
        (r.exclude ?? []).contains { fnmatch($0, name, 0) == 0 }
    }

    /// Every hold a candidate gets before it is measured, in the order they must come: keep rules (whose item carries the
    /// hold when another rule names the same folder), one item per path, the safety checks, then the folders that hold what
    /// must be kept. `running` nil: the list of open apps could not be read, so every rule that names one waits at `review`.
    static func applyHolds(
        _ found: [Candidate], home: String, running: Set<String>?,
        sockets: () -> [(path: String, by: String)]? = Processes.unixSockets
    ) -> [Candidate] {
        let checked = KeepSafe.check(MavenLocal.held(dedupe(heldByKeepRules(found))), home: home, sockets: sockets)
        return guardParents(heldWhileAppsUnknown(checked, running: running), running: running)
    }

    static let appsUnknownReason = "the list of open apps could not be read"

    /// With no list of open apps, a rule that waits while its app runs cannot tell: its items wait at `review`.
    static func heldWhileAppsUnknown(_ found: [Candidate], running: Set<String>?) -> [Candidate] {
        guard running == nil else { return found }
        return found.map { c in c.rule.running_apps?.isEmpty == false ? c.held(at: .review, because: appsUnknownReason) : c }
    }

    /// One item per path: a rule naming the path exactly beats a folder-wide `each` rule.
    /// The one kept carries the strictest verdict of all of them (an artifact walk's "protected").
    static func dedupe(_ found: [Candidate]) -> [Candidate] {
        var out = found
        var best: [String: Int] = [:]
        for (i, c) in found.enumerated() {
            guard let j = best[c.path] else { best[c.path] = i; continue }
            // The macOS installer check proves more than the plain path rule that lists every installer.
            let provesMore = c.rule.providerTraits.contains(.provesItself)
            let (keep, drop) = (found[j].fromEach && !c.fromEach) || provesMore ? (i, j) : (j, i)
            out[keep].verdict = Verdict.strictest(out[keep].verdict, out[drop].verdict)
            out[keep].project = out[keep].project ?? out[drop].project
            best[c.path] = keep
        }
        return best.values.sorted().map { out[$0] }
    }

    /// When one item sits inside another, the outer one reports only what is left, so
    /// totals never count the same bytes twice.
    static func subtractNested(_ paths: [String], _ ms: inout [Measure]) {
        // Sort with "/" lowest so a folder's contents come right after it ("a", "a/b", "a-b").
        let key = paths.map { $0.replacingOccurrences(of: "/", with: "\u{1}") }
        let order = paths.indices.sorted { key[$0] < key[$1] }
        var stack: [Int] = []
        for i in order {
            while let top = stack.last, !paths[i].hasPrefix(paths[top] + "/") { stack.removeLast() }
            if let parent = stack.last {
                ms[parent].bytes -= min(ms[parent].bytes, ms[i].bytes)
                ms[parent].files -= min(ms[parent].files, ms[i].files)
            }
            stack.append(i)
        }
    }

    static func span(_ s: Int64) -> String {
        switch s {
        case ..<3600: "\(max(1, s / 60)) min"
        case ..<86400: "\(s / 3600) h"
        default: "\(s / 86400) d"
        }
    }
}

extension Rule {
    /// The rule's own tier call, before age: its `tier`, `protected` for data, `junk` for what needs no rebuild; nil when
    /// age decides. The scan (`Scanner.classify`) and the safety page (`Rule.lowestTier`) both read it.
    var ownCall: (tier: Tier, why: String)? {
        if let t = tier { return (t, t == .review ? "needs your decision" : t.meaning) }
        if cost == .data { return (.protected, "holds data, not a cache") }
        if cost == Cost.none { return (.junk, "nothing to rebuild") }
        return nil
    }
}
