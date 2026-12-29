import Foundation

/// Whether a folder holds a project with work that exists only on this Mac: changes git has not saved in a commit,
/// commits no remote has (on a branch, on no branch, or under a tag made here), a stash, or a rebase not finished. A project whose files git was
/// told not to look at, or whose history another checkout outside the folder needs, is `unknown`: it stays too. It asks git the same way the build-folder rules do (`Git`). The remover's guard
/// asks it for a folder picked by hand (`RemovalGuard.handPickRefusal`).
///
/// Bounded so it cannot hang on a huge tree: it looks at any depth but lists at most `budget` folders, checks at most
/// `maxProjects` projects and stops after `seconds`. A look it could not finish says `unknown`, and the
/// caller keeps the folder.
public enum UnsavedWork {
    public enum Verdict: Equatable, Sendable {
        case none
        /// A project with work only here, by its folder.
        case unsaved(project: String)
        /// The look could not finish, with why in plain words.
        case unknown(String)
    }

    /// Folders that never hold the user's own project, left out of the look: what a package manager put there.
    static let pruned: Set<String> = ["node_modules", ".git"]

    /// `home` bounds the look upward: a project around the folder counts only below the home folder. The look goes as
    /// deep as the folder does; `budget` folders listed, `maxProjects` projects and `seconds` (by `now`) bound it, and
    /// reaching any of them is `unknown`.
    public static func check(
        _ folder: String, home: String, runner: CommandRunner, budget: Int = 20_000, maxProjects: Int = 50, seconds: TimeInterval = 20,
        now: () -> Date = Date.init
    ) -> Verdict {
        let deadline = now().addingTimeInterval(seconds)
        let git = Git(runner: runner, timeout: 10)
        var st = stat()
        guard lstat(folder, &st) == 0 else { return .none }
        let isDir = st.st_mode & S_IFMT == S_IFDIR
        // A project around it: what git has not saved inside the folder goes with it. Judged as the disk names it, so
        // another spelling or a link on the way cannot hide the project.
        // Only the folders above it are followed: a picked link is judged where it sits, not at its target.
        let above = (folder as NSString).deletingLastPathComponent
        let parent = Paths.real(above) ?? above
        let real = (parent == "/" ? "" : parent) + "/" + (folder as NSString).lastPathComponent
        if let repo = enclosingRepo(real, homes: [home, Paths.resolved(home)]) {
            let rel = String(real.dropFirst(repo.count + 1))
            guard let n = git.dirtyFiles(repo, in: rel) else { return .unknown("git could not say") }
            if n > 0 { return .unsaved(project: repo) }
            guard let hidden = git.filesNotLookedAt(repo, in: rel) else { return .unknown("git could not say") }
            if hidden { return .unknown(notLookedAt(repo)) }
        }
        guard isDir else { return .none }
        // Projects at or inside it, at any depth.
        var repos: [String] = []
        var pending = [real]
        var listed = 0
        while let dir = pending.popLast() {
            listed += 1
            if listed > budget { return .unknown("too many folders inside to check") }
            if now() > deadline { return .unknown("checking took too long") }
            guard let entries = Dir.read(dir) else { return .unknown("a folder inside could not be read") }
            if entries.contains(where: { $0.name == ".git" }) {
                repos.append(dir)
                if repos.count > maxProjects { return .unknown("too many projects inside to check") }
            }
            for e in entries where e.isDir && !e.isSymlink && !pruned.contains(e.name) { pending.append(dir + "/" + e.name) }
        }
        for repo in repos {
            if now() > deadline { return .unknown("checking took too long") }
            guard let dirty = git.dirtyFiles(repo, ignoringUntracked: []) else { return .unknown("git could not say") }
            if dirty > 0 { return .unsaved(project: repo) }
            guard let ahead = git.unsentCommits(repo) else { return .unknown("git could not say") }
            if ahead > 0 { return .unsaved(project: repo) }
            guard let loose = git.commitsOnlyCheckedOut(repo), let tagged = git.taggedOnlyHere(repo) else {
                return .unknown("git could not say")
            }
            if loose > 0 || tagged { return .unsaved(project: repo) }
            guard let stash = git.hasStash(repo) else { return .unknown("git could not say") }
            if stash { return .unsaved(project: repo) }
            guard let halfway = git.isHalfwayThrough(repo) else { return .unknown("git could not say") }
            if halfway { return .unsaved(project: repo) }
            guard let hidden = git.filesNotLookedAt(repo) else { return .unknown("git could not say") }
            if hidden { return .unknown(notLookedAt(repo)) }
            guard let others = checkouts(of: repo, outside: real) else { return .unknown("a folder inside could not be read") }
            if let other = others.first {
                return .unknown("the checkout \((other as NSString).lastPathComponent) outside it needs its git history")
            }
        }
        return .none
    }

