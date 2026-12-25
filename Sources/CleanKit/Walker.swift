// Parallel directory sizing with getattrlistbulk(2): one syscall returns the names and
// attributes of many entries, instead of readdir plus an lstat per entry.
//
// One walk sizes many roots at once and keeps the size of every folder it was asked
// about, so an item nested in another is read once, not twice. A walk can reuse saved
// folder sizes from the last scan (see Index.swift) and then reads only changed branches.
import Darwin
import Dispatch
import Synchronization

public struct Measure: Sendable, Equatable, Codable {
    /// Allocated bytes on disk that deleting the folder would free. A hard-linked file or
    /// an APFS clone counts once, and only when every link or copy is inside.
    public var bytes: UInt64 = 0
    public var files: UInt64 = 0
    public var dirs: UInt64 = 0
    /// Entries or folders that could not be read (permissions, races, folders in iCloud). Every
    /// "read whole" check trusts `errors == 0`, so a folder in iCloud counts here too: what it
    /// holds is unknown. `errors - inCloud` is what failed for other reasons.
    public var errors: UInt64 = 0
    /// Newest modification time of anything inside, seconds since 1970. 0 when empty.
    public var newest: Int64 = 0
    /// Folders whose contents are only in iCloud. Never opened, so what they hold is in
    /// neither `bytes` nor `files`: show them as "in iCloud", not as empty. Each is also in `errors`.
    public var inCloud: UInt64 = 0

    public init() {}

    mutating func merge(_ o: Measure) {
        bytes &+= o.bytes; files &+= o.files; dirs &+= o.dirs; errors &+= o.errors; inCloud &+= o.inCloud
        newest = max(newest, o.newest)
    }

    private enum CodingKeys: String, CodingKey { case bytes, files, dirs, errors, newest, inCloud }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bytes = try c.decode(UInt64.self, forKey: .bytes)
        files = try c.decode(UInt64.self, forKey: .files)
        dirs = try c.decode(UInt64.self, forKey: .dirs)
        errors = try c.decode(UInt64.self, forKey: .errors)
        newest = try c.decode(Int64.self, forKey: .newest)
        // Saved before folders in iCloud were counted.
        inCloud = try c.decodeIfPresent(UInt64.self, forKey: .inCloud) ?? 0
    }
}

private let attrCmnError: UInt32 = 0x2000_0000  // ATTR_CMN_ERROR
// <sys/attr.h> extended common attributes; they ride in `forkattr` with FSOPT_ATTR_CMN_EXTENDED.
private let fsoptCmnExtended: UInt32 = 0x20
private let cmnextPrivateSize: attrgroup_t = 0x8
private let cmnextCloneID: attrgroup_t = 0x100
private let cmnextExtFlags: attrgroup_t = 0x200
private let cmnextCloneRefcnt: attrgroup_t = 0x1000
// <sys/stat.h> extended flags.
private let efMayShareBlocks: UInt64 = 0x1
private let efSharesAllBlocks: UInt64 = 0x40
private let bufSize = 64 * 1024
/// At most this many progress updates per second.
private let progressInterval: UInt64 = 50_000_000

private let attrs: attrlist = {
    var a = attrlist()
    a.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
    a.commonattr =
        attrgroup_t(ATTR_CMN_RETURNED_ATTRS) | attrCmnError | attrgroup_t(ATTR_CMN_NAME)
        | attrgroup_t(ATTR_CMN_DEVID) | attrgroup_t(ATTR_CMN_OBJTYPE) | attrgroup_t(ATTR_CMN_MODTIME)
        | attrgroup_t(ATTR_CMN_FLAGS) | attrgroup_t(ATTR_CMN_FILEID)
    a.dirattr = attrgroup_t(ATTR_DIR_MOUNTSTATUS)
    a.fileattr = attrgroup_t(ATTR_FILE_LINKCOUNT) | attrgroup_t(ATTR_FILE_ALLOCSIZE)
    // Extended flags, clone ids and clone counts are nearly free and say which files are
    // clones. Private size is not: APFS looks up every file's extents for it (2.5x the
    // whole read on a bun cache), so it is asked only for big partly shared files.
    a.forkattr = cmnextCloneID | cmnextExtFlags | cmnextCloneRefcnt
    return a
}()

/// The same, plus each file's length: only a walk that lists its files asks for it.
private let listAttrs: attrlist = {
    var a = attrs
    a.fileattr |= attrgroup_t(ATTR_FILE_DATALENGTH)
    return a
}()

