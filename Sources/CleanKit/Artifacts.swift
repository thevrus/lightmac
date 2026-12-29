// Partly ported from other projects: NOTICE names them, with their licenses.
import Darwin
import Dispatch
import Foundation

/// Finds project build folders (`node_modules`, `target`, `.build`, `.venv`, ...) below the
/// project roots and decides how safe each one is to remove.
///
/// The matching follows the imported `artifact` rules (names, parent_any, children_any, path_excludes).
/// The protections: a folder that git tracks, holds its own repository or a
/// manifest, or sits in a project with uncommitted work is never plain build output.
enum Artifacts {
    /// Project and git facts saved in the index. A tree with no changed folders is reused whole.
    struct Cache: Codable, Sendable, Equatable {
        var rules: String
        var depth: Int
        /// Git settings outside every project (global ignore and config) and whether git could run.
        var env: String
        var trees: [Tree] = []
    }

    struct Tree: Codable, Sendable, Equatable {
        var root: String
        /// Device and inode of the root: a root moved away and replaced shows no change inside it.
        var id: String
        var hits: [HitRecord] = []
        var projects: [ProjectRecord] = []
    }

    /// One build folder and the answers git and the content check gave, so a rescan can skip both.
    struct HitRecord: Codable, Sendable, Equatable {
        var path: String
        var rule: String
        var repo: String?
        var nestedRepo: Bool
        var authored: String?
        var unknown: String?
        var ignored: Bool?
        /// `skip`, `yes`, `no`, or `unknown`.
        var tracked: String
        /// The folder inside it that someone tagged by hand (`Evidence.tagged`).
        var tagged: String? = nil
        /// Device, inode and change time of the folder when its contents were checked (`Artifacts.folderStamp`). A
        /// rescan of its project reuses the content check only for the same folder with no change in or below it.
        var stamp: String? = nil
    }

    struct ProjectRecord: Codable, Sendable, Equatable {
        var root: String
        var dirty: String?
        var gitUnknown: Bool = false
        var activity: Int64 = 0
        var tracked: [String: Bool] = [:]
        /// Git's own files when they may sit outside the project (a worktree's or submodule's
        /// gitdir): a commit there leaves no change inside the project. Nil for a folder without git.
        var git: String?
        /// Git could not answer for the project or one of its build folders. A cold scan would ask
        /// again, so a rescan does too.
        var retry = false

        init(root: String, project p: Project, git: String? = nil, retry: Bool = false) {
            self.root = root
            dirty = p.dirty
            gitUnknown = p.gitUnknown
            activity = p.activity
            tracked = p.tracked
            self.git = git
            self.retry = retry || p.gitUnknown
        }

        var project: Project {
            var p = Project()
            p.dirty = dirty
            p.gitUnknown = gitUnknown
            p.activity = activity
            p.tracked = tracked
            return p
        }
    }

    struct Search {
        var candidates: [Scanner.Candidate]
        var cache: Cache
    }

    static func find(
        rules: [Rule], config: ExpansionConfig, options: ScanOptions, home: String, isolated: Bool,
        progress: (@Sendable (ScanProgress) -> Void)? = nil
    ) -> [Scanner.Candidate] {
        search(rules: rules, config: config, options: options, home: home, isolated: isolated, progress: progress).candidates
    }

    /// `only` limits the walk to those roots. The cache describes just the roots that were walked.
    static func search(
        rules: [Rule], config: ExpansionConfig, options: ScanOptions, home: String, isolated: Bool,
        progress: (@Sendable (ScanProgress) -> Void)? = nil, roots only: [String]? = nil
    ) -> Search {
        let roots = only ?? config.existingRoots(home: home, isolated: isolated)
        let fp = rulesFingerprint(rules)
        let env = envStamp(isolated: isolated)
        guard !roots.isEmpty, !rules.isEmpty else {
            return Search(candidates: [], cache: Cache(rules: fp, depth: config.maxDepth, env: env))
        }
        let matcher = ArtifactMatcher(rules)
        var hits: [Hit] = []
        for root in roots { hits += walk(root: root, matcher: matcher, maxDepth: config.maxDepth) }
        // Isolated runs never start a tool: git cannot answer, so its checks fall to review.
        let judged = judgeSaved(hits, runner: isolated ? .none : config.runner, options: options, progress: progress)
        return pack(hits: hits, judged: judged, roots: roots, rules: fp, depth: config.maxDepth, env: env)
    }

    // MARK: Walking

    struct Hit: Sendable {
        var path: String
        var rule: Rule
        var root: String
        /// The nearest folder above it that holds `.git`.
        var repo: String?
        /// The folder itself holds `.git`: a checkout, not build output.
        var nestedRepo: Bool
    }

    /// Every build folder below `root`. A match ends the descent: nothing inside a build folder is
    /// looked at again. Symlinks, other volumes and hidden folders (unless named like a build
    /// folder) are left alone.
    static func walk(root: String, matcher: ArtifactMatcher, maxDepth: Int) -> [Hit] {
        var st = stat()
        guard stat(root, &st) == 0, let entries = Dir.read(root) else { return [] }
        var w = ArtifactWalk(matcher: matcher, maxDepth: maxDepth, root: root, dev: st.st_dev)
        w.visit(root, entries, 0, nil)
        return w.hits
    }

    /// What a walk of `root` finds at and below `path`, without walking the rest: the folders above
    /// `path` are checked the way the walk would pass them (hidden, other disk, too deep, a build
    /// folder), and `path` is judged as an entry of its folder. Same hits as the full walk there.
    /// With `enclosing`, a build folder that `path` sits in is a hit too.
    static func walk(entry path: String, root: String, matcher: ArtifactMatcher, maxDepth: Int, enclosing: Bool = false) -> [Hit] {
        guard path.hasPrefix(root + "/") else { return walk(root: root, matcher: matcher, maxDepth: maxDepth) }
        var st = stat()
        guard stat(root, &st) == 0, var entries = Dir.read(root) else { return [] }
        var w = ArtifactWalk(matcher: matcher, maxDepth: maxDepth, root: root, dev: st.st_dev)
        let parts = path.dropFirst(root.count + 1).split(separator: "/").map(String.init)
        var dir = root, depth = 0
        var repo: String?
        for (i, part) in parts.enumerated() {
            let names = entries.map(\.name)
            if names.contains(".git") { repo = dir }
            guard let e = entries.first(where: { $0.name == part }) else { return [] }
            if i == parts.count - 1 {
                w.entry(e, in: dir, names: names, depth: depth, repo: repo)
                return w.hits
            }
            guard let next = w.descend(e, in: dir, names: names, depth: depth) else {
                if enclosing { w.entry(e, in: dir, names: names, depth: depth, repo: repo) }
                return w.hits
            }
            dir += "/" + part
            depth += 1
            entries = next
        }
        return w.hits
    }