    private static func notLookedAt(_ repo: String) -> String {
        "git was told not to look at some files in \((repo as NSString).lastPathComponent)"
    }

    /// Worktrees of `repo` outside `folder`: their history is in `repo`'s `.git`, so they stop working without it. One
    /// that is locked counts even when its folder is not there (a drive not connected). nil when they cannot be listed.
    static func checkouts(of repo: String, outside folder: String) -> [String]? {
        let records = repo + "/.git/worktrees"
        // A worktree or submodule has a `.git` file, and its history is somewhere else.
        guard Paths.isDir(repo + "/.git"), Paths.exists(records) else { return [] }
        guard let entries = Dir.read(records) else { return nil }
        let pick = Paths.fold(Paths.resolved(folder))
        return entries.filter(\.isDir).compactMap { e in
            let record = records + "/" + e.name
            guard let root = Providers.checkout(of: record), !Paths.isInside(Paths.fold(root), pick) else { return nil }
            return Paths.exists(root + "/.git") || Paths.exists(record + "/locked") ? root : nil
        }.sorted()
    }

    /// The nearest folder above `path` that holds `.git`, inside one of `homes` (the home folder as written and as the
    /// disk names it, compared folded). The home folder itself does not count.
    static func enclosingRepo(_ path: String, homes: [String]) -> String? {
        let folded = Set(homes.map(Paths.fold))
        var p = (path as NSString).deletingLastPathComponent
        while folded.contains(where: { Paths.isInside(Paths.fold(p), $0) }) {
            if Paths.exists(p + "/.git") { return p }
            p = (p as NSString).deletingLastPathComponent
        }
        return nil
    }
}

extension Git {
    /// Changed or new files at or below `rel` in the working tree.
    func dirtyFiles(_ repo: String, in rel: String) -> Int? {
        let args = [
            "git", "-C", repo, "-c", "core.fsmonitor=false", "status", "--porcelain=v1", "-z", "--untracked-files=normal", "--",
            Self.pathspec(rel),
        ]
        guard let r = runner.run(args, timeout), r.status == 0
        else { return nil }
        return r.output.split(separator: "\0", omittingEmptySubsequences: true).count
    }

