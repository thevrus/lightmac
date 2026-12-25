// When something was last written or unpacked: the newest write or change time of what is inside it, plus files'
// access times as a weak hint.
//
// This is not a last-read time. On macOS a read moves a file's access time only while it is older than the
// file's last write, so a file read every day after it was written can still show the old time. Nothing here
// may treat "access time is old" as "nobody reads it". A folder's own access time is never looked at (our scan,
// Spotlight and backups move it). An APFS clone or hard link of a file is a live copy elsewhere: `shared` says so,
// and that is the one real sign of use a cache like bun's gives.
import Darwin

struct LastUse: Sendable, Equatable {
    var newest: Int64 = 0
    /// False when the look stopped early (`enough` was reached, the budget ran out) or something could not be
    /// read: then `newest` is only a lower bound.
    var complete = true
    /// A file inside shares its blocks with a file outside: a hard link, or an APFS clone still in use.
    var shared = false
    var links: [String] = []

    /// Whether nothing inside was written, unpacked or (as far as access times tell) touched since `since`, by a
    /// full look. Not proof that nobody read it.
    func unusedSince(_ since: Int64) -> Bool { complete && newest > 0 && newest < since }
}

enum UseProbe {
    private static let attrCmnError: attrgroup_t = 0x2000_0000
    private static let fsoptCmnExtended: UInt64 = 0x20
    private static let cmnextCloneRefcnt: attrgroup_t = 0x1000
    private static let bufSize = 64 * 1024

    private static let attrs: attrlist = {
        var a = attrlist()
        a.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        a.commonattr =
            attrgroup_t(ATTR_CMN_RETURNED_ATTRS) | attrCmnError | attrgroup_t(ATTR_CMN_NAME) | attrgroup_t(ATTR_CMN_DEVID)
            | attrgroup_t(ATTR_CMN_OBJTYPE) | attrgroup_t(ATTR_CMN_MODTIME) | attrgroup_t(ATTR_CMN_CHGTIME)
            | attrgroup_t(ATTR_CMN_ACCTIME)
        a.fileattr = attrgroup_t(ATTR_FILE_LINKCOUNT)
        a.forkattr = cmnextCloneRefcnt
        return a
    }()

    /// Reads `path` and everything below it on its own disk. `ctime` counts change times too (an unpacked
    /// archive keeps the old write times of its files; its change time is when it was unpacked). The look stops
    /// as soon as something at or after `enough` is seen, or after `budget` entries.
    static func read(_ path: String, ctime: Bool, enough: Int64 = .max, budget: Int = 200_000, links: Bool = false) -> LastUse {
        // A folder in iCloud fails to list rather than downloading: the look is then incomplete.
        Dataless.offline { look(path, ctime: ctime, enough: enough, budget: budget, links: links) }
    }

    private static func look(_ path: String, ctime: Bool, enough: Int64, budget: Int, links: Bool) -> LastUse {
        var u = LastUse()
        var st = stat()
        guard lstat(path, &st) == 0 else { return LastUse(newest: 0, complete: false) }
        func see(_ t: Int64) { if t > u.newest { u.newest = t } }
        see(Int64(st.st_mtimespec.tv_sec))
        if ctime { see(Int64(st.st_ctimespec.tv_sec)) }
        switch st.st_mode & S_IFMT {
        case S_IFREG:
            see(Int64(st.st_atimespec.tv_sec))
            u.shared = st.st_nlink > 1 || (cloneRefcount(path) ?? 1) > 1
            return u
        case S_IFDIR: break
        default: return u
        }
        let dev = st.st_dev
        var stack = [path]
        var seen = 0
        let buf = UnsafeMutableRawPointer.allocate(byteCount: bufSize, alignment: 16)
        defer { buf.deallocate() }
        while let dir = stack.popLast() {
            if u.newest >= enough || seen > budget { u.complete = false; return u }
            let fd = open(dir, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { u.complete = false; continue }
            defer { close(fd) }
            var al = attrs
            while true {
                let n = getattrlistbulk(fd, &al, buf, bufSize, fsoptCmnExtended)
                if n < 0 && errno == EINTR { continue }
                if n <= 0 { if n < 0 { u.complete = false }; break }
                var entry = UnsafeRawPointer(buf)
                for _ in 0..<n {
                    let len = Int(entry.loadUnaligned(as: UInt32.self))
                    defer { entry += len }
                    seen += 1
                    var q = entry + 4
                    let returned = q.loadUnaligned(as: attribute_set_t.self)
                    q += MemoryLayout<attribute_set_t>.size
                    if returned.commonattr & attrCmnError != 0 {
                        let err = q.loadUnaligned(as: UInt32.self); q += 4
                        if err != 0 { u.complete = false; continue }
                    }
                    let nameRef = q
                    q += MemoryLayout<attrreference_t>.size
                    let entryDev = q.loadUnaligned(as: dev_t.self); q += MemoryLayout<dev_t>.size
                    let type = q.loadUnaligned(as: fsobj_type_t.self); q += MemoryLayout<fsobj_type_t>.size
                    let m = q.loadUnaligned(as: timespec.self); q += MemoryLayout<timespec>.size
                    let c = q.loadUnaligned(as: timespec.self); q += MemoryLayout<timespec>.size
                    let a = q.loadUnaligned(as: timespec.self); q += MemoryLayout<timespec>.size
                    see(Int64(m.tv_sec))
                    if ctime { see(Int64(c.tv_sec)) }
                    if type == fsobj_type_t(VDIR.rawValue) {
                        guard entryDev == dev else { continue }
                        let name = (nameRef + Int(nameRef.loadUnaligned(as: Int32.self))).assumingMemoryBound(to: CChar.self)
                        stack.append(dir + "/" + String(cString: name))
                    } else if type == fsobj_type_t(VLNK.rawValue) {
                        if links {
                            let name = (nameRef + Int(nameRef.loadUnaligned(as: Int32.self))).assumingMemoryBound(to: CChar.self)
                            u.links.append(dir + "/" + String(cString: name))
                        }
                    } else if type == fsobj_type_t(VREG.rawValue) {
                        see(Int64(a.tv_sec))
                        var links: UInt32 = 1
                        if returned.fileattr & attrgroup_t(ATTR_FILE_LINKCOUNT) != 0 { links = q.loadUnaligned(as: UInt32.self); q += 4 }
                        var refcnt: UInt32 = 0
                        if returned.forkattr & cmnextCloneRefcnt != 0 { refcnt = q.loadUnaligned(as: UInt32.self) }
                        if links > 1 || refcnt > 1 { u.shared = true }
                    }
                }
            }
        }
        return u
    }

    /// How many files share this file's clone blocks, or nil when the disk cannot say.
    static func cloneRefcount(_ path: String) -> UInt32? {
        var al = attrlist()
        al.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        al.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS)
        al.forkattr = cmnextCloneRefcnt
        var buf = (UInt64(0), UInt64(0), UInt64(0), UInt64(0))
        let r = withUnsafeMutableBytes(of: &buf) { b in
            getattrlist(path, &al, b.baseAddress, b.count, UInt32(FSOPT_NOFOLLOW) | UInt32(fsoptCmnExtended))
        }
        guard r == 0 else { return nil }
        return withUnsafeBytes(of: &buf) { b in
            let q = b.baseAddress! + 4
            guard q.loadUnaligned(as: attribute_set_t.self).forkattr & cmnextCloneRefcnt != 0 else { return nil }
            return (q + MemoryLayout<attribute_set_t>.size).loadUnaligned(as: UInt32.self)
        }
    }
}