    // MARK: Judging

    /// Per-project facts, read once for every build folder in the project.
    struct Project: Sendable {
        /// Why the working tree is not clean, or nil when it is. nil too when git could not say.
        var dirty: String?
        var gitUnknown = false
        /// Newest edit of a file the user wrote in the project (seconds), 0 when unknown.
        var activity: Int64 = 0
        /// Whether git tracks files in each build folder, by its path in the repository. A folder git
        /// could not answer for is missing.
        var tracked: [String: Bool] = [:]
    }

    /// A project edited within this many days keeps its build folders out of the one-click clean.
    static let activeProjectDays = 7

    /// The project a build folder belongs to: its repository, or the folder that holds it.
    static func projectRoot(_ hit: Hit) -> String { hit.repo ?? (hit.path as NSString).deletingLastPathComponent }

    static func judge(
        _ hits: [Hit], runner: CommandRunner, options: ScanOptions, progress: (@Sendable (ScanProgress) -> Void)? = nil
    ) -> [Scanner.Candidate] {
        judgeSaved(hits, runner: runner, options: options, progress: progress).candidates
    }

    private struct Judged {
        var candidates: [Scanner.Candidate]
        var saved: [HitRecord?]
        var projects: [ProjectRecord]
    }

    /// Same verdicts as `judge`, plus the facts a later scan reuses when the tree has not changed.
    private static func judgeSaved(
        _ hits: [Hit], runner: CommandRunner, options: ScanOptions, unchanged: [String: HitRecord] = [:],
        progress: (@Sendable (ScanProgress) -> Void)? = nil
    ) -> Judged {
        guard !hits.isEmpty else { return Judged(candidates: [], saved: [], projects: []) }
        let git = Git(runner: runner)
        // Project facts, once per project, in parallel: `git status` is the slow part.
        let roots = Array(Set(hits.map(projectRoot))).sorted()
        var projects = [Project](repeating: Project(), count: roots.count)
        let count = ProjectCount(hits.map(projectRoot), report: progress)
        let artifactsByRoot = hits.reduce(into: [String: [String]]()) { acc, h in acc[projectRoot(h), default: []].append(h.path) }
        let repos = Set(hits.compactMap(\.repo))
        var stamps = [String?](repeating: nil, count: roots.count)
        projects.withUnsafeMutableBufferPointer { out in
            stamps.withUnsafeMutableBufferPointer { stampOut in
                let out = SendableBuffer(out)
                let stampOut = SendableBuffer(stampOut)
                DispatchQueue.concurrentPerform(iterations: roots.count) { i in
                    let r = roots[i]
                    let isRepo = repos.contains(r)
                    out.value[i] = project(r, isRepo: isRepo, artifacts: artifactsByRoot[r] ?? [], git: git)
                    // After git ran: `git status` may refresh its own index.
                    if isRepo { stampOut.value[i] = gitStamp(r) }
                }
            }
        }
        let byRoot = Dictionary(uniqueKeysWithValues: zip(roots, projects))

        var results = [Scanner.Candidate?](repeating: nil, count: hits.count)
        var saved = [HitRecord?](repeating: nil, count: hits.count)
        var unanswered = [Bool](repeating: false, count: hits.count)
        results.withUnsafeMutableBufferPointer { out in
            saved.withUnsafeMutableBufferPointer { savedOut in
                unanswered.withUnsafeMutableBufferPointer { unansweredOut in
                    let out = SendableBuffer(out)
                    let savedOut = SendableBuffer(savedOut)
                    let unansweredOut = SendableBuffer(unansweredOut)
                    DispatchQueue.concurrentPerform(iterations: hits.count) { i in
                        let hit = hits[i]
                        let project = byRoot[projectRoot(hit)] ?? Project()
                        let known = readFacts(hit, project: project, git: git, saved: unchanged[hit.path])
                        unansweredOut.value[i] =
                            known.tracked == .unknown || (hit.rule.ignored == true && hit.repo != nil && known.ignored == nil)
                        // A folder the rule rejects is not stored: it stays rejected until the tree changes.
                        if let c = candidate(hit, project: project, git: git, options: options, known: known) {
                            out.value[i] = c
                            savedOut.value[i] = stored(hit, known)
                        }
                        count.finished(projectRoot(hit))
                    }
                }
            }
        }
        let retry = Set(zip(hits, unanswered).filter(\.1).map { projectRoot($0.0) })
        return Judged(
            candidates: results.compactMap { $0 }, saved: saved,
            projects: roots.indices.map {
                ProjectRecord(root: roots[$0], project: projects[$0], git: stamps[$0], retry: retry.contains(roots[$0]))
            })
    }

    /// Counts a project as done when its last build folder was judged, and says so in order.
    private final class ProjectCount: @unchecked Sendable {
        private let lock = NSLock()
        private var left: [String: Int]
        private let total: Int
        private let report: (@Sendable (ScanProgress) -> Void)?

        init(_ projects: [String], report: (@Sendable (ScanProgress) -> Void)?) {
            left = projects.reduce(into: [:]) { $0[$1, default: 0] += 1 }
            total = left.count
            self.report = report
            report?(ScanProgress(stage: .projects(done: 0, total: total), foldersRead: 0, bytesFound: 0))
        }

        func finished(_ project: String) {
            guard let report else { return }
            lock.lock()
            defer { lock.unlock() }
            left[project]? -= 1
            guard left[project] == 0 else { return }
            left[project] = nil
            report(ScanProgress(stage: .projects(done: total - left.count, total: total), foldersRead: 0, bytesFound: 0))
        }
    }

    static func relative(_ path: String, to base: String) -> String {
        path.hasPrefix(base + "/") ? String(path.dropFirst(base.count + 1)) : path
    }

