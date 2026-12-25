// FSEvents: the macOS file-change journal. Replaying it ("which folders changed since
// event N?") lets a rescan re-read only what changed, even across reboots.
import CoreServices
import Darwin
import Foundation

public struct JournalChanges: Sendable, Equatable {
    public var folders: Set<String> = []
    /// Folders the journal could not itemize: read everything below them again.
    public var rescan: [String] = []
    /// Events were dropped, ids wrapped or a watched root moved: nothing can be trusted.
    public var lost = false
    public var lostWhy: String?
    /// More changes than the caller's limit: a full walk is cheaper.
    public var overflow = false
    public init(
        folders: Set<String> = [], rescan: [String] = [], lost: Bool = false, lostWhy: String? = nil, overflow: Bool = false
    ) {
        self.folders = folders; self.rescan = rescan; self.lost = lost; self.lostWhy = lostWhy; self.overflow = overflow
    }
}

/// The change journal a rescan replays. Real: `FSEventsJournal`. Tests pass their own.
public protocol ChangeJournal: Sendable {
    func currentID() -> UInt64
    /// Identifies the journal of the volume holding `path`; a different value means the
    /// journal was reset and old event ids mean nothing.
    func identity(of path: String) -> String?
    /// Changes under `roots` after `since`, up to and including `until`, and maybe a few
    /// later ones (they are replayed again next time). Nil when the journal did not answer
    /// in time.
    /// With `mark`, also nil unless the replay got as far as the mark: everything written before
    /// `settle` is then in the answer.
    func changes(under roots: [String], since: UInt64, until: UInt64, after mark: JournalMark?, limit: Int) -> JournalChanges?
    /// Waits until writes made before the call are in the journal, so `currentID` covers them.
    /// It may write one marker file in `folder` (the index's own folder). Nil when the journal
    /// did not confirm in time: the newest writes may be missing, so nothing may be reused.
    func settle(in folder: String) -> JournalMark?
}

/// The newest write `settle` knows is in the journal.
public struct JournalMark: Sendable, Equatable {
    public var folder: String
    public var id: UInt64
    public init(folder: String, id: UInt64) { self.folder = folder; self.id = id }
}

public struct FSEventsJournal: ChangeJournal {
    /// How long a replay may take, history and the marker together. After this the scan walks
    /// instead of waiting and then walking.
    public var timeout: Double
    public init(timeout: Double = 1) { self.timeout = timeout }

    public func currentID() -> UInt64 { FSEventsGetCurrentEventId() }

    /// The marker file `settle` rewrites, beside the index. One fixed file, never deleted.
    public static let markerName = "journal-marker"
    public var settleTimeout = 1.0
    /// How long a replay whose history is done waits for the marker, and never past `timeout`
    /// from the start. Giving up costs a full walk.
    public var markTimeout = 3.0

