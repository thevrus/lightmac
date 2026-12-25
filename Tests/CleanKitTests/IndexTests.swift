import CoreServices
import Darwin
import Foundation
import Testing

@testable import CleanKit

/// A journal the test drives: it reports exactly the folders it is told changed.
final class ScriptedJournal: ChangeJournal, @unchecked Sendable {
    private let lock = NSLock()
    private var id: UInt64 = 100
    private var pending = JournalChanges()
    var asked = 0
    var settles = true
    func settle(in folder: String) -> JournalMark? { settles ? JournalMark(folder: folder, id: currentID()) : nil }

    func change(_ folders: String...) {
        lock.withLock {
            pending.folders.formUnion(folders)
            id += 1
        }
    }
    func set(_ c: JournalChanges) {
        lock.withLock {
            pending = c
            id += 1
        }
    }
    func currentID() -> UInt64 { lock.withLock { id } }
    /// Change it to stand for a journal that was reset.
    var journalID = "test-journal"
    func identity(of path: String) -> String? { lock.withLock { journalID } }
    func changes(under roots: [String], since: UInt64, until: UInt64, after mark: JournalMark?, limit: Int) -> JournalChanges? {
        lock.withLock {
            asked += 1
            defer { pending = JournalChanges() }
            var c = pending
            c.overflow = c.overflow || c.folders.count > limit
            return c
        }
    }
}

func tempIndex(_ journal: any ChangeJournal) -> IndexSettings {
    var s = IndexSettings(
        url: URL(fileURLWithPath: NSTemporaryDirectory() + "clm-index-" + UUID().uuidString + "/index.json"), journal: journal)
    s.minSavedEntries = 1  // save every folder, so a rescan reads only dirty ones
    return s
}

func measureRun(_ paths: [String], _ s: IndexSettings, fingerprint: String = "f", now: Int64 = 1_000_000) -> MeasureRun {
    let r = IndexedMeasure.run(paths: paths, fingerprint: fingerprint, settings: s, now: now, progress: nil)
    if let idx = r.index, let url = s.url { idx.save(url) }
    return r
}

@Test func nestedItemIsWalkedOnce() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let paths = [root, root + "/a", root + "/a/b", root + "/d e"]
    let r = measureRun(paths, .off)
    #expect(r.stats.foldersRead == Int(referenceMeasure(root).dirs))  // each folder once
    #expect(r.measures == paths.map(Walker.measure))
}

@Test func rescanReadsOnlyTheChangedBranch() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let journal = ScriptedJournal()
    let s = tempIndex(journal)
    defer { try? FileManager.default.removeItem(at: s.url!.deletingLastPathComponent()) }
    let paths = [root, root + "/a/b"]

    let first = measureRun(paths, s)
    #expect(first.stats.full && first.stats.reason == "no index")

    try Data(repeating: 7, count: 200_000).write(to: URL(fileURLWithPath: root + "/a/b/c/new.bin"))
    journal.change(root + "/a/b/c")
    let second = measureRun(paths, s)
    #expect(!second.stats.full, "\(second.stats.reason)")
    #expect(second.stats.foldersRead == 4)  // root, a, a/b, a/b/c: nothing else
    #expect(second.measures == paths.map(Walker.measure))
    #expect(second.measures[1].bytes > first.measures[1].bytes)

    // Nothing changed: nothing is read.
    let third = measureRun(paths, s)
    #expect(third.stats.foldersRead == 0)
    #expect(third.measures == second.measures)
}

@Test func rescanNoticesReplacedFolderWithoutEvents() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let journal = ScriptedJournal()
    let s = tempIndex(journal)
    defer { try? FileManager.default.removeItem(at: s.url!.deletingLastPathComponent()) }
    _ = measureRun([root], s)
    // Swap a folder for another one: only the parent is reported, the inode differs.
    let fm = FileManager.default
    try fm.moveItem(atPath: root + "/a/b", toPath: root + "/old-b")
    try fm.moveItem(atPath: root + "/d e", toPath: root + "/a/b")
    journal.change(root, root + "/a")
    let r = measureRun([root], s)
    #expect(!r.stats.full)
    #expect(r.measures == [Walker.measure(root)])
    #expect(measureRun([root + "/a/b"], s).measures == [Walker.measure(root + "/a/b")])
}

@Test func fullWalkWhenIndexCannotBeTrusted() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let journal = ScriptedJournal()
    var s = tempIndex(journal)
    defer { try? FileManager.default.removeItem(at: s.url!.deletingLastPathComponent()) }
    _ = measureRun([root], s)
    #expect(measureRun([root], s, fingerprint: "other", now: 1_000_000 + 90_000).stats.reason.hasPrefix("last full walk"))
    journal.set(JournalChanges(lost: true))
    #expect(measureRun([root], s, fingerprint: "other").stats.reason == "change journal lost events")
    s.maxChanges = 1
    journal.change(root + "/a", root + "/a/b")
    #expect(measureRun([root], s, fingerprint: "other").stats.reason.hasPrefix("more than 1"))
    // A folder the journal cannot itemize is read again whole, without a full walk.
    journal.set(JournalChanges(folders: [root + "/a"], rescan: [root + "/a"]))
    let r = measureRun([root], s, fingerprint: "other")
    #expect(!r.stats.full)
    #expect(r.stats.foldersRead == 1 + 3)  // root, a, a/b, a/b/c
}