    /// `artifacts` are the absolute paths of the project's build folders.
    static func project(_ root: String, isRepo: Bool, artifacts: [String], git: Git) -> Project {
        var p = Project()
        var newest: Int64 = 0
        if isRepo {
            switch git.dirtyFiles(root, ignoringUntracked: artifacts.map { relative($0, to: root) }) {
            case .some(let n) where n > 0: p.dirty = n == 1 ? "1 changed file" : "\(n) changed files"
            case .some: break
            case .none: p.gitUnknown = true
            }
            p.tracked = git.trackedFolders(root, artifacts.map { relative($0, to: root) })
            // Through `.git` when it is a file: a linked worktree keeps its git files outside the project.
            newest = AgentWorktrees.gitActivity(root)
        }
        p.activity = max(newest, lastEdit(root, skipping: Set(artifacts)))
        return p
    }

    /// Newest change to the user's own files in a project: its files and folders a few levels
    /// down, leaving out build folders, hidden folders and links. Bounded; a partial answer
    /// is still a lower bound on how recently the project was used.
    static func lastEdit(_ root: String, skipping: Set<String>, maxDepth: Int = 3, maxEntries: Int = 5_000) -> Int64 {
        lastEdit(root, skipping: skipping, maxDepth: maxDepth, budget: maxEntries).newest
    }

    /// The same look, at any depth. With `matcher`, a folder it knows as build output or dependencies is left out
    /// wherever it sits, and so is a folder that is a repository of its own: what tools write there is no edit of the
    /// user's. `complete` is false when `budget` entries were read first, or `stop` came: then `newest` is only a lower
    /// bound. `strict` also gives up (`complete` false) at a folder it cannot read and at a repository of its own
    /// below the top, whose files it would leave out: only a whole read proves nothing changed. `read` lists a folder;
    /// tests count with it.
    static func lastEdit(
        _ root: String, skipping: Set<String>, maxDepth: Int = .max, budget: Int, matcher: ArtifactMatcher? = nil,
        strict: Bool = false, stop: StopFlag? = nil, read: (String) -> [DirEntry]? = Dir.read
    ) -> (newest: Int64, complete: Bool) {
        var newest: Int64 = 0, seen = 0
        // Each folder with the names beside it, which a rule may ask about.
        var level: [(path: String, parent: [String])] = [(root, [])]
        for depth in 0...maxDepth {
            if level.isEmpty { break }
            var next: [(path: String, parent: [String])] = []
            for (dir, parent) in level {
                if seen >= budget { return (newest, false) }
                // Without a matcher a folder's own time counts as it is listed, as the shared scan always did.
                let late = depth > 0 && matcher != nil
                guard let entries = read(dir) else {
                    if strict { return (newest, false) }
                    if late { newest = max(newest, Dir.mtime(dir) ?? 0) }
                    continue
                }
                let names = entries.map(\.name)
                if depth > 0, let matcher {
                    if names.contains(".git") {
                        if strict { return (newest, false) }
                        continue
                    }
                    let rules = matcher.candidates(for: (dir as NSString).lastPathComponent)
                    if !rules.isEmpty, matcher.firstMatch(rules, path: dir, parent: parent, children: names) != nil { continue }
                }
                if late { newest = max(newest, Dir.mtime(dir) ?? 0) }
                seen += entries.count
                for e in entries where !e.isSymlink && !e.name.hasPrefix(".") {
                    let p = dir + "/" + e.name
                    if skipping.contains(p) { continue }
                    let descend = e.isDir && depth < maxDepth
                    if !descend || matcher == nil { newest = max(newest, Dir.mtime(p) ?? 0) }
                    if descend { next.append((p, names)) }
                }
                if stop?.stopped == true { return (newest, false) }
            }
            level = next
        }
        return (newest, true)
    }

    /// Disk and git answers for one build folder. Cached with the hit so an unchanged tree skips both.
    struct Known: Sendable {
        var authored: Evidence?
        var ignored: Bool?
        enum Tracked: Sendable { case skipped, yes, no, unknown }
        var tracked: Tracked
        /// `folderStamp` of the build folder, taken before its contents were checked.
        var stamp: String? = nil
    }

    /// `saved`: the folder's record from the last scan, when the journal saw no change in or below it
    /// (`untouched`). Its content check is reused when the folder is still the same one (`stamp`); git is asked again.
    static func readFacts(_ hit: Hit, project: Project, git: Git, saved: HitRecord? = nil) -> Known {
        var ignored: Bool?
        if hit.rule.ignored == true, let repo = hit.repo { ignored = git.isIgnored(repo, hit.path) }
        var tracked: Known.Tracked = .skipped
        if let repo = hit.repo {
            let rel = relative(hit.path, to: repo)
            if let t = project.tracked[rel] {
                tracked = t ? .yes : .no
            } else if let t = git.hasTrackedFiles(repo, rel) {
                tracked = t ? .yes : .no
            } else {
                tracked = .unknown
            }
        }
        // Taken before the read: a change while it runs shows next time.
        let stamp = folderStamp(hit.path)
        let authored: Evidence?
        if let saved, saved.rule == hit.rule.id, saved.unknown == nil, let was = saved.stamp, was == stamp {
            authored = known(saved).authored
        } else {
            authored = authoredContent(hit.path)
        }
        return Known(authored: authored, ignored: ignored, tracked: tracked, stamp: stamp)
    }