    /// Commits on a local branch that no remote has. A project with no remote counts each of its commits.
    func unsentCommits(_ repo: String) -> Int? {
        guard
            let r = runner.run(
                ["git", "-C", repo, "-c", "core.fsmonitor=false", "rev-list", "--count", "--branches", "--not", "--remotes"], timeout),
            r.status == 0
        else { return nil }
        return Int(r.output.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Commits checked out here that no branch, remote or tag has: work done on a "detached HEAD". `--all` with every
    /// reference left out is HEAD alone, and unlike `HEAD` it is no error in a repository with no commit yet.
    func commitsOnlyCheckedOut(_ repo: String) -> Int? {
        let args = ["rev-list", "--count", "--single-worktree", "--exclude=refs/*", "--all", "--not", "--branches", "--remotes", "--tags"]
        guard let r = run(repo, args), r.status == 0 else { return nil }
        return Int(r.output.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Whether only a tag holds a commit made on this Mac. A clone brings tags whose commits are on no remote branch (an
    /// old release), and git does not say where a tag came from, but its log of HEAD does: it names what was committed
    /// here. nil when there are such commits and no log.
    func taggedOnlyHere(_ repo: String) -> Bool? {
        guard let r = run(repo, ["rev-list", "--tags", "--not", "--branches", "--remotes"]), r.status == 0 else { return nil }
        let commits = Set(r.output.split(separator: "\n"))
        guard !commits.isEmpty else { return false }
        guard let dir = Dependencies.gitDir(repo) else { return nil }
        var common = dir
        if let text = try? String(contentsOfFile: dir + "/commondir", encoding: .utf8) {
            let named = text.trimmingCharacters(in: .whitespacesAndNewlines)
            common = named.hasPrefix("/") ? named : dir + "/" + named
        }
        let worktrees = (Dir.read(common + "/worktrees") ?? []).map { common + "/worktrees/" + $0.name }
        let logs = Set([dir, common] + worktrees).compactMap { FileManager.default.contents(atPath: $0 + "/logs/HEAD") }
        guard !logs.isEmpty else { return nil }
        return logs.contains { log in
            String(decoding: log, as: UTF8.self).split(separator: "\n").contains { line in
                // "<old> <new> <name> <mail> <time> <zone>\t<what happened>"
                let halves = line.split(separator: "\t", maxSplits: 1)
                guard let ids = halves.first?.split(separator: " ", maxSplits: 2), ids.count > 1, commits.contains(ids[1]) else {
                    return false
                }
                // A new worktree starts its log at the commit it was made from, with no old commit and no words.
                if halves.count == 1, ids[0].allSatisfy({ $0 == "0" }) { return false }
                return Self.madeACommit(halves.count > 1 ? halves[1] : "")
            }
        }
    }

    /// Whether a line of git's log of HEAD made a commit, not moved to one that was there. Unknown wording counts as made.
    static func madeACommit(_ what: Substring) -> Bool {
        if what.hasPrefix("commit") { return true }
        return !["clone:", "checkout:", "reset:", "rebase (start):", "rebase (finish):"].contains(where: what.hasPrefix)
            && !what.hasSuffix(": Fast-forward")
    }

    /// Whether files on disk (at or below `rel`) are marked "assume unchanged" or "skip worktree": git says nothing of
    /// edits to them. A sparse checkout marks the files it left out the same way, but those are not on disk.
    func filesNotLookedAt(_ repo: String, in rel: String? = nil) -> Bool? {
        guard let r = run(repo, ["ls-files", "-v", "-z"] + (rel.map { ["--", Self.pathspec($0)] } ?? [])), r.status == 0 else { return nil }
        return r.output.split(separator: "\0").contains {
            ($0.first == "S" || $0.first?.isLowercase == true) && Paths.exists(repo + "/" + $0.dropFirst(2))
        }
    }

    /// Whether a rebase or a merge that set edits aside (`--autostash`) stopped before its end. The edits are then in no
    /// stash and no branch, and `status` is clean: only git's own folder names them. nil when that folder cannot be found.
    func isHalfwayThrough(_ repo: String) -> Bool? {
        guard let dir = Dependencies.gitDir(repo), Paths.isDir(dir) else { return nil }
        return ["rebase-merge", "rebase-apply", "MERGE_AUTOSTASH"].contains { Paths.exists(dir + "/" + $0) }
    }

    func hasStash(_ repo: String) -> Bool? {
        guard let r = runner.run(["git", "-C", repo, "rev-parse", "-q", "--verify", "refs/stash"], timeout) else { return nil }
        switch r.status {
        case 0: return true
        case 1: return false
        default: return nil
        }
    }
}