/// One regular file a listing walk saw. Symbolic links and folders are never handed on.
public struct WalkedFile: Sendable, Equatable {
    public var path: String
    public var length: UInt64
    public var onDisk: UInt64
    public var modified: Int64
    public var dev: dev_t
    public var fileID: UInt64
    /// Names of this file (hard links). Above 1: removing one name frees nothing.
    public var links: UInt32
    /// APFS clone id and how many files share those blocks. Above 1: removing one frees nothing.
    public var cloneID: UInt64
    public var cloneCount: UInt32
}

private let privateSizeAttrs: attrlist = {
    var a = attrlist()
    a.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
    a.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS)
    a.forkattr = cmnextPrivateSize
    return a
}()

/// A file that may share blocks but is not a full clone is asked its private size from
/// this size up. Below it, allocated size is used: on a bun cache every such file sampled
/// (1,225 of 1,225) had private size equal to allocated size (a clone deleted long ago
/// leaves the flag set), and asking all 658k of them doubled the walk. Roots a walk is told
/// to measure exactly (the folders `measureTogether` is asked about) ask at every size.
let partialLookupMin: UInt64 = 1 << 20

private let bufKey: pthread_key_t = {
    var k = pthread_key_t()
    pthread_key_create(&k) { $0.deallocate() }
    return k
}()

/// One 64 KB buffer per OS thread, reused across folders.
private func threadBuffer() -> UnsafeMutableRawPointer {
    if let p = pthread_getspecific(bufKey) { return p }
    let p = UnsafeMutableRawPointer.allocate(byteCount: bufSize, alignment: 16)
    pthread_setspecific(bufKey, p)
    return p
}

/// A folder's saved size. Valid while its file id is the same and nothing below changed.
struct SavedDir: Sendable, Equatable {
    var id: UInt64
    var m: Measure
    /// Holds part of a hard-link or clone family counted further up: its size alone is
    /// not what reusing it would need, so it is always read again.
    var split = false
}

struct Reuse: Sendable {
    var dirs: [String: SavedDir]
    var dirty: Set<String>
    var rescan: [String]

    func usable(_ path: String, id: UInt64) -> Measure? {
        guard let s = dirs[path], s.id == id, !s.split, !dirty.contains(path),
            !rescan.contains(where: { path == $0 || path.hasPrefix($0 + "/") })
        else { return nil }
        return s.m
    }
}

/// One folder being read. Its total is final when it and every subfolder are done.
private final class Node: @unchecked Sendable {
    let path: [CChar]  // NUL-terminated
    let parent: Node?
    let dev: dev_t
    let id: UInt64
    let root: Int  // index of the walk root it belongs to
    let depth: Int
    let lock = Lock()
    var m = Measure()
    var pending = 1  // itself plus subfolders not finished

    init(path: [CChar], parent: Node?, dev: dev_t, id: UInt64, root: Int, mtime: Int64) {
        self.path = path; self.parent = parent; self.dev = dev; self.id = id; self.root = root
        depth = (parent?.depth ?? -1) + 1
        m.dirs = 1
        m.newest = mtime
    }

    var string: String { path.withUnsafeBufferPointer { String(cString: $0.baseAddress!) } }
}

/// Hard links to one file, or files that are clones of each other (same clone id). Their
/// shared blocks count once, and only when every member was seen: otherwise deleting
/// what was seen frees nothing shared.
private struct Family {
    var refcnt: UInt32
    var seen: UInt32 = 0
    /// Bytes freed when every member goes.
    var shared: UInt64
    /// Bytes on disk the members hold together with a clone outside the family (hard links to a
    /// file that is also a clone): never freed by removing the members.
    var held: UInt64 = 0
    var dirs: [Node] = []  // folders holding a member
}

/// Families split over shards so threads rarely wait on each other.
private final class FamilyShard: @unchecked Sendable {
    let lock = Lock()
    var families: [FamilyKey: Family] = [:]
}

private struct FamilyKey: Hashable {
    var clone: Bool  // clone id or file id
    var dev: dev_t
    var id: UInt64
}

