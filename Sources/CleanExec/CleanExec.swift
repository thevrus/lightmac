// The only code in clmfm that moves user files. It moves items to the Trash, never deletes, acts only on
// what its own `plan` approved, checks every item again right before the move, and journals each step.
import CleanKit
import Darwin
import Foundation

public final class TrashRemover: Remover, ScanningRemover, @unchecked Sendable {
    enum FaultPoint: Sendable { case beforeMove, afterMove, afterRecord, afterRestore }

    let guardian: RemovalGuard
    let mover: TrashMover
    let journal: Journal

    /// The Trash folders this remover moves into (its mover's).
    public var trashFolders: [String] { mover.trashFolders }
    private let lock = NSLock()
    private let working = NSLock()
    /// What `plan` approved and what each item looked like then. `execute` moves nothing else.
    private var approved: [String: Snapshot] = [:]
    /// Tests stop a removal here as a crash would: the error leaves `execute` at once, the journal unfinished.
    var fault: (@Sendable (FaultPoint, Int) throws -> Void)?
    /// Where a test run shows: its `CLM_*` variables (`Paths.moveProblem`). Tests put their own here.
    var env = ProcessInfo.processInfo.environment
    /// Why an agent worktree must stay after all. Tests put their own here.
    var worktreeRefusal: @Sendable (Item) -> String? = { AgentWorktrees.refusal($0) }

    /// What a remover may reach outside the home folder. Both: what is inside this account's own temporary and cache
    /// folders (`Paths.perUserFolders`: `$TMPDIR` and clang's ModuleCache live there), never the two folders themselves.
    /// `clean`: besides them the Applications folder only (`SafetyPage.allowedOutsideHome`). `uninstall`: the
    /// uninstaller's removal roots, which also hold each Homebrew `Caskroom` (`UninstallEnvironment.removalRoots`), for
    /// the remover behind Uninstall and Undo: it puts back what Clean took, so it reaches all that Clean does.
    public enum Scope: Sendable {
        case clean
        case uninstall(roots: [String])
    }

    /// A test or smoke run: `CLM_HOME` is set. The one place that reads it for a remover.
    public static var sandboxed: Bool { !(ProcessInfo.processInfo.environment["CLM_HOME"] ?? "").isEmpty }

    /// The remover for this Mac, the one way the app and `clm` build one. When `sandboxed` (`CLM_HOME` set: tests,
    /// smoke runs) the Trash is a folder inside that home and nothing outside it is allowed, whatever the scope, so
    /// such a run never reaches the real home or the real Trash. Otherwise `mover` is the Trash.
    public convenience init(
        scope: Scope = .clean, sandboxed: Bool = TrashRemover.sandboxed, home: String = Paths.home, mover: any TrashMover = FinderTrash()
    ) {
        let allowed: [String]
        switch scope {
        case .clean: allowed = SafetyPage.allowedOutsideHome + Paths.perUserFolders
        case .uninstall(let roots): allowed = roots + Paths.perUserFolders
        }
        self.init(
            home: home, allowed: sandboxed ? [] : allowed, mover: sandboxed ? FolderTrash(folder: home + "/.Trash") : mover)
    }

    public convenience init(home: String, allowed: [String], mover: TrashMover) {
        self.init(guardian: RemovalGuard(home: home, allowed: allowed), mover: mover)
    }

    init(guardian: RemovalGuard, mover: TrashMover) {
        self.guardian = guardian
        self.mover = mover
        journal = Journal(dir: Paths.supportFolder(in: guardian.home) + "/journal")
    }

    // MARK: - Plan

