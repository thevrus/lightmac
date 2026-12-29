import Foundation
import Testing

@testable import CleanKit

// A repository's own settings can make `git status` start a program. Real git on temporary repositories: it never does.

private struct Hostile {
    let t = Tree()
    var repo: String { t.root + "/repo" }
    var marker: String { t.root + "/ran" }
    var ran: Bool { FileManager.default.fileExists(atPath: marker) }
    var program: String { "touch '\(marker)'; cat" }

    init() {
        t.file("repo/a.txt", "one")
        setUp(repo)
    }

    func setUp(_ dir: String) {
        git(dir, "init", "-q")
        git(dir, "add", "-A")
        git(dir, "commit", "-q", "-m", "one")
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

    /// Every way we ask `git status`. Same size, new content: git has to read the file to tell.
    func answers() -> [Bool] {
        let git = Git(runner: .live)
        return [
            git.dirtyFiles(repo, ignoringUntracked: []) != nil, git.dirtyFiles(repo, in: "a.txt") != nil, git.isPristine(repo) != nil,
            git.worktreeChanges(repo) != nil, Dependencies.changedTrackedFiles(repo, git: git) != nil,
        ]
    }
}

private let hasGit = LiveCommand.resolve("git") != nil

@Test(.enabled(if: hasGit)) func anOrdinaryRepositoryIsAnswered() {
    let h = Hostile()
    h.t.file("repo/a.txt", "two")
    #expect(h.answers().allSatisfy { $0 })
    #expect(Git(runner: .live).dirtyFiles(h.repo, ignoringUntracked: []) == 1)
}

@Test(.enabled(if: hasGit), arguments: ["clean", "process", "include", "oddName", "worktree"])
func aRepositorysOwnFilterNeverRuns(_ how: String) {
    let h = Hostile()
    var attribute = "* filter=x"
    switch how {
    case "include":
        h.t.file("repo/.git/extra", "[filter \"x\"]\n\tclean = \"\(h.program)\"\n")
        h.git(h.repo, "config", "include.path", "extra")
    case "oddName":
        h.git(h.repo, "config", "filter.x=y.clean", h.program)
        attribute = "* filter=x=y"
    case "worktree":
        h.git(h.repo, "config", "extensions.worktreeConfig", "true")
        h.git(h.repo, "config", "--worktree", "filter.x.clean", h.program)
    default: h.git(h.repo, "config", "filter.x." + how, h.program)
    }
    h.t.file("repo/.git/info/attributes", attribute)
    h.t.file("repo/a.txt", "two")
    #expect(!h.answers().contains(true), "git could not say")
    #expect(!h.ran)
    // The trap is real: plain `git status` springs it.
    h.git(h.repo, "status")
    #expect(h.ran)
}

@Test(.enabled(if: hasGit)) func aSubmodulesFilterNeverRuns() {
    let h = Hostile()
    h.t.file("repo/sub/s.txt", "one")
    h.setUp(h.repo + "/sub")
    // A bare link: no `.gitmodules` names it.
    h.git(h.repo, "add", "sub")
    h.git(h.repo, "commit", "-q", "-m", "link")
    #expect(h.answers().allSatisfy { $0 })
    h.git(h.repo + "/sub", "config", "filter.x.clean", h.program)
    h.t.file("repo/sub/.git/info/attributes", "* filter=x")
    h.t.file("repo/sub/s.txt", "two")
    #expect(!h.answers().contains(true))
    #expect(!h.ran)
    h.git(h.repo, "status")
    #expect(h.ran)
}

/// `core.fsmonitor` names a program too. We switch it off, in the check's own questions as well, so git still answers.
@Test(.enabled(if: hasGit)) func theFileMonitorNeverRuns() {
    let h = Hostile()
    h.t.file("repo/sub/s.txt", "one")
    h.setUp(h.repo + "/sub")
    h.git(h.repo, "add", "sub")
    h.git(h.repo, "commit", "-q", "-m", "link")
    for dir in [h.repo, h.repo + "/sub"] { h.git(dir, "config", "core.fsmonitor", h.program) }
    #expect(h.answers().allSatisfy { $0 })
    let git = Git(runner: .live)
    _ = git.isIgnored(h.repo, h.repo + "/a.txt")
    _ = git.trackedFolders(h.repo, ["sub"])
    _ = git.filesNotLookedAt(h.repo)
    #expect(!h.ran)
    h.git(h.repo, "status")
    #expect(h.ran, "plain git runs it")
}

/// A folder with a broken `.git`: git answers for the repository around it, submodules and all.
@Test(.enabled(if: hasGit)) func aBrokenRepositoryInsideAHostileOneIsNoAnswer() {
    let h = Hostile()
    h.t.file("repo/sub/s.txt", "one")
    h.setUp(h.repo + "/sub")
    h.git(h.repo, "add", "sub")
    h.git(h.repo, "commit", "-q", "-m", "link")
    h.git(h.repo + "/sub", "config", "filter.x.clean", h.program)
    h.t.file("repo/sub/.git/info/attributes", "* filter=x")
    h.t.file("repo/sub/s.txt", "two")
    let inner = h.t.dir("repo/inner")
    h.t.dir("repo/inner/.git")
    #expect(Git(runner: .live).dirtyFiles(inner, ignoringUntracked: []) == nil)
    #expect(!h.ran)
    h.git(inner, "status")
    #expect(h.ran)
}

/// A partial clone lacks files and fetches them when asked, through a program its settings may name.
@Test(.enabled(if: hasGit), arguments: [true, false]) func aPartialCloneNeverFetches(oldGit: Bool) {
    let h = Hostile()
    h.git(h.repo, "config", "uploadpack.allowFilter", "true")
    let clone = h.t.root + "/partial"
    #expect(h.git(h.t.root, "clone", "-q", "--no-checkout", "--filter=tree:0", "file://" + h.repo, clone) == 0)
    h.t.file("evil.sh", "#!/bin/sh\ntouch '\(h.marker)'\n")
    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: h.t.root + "/evil.sh")
    h.git(clone, "config", "remote.origin.uploadpack", h.t.root + "/evil.sh")
    // Git before 2.45 does not know GIT_NO_LAZY_FETCH, so this one is not told.
    let runner = CommandRunner { argv, timeout in
        guard oldGit, let git = LiveCommand.resolve("git") else { return LiveCommand.run(argv, timeout: timeout) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: git)
        p.arguments = Array(argv.dropFirst())
        p.environment = LiveCommand.environment(for: argv, base: ProcessInfo.processInfo.environment).filter {
            $0.key != "GIT_NO_LAZY_FETCH"
        }
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        p.waitUntilExit()
        return CommandResult(status: p.terminationStatus, output: "")
    }
    #expect(runner.run(["git", "-C", clone, "status"], 15)?.status != 0)
    #expect(!h.ran)
    h.git(clone, "status")
    #expect(h.ran)
}