@Test func rulesChangeReadsOnlyNewItems() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let journal = ScriptedJournal()
    let s = tempIndex(journal)
    defer { try? FileManager.default.removeItem(at: s.url!.deletingLastPathComponent()) }
    let first = measureRun([root + "/a", root + "/d e"], s, fingerprint: "v1")
    #expect(first.stats.full)

    // New rules: one old item gone, one inside an old one, one brand new.
    let fresh = root + "/fresh"
    try FileManager.default.createDirectory(atPath: fresh + "/x", withIntermediateDirectories: true)
    try Data(repeating: 1, count: 70_000).write(to: URL(fileURLWithPath: fresh + "/x/f"))
    let paths = [root + "/a/b", fresh]
    let r = measureRun(paths, s, fingerprint: "v2")
    #expect(!r.stats.full, "\(r.stats.reason)")
    #expect(r.stats.reason.hasPrefix("rules changed"))
    // The two new folders, and a/b (it shares a hard link with a, so it is read again); a/b/c
    // comes from the index.
    #expect(r.stats.foldersRead == 3)
    #expect(r.measures == paths.map(Walker.measure))

    // The 24 h full walk still happens.
    #expect(measureRun(paths, s, fingerprint: "v3", now: 1_000_000 + 90_000).stats.full)
}

@Test func anItemWrappingOldItemsCountsHardLinksBetweenThem() throws {
    let root = NSTemporaryDirectory() + "clm-wrap-" + UUID().uuidString
    let fm = FileManager.default
    defer { try? fm.removeItem(atPath: root) }
    try fm.createDirectory(atPath: root + "/a", withIntermediateDirectories: true)
    try fm.createDirectory(atPath: root + "/b", withIntermediateDirectories: true)
    try Data(repeating: 3, count: 400_000).write(to: URL(fileURLWithPath: root + "/a/big"))
    try fm.linkItem(atPath: root + "/a/big", toPath: root + "/b/big")
    let journal = ScriptedJournal()
    let s = tempIndex(journal)
    defer { try? fm.removeItem(at: s.url!.deletingLastPathComponent()) }

    // Apart, neither item frees the shared file.
    let apart = measureRun([root + "/a", root + "/b"], s, fingerprint: "v1")
    #expect(apart.measures.map(\.bytes) == [0, 0])
    // One item holding both does: saved sizes would miss it, so everything is read again.
    let r = measureRun([root], s, fingerprint: "v2")
    #expect(r.stats.full, "\(r.stats.reason)")
    #expect(r.measures == [Walker.measure(root)])
    #expect(r.measures[0].bytes >= 400_000)
    // Same roots again: back to reading nothing.
    #expect(measureRun([root], s, fingerprint: "v2").stats.foldersRead == 0)
}

@Test func anIndexFromAnOlderVersionIsNotUsed() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let journal = ScriptedJournal()
    let s = tempIndex(journal)
    defer { try? FileManager.default.removeItem(at: s.url!.deletingLastPathComponent()) }
    // What version 2 wrote: no `roots`, and a folder size that is wrong on purpose.
    let v2 = """
        {"version":2,"fingerprint":"f","journal":"test-journal","eventID":100,"fullAt":1000000,"updatedAt":1000000,
         "dirs":{"\(root)":[1,5,1,1,0,1]}}
        """
    try FileManager.default.createDirectory(at: s.url!.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(v2.utf8).write(to: s.url!)
    #expect(ScanIndex.load(s.url!) == nil)
    let r = measureRun([root], s)
    #expect(r.stats.full)
    #expect(r.measures == [Walker.measure(root)])
    #expect(ScanIndex.load(s.url!)?.version == ScanIndex.currentVersion)
}

/// Version 3 has the same form but facts from before tagged folders in build folders were seen: a scan
/// must not reuse it, and Ask must not show its advice.
@Test func anIndexFromBeforeAFixIsNeitherReusedNorShown() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let s = tempIndex(ScriptedJournal())
    defer { try? FileManager.default.removeItem(at: s.url!.deletingLastPathComponent()) }
    _ = measureRun([root], s)
    var index = try #require(ScanIndex.load(s.url!))
    index.report = Report(scannedAt: 1, seconds: 1, items: Fakes.report.items)
    index.save(s.url!)
    var o = ScanOptions()
    o.index = s
    o.ignore = IgnoreList()
    let service = IndexedScanService(catalog: Catalog(rules: []), options: o)
    #expect(service.lastReport() != nil)
    #expect(!measureRun([root], s).stats.full)
    index.version = 3
    index.save(s.url!)
    #expect(service.lastReport() == nil)
    #expect(measureRun([root], s).stats.full)
}

@Test func walkerCountsClonesOnce() throws {
    let root = NSTemporaryDirectory() + "clm-clone-" + UUID().uuidString
    let fm = FileManager.default
    try fm.createDirectory(atPath: root + "/in", withIntermediateDirectories: true)
    try fm.createDirectory(atPath: root + "/out", withIntermediateDirectories: true)
    defer { try? fm.removeItem(atPath: root) }
    var bytes = [UInt8](repeating: 0, count: 1 << 20)
    arc4random_buf(&bytes, bytes.count)
    try Data(bytes).write(to: URL(fileURLWithPath: root + "/in/original"))
    guard clonefile(root + "/in/original", root + "/in/clone", 0) == 0 else {
        Issue.record("clonefile failed: \(errno); the temp folder is not on APFS")
        return
    }
    #expect(clonefile(root + "/in/original", root + "/out/clone", 0) == 0)
    let ref = referenceMeasure(root)  // lstat counts each clone in full
    var st = stat()
    lstat(root + "/in/original", &st)
    let one = UInt64(st.st_blocks) * 512
    #expect(ref.bytes == 3 * one)
    // All three copies inside: the shared blocks count once.
    #expect(Walker.measure(root).bytes == one)
    // Copies left outside keep the blocks: deleting `in` alone frees none of them.
    #expect(Walker.measure(root + "/in").bytes == 0)
    #expect(Walker.measure(root).files == 3)
}

@Test func progressIsThrottled() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let calls = Mutex2<[ScanProgress]>([])
    let start = Date()
    let m = Walk(progress: { p in calls.with { $0.append(p) } }).run([root])[0]
    let elapsed = Date().timeIntervalSince(start)
    let seen = calls.with { $0 }
    #expect(seen.count <= Int(elapsed * 20) + 2)
    #expect(seen.last == ScanProgress(foldersRead: Int(m.dirs), bytesFound: m.bytes))
}