/// One parallel walk over many roots.
final class Walk: @unchecked Sendable {
    let reuse: Reuse?
    /// Folders whose size is always kept (item paths), NUL-terminated like `Node.path`.
    let wanted: Set<[CChar]>
    /// Other folders are kept when their subtree holds at least this many entries.
    let minSavedEntries: UInt64
    let progress: (@Sendable (ScanProgress) -> Void)?
    let priority: DispatchQoS.QoSClass
    /// Roots below this index ask the private size of every partly shared file, whatever its size.
    var exactRoots = 0
    /// Folders read per root before the walk stops going deeper there. A root that hit it is in
    /// `capped`, and its size is only what was read: a lower bound.
    var folderCap = Int.max
    private var readPerRoot: [Int] = []
    private(set) var capped: Set<Int> = []
    /// A listing walk: each regular file is handed here. Nil for a walk that only measures.
    var onFile: (@Sendable (WalkedFile) -> Void)?
    /// A listing walk reads a subfolder only when this says yes (given its full path).
    var enters: (@Sendable (String) -> Bool)?
    /// Asked before each folder: true stops the walk there, its folders left unread.
    var stop: (@Sendable () -> Bool)?
    /// The st_flags bit that marks a folder in iCloud. Tests set one a fixture can carry.
    var datalessFlag = Dataless.flag | Dataless.testFlag

    private let lock = Lock()
    private(set) var saved: [String: SavedDir] = [:]
    private(set) var reused: [String] = []
    private var results: [Measure] = []
    private var rootPaths: [String] = []
    /// Per root: allocated bytes that are in no family and were not counted as freed, because
    /// something the walk cannot name shares them (a partly changed clone, a snapshot).
    private var uncounted: [UInt64] = []
    private let shards = (0..<16).map { _ in FamilyShard() }

    let folders = Atomic<Int>(0)
    private let bytesFound = Atomic<UInt64>(0)
    private let lastEmit = Atomic<UInt64>(0)

    // Work: folders waiting to be read. The caller of `run` reads them itself, and helper
    // threads join in when there is more than one folder waiting. The caller never waits
    // for a queued block to start: a blocking wait on a pooled thread (Swift concurrency's
    // or GCD's) for work queued on a pool deadlocks once enough callers do it at once,
    // because the waiting callers use up the threads the queued work needs.
    private let mutex = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
    private let wake = UnsafeMutablePointer<pthread_cond_t>.allocate(capacity: 1)
    private var stack: [Node] = []
    private var outstanding = 0
    private var idle = 0
    private var helpers = 0
    private static let maxHelpers = max(0, sysconf(_SC_NPROCESSORS_ONLN) - 1)

    init(
        reuse: Reuse? = nil, wanted: Set<String> = [], minSavedEntries: UInt64 = .max,
        priority: DispatchQoS.QoSClass = .userInitiated, progress: (@Sendable (ScanProgress) -> Void)? = nil
    ) {
        self.reuse = reuse; self.minSavedEntries = minSavedEntries; self.progress = progress; self.priority = priority
        self.wanted = Set(wanted.map { Array($0.utf8CString) })
        pthread_mutex_init(mutex, nil)
        pthread_cond_init(wake, nil)
    }

    deinit {
        pthread_cond_destroy(wake)
        pthread_mutex_destroy(mutex)
        wake.deallocate()
        mutex.deallocate()
    }

    /// Measures each root. Roots must not be inside one another.
    func run(_ roots: [String]) -> [Measure] {
        results = [Measure](repeating: .init(), count: roots.count)
        rootPaths = roots.map { $0.count > 1 && $0.hasSuffix("/") ? String($0.dropLast()) : $0 }
        uncounted = [UInt64](repeating: 0, count: roots.count)
        readPerRoot = [Int](repeating: 0, count: roots.count)
        for (i, path) in rootPaths.enumerated() {
            var st = stat()
            guard lstat(path, &st) == 0 else {
                lock.with { results[i].errors = 1 }
                continue
            }
            let mtime = Int64(st.st_mtimespec.tv_sec)
            if (st.st_mode & S_IFMT) == S_IFDIR, st.st_flags & datalessFlag != 0 {
                var m = Measure()
                m.dirs = 1; m.inCloud = 1; m.errors = 1; m.newest = mtime
                lock.with { results[i] = m }
                continue
            }
            if (st.st_mode & S_IFMT) != S_IFDIR {
                var m = Measure()
                if (st.st_mode & S_IFMT) == S_IFREG { m.files = 1; m.bytes = UInt64(st.st_blocks) * 512 }
                m.newest = mtime
                lock.with { results[i] = m }
                continue
            }
            let id = UInt64(st.st_ino)
            if let m = reuse?.usable(path, id: id) {
                lock.with {
                    results[i] = m
                    reused.append(path)
                }
                bytesFound.add(m.bytes, ordering: .relaxed)
                continue
            }
            submit(Node(path: Array(path.utf8CString), parent: nil, dev: st.st_dev, id: id, root: i, mtime: mtime))
        }
        work(helper: false)
        addCompleteFamilies()
        progress?(ScanProgress(foldersRead: folders.load(ordering: .relaxed), bytesFound: results.reduce(0) { $0 + $1.bytes }))
        return results
    }

