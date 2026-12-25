import Foundation

/// Whether a folder holds a project with work that exists only on this Mac: changes git has not saved in a commit,
/// commits no remote has, or a stash. It asks git the same way the build-folder rules do (`Git`). The remover's guard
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
            guard let stash = git.hasStash(repo) else { return .unknown("git could not say") }
            if stash { return .unsaved(project: repo) }
        }
        return .none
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

    func hasStash(_ repo: String) -> Bool? {
        guard let r = runner.run(["git", "-C", repo, "rev-parse", "-q", "--verify", "refs/stash"], timeout) else { return nil }
        switch r.status {
        case 0: return true
        case 1: return false
        default: return nil
        }
    }
}
