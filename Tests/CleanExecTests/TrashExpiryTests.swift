// The only code that deletes for good. Fixture homes and a folder standing in for the Trash, never the real ones.
import Darwin
import Foundation
import Testing

@testable import CleanExec
@testable import CleanKit

private let week: TimeInterval = 7 * 86_400

private struct Moved {
    let f = Fixture()
    let remover: TrashRemover
    let record: RemovalRecord

    init(_ rels: [String] = ["Library/Caches/a/x"]) throws {
        for r in rels { f.file(r) }
        // Written a while before the removal, as a cache is.
        for case let rel as String in FileManager.default.enumerator(atPath: f.home)! { Self.date(f.home + "/" + rel, -3600) }
        let remover = f.remover()
        self.remover = remover
        let tops = Set(rels.map { ($0 as NSString).deletingLastPathComponent }).sorted()
        record = try remover.executeNow(remover.plan(tops.map { [f] in f.item($0) }, maxTier: .idle, picked: []))
        try #require(record.moved.count == tops.count)
    }

    static func date(_ path: String, _ offset: Int) {
        let t = timeval(tv_sec: time(nil) + offset, tv_usec: 0)
        var times = [t, t]
        lutimes(path, &times)
    }
    var later: Date { Date().addingTimeInterval(week + 3600) }
    var trashed: String { record.moved[0].trashed }
    var inTrash: [String] { ((try? f.fm.contentsOfDirectory(atPath: f.trash)) ?? []).sorted() }
}

@Test func aWeekOldMoveIsDeletedAndNothingElseInTheTrash() throws {
    let m = try Moved(["Library/Caches/a/x", "Library/Caches/b/y"])
    m.f.file("Trash/mine.txt", outside: true)
    #expect(try m.remover.expireMoved(of: [m.record.id]) == ExpiredMoves(), "not a week old yet")
    #expect(m.inTrash == ["a", "b", "mine.txt"])
    let done = try m.remover.expireMoved(of: [m.record.id], now: m.later)
    #expect(done.items == 2 && done.kept.isEmpty && done.bytes == m.record.bytes, "\(done)")
    #expect(m.inTrash == ["mine.txt"])
    // Undo then says so, and touches nothing.
    let undo = try m.remover.undoNow(m.record.id)
    #expect(undo.restored.isEmpty && undo.failed.count == 2)
    #expect(try m.remover.expireMoved(of: [m.record.id], now: m.later) == ExpiredMoves())
}

@Test func onlyANamedRemovalThatRanToItsEndExpires() throws {
    let m = try Moved()
    #expect(try m.remover.expireMoved(of: [], now: m.later) == ExpiredMoves())
    let file = try #require(m.remover.journal.file(m.record.id))
    let whole = try String(contentsOfFile: file, encoding: .utf8)
    try whole.replacingOccurrences(of: "{\"t\":\"end\"}\n", with: "").write(toFile: file, atomically: false, encoding: .utf8)
    #expect(m.remover.journal.state(m.record.id)?.complete == false)
    #expect(try m.remover.expireMoved(of: [m.record.id], now: m.later) == ExpiredMoves())
    #expect(m.inTrash == ["a"])
}

/// A scan right as the week ends: the items landed a moment after the removal began, and still go.
@Test func aMoveExpiresTheMomentItsWeekIsOver() throws {
    let m = try Moved()
    let end = try #require(m.remover.journal.state(m.record.id)).date.addingTimeInterval(week)
    #expect(try m.remover.expireMoved(of: [m.record.id], now: end.addingTimeInterval(-1)) == ExpiredMoves())
    #expect(try m.remover.expireMoved(of: [m.record.id], now: end).items == 1)
}

/// Undo put one back and could not put back the other: that one was wanted too, so it stays in the Trash.
@Test func whatAnUndoCouldNotPutBackStays() throws {
    let m = try Moved(["Library/Caches/a/x", "Library/Caches/b/y"])
    m.f.file("Library/Caches/a/new")
    let undo = try m.remover.undoNow(m.record.id)
    #expect(undo.restored.count == 1 && undo.failed.count == 1)
    #expect(try m.remover.expireMoved(of: [m.record.id], now: m.later) == ExpiredMoves())
    #expect(m.inTrash == ["a"])
}