    private func submit(_ n: Node) {
        pthread_mutex_lock(mutex)
        stack.append(n)
        outstanding += 1
        var spawn = false
        if idle > 0 {
            pthread_cond_signal(wake)
        } else if stack.count > 1 && helpers < Self.maxHelpers {
            helpers += 1
            spawn = true
        }
        pthread_mutex_unlock(mutex)
        // A helper only speeds the walk up: if it starts late or never, `run` still finishes.
        if spawn { DispatchQueue.global(qos: priority).async { self.work(helper: true) } }
    }

    /// Reads folders until every submitted one is done. Waits only while another thread is
    /// reading a folder, which either submits more work or finishes.
    private func work(helper: Bool) {
        // Folders in iCloud are never opened, but one evicted while the walk runs must fail to
        // read, not download.
        Dataless.offline { workOffline(helper: helper) }
    }

    private func workOffline(helper: Bool) {
        pthread_mutex_lock(mutex)
        while true {
            if let n = stack.popLast() {
                pthread_mutex_unlock(mutex)
                read(n)
                pthread_mutex_lock(mutex)
                outstanding -= 1
                if outstanding == 0 { pthread_cond_broadcast(wake) }
                continue
            }
            if outstanding == 0 { break }
            idle += 1
            pthread_cond_wait(wake, mutex)
            idle -= 1
        }
        if helper { helpers -= 1 }
        pthread_mutex_unlock(mutex)
    }