    /// Approves what may go. Each call replaces the approvals of the one before: only the newest plan can run.
    public func plan(_ items: [Item], maxTier: Tier, picked: Set<String>) -> RemovalPlan {
        // Keyed by the name the disk gives the item, so two spellings of one folder are one item.
        var kept: [String: (item: Item, snap: Snapshot)] = [:]
        var refusedKeys = Set<String>()
        var refused: [Refusal] = []
        var order: [String] = []
        // What the scan's other items inside each folder add up to: the scan reports a folder without them.
        var nested: [String: UInt64] = [:]
        for item in items where item.path.hasPrefix("/") { for a in Self.ancestors(item.path) { nested[a, default: 0] += item.bytes } }
        for item in items {
            let key = item.path.hasPrefix("/") ? RemovalGuard.key(item.path) : item.path
            var why =
                RemovalGuard.tierRefusal(item, maxTier: maxTier, picked: picked) ?? guardian.refusal(item.path)
                ?? guardian.handPickRefusal(item)
            let snap = why == nil ? guardian.snapshot(item.path) : nil
            if why == nil {
                why = snap.map { RemovalGuard.changedSinceScan(item, now: $0.measure, nested: nested[item.path] ?? 0) } ?? "no longer there"
            }
            // Listed twice: one refusal keeps the item, whichever entry came first.
            if why == nil && refusedKeys.contains(key) { why = "listed twice, and one entry says it stays" }
            if let why {
                refused.append(Refusal(path: item.path, reason: why))
                refusedKeys.insert(key)
                if let twin = kept.removeValue(forKey: key) {
                    refused.append(Refusal(path: twin.item.path, reason: "listed twice, and one entry says it stays"))
                }
            } else if let snap, kept[key] == nil {
                kept[key] = (item, snap)
                order.append(key)
            }
        }
        // A folder that holds a refused item stays too, and an item inside another planned item goes with it.
        let nesting = PlanNesting.apply(
            kept: order.compactMap { k in kept[k].map { (key: k, item: $0.item) } },
            refused: refused.filter { $0.path.hasPrefix("/") }.map { (key: RemovalGuard.key($0.path), path: $0.path) }, tilde: tilde)
        refused += nesting.refused
        let going: [(item: Item, snap: Snapshot)] = nesting.going.compactMap { k in kept[k.key].map { (item: k.item, snap: $0.snap) } }
        lock.withLock { approved = Dictionary(going.map { ($0.item.path, $0.snap) }, uniquingKeysWith: { a, _ in a }) }
        return RemovalPlan(items: going.map(\.item), refused: refused)
    }

    /// Scans and plans in one step, the way a clean must: from every item the rules find, however small.
    /// A report filtered by size can hide a small item that must stay inside a folder that may go, and the
    /// folder would move whole. Callers that scan themselves must set `ScanOptions.minBytes = 0` and pass
    /// every item to `plan`; filter by size only for display.
    public func plan(scanning catalog: Catalog, options: ScanOptions = .init(), maxTier: Tier, picked: Set<String>) -> (
        report: Report, plan: RemovalPlan
    ) {
        var options = options
        options.minBytes = 0
        // The scanner saves its report beside the index. This one is unfiltered, so it gets an index of its
        // own and never replaces the report the app saved.
        if let url = options.index.url {
            options.index.url = url.deletingLastPathComponent().appendingPathComponent("clean-" + url.lastPathComponent)
        }
        let report = Scanner(catalog: catalog, options: options).scan()
        return (report, plan(report.items, maxTier: maxTier, picked: picked))
    }

    func tilde(_ path: String) -> String { Paths.isInside(path, guardian.home) ? "~" + path.dropFirst(guardian.home.count) : path }

    static func ancestors(_ path: String) -> [String] { PlanNesting.ancestors(path) }

    // MARK: - Execute

    /// A test run that got the real home must move nothing, whoever calls: the check `clm` makes, made here too.
    private func checkMayMove() throws {
        if let why = Paths.moveProblem(env: env, home: guardian.home) { throw ExecError(why) }
    }

    public func execute(_ plan: RemovalPlan) async throws -> RemovalRecord { try executeNow(plan) }

    public func execute(_ plan: RemovalPlan, progress: @escaping @Sendable (UInt64) -> Void) async throws -> RemovalRecord {
        try executeNow(plan, progress: progress)
    }

    /// Moves the plan's items to the Trash. An item this remover did not plan, or that fails any check now,
    /// is refused and stays. Throws only for a test run on the real home, before anything moves, or when the
    /// journal cannot be written; then nothing more moves.
    /// `progress` hears the bytes moved so far after each recorded move; it changes nothing.
    public func executeNow(_ plan: RemovalPlan, progress: (UInt64) -> Void = { _ in }) throws -> RemovalRecord {
        try checkMayMove()
        return try working.withLock { try journal.locked { try moveAll(plan, progress) } }
    }