@Test func fseventsJournalReportsAChangedFolder() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let j = patientJournal()
    #expect(j.identity(of: root) != nil)
    let since = j.currentID()
    try Data(repeating: 1, count: 10).write(to: URL(fileURLWithPath: root + "/a/b/new.bin"))
    // The event reaches the journal asynchronously; wait until it has an id.
    var c = JournalChanges()
    for _ in 0..<50 {
        c = j.changes(under: [root], since: since, until: j.currentID(), limit: 1000) ?? JournalChanges()
        if c.folders.contains(root + "/a/b") { break }
        usleep(100_000)
    }
    #expect(c.folders.contains(root + "/a/b"), "\(c)")
    #expect(!c.lost)
}

@Test func indexedScanServiceScansAndRescans() async throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let journal = ScriptedJournal()
    var o = ScanOptions()
    o.minBytes = 0
    o.index = tempIndex(journal)
    o.ignore = IgnoreList()
    defer { try? FileManager.default.removeItem(at: o.index.url!.deletingLastPathComponent()) }
    var rule = Rule.stub(id: "t.tree")
    rule.paths = [root, root + "/a"]
    let service = IndexedScanService(catalog: Catalog(rules: [rule]), options: o)
    let first = await service.scan(progress: nil)
    #expect(first.items.map(\.path).sorted() == [root, root + "/a"])
    #expect(service.lastReport()?.items.count == 2)
    try Data(repeating: 7, count: 300_000).write(to: URL(fileURLWithPath: root + "/a/more.bin"))
    journal.change(root + "/a")
    let second = await service.scan(progress: nil)
    let a = { (r: Report) in r.items.first { $0.path == root + "/a" }!.bytes }
    #expect(a(second) == Walker.measure(root + "/a").bytes)
    #expect(a(second) > a(first))
}

@Test func aRefreshThatMayNotWalkEverythingReadsNothing() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let journal = ScriptedJournal()
    var s = tempIndex(journal)
    defer { try? FileManager.default.removeItem(at: s.url!.deletingLastPathComponent()) }
    s.allowFullWalk = false
    s.priority = .background
    // No index yet.
    let none = measureRun([root], s)
    #expect(none.stats.needsFullWalk && !none.stats.full && none.stats.foldersRead == 0)
    #expect(none.index == nil)
    s.allowFullWalk = true
    _ = measureRun([root], s)
    s.allowFullWalk = false
    let saved = try Data(contentsOf: s.url!)
    // A journal that lost events: the saved index stays as it was.
    var lost = JournalChanges()
    lost.lost = true
    journal.set(lost)
    let r = measureRun([root], s)
    #expect(r.stats.needsFullWalk && r.stats.foldersRead == 0)
    #expect(try Data(contentsOf: s.url!) == saved)
    // An ordinary change is still replayed, with right sizes.
    try Data(repeating: 7, count: 300_000).write(to: URL(fileURLWithPath: root + "/a/more.bin"))
    journal.change(root + "/a")
    let ok = measureRun([root], s)
    #expect(!ok.stats.needsFullWalk && !ok.stats.full)
    #expect(ok.measures == [Walker.measure(root)])
}

@Test func somethingIgnoredSinceTheLastScanIsNotInTheLastReport() async throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    var o = ScanOptions()
    o.minBytes = 0
    o.index = tempIndex(ScriptedJournal())
    o.ignore = IgnoreList()
    defer { try? FileManager.default.removeItem(at: o.index.url!.deletingLastPathComponent()) }
    var rule = Rule.stub(id: "t.tree")
    rule.paths = [root + "/a", root + "/b"]
    let catalog = Catalog(rules: [rule])
    let before = await IndexedScanService(catalog: catalog, options: o).scan(progress: nil)
    #expect(before.items.contains { $0.path == root + "/a" })
    o.ignore = IgnoreList(paths: [root + "/a"])
    let last = try #require(IndexedScanService(catalog: catalog, options: o).lastReport())
    #expect(!last.items.contains { $0.path == root + "/a" })
    // So Ask, which answers from it, cannot name it either.
    let context = AskContext(report: last, previous: nil, catalog: catalog, fresh: nil)
    let answer = await AskEngine.answer(kind: "safe", paths: [root + "/a"], question: "what can I delete?", context: context)
    #expect(!answer.text.contains(root + "/a") && !answer.items.contains { $0.path == root + "/a" })
}

/// A lock-protected value a @Sendable closure can change.
final class Mutex2<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T
    init(_ v: T) { value = v }
    func with<R>(_ f: (inout T) -> R) -> R { lock.withLock { f(&value) } }
}

@Test func walkerCountsOnlyThePrivatePartOfABigPartialClone() throws {
    let root = NSTemporaryDirectory() + "clm-partial-" + UUID().uuidString
    let fm = FileManager.default
    try fm.createDirectory(atPath: root + "/in", withIntermediateDirectories: true)
    defer { try? fm.removeItem(atPath: root) }
    var bytes = [UInt8](repeating: 0, count: 4 << 20)
    arc4random_buf(&bytes, bytes.count)
    try Data(bytes).write(to: URL(fileURLWithPath: root + "/original"))
    #expect(clonefile(root + "/original", root + "/in/copy", 0) == 0)
    // Rewrite the first MB of the copy in place: the other 3 MB stay shared.
    let h = try FileHandle(forWritingTo: URL(fileURLWithPath: root + "/in/copy"))
    try h.write(contentsOf: Data(repeating: 9, count: 1 << 20))
    try h.synchronize()
    try h.close()
    var st = stat()
    lstat(root + "/in/copy", &st)
    let alloc = UInt64(st.st_blocks) * 512
    let m = Walker.measure(root + "/in")
    #expect(m.bytes > 0 && m.bytes < alloc, "\(m.bytes) of \(alloc)")
}