    /// Reads one folder, sizes its files, and hands each subfolder on.
    private func read(_ node: Node) {
        var m = Measure()
        var unnamed: UInt64 = 0
        defer {
            if unnamed > 0 { lock.with { uncounted[node.root] += unnamed } }
            folders.add(1, ordering: .relaxed)
            bytesFound.add(m.bytes, ordering: .relaxed)
            emitProgress()
            finish(node, m)
        }
        if folderCap != .max {
            let over = lock.with { () -> Bool in
                readPerRoot[node.root] += 1
                guard readPerRoot[node.root] > folderCap else { return false }
                capped.insert(node.root)
                return true
            }
            if over { return }  // finished empty: the root's size is a lower bound
        }
        if let stop, stop() { return }
        let path = node.path
        let fd = path.withUnsafeBufferPointer { open($0.baseAddress!, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC) }
        guard fd >= 0 else { m.errors = 1; return }
        defer { close(fd) }
        let buf = threadBuffer()
        var al = onFile == nil ? attrs : listAttrs
        let base = path.count - 1  // length without the NUL
        while true {
            let n = getattrlistbulk(fd, &al, buf, bufSize, UInt64(fsoptCmnExtended))
            if n < 0 && errno == EINTR { continue }
            if n <= 0 { if n < 0 { m.errors += 1 }; break }
            var entry = UnsafeRawPointer(buf)
            for _ in 0..<n {
                let len = Int(entry.loadUnaligned(as: UInt32.self))
                defer { entry += len }
                var q = entry + 4
                let returned = q.loadUnaligned(as: attribute_set_t.self)
                q += MemoryLayout<attribute_set_t>.size
                if returned.commonattr & attrCmnError != 0 {
                    let err = q.loadUnaligned(as: UInt32.self); q += 4
                    if err != 0 { m.errors += 1; continue }
                }
                let nameRef = q
                q += MemoryLayout<attrreference_t>.size
                let entryDev = q.loadUnaligned(as: dev_t.self); q += MemoryLayout<dev_t>.size
                let objType = q.loadUnaligned(as: fsobj_type_t.self); q += MemoryLayout<fsobj_type_t>.size
                let mtime = q.loadUnaligned(as: timespec.self); q += MemoryLayout<timespec>.size
                var flags: UInt32 = 0
                if returned.commonattr & attrgroup_t(ATTR_CMN_FLAGS) != 0 { flags = q.loadUnaligned(as: UInt32.self); q += 4 }
                let fileID = q.loadUnaligned(as: UInt64.self); q += 8
                m.newest = max(m.newest, Int64(mtime.tv_sec))
                let name = (nameRef + Int(nameRef.loadUnaligned(as: Int32.self))).assumingMemoryBound(to: CChar.self)
                if objType == fsobj_type_t(VDIR.rawValue) {
                    if returned.dirattr & attrgroup_t(ATTR_DIR_MOUNTSTATUS) != 0,
                        q.loadUnaligned(as: UInt32.self) & UInt32(DIR_MNTSTATUS_MNTPOINT) != 0
                    {
                        continue
                    }
                    if entryDev != node.dev { continue }
                    if flags & datalessFlag != 0 {
                        // Listing it would download it: a leaf, counted as a folder in iCloud and as
                        // unread, so nothing that holds it passes as read whole.
                        m.dirs += 1; m.inCloud += 1; m.errors += 1
                        continue
                    }
                    let nameLen = Int(nameRef.loadUnaligned(fromByteOffset: 4, as: UInt32.self))  // includes NUL
                    let child = [CChar](unsafeUninitializedCapacity: base + 1 + nameLen) { b, count in
                        path.withUnsafeBufferPointer { b.baseAddress!.update(from: $0.baseAddress!, count: base) }
                        b[base] = 0x2F
                        (b.baseAddress! + base + 1).update(from: name, count: nameLen)
                        count = base + 1 + nameLen
                    }
                    if let enters, !enters(child.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }) { continue }
                    if let reuse {
                        let s = child.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
                        if let saved = reuse.usable(s, id: fileID) {
                            m.merge(saved)
                            lock.with { reused.append(s) }
                            continue
                        }
                    }
                    node.lock.with { node.pending += 1 }
                    submit(
                        Node(path: child, parent: node, dev: node.dev, id: fileID, root: node.root, mtime: Int64(mtime.tv_sec)))
                } else {
                    var links: UInt32 = 1
                    if returned.fileattr & attrgroup_t(ATTR_FILE_LINKCOUNT) != 0 {
                        links = q.loadUnaligned(as: UInt32.self); q += 4
                    }
                    var alloc: UInt64 = 0
                    if returned.fileattr & attrgroup_t(ATTR_FILE_ALLOCSIZE) != 0 {
                        alloc = UInt64(max(0, q.loadUnaligned(as: off_t.self))); q += 8
                    }
                    var length: UInt64 = 0
                    if returned.fileattr & attrgroup_t(ATTR_FILE_DATALENGTH) != 0 {
                        length = UInt64(max(0, q.loadUnaligned(as: off_t.self))); q += 8
                    }
                    var cloneID: UInt64 = 0, extFlags: UInt64 = 0, refcnt: UInt32 = 0
                    if returned.forkattr & cmnextCloneID != 0 { cloneID = q.loadUnaligned(as: UInt64.self); q += 8 }
                    if returned.forkattr & cmnextExtFlags != 0 { extFlags = q.loadUnaligned(as: UInt64.self); q += 8 }
                    if returned.forkattr & cmnextCloneRefcnt != 0 { refcnt = q.loadUnaligned(as: UInt32.self) }
                    if let onFile, objType == fsobj_type_t(VREG.rawValue) {
                        let full = path.withUnsafeBufferPointer { String(cString: $0.baseAddress!) } + "/" + String(cString: name)
                        onFile(
                            WalkedFile(
                                path: full, length: length, onDisk: alloc, modified: Int64(mtime.tv_sec), dev: node.dev, fileID: fileID,
                                links: links, cloneID: cloneID, cloneCount: refcnt))
                    }
                    m.files += 1
                    if links > 1 {
                        // Hard links to a file that may also be a clone: removing every link frees only
                        // what no clone shares. Unknown counts as nothing freed. Small ones outside the
                        // exact roots keep their allocated size, like other partly shared files.
                        var own = alloc
                        if extFlags & efMayShareBlocks != 0 && alloc > 0 {
                            if extFlags & efSharesAllBlocks != 0 {
                                own = 0
                            } else if alloc >= partialLookupMin || node.root < exactRoots {
                                own = min(alloc, privateSize(fd, name) ?? 0)
                            }
                        }
                        join(FamilyKey(clone: false, dev: node.dev, id: fileID), refcnt: links, shared: own, held: alloc - own, dir: node)
                        continue
                    }
                    if extFlags & efMayShareBlocks != 0 && alloc > 0 {
                        if extFlags & efSharesAllBlocks != 0 {
                            // A full clone: nothing private. Its blocks count once for the family.
                            if refcnt >= 2 {
                                join(FamilyKey(clone: true, dev: node.dev, id: cloneID), refcnt: refcnt, shared: alloc, dir: node)
                            } else {
                                unnamed += alloc
                            }
                            continue
                        }
                        if alloc >= partialLookupMin || node.root < exactRoots {
                            let own = min(alloc, privateSize(fd, name) ?? alloc)
                            unnamed += alloc - own
                            alloc = own
                        }
                    }
                    m.bytes += alloc
                }
            }
        }
    }

    /// Bytes only this file holds: deleting it frees them now.
    private func privateSize(_ fd: Int32, _ name: UnsafePointer<CChar>) -> UInt64? {
        var al = privateSizeAttrs
        var buf = (UInt64(0), UInt64(0), UInt64(0), UInt64(0))
        let r = withUnsafeMutableBytes(of: &buf) { b in
            getattrlistat(fd, name, &al, b.baseAddress, b.count, UInt(FSOPT_NOFOLLOW) | UInt(fsoptCmnExtended))
        }
        guard r == 0 else { return nil }
        return withUnsafeBytes(of: &buf) { b in
            let q = b.baseAddress! + 4
            guard q.loadUnaligned(as: attribute_set_t.self).forkattr & cmnextPrivateSize != 0 else { return nil }
            return UInt64(max(0, (q + MemoryLayout<attribute_set_t>.size).loadUnaligned(as: off_t.self)))
        }
    }

    private func join(_ key: FamilyKey, refcnt: UInt32, shared: UInt64, held: UInt64 = 0, dir: Node) {
        let shard = shards[Int(truncatingIfNeeded: key.id) & 15]
        shard.lock.with {
            var f = shard.families[key] ?? Family(refcnt: refcnt, shared: shared, held: held)
            // Members can disagree: one read outside the exact roots keeps a small partly shared
            // file at its allocated size. Whichever is read first, the family frees the least
            // any member says and holds the most.
            f.shared = min(f.shared, shared)
            f.held = max(f.held, held)
            f.seen += 1
            f.dirs.append(dir)
            shard.families[key] = f
        }
    }

    /// Adds the shared blocks of families found whole to the folders holding them.
    private func addCompleteFamilies() {
        for shard in shards {
            for f in shard.families.values where f.seen >= f.refcnt && f.shared > 0 {
                var lca = f.dirs.first
                for d in f.dirs.dropFirst() { lca = lca.flatMap { commonAncestor($0, d) } }
                guard let lca else { continue }  // members under different roots: nothing to add
                var n: Node? = lca
                while let x = n {
                    saved[x.string]?.m.bytes += f.shared
                    if x.parent == nil { results[x.root].bytes += f.shared }
                    n = x.parent
                }
                for d in f.dirs {
                    var n: Node? = d
                    while let x = n, x !== lca {
                        saved[x.string]?.split = true
                        n = x.parent
                    }
                }
            }
        }
    }

    /// Shared bytes of families found whole with members under more than one root, after `run`.
    /// `addCompleteFamilies` adds a whole family inside one root to that root and leaves these out
    /// of every root; this only reads the families, it changes nothing the roots report.
    func sharedAcrossRoots() -> UInt64 {
        var total: UInt64 = 0
        for shard in shards {
            for f in shard.families.values where f.seen >= f.refcnt && f.shared > 0 {
                guard let first = f.dirs.first?.root, f.dirs.contains(where: { $0.root != first }) else { continue }
                total += f.shared
            }
        }
        return total
    }

    /// What the roots share with each other, after `run`. The first `set` roots are the folders
    /// asked about; the rest are holders (package caches) that may keep their data alive.
    ///
    /// A family's shared blocks are freed only when every member goes. So they count for the
    /// set when all members are in it, for the set plus holders when the rest are in holders
    /// that hold set data, and not at all when a member is somewhere the walk did not read.
    func joint(set: Int) -> JointMeasure {
        var j = JointMeasure()
        j.each = Array(results[..<set])
        j.onDiskEach = (0..<set).map { results[$0].bytes + uncounted[$0] }
        var holderShare = [UInt64](repeating: 0, count: results.count - set)
        // Whole families with members in the set and in holders.
        var mixed: [(shared: UInt64, holders: Set<Int>)] = []
        for shard in shards {
            for (key, f) in shard.families where f.shared + f.held > 0 {
                var members: [Int: UInt64] = [:]
                for d in f.dirs { members[d.root, default: 0] += 1 }
                let inSet = members.filter { $0.key < set }
                let whole = f.seen >= f.refcnt
                if inSet.isEmpty { continue }
                // On disk once, freed never: a clone outside the family holds it.
                for root in inSet.keys { j.onDiskEach[root] += f.held }
                j.onDisk += f.held
                if f.shared == 0 { continue }
                // du knows hard links, not clones: it adds every clone up in full.
                if key.clone { j.duBytes += f.shared * (inSet.values.reduce(0, +) - 1) }
                // Whole and inside one root: `addCompleteFamilies` put it in that root's own bytes.
                if whole && members.count == 1 { continue }
                for root in inSet.keys { j.onDiskEach[root] += f.shared }
                j.onDisk += f.shared
                if inSet.count == members.count {
                    if whole { j.freed += f.shared }
                    continue
                }
                let holders = Set(members.keys.filter { $0 >= set })
                for h in holders { holderShare[h - set] += f.shared }
                if whole { mixed.append((f.shared, holders)) }
            }
        }
        for i in 0..<set {
            j.onDisk += results[i].bytes + uncounted[i]
            j.freed += results[i].bytes
        }
        j.duBytes += j.onDisk
        j.heldElsewhere = j.onDisk - j.freed
        j.errors = results[..<set].reduce(0) { $0 + $1.errors }
        // Only holders that keep set data alive are part of "removed together with the caches".
        let holding = Set(holderShare.indices.filter { holderShare[$0] > 0 }.map { $0 + set })
        j.holders = holderShare.enumerated().map { i, shared in
            JointMeasure.Holder(path: rootPaths[set + i], shared: shared, alone: results[set + i])
        }
        guard !holding.isEmpty else { return j }
        // The set's own data only: what a holder holds for nobody in the set is its own size.
        j.freedWithHolders = mixed.reduce(j.freed) { $0 + $1.shared }
        return j
    }

    private func finish(_ node: Node, _ add: Measure) {
        let done = node.lock.with { () -> Bool in
            node.m.merge(add)
            node.pending -= 1
            return node.pending == 0
        }
        guard done else { return }
        let m = node.m
        let isRoot = node.parent == nil
        if isRoot || m.files + m.dirs >= minSavedEntries || wanted.contains(node.path) {
            let s = node.string
            lock.with { saved[s] = SavedDir(id: node.id, m: m) }
        }
        if let parent = node.parent {
            finish(parent, m)
        } else {
            lock.with { results[node.root] = m }
        }
    }

    private func emitProgress() {
        guard let progress else { return }
        let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let last = lastEmit.load(ordering: .relaxed)
        guard now &- last >= progressInterval,
            lastEmit.compareExchange(expected: last, desired: now, ordering: .relaxed).exchanged
        else { return }
        progress(ScanProgress(foldersRead: folders.load(ordering: .relaxed), bytesFound: bytesFound.load(ordering: .relaxed)))
    }
}