    private func moveAll(_ plan: RemovalPlan, _ progress: (UInt64) -> Void) throws -> RemovalRecord {
        let id = Self.newID()
        let date = Date()
        var refused = plan.refused
        var moved: [MovedItem] = []
        var movedBytes: UInt64 = 0
        // Nothing to move leaves no record: history lists removals, not looks.
        if plan.items.isEmpty { return RemovalRecord(id: id, date: date, moved: [], refused: refused) }
        try journal.append(
            id, JournalLine(t: .begin, id: id, date: date.timeIntervalSince1970, planned: plan.items.map(\.path)), create: true)
        for r in plan.refused { try journal.append(id, JournalLine(t: .refused, path: r.path, reason: r.reason)) }
        func refuse(_ path: String, _ why: String) throws {
            refused.append(Refusal(path: path, reason: why))
            try journal.append(id, JournalLine(t: .refused, path: path, reason: why))
        }
        for item in plan.items {
            let path = item.path
            // One approval, one move: taking it out means a repeated path can never move twice.
            guard let snap = lock.withLock({ approved.removeValue(forKey: path) }) else {
                try refuse(path, "not approved by a plan")
                continue
            }
            if let why = guardian.placeRefusal(path) ?? guardian.handPickRefusal(item) {
                try refuse(path, why)
                continue
            }
            guard guardian.snapshot(path) == snap else {
                try refuse(path, lstatOf(path) == nil ? "no longer there" : "changed since it was planned")
                continue
            }
            // Git's index and HEAD are outside a worktree's folder, so the snapshot cannot see work added to them.
            if let why = worktreeRefusal(item) {
                try refuse(path, why)
                continue
            }
            // Last, with a new reading of what is open: measuring a large folder above takes a while.
            if let why = guardian.diskRefusal(path, fresh: true) {
                try refuse(path, why)
                continue
            }
            try journal.append(id, JournalLine(t: .intent, path: path, bytes: item.bytes, dev: snap.dev, ino: snap.ino))
            try fault?(.beforeMove, moved.count)
            let trashed: String
            do { trashed = try mover.trash(path) } catch {
                try refuse(path, "could not move to the Trash: \(error)")
                continue
            }
            try fault?(.afterMove, moved.count)
            // What landed must be the item that was planned. If it was swapped in the instant before the
            // move, it goes straight back (never over anything) and is refused.
            let st = lstatOf(trashed)
            let isPlanned = st.map { UInt64($0.st_ino) == snap.ino && $0.st_dev == snap.dev } ?? false
            // It could not go back (its place was taken, or the reason is told): it stays in the Trash, recorded so
            // undo can return it, and is reported, never passed off as a normal move.
            var leftInTrash: String?
            if !isPlanned {
                var notBack: ExecError?
                do { try moveWithoutReplacing(from: trashed, to: path) } catch let e as ExecError { notBack = e }
                guard let notBack else {
                    try refuse(path, "changed while it was being moved; put back")
                    continue
                }
                let why = notBack.code == EEXIST ? "" : " (could not put it back: \(notBack))"
                leftInTrash = "not the planned item; left in the Trash" + why
            }
            try journal.append(
                id,
                JournalLine(
                    t: .moved, path: path, trashed: trashed, bytes: item.bytes, dev: st?.st_dev ?? snap.dev,
                    ino: st.map { UInt64($0.st_ino) } ?? snap.ino))
            moved.append(MovedItem(original: path, trashed: trashed, bytes: item.bytes))
            movedBytes += item.bytes
            progress(movedBytes)
            if let leftInTrash { try refuse(path, leftInTrash) }
            try fault?(.afterRecord, moved.count)
        }
        try journal.append(id, JournalLine(t: .end))
        return RemovalRecord(id: id, date: date, moved: moved, refused: refused)
    }

