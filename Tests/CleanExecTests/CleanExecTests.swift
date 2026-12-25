import Darwin
import Foundation
import Testing

@testable import CleanExec
@testable import CleanKit

/// A fake home and a fake Trash in the system temp folder. Nothing here reaches the real home or the real Trash.
final class Fixture: @unchecked Sendable {
    let root: String
    let home: String
    let trash: String
    let fm = FileManager.default

    init() {
        root = NSTemporaryDirectory() + "clm-exec-" + UUID().uuidString
        home = root + "/home"
        trash = root + "/Trash"
        try! fm.createDirectory(atPath: home + "/Library/Caches", withIntermediateDirectories: true)
    }
    deinit { try? fm.removeItem(atPath: root) }

    func remover(
        mover: TrashMover? = nil, uid: uid_t = getuid(), allowed: [String] = [],
        openFiles: @escaping @Sendable (Bool) -> OpenFiles? = { _ in OpenFiles(held: []) }
    ) -> TrashRemover {
        let guardian = RemovalGuard(home: home, allowed: allowed, uid: uid, openFiles: openFiles)
        return TrashRemover(guardian: guardian, mover: mover ?? FolderTrash(folder: trash))
    }

    /// Creates a file (and its folders) under the fake home, or under the fixture root when `outside`.
    @discardableResult func file(_ rel: String, _ text: String = "data", outside: Bool = false) -> String {
        let path = (outside ? root : home) + "/" + rel
        try! fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try! Data(text.utf8).write(to: URL(fileURLWithPath: path))
        return path
    }

    func item(_ rel: String, _ tier: Tier = .junk) -> Item {
        let path = rel.hasPrefix("/") || rel.hasPrefix("~") || rel.contains("://") ? rel : home + "/" + rel
        // Only the fixture is ever measured: a test must not walk the real disk.
        return Item(
            path: path, rule: "test", name: rel, group: "", bucket: "test", cost: .none, tier: tier, reasons: [], rebuild: nil,
            measure: path.hasPrefix(root + "/") ? Walker.measure(path) : Measure())
    }

    /// Every entry under the fake home with its type, inode and contents, leaving out clmfm's own journal.
    func listing() -> [String] {
        (fm.subpaths(atPath: home) ?? []).sorted().filter { !$0.hasPrefix("Library/Application Support") }.map { rel in
            let st = lstatOf(home + "/" + rel)!
            var body = ""
            if st.st_mode & S_IFMT == S_IFREG { body = fm.contents(atPath: home + "/" + rel)!.base64EncodedString() }
            if st.st_mode & S_IFMT == S_IFLNK { body = try! fm.destinationOfSymbolicLink(atPath: home + "/" + rel) }
            return "\(rel)|\(st.st_mode)|\(st.st_ino)|\(body)"
        }
    }

    func reason(_ plan: RemovalPlan, _ rel: String) -> String? {
        plan.refused.first { $0.path == rel || $0.path == home + "/" + rel }?.reason
    }
}

struct Crash: Error {}

struct FailingTrash: TrashMover {
    var inner: FolderTrash
    var failing: String
    var trashFolders: [String] { inner.trashFolders }
    func trash(_ path: String) throws -> String {
        if path.hasSuffix(failing) { throw ExecError("disk says no") }
        return try inner.trash(path)
    }
}

final class CountingEmptier: TrashEmptier, @unchecked Sendable {
    var calls = 0
    func emptyTrash() throws { calls += 1 }
}

@Test func protectedPlacesAreRefusedEvenWhenPicked() {
    let f = Fixture()
    for rel in [
        ".npm/x", "Documents/a/b", "Desktop/x", ".ssh/id", ".gnupg/k", "Library/Keychains/login", "Library/Mobile Documents/c/d",
        "Pictures/Photos Library.photoslibrary/db", "Music/Music/x", "Library/Caches/Foo.photoslibrary/x",
        "Library/Application Support/x/y",
        "Library/Application Support/clmfm/journal/x",
    ] { f.file(rel) }
    let outside = f.file("elsewhere/x", outside: true)
    let expected: [(String, String)] = [
        (f.home, "outside your home"), (".npm", "top-level"), ("Library", "top-level"), ("Documents/a", "never cleaned"),
        ("DOCUMENTS/a/b", "never cleaned"), ("Desktop/x", "never cleaned"), (".ssh/id", "never cleaned"), (".gnupg/k", "never cleaned"),
        ("Library/Keychains/login", "never cleaned"), ("Library/Mobile Documents/c", "never cleaned"),
        ("Pictures/Photos Library.photoslibrary/db", "library"), ("Music/Music/x", "never cleaned"),
        ("Library/Caches/Foo.photoslibrary/x", "library"), ("Library/Caches", "holds ~/Library/Caches"),
        ("Library/Application Support", "holds"), ("Library/Application Support/clmfm/journal/x", "never cleaned"),
        (outside, "outside your home"), ("/System/Library/CoreServices", "part of macOS"), ("/usr/bin/true", "part of macOS"),
        ("/Applications", "system folder"), ("/", "not a plain full path"), ("docker://image/abc", "not a file on disk"),
        ("brew://cleanup", "not a file on disk"), ("~/Library/Caches/x", "not a file on disk"),
        (f.home + "/Library/Caches/../../Documents/a", "not a plain full path"), (f.home + "/Library/Caches/", "not a plain full path"),
        ("Library/Caches/missing/x", "its folder is gone"), ("Library/Application Support/x/gone", "no longer there"),
    ]
    let items = expected.map { f.item($0.0, .junk) }
    let plan = f.remover().plan(items, maxTier: .warm, picked: Set(items.map(\.path)))
    #expect(plan.items.isEmpty)
    for (rel, why) in expected {
        let got = f.reason(plan, rel) ?? "not refused"
        #expect(got.contains(why), "\(rel): \(got)")
    }
    // What may go: a folder a rule names, two levels down.
    let ok = f.remover().plan([f.item("Library/Application Support/x/y")], maxTier: .junk, picked: [])
    #expect(ok.items.count == 1 && ok.refused.isEmpty)
}