func parentFolder(_ p: String) -> String? {
    guard let slash = p.lastIndex(of: "/") else { return nil }
    return slash == p.startIndex ? (p == "/" ? nil : "/") : String(p[..<slash])
}

/// The deepest folder holding both, or nil when they are under different roots.
private func commonAncestor(_ a: Node, _ b: Node) -> Node? {
    var x: Node? = a, y: Node? = b
    while let p = x, let q = y, p.depth > q.depth { x = p.parent }
    while let p = x, let q = y, q.depth > p.depth { y = q.parent }
    while let p = x, let q = y, p !== q { x = p.parent; y = q.parent }
    return x
}

public struct JointMeasure: Sendable, Equatable, Codable {
    /// Bytes freed when every folder of the set is removed together: private data, plus
    /// hard-linked and cloned data that no file outside the set still holds.
    public var freed: UInt64 = 0
    public var onDisk: UInt64 = 0
    /// What `du` adds up: like `onDisk`, but every clone counted in full.
    public var duBytes: UInt64 = 0
    /// `onDisk - freed`: data that a copy outside the set still holds, so removing the set
    /// does not free it.
    public var heldElsewhere: UInt64 = 0
    public var each: [Measure] = []
    /// Each folder's size on disk, shared blocks once per folder.
    public var onDiskEach: [UInt64] = []
    /// The holders asked about (package caches), with what they share with the set.
    public var holders: [Holder] = []
    /// Bytes of the set's data freed when the holders go with it: `freed`, plus what only the
    /// holders still hold. The holders' other data is not in it. nil when no holder was read
    /// or none holds any of the set's data.
    public var freedWithHolders: UInt64?
    public var errors: UInt64 = 0