    static func newID() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: Date()) + "-" + String(format: "%06x", UInt32.random(in: 0..<(1 << 24)))
    }

    // MARK: - Undo

    public func undo(_ recordID: String) async throws -> UndoResult { try undoNow(recordID) }

    /// Puts back what a removal moved, newest move first. Never overwrites: an occupied place, a missing or
    /// swapped Trash item is reported in `failed` and left alone. Works on a removal that was cut short.
    public func undoNow(_ recordID: String) throws -> UndoResult {
        try checkMayMove()
        return try working.withLock { try journal.locked { try putBackAll(recordID) } }
    }

    private func putBackAll(_ recordID: String) throws -> UndoResult {
        guard let state = journal.state(recordID) else {
            return UndoResult(restored: [], failed: [Refusal(path: recordID, reason: "no such removal")])
        }
        var restored: [String] = []
        var failed: [Refusal] = []
        var pending = state.pending
        for lost in state.unrecorded {
            // The process stopped between announcing a move and recording it. Either nothing moved, or
            // the item is in the Trash under a name we never learned: find it by device and inode.
            if let st = lstatOf(lost.original), UInt64(st.st_ino) == lost.ino, st.st_dev == lost.dev { continue }
            let search = findInTrash(lost)
            if let found = search.found {
                pending.append(JournalMove(original: lost.original, trashed: found, bytes: lost.bytes, dev: lost.dev, ino: lost.ino))
            } else {
                let unread = search.unreadable.map { " (the Trash could not be read: \($0))" } ?? ""
                failed.append(Refusal(path: lost.original, reason: "was being moved when clmfm stopped; look for it in the Trash" + unread))
            }
        }
        for m in pending.reversed() {
            // Already back where it was: an earlier undo moved it and stopped before the journal said so.
            if let st = lstatOf(m.original), UInt64(st.st_ino) == m.ino, st.st_dev == m.dev {
                restored.append(m.original)
                try journal.append(recordID, JournalLine(t: .restored, path: m.original))
                continue
            }
            if let why = putBackRefusal(m) {
                failed.append(Refusal(path: m.original, reason: why))
                continue
            }
            do {
                try moveWithoutReplacing(from: m.trashed, to: m.original)
            } catch let e as ExecError {
                let why = e.code == EEXIST ? "something else is there now" : "could not move back: \(e)"
                failed.append(Refusal(path: m.original, reason: why))
                continue
            }
            try fault?(.afterRestore, restored.count)
            restored.append(m.original)
            try journal.append(recordID, JournalLine(t: .restored, path: m.original))
        }
        if failed.isEmpty && !state.undone { try journal.append(recordID, JournalLine(t: .undone)) }
        return UndoResult(restored: restored, failed: failed)
    }

    private func putBackRefusal(_ m: JournalMove) -> String? {
        // Only an item sitting right in a Trash folder comes back: a journal line cannot name any other file.
        let folder = (m.trashed as NSString).deletingLastPathComponent
        let inTrash = mover.trashFolders.contains { t in
            m.trashed == t + "/" + (m.trashed as NSString).lastPathComponent && Paths.real(folder) == Paths.real(t)
        }
        guard inTrash, ![".", ".."].contains((m.trashed as NSString).lastPathComponent) else {
            return "the journal names a place that is not the Trash"
        }
        guard let st = lstatOf(m.trashed) else { return "no longer in the Trash" }
        guard UInt64(st.st_ino) == m.ino, st.st_dev == m.dev else { return "the Trash item with that name is not the one clmfm moved" }
        if lstatOf(m.original) != nil { return "something else is there now" }
        // The folder it was in may be gone too. Judge the place as the disk locates what is left of it, then
        // make the folder, then judge again, so a link placed on the way cannot send anything elsewhere.
        let parent = (m.original as NSString).deletingLastPathComponent
        if lstatOf(parent) == nil {
            guard guardian.placeRefusal(m.original, mustExist: false) == nil else { return "its old place is not one clmfm writes to" }
            do {
                try FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)
            } catch {
                return "its old folder is gone and cannot be made again (\(error.localizedDescription))"
            }
        }
        return guardian.placeRefusal(m.original).map { "its old place is not one clmfm writes to (\($0))" }
    }

    /// Where the lost item landed, or nil; `unreadable` says why a Trash folder could not be searched.
    private func findInTrash(_ lost: JournalMove) -> (found: String?, unreadable: String?) {
        var unreadable: String?
        for folder in mover.trashFolders {
            let names: [String]
            do { names = try FileManager.default.contentsOfDirectory(atPath: folder) } catch {
                unreadable = unreadable ?? error.localizedDescription
                continue
            }
            for name in names {
                let path = folder + "/" + name
                if let st = lstatOf(path), UInt64(st.st_ino) == lost.ino, st.st_dev == lost.dev { return (path, nil) }
            }
        }
        return (nil, unreadable)
    }

    /// Every record, newest first. Empty also when the journal folder could not be read: say "could not read"
    /// from `readHistory()` instead.
    public func history() -> [RemovalRecord] { readHistory() ?? [] }

    /// Every record, newest first; nil when the journal folder is there but could not be read.
    public func readHistory() -> [RemovalRecord]? {
        journal.ids()?.compactMap { journal.state($0)?.record }.sorted { $0.date > $1.date }
    }
}