@Test func fseventsJournalAnswersForThousandsOfRoots() throws {
    let root = NSTemporaryDirectory() + "clm-many-" + UUID().uuidString
    let fm = FileManager.default
    defer { try? fm.removeItem(atPath: root) }
    let roots = (0..<6000).map { root + "/r\($0)" }
    for r in roots { try fm.createDirectory(atPath: r, withIntermediateDirectories: true) }
    let j = patientJournal()
    let since = j.currentID()
    try Data(repeating: 1, count: 10).write(to: URL(fileURLWithPath: roots[4321] + "/new.bin"))
    try fm.createDirectory(atPath: root + "/outside", withIntermediateDirectories: true)
    try Data(repeating: 1, count: 10).write(to: URL(fileURLWithPath: root + "/outside/x"))
    var c: JournalChanges?
    for _ in 0..<50 {
        c = j.changes(under: roots, since: since, until: j.currentID(), limit: 1000)
        if c?.folders.contains(roots[4321]) == true { break }
        usleep(100_000)
    }
    #expect(c != nil, "the journal did not answer")
    #expect(c?.folders.contains(roots[4321]) == true, "\(String(describing: c))")
    #expect(c?.folders.contains(root + "/outside") == false)
}

@Test func watchRootsAreFewAndHoldEveryRoot() {
    let roots = (0..<3000).map { "/Users/x/Library/Caches/app\($0)/sub" } + ["/Library/Caches/a", "/private/var/folders/q"]
    let w = FSEventsJournal.watchRoots(roots) ?? []
    #expect(w.count <= 32 && !w.isEmpty)
    #expect(!w.contains("/"))
    #expect(roots.allSatisfy { r in w.contains { r == $0 || r.hasPrefix($0 + "/") } })
    #expect(w.contains("/Users/x/Library/Caches"))  // as deep as the limit allows
    #expect(FSEventsJournal.watchRoots(["/a/b", "/a/b/c", "/d"]) == ["/a/b", "/d"])
    // More first-level folders than the cap: nothing to watch, so a full walk.
    let wide = (0..<40).map { "/top\($0)/x" }
    #expect(FSEventsJournal.watchRoots(wide) == nil)
    #expect(FSEventsJournal.watchPlan(wide) == .refused(FSEventsJournal.tooManyFolders))
}

@Test func lostReasonNamesEachFlag() {
    typealias F = FSEventStreamEventFlags
    #expect(FSEventsJournal.lostReason(flags: F(kFSEventStreamEventFlagEventIdsWrapped)) == "event ids wrapped")
    #expect(FSEventsJournal.lostReason(flags: F(kFSEventStreamEventFlagKernelDropped)) == "the kernel dropped events")
    #expect(FSEventsJournal.lostReason(flags: F(kFSEventStreamEventFlagUserDropped)) == "the journal dropped events")
    #expect(FSEventsJournal.lostReason(flags: F(kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagMustScanSubDirs)) == nil)
}

@Test func tooManyFoldersToWatchIsAFullWalkWithItsReason() {
    let j = FSEventsJournal()
    let c = j.changes(under: (0..<40).map { "/top\($0)/x" }, since: 1, until: 2, limit: 10)
    #expect(c?.lost == true)
    #expect(c?.lostWhy == "the items span too many folders to watch")
}

/// More items than the cap, some below a symlinked folder whose real place is elsewhere.
func makeLinkedTree() throws -> (base: String, outer: String, linkedRoots: [String], roots: [String]) {
    let base = NSTemporaryDirectory() + "clm-link-" + UUID().uuidString
    let fm = FileManager.default
    let outer = base + "/home", elsewhere = base + "/disk/cache"
    var roots: [String] = []
    for i in 0..<40 {
        try fm.createDirectory(atPath: outer + "/r\(i)", withIntermediateDirectories: true)
        roots.append(outer + "/r\(i)")
    }
    for i in 0..<3 { try fm.createDirectory(atPath: elsewhere + "/s\(i)", withIntermediateDirectories: true) }
    try fm.createSymbolicLink(atPath: outer + "/.cache", withDestinationPath: elsewhere)
    let linked = (0..<3).map { outer + "/.cache/s\($0)" }
    return (base, outer, linked, roots + linked)
}

@Test func watchPlanFollowsSymlinkedFolders() throws {
    let t = try makeLinkedTree()
    defer { try? FileManager.default.removeItem(atPath: t.base) }
    let plan = try #require(FSEventsJournal.watchPlan(t.roots).plan)
    let realDisk = FSEventsJournal.resolve(t.base + "/disk/cache")
    #expect(plan.watched.contains(t.outer))
    #expect(plan.watched.contains(realDisk))
    #expect(plan.aliases.contains(.init(real: realDisk, given: t.outer + "/.cache")))
}

@Test func realJournalSeesChangesBelowASymlinkedFolder() throws {
    let t = try makeLinkedTree()
    defer { try? FileManager.default.removeItem(atPath: t.base) }
    let s = tempIndex(patientJournal())
    defer { try? FileManager.default.removeItem(at: s.url!.deletingLastPathComponent()) }
    let first = measureRun(t.roots, s)
    #expect(first.stats.full)
    let target = t.roots.firstIndex(of: t.linkedRoots[1])!
    try Data(repeating: 4, count: 300_000).write(to: URL(fileURLWithPath: t.base + "/disk/cache/s1/big"))
    var r = measureRun(t.roots, s)
    for _ in 0..<50 where r.stats.foldersRead == 0 {
        usleep(100_000)
        r = measureRun(t.roots, s)
    }
    #expect(!r.stats.full, "\(r.stats.reason)")
    #expect(r.stats.foldersRead == 1)
    #expect(r.measures[target] == Walker.measure(t.linkedRoots[1]))
    #expect(r.measures[target].bytes > first.measures[target].bytes)
}