    public struct Holder: Sendable, Equatable, Codable {
        public var path: String
        /// Bytes of the set's data that this holder also holds.
        public var shared: UInt64
        public var alone: Measure
    }

    public init() {}
}

public struct CappedMeasure: Sendable, Equatable {
    public var measure: Measure
    public var partial: Bool
}

/// One capped walk: each root, and the copies its roots share with each other.
public struct CappedWalk: Sendable, Equatable {
    public var roots: [CappedMeasure]
    /// Blocks of clones and hard links whose copies are all in the walk, under different roots: counted once here.
    public var shared: UInt64
}

public enum Walker {
    /// Measures folders as one set: what removing all of them together frees. `holders` are
    /// read too but never counted as removed, except in `freedWithHolders`. No path may be
    /// inside another; one that is, or is named twice, is measured as empty.
    ///
    /// Holders are big (a package cache is read in full), so they are read only when at least
    /// `holdersFrom` bytes of the set are held by something outside it.
    public static func measureTogether(_ set: [String], holders: [String] = [], holdersFrom: UInt64 = 0) -> JointMeasure {
        let tidy = { (p: String) in p.count > 1 && p.hasSuffix("/") ? String(p.dropLast()) : p }
        // Keep the first of any two that overlap: a nested root would be counted twice.
        var kept: [String] = []
        let fresh = { (p: String) -> Bool in
            guard !kept.contains(where: { p == $0 || p.hasPrefix($0 + "/") || $0.hasPrefix(p + "/") }) else { return false }
            kept.append(p)
            return true
        }
        let setKept = set.map { fresh(tidy($0)) }
        let setRoots = zip(set, setKept).filter(\.1).map { tidy($0.0) }
        let holderRoots = holders.map(tidy).filter(fresh)
        var walk = Walk()
        walk.exactRoots = setRoots.count
        _ = walk.run(setRoots)
        var j = walk.joint(set: setRoots.count)
        if !holderRoots.isEmpty, j.heldElsewhere > 0, j.heldElsewhere >= holdersFrom {
            walk = Walk()
            walk.exactRoots = setRoots.count
            _ = walk.run(setRoots + holderRoots)
            j = walk.joint(set: setRoots.count)
        }
        // Back to the caller's order, with an empty measure for a path that was not read.
        var each = j.each.makeIterator(), onDisk = j.onDiskEach.makeIterator()
        j.each = setKept.map { $0 ? each.next() ?? Measure() : Measure() }
        j.onDiskEach = setKept.map { $0 ? onDisk.next() ?? 0 : 0 }
        j.errors = j.each.reduce(0) { $0 + $1.errors }
        return j
    }