    /// The verdict for one build folder, or nil when the rule does not apply after all.
    static func candidate(_ hit: Hit, project: Project, git: Git, options: ScanOptions, known: Known? = nil) -> Scanner.Candidate? {
        let known = known ?? readFacts(hit, project: project, git: git)
        // "app/node_modules": the folder, under the project it belongs to.
        let base = ((hit.repo ?? hit.root) as NSString).deletingLastPathComponent
        var v = Verdict(label: "\(relative(hit.path, to: base)) (\(hit.rule.name))")
        let fail = { (tier: Tier, why: String) -> Scanner.Candidate in
            v.floor = tier
            v.reasons.append(why)
            return Scanner.Candidate(path: hit.path, rule: hit.rule, fromEach: false, verdict: v, project: projectRoot(hit))
        }
        // A `review` that a later pass may lift, because it asks again in full (`Scanner.rustTargetIdle`).
        let recheck = { (what: Verdict.Recheck, why: String) -> Scanner.Candidate in
            v.rechecked = what
            return fail(.review, why)
        }

        // Generic names (`dist`, `build`, `public`) only count when git ignores the folder.
        if hit.rule.ignored == true, known.ignored != true { return nil }
        if hit.nestedRepo { return fail(.protected, "holds its own git repository: a checkout, not build output") }
        switch known.authored {
        case .authored(let why)?: return fail(.protected, "holds \(why): not only build output")
        case .unknown(let why)?: return recheck(.contents, "could not check all of it for keys or sources (\(why))")
        case .tagged?, nil: break
        }
        if hit.repo != nil {
            switch known.tracked {
            case .yes: return fail(.protected, "git tracks files in it")
            case .unknown: return recheck(.git, "could not ask git whether it tracks files here")
            case .no, .skipped: break
            }
        }
        if case .tagged(let name)? = known.authored { return fail(.review, KeepSafe.holdsTagged(name)) }
        let name = (projectRoot(hit) as NSString).lastPathComponent
        if let why = project.dirty {
            // Uncommitted work delays build output its own tool made; it does not pin it. Anything else waits.
            guard let marker = toolMarker(hit.path), project.activity > 0 else {
                return recheck(.git, "\(name) has uncommitted changes (\(why))")
            }
            // The project folder's own time counts here too: a file added, renamed or removed at its top is work.
            let age = max(0, options.now - max(project.activity, Dir.mtime(projectRoot(hit)) ?? 0))
            if age < Int64(activeProjectDays) * 86400 {
                v.neverTick = .uncommitted
                return fail(
                    age < Int64(options.hotMinutes) * 60 ? .hot : .warm,
                    "\(name) has uncommitted changes (\(why)) and you worked in it \(Scanner.span(age)) ago")
            }
            v.reasons.append(
                "\(name) has uncommitted changes, but nobody worked in it for \(Scanner.span(age)); \(marker) shows a tool made this")
        }
        if project.gitUnknown { return recheck(.git, "could not read the git state of \(name)") }
        if project.activity > 0 {
            let age = max(0, options.now - project.activity)
            if age < Int64(options.hotMinutes) * 60 { return fail(.hot, "you were working in \(name) \(Scanner.span(age)) ago") }
            if age < Int64(activeProjectDays) * 86400 {
                // An agent's worktree is done sooner than a project of yours. The scan checks it is not open and not
                // one of the newest two afterwards (`Scanner.holdAgentWorktrees`).
                guard hit.repo != nil, project.dirty == nil, AgentWorktrees.isAgentWorktree(projectRoot(hit)),
                    age >= Int64(AgentWorktrees.idleHours) * 3600
                else { return fail(.warm, "you worked in \(name) \(Scanner.span(age)) ago") }
                v.tier = .idle
                v.worktree = AgentWorktrees.Use(root: projectRoot(hit), activity: project.activity)
                v.reasons.append("an agent worktree nobody worked in for \(Scanner.span(age))")
            }
        }
        return Scanner.Candidate(path: hit.path, rule: hit.rule, fromEach: false, verdict: v, project: projectRoot(hit))
    }

    /// The file a build tool leaves in the folder it made, or nil. Only such a folder may go while its project has
    /// uncommitted work: a `dist` or `build` without one may hold what someone put there by hand.
    static func toolMarker(_ path: String) -> String? {
        func has(_ f: String) -> Bool { Paths.exists(path + "/" + f) && !Paths.isSymlink(path + "/" + f) }
        switch (path as NSString).lastPathComponent {
        case "target": return has(".rustc_info.json") && has("CACHEDIR.TAG") ? "cargo's .rustc_info.json" : nil
        case ".build": return has("build.db") ? "SwiftPM's build.db" : has("workspace-state.json") ? "SwiftPM's workspace-state.json" : nil
        case "Pods": return has("Manifest.lock") ? "CocoaPods' Manifest.lock" : nil
        default: return nil
        }
    }

    /// Top-level files that mark a folder as someone's project.
    static let manifests = [
        "Cargo.toml", "go.mod", "pom.xml", "build.gradle", "build.gradle.kts", "Package.swift", "pyproject.toml",
    ]

    /// Files no build makes at the top of its output: the user put them there.
    static let ownSecrets: Set<String> = [".env", "id_rsa", "id_dsa", "id_ecdsa", "id_ed25519"]

    /// Folders package managers fill with clones of other people's repositories (SwiftPM's
    /// `.build/checkouts`, Xcode's `SourcePackages/checkouts`). A `.git` in there is not the user's work.
    static let dependencyCheckouts: Set<String> = ["checkouts", "repositories"]

    enum Evidence: Equatable, Sendable {
        case authored(String)
        /// It could not all be checked: treat it as possibly authored.
        case unknown(String)
        /// A folder in it (its name) is tagged as a cache, and no tool we know put the tag there.
        case tagged(String)
    }

    /// Evidence that a folder holds work that cannot be rebuilt: a manifest at its top, a `.git`
    /// or a `*-keypair.json` (Solana deploy keys live in `target/deploy`) a few levels down. A folder
    /// someone tagged by hand (`KeepSafe.taggedByHand`) is weaker evidence, so the search goes on.
    /// Fails closed: an unreadable folder or a tree too big to read within the budget is
    /// `unknown`, never "nothing here". Known spots first, then breadth-first, so a huge
    /// `debug/deps` cannot use up the budget before `deploy/` is seen.
    /// Below `maxDepth` the walk goes on for a hand-made tag alone, at any depth (`tagDepth`, unbounded by default) and
    /// stopping at the first one, within what is left of the budget and time: footage tagged five or fifteen folders down
    /// in `target` holds the folder too. Running out of budget or time down there is `unknown` too.
    /// The budget is large (a 30 GB Rust `target` holds a few hundred thousand entries) and so is checked to the end;
    /// `seconds` bounds a slow disk. A look stopped by either is `unknown`, so the folder stays held.
    static func authoredContent(
        _ path: String, maxDepth: Int = 4, tagDepth: Int = .max, maxEntries: Int = 2_000_000, seconds: Double = 30
    ) -> Evidence? {
        // One switch of the thread's download policy for the whole look, not two per folder (`Dir.read`).
        Dataless.offline { readContent(path, maxDepth: maxDepth, tagDepth: tagDepth, maxEntries: maxEntries, seconds: seconds) }
    }

