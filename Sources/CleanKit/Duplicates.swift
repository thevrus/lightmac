// Duplicate files: the same bytes under two or more names, in Downloads, Desktop, Documents and folders the user adds.
// Read-only. Files are matched by length, then a hash of their first 16 KB, then a hash of every byte: names and
// pictures never make two files the same. What would free nothing (hard links, APFS clones) is named apart, never
// offered. Nothing here moves a file: removal goes through the remover, as a hand pick of tier `review`.
import CryptoKit
import Darwin
import Foundation

public struct DuplicateFile: Codable, Sendable, Equatable, Identifiable {
    public var id: String { path }
    public var path: String
    public var bytes: UInt64
    /// On disk: what moving it to the Trash and emptying the Trash frees.
    public var onDisk: UInt64
    public var modified: Int64
    /// The copy that stays. Never offered.
    public var keep: Bool
    /// Selected at first: only a copy-suffix name in Downloads whose kept twin is in Downloads too.
    public var ticked: Bool
    /// Why LightMac will not move it, or nil when it may (after the user selects it and says yes).
    public var stays: String?

    public init(path: String, bytes: UInt64, onDisk: UInt64, modified: Int64, keep: Bool, ticked: Bool, stays: String?) {
        self.path = path
        self.bytes = bytes
        self.onDisk = onDisk
        self.modified = modified
        self.keep = keep
        self.ticked = ticked
        self.stays = stays
    }
}

/// Files with identical bytes. The first is the one kept.
public struct DuplicateGroup: Codable, Sendable, Equatable, Identifiable {
    public var id: String { keep }
    public var keep: String
    public var why: String
    public var files: [DuplicateFile]
    public var bytes: UInt64 { files.first?.bytes ?? 0 }
    public var extra: UInt64 { files.filter { !$0.keep }.reduce(0) { $0 + $1.onDisk } }

    public init(keep: String, why: String, files: [DuplicateFile]) {
        self.keep = keep
        self.why = why
        self.files = files
    }

    private enum Written: String, CodingKey { case keep, why, files, claimed_free }

    /// JSON names what removing every copy but the kept one frees (`claimed_free`, on disk). Without it a reader can only
    /// add up lengths, and a sparse file's length can be many times what it holds on disk.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Written.self)
        try c.encode(keep, forKey: .keep)
        try c.encode(why, forKey: .why)
        try c.encode(files, forKey: .files)
        try c.encode(extra, forKey: .claimed_free)
    }
}

/// Names that share their bytes on disk: removing one frees nothing while another stays.
public struct SharedCopies: Codable, Sendable, Equatable, Identifiable {
    public var id: String { paths.joined(separator: "\n") }
    public var paths: [String]
    public var reason: String

    public init(paths: [String], reason: String) {
        self.paths = paths
        self.reason = reason
    }
}

public struct DuplicateReport: Codable, Sendable, Equatable {
    public var roots: [String] = []
    public var groups: [DuplicateGroup] = []
    /// Hard links and clones found together: listed so the user knows, never offered.
    public var shared: [SharedCopies] = []
    /// Files left out on purpose, by reason ("changed in the last hour": 3).
    public var leftOut: [String: Int] = [:]
    /// Added folders that were not searched, with why.
    public var refused: [String: String] = [:]
    public var unreadable: UInt64 = 0
    /// Stopped before the end: what is listed is only part of it.
    public var stopped = false
    public var seconds: Double = 0

    public init() {}

    public var extra: UInt64 { groups.reduce(0) { $0 + $1.extra } }
    public var ticked: [DuplicateFile] { groups.flatMap(\.files).filter(\.ticked) }
}

public struct DuplicateFinder: Sendable {
    public var home: String
    public var roots: [String]
    /// A copy changed this recently may still be being written or edited: it is left out.
    public var settle: TimeInterval = 3600
    public var now: Date = Date()

    /// Downloads, Desktop and Documents of `home`, then the folders the user added.
    /// Added folders that were refused, with why.
    public var refused: [String: String] = [:]

