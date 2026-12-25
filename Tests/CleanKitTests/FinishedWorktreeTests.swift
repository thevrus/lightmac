import Foundation
import Testing

@testable import CleanKit

// Whole agent worktrees, with the real git on temporary repositories: only a finished one is offered, never by itself.

private struct Repo {
    let t = Tree()
    var shop: String { t.root + "/Developer/shop" }
    static let now = Int64(Date().timeIntervalSince1970)

    init() {
        t.file("Developer/shop/.gitignore", "node_modules/\n.env*\nscratch/\nbuild/\n.vscode/\n")
        t.file("Developer/shop/a.txt", "a")
        git(shop, "init", "-q", "-b", "main")
        git(shop, "add", ".")
        git(shop, "commit", "-q", "-m", "one")
    }

    @discardableResult func git(_ dir: String, _ args: String...) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", dir, "-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false"] + args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    /// A worktree on its own branch, one commit ahead. Returns its path below the root.
    @discardableResult func worktree(_ name: String) -> String {
        let rel = "Developer/shop/.claude/worktrees/" + name
        #expect(git(shop, "worktree", "add", "-q", "-b", name, t.root + "/" + rel) == 0)
        t.file(rel + "/" + name + ".txt", name)
        git(t.root + "/" + rel, "add", ".")
        git(t.root + "/" + rel, "commit", "-q", "-m", name)
        return rel
    }

    static let rule = try! Catalog.load(from: rulesRoot).rules.first { $0.id == "clmfm.agent-worktrees" }!

    /// The scan's finds `days` from now, by folder name.
    func offered(days: Int64 = 8, runner: CommandRunner = .live, processes: [RunningProcess]? = [launchd]) -> [String: Item] {
        let found = Providers.agentWorktrees(
            Self.rule, config: config([t.root + "/Developer"], runner: runner), home: t.root,
            now: Self.now + days * 86400, processes: { processes })
        return Dictionary(uniqueKeysWithValues: found.map { (($0.path as NSString).lastPathComponent, item($0)) })
    }
}

private let launchd = RunningProcess(pid: 1, name: "launchd", cwd: "/")

@Test func aFinishedAgentWorktreeIsOfferedForReviewOnly() {
    let r = Repo()
    r.worktree("done")
    let got = r.offered()["done"]
    #expect(got?.tier == .review && got?.oneClick == false && got?.name == "shop: done", "\(String(describing: got))")
    #expect(got?.reasons.contains("its branch done stays in shop") == true)
    #expect(r.offered(days: 6).isEmpty, "git was active there this week")
    #expect(r.offered(processes: nil).isEmpty && r.offered(processes: []).isEmpty, "no process list")
    #expect(r.offered(runner: .none).isEmpty, "git could not answer")
    let shell = RunningProcess(pid: 2, name: "zsh", cwd: Paths.resolved(r.shop) + "/.claude/worktrees/done/src")
    #expect(r.offered(processes: [launchd, shell]).isEmpty)
}

