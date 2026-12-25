import Foundation

// Whole worktrees that coding agents made and finished with. An agent gets a checkout of its own per task
// (`<repo>/.claude/worktrees/<name>`, `~/.t3/worktrees/<repo>/<name>`), commits to a branch, and the checkout stays.
//
// Offered only at `review`, so nothing takes one without the user picking it, and only when nothing is lost with it:
// no uncommitted or untracked file, every commit held by a branch or tag, no merge or rebase half done, not locked, no
// project of its own inside, nobody working in it, and no git activity for the rule's days. One that fails a check is
// not listed. A check that cannot be made fails.
//
// The folder moves to the Trash; git's record of it (`<repo>/.git/worktrees/<id>`) stays, so Put Back restores a working
// checkout. Git drops a record whose checkout is gone on `git worktree prune`, and by itself once the record's index is
// three months old (`gc.worktreePruneExpire`): from then on Put Back returns the files only. Until then git counts the
// branch as checked out there.
//
// Git's index and HEAD are outside the folder, so the remover, which compares the folder with the scan, cannot see a
// `git reset` or a lock made since. It asks `AgentWorktrees.refusal` about each item right before moving it.

extension Providers {
    static func agentWorktrees(
        _ rule: Rule, config: ExpansionConfig, home: String, now: Int64,
        processes: () -> [RunningProcess]? = Processes.workingDirectoriesOrNil
    ) -> [Scanner.Candidate] {
        let line = now - Int64(rule.warm_days ?? 7) * 86400
        let quiet = agentWorktreeRecords(config: config, home: home).map { (record: $0, last: AgentWorktrees.gitActivity($0.root)) }
            .filter { $0.last > 0 && $0.last < line }
        // No process list (or an empty one, which cannot be: this scan runs), no proof that nobody works there.
        guard !quiet.isEmpty, let running = processes(), !running.isEmpty else { return [] }
        let git = Git(runner: config.runner)
        var found = [Scanner.Candidate?](repeating: nil, count: quiet.count)
        found.withUnsafeMutableBufferPointer { out in
            let out = SendableBuffer(out)
            DispatchQueue.concurrentPerform(iterations: quiet.count) { i in
                let (w, last) = quiet[i]
                guard AgentWorktrees.occupant(of: w.root, running) == nil, let facts = finishedWorktree(w, git: git) else { return }
                let repo = (w.repository as NSString).lastPathComponent
                var v = Verdict(tier: .review, label: "\(repo): \((w.root as NSString).lastPathComponent)")
                v.reasons = ["a finished agent worktree: nothing uncommitted, no git activity for \(Scanner.span(now - last))"]
                v.reasons.append(facts.branch.map { "its branch \($0) stays in \(repo)" } ?? "its commits stay in \(repo)")
                if !facts.onlyHere.isEmpty {
                    let more = facts.onlyHere.count > 3 ? " and \(facts.onlyHere.count - 3) more" : ""
                    v.reasons.append("goes with it, git does not keep it: " + facts.onlyHere.prefix(3).joined(separator: ", ") + more)
                    v.cost = .data
                }
                if let index = Dir.mtime(w.record + "/index"), now - index > Int64(recordDays) * 86400 {
                    v.reasons.append("git may soon forget this checkout: Put Back then returns its files, not a working checkout")
                }
                out.value[i] = Scanner.Candidate(path: w.root, rule: rule, fromEach: false, verdict: v)
            }
        }
        return found.compactMap { $0 }
    }

    /// Git forgets a missing checkout when its index is three months old; a record this old gets the warning.
    static let recordDays = 75

    struct WorktreeRecord: Equatable, Sendable {
        /// The checkout.
        var root: String
        /// git's record of it: `<repo>/.git/worktrees/<id>`.
        var record: String
        /// The folder that holds the shared `.git`.
        var repository: String
    }