@Test func replayRightAfterAWriteSeesIt() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let j = patientJournal()
    var missed = 0, refused = 0
    for i in 0..<20 {
        let since = j.currentID()
        try Data(repeating: 1, count: 10).write(to: URL(fileURLWithPath: root + "/a/b/n\(i)"))
        guard let mark = j.settle(in: root + "/own") else { refused += 1; continue }
        // No answer, or "events were lost": the scan walks everything. A clean answer without the write is the bug.
        guard let c = j.changes(under: [root], since: since, until: j.currentID(), after: mark, limit: 1000), !c.lost
        else { refused += 1; continue }
        // Under load macOS may answer "read everything below this folder" for a folder above: that covers the write.
        let covered = c.folders.contains(root + "/a/b") || c.rescan.contains { (root + "/a/b").hasPrefix($0 + "/") }
        if !covered {
            missed += 1
            Issue.record("write \(i) missing: since \(since), mark \(mark.id), folders \(c.folders), rescan \(c.rescan)")
        }
    }
    #expect(missed == 0, "\(missed) of 20 writes missing right after they were made")
    #expect(refused <= 5, "\(refused) of 20 replays gave up: every one costs a full walk")
}

@Test func lostHistoryNamesWhy() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let journal = ScriptedJournal()
    let s = tempIndex(journal)
    defer { try? FileManager.default.removeItem(at: s.url!.deletingLastPathComponent()) }
    _ = measureRun([root], s)
    journal.set(JournalChanges(lost: true, lostWhy: "event ids wrapped"))
    let r = measureRun([root], s)
    #expect(r.stats.full)
    #expect(r.stats.reason == "change journal: event ids wrapped")
    #expect(r.measures == [Walker.measure(root)])
}

/// The real journal, end to end, with as many items as a real home has.
@Test func realJournalRescanReadsNothingThenOnlyTheChangedItem() throws {
    let root = NSTemporaryDirectory() + "clm-real-" + UUID().uuidString
    let fm = FileManager.default
    defer { try? fm.removeItem(atPath: root) }
    let paths = (0..<5000).map { root + "/r\($0)" }
    for p in paths {
        try fm.createDirectory(atPath: p + "/in", withIntermediateDirectories: true)
        try Data(repeating: 1, count: 100).write(to: URL(fileURLWithPath: p + "/in/f"))
    }
    var s = tempIndex(patientJournal())
    s.minSavedEntries = 1
    defer { try? fm.removeItem(at: s.url!.deletingLastPathComponent()) }
    let first = measureRun(paths, s)
    #expect(first.stats.full)

    let unchanged = measureRun(paths, s)
    #expect(!unchanged.stats.full, "\(unchanged.stats.reason)")
    #expect(unchanged.stats.foldersRead == 0)
    #expect(unchanged.measures == first.measures)

    try Data(repeating: 2, count: 300_000).write(to: URL(fileURLWithPath: paths[1234] + "/in/big"))
    var r = measureRun(paths, s)
    for _ in 0..<50 where r.stats.foldersRead == 0 {  // the event reaches the journal asynchronously
        usleep(100_000)
        r = measureRun(paths, s)
    }
    #expect(!r.stats.full, "\(r.stats.reason)")
    #expect(r.stats.foldersRead == 2)  // r1234 and r1234/in, nothing else
    #expect(r.measures[1234] == Walker.measure(paths[1234]))
    #expect(r.measures[1234].bytes > first.measures[1234].bytes)
}

@Test func oneScanGivesTheShownReportAndEveryItem() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    try FileManager.default.createDirectory(atPath: root + "/tiny", withIntermediateDirectories: true)
    try Data(repeating: 1, count: 10).write(to: URL(fileURLWithPath: root + "/tiny/f"))
    let journal = ScriptedJournal()
    var o = ScanOptions()
    o.minBytes = 100_000
    o.index = tempIndex(journal)
    defer { try? FileManager.default.removeItem(at: o.index.url!.deletingLastPathComponent()) }
    var rule = Rule.stub(id: "t.tree")
    rule.paths = [root + "/a", root + "/tiny"]
    let r = Scanner(catalog: Catalog(rules: [rule]), options: o).runAll(progress: nil)
    #expect(r.report.items.map(\.path) == [root + "/a"])
    #expect(r.all.items.map(\.path).sorted() == [root + "/a", root + "/tiny"])
    #expect(r.stats.foldersRead == Int(referenceMeasure(root + "/a").dirs) + 1)  // one walk for both
    var unfiltered = o
    unfiltered.minBytes = 0
    unfiltered.index = .off
    let alone = Scanner(catalog: Catalog(rules: [rule]), options: unfiltered).scan()
    #expect(r.all.items.map(\.path) == alone.items.map(\.path))
    #expect(r.all.items.map(\.bytes) == alone.items.map(\.bytes))
    #expect(ScanIndex.load(o.index.url!)?.report?.items.map(\.path) == [root + "/a"])
}

@Test func aWatchedFolderOnAnotherDiskIsAFullWalk() throws {
    let t = try makeLinkedTree()
    defer { try? FileManager.default.removeItem(atPath: t.base) }
    let here = try #require(FSEventsJournal.device(of: t.base))
    #expect(FSEventsJournal.watchPlan(t.roots, homeDevice: here).plan != nil)
    // Seen from a home on a different device, the same folders are on "another disk".
    #expect(FSEventsJournal.watchPlan(t.roots, homeDevice: here &+ 1) == .refused(FSEventsJournal.otherDisk))
    // A missing folder counts as the disk of the folder that would hold it.
    #expect(FSEventsJournal.device(of: t.base + "/nope/deeper") == here)

    let journal = ScriptedJournal()
    let s = tempIndex(journal)
    defer { try? FileManager.default.removeItem(at: s.url!.deletingLastPathComponent()) }
    _ = measureRun(t.roots, s)
    journal.set(JournalChanges(lost: true, lostWhy: FSEventsJournal.otherDisk))
    let r = measureRun(t.roots, s)
    #expect(r.stats.full)
    #expect(r.stats.reason == "change journal: a watched folder is on another disk")
}

