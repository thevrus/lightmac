// Clean may take old files from this account's temporary folder. A project someone left there may be the only copy, and
// the Trash empties what Clean took after 7 days, so one click never takes it. The shipped rule runs here, pointed at a
// fixture folder inside the real `$TMPDIR`; nothing is moved.
import Foundation
import Testing

@testable import CleanExec
@testable import CleanKit

private final class TempRoot {
    let fm = FileManager.default
    let root = Paths.perUserFolders[0] + "/clm-temp-project-" + UUID().uuidString
    var temp: String { root + "/T" }

    init() { for d in [temp, root + "/home", root + "/Trash"] { try! fm.createDirectory(atPath: d, withIntermediateDirectories: true) } }
    deinit {
        chmod(temp + "/locked/sub", 0o755)
        try? fm.removeItem(atPath: root)
    }

    func file(_ rel: String, _ text: String = "data") {
        let p = temp + "/" + rel
        try! fm.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        fm.createFile(atPath: p, contents: Data(text.utf8))
    }

    func git(_ args: String..., at rel: String) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", temp + "/" + rel, "-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false"] + args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        try #require(p.terminationStatus == 0)
    }

    /// From the shipped `junk.temp` rule to the plan of one click, `days` after everything here was written.
    func planned(days: Int64 = 4) throws -> (names: Set<String>, report: Report) {
        let rules = Catalog.load(from: SafetyNeverTests.rulesFolder).rules
        var rule = try #require(rules.first { $0.id == "junk.temp" })
        rule.paths = [temp]
        var o = ScanOptions()
        o.now = Int64(time(nil)) + days * 86_400
        o.home = root + "/home"
        o.index.url = nil
        o.ignore = IgnoreList()
        let guardian = RemovalGuard(
            home: root + "/home", allowed: Paths.perUserFolders, uid: getuid(), openFiles: { _ in OpenFiles(held: []) })
        let remover = TrashRemover(guardian: guardian, mover: FolderTrash(folder: root + "/Trash"))
        let (report, plan) = remover.plan(scanning: Catalog(rules: [rule]), options: o, maxTier: .junk, picked: [])
        return (Set(plan.items.map { ($0.path as NSString).lastPathComponent }), report)
    }
}

@Test func oneClickNeverTakesADirtyCheckoutFromTheTempFolder() throws {
    let t = TempRoot()
    t.file("scratch-repo/main.swift", "saved")
    try t.git("init", "-q", at: "scratch-repo")
    try t.git("add", ".", at: "scratch-repo")
    try t.git("commit", "-qm", "x", at: "scratch-repo")
    t.file("scratch-repo/main.swift", "work that is only here")
    t.file("plain-junk/a.log")
    let got = try t.planned()
    #expect(got.names == ["plain-junk"])
    #expect(got.report.items.first { $0.path.hasSuffix("/scratch-repo") }?.tier == .review)
}

/// Agents keep worktrees deep in one temp folder (`vibe-kanban/worktrees/<id>/<repo>`), where `.git` is a file.
@Test func oneClickNeverTakesAFolderThatHoldsAProjectOrCannotBeRead() throws {
    let t = TempRoot()
    t.file("vibe-kanban/worktrees/ab12-task/shop/.git", "gitdir: /elsewhere/.git/worktrees/shop")
    t.file("nested/checkouts/mine/.git/HEAD")
    for f in ["HEAD", "objects/x", "refs/x"] { t.file("bare.git/" + f) }
    t.file("no-git/package.json", "{}")
    t.file("one-down/app/Package.swift")
    t.file("locked/sub/a")
    chmod(t.temp + "/locked/sub", 0)
    t.file("plain-junk/deep/er/a.log")
    t.file("loose.log")
    #expect(try t.planned().names == ["plain-junk", "loose.log"])
}