    /// Every linked worktree in an agent's worktree folder that a repository under the project roots knows, whose
    /// checkout is there and names the same record back. Reads git's own files; runs nothing.
    static func agentWorktreeRecords(config: ExpansionConfig, home: String) -> [WorktreeRecord] {
        var shared = Set<String>()
        var pending = config.existingRoots(home: home, isolated: false).map { (dir: $0, depth: 0) }
        while let (dir, depth) = pending.popLast() {
            guard let entries = Dir.read(dir) else { continue }
            if let dot = entries.first(where: { $0.name == ".git" }) {
                shared.insert(Paths.resolved(dot.isDir ? dir + "/.git" : AgentWorktrees.repository(dir)))
                continue
            }
            guard depth < config.maxDepth else { continue }
            for e in entries where e.isDir && !e.isSymlink && !e.name.hasPrefix(".") && !Dependencies.installed.contains(e.name) {
                pending.append((dir + "/" + e.name, depth + 1))
            }
        }
        let realHome = Paths.resolved(home)
        var out: [WorktreeRecord] = []
        // A bare or oddly placed git folder has no project folder to name; it is left out.
        for git in shared.sorted() where git.hasSuffix("/.git") {
            for e in Dir.read(git + "/worktrees") ?? [] where e.isDir && !e.isSymlink {
                let record = git + "/worktrees/" + e.name
                guard var root = checkout(of: record) else { continue }
                // git writes the real path. The scan's other items spell the home folder as `home` does.
                if root.hasPrefix(realHome + "/") { root = home + root.dropFirst(realHome.count) }
                guard root.hasPrefix(home + "/"), let w = worktreeRecord(at: root), w.record == record else { continue }
                out.append(w)
            }
        }
        return out
    }

    /// The checkout a record names, in its `gitdir` file: a full path, or one from the record's own folder.
    private static func checkout(of record: String) -> String? {
        guard let text = try? String(contentsOfFile: record + "/gitdir", encoding: .utf8) else { return nil }
        let dot = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard dot.hasSuffix("/.git") else { return nil }
        let root = String(dot.dropLast("/.git".count))
        return Paths.resolved(root.hasPrefix("/") ? root : record + "/" + root)
    }

    /// The record of an agent's worktree at `root`, when the checkout and the record name each other.
    static func worktreeRecord(at root: String) -> WorktreeRecord? {
        guard AgentWorktrees.isAgentWorktree(root), Paths.isDir(root), !Paths.isSymlink(root), !Paths.isDir(root + "/.git"),
            let record = Dependencies.gitDir(root).map(Paths.resolved), let r = record.range(of: "/.git/worktrees/", options: .backwards),
            checkout(of: record) == Paths.resolved(root)
        else { return nil }
        return WorktreeRecord(root: root, record: record, repository: String(record[..<r.lowerBound]))
    }

    struct FinishedWorktree: Equatable, Sendable {
        /// nil when it is on no branch and a branch or tag holds its commits anyway.
        var branch: String?
        /// Ignored files and folders no tool makes again, by their path in the checkout.
        var onlyHere: [String] = []
    }

    /// In the record while git is in the middle of something, or while someone locked the worktree.
    private static let unfinished: Set<String> = [
        "locked", "MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "BISECT_LOG", "rebase-merge", "rebase-apply", "sequencer",
    ]

    /// Ignored folders only an install or a build writes. Hidden folders written by hand, and Wrangler's and Vercel's
    /// (a local database, pulled settings), are not among them.
    private static let madeAgain: Set<String> = Dependencies.installed.union(Dependencies.hiddenBuilds)
        .subtracting([".github", ".vscode", ".idea", ".storybook", ".wrangler", ".vercel"])
        .union(["DerivedData", "__pycache__", ".venv", ".pytest_cache", ".DS_Store"])

    /// Whether a tool makes an ignored entry again. A plain name like `build` is looked into: it may hold anything.
    private static func comesBack(_ rel: String, in root: String) -> Bool {
        let name = (rel as NSString).lastPathComponent, path = root + "/" + rel
        if madeAgain.contains(name) || name.hasSuffix(".tsbuildinfo") || rel.hasSuffix(".husky/_") { return true }
        if name == "target", Artifacts.toolMarker(path) != nil { return true }
        guard ["target", "build", "dist", "out", "coverage"].contains(name), Paths.isDir(path) else { return false }
        return Artifacts.authoredContent(path) == nil && !holdsRepository(path, budget: 50_000)
    }

    /// What to say about a worktree nothing would be lost with, or nil.
    static func finishedWorktree(_ w: WorktreeRecord, git: Git) -> FinishedWorktree? {
        guard let state = Dir.read(w.record), !state.contains(where: { unfinished.contains($0.name) }),
            // Settings can point git at another folder: then its answers are about that one.
            let out = git.checkedOut(w.root), Paths.resolved(out.top) == Paths.resolved(w.root),
            // A submodule's own commits and changes would need the same checks again.
            !Paths.exists(w.root + "/.gitmodules"), let changes = git.worktreeChanges(w.root), changes.dirty == 0,
            git.hidesWork(w.root) == false, out.branch != nil || git.commitsOnNoBranch(w.root) == 0
        else { return nil }
        var facts = FinishedWorktree(branch: out.branch)
        for path in changes.ignored {
            let rel = path.trimmingSuffix("/")
            if comesBack(rel, in: w.root) { continue }
            // An ignored folder with a repository in it: git says nothing about the work there.
            if path.hasSuffix("/"), holdsRepository(w.root + "/" + rel) { return nil }
            facts.onlyHere.append(rel)
        }
        return facts
    }