/// `home/a/link` points to `X`, and `X/sub` points to `Y`: the item is really `Y/foo`.
func makeNestedLinks() throws -> (base: String, item: String, roots: [String]) {
    let base = NSTemporaryDirectory() + "clm-nest-" + UUID().uuidString
    let fm = FileManager.default
    var roots: [String] = []
    for i in 0..<40 {
        try fm.createDirectory(atPath: base + "/home/r\(i)", withIntermediateDirectories: true)
        roots.append(base + "/home/r\(i)")
    }
    try fm.createDirectory(atPath: base + "/home/a", withIntermediateDirectories: true)
    try fm.createDirectory(atPath: base + "/X", withIntermediateDirectories: true)
    try fm.createDirectory(atPath: base + "/Y/foo", withIntermediateDirectories: true)
    try fm.createSymbolicLink(atPath: base + "/home/a/link", withDestinationPath: base + "/X")
    try fm.createSymbolicLink(atPath: base + "/X/sub", withDestinationPath: base + "/Y")
    let item = base + "/home/a/link/sub/foo"
    return (base, item, roots + [item])
}

@Test func watchPlanFollowsASymlinkBehindASymlink() throws {
    let t = try makeNestedLinks()
    defer { try? FileManager.default.removeItem(atPath: t.base) }
    let plan = try #require(FSEventsJournal.watchPlan(t.roots).plan)
    let realY = FSEventsJournal.resolve(t.base + "/Y")
    #expect(plan.watched.contains(realY))
    #expect(plan.aliases.contains(.init(real: realY, given: t.base + "/home/a/link/sub")))
    #expect(FSEventsJournal.givenPaths(realY + "/foo", aliases: plan.aliases).contains(t.item))
}

@Test func realJournalSeesChangesBehindTwoSymlinks() throws {
    let t = try makeNestedLinks()
    defer { try? FileManager.default.removeItem(atPath: t.base) }
    let s = tempIndex(patientJournal())
    defer { try? FileManager.default.removeItem(at: s.url!.deletingLastPathComponent()) }
    let first = measureRun(t.roots, s)
    #expect(first.stats.full)
    try Data(repeating: 4, count: 300_000).write(to: URL(fileURLWithPath: t.base + "/Y/foo/big"))
    let r = measureRun(t.roots, s)  // no retries: `settle` makes the write visible
    #expect(!r.stats.full, "\(r.stats.reason)")
    #expect(r.stats.foldersRead == 1)
    #expect(r.measures.last == Walker.measure(t.item))
    #expect(r.measures.last!.bytes > first.measures.last!.bytes)
}

@Test func oneRealFolderReachedTwoWaysChangesBoth() throws {
    let base = NSTemporaryDirectory() + "clm-two-" + UUID().uuidString
    let fm = FileManager.default
    defer { try? fm.removeItem(atPath: base) }
    var roots: [String] = []
    for i in 0..<40 {
        try fm.createDirectory(atPath: base + "/home/r\(i)", withIntermediateDirectories: true)
        roots.append(base + "/home/r\(i)")
    }
    try fm.createDirectory(atPath: base + "/home/Library/Caches/x/sub", withIntermediateDirectories: true)
    try fm.createSymbolicLink(atPath: base + "/home/.cache", withDestinationPath: base + "/home/Library/Caches/x")
    let direct = base + "/home/Library/Caches/x/sub", linked = base + "/home/.cache/sub"
    roots += [direct, linked]

    let plan = try #require(FSEventsJournal.watchPlan(roots).plan)
    let given = FSEventsJournal.givenPaths(FSEventsJournal.resolve(direct), aliases: plan.aliases)
    #expect(given.contains(direct) && given.contains(linked))

    let s = tempIndex(patientJournal())
    defer { try? fm.removeItem(at: s.url!.deletingLastPathComponent()) }
    let first = measureRun(roots, s)
    try Data(repeating: 4, count: 300_000).write(to: URL(fileURLWithPath: direct + "/big"))
    let r = measureRun(roots, s)
    #expect(!r.stats.full, "\(r.stats.reason)")
    #expect(r.stats.foldersRead == 2)  // the same folder, once by each name
    let n = roots.count
    #expect(r.measures[n - 2] == measureRun([direct], .off).measures[0])
    #expect(r.measures[n - 1] == measureRun([linked], .off).measures[0])
    #expect(r.measures[n - 1].files == first.measures[n - 1].files + 1)
}

@Test func anUnconfirmedJournalIsAFullWalk() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let journal = ScriptedJournal()
    let s = tempIndex(journal)
    defer { try? FileManager.default.removeItem(at: s.url!.deletingLastPathComponent()) }
    _ = measureRun([root], s)
    journal.settles = false
    let slow = measureRun([root], s)
    #expect(slow.stats.full)
    #expect(slow.stats.reason.hasSuffix("the change journal did not confirm the newest writes in time"))
    journal.settles = true
    #expect(!measureRun([root], s).stats.reason.contains("confirm"))
}

@Test func settleKeepsOneMarkerBesideTheIndex() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let s = tempIndex(patientJournal())
    let folder = s.url!.deletingLastPathComponent().path
    defer { try? FileManager.default.removeItem(atPath: folder) }
    for _ in 0..<3 { #expect(!measureRun([root], s).stats.reason.contains("confirm")) }
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder).sorted() == ["index.json", FSEventsJournal.markerName])
}

@Test func watchPlanRefusesMoreWatchedPathsThanItsCap() throws {
    let t = try makeLinkedTree()
    defer { try? FileManager.default.removeItem(atPath: t.base) }
    #expect(FSEventsJournal.watchPlan(t.roots, maxWatched: 2).plan?.watched.count == 2)
    #expect(FSEventsJournal.watchPlan(t.roots, maxWatched: 1) == .refused(FSEventsJournal.tooManyFolders))
}