@Test func symlinksThatLeaveTheTreeAreRefused() throws {
    let f = Fixture()
    let secret = f.file("elsewhere/data/secret", outside: true)
    f.file("Library/Caches/real/x")
    // The item itself is a link, and a folder on the way is a link out of the home.
    try f.fm.createSymbolicLink(atPath: f.home + "/Library/Caches/link", withDestinationPath: f.root + "/elsewhere")
    try f.fm.createSymbolicLink(atPath: f.home + "/Library/Caches/inlink", withDestinationPath: f.home + "/Library/Caches/real")
    let r = f.remover()
    let items = [f.item("Library/Caches/link"), f.item("Library/Caches/link/data"), f.item("Library/Caches/inlink")]
    let plan = r.plan(items, maxTier: .junk, picked: Set(items.map(\.path)))
    #expect(plan.items.isEmpty)
    #expect(f.reason(plan, "Library/Caches/link") == "a symbolic link")
    #expect(f.reason(plan, "Library/Caches/link/data") == "outside your home folder")
    #expect(f.reason(plan, "Library/Caches/inlink") == "a symbolic link")
    // A plan written by hand does not get past the executor either.
    let record = try r.executeNow(RemovalPlan(items: items, refused: []))
    #expect(record.moved.isEmpty && record.refused.count == 3)
    #expect(f.fm.fileExists(atPath: secret))
}

/// Which tiers go for each `maxTier` and pick, plus the record and undo that follow, for every Remover.
/// The fake must behave exactly as the real one; TrashRemover only ever touches the fixture tree.
struct TierCase: Sendable, CustomTestStringConvertible {
    let max: Tier
    let picked: [Tier]
    let expected: [Tier]
    var testDescription: String { "max \(max.rawValue), picked \(picked.map(\.rawValue)) -> \(expected.map(\.rawValue))" }
}

enum RemoverKind: String, CaseIterable, Sendable { case fake, trash }

let tierCases = [
    TierCase(max: .junk, picked: [], expected: [.junk]),
    TierCase(max: .idle, picked: [], expected: [.junk, .cold, .idle]),
    // Nothing above idle goes on its own, whatever the plan asks for.
    TierCase(max: .warm, picked: [], expected: [.junk, .cold, .idle]),
    TierCase(max: .protected, picked: [], expected: [.junk, .cold, .idle]),
    TierCase(max: .junk, picked: [.warm, .hot, .review], expected: [.junk, .warm, .hot, .review]),
    TierCase(max: .protected, picked: [.protected], expected: [.junk, .cold, .idle]),
]