    /// The journal gives a write its id a little after it happens: a scan right after a clean
    /// would replay up to an id that misses the clean. This rewrites one marker file in
    /// `folder` and waits for its event; the journal handles events in order, so every
    /// earlier write has an id by then.
    public func settle(in folder: String) -> JournalMark? {
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let real = Self.resolve(folder)
        final class Seen: @unchecked Sendable {
            let sem = DispatchSemaphore(value: 0)
            var marker = ""
            var id: UInt64 = 0
        }
        let seen = Seen()
        seen.marker = real + "/" + Self.markerName
        var ctx = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(seen).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, _, ids in
            let seen = Unmanaged<Seen>.fromOpaque(info!).takeUnretainedValue()
            let paths = paths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
            for i in 0..<count where String(cString: paths[i]) == seen.marker {
                seen.id = max(seen.id, ids[i])
                seen.sem.signal()
            }
        }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagFileEvents)
        guard
            let stream = FSEventStreamCreate(
                nil, callback, &ctx, [real] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0, flags)
        else { return nil }
        let queue = DispatchQueue(label: "clm.fsevents.settle")
        FSEventStreamSetDispatchQueue(stream, queue)
        defer { FSEventStreamRelease(stream) }
        var settled = false
        if FSEventStreamStart(stream) {
            // Never through a symlink: the marker is ours, what a link points to is not.
            let fd = open(seen.marker, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_NONBLOCK, 0o600)
            if fd >= 0 {
                _ = write(fd, "1", 1)
                close(fd)
                settled = seen.sem.wait(timeout: .now() + settleTimeout) == .success
            }
            FSEventStreamStop(stream)
        }
        FSEventStreamInvalidate(stream)
        return queue.sync { settled && seen.id > 0 ? JournalMark(folder: real, id: seen.id) : nil }
    }

    public func identity(of path: String) -> String? {
        var st = stat()
        guard lstat(path, &st) == 0, let uuid = FSEventsCopyUUIDForDevice(st.st_dev) else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    /// The stream watches a handful of folders holding the roots, not the roots themselves:
    /// FSEvents refuses a stream of thousands of paths (a real scan has ~6000 items), which
    /// made every rescan fall back to a full walk. Events are filtered back to the roots here.
    public func changes(
        under roots: [String], since: UInt64, until: UInt64, after mark: JournalMark? = nil, limit: Int
    ) -> JournalChanges? {
        if roots.isEmpty || since >= until { return JournalChanges() }
        let plan: WatchPlan
        // The index records the journal of the home folder's disk only (`identity`).
        switch Self.watchPlan(roots, homeDevice: Self.device(of: Paths.home)) {
        case .plan(let p): plan = p
        case .refused(let why): return JournalChanges(lost: true, lostWhy: why)
        }
        let box = Replay(roots: roots, aliases: plan.aliases, mark: mark, limit: limit)
        var ctx = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(box).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, ids in
            let box = Unmanaged<Replay>.fromOpaque(info!).takeUnretainedValue()
            let paths = paths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
            for i in 0..<count { box.add(String(cString: paths[i]), flags[i], ids[i]) }
        }
        let watched = IndexedMeasure.topLevel(plan.watched + (mark.map { [$0.folder] } ?? []))
        guard
            let stream = FSEventStreamCreate(
                nil, callback, &ctx, watched as CFArray, since, 0, FSEventStreamCreateFlags(kFSEventStreamCreateFlagNoDefer))
        else { return nil }
        let queue = DispatchQueue(label: "clm.fsevents.replay")
        FSEventStreamSetDispatchQueue(stream, queue)
        defer { FSEventStreamRelease(stream) }
        guard FSEventStreamStart(stream) else { FSEventStreamInvalidate(stream); return nil }
        let started = Date()
        var answered = box.done.wait(timeout: .now() + timeout) == .success
        // Writes made just before `until` can still be on their way to the stream: late, not
        // lost. Flushing delivers them before the replay ends, so a scan right after a clean
        // sees what the clean moved.
        // With a mark to wait for, ask without waiting: `FlushSync` has no time limit, and with a busy
        // disk it once held a scan for 12 minutes.
        if answered {
            if mark != nil { _ = FSEventStreamFlushAsync(stream) } else { FSEventStreamFlushSync(stream) }
        }
        // The marker shares `timeout` with history. A separate wait here used to run out, and the
        // scan then walked everything it had already waited for.
        if answered, mark != nil {
            let left = min(markTimeout, max(0, timeout - Date().timeIntervalSince(started)))
            answered = box.reachedMark.wait(timeout: .now() + left) == .success
        }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        // Drain the queue whatever the answer: a callback may still be using `box`.
        let result = queue.sync { answered ? box.result() : nil }
        guard var out = result else { return nil }
        // Another disk below a watched folder has its own journal, which is not replayed: read it again.
        out.rescan += plan.elsewhere
        out.folders.formUnion(plan.elsewhere)
        return out
    }

    /// What a replay watches, and how to map the real paths FSEvents reports back to the
    /// paths the items use.
    struct WatchPlan: Equatable {
        var watched: [String]
        var aliases: [Alias]
        /// Roots on another disk, mounted somewhere below a watched folder.
        var elsewhere: [String] = []
    }

    struct Alias: Equatable, Hashable {
        var real: String
        var given: String
    }

    /// A plan, or why the journal cannot answer for these roots: the scan then walks everything.
    enum Watch: Equatable {
        case plan(WatchPlan)
        case refused(String)

        var plan: WatchPlan? { if case .plan(let p) = self { p } else { nil } }
    }

    static let tooManyFolders = "the items span too many folders to watch"
    static let otherDisk = "a watched folder is on another disk"
    static let unfollowedLink = "a symlinked folder could not be followed"

    /// The folders holding the roots (`watchRoots`, at most `max`), plus the real place of
    /// every folder below them reached through a symlink, however many symlinks deep:
    /// FSEvents reports real paths, so a symlinked `~/.cache` changes outside the folder that
    /// holds it. Refused, never guessed, when
    /// - that is more than `maxWatched` paths in all,
    /// - a watched place is not on `homeDevice` (another disk has its own journal, or none,
    ///   and the index only knows the home disk's), or
    /// - a root's real path would not be watched and mapped back to the root.
    static func watchPlan(_ roots: [String], max: Int = 32, maxWatched: Int = 64, homeDevice: dev_t? = nil) -> Watch {
        guard let covering = watchRoots(roots, max: max) else { return .refused(tooManyFolders) }
        var aliases = Set<Alias>()
        var realOf: [String: String] = [:]
        for w in covering {
            let real = resolve(w)
            realOf[w] = real
            if real != w { aliases.insert(Alias(real: real, given: w)) }
        }
        let sortedCovering = covering.sorted { $0.count > $1.count }
        var rootReal: [(root: String, real: String)] = []
        for r in roots {
            guard let w = sortedCovering.first(where: { r == $0 || r.hasPrefix($0 + "/") }) else { return .refused(unfollowedLink) }
            let real = r == w ? realOf[w]! : resolve(r)
            rootReal.append((r, real))
            if real == realOf[w]! + r.dropFirst(w.count) { continue }
            // Every folder between `w` and `r` whose real place is not below the one before it.
            var p = w, base = realOf[w]!, from = w
            for part in r.dropFirst(w.count + 1).split(separator: "/") {
                p += "/" + part
                let here = resolve(p)
                if here != base + p.dropFirst(from.count) {
                    aliases.insert(Alias(real: here, given: p))
                    base = here
                    from = p
                }
            }
        }
        let places = IndexedMeasure.topLevel(covering.map { realOf[$0]! } + aliases.map(\.real))
        // FSEvents resolves the covering folders itself; the linked places are added as real paths.
        let watched = IndexedMeasure.topLevel(covering + aliases.filter { !covering.contains($0.given) }.map(\.real))
        if watched.count > maxWatched { return .refused(tooManyFolders) }
        if let homeDevice, places.contains(where: { device(of: $0) != homeDevice }) { return .refused(otherDisk) }
        // The most specific real path first.
        let ordered = aliases.sorted { ($0.real.count, $0.given) > ($1.real.count, $1.given) }
        // Check, do not trust: each root's real path is watched and maps back to the root.
        for (root, real) in rootReal {
            guard places.contains(where: { real == $0 || real.hasPrefix($0 == "/" ? "/" : $0 + "/") }),
                givenPaths(real, aliases: ordered).contains(root)
            else { return .refused(unfollowedLink) }
        }
        let elsewhere = homeDevice.map { home in rootReal.filter { device(of: $0.real) != home }.map(\.root) } ?? []
        return .plan(WatchPlan(watched: watched, aliases: ordered, elsewhere: elsewhere))
    }

    /// Every path the items may know a reported real path by: the path itself, and its place
    /// under each alias. One real folder can be reached two ways (`~/.cache` pointing into
    /// `~/Library/Caches`): both are changed.
    static func givenPaths(_ real: String, aliases: [Alias]) -> [String] {
        var out = [real]
        for a in aliases where real == a.real || real.hasPrefix(a.real == "/" ? "/" : a.real + "/") {
            let g = a.given + real.dropFirst(a.real.count)
            if !out.contains(g) { out.append(g) }
        }
        return out
    }

    /// The device holding `path`, or its deepest existing folder.
    static func device(of path: String) -> dev_t? {
        var st = stat()
        var p = path
        while stat(p, &st) != 0 {
            guard let up = parentFolder(p) else { return nil }
            p = up
        }
        return st.st_dev
    }

    /// The real path; for a missing path, its deepest existing folder's real path plus the rest.
    static func resolve(_ path: String) -> String {
        if let p = realpath(path, nil) {
            defer { free(p) }
            return String(cString: p)
        }
        guard let up = parentFolder(path) else { return path }
        let base = resolve(up)
        return (base == "/" ? "" : base) + "/" + ((path as NSString).lastPathComponent)
    }

    /// At most `max` folders that hold every root: the roots cut to the most leading path
    /// components that still leave few enough. Never `/` alone. Nil when even the first
    /// components alone are more than `max`.
    static func watchRoots(_ roots: [String], max: Int = 32) -> [String]? {
        let top = IndexedMeasure.topLevel(roots)
        if top.count <= max { return top }
        // Cutting top-level paths to `depth` components keeps them top-level: no sort needed.
        let parts = top.map { $0.split(separator: "/") }
        func cut(_ depth: Int) -> [String] {
            Array(Set(parts.map { $0.count <= depth ? "/" + $0.joined(separator: "/") : "/" + $0.prefix(depth).joined(separator: "/") }))
        }
        var best = cut(1)
        if best.count > max { return nil }
        for depth in stride(from: 2, through: parts.map(\.count).max() ?? 1, by: 1) {
            let next = cut(depth)
            if next.count > max { break }
            best = next
        }
        return best.sorted()
    }

    /// Why a replay cannot be trusted, from one event's flags; nil when it can.
    static func lostReason(flags: FSEventStreamEventFlags) -> String? {
        if flags & FSEventStreamEventFlags(kFSEventStreamEventFlagEventIdsWrapped) != 0 { return "event ids wrapped" }
        if flags & FSEventStreamEventFlags(kFSEventStreamEventFlagKernelDropped) != 0 { return "the kernel dropped events" }
        if flags & FSEventStreamEventFlags(kFSEventStreamEventFlagUserDropped) != 0 { return "the journal dropped events" }
        return nil
    }
}