    /// `authoredContent`, on a thread already in `Dataless.offline`.
    private static func readContent(_ path: String, maxDepth: Int, tagDepth: Int, maxEntries: Int, seconds: Double) -> Evidence? {
        let deadline = Date().addingTimeInterval(seconds)
        func check(_ entries: [DirEntry], top: Bool) -> String? {
            for e in entries {
                if top, manifests.contains(e.name), !e.isDir { return "a \(e.name)" }
                if BuildOutput.repositories.contains(e.name) { return "a \(e.name)" }
                // At the top only: some builds copy the project's `.env` further down (Next's `standalone`).
                if top, !e.isDir, ownSecrets.contains(e.name) { return "a \(e.name)" }
                if e.name.hasSuffix("-keypair.json"), !e.isDir { return "a keypair file (\(e.name))" }
            }
            return nil
        }
        func subdirs(_ dir: String, _ entries: [DirEntry]) -> [String] {
            entries.filter { $0.isDir && !$0.isSymlink && !dependencyCheckouts.contains($0.name) }.map { dir + "/" + $0.name }
        }
        guard let top = Dir.list(path) else { return .unknown("it could not be read") }
        if let why = check(top, top: true) { return .authored(why) }
        if top.contains(where: { $0.name == "deploy" && $0.isDir }) {
            guard let d = Dir.list(path + "/deploy") else { return .unknown("deploy/ could not be read") }
            if let why = check(d, top: false) { return .authored(why) }
        }
        var seen = top.count
        var level = subdirs(path, top)
        var depth = 1
        var tagged: String?
        while !level.isEmpty && depth <= maxDepth {
            var next: [String] = []
            for dir in level {
                if seen > maxEntries { return .unknown("more than \(maxEntries) entries") }
                if Date() > deadline { return .unknown("it took longer than \(Int(seconds)) s to read") }
                guard let entries = Dir.list(dir) else { return .unknown("\(relative(dir, to: path)) could not be read") }
                seen += entries.count
                if let why = check(entries, top: false) { return .authored(why) }
                if tagged == nil, KeepSafe.taggedByHand(dir, entries) { tagged = (dir as NSString).lastPathComponent }
                next += subdirs(dir, entries)
            }
            level = next
            depth += 1
        }
        if let tagged { return .tagged(tagged) }
        while !level.isEmpty && depth <= tagDepth {
            var next: [String] = []
            for dir in level {
                if seen > maxEntries { return .unknown("more than \(maxEntries) entries") }
                if Date() > deadline { return .unknown("it took longer than \(Int(seconds)) s to read") }
                guard let entries = Dir.list(dir) else { return .unknown("\(relative(dir, to: path)) could not be read") }
                seen += entries.count
                if KeepSafe.taggedByHand(dir, entries) { return .tagged((dir as NSString).lastPathComponent) }
                next += subdirs(dir, entries)
            }
            level = next
            depth += 1
        }
        return nil
    }

    static func stored(_ hit: Hit, _ known: Known) -> HitRecord {
        var authored: String?, unknown: String?, tagged: String?
        switch known.authored {
        case .authored(let why)?: authored = why
        case .unknown(let why)?: unknown = why
        case .tagged(let name)?: tagged = name
        case nil: break
        }
        let tracked: String
        switch known.tracked {
        case .yes: tracked = "yes"
        case .no: tracked = "no"
        case .unknown: tracked = "unknown"
        case .skipped: tracked = "skip"
        }
        return HitRecord(
            path: hit.path, rule: hit.rule.id, repo: hit.repo, nestedRepo: hit.nestedRepo, authored: authored, unknown: unknown,
            ignored: known.ignored, tracked: tracked, tagged: tagged, stamp: known.stamp)
    }

    static func known(_ hit: HitRecord) -> Known {
        let authored: Evidence? =
            if let why = hit.unknown {
                .unknown(why)
            } else if let why = hit.authored {
                .authored(why)
            } else {
                hit.tagged.map(Evidence.tagged)
            }
        let tracked: Known.Tracked
        switch hit.tracked {
        case "yes": tracked = .yes
        case "no": tracked = .no
        case "unknown": tracked = .unknown
        default: tracked = .skipped
        }
        return Known(authored: authored, ignored: hit.ignored, tracked: tracked, stamp: hit.stamp)
    }