    /// Downloads, Desktop and Documents of `home`, then the folders the user added, each as the disk names it. An added
    /// folder that is refused, or is one already searched under another spelling, is left out.
    public init(home: String = Paths.home, added: [String] = []) {
        let home = Paths.real(home) ?? home
        self.home = home
        var roots = Self.standardFolders.map { home + "/" + $0 }
        for folder in added {
            switch Self.resolve(folder: folder, home: home) {
            case .success(let path): roots.append(path)
            case .failure(let why): refused[folder] = why.text
            }
        }
        self.roots = Self.unique(roots)
    }

    struct Refused: Error { var text: String }

    static func unique(_ paths: [String]) -> [String] {
        var seen = Set<String>()
        return paths.filter { seen.insert(Paths.fold($0)).inserted }
    }

    /// Whether macOS treats this folder as one document or bundle. Only a name with an extension is asked.
    static func isPackage(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent.lowercased()
        guard !(name as NSString).pathExtension.isEmpty else { return false }
        if packages.contains(where: { name.hasSuffix($0) }) { return true }
        return (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isPackageKey]).isPackage) == true
    }

    public static let standardFolders = ["Downloads", "Desktop", "Documents"]
    /// LightMac never moves anything inside these folders of the home (the remover refuses them).
    static let neverMoved = ["Documents", "Desktop", "Pictures", "Music", "Movies", "Public"]
    /// Packages and libraries: one thing on the outside, never looked into.
    static let packages =
        [".app"] + SafetyPage.neverSuffixes + [
            ".framework", ".bundle", ".plugin", ".kext", ".xcarchive", ".sparsebundle", ".logicx", ".band", ".pages", ".numbers", ".key",
        ]
    /// Folders that belong to tools and are made again by them.
    static let toolFolders: Set<String> = ["node_modules", "Pods", "DerivedData", ".build"]
    /// The Music and TV apps keep their media in plain folders: never looked into.
    static let mediaLibraries = ["/Music/Music", "/Music/iTunes", "/Movies/TV"]

    /// Why a folder the user picked cannot be searched, or nil when it can.
    public static func refusal(folder: String, home: String = Paths.home) -> String? {
        if case .failure(let why) = resolve(folder: folder, home: home) { return why.text }
        return nil
    }

    /// The folder as the disk names it (links followed), or why it cannot be searched. Every check is made on that
    /// name, so a link cannot lead into Library, a repository or another disk.
    public static func resolved(folder: String, home: String = Paths.home) -> String? {
        try? resolve(folder: folder, home: home).get()
    }

    static func resolve(folder: String, home rawHome: String) -> Result<String, Refused> {
        func no(_ why: String) -> Result<String, Refused> { .failure(Refused(text: why)) }
        guard let home = Paths.real(rawHome) else { return no("your home folder cannot be read") }
        guard folder.hasPrefix("/") else { return no("write the folder's full path") }
        guard let path = Paths.real(folder) else { return no("it is not there") }
        let f = Paths.fold(path), h = Paths.fold(home)
        guard f.hasPrefix(h + "/") else { return no("LightMac looks for duplicates only inside your home folder") }
        var st = stat(), hs = stat()
        guard lstat(path, &st) == 0, st.st_mode & S_IFMT == S_IFDIR else { return no("it is not a folder") }
        guard lstat(home, &hs) == 0, st.st_dev == hs.st_dev else { return no("it is on another disk") }
        let rel = String(f.dropFirst(h.count + 1))
        if let own = standardFolders.first(where: { rel == Paths.fold($0) || rel.hasPrefix(Paths.fold($0) + "/") }) {
            return no("\(own) is searched already")
        }
        if rel == "library" || rel.hasPrefix("library/") { return no("the Library folder holds app data, not your files") }
        if mediaLibraries.map(Paths.fold).contains(where: { f == h + $0 || f.hasPrefix(h + $0 + "/") }) {
            return no("it is the Music or TV app's library")
        }
        var at = path
        while at.count > home.count {
            let n = (at as NSString).lastPathComponent
            if n.hasPrefix(".") || toolFolders.contains(n) { return no("it is a hidden or tool folder") }
            if isPackage(at) { return no("it is inside an app, a library or a document package") }
            if lstat(at + "/.git", &st) == 0 { return no("it is inside a git repository") }
            at = (at as NSString).deletingLastPathComponent
        }
        return .success(path)
    }

    /// Whether a walk goes into this folder: not hidden, not a package or library, not a tool's folder, not a git repo.
    static func enters(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent
        if name.hasPrefix(".") || toolFolders.contains(name) || name == "Media.localized" { return false }
        if mediaLibraries.contains(where: { path.hasSuffix($0) }) || isPackage(path) { return false }
        var st = stat()
        return lstat(path + "/.git", &st) != 0
    }

    /// A name such as "report 1", "report (2)", "report copy" or "report copy 2".
    public static func hasCopySuffix(_ path: String) -> Bool {
        let stem = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        return stem.range(of: copySuffix, options: .regularExpression) != nil
    }

    static let copySuffix = #" (\d+|\(\d+\)|copy|copy \d+)$"#

    /// The name without its copy suffix: "report 1.pdf" is "report.pdf".
    static func original(_ path: String) -> String {
        let name = (path as NSString).lastPathComponent, ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        let base = stem.replacingOccurrences(of: copySuffix, with: "", options: .regularExpression)
        return ext.isEmpty ? base : base + "." + ext
    }

    // MARK: Finding

    /// Reads the roots and returns the groups. `stop` is asked often: true ends it, with what was found so far.
    public func find(stop: @escaping @Sendable () -> Bool = { false }) -> DuplicateReport {
        let started = Date()
        var report = DuplicateReport()
        let roots = Self.outermost(
            roots.filter { r in
                var st = stat(); return lstat(r, &st) == 0 && st.st_mode & S_IFMT == S_IFDIR
            })
        report.roots = roots
        report.refused = refused
        let found = Locked<[WalkedFile]>([])
        let errors = Walker.files(roots, enters: Self.enters, stop: stop) { file in found.update { $0.append(file) } }
        report.unreadable = errors.reduce(0, +)
        var leftOut: [String: Int] = [:]
        var bySize: [UInt64: [WalkedFile]] = [:]
        var links: [String: [String]] = [:], clones: [String: [String]] = [:]
        let cutoff = Int64(now.timeIntervalSince1970 - settle)
        for file in found.get {
            let name = (file.path as NSString).lastPathComponent
            if name.hasPrefix(".") || name.hasSuffix(".icloud") || file.length == 0 { continue }
            if file.links > 1 {
                links["\(file.dev)/\(file.fileID)", default: []].append(file.path)
            } else if file.cloneCount > 1 {
                clones["\(file.dev)/\(file.cloneID)", default: []].append(file.path)
            } else if file.modified > cutoff {
                leftOut["changed in the last hour", default: 0] += 1
            } else {
                bySize[file.length, default: []].append(file)
            }
        }
        for (paths, reason) in links.values.map({ ($0, "hard links: one file under two names. Removing one name frees nothing.") })
            + clones.values.map({ ($0, "APFS clones: they share their space on disk. Removing one frees nothing.") })
        {
            if paths.count > 1 {
                report.shared.append(SharedCopies(paths: paths.sorted(), reason: reason))
            } else {
                leftOut["share their space with a copy outside these folders", default: 0] += 1
            }
        }
        report.shared.sort { $0.id < $1.id }
        let candidates = bySize.values.filter { $0.count > 1 }.flatMap { $0 }
        // Never read a file whose bytes are not on this Mac: reading it would download it.
        var onDisk: [WalkedFile] = []
        for file in candidates {
            var st = stat()
            guard lstat(file.path, &st) == 0, st.st_mode & S_IFMT == S_IFREG else { continue }
            if st.st_flags & UInt32(SF_DATALESS) != 0 {
                leftOut["in iCloud, not on this Mac", default: 0] += 1
                continue
            }
            onDisk.append(file)
        }
        let partial = Self.hashes(onDisk, limit: 16 * 1024, stop: stop)
        var byPartial: [String: [WalkedFile]] = [:]
        for file in onDisk { if let h = partial[file.path] { byPartial["\(file.length)/\(h)", default: []].append(file) } }
        let second = byPartial.values.filter { $0.count > 1 }.flatMap { $0 }
        let full = Self.hashes(second.filter { $0.length > 16 * 1024 }, limit: nil, stop: stop)
        var byFull: [String: [WalkedFile]] = [:]
        for file in second {
            let h = file.length > 16 * 1024 ? full[file.path] : partial[file.path]
            if let h { byFull["\(file.length)/\(h)", default: []].append(file) }
        }
        report.groups = byFull.values.filter { $0.count > 1 }.map(group).sorted {
            $0.extra != $1.extra ? $0.extra > $1.extra : $0.keep < $1.keep
        }
        report.leftOut = leftOut
        report.stopped = stop()
        report.seconds = Date().timeIntervalSince(started)
        return report
    }

    /// The kept copy first, then the others oldest first.
    func group(_ files: [WalkedFile]) -> DuplicateGroup {
        let ranked = files.sorted { a, b in
            let ka = keepRank(a), kb = keepRank(b)
            return ka != kb ? ka.lexicographicallyPrecedes(kb) : a.path < b.path
        }
        let keeper = ranked[0]
        let keeperFolder = (keeper.path as NSString).deletingLastPathComponent
        let keeperName = (keeper.path as NSString).lastPathComponent
        let out = ranked.enumerated().map { i, f in
            let stays = i == 0 ? nil : stays(f.path)
            // Only "report 1.pdf" right beside "report.pdf", in Downloads: "Page 2.png" beside "Page 1.png" is not a copy.
            let ticked =
                i > 0 && stays == nil && Paths.isInside(keeper.path, home + "/Downloads") && !Self.hasCopySuffix(keeper.path)
                && (f.path as NSString).deletingLastPathComponent == keeperFolder && Self.hasCopySuffix(f.path)
                && Self.original(f.path) == keeperName
            return DuplicateFile(
                path: f.path, bytes: f.length, onDisk: f.onDisk, modified: f.modified, keep: i == 0, ticked: ticked, stays: stays)
        }
        return DuplicateGroup(keep: keeper.path, why: why(keeper, among: ranked), files: out)
    }

    /// Smaller stays: a name without a copy suffix, then a Finder tag, then the oldest, then Documents, Desktop, others, Downloads.
    private func keepRank(_ f: WalkedFile) -> [Int64] {
        [Self.hasCopySuffix(f.path) ? 1 : 0, Self.tagged(f.path) ? 0 : 1, f.modified, folderRank(f.path)]
    }

    private func folderRank(_ path: String) -> Int64 {
        if Paths.isInside(path, home + "/Documents") { return 0 }
        if Paths.isInside(path, home + "/Desktop") { return 1 }
        if Paths.isInside(path, home + "/Downloads") { return 3 }
        return 2
    }

    private func why(_ keeper: WalkedFile, among files: [WalkedFile]) -> String {
        let others = files.dropFirst()
        if !Self.hasCopySuffix(keeper.path), others.contains(where: { Self.hasCopySuffix($0.path) }) {
            return "its name has no copy number"
        }
        if Self.tagged(keeper.path), others.contains(where: { !Self.tagged($0.path) }) { return "it has a Finder tag" }
        if others.contains(where: { $0.modified > keeper.modified }) { return "it is the oldest copy" }
        return
            "it is in \(folderRank(keeper.path) == 0 ? "Documents" : folderRank(keeper.path) == 1 ? "Desktop" : "the folder you keep things in")"
    }

    /// Why a copy that could go stays anyway.
    func stays(_ path: String) -> String? {
        guard let folder = Self.neverMoved.first(where: { Paths.isInside(path, home + "/" + $0) }) else { return nil }
        return "LightMac never moves files out of \(folder). Show it in Finder to remove it yourself"
    }

    static func tagged(_ path: String) -> Bool {
        getxattr(path, "com.apple.metadata:_kMDItemUserTags", nil, 0, 0, XATTR_NOFOLLOW) > 0
    }

    /// Keeps only roots that are not inside another root, compared as the disk names them, case folded.
    static func outermost(_ roots: [String]) -> [String] {
        var out: [(path: String, key: String)] = []
        for r in roots.sorted(by: { $0.count < $1.count }) {
            let key = Paths.fold(Paths.real(r) ?? r)
            if !out.contains(where: { key == $0.key || key.hasPrefix($0.key + "/") }) { out.append((r, key)) }
        }
        return out.map(\.path)
    }

    // MARK: Hashing

    /// SHA-256 of each file's first `limit` bytes (all of it when nil), read on several threads. A file that cannot be
    /// read, changed type, or is not on this Mac gets no hash and so joins no group.
    static func hashes(_ files: [WalkedFile], limit: Int?, stop: @escaping @Sendable () -> Bool) -> [String: String] {
        let out = Locked<[String: String]>([:])
        DispatchQueue.concurrentPerform(iterations: files.count) { i in
            if stop() { return }
            if let h = hash(files[i].path, limit: limit, stop: stop) { out.update { $0[files[i].path] = h } }
        }
        return out.get
    }

    static func hash(_ path: String, limit: Int?, stop: @Sendable () -> Bool) -> String? {
        // A file whose bytes are in iCloud fails to read instead of being downloaded.
        // The thread is the walker's or GCD's: its old policy goes back when this file is done.
        let old = getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD)
        setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        defer { if old >= 0 { setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, old) } }
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_flags & UInt32(SF_DATALESS) == 0 else { return nil }
        _ = fcntl(fd, F_NOCACHE, 1)
        var hasher = SHA256()
        let chunk = 1 << 20
        let buf = UnsafeMutableRawPointer.allocate(byteCount: chunk, alignment: 16)
        defer { buf.deallocate() }
        var left = limit ?? Int.max
        while left > 0 {
            if stop() { return nil }
            let n = read(fd, buf, min(chunk, left))
            if n < 0 && errno == EINTR { continue }
            if n < 0 { return nil }
            if n == 0 { break }
            hasher.update(bufferPointer: UnsafeRawBufferPointer(start: buf, count: n))
            left -= n
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

extension DuplicateFinder {
    /// Read again right before a move: why `file` may no longer go as a copy of `keep`, or nil when it is as it was listed
    /// and the copy that stays is still there with the same bytes, read in full now.
    public static func recheck(_ file: DuplicateFile, keep: String) -> String? {
        var st = stat(), kept = stat()
        guard !file.keep, file.path != keep else { return "it is the copy that stays" }
        guard lstat(file.path, &st) == 0, st.st_mode & S_IFMT == S_IFREG else { return "no longer there" }
        guard Int64(st.st_mtimespec.tv_sec) == file.modified, UInt64(st.st_size) == file.bytes else { return "changed since it was listed" }
        if st.st_nlink > 1 { return "it has a second name now, so removing it frees nothing" }
        guard lstat(keep, &kept) == 0, kept.st_mode & S_IFMT == S_IFREG, UInt64(kept.st_size) == file.bytes,
            kept.st_ino != st.st_ino || kept.st_dev != st.st_dev
        else { return "the copy that stays is gone or changed, so this one stays too" }
        guard let mine = hash(file.path, limit: nil, stop: { false }), mine == hash(keep, limit: nil, stop: { false }) else {
            return "its bytes are no longer the same as the copy that stays"
        }
        return nil
    }
}