@Test(arguments: RemoverKind.allCases, tierCases)
func removerTierContract(kind: RemoverKind, tc: TierCase) async throws {
    let f = Fixture()
    for t in Tier.allCases { f.file("Library/Caches/\(t.rawValue)/x") }
    let items = Tier.allCases.map { f.item("Library/Caches/\($0.rawValue)", $0) }
    let remover: any Remover = kind == .fake ? FakeRemover() : f.remover()
    let picked = Set(tc.picked.map { f.home + "/Library/Caches/\($0.rawValue)" })
    let plan = remover.plan(items, maxTier: tc.max, picked: picked)
    #expect(plan.items.map(\.tier) == tc.expected)
    // Everything else is refused, and nothing is both.
    let refused = Set(plan.refused.map(\.path))
    #expect(refused == Set(items.map(\.path)).subtracting(plan.items.map(\.path)))
    // Record and undo: what moved is what comes back, and the history says so.
    let rec = try await remover.execute(plan)
    #expect(rec.moved.count == tc.expected.count)
    #expect(rec.bytes > 0)
    let undo = try await remover.undo(rec.id)
    #expect(undo.restored.count == rec.moved.count && undo.failed.isEmpty)
    #expect(remover.history().first?.undone == true)
    if kind == .trash {
        // The fixture tree is whole again; the real home was never involved.
        for t in Tier.allCases { #expect(f.fm.fileExists(atPath: f.home + "/Library/Caches/\(t.rawValue)/x")) }
    }
}

@Test func tierRefusalReasons() {
    let f = Fixture()
    for t in Tier.allCases { f.file("Library/Caches/\(t.rawValue)/x") }
    let items = Tier.allCases.map { f.item("Library/Caches/\($0.rawValue)", $0) }
    let plan = f.remover().plan(items, maxTier: .junk, picked: [])
    #expect(f.reason(plan, "Library/Caches/review")?.contains("only removed when you pick it") == true)
    #expect(f.reason(plan, "Library/Caches/cold") == "cold: not in this plan")
}

@Test func changedSincePlanningIsRefused() throws {
    let f = Fixture()
    let paths = ["grown", "touched", "swapped", "same"].map { f.file("Library/Caches/\($0)/x") }
    let items = ["grown", "touched", "swapped", "same"].map { f.item("Library/Caches/\($0)") }
    let r = f.remover()
    let plan = r.plan(items, maxTier: .junk, picked: [])
    #expect(plan.items.count == 4)
    f.file("Library/Caches/grown/new")
    var later = [timeval(tv_sec: time(nil) + 100, tv_usec: 0), timeval(tv_sec: time(nil) + 100, tv_usec: 0)]
    #expect(utimes(paths[1], &later) == 0)
    try f.fm.moveItem(atPath: f.home + "/Library/Caches/swapped", toPath: f.home + "/Library/Caches/old")
    f.file("Library/Caches/swapped/x")
    let record = try r.executeNow(plan)
    #expect(record.moved.map(\.original) == [f.home + "/Library/Caches/same"])
    #expect(record.refused.map(\.reason) == Array(repeating: "changed since it was planned", count: 3))
    #expect(f.fm.fileExists(atPath: paths[0]) && f.fm.fileExists(atPath: paths[2]))
    // Changed between the scan and the plan: something inside is newer than the scan saw.
    #expect(f.reason(r.plan(items, maxTier: .junk, picked: []), "Library/Caches/touched") == "changed since the scan")
}

@Test func openFilesAndOtherOwnersAreRefused() throws {
    let f = Fixture()
    let path = f.file("Library/Caches/app/db")
    let items = [f.item("Library/Caches/app")]
    // The real reading of open files: this process holds the file.
    let handle = try #require(FileHandle(forReadingAtPath: path))
    let live = RemovalGuard(home: f.home, allowed: [])
    let held = TrashRemover(guardian: live, mover: FolderTrash(folder: f.trash)).plan(items, maxTier: .junk, picked: [])
    #expect(f.reason(held, "Library/Caches/app")?.hasPrefix("in use by ") == true)
    try handle.close()
    let free = TrashRemover(guardian: RemovalGuard(home: f.home, allowed: []), mover: FolderTrash(folder: f.trash))
    #expect(free.plan(items, maxTier: .junk, picked: []).items.count == 1)
    // A program running from inside the item holds it too.
    let running = OpenFiles(held: [(Paths.fold(Paths.real(f.home)! + "/Library/Caches/app/bin/tool"), "tool")])
    let ran = f.remover(openFiles: { _ in running }).plan(items, maxTier: .junk, picked: [])
    #expect(f.reason(ran, "Library/Caches/app") == "in use by tool")
    // When what is open cannot be read, nothing moves.
    let blind = f.remover(openFiles: { _ in nil }).plan(items, maxTier: .junk, picked: [])
    #expect(f.reason(blind, "Library/Caches/app") == "could not check which files are open")
    let other = f.remover(uid: getuid() + 1).plan(items, maxTier: .junk, picked: [])
    #expect(f.reason(other, "Library/Caches/app") == Refusal.notYours)
    // A shell whose working folder is inside the item holds it (a real child process, read for real).
    let shell = Process()
    shell.executableURL = URL(fileURLWithPath: "/bin/sleep")
    shell.arguments = ["30"]
    shell.currentDirectoryURL = URL(fileURLWithPath: f.home + "/Library/Caches/app")
    try shell.run()
    defer { shell.terminate() }
    let cwd = TrashRemover(guardian: RemovalGuard(home: f.home, allowed: []), mover: FolderTrash(folder: f.trash))
    #expect(f.reason(cwd.plan(items, maxTier: .junk, picked: []), "Library/Caches/app") == "in use by sleep")
    // A locked file stays.
    let locked = f.file("Library/Caches/locked")
    #expect(chflags(locked, UInt32(UF_IMMUTABLE)) == 0)
    defer { chflags(locked, 0) }
    let lockedPlan = f.remover().plan([f.item("Library/Caches/locked")], maxTier: .junk, picked: [])
    #expect(f.reason(lockedPlan, "Library/Caches/locked") == "locked or protected by macOS")
}

@Test func executeMovesOnlyWhatThisRemoverPlanned() throws {
    let f = Fixture()
    f.file("Library/Caches/a/x")
    f.file("Library/Caches/b/x")
    let r = f.remover()
    let items = [f.item("Library/Caches/a"), f.item("Library/Caches/b", .review)]
    // A plan made by hand, or by another remover, moves nothing.
    #expect(try r.executeNow(RemovalPlan(items: items, refused: [])).moved.isEmpty)
    let foreign = f.remover().plan(items, maxTier: .junk, picked: [])
    #expect(try r.executeNow(foreign).refused.contains { $0.reason == "not approved by a plan" })
    // Adding a refused item to an approved plan does not move it, and a repeated path moves once.
    var plan = r.plan(items, maxTier: .junk, picked: [])
    plan.items += [items[1], items[0]]
    let record = try r.executeNow(plan)
    #expect(record.moved.map(\.original) == [f.home + "/Library/Caches/a"])
    #expect(f.fm.fileExists(atPath: f.home + "/Library/Caches/b/x"))
    // An approval is spent once used.
    #expect(try r.executeNow(plan).moved.isEmpty)
}

@Test func nestedItems() throws {
    let f = Fixture()
    f.file("Library/Caches/outer/keep/x")
    f.file("Library/Caches/outer/junk/x")
    f.file("Library/Caches/whole/inner/x", String(repeating: "x", count: 9000))
    let r = f.remover()
    let listed = [
        f.item("Library/Caches/outer"), f.item("Library/Caches/outer/keep", .review), f.item("Library/Caches/outer/junk"),
        f.item("Library/Caches/whole"), f.item("Library/Caches/whole/inner"),
    ]
    var items = listed
    // As the scanner reports a folder: without its inner items.
    items[0].measure.bytes -= items[1].bytes + items[2].bytes
    items[3].measure.bytes -= items[4].bytes
    let plan = r.plan(items, maxTier: .junk, picked: [])
    // The folder holding a kept item stays; its junk sibling goes; a folder and its inner item are one move.
    #expect(plan.items.map(\.name) == ["Library/Caches/outer/junk", "Library/Caches/whole"])
    #expect(f.reason(plan, "Library/Caches/outer") == "holds ~/Library/Caches/outer/keep, which stays")
    #expect(plan.bytes == listed[2].bytes + listed[3].bytes)
    #expect(try r.executeNow(plan).moved.count == 2)
    #expect(f.fm.fileExists(atPath: f.home + "/Library/Caches/outer/keep/x"))
}

@Test func cleanThenUndoLeavesTheTreeIdentical() throws {
    let f = Fixture()
    f.file("Library/Caches/app/a/b/deep.bin", String(repeating: "z", count: 50_000))
    f.file("Library/Caches/app/top")
    f.file(".npm/_cacache/blob", "blob")
    f.file(".npm/_logs/debug.log", "log")
    f.file("Library/Caches/single.file", "one file")
    f.file("Documents/thesis.txt", "kept")
    try f.fm.createSymbolicLink(atPath: f.home + "/Library/Caches/app/a/link", withDestinationPath: "../top")
    let before = f.listing()
    let r = f.remover()
    let names = ["Library/Caches/app", ".npm/_cacache", ".npm/_logs", "Library/Caches/single.file", "Documents/thesis.txt"]
    let items = names.map { f.item($0) }
    let record = try r.executeNow(r.plan(items, maxTier: .junk, picked: []))
    #expect(record.moved.count == 4 && record.refused.map(\.path) == [f.home + "/Documents/thesis.txt"])
    #expect(record.moved.allSatisfy { !f.fm.fileExists(atPath: $0.original) && $0.trashed.hasPrefix(f.trash + "/") })
    #expect(f.listing() != before)
    #expect(r.trashUsage() == TrashUsage(fromClmfm: record.bytes, total: Walker.measure(f.trash).bytes))
    // A new remover, as after a restart, reads the journal and puts everything back.
    let again = f.remover()
    #expect(again.history().map(\.id) == [record.id] && again.history()[0].undone == false)
    let undo = try again.undoNow(record.id)
    #expect(undo.failed.isEmpty && Set(undo.restored) == Set(record.moved.map(\.original)))
    #expect(f.listing() == before)
    #expect(again.history()[0].undone && again.trashUsage().fromClmfm == 0)
    #expect(try again.undoNow(record.id).restored.isEmpty)
}

@Test func crashAfterSomeMovesCanBeUndone() throws {
    for point in [TrashRemover.FaultPoint.afterRecord, .afterMove, .beforeMove] {
        let f = Fixture()
        let names = ["a", "b", "c", "d"]
        for n in names { f.file("Library/Caches/\(n)/x", n) }
        let before = f.listing()
        let r = f.remover()
        // Stop like a killed process: after two recorded moves, or in the middle of the third.
        r.fault = { at, moved in if at == point && moved == 2 { throw Crash() } }
        let plan = r.plan(names.map { f.item("Library/Caches/\($0)") }, maxTier: .junk, picked: [])
        #expect(throws: Crash.self) { try r.executeNow(plan) }
        let gone = names.filter { !f.fm.fileExists(atPath: f.home + "/Library/Caches/\($0)") }
        #expect(gone == (point == .afterMove ? ["a", "b", "c"] : ["a", "b"]))
        let later = f.remover()
        let record = try #require(later.history().first)
        #expect(record.moved.count == 2 && !record.undone)
        let undo = try later.undoNow(record.id)
        #expect(undo.failed.isEmpty && undo.restored.count == gone.count, "\(point): \(undo)")
        #expect(f.listing() == before)
    }
}

@Test func undoNeverOverwritesAndReportsWhatItCouldNot() throws {
    let f = Fixture()
    let names = ["occupied", "emptied", "swapped", "fine", "folder/gone"]
    for n in names { f.file("Library/Caches/\(n)/x", n) }
    let r = f.remover()
    let record = try r.executeNow(r.plan(names.map { f.item("Library/Caches/\($0)") }, maxTier: .junk, picked: []))
    #expect(record.moved.count == 5)
    func trashed(_ n: String) -> String { record.moved.first { $0.original.hasSuffix("/" + n) }!.trashed }
    let mine = f.file("Library/Caches/occupied", "mine now")
    try f.fm.removeItem(atPath: trashed("emptied"))
    try f.fm.removeItem(atPath: trashed("swapped"))
    try f.fm.createDirectory(atPath: trashed("swapped"), withIntermediateDirectories: true)
    try f.fm.removeItem(atPath: f.home + "/Library/Caches/folder")
    let undo = try r.undoNow(record.id)
    #expect(Set(undo.restored) == [f.home + "/Library/Caches/fine", f.home + "/Library/Caches/folder/gone"])
    #expect(f.reason(RemovalPlan(items: [], refused: undo.failed), "Library/Caches/occupied") == "something else is there now")
    #expect(f.reason(RemovalPlan(items: [], refused: undo.failed), "Library/Caches/emptied") == "no longer in the Trash")
    #expect(f.reason(RemovalPlan(items: [], refused: undo.failed), "Library/Caches/swapped")?.contains("not the one clmfm moved") == true)
    #expect(f.fm.contents(atPath: mine) == Data("mine now".utf8))
    #expect(f.fm.fileExists(atPath: trashed("occupied") + "/x") && !r.history()[0].undone)
    #expect(try r.undoNow("../../etc/passwd").failed.map(\.reason) == ["no such removal"])
}

@Test func aFailedTrashMoveIsRefusedAndTheRestContinues() throws {
    let f = Fixture()
    for n in ["a", "stuck", "c"] { f.file("Library/Caches/\(n)/x") }
    let r = f.remover(mover: FailingTrash(inner: FolderTrash(folder: f.trash), failing: "/stuck"))
    let record = try r.executeNow(r.plan(["a", "stuck", "c"].map { f.item("Library/Caches/\($0)") }, maxTier: .junk, picked: []))
    #expect(record.moved.count == 2)
    #expect(record.refused.map(\.reason) == ["could not move to the Trash: disk says no"])
    #expect(f.fm.fileExists(atPath: f.home + "/Library/Caches/stuck/x"))
    // Two items with one name do not collide in the Trash.
    f.file("Library/Caches/a/x")
    #expect(try r.executeNow(r.plan([f.item("Library/Caches/a")], maxTier: .junk, picked: [])).moved[0].trashed == f.trash + "/a 2")
}

@Test func journalSurvivesATornLine() throws {
    let f = Fixture()
    f.file("Library/Caches/a/x")
    let r = f.remover()
    let record = try r.executeNow(r.plan([f.item("Library/Caches/a")], maxTier: .junk, picked: []))
    let file = try #require(r.journal.file(record.id))
    #expect(try f.fm.attributesOfItem(atPath: file)[.posixPermissions] as? Int == 0o600)
    let handle = try #require(FileHandle(forWritingAtPath: file))
    try handle.seekToEnd()
    try handle.write(contentsOf: Data("{\"t\":\"mov".utf8))
    try handle.close()
    #expect(try r.undoNow(record.id).restored == [f.home + "/Library/Caches/a"])
    #expect(r.history()[0].undone)
}

@Test func theTrashIsEmptiedOnlyWhenAskedAndConfirmed() throws {
    let f = Fixture()
    let r = f.remover()
    let emptier = CountingEmptier()
    #expect(try r.emptyTrash(TrashPolicy(), confirmed: true, with: emptier) != nil)
    #expect(try r.emptyTrash(TrashPolicy(emptyWhenCleaning: true), confirmed: false, with: emptier) != nil)
    #expect(try r.emptyTrash(TrashPolicy(emptyWhenCleaning: true, olderThanDays: 30), confirmed: true, with: emptier) != nil)
    #expect(emptier.calls == 0)
    #expect(try r.emptyTrash(TrashPolicy(emptyWhenCleaning: true), confirmed: true, with: emptier) == nil)
    #expect(emptier.calls == 1)
    // Only the injected emptier is ever used here: no test may reach Finder and empty the real Trash.
}

/// Opt-in: the real Trash, on one temp file that is put straight back. Run with `CLM_REAL_TRASH=1`.
/// A manual check, off in `swift test` and the gates: it proves Finder's Trash still works on this Mac.
@Test(.enabled(if: ProcessInfo.processInfo.environment["CLM_REAL_TRASH"] == "1"))
func realTrashRoundTrip() throws {
    let f = Fixture()
    let path = f.file("probe.txt", "probe", outside: true)
    let landed = try FinderTrash().trash(path)
    #expect(!f.fm.fileExists(atPath: path) && f.fm.fileExists(atPath: landed))
    try moveWithoutReplacing(from: landed, to: path)
    #expect(f.fm.contents(atPath: path) == Data("probe".utf8))
}

@Test func otherSpellingsOfOneFolderAreOneItem() throws {
    let f = Fixture()
    f.file("Library/Keychains/login.keychain")
    f.file("Library/Caches/outer/keep/x")
    f.file("Library/Caches/twice/x")
    let r = f.remover()
    // This disk opens "Keychains" under other names (case, and U+017F for "s"): the guard judges the name the disk gives.
    for odd in ["Library/KEYCHAINS/login.keychain", "Library/Keychain\u{17F}/login.keychain", "Library/Keychain\u{17F}"] {
        guard lstatOf(f.home + "/" + odd) != nil else { continue }  // a case-sensitive disk has no such alias
        let plan = r.plan([f.item(odd)], maxTier: .junk, picked: [f.home + "/" + odd])
        #expect(plan.items.isEmpty && f.reason(plan, odd)?.contains("never cleaned") == true, "\(odd): \(plan.refused)")
    }
    // A kept item named in another case still keeps the folder around it.
    let nested = r.plan([f.item("Library/Caches/outer"), f.item("Library/Caches/OUTER/keep", .review)], maxTier: .junk, picked: [])
    #expect(nested.items.isEmpty)
    // Listed twice with different verdicts: the refusal wins, in either order.
    for tiers in [[Tier.junk, .review], [.review, .junk]] {
        let twice = r.plan(tiers.map { f.item("Library/Caches/twice", $0) }, maxTier: .junk, picked: [])
        #expect(twice.items.isEmpty && twice.refused.count == 2)
    }
}

/// Safety rule: only the newest plan may run. An older plan the user no longer sees moves nothing.
@Test func safetyAnOlderPlanMovesNothingOnceANewerOneExists() throws {
    let f = Fixture()
    f.file("Library/Caches/outer/keep/x")
    let r = f.remover()
    let first = r.plan([f.item("Library/Caches/outer")], maxTier: .junk, picked: [])
    #expect(first.items.count == 1)
    _ = r.plan([f.item("Library/Caches/outer/keep", .review)], maxTier: .junk, picked: [])
    #expect(try r.executeNow(first).moved.isEmpty)
    #expect(f.fm.fileExists(atPath: f.home + "/Library/Caches/outer/keep/x"))
}

@Test func undoIgnoresJournalLinesThatNameOtherFiles() throws {
    let f = Fixture()
    f.file("Library/Caches/a/x")
    let thesis = f.file("Documents/thesis.txt", "years of work")
    let r = f.remover()
    let record = try r.executeNow(r.plan([f.item("Library/Caches/a")], maxTier: .junk, picked: []))
    let st = try #require(lstatOf(thesis))
    // Forged lines: a "trashed" path that climbs out of the Trash, and one that never was in it.
    for (i, from) in [f.trash + "/../home/Documents/thesis.txt", thesis].enumerated() {
        try r.journal.append(
            record.id,
            JournalLine(
                t: .moved, path: f.home + "/Library/Caches/stolen\(i)", trashed: from, bytes: 1, dev: st.st_dev, ino: UInt64(st.st_ino)))
    }
    let undo = try r.undoNow(record.id)
    #expect(undo.restored == [f.home + "/Library/Caches/a"])
    #expect(undo.failed.map(\.reason) == Array(repeating: "the journal names a place that is not the Trash", count: 2))
    #expect(f.fm.contents(atPath: thesis) == Data("years of work".utf8))
    // Undo makes no folder through a link that leads out of the home.
    f.file("Library/Caches/dir/sub/b/x")
    let second = try r.executeNow(r.plan([f.item("Library/Caches/dir/sub/b")], maxTier: .junk, picked: []))
    try f.fm.removeItem(atPath: f.home + "/Library/Caches/dir")
    try f.fm.createDirectory(atPath: f.root + "/elsewhere", withIntermediateDirectories: true)
    try f.fm.createSymbolicLink(atPath: f.home + "/Library/Caches/dir", withDestinationPath: f.root + "/elsewhere")
    #expect(try r.undoNow(second.id).restored.isEmpty)
    #expect(try f.fm.contentsOfDirectory(atPath: f.root + "/elsewhere").isEmpty)
}

@Test func browserProfilesStayAndOnlyTheirCachesGo() {
    let f = Fixture()
    let support = "Library/Application Support/"
    var roots = ["Google/Chrome", "Chromium", "BraveSoftware/Brave-Browser", "Microsoft Edge", "Arc/User Data", "Vivaldi"]
    roots.append("com.operasoftware.Opera")
    var kept: [String] = []
    var caches: [String] = []
    for root in roots.map({ support + $0 }) {
        for rel in ["Default/Login Data", "Default/Bookmarks", "Default/Extensions/abc/x", "Local State"] { f.file(root + "/" + rel) }
        kept += ["Default", "Default/Login Data", "Default/Extensions", "Local State"].map { root + "/" + $0 }
        let cacheFolders = ["Default/Cache", "Default/Code Cache", "Default/GPUCache", "Default/Service Worker/CacheStorage"]
        for rel in cacheFolders + ["ShaderCache", "GrShaderCache"] {
            f.file(root + "/" + rel + "/data")
            caches.append(root + "/" + rel)
        }
        kept.append(root + "/Default/Service Worker")
    }
    f.file(support + "Firefox/Profiles/abc.default/places.sqlite")
    kept += ["Firefox/Profiles/abc.default", "Firefox/Profiles/abc.default/places.sqlite", "Firefox/Profiles"].map { support + $0 }
    f.file("Library/Safari/History.db")
    kept.append("Library/Safari/History.db")
    f.file("Library/Caches/Firefox/Profiles/abc.default/cache2/entries/x")
    caches.append("Library/Caches/Firefox/Profiles/abc.default/cache2")
    let items = (kept + caches).map { f.item($0, .review) }
    let plan = f.remover().plan(items, maxTier: .junk, picked: Set(items.map(\.path)))
    #expect(Set(plan.items.map(\.name)) == Set(caches))
    for k in kept { #expect(f.reason(plan, k) != nil, "\(k) would move") }
    #expect(f.reason(plan, support + "Google/Chrome/Default/Login Data")?.contains("browser") == true)
    // More browsers, and a "cache" name anywhere but its known place: all stay.
    let inSupport = [
        "Microsoft Edge Beta/Default/History", "com.operasoftware.OperaGX/Default/History", "Google/Chrome for Testing/Default/History",
        "zen/Profiles/x/places.sqlite", "Orion/Defaults/history", "Google/Chrome/Default/Extensions/abcd/cache/data",
        "Google/Chrome/Default/Extensions/abcd/1.0/Cache", "Google/Chrome/Default/Service Worker/ScriptCache/x",
        "Google/Chrome/Default/IndexedDB/site/CacheStorage/x", "BraveSoftware/Other/Cache/x", "Firefox/Profiles/x/cache/y",
    ]
    let more = inSupport.map { support + $0 } + ["Library/Containers/com.apple.Safari/Data/Library/Cookies/x"]
    for rel in more { f.file(rel) }
    f.file(support + "Microsoft Edge Dev/Profile 1/Code Cache/js/x")
    let odd = (more + [support + "Microsoft Edge Dev/Profile 1/Code Cache/js"]).map { f.item($0, .review) }
    let second = f.remover().plan(odd, maxTier: .junk, picked: Set(odd.map(\.path)))
    #expect(second.items.map(\.name) == [support + "Microsoft Edge Dev/Profile 1/Code Cache/js"])
    #expect(second.refused.allSatisfy { $0.reason.contains("browser") }, "\(second.refused)")
}

@Test func chromiumOnDeviceModelMayGoButItsSiblingsStay() {
    let f = Fixture()
    let support = "Library/Application Support/"
    let roots = ["BraveSoftware/Brave-Browser", "Arc/User Data", "com.operasoftware.Opera"]
    var models: [String] = []
    var kept: [String] = []
    for root in roots.map({ support + $0 }) {
        f.file(root + "/OptGuideOnDeviceModel/weights.bin")
        f.file(root + "/Local State")
        f.file(root + "/Default/Bookmarks")
        models.append(root + "/OptGuideOnDeviceModel")
        kept += [root + "/Default", root + "/Local State", root + "/Default/OptGuideOnDeviceModel"]
    }
    // Google Chrome's model stays: its own rule (not the imported one) owns it, and the
    // provider skips Chrome, so write age alone must never one-click it here.
    let chrome = support + "Google/Chrome"
    f.file(chrome + "/OptGuideOnDeviceModel/weights.bin")
    f.file(chrome + "/Local State")
    f.file(chrome + "/Default/Bookmarks")
    kept += [chrome + "/OptGuideOnDeviceModel", chrome + "/Default", chrome + "/Local State", chrome + "/Default/OptGuideOnDeviceModel"]
    f.file(support + "BraveSoftware/Brave-Browser/Default/OptGuideOnDeviceModel/weights.bin")
    f.file(support + "BraveSoftware/Other/OptGuideOnDeviceModel/weights.bin")
    kept.append(support + "BraveSoftware/Other/OptGuideOnDeviceModel")
    let items = (models + kept).map { f.item($0, .review) }
    let plan = f.remover().plan(items, maxTier: .junk, picked: Set(items.map(\.path)))
    #expect(Set(plan.items.map(\.name)) == Set(models), "\(plan.refused)")
    for k in kept { #expect(f.reason(plan, k) != nil, "\(k) would move") }
}

@Test func aCleanPlansFromEveryItemHoweverSmall() throws {
    let f = Fixture()
    f.file("Library/Caches/app/blob", String(repeating: "b", count: 3_000_000))
    f.file("Library/Caches/app/session/state", "in use right now")
    // A junk folder, and inside it a small folder that is hot (rebuild cost, written this minute).
    let rules = """
        [[rule]]
        id = "app.cache"
        name = "App cache"
        bucket = "caches"
        kind = "path"
        cost = "none"
        paths = ["\(f.home)/Library/Caches/app"]

        [[rule]]
        id = "app.session"
        name = "App session"
        bucket = "caches"
        kind = "path"
        cost = "rebuild"
        paths = ["\(f.home)/Library/Caches/app/session"]
        """
    f.file("rules/test.toml", rules, outside: true)
    let catalog = Catalog.load(from: URL(fileURLWithPath: f.root + "/rules"))
    #expect(catalog.problems.isEmpty && catalog.rules.count == 2)
    // The app's saved index and report must come through a clean's unfiltered scan untouched.
    let saved = f.file("index/index.json", "the app's report", outside: true)
    var options = ScanOptions()
    options.index = IndexSettings(url: URL(fileURLWithPath: saved), journal: FSEventsJournal(timeout: 2))
    options.ignore = IgnoreList()
    options.home = f.home
    let (report, plan) = f.remover().plan(scanning: catalog, options: options, maxTier: .idle, picked: [])
    #expect(f.fm.contents(atPath: saved) == Data("the app's report".utf8))
    #expect(f.fm.fileExists(atPath: f.root + "/index/clean-index.json"))
    #expect(report.items.count == 2)
    #expect(plan.items.isEmpty, "the junk folder would move with the hot one inside: \(plan.items.map(\.path))")
    #expect(f.reason(plan, "Library/Caches/app") == "holds ~/Library/Caches/app/session, which stays")
}

@Test func whatLandedInTheTrashMustBeWhatWasPlanned() throws {
    let f = Fixture()
    f.file("Library/Caches/a/x", "planned")
    let r = f.remover()
    let path = f.home + "/Library/Caches/a"
    // Swapped after the last check and before the move: the Trash gets something else.
    r.fault = { at, _ in
        guard at == .beforeMove else { return }
        try FileManager.default.moveItem(atPath: path, toPath: path + "-aside")
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        try Data("precious".utf8).write(to: URL(fileURLWithPath: path + "/new"))
    }
    let record = try r.executeNow(r.plan([f.item("Library/Caches/a")], maxTier: .junk, picked: []))
    #expect(record.moved.isEmpty)
    #expect(record.refused.map(\.reason) == ["changed while it was being moved; put back"])
    #expect(f.fm.contents(atPath: path + "/new") == Data("precious".utf8))
    #expect(((try? f.fm.contentsOfDirectory(atPath: f.trash)) ?? []).isEmpty)

    // The same swap, and its place is taken before it can go back: it stays in the Trash, said plainly.
    f.file("Library/Caches/b/x", "planned")
    let b = f.home + "/Library/Caches/b"
    r.fault = { at, _ in
        if at == .beforeMove {
            try FileManager.default.moveItem(atPath: b, toPath: b + "-aside")
            try FileManager.default.createDirectory(atPath: b, withIntermediateDirectories: true)
        }
        if at == .afterMove { try Data("squatter".utf8).write(to: URL(fileURLWithPath: b)) }
    }
    let stuck = try r.executeNow(r.plan([f.item("Library/Caches/b")], maxTier: .junk, picked: []))
    #expect(stuck.refused.map(\.reason) == ["not the planned item; left in the Trash"])
    #expect(stuck.moved.map(\.original) == [b] && r.history()[0].refused.count == 1)
    #expect(f.fm.contents(atPath: b) == Data("squatter".utf8))
    r.fault = nil
    #expect(try r.undoNow(stuck.id).failed.map(\.reason) == ["something else is there now"])
    try f.fm.removeItem(atPath: b)
    #expect(try r.undoNow(stuck.id).restored == [b])
}

@Test func undoCutShortCanBeRunAgain() throws {
    let f = Fixture()
    for n in ["a", "b", "c"] { f.file("Library/Caches/\(n)/x", n) }
    let before = f.listing()
    let r = f.remover()
    let record = try r.executeNow(r.plan(["a", "b", "c"].map { f.item("Library/Caches/\($0)") }, maxTier: .junk, picked: []))
    // Stopped after an item went back and before the journal said so.
    r.fault = { at, n in if at == .afterRestore && n == 1 { throw Crash() } }
    #expect(throws: Crash.self) { try r.undoNow(record.id) }
    let later = f.remover()
    let undo = try later.undoNow(record.id)
    // One went back and was recorded before the stop; the one that went back unrecorded is found in place.
    #expect(undo.failed.isEmpty && undo.restored.count == 2, "\(undo)")
    #expect(f.listing() == before && later.history()[0].undone)
}

@Test func twoRemoversTakeTurnsOnOneJournal() throws {
    let f = Fixture()
    f.file("Library/Caches/a/x")
    let r = f.remover()
    let plan = r.plan([f.item("Library/Caches/a")], maxTier: .junk, picked: [])
    // Another process is in the middle of a removal: it holds the journal folder's lock.
    try f.fm.createDirectory(atPath: r.journal.dir, withIntermediateDirectories: true)
    let other = open(r.journal.dir, O_RDONLY)
    #expect(flock(other, LOCK_EX) == 0)
    let done = DispatchSemaphore(value: 0)
    Thread.detachNewThread {
        _ = try? r.executeNow(plan)
        done.signal()
    }
    #expect(done.wait(timeout: .now() + 0.4) == .timedOut)
    #expect(f.fm.fileExists(atPath: f.home + "/Library/Caches/a/x"))
    close(other)
    #expect(done.wait(timeout: .now() + 10) == .success)
    #expect(!f.fm.fileExists(atPath: f.home + "/Library/Caches/a/x"))
    // A lock that is not let go is not waited on for good.
    let held = open(r.journal.dir, O_RDONLY)
    #expect(flock(held, LOCK_EX) == 0)
    defer { close(held) }
    let impatient = Journal(dir: r.journal.dir, lockWait: 0.2)
    let started = Date()
    #expect { try impatient.locked {} } throws: { "\($0)" == "another clean is running" }
    #expect(Date().timeIntervalSince(started) < 2)
}

@Test func aScanThatNoLongerMatchesTheDiskIsRefused() throws {
    let f = Fixture()
    let big = f.file("Library/Caches/rewritten/x", String(repeating: "x", count: 200_000))
    f.file("Library/Caches/outer/inner/x", String(repeating: "y", count: 100_000))
    f.file("Library/Caches/outer/y", "y")
    let r = f.remover()
    var items = [f.item("Library/Caches/rewritten"), f.item("Library/Caches/outer"), f.item("Library/Caches/outer/inner")]
    items[1].measure.bytes -= items[2].bytes  // the scanner reports a folder without its inner items
    #expect(r.plan(items, maxTier: .junk, picked: []).items.count == 2)
    // Rewritten larger with its old date: no newer date gives it away, the size does.
    let dates = try f.fm.attributesOfItem(atPath: big)[.modificationDate] as! Date
    let folder = try f.fm.attributesOfItem(atPath: f.home + "/Library/Caches/rewritten")[.modificationDate] as! Date
    try Data(String(repeating: "x", count: 900_000).utf8).write(to: URL(fileURLWithPath: big))
    try f.fm.setAttributes([.modificationDate: dates], ofItemAtPath: big)
    try f.fm.setAttributes([.modificationDate: folder], ofItemAtPath: f.home + "/Library/Caches/rewritten")
    #expect(f.reason(r.plan(items, maxTier: .junk, picked: []), "Library/Caches/rewritten") == "holds more than the scan saw")
    // A scan that could not read everything inside is not one to act on.
    var unread = Measure()
    unread.errors = 1
    #expect(RemovalGuard.changedSinceScan(items[1], now: unread, nested: 0) != nil)
}

@Test func appsInAnAllowedFolderGoOnlyWhenTheyAreYours() throws {
    let f = Fixture()
    let apps = f.root + "/Applications"
    f.file("Applications/Mine.app/Contents/Info.plist", outside: true)
    f.file("Other/Stray.app/Contents/Info.plist", outside: true)
    let item = Item.picked(path: apps + "/Mine.app", bytes: 1, name: "Mine", reason: "the app")
    let stray = Item.picked(path: f.root + "/Other/Stray.app", bytes: 1, name: "Stray", reason: "the app")
    // An app another account installed (root, for an App Store app) is not ours to move.
    let foreign = f.remover(uid: getuid() + 1, allowed: [apps]).plan([item], maxTier: .idle, picked: [item.path])
    #expect(foreign.items.isEmpty && foreign.refused.map(\.reason) == ["not owned by you"])
    let mine = f.remover(allowed: [apps])
    #expect(mine.plan([Item.picked(path: apps, bytes: 1, name: "all", reason: "")], maxTier: .idle, picked: [apps]).items.isEmpty)
    let plan = mine.plan([item, stray], maxTier: .idle, picked: [item.path, stray.path])
    #expect(plan.items.map(\.path) == [item.path] && plan.refused.map(\.reason) == ["outside your home folder"])
    let record = try mine.executeNow(plan)
    #expect(record.moved.count == 1)
    #expect(try mine.undoNow(record.id).restored == [item.path])
}

@Test func aJournalFolderThatCannotBeReadIsNotAnEmptyHistory() throws {
    let root = (NSTemporaryDirectory() as NSString).appendingPathComponent("clm-journal-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(atPath: root) }
    #expect(Journal(dir: root + "/missing").ids() == [], "no folder yet: nothing moved")
    try FileManager.default.createDirectory(atPath: root + "/locked", withIntermediateDirectories: true)
    #expect(chmod(root + "/locked", 0) == 0)
    defer { chmod(root + "/locked", 0o755) }
    #expect(Journal(dir: root + "/locked").ids() == nil, "there but closed: not known")
}

@Test func executeTellsTheBytesMovedAfterEachMoveAndNeverARefusedOne() throws {
    let f = Fixture()
    f.file("Library/Caches/a/x", String(repeating: "a", count: 5_000))
    f.file("Library/Caches/stuck/x", String(repeating: "s", count: 9_000))
    f.file("Library/Caches/c/x", String(repeating: "c", count: 20_000))
    let before = f.listing()
    let r = f.remover(mover: FailingTrash(inner: FolderTrash(folder: f.trash), failing: "/stuck"))
    let plan = r.plan(["a", "stuck", "c"].map { f.item("Library/Caches/\($0)") }, maxTier: .junk, picked: [])
    var told: [UInt64] = []
    let record = try r.executeNow(plan) { told.append($0) }
    // One word per item that moved, rising, ending at what the record says moved: the refused one never counts.
    #expect(record.moved.count == 2 && told.count == 2)
    #expect(told == told.sorted() && told.last == record.bytes)
    #expect(record.bytes < plan.items.reduce(0) { $0 + $1.bytes })
    // Telling changes nothing else: Undo puts everything back as before.
    let undo = try r.undoNow(record.id)
    #expect(undo.failed.isEmpty && Set(undo.restored) == Set(record.moved.map(\.original)))
    #expect(f.listing() == before)
}

/// Allowed temporary folders: what is inside may go, never the folders themselves or their neighbors, and another user's
/// file stays. A fixture root outside the fake home stands in for them.
@Test func tempRootsAllowWhatIsInsideNeverTheRoots() throws {
    let f = Fixture()
    let temp = f.root + "/var-folders/T", cache = f.root + "/var-folders/C", system = f.root + "/var-folders/0/system"
    f.file("var-folders/T/oldjunk/a", outside: true)
    f.file("var-folders/C/com.example/com.apple.metal/b", outside: true)
    f.file("var-folders/0/system/c", outside: true)
    let good = [temp + "/oldjunk", cache + "/com.example/com.apple.metal"]
    let plan = f.remover(allowed: [temp, cache]).plan((good + [temp, cache, system]).map { f.item($0) }, maxTier: .junk, picked: [])
    #expect(Set(plan.items.map(\.path)) == Set(good))
    for root in [temp, cache, system] { #expect(f.reason(plan, root) == "outside your home folder", "\(root)") }
    #expect(f.reason(f.remover().plan([f.item(good[0])], maxTier: .junk, picked: []), good[0]) == "outside your home folder")
    let notMine = f.remover(uid: getuid() + 1, allowed: [temp]).plan([f.item(good[0])], maxTier: .junk, picked: [])
    #expect(f.reason(notMine, good[0]) == "not owned by you")
}