    /// Candidates from cached trees. No walk and no git: the facts were saved with the hits.
    static func restore(_ trees: [Tree], rules: [Rule], options: ScanOptions) -> [Scanner.Candidate] {
        let byID = Dictionary(rules.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [Scanner.Candidate] = []
        for tree in trees {
            let projects = Dictionary(tree.projects.map { ($0.root, $0.project) }, uniquingKeysWith: { a, _ in a })
            for hit in tree.hits {
                guard let rule = byID[hit.rule] else { continue }
                let h = Hit(path: hit.path, rule: rule, root: tree.root, repo: hit.repo, nestedRepo: hit.nestedRepo)
                let project = projects[projectRoot(h)] ?? Project()
                if let c = candidate(h, project: project, git: Git(runner: .none), options: options, known: known(hit)) {
                    out.append(c)
                }
            }
        }
        return out
    }

    /// One folder to judge again as the walk of `root` would, with everything below it.
    struct WalkAt: Sendable, Equatable {
        var root: String
        var path: String
    }

    /// What of the cache a set of changed folders leaves valid.
    struct Partial: Sendable {
        var full: [String]
        var kept: [Tree]
        var walks: [WalkAt]
        /// Saved build folders inside `walks` the journal saw no change in or below, by path: their content check holds.
        var unchanged: [String: HitRecord] = [:]
    }

    /// A changed folder inside a known project re-reads that project (its git state and its newest
    /// edit cover the whole project); any other changed folder is judged again with what is below it.
    /// One busy checkout used to make every project under the same root pay for git again.
    static func schedule(roots: [String], saved: Cache, changes: JournalChanges) -> Partial {
        let byRoot = Dictionary(saved.trees.map { ($0.root, $0) }, uniquingKeysWith: { a, _ in a })
        func holds(_ folder: String, _ path: String) -> Bool { path == folder || path.hasPrefix(folder + "/") }
        var full: [String] = [], kept: [Tree] = [], walks: [WalkAt] = []
        var unchanged: [String: HitRecord] = [:]
        for root in roots {
            guard let tree = byRoot[root], tree.id == rootID(root) else { full.append(root); continue }
            // The root's own entries changed, or the journal could not itemize at or above it.
            if changes.folders.contains(root) || changes.rescan.contains(where: { holds($0, root) }) {
                full.append(root)
                continue
            }
            let projects = tree.projects.map(\.root)
            var units = Set<String>()
            for event in changes.folders.union(changes.rescan) where event.hasPrefix(root + "/") {
                let owners = projects.filter { holds($0, event) }
                if owners.isEmpty { units.insert(event) } else { units.formUnion(owners) }
            }
            // Asked again whatever the journal says: git did not answer last time, or its files sit
            // outside the project and changed.
            for p in tree.projects where !units.contains(p.root) {
                if p.retry || (p.git != nil && p.git != gitStamp(p.root)) { units.insert(p.root) }
            }
            let outer = units.sorted { $0.count < $1.count }.reduce(into: [String]()) { out, u in
                if !out.contains(where: { holds($0, u) }) { out.append(u) }
            }
            walks += outer.map { WalkAt(root: root, path: $0) }
            let again = tree.hits.filter { h in outer.contains { holds($0, h.path) } }
            for h in untouched(again, changes: changes) { unchanged[h.path] = h }
            kept.append(
                Tree(
                    root: root, id: tree.id,
                    hits: tree.hits.filter { h in !outer.contains { holds($0, h.path) } },
                    projects: tree.projects.filter { p in !outer.contains { holds($0, p.root) } }))
        }
        return Partial(full: full, kept: kept, walks: walks, unchanged: unchanged)
    }

    /// The saved build folders whose content check still holds: checked whole (not `unknown`), with no changed folder at
    /// or below them, none above their parent, and no folder at or above them the journal could not itemize. The folder itself is compared by
    /// `stamp` when it is judged again, so one replaced or moved in its place is read again.
    static func untouched(_ hits: [HitRecord], changes: JournalChanges) -> [HitRecord] {
        let candidates = hits.filter { $0.stamp != nil && $0.unknown == nil }
        guard !candidates.isEmpty else { return [] }
        let paths = Set(candidates.map(\.path))
        var touched = Set<String>()
        // A change at or below a folder: walk up from each changed folder.
        for event in changes.folders.union(changes.rescan) {
            var p = event
            while !p.isEmpty, p != "/" {
                if paths.contains(p) { touched.insert(p) }
                p = (p as NSString).deletingLastPathComponent
            }
        }
        return candidates.filter { h in
            if touched.contains(h.path) { return false }
            var p = h.path
            while !p.isEmpty, p != "/" {
                if changes.rescan.contains(p) { return false }
                p = (p as NSString).deletingLastPathComponent
            }
            // A folder above its project that changed may have been moved away and back, with edits made under the other
            // path: the build folder's own stamp stays the same. Its parent's change is a rename of the folder itself,
            // which the stamp catches.
            var above = ((h.path as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent
            while !above.isEmpty {
                if changes.folders.contains(above) { return false }
                if above == "/" { break }
                above = (above as NSString).deletingLastPathComponent
            }
            return true
        }
    }

    /// What identifies a folder and any change to its own entry: device, inode and change time. Nil when it cannot be
    /// read.
    static func folderStamp(_ path: String) -> String? {
        var st = stat()
        guard lstat(path, &st) == 0 else { return nil }
        return "\(st.st_dev):\(st.st_ino):\(st.st_ctimespec.tv_sec).\(st.st_ctimespec.tv_nsec)"
    }

    /// Hits and git facts for the folders `schedule` still has to see.
    static func refresh(
        _ walks: [WalkAt], rules: [Rule], config: ExpansionConfig, options: ScanOptions, isolated: Bool,
        unchanged: [String: HitRecord] = [:], progress: (@Sendable (ScanProgress) -> Void)? = nil
    ) -> Search {
        let fp = rulesFingerprint(rules)
        let env = envStamp(isolated: isolated)
        guard !walks.isEmpty, !rules.isEmpty else {
            return Search(candidates: [], cache: Cache(rules: fp, depth: config.maxDepth, env: env))
        }
        let matcher = ArtifactMatcher(rules)
        var hits: [Hit] = []
        for w in walks { hits += walk(entry: w.path, root: w.root, matcher: matcher, maxDepth: config.maxDepth) }
        // Projects are judged on the hits found here only: a known project with a change is walked whole.
        let judged = judgeSaved(
            hits, runner: isolated ? .none : config.runner, options: options, unchanged: unchanged, progress: progress)
        let roots = Array(Set(walks.map(\.root))).sorted()
        return pack(hits: hits, judged: judged, roots: roots, rules: fp, depth: config.maxDepth, env: env)
    }

    static func mergedCache(kept: [Tree], partial: [Tree], full: [Tree], rules: String, depth: Int, env: String) -> Cache {
        var by = Dictionary(kept.map { ($0.root, $0) }, uniquingKeysWith: { a, _ in a })
        for t in partial {
            guard var b = by[t.root] else { continue }
            b.hits += t.hits
            b.projects += t.projects
            by[t.root] = b
        }
        for t in full { by[t.root] = t }
        return Cache(rules: rules, depth: depth, env: env, trees: by.values.sorted { $0.root < $1.root })
    }

    private static func pack(hits: [Hit], judged: Judged, roots: [String], rules: String, depth: Int, env: String) -> Search {
        var hitsByRoot: [String: [HitRecord]] = [:]
        for (hit, saved) in zip(hits, judged.saved) {
            if let saved { hitsByRoot[hit.root, default: []].append(saved) }
        }
        var projectsByRoot: [String: [ProjectRecord]] = [:]
        for p in judged.projects {
            guard let root = roots.first(where: { p.root == $0 || p.root.hasPrefix($0 + "/") }) else { continue }
            projectsByRoot[root, default: []].append(p)
        }
        let trees = roots.map { Tree(root: $0, id: rootID($0), hits: hitsByRoot[$0] ?? [], projects: projectsByRoot[$0] ?? []) }
        return Search(candidates: judged.candidates, cache: Cache(rules: rules, depth: depth, env: env, trees: trees))
    }

    static func rootID(_ path: String) -> String {
        var st = stat()
        guard stat(path, &st) == 0 else { return "" }
        return "\(st.st_dev):\(st.st_ino)"
    }

    /// Size and change time of each file, "-" when missing.
    private static func fileStamp(_ paths: [String]) -> String {
        paths.map { p -> String in
            var st = stat()
            guard stat(p, &st) == 0 else { return "-" }
            return "\(st.st_size):\(st.st_mtimespec.tv_sec).\(st.st_mtimespec.tv_nsec):\(st.st_ctimespec.tv_sec).\(st.st_ctimespec.tv_nsec)"
        }.joined(separator: " ")
    }

    /// The files of `repo`'s git directory that `status`, `check-ignore` and `ls-files` read. A
    /// worktree or submodule keeps them outside the project (`.git` is a file naming the place).
    static func gitStamp(_ repo: String) -> String {
        Dataless.offline { readGitStamp(repo) }
    }

    private static func readGitStamp(_ repo: String) -> String {
        let dotGit = repo + "/.git"
        var gitDir = dotGit
        if !Paths.isDir(dotGit) {
            guard let text = try? String(contentsOfFile: dotGit, encoding: .utf8), text.hasPrefix("gitdir:") else { return "?" }
            let named = text.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespacesAndNewlines)
            gitDir = named.hasPrefix("/") ? named : repo + "/" + named
        }
        var common = gitDir
        if let text = try? String(contentsOfFile: gitDir + "/commondir", encoding: .utf8) {
            let named = text.trimmingCharacters(in: .whitespacesAndNewlines)
            common = named.hasPrefix("/") ? named : gitDir + "/" + named
        }
        return gitDir + " "
            + fileStamp([gitDir + "/index", gitDir + "/HEAD", gitDir + "/logs/HEAD", common + "/info/exclude", common + "/config"])
    }

    /// Git settings that hold for every project: the user's config and global ignore files. Isolated
    /// runs never ask git, so their answers are not a normal scan's.
    static func envStamp(isolated: Bool) -> String {
        let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
        let xdg = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"] ?? home + "/.config"
        return (isolated ? "isolated " : "")
            + fileStamp([
                home + "/.gitconfig", xdg + "/git/config", xdg + "/git/ignore", home + "/.gitignore", home + "/.gitignore_global",
                "/etc/gitconfig",
            ])
    }

    static func rulesFingerprint(_ rules: [Rule]) -> String {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        func add(_ s: String) {
            for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
            h = (h ^ 0x1f) &* 0x100_0000_01b3
        }
        func addAll(_ xs: [String]?) { (xs ?? []).forEach(add) }
        for r in rules where r.kind == .artifact {
            add(r.id); add(r.name); add(r.bucket); add(r.group ?? ""); add(r.cost.rawValue)
            add(r.tier?.rawValue ?? ""); add(r.rebuild ?? "")
            add("\(r.warm_days ?? -1) \(r.idle_days ?? -1) \(r.min_age_days ?? -1) \(r.min_bytes ?? -1)")
            add(r.ignored == true ? "1" : "0")
            (r.running_apps ?? []).forEach(add)
            addAll(r.names); addAll(r.parent_any); addAll(r.parent_all); addAll(r.parent_none)
            addAll(r.children_any); addAll(r.children_all); addAll(r.children_none)
            addAll(r.path_contains); addAll(r.path_excludes)
            for (k, v) in (r.contains ?? [:]).sorted(by: { $0.key < $1.key }) { add(k); add(v) }
        }
        return String(h, radix: 16)
    }
}

/// One walk below a project root. `entry` is the whole decision for one folder, so a walk that
/// starts lower (`Artifacts.walk(entry:)`) decides exactly as a walk from the root.
private struct ArtifactWalk {
    let matcher: ArtifactMatcher
    let maxDepth: Int
    let root: String
    let dev: dev_t
    var hits: [Artifacts.Hit] = []

    mutating func visit(_ dir: String, _ entries: [DirEntry], _ depth: Int, _ repo: String?) {
        let names = entries.map(\.name)
        let repo = names.contains(".git") ? dir : repo
        for e in entries { entry(e, in: dir, names: names, depth: depth, repo: repo) }
    }

    /// `repo` already counts `dir` itself.
    mutating func entry(_ e: DirEntry, in dir: String, names: [String], depth: Int, repo: String?) {
        if case .walk(let kids)? = decide(e, in: dir, names: names, depth: depth, repo: repo) {
            visit(dir + "/" + e.name, kids, depth + 1, repo)
        }
    }

    /// The contents of `e` when the walk would go into it, nil when it would not (or it is a hit).
    func descend(_ e: DirEntry, in dir: String, names: [String], depth: Int) -> [DirEntry]? {
        var probe = self
        if case .walk(let kids)? = probe.decide(e, in: dir, names: names, depth: depth, repo: nil) { return kids }
        return nil
    }

    private enum Step { case walk([DirEntry]) }

    private mutating func decide(_ e: DirEntry, in dir: String, names: [String], depth: Int, repo: String?) -> Step? {
        guard e.isDir, !e.isSymlink, e.name != ".git" else { return nil }
        let path = dir + "/" + e.name
        let level = depth + 1
        let candidates = matcher.candidates(for: e.name)
        var childEntries: [DirEntry]?
        if !candidates.isEmpty {
            // Unlisted (in iCloud, no access): its children are unknown, so a rule that asks for none
            // of some name must not match it.
            guard let kids = Dir.read(path) else { return nil }
            childEntries = kids
            let kidNames = kids.map(\.name)
            if let rule = matcher.firstMatch(candidates, path: path, parent: names, children: kidNames) {
                hits.append(Artifacts.Hit(path: path, rule: rule, root: root, repo: repo, nestedRepo: kidNames.contains(".git")))
                return nil
            }
        }
        guard level < maxDepth else { return nil }
        // Hidden folders are tool state (`.cache`, `.idea`), not projects. A build folder with a
        // hidden name (`.venv`, `.build`) was matched above and never gets here.
        if e.name.hasPrefix(".") { return nil }
        var cst = stat()
        guard lstat(path, &cst) == 0, cst.st_dev == dev else { return nil }
        return .walk(childEntries ?? Dir.read(path) ?? [])
    }
}

// MARK: - Matching

struct ArtifactMatcher: Sendable {
    let rules: [Rule]
    private let exact: [String: [Int]]
    private let patterned: [Int]

    init(_ all: [Rule]) {
        let rules = all.filter { $0.kind == .artifact }
        var exact: [String: [Int]] = [:], patterned: [Int] = []
        for (i, r) in rules.enumerated() {
            var hasPattern = false
            for n in r.names ?? [] {
                if Paths.hasGlob(n) { hasPattern = true } else { exact[n, default: []].append(i) }
            }
            if hasPattern { patterned.append(i) }
        }
        self.rules = rules
        self.exact = exact
        self.patterned = patterned
    }

    func candidates(for name: String) -> [Int] {
        var out = exact[name] ?? []
        for i in patterned where rules[i].names!.contains(where: { Self.fnmatches($0, name) }) { out.append(i) }
        return out.count > 1 ? Array(Set(out)).sorted() : out
    }

    func firstMatch(_ candidates: [Int], path: String, parent: [String], children: [String]) -> Rule? {
        let name = (path as NSString).lastPathComponent
        return candidates.lazy.map { rules[$0] }.first { Self.matches($0, name: name, path: path, parent: parent, children: children) }
    }

    static func fnmatches(_ pattern: String, _ name: String) -> Bool { fnmatch(pattern, name, 0) == 0 }
    private static func any(_ pats: [String], _ names: [String]) -> Bool {
        pats.contains { p in names.contains { fnmatches(p, $0) } }
    }
    private static func all(_ pats: [String], _ names: [String]) -> Bool {
        pats.allSatisfy { p in names.contains { fnmatches(p, $0) } }
    }

    /// Whether a folder of this name, at this path, with these neighbours and contents is the rule's.
    static func matches(_ r: Rule, name: String, path: String, parent: [String], children: [String]) -> Bool {
        guard r.kind == .artifact, (r.names ?? []).contains(where: { fnmatches($0, name) }) else { return false }
        if let p = r.parent_any, !p.isEmpty, !any(p, parent) { return false }
        if let p = r.parent_all, !p.isEmpty, !all(p, parent) { return false }
        if let p = r.parent_none, !p.isEmpty, any(p, parent) { return false }
        if let c = r.children_any, !c.isEmpty, !any(c, children) { return false }
        if let c = r.children_all, !c.isEmpty, !all(c, children) { return false }
        if let c = r.children_none, !c.isEmpty, any(c, children) { return false }
        if let c = r.path_contains, !c.isEmpty, !c.contains(where: { path.contains($0) }) { return false }
        if let c = r.path_excludes, c.contains(where: { path.contains($0) }) { return false }
        for (file, prefix) in r.contains ?? [:] where !fileStarts(path + "/" + file, with: prefix) { return false }
        return true
    }

    /// The file exists, is not a link, and begins with `prefix` (read only that far).
    static func fileStarts(_ path: String, with prefix: String) -> Bool {
        Dataless.offline {
            var st = stat()
            guard lstat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, let h = FileHandle(forReadingAtPath: path) else {
                return false
            }
            defer { try? h.close() }
            let want = Array(prefix.utf8)
            guard let d = try? h.read(upToCount: want.count) else { return false }
            return Array(d) == want
        }
    }
}

// MARK: - Git

/// The few things artifact rules ask of git. Every call is bounded and read-only; nil means git
/// could not say, and callers then keep the folder.
struct Git: Sendable {
    /// Runs `git` with `--no-optional-locks` added: a `git status` may otherwise rewrite `.git/index`, and that write
    /// would look like the user working in the project, so the next check would hold the folder. Other commands pass as given.
    /// `git status` is not run at all in a repository that could make it start a program (`GitTrust`): git "could not say".
    let runner: CommandRunner
    var timeout: TimeInterval = 15

    init(runner: CommandRunner, timeout: TimeInterval = 15) {
        self.runner = CommandRunner { argv, timeout in
            guard argv.first == "git" else { return runner.run(argv, timeout) }
            let ask: ([String]) -> CommandResult? = { runner.run(["git", "--no-optional-locks"] + $0, timeout) }
            let args = Array(argv.dropFirst())
            if GitTrust.readsFiles(args) {
                guard let repo = GitTrust.folder(args), GitTrust.runsNothing(repo, ask: ask) else { return nil }
            }
            return ask(args)
        }
        self.timeout = timeout
    }

    func run(_ repo: String, _ args: [String]) -> CommandResult? {
        runner.run(["git", "-C", repo, "-c", "core.fsmonitor=false"] + args, timeout)
    }

    /// How many changed or new files the working tree has, not counting untracked folders that
    /// are one of `ignoringUntracked` (the build folders themselves, when no `.gitignore` names them).
    func dirtyFiles(_ repo: String, ignoringUntracked: [String]) -> Int? {
        guard let r = run(repo, ["status", "--porcelain=v1", "-z", "--untracked-files=normal"]), r.status == 0 else { return nil }
        let skip = ignoringUntracked.map { $0.trimmingSuffix("/") }
        var n = 0
        for entry in r.output.split(separator: "\0", omittingEmptySubsequences: true) {
            if entry.hasPrefix("?? ") {
                let p = String(entry.dropFirst(3)).trimmingSuffix("/")
                if skip.contains(where: { p == $0 || p.hasPrefix($0 + "/") }) { continue }
            }
            n += 1
        }
        return n
    }

    func isIgnored(_ repo: String, _ path: String) -> Bool? {
        guard let r = run(repo, ["check-ignore", "-q", "--", path]) else { return nil }
        switch r.status {
        case 0: return true
        case 1: return false
        default: return nil
        }
    }

    /// A pathspec for one path, matched whatever its case. macOS volumes ignore case, so the index can
    /// say `Build/keep.c` for the folder that is `build` on disk; a case-sensitive pathspec would miss it
    /// and the folder would look untracked. On a volume that minds case this can only say "tracked" for
    /// a folder that is not, which keeps it.
    static func pathspec(_ rel: String) -> String { ":(literal,icase)" + rel }

    /// `hasTrackedFiles` for many folders with one `git` each 100: starting it once per folder was most
    /// of a rescan. When git refuses a batch (one folder in a submodule fails them all), it answers for
    /// none, and the caller asks about each on its own.
    func trackedFolders(_ repo: String, _ rels: [String]) -> [String: Bool] {
        var out: [String: Bool] = [:]
        for start in stride(from: 0, to: rels.count, by: 100) {
            let batch = rels[start..<min(start + 100, rels.count)]
            guard let r = run(repo, ["ls-files", "-z", "--cached", "--"] + batch.map(Self.pathspec)), r.status == 0 else { continue }
            // Matched like the pathspec, whatever the case.
            let wanted = Dictionary(grouping: batch, by: { $0.lowercased() })
            var found = Set<String>(), understood = true
            for file in r.output.split(separator: "\0") {
                // The file itself (a tracked link with the folder's name), or any folder above it.
                var p = String(file).lowercased(), known = false
                while true {
                    if let rels = wanted[p] { found.formUnion(rels); known = true }
                    guard let slash = p.lastIndex(of: "/") else { break }
                    p = String(p[..<slash])
                }
                if !known { understood = false }
            }
            // A tracked file that belongs to none of them: do not guess whose it is.
            guard understood else { continue }
            for rel in batch { out[rel] = found.contains(rel) }
        }
        return out
    }

    func hasTrackedFiles(_ repo: String, _ rel: String) -> Bool? {
        guard let r = run(repo, ["ls-files", "-z", "--cached", "--", Self.pathspec(rel)]), r.status == 0 else { return nil }
        return !r.output.isEmpty
    }
}