/// The whole path, not only the plan: a replay asked about a folder on a disk other than
/// the home's (`/dev` is always its own device) reports lost history.
/// A disk mounted below a watched folder has its own journal: its items are read again every time.
@Test func aRootOnAnotherDiskBelowAWatchedFolderIsReadAgain() throws {
    // Preboot is a disk of its own, mounted below /System/Volumes on every Mac. The made-up names
    // push the count over the cap, so the folder above them all is what is watched.
    let above = "/System/Volumes", other = above + "/Preboot"
    let home = try #require(FSEventsJournal.device(of: above))
    #expect(FSEventsJournal.device(of: other) != home)
    let roots = (0..<40).map { above + "/clm-none-\($0)" } + [other]
    let plan = try #require(FSEventsJournal.watchPlan(roots, homeDevice: home).plan)
    #expect(plan.watched == [above])
    #expect(plan.elsewhere == [other])
}

@Test func theMarkerIsNeverWrittenThroughASymlink() throws {
    let base = NSTemporaryDirectory() + "clm-mark-" + UUID().uuidString
    defer { try? FileManager.default.removeItem(atPath: base) }
    try FileManager.default.createDirectory(atPath: base + "/own", withIntermediateDirectories: true)
    try Data("mine".utf8).write(to: URL(fileURLWithPath: base + "/precious"))
    try FileManager.default.createSymbolicLink(atPath: base + "/own/" + FSEventsJournal.markerName, withDestinationPath: base + "/precious")
    #expect(FSEventsJournal().settle(in: base + "/own") == nil)
    #expect(try String(contentsOfFile: base + "/precious", encoding: .utf8) == "mine")
}

@Test func replayRefusesAFolderOnAnotherDisk() throws {
    let other = "/dev"
    #expect(FSEventsJournal.device(of: other) != FSEventsJournal.device(of: Paths.home))
    let j = patientJournal()
    let c = j.changes(under: [other], since: 1, until: j.currentID(), limit: 10)
    #expect(c?.lost == true)
    #expect(c?.lostWhy == FSEventsJournal.otherDisk)
}

@Test func journalReplayGivesUpWithinASecond() {
    // History and the marker share this. A longer wait, then a full walk, was the slow rescan.
    #expect(FSEventsJournal().timeout <= 1)
}

/// `currentID` stays put. `settle` after the index file exists returns a later id, as a change
/// made while the scan walked would.
final class PostSaveJournal: ChangeJournal, @unchecked Sendable {
    let index: String
    init(_ index: String) { self.index = index }
    func currentID() -> UInt64 { 40 }
    func identity(of path: String) -> String? { "post-save" }
    func settle(in folder: String) -> JournalMark? {
        JournalMark(folder: folder, id: FileManager.default.fileExists(atPath: index) ? 90 : 40)
    }
    func changes(under roots: [String], since: UInt64, until: UInt64, after mark: JournalMark?, limit: Int) -> JournalChanges? {
        JournalChanges()
    }
}

/// The saved id is the one from before the walk: a later one would skip what changed during it.
/// The index's own write after that id is skipped by its folder, not by moving the id.
@Test func savedEventIDIsTheOneFromBeforeTheWalk() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let folder = NSTemporaryDirectory() + "clm-index-" + UUID().uuidString
    let index = folder + "/index.json"
    defer { try? FileManager.default.removeItem(atPath: folder) }
    var o = ScanOptions()
    o.minBytes = 0
    o.ignore = IgnoreList()
    o.now = 1_000_000_000
    var s = IndexSettings(url: URL(fileURLWithPath: index), journal: PostSaveJournal(index))
    s.minSavedEntries = 1
    o.index = s
    var rule = Rule.stub(id: "t.tree")
    rule.paths = [root]
    _ = Scanner(catalog: Catalog(rules: [rule]), options: o).runAll(progress: nil)
    #expect(ScanIndex.load(s.url!)?.eventID == 40)
}

/// Every folder below `root` (`.git` too) with its entries. Files carry inode, size and time;
/// folders only their name and inode, as their own contents are listed under them.
func listings(_ root: String) -> [String: Set<String>] {
    var out: [String: Set<String>] = [:]
    func read(_ dir: String) {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return }
        var set = Set<String>()
        for n in names {
            var st = stat()
            guard lstat(dir + "/" + n, &st) == 0 else { continue }
            if (st.st_mode & S_IFMT) == S_IFDIR {
                set.insert("\(n) \(st.st_ino) dir")
                read(dir + "/" + n)
            } else {
                set.insert("\(n) \(st.st_ino) \(st.st_size) \(st.st_mtimespec.tv_sec).\(st.st_mtimespec.tv_nsec)")
            }
        }
        out[dir] = set
    }
    read(root)
    return out
}

/// What the journal reports between two listings: each folder whose entries changed, and folders
/// that came or went.
func changedFolders(_ a: [String: Set<String>], _ b: [String: Set<String>]) -> Set<String> {
    Set(Set(a.keys).union(b.keys).filter { a[$0] != b[$0] })
}