    /// Measures everything under `path` without following symlinks or crossing into other
    /// volumes. A file (not a folder) is measured on its own.
    public static func measure(_ path: String) -> Measure {
        Walk().run([path])[0]
    }

    /// Lists the regular files under `roots` in one parallel walk (no links followed, no other volume entered), handing
    /// each to `found` from the walk's threads. A subfolder is read only when `enters` says yes; `stop` ends the walk
    /// early. Roots must not be inside one another. Returns what could not be read, per root.
    public static func files(
        _ roots: [String], enters: @escaping @Sendable (String) -> Bool, stop: @escaping @Sendable () -> Bool,
        found: @escaping @Sendable (WalkedFile) -> Void
    ) -> [UInt64] {
        let walk = Walk()
        walk.onFile = found
        walk.enters = enters
        walk.stop = stop
        return walk.run(roots).map(\.errors)
    }

    /// Measures roots in one parallel walk, reading at most `folderCap` folders under each.
    /// A root that had more is `partial`: its size is what was read, never a guess at the rest.
    /// A clone or hard link whose copies are all inside the walk but under different roots is in no
    /// root's bytes; its blocks are in `shared`, once. A copy whose other half the walk never read
    /// (a snapshot, another folder) is in neither. Roots must not be inside one another.
    public static func measure(_ roots: [String], folderCap: Int) -> CappedWalk {
        let walk = Walk()
        walk.folderCap = max(1, folderCap)
        let measures = walk.run(roots)
        return CappedWalk(
            roots: measures.enumerated().map { CappedMeasure(measure: $1, partial: walk.capped.contains($0)) },
            shared: walk.sharedAcrossRoots())
    }
}
