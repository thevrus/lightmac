// The one place that deletes for good: what Clean moved to the Trash, a week later (docs/v1.md, decided
// 2026-12-09). It works from the journal alone and never looks for things to delete: an item goes only while it is
// provably still the very item a removal moved, lying where and since when that removal put it. Any doubt keeps it.
import CleanKit
import Darwin
import Foundation

/// What a look at the week-old moves did.
public struct ExpiredMoves: Sendable, Equatable {
    public var items = 0
    /// As the removals recorded them.
    public var bytes: UInt64 = 0
    /// Old enough, but kept, with why.
    public var kept: [Refusal] = []
    public init() {}
}

/// Items checked and renamed inside the Trash, ready to be deleted.
public struct ExpiryBatch: Sendable {
    var ready: [(move: JournalMove, at: String)] = []
    public var kept: [Refusal] = []
}

extension TrashRemover {
    /// How far the time an item landed in the Trash may be from its removal. Later than that, the user put it back and
    /// threw it away again: it is theirs.
    static let landing: TimeInterval = 6 * 3600

    /// Deletes what the removals `ids` moved more than `days` ago and that still lies untouched in the Trash. `ids` are the
    /// removals whose own page said they would go: every other screen promises that nothing is deleted.
    /// In two steps. Under the journal's lock each item is checked and renamed, so an undo from then on finds nothing
    /// instead of half a folder. The slow deleting comes after the lock, and one that stopped is finished next time.
    public func expireMoved(after days: Int = TrashPolicy.recentDays, of ids: Set<String>, now: Date = Date()) throws -> ExpiredMoves {
        try deleteAside(setAsideExpired(after: days, of: ids, now: now))
    }

    /// The first step, quick but for reading the items: a caller keeps other removals out meanwhile.
    public func setAsideExpired(after days: Int = TrashPolicy.recentDays, of ids: Set<String>, now: Date = Date()) throws -> ExpiryBatch {
        if let why = Paths.moveProblem(env: env, home: guardian.home) { throw ExecError(why) }
        var out = ExpiryBatch()
        guard days > 0 else { return out }
        let line = now.addingTimeInterval(-Double(days) * 86_400)
        try journal.locked {
            let mounts = Self.mountPoints()
            for id in (journal.ids() ?? []).sorted() {
                guard let state = journal.state(id), state.id == id else { continue }
                // A removal cut short may not have said yet that an item was not the planned one.
                // One item put back means Undo was asked for all of it: what could not go back is wanted, so it stays.
                let expires = ids.contains(id) && state.complete && !state.undone && state.restored.isEmpty && state.date <= line
                // Moved and refused: not the planned item, left in the Trash for the user to look at.
                let doubtful = Set(state.refused.map(\.path))
                for m in state.pending where !doubtful.contains(m.original) {
                    guard let folder = trashFolder(of: m.trashed) else { continue }
                    let aside = folder + "/" + Self.asideName(id, m)
                    if Self.isSame(aside, m) {
                        // Checked by an earlier run that stopped before it was done.
                        out.ready.append((m, aside))
                        continue
                    }
                    guard expires else { continue }
                    // Gone from there: put back, or the Trash was emptied.
                    guard Self.isSame(m.trashed, m) else { continue }
                    if let why = Self.expiryRefusal(m, moved: state.date, mounts: mounts) {
                        out.kept.append(Refusal(path: m.trashed, reason: why))
                        continue
                    }
                    do {
                        try moveWithoutReplacing(from: m.trashed, to: aside)
                    } catch {
                        out.kept.append(Refusal(path: m.trashed, reason: "could not be moved aside: \(error)"))
                        continue
                    }
                    // Swapped in the instant before the rename: it goes back.
                    guard Self.isSame(aside, m) else {
                        try? moveWithoutReplacing(from: aside, to: m.trashed)
                        out.kept.append(Refusal(path: m.trashed, reason: "changed while it was being checked"))
                        continue
                    }
                    out.ready.append((m, aside))
                }
            }
        }
        return out
    }

    /// The slow step. Needs no lock: nothing else knows the items' new names.
    public func deleteAside(_ batch: ExpiryBatch) throws -> ExpiredMoves {
        if let why = Paths.moveProblem(env: env, home: guardian.home) { throw ExecError(why) }
        var out = ExpiredMoves()
        out.kept = batch.kept
        for (m, aside) in batch.ready {
            // A disk may have been mounted inside since the check.
            if let why = Self.mountInside(aside, Self.mountPoints()) {
                out.kept.append(Refusal(path: aside, reason: why))
                continue
            }
            guard Self.isSame(aside, m) else { continue }
            do {
                try FileManager.default.removeItem(atPath: aside)
                out.items += 1
                out.bytes += m.bytes
            } catch {
                out.kept.append(Refusal(path: aside, reason: "could not be deleted: \(error.localizedDescription)"))
            }
        }
        return out
    }

    /// Why an old item stays, or nil. Everything here says it is no longer simply what LightMac threw away.
    static func expiryRefusal(_ m: JournalMove, moved: Date, mounts: [String]?) -> String? {
        guard let landed = landedInFolder(m.trashed) else { return "the Trash does not say when it landed there" }
        guard abs(landed.timeIntervalSince(moved)) <= landing else { return "it was moved to the Trash again later" }
        if let why = mountInside(m.trashed, mounts) { return why }
        let now = Walker.measure(m.trashed)
        if now.errors > 0 { return "could not read all of it" }
        if now.newest > Int64(moved.timeIntervalSince1970) + 1 { return "something in it changed after it was moved" }
        return nil
    }

    /// The name an item has between the check and its deletion. Only the item the journal names can answer to it.
    static func asideName(_ id: String, _ m: JournalMove) -> String { ".lightmac-expired-\(id)-\(m.ino)" }

    private static func isSame(_ path: String, _ m: JournalMove) -> Bool {
        guard m.ino != 0, let st = lstatOf(path) else { return false }
        return UInt64(st.st_ino) == m.ino && st.st_dev == m.dev
    }

    /// The Trash folder `path` lies right in, or nil: a journal line can name no other place.
    private func trashFolder(of path: String) -> String? {
        let name = (path as NSString).lastPathComponent, folder = (path as NSString).deletingLastPathComponent
        guard !["", ".", "..", "/"].contains(name) else { return nil }
        return mover.trashFolders.first { path == $0 + "/" + name && Paths.real(folder) == Paths.real($0) }
    }

    private static func landedInFolder(_ path: String) -> Date? {
        (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.addedToDirectoryDateKey]))?.addedToDirectoryDate
    }

    private static func mountInside(_ path: String, _ mounts: [String]?) -> String? {
        guard let mounts else { return "could not list the mounted disks" }
        let real = Paths.resolved(path)
        return mounts.contains { $0 == real || $0.hasPrefix(real + "/") } ? "a disk is mounted inside it" : nil
    }

    /// Where every disk is mounted; nil when the system does not say.
    static func mountPoints() -> [String]? {
        let count = getfsstat(nil, 0, MNT_NOWAIT)
        guard count > 0 else { return nil }
        // Room for disks mounted between the two calls.
        let room = Int(count) + 16
        let list = UnsafeMutablePointer<statfs>.allocate(capacity: room)
        defer { list.deallocate() }
        let got = Int(getfsstat(list, Int32(room * MemoryLayout<statfs>.stride), MNT_NOWAIT))
        guard got > 0, got < room else { return nil }
        return (0..<got).map { i in
            withUnsafeBytes(of: list[i].f_mntonname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        }
    }
}