    /// Whether a folder holds a `.git`, at any depth outside installed packages. One too big to tell counts as holding one.
    static func holdsRepository(_ folder: String, budget: Int = 2_000) -> Bool {
        var pending = [folder], read = 0
        while let dir = pending.popLast() {
            read += 1
            guard read <= budget, let entries = Dir.read(dir) else { return true }
            if entries.contains(where: { $0.name == ".git" }) { return true }
            for e in entries where e.isDir && !e.isSymlink && !Dependencies.installed.contains(e.name) {
                pending.append(dir + "/" + e.name)
            }
        }
        return false
    }
}

extension Git {
    private func ask(_ repo: String, _ args: [String]) -> CommandResult? {
        run(repo, args).flatMap { $0.status == 0 ? $0 : nil }
    }

    /// Changed or untracked files in the working tree, and what git ignores in it (a folder ends in "/").
    func worktreeChanges(_ repo: String) -> (dirty: Int, ignored: [String])? {
        let args = ["status", "--porcelain=v1", "-z", "--untracked-files=normal", "--ignored=traditional", "--ignore-submodules=none"]
        guard let r = ask(repo, args) else { return nil }
        var dirty = 0
        var ignored: [String] = []
        for e in r.output.split(separator: "\0", omittingEmptySubsequences: true) {
            if e.hasPrefix("!! ") { ignored.append(String(e.dropFirst(3))) } else { dirty += 1 }
        }
        return (dirty, ignored)
    }

    /// Whether `status` could stay silent about work: a file marked "assume unchanged" or "skip worktree", or a
    /// repository committed as a bare link (mode 160000), whose own commits exist only in its folder.
    func hidesWork(_ repo: String) -> Bool? {
        guard let r = ask(repo, ["ls-files", "-v", "--stage", "-z"]) else { return nil }
        return r.output.split(separator: "\0", omittingEmptySubsequences: true).contains {
            $0.first == "S" || $0.first?.isLowercase == true || $0.dropFirst(2).hasPrefix("160000 ")
        }
    }

    /// The folder git takes as the checkout's top, and the branch checked out: nil on none.
    func checkedOut(_ repo: String) -> (top: String, branch: String?)? {
        guard let r = ask(repo, ["rev-parse", "--show-toplevel", "--symbolic-full-name", "HEAD"]) else { return nil }
        let lines = r.output.split(separator: "\n").map(String.init)
        guard lines.count == 2 else { return nil }
        let heads = "refs/heads/"
        return (lines[0], lines[1].hasPrefix(heads) ? String(lines[1].dropFirst(heads.count)) : nil)
    }

    /// Commits of the checkout that no branch, remote branch or tag has.
    func commitsOnNoBranch(_ repo: String) -> Int? {
        ask(repo, ["rev-list", "--count", "HEAD", "--not", "--branches", "--remotes", "--tags"])
            .flatMap { Int($0.output.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }
}

extension AgentWorktrees {
    /// Why an agent worktree must stay after all: it gained work, or is in use, since the scan. Nil for one that may go
    /// and for any other item. Reads git and the process list: call it off the main thread, right before the move.
    public static func refusal(_ item: Item) -> String? { refusal(item, runner: .live) }

    static func refusal(
        _ item: Item, runner: CommandRunner, now: Int64 = Int64(Date().timeIntervalSince1970),
        processes: () -> [RunningProcess]? = Processes.workingDirectoriesOrNil
    ) -> String? {
        guard item.rule == wholeRule else { return nil }
        // No process list, or an empty one, is no proof that nobody works there.
        if now - gitActivity(item.path) >= Int64(idleHours) * 3600,
            let running = processes(), !running.isEmpty, occupant(of: item.path, running) == nil,
            let w = Providers.worktreeRecord(at: item.path), Providers.finishedWorktree(w, git: Git(runner: runner)) != nil
        {
            return nil
        }
        return "it was used since the scan, or git could not say that nothing in it is new"
    }
}
