// What a scan read of each package cache entry, saved in the index so a rescan does not read every file of every entry
// again (`Scanner.oldCacheEntries`: about 14 s on the owner's bun cache, every scan).
//
// A saved read may only say keep: the caller takes one only when it says the entry is not old enough yet, shares its
// blocks, or is too small to offer (`SavedEntry.keeps`). An entry that may be offered is read again every scan: a
// clone made where the journal does not look, or an access time a read moved, shows no event. A saved read stands only
// when all of these hold:
// - the index's own replay holds: the journal answered, lost nothing, did not overflow, is the same journal, and the
//   last full walk is within `IndexSettings.maxAge` (the caller passes a memo only then);
// - no folder the journal names changed at the entry or under it, or above the cache folder, and none must be read
//   again at, under or above the entry. A plain change at the cache folder itself, or at a scope folder between it
//   and the entry, is a sibling installed or removed: the entry's own identity catches it being made, replaced or
//   moved;
// - the entry itself is the same object: device, inode, birth, write and change time;
// - the read was complete, and its measure (when there is one) had no errors.
// Never saved: the process list, open files, live sockets, the tier (it comes from the saved `newest` against the
// scan's clock) and which entries a link holds (worked out again each scan).
import Darwin
import Foundation

struct SavedEntry: Codable, Equatable, Sendable {
    /// The entry's own folder (or file) when it was read: device, inode, and birth, write and change times in ns.
    var dev: Int64
    var ino: UInt64
    var birth: Int64
    var mtime: Int64
    var ctime: Int64
    var newest: Int64
    var complete: Bool
    var shared: Bool
    var links: [String] = []
    /// What deleting it frees; nil when it was not measured (it was not old enough then).
    var measure: Measure?
    /// No socket file in it within two levels (`KeepSafe.socketFiles == .none`); nil when not looked at.
    var socketFree: Bool?

    enum CodingKeys: String, CodingKey {
        case dev = "d", ino = "i", birth = "b", mtime = "m", ctime = "c", newest = "n", complete = "x", shared = "s", links = "l"
        case measure = "z", socketFree = "k"
    }

    var use: LastUse { LastUse(newest: newest, complete: complete, shared: shared, links: links) }

    /// Whether this read says the entry stays: it was not old enough yet (`since` is the layout's line), it shares its
    /// blocks, or it was measured too small to offer. Only then may it be taken without a fresh read: a newer time or a
    /// clone found later can only hold the entry, and so can growth, which is a write the journal reports.
    func keeps(since: Int64) -> Bool {
        shared || !use.unusedSince(since) || measure.map { $0.bytes < Scanner.entryMinBytes } == true
    }

    struct Identity: Equatable {
        var dev: Int64, ino: UInt64, birth: Int64, mtime: Int64, ctime: Int64
    }

    var identity: Identity { Identity(dev: dev, ino: ino, birth: birth, mtime: mtime, ctime: ctime) }

    init(_ id: Identity, _ use: LastUse) {
        dev = id.dev
        ino = id.ino
        birth = id.birth
        mtime = id.mtime
        ctime = id.ctime
        newest = use.newest
        complete = use.complete
        shared = use.shared
        links = use.links
    }

    static func identity(of path: String) -> Identity? {
        var st = stat()
        guard lstat(path, &st) == 0 else { return nil }
        func ns(_ t: timespec) -> Int64 { Int64(t.tv_sec) &* 1_000_000_000 &+ Int64(t.tv_nsec) }
        return Identity(
            dev: Int64(st.st_dev), ino: UInt64(st.st_ino), birth: ns(st.st_birthtimespec), mtime: ns(st.st_mtimespec),
            ctime: ns(st.st_ctimespec))
    }
}

/// The saved reads one scan may reuse, and the reads it makes, to save. Safe to use from many threads.
final class EntryMemo: @unchecked Sendable {
    private let usable: [String: SavedEntry]
    private let lock = NSLock()
    private var fresh: [String: SavedEntry] = [:]
    private var looked = Set<String>()

    /// Nothing to reuse: a full walk, no index, or a journal that could not be replayed.
    init() { usable = [:] }

    /// The saved reads the journal's `changes` since they were made leave standing.
    init(saved: [String: SavedEntry], changes: JournalChanges) {
        usable = Self.standing(saved, changes)
    }

    static func standing(_ saved: [String: SavedEntry], _ changes: JournalChanges) -> [String: SavedEntry] {
        guard !saved.isEmpty else { return [:] }
        // Every changed folder and each folder above it: an entry in here has a change at or under it.
        var touched = Set<String>()
        for f in changes.folders { IndexedMeasure.addAncestors(f, to: &touched) }
        return saved.filter { path, _ in
            if touched.contains(path) { return false }
            let root = cacheRoot(of: path)
            var p = path
            while let up = parentFolder(p) {
                if changes.folders.contains(up), root.map({ !IgnoreList.inside(up, $0) }) ?? true { return false }
                p = up
            }
            return !changes.rescan.contains(where: { r in IgnoreList.inside(path, r) || IgnoreList.inside(r, path) })
        }
    }

    /// The pruned cache an entry is in (`Scanner.entryLayouts`), or nil.
    static func cacheRoot(of path: String) -> String? {
        for l in Scanner.entryLayouts {
            if let r = path.range(of: l.suffix + "/") { return String(path[..<r.lowerBound]) + l.suffix }
        }
        return nil
    }

    /// The saved read of `path`, when it still stands for the entry on disk now.
    func reuse(_ path: String) -> SavedEntry? {
        guard let s = usable[path], s.complete, (s.measure?.errors ?? 0) == 0, SavedEntry.identity(of: path) == s.identity else {
            return nil
        }
        return s
    }

    /// Records this scan's read of `path`; nil when it may not be saved (incomplete, or a measure with errors).
    func record(_ path: String, _ e: SavedEntry?) {
        lock.withLock {
            looked.insert(path)
            if let e, e.complete, (e.measure?.errors ?? 0) == 0 { fresh[path] = e } else { fresh[path] = nil }
        }
    }

    /// What to save: this scan's reads, and the standing ones it did not look at.
    var saved: [String: SavedEntry] {
        lock.withLock { usable.filter { !looked.contains($0.key) }.merging(fresh) { _, new in new } }
    }
}