/// Collects one replay. Only touched on the stream's queue.
private final class Replay: @unchecked Sendable {
    let done = DispatchSemaphore(value: 0)
    /// Signalled once the marker's event (or a reason to stop) arrived.
    let reachedMark = DispatchSemaphore(value: 0)
    private let mark: JournalMark?
    var changes = JournalChanges()
    private var finished = false
    private var historyDone = false
    private let limit: Int
    /// The journal reports real paths (/private/var/...); items use the given ones (/var/...).
    private let aliases: [FSEventsJournal.Alias]

    /// The roots, and every folder above one: only events there matter.
    private let roots: Set<String>
    private let above: Set<String>

    init(roots: [String], aliases: [FSEventsJournal.Alias], mark: JournalMark?, limit: Int) {
        self.mark = mark
        self.limit = limit
        self.roots = Set(roots)
        var above = Set<String>()
        for r in roots {
            var p = r
            while let up = parentFolder(p), above.insert(up).inserted { p = up }
        }
        self.above = above
        self.aliases = aliases
    }

    /// The changes, once history is done (and late events flushed) or the replay gave up.
    func result() -> JournalChanges { changes }

    func add(_ raw: String, _ flags: FSEventStreamEventFlags, _ id: FSEventStreamEventId) {
        if finished { return }
        if flags & FSEventStreamEventFlags(kFSEventStreamEventFlagHistoryDone) != 0 {
            // Keep listening: late events still arrive until the stream is flushed.
            historyDone = true
            done.signal()
            return
        }
        // Events after `until` are kept too: a write made just before the scan can get its
        // id late. The next replay starts at `until` again, so nothing is counted twice wrong.
        if let why = FSEventsJournal.lostReason(flags: flags) {
            changes.lost = true
            changes.lostWhy = why
            return finish()
        }
        let real = raw.count > 1 && raw.hasSuffix("/") ? String(raw.dropLast()) : raw
        // Under load the journal folds events into one for a folder above ("read everything below").
        let below = flags & FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs) != 0
        if let mark, id >= mark.id, real == mark.folder || (below && mark.folder.hasPrefix(real == "/" ? "/" : real + "/")) {
            reachedMark.signal()
        }
        for path in FSEventsJournal.givenPaths(real, aliases: aliases) where relevant(path) {
            if below { changes.rescan.append(path) }
            changes.folders.insert(path)
        }
        if changes.folders.count > limit { changes.overflow = true; finish() }
    }

    /// Inside a root (its contents changed), or above one (it may have been created, moved
    /// or deleted, and a "rescan below" there covers roots).
    private func relevant(_ path: String) -> Bool {
        if above.contains(path) { return true }
        var p = path
        while true {
            if roots.contains(p) { return true }
            guard let up = parentFolder(p) else { return false }
            p = up
        }
    }

    private func finish() {
        finished = true
        if !historyDone { done.signal() }
        reachedMark.signal()
    }
}