@Test(.enabled(if: LiveCommand.resolve("git") != nil))
func rescanMatchesAColdScanAfterNoChangeAndAfterProjectEdits() throws {
    let t = Tree()
    // Setup, not the thing under test: any git failure stops the test here with git's own words, so a failure further
    // down can only mean the rescan is wrong. The user's hooks and templates are kept out; identity and signing are set.
    func git(_ dir: String, _ args: String...) throws {
        let config = [
            "user.name=t", "user.email=t@t", "commit.gpgsign=false", "core.hooksPath=/dev/null", "init.templateDir=",
        ].flatMap { ["-c", $0] }
        let r = LiveCommand.run(["git", "-C", t.root + "/" + dir] + config + args, timeout: 60)
        try #require(
            r?.status == 0, "git \(args.joined(separator: " ")) in \(dir): \(r.map { "exit \($0.status): \($0.output)" } ?? "timed out")")
    }
    for p in ["dev/app", "dev/lib"] {
        t.file(p + "/package.json", "{}")
        t.file(p + "/.gitignore", "node_modules\n")
        t.file(p + "/src/a.js", "1")
        try git(p, "init", "-q"); try git(p, "add", "-A"); try git(p, "commit", "-q", "-m", "init")
        t.file(p + "/node_modules/x.js", bytes: 2000)
    }
    // A repository with no build folder yet: one appearing deep inside must still belong to it.
    t.file("dev/plain/web/index.js", "1")
    try git("dev/plain", "init", "-q"); try git("dev/plain", "add", "-A"); try git("dev/plain", "commit", "-qm", "i")
    // A worktree in another project root: its git files are in dev/app/.git, not below it.
    t.dir("wts")
    try git("dev/app", "worktree", "add", "-q", t.root + "/wts/app-wt")
    t.file("wts/app-wt/node_modules/w.js", bytes: 2500)
    t.file("dev/loose/package.json", "{}")
    t.file("dev/loose/node_modules/l.js", bytes: 3000)
    t.ageAll("dev", days: 40)
    t.ageAll("wts", days: 40)

    final class GitCount: @unchecked Sendable {
        private let lock = NSLock()
        private var n = 0
        var calls: Int { lock.withLock { n } }
        var runner: CommandRunner {
            CommandRunner { [self] argv, timeout in
                if argv.first == "git" { self.lock.withLock { self.n += 1 } }
                return CommandRunner.live.run(argv, timeout)
            }
        }
    }
    let count = GitCount()
    let journal = ScriptedJournal()
    var opts = ScanOptions()
    opts.minBytes = 0
    opts.now = Int64(Date().timeIntervalSince1970)
    opts.ignore = IgnoreList()
    opts.home = t.root
    opts.index = tempIndex(journal)
    defer { try? FileManager.default.removeItem(at: opts.index.url!.deletingLastPathComponent()) }
    var cat = Catalog(rules: [nodeModules])
    cat.expansion = config([t.root + "/dev", t.root + "/wts"], runner: count.runner)

    func sig(_ items: [Item]) -> [String] {
        items.sorted { $0.path < $1.path }.map { "\($0.path) \($0.tier) \($0.bytes) \($0.reasons.joined(separator: "|"))" }
    }
    // The listing at the moment a scan takes its journal id: the next replay reports everything
    // since then, the scans' own git writes included.
    var before = listings(t.root)
    var reported = Set<String>()
    /// A rescan and a cold scan right after it, and how many times the rescan asked git.
    func rescan(_ line: Int = #line) -> (warm: [Item], asked: Int) {
        reported = changedFolders(before, listings(t.root))
        journal.set(JournalChanges(folders: reported))
        before = listings(t.root)
        let n = count.calls
        let warm = Scanner(catalog: cat, options: opts).runAll(progress: nil).all.items
        let asked = count.calls - n
        var o = opts
        o.index = .off
        let cold = Scanner(catalog: cat, options: o).runAll(progress: nil).all.items
        #expect(sig(warm) == sig(cold), "rescan differs from a cold scan (line \(line))")
        return (warm, asked)
    }
    func tier(_ items: [Item], _ suffix: String) -> Tier? { items.first { $0.path.hasSuffix(suffix) }?.tier }

    // Cold, then nothing changed: the second rescan with no change reuses every project.
    let first = rescan()
    #expect(first.asked > 0, "the first scan asks git")
    #expect(first.warm.count == 4)
    _ = rescan()
    let unchanged = rescan()
    #expect(unchanged.asked == 0, "an unchanged tree asked git \(unchanged.asked) times")

    // A node_modules added in a repository and a new project beside it, then one removed.
    t.file("dev/lib/packages/p/package.json", "{}")
    t.file("dev/lib/packages/p/node_modules/y.js", bytes: 1500)
    t.file("dev/fresh/package.json", "{}")
    t.file("dev/fresh/node_modules/z.js", bytes: 1200)
    let added = rescan()
    #expect(added.warm.contains { $0.path.hasSuffix("/dev/lib/packages/p/node_modules") })
    #expect(added.warm.contains { $0.path.hasSuffix("/dev/fresh/node_modules") })
    t.file("dev/plain/web/package.json", "{}")
    t.file("dev/plain/web/node_modules/v.js", bytes: 1100)
    let deep = rescan()
    #expect(!reported.contains { $0 == t.root + "/dev" || $0 == t.root + "/dev/plain" }, "the walk must start below the repository")
    #expect(tier(deep.warm, "/dev/plain/web/node_modules") == .review, "untracked package.json in plain")
    try FileManager.default.removeItem(atPath: t.root + "/dev/app/node_modules")
    let removed = rescan()
    #expect(!removed.warm.contains { $0.path.hasSuffix("/dev/app/node_modules") })

    // Git: a new commit, then an uncommitted edit.
    t.file("dev/lib/src/a.js", "2")
    try git("dev/lib", "add", "-A"); try git("dev/lib", "commit", "-qm", "two")
    #expect(tier(rescan().warm, "/dev/lib/node_modules") != .review)
    t.file("dev/lib/src/a.js", "3")
    #expect(tier(rescan().warm, "/dev/lib/node_modules") == .review)

    // The worktree: an edit, then its commit. The commit writes only below dev/app/.git.
    t.file("wts/app-wt/src/a.js", "2")
    #expect(tier(rescan().warm, "/wts/app-wt/node_modules") == .review)
    try git("wts/app-wt", "commit", "-qam", "wt")
    let committed = rescan()
    #expect(!reported.contains { $0.hasPrefix(t.root + "/wts/") })
    #expect(tier(committed.warm, "/wts/app-wt/node_modules") != .review)
}

/// A real journal that waits as long as a loaded test machine needs. With the shipped
/// one-second settle wait, a busy machine falls back to a full walk: safe, but not what
/// these tests check.
func patientJournal() -> FSEventsJournal {
    var j = FSEventsJournal(timeout: 10)
    j.settleTimeout = 10
    j.markTimeout = 10
    return j
}