@Test func anUndoneMoveAndOneTheUserPutBackStay() throws {
    let m = try Moved()
    _ = try m.remover.undoNow(m.record.id)
    #expect(try m.remover.expireMoved(of: [m.record.id], now: m.later) == ExpiredMoves())
    #expect(m.f.fm.fileExists(atPath: m.f.home + "/Library/Caches/a/x"))

    // Put back in Finder, then thrown away again days later under the same name: the same file, but the user's now.
    let n = try Moved()
    try moveWithoutReplacing(from: n.trashed, to: n.f.home + "/back")
    try moveWithoutReplacing(from: n.f.home + "/back", to: n.trashed)
    let move = try #require(n.remover.journal.state(n.record.id)?.pending.first)
    let longAgo = Date().addingTimeInterval(-3 * 86_400)
    #expect(TrashRemover.expiryRefusal(move, moved: longAgo, mounts: []) == "it was moved to the Trash again later")
}

@Test func whatChangedInTheTrashOrWasSwappedStays() throws {
    let m = try Moved()
    try Data("new".utf8).write(to: URL(fileURLWithPath: m.trashed + "/added"))
    Moved.date(m.trashed + "/added", 30)
    let done = try m.remover.expireMoved(of: [m.record.id], now: m.later)
    #expect(done.items == 0 && done.kept.map(\.reason) == ["something in it changed after it was moved"])
    #expect(m.f.fm.fileExists(atPath: m.trashed + "/added"))

    let n = try Moved()
    try n.f.fm.moveItem(atPath: n.trashed, toPath: n.f.root + "/elsewhere")
    n.f.file("Trash/a/precious", outside: true)
    #expect(try n.remover.expireMoved(of: [n.record.id], now: n.later).items == 0)
    #expect(n.f.fm.fileExists(atPath: n.f.trash + "/a/precious"))
}

@Test func aJournalLineThatNamesAnotherPlaceDeletesNothing() throws {
    let m = try Moved()
    let victim = m.f.file("Documents/thesis.txt")
    let st = try #require(lstatOf(victim))
    let old = JournalMove(original: "/x", trashed: victim, bytes: 1, dev: st.st_dev, ino: UInt64(st.st_ino))
    try m.remover.journal.append("forged", JournalLine(t: .begin, id: "forged", date: Date().timeIntervalSince1970), create: true)
    for path in [victim, m.f.trash + "/../home/Documents/thesis.txt", m.f.trash + "/..", m.f.trash] {
        try m.remover.journal.append(
            "forged", JournalLine(t: .moved, path: old.original + path, trashed: path, bytes: 1, dev: old.dev, ino: old.ino))
    }
    try m.remover.journal.append("forged", JournalLine(t: .end))
    _ = try m.remover.expireMoved(of: [m.record.id, "forged"], now: m.later)
    #expect(m.f.fm.fileExists(atPath: victim))
}

@Test func anItemRefusedAfterItLandedIsLeftForTheUser() throws {
    let m = try Moved()
    try m.remover.journal.append(
        m.record.id, JournalLine(t: .refused, path: m.record.moved[0].original, reason: "not the planned item; left in the Trash"))
    #expect(try m.remover.expireMoved(of: [m.record.id], now: m.later) == ExpiredMoves())
    #expect(m.inTrash == ["a"])
}

@Test func aDeleteCutShortIsFinishedNextTimeAndNeverUndoneByHalves() throws {
    let m = try Moved(["Library/Caches/a/x", "Library/Caches/a/y"])
    let batch = try m.remover.setAsideExpired(of: [m.record.id], now: m.later)
    #expect(batch.ready.count == 1)
    // The process stops half way through the delete.
    try m.f.fm.removeItem(atPath: batch.ready[0].at + "/x")
    #expect(try m.remover.undoNow(m.record.id).restored.isEmpty)
    #expect(!m.f.fm.fileExists(atPath: m.f.home + "/Library/Caches/a"))
    // Finished even when nothing may expire any more: the setting may be off by now.
    #expect(try m.remover.expireMoved(of: [], now: m.later).items == 1)
    #expect(m.inTrash.isEmpty)
}

@Test func aDiskMountedInsideAndAnUnreadableFolderKeepTheItem() throws {
    let m = try Moved()
    let move = try #require(m.remover.journal.state(m.record.id)?.pending.first)
    let inside = Paths.resolved(m.trashed) + "/disk"
    #expect(TrashRemover.expiryRefusal(move, moved: m.record.date, mounts: [inside]) == "a disk is mounted inside it")
    #expect(TrashRemover.expiryRefusal(move, moved: m.record.date, mounts: nil) == "could not list the mounted disks")
    #expect(TrashRemover.expiryRefusal(move, moved: m.record.date, mounts: ["/", "/Volumes/a"]) == nil)
    #expect(TrashRemover.mountPoints()?.contains("/") == true)
    chmod(m.trashed, 0)
    defer { chmod(m.trashed, 0o755) }
    #expect(try m.remover.expireMoved(of: [m.record.id], now: m.later).items == 0)
}