@Test func aWorktreeWithWorkOnlyInItIsNotOffered() {
    let r = Repo()
    for n in [
        "edited", "untracked", "hidden", "detached", "tagged", "locked", "merging", "nested", "submodules", "removed", "gitlink", "fork",
        "rebasing",
    ] {
        r.worktree(n)
    }
    func at(_ n: String) -> String { r.shop + "/.claude/worktrees/" + n }
    func rel(_ n: String) -> String { "Developer/shop/.claude/worktrees/" + n }
    r.t.file(rel("edited") + "/a.txt", "changed")
    r.t.file(rel("untracked") + "/new.txt", "new")
    r.git(at("hidden"), "update-index", "--assume-unchanged", "a.txt")
    r.t.file(rel("hidden") + "/a.txt", "an edit git does not report")
    for n in ["detached", "tagged"] {
        r.git(at(n), "checkout", "-q", "--detach")
        r.t.file(rel(n) + "/late.txt", "late")
        r.git(at(n), "add", ".")
        r.git(at(n), "commit", "-q", "-m", "on no branch")
    }
    r.git(at("tagged"), "tag", "keep")
    r.git(r.shop, "worktree", "lock", at("locked"))
    r.t.file("Developer/shop/.git/worktrees/merging/MERGE_HEAD", "x")
    r.git(r.shop, "init", "-q", at("nested") + "/scratch/own")
    r.t.file(rel("submodules") + "/.gitmodules", "")
    r.git(at("submodules"), "add", ".")
    r.git(at("submodules"), "commit", "-q", "-m", "modules")
    unlink(at("removed") + "/a.txt")
    // A repository added as a bare link: git writes no `.gitmodules` and reports nothing.
    r.git(r.shop, "init", "-q", at("gitlink") + "/sub")
    r.t.file(rel("gitlink") + "/sub/work.txt", "only here")
    r.git(at("gitlink") + "/sub", "add", ".")
    r.git(at("gitlink") + "/sub", "commit", "-q", "-m", "only here")
    r.git(at("gitlink"), "add", "sub")
    r.git(at("gitlink"), "commit", "-q", "-m", "link")
    // A clone in an ignored folder with a build folder's name.
    r.git(r.shop, "init", "-q", at("fork") + "/build/own")
    r.t.dir("Developer/shop/.git/worktrees/rebasing/rebase-merge")
    #expect(Set(r.offered().keys) == ["tagged"], "a tag holds its commit; every other one has work or could be in use")
}

@Test func whatGitIgnoresIsNamedUnlessAToolMakesItAgain() {
    let r = Repo()
    let w = r.worktree("done")
    r.t.file(w + "/node_modules/x/index.js", "x")
    r.t.file(w + "/build/app.js", "x")
    #expect(r.offered()["done"]?.cost == .rebuild)
    r.t.file(w + "/.env.local", "KEY=1")
    r.t.file(w + "/.vscode/launch.json", "{}")
    let got = r.offered()["done"]
    #expect(got?.reasons.last == "goes with it, git does not keep it: .env.local, .vscode" && got?.cost == .data && got?.rebuild == nil)
}

@Test func aWorktreeTheUserMadeOrARecordThatDisagreesIsNotOffered() {
    let r = Repo()
    r.git(r.shop, "worktree", "add", "-q", "-b", "mine", r.t.root + "/Developer/shop-mine")
    #expect(r.offered().isEmpty)
    let other = r.worktree("other")
    r.worktree("done")
    #expect(Set(r.offered().keys) == ["done", "other"])
    r.t.file("Developer/shop/.git/worktrees/done/gitdir", r.t.root + "/" + other + "/.git\n")
    #expect(Set(r.offered().keys) == ["other"], "once, from its own record")
}

@Test func aRecordGitMaySoonForgetSaysSo() {
    let r = Repo()
    r.worktree("done")
    func warned(_ days: Int64) -> Bool? {
        r.offered(days: days)["done"].map { $0.reasons.contains { $0.hasPrefix("git may soon forget") } }
    }
    #expect(warned(8) == false && warned(80) == true)
}

/// What the remover cannot see: git's index and HEAD are not in the folder it compares with the scan.
@Test func aWorktreeUsedSinceTheScanIsRefused() throws {
    let r = Repo()
    let w = r.t.root + "/" + r.worktree("done")
    let done = try #require(r.offered()["done"])
    func refusal(days: Int64 = 8, _ runner: CommandRunner = .live, _ running: [RunningProcess]? = [launchd]) -> String? {
        AgentWorktrees.refusal(done, runner: runner, now: Repo.now + days * 86400, processes: { running })
    }
    #expect(refusal() == nil)
    #expect(refusal(days: 0) != nil, "git was active a moment ago")
    #expect(refusal(.none) != nil && refusal(.live, nil) != nil && refusal(.live, []) != nil)
    #expect(refusal(.live, [launchd, RunningProcess(pid: 2, name: "zsh", cwd: w)]) != nil, "somebody works in it")
    r.git(w, "reset", "-q", "HEAD~1")
    #expect(refusal() != nil)
}