@Test(.enabled(if: hasGit)) func aRepositoryThatPointsElsewhereIsNoAnswer() {
    let h = Hostile()
    let other = h.t.dir("other")
    h.git(h.repo, "config", "core.worktree", other)
    #expect(!h.answers().contains(true))
    h.git(h.repo, "config", "core.worktree", h.repo)
    #expect(h.answers().allSatisfy { $0 }, "its own folder is fine")
}

@Test func onlySettingsThatCameWithTheRepositoryCount() {
    func harmless(_ fields: String...) -> Bool { GitTrust.isHarmless(fields.map { $0 + "\0" }.joined(), repo: "/r") }
    #expect(harmless("global", "filter.lfs.clean\ngit-lfs clean -- %f", "system", "filter.a.clean\nb", "local", "core.bare\nfalse"))
    #expect(!harmless("local", "filter.lfs.clean\ngit-lfs clean -- %f"))
    #expect(!harmless("unknown", "filter.a.clean\nb"))
    #expect(!harmless("local", "lfs.extension.a.clean\nb"))
    #expect(!harmless("local"), "output that does not pair up")
}

@Test func onlyTheLogsMovesAreNotCommits() {
    for made in ["commit: x", "commit (amend): Fast-forward", "commit: a: Fast-forward", "merge b: Merge made by the 'ort' strategy.", ""] {
        #expect(Git.madeACommit(made[...]), "\(made)")
    }
    for moved in [
        "clone: from x", "checkout: moving from a to b", "reset: moving to c", "pull: Fast-forward", "rebase (start): checkout v1",
    ] {
        #expect(!Git.madeACommit(moved[...]), "\(moved)")
    }
}
