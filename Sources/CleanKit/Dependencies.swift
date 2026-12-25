// Unused project dependencies: installed packages (`node_modules` and the like) in projects
// nobody has worked on for a while. A group of its own; the one-click
// clean takes only what `OldProjects` allows on top of this check. Read-only: it finds, checks and measures, nothing more.
import Darwin
import Dispatch
import Foundation

public enum PackageManager: String, Codable, Sendable, CaseIterable {
    case npm, pnpm, yarn, bun, uv, poetry, pipenv, pdm, cocoapods, composer
}

/// A project whose installed dependencies can go and come back with one command.
public struct DependencyProject: Codable, Sendable, Identifiable, Equatable {
    /// One folder can hold two projects (`package-lock.json` and `uv.lock`): the manager tells them apart.
    public var id: String { root + "\u{0}" + manager.rawValue }
    public var name: String
    /// Where the lockfile is and the restore command runs.
    public var root: String
    public var folders: [String]
    public var manager: PackageManager
    public var lockfile: String
    public var restore: String
    /// Newest edit or git activity in the project, seconds since 1970. 0 when nothing dates it.
    public var lastActivity: Int64
    public var ageDays: Int
    public var sizeOnDisk: UInt64
    /// What removing only this project's folders frees. Often little: the data is shared.
    public var freesAlone: UInt64
    public var files: UInt64
    public var checked: [String]
}

public struct DependencySkip: Codable, Sendable, Equatable {
    public var path: String
    public var reason: String
}

public struct DependencyCache: Codable, Sendable, Equatable {
    public var path: String
    /// Bytes of the offered folders' data that the cache also holds.
    public var sharedBytes: UInt64
    public var freesAlone: UInt64
}

public struct DependencyReport: Codable, Sendable {
    public var version = 1
    public var scannedAt: Int64
    public var seconds: Double
    public var unusedDays: Int
    /// The group's own check, in plain words. It is not a tier and changes none.
    public var check: String
    public var projects: [DependencyProject]
    public var skipped: [DependencySkip]
    public var freed: UInt64
    public var sizeOnDisk: UInt64
    /// What `du` adds up for them: every clone counted in full.
    public var duBytes: UInt64
    /// `sizeOnDisk - freed`: held by copies elsewhere (projects in use, package caches).
    public var heldElsewhere: UInt64
    public var caches: [DependencyCache]
    /// Bytes of the offered folders' data freed when those caches go too: `freed`, plus what
    /// only the caches still hold. The caches' other data is not in it. nil when no cache holds
    /// any, or the caches were not read (`cacheNote` says why).
    public var freedWithCaches: UInt64?
    public var cacheNote: String?
    /// Every dependency folder found, offered or not, measured as one set. Only when asked for.
    public var everything: DependencyTotals?
    public var errors: UInt64
}

public struct DependencyTotals: Codable, Sendable, Equatable {
    public var folders: Int
    public var freed: UInt64
    public var sizeOnDisk: UInt64
    public var duBytes: UInt64
    public var seconds: Double
}

public struct RunningProcess: Sendable, Equatable {
    public var pid: Int32
    public var name: String
    public var cwd: String
    public init(pid: Int32, name: String, cwd: String) {
        self.pid = pid
        self.name = name
        self.cwd = cwd
    }
}

public struct DependencyGroup: Sendable {
    public var config: ExpansionConfig
    public var now = Int64(Date().timeIntervalSince1970)
    public var unusedDays = 14
    /// What the user chose never to see. nil reads `ignore.json` in the home folder.
    public var ignore: IgnoreList?
    public var home = Paths.home
    public var isolated = Paths.isolated
    /// Package caches that may hold the same data. nil uses `Dependencies.defaultCaches`, and
    /// then only those of the package managers of the offered projects.
    public var caches: [String]?
    /// Reading a cache in full is the slow part (seconds for a 20 GB cache), so caches are read
    /// only when at least this many bytes of the offered folders are held outside them.
    public var cachesFrom: UInt64 = 64 << 20
    /// Also measure every dependency folder found, offered or not (slow; to compare with `du`).
    public var measureEverything = false
    /// Running processes. nil reads them from the system (never when isolated).
    public var processes: (@Sendable () -> [RunningProcess]?)?
    /// At most this many entries are read in a project to date its last edit; a project that needs more
    /// is left out.
    var editEntries = Dependencies.editEntries

    public init(config: ExpansionConfig = .init()) { self.config = config }

    public static func check(days: Int) -> String {
        "Offered: a dependency folder whose project had no edit and no git activity for \(days) days, with a lockfile "
            + "that recreates it. Left out: a project whose last edit cannot be dated, a lockfile with uncommitted changes, "
            + "a process running in the project, a folder git tracks, a folder holding a .git, a manifest or a keypair file "
            + "in its top levels, a link to a package that is not surely inside the project, and a folder changed after its "
            + "install. A folder with no install marker to compare its files with is left out too: for now that is bun, "
            + "Yarn 2 and later, Composer, Python environments and workspaces other than npm's (an npm workspace "
            + "package's folder is compared with the marker at the workspace root). So is a project that holds an "
            + "Xcode project, which builds outside it, unless its build folder in Xcode's DerivedData dates it (a build "
            + "made with `xcodebuild -derivedDataPath` somewhere else cannot be seen), and Pods whose Podfile reads from "
            + "node_modules (React Native). A file written in a build folder or a build tool's cache counts as "
            + "an edit. An npm folder installed in steps is left out, and so is a folder with the markers of two package "
            + "managers. The limit: files you changed by hand inside these folders go to the Trash with them, and a "
            + "reinstall does not bring those changes back; Undo and the Trash do, until the Trash is emptied. "
            + "Uncommitted source changes alone do not hide a project: removing its dependencies cannot lose them. This is "
            + "the group's own check; it sets no tier. Clean counts these folders only for an old project: untouched for "
            + "\(OldProjects.days) days and not open."
    }

    public func report() -> DependencyReport {
        let start = Date()
        let trace = Trace()
        let roots = config.existingRoots(home: home, isolated: isolated)
        var hits: [Dependencies.Hit] = []
        for root in roots { hits += Dependencies.find(root: root, maxDepth: config.maxDepth) }
        trace.mark("deps: find \(hits.count) folders")
        let ignore = ignore ?? IgnoreList.load(home: home)
        var skipped: [DependencySkip] = []
        // Hidden by the user: not shown at all. A folder holding a hidden path is kept and said so.
        hits = hits.filter { h in
            if ignore.hides(path: h.path) { return false }
            if let why = ignore.damagedRefusal {
                skipped.append(DependencySkip(path: h.path, reason: why))
                return false
            }
            if let kept = ignore.holds(path: h.path) {
                skipped.append(DependencySkip(path: h.path, reason: IgnoreList.holding(kept)))
                return false
            }
            return true
        }

        var plans: [String: Dependencies.Plan] = [:]
        for h in hits {
            guard let lock = Dependencies.lock(for: h) else {
                skipped.append(DependencySkip(path: h.path, reason: "no lockfile next to it: nothing could bring it back"))
                continue
            }
            let key = lock.root + "\u{1}" + lock.manager.rawValue
            plans[key, default: Dependencies.Plan(lock: lock, repo: h.repo)].hits.append(h)
        }
        let all = plans.keys.sorted().compactMap { plans[$0] }

        // Per-project facts, in parallel: `git status` and the look into each folder are the slow part.
        let git = Git(runner: isolated ? .none : config.runner)
        let running = isolated ? [] : (processes ?? Processes.workingDirectoriesOrNil)()
        let agents = LaunchAgentRefs.read(home: home)
        let dependencyFolders = Set(hits.map(\.path))
        let stores = Dependencies.storeRoots(home: home)
        let derivedData = Dependencies.derivedData(home: home)
        var verdicts = [Dependencies.Verdict?](repeating: nil, count: all.count)
        verdicts.withUnsafeMutableBufferPointer { out in
            let out = SendableBuffer(out)
            DispatchQueue.concurrentPerform(iterations: all.count) { i in
                out.value[i] = Dependencies.judge(
                    all[i], git: git, running: running, skipping: dependencyFolders, now: now, unusedDays: unusedDays,
                    editEntries: editEntries, stores: stores, agents: agents, derivedData: derivedData)
            }
        }
        trace.mark("deps: check \(all.count) projects")
        var offered: [(plan: Dependencies.Plan, verdict: Dependencies.Verdict)] = []
        for (plan, verdict) in zip(all, verdicts) {
            guard let verdict else { continue }
            if let why = verdict.skip {
                skipped += plan.hits.map { DependencySkip(path: $0.path, reason: why) }
            } else {
                offered.append((plan, verdict))
            }
        }

        // One walk over every offered folder and the caches: sharing is only visible together.
        let folders = offered.flatMap { $0.plan.hits.map(\.path) }
        let cachePaths = folders.isEmpty ? [] : cachePaths(for: Set(offered.map(\.plan.lock.manager)))
        let joint = Walker.measureTogether(folders, holders: cachePaths, holdersFrom: cachesFrom)
        var cacheNote: String?
        if !folders.isEmpty, joint.holders.isEmpty, joint.heldElsewhere > 0 {
            cacheNote =
                cachePaths.isEmpty
                ? "no package cache of these package managers was found"
                : "package caches were not read: less than \(cachesFrom >> 20) MB of this data is held elsewhere"
        }
        trace.mark("deps: measure \(folders.count) folders")
        var next = 0
        var projects: [DependencyProject] = offered.map { plan, verdict in
            let range = next..<(next + plan.hits.count)
            next = range.upperBound
            let lock = plan.lock
            return DependencyProject(
                name: Dependencies.name(of: lock.root, repo: plan.repo), root: lock.root, folders: plan.hits.map(\.path),
                manager: lock.manager, lockfile: lock.file, restore: Dependencies.restore(lock),
                lastActivity: verdict.activity, ageDays: verdict.activity > 0 ? Int(max(0, now - verdict.activity) / 86400) : 0,
                sizeOnDisk: joint.onDiskEach[range].reduce(0, +), freesAlone: joint.each[range].reduce(0) { $0 + $1.bytes },
                files: joint.each[range].reduce(0) { $0 + $1.files }, checked: verdict.checked)
        }
        projects.sort { ($0.sizeOnDisk, $1.root) > ($1.sizeOnDisk, $0.root) }
        var everything: DependencyTotals?
        if measureEverything {
            let t = Date()
            let m = Walker.measureTogether(hits.map(\.path))
            everything = DependencyTotals(
                folders: hits.count, freed: m.freed, sizeOnDisk: m.onDisk, duBytes: m.duBytes, seconds: Date().timeIntervalSince(t))
            trace.mark("deps: measure all \(hits.count) folders")
        }
        return DependencyReport(
            scannedAt: now, seconds: Date().timeIntervalSince(start), unusedDays: unusedDays, check: Self.check(days: unusedDays),
            projects: projects, skipped: skipped.sorted { $0.path < $1.path }, freed: joint.freed, sizeOnDisk: joint.onDisk,
            duBytes: joint.duBytes, heldElsewhere: joint.heldElsewhere,
            caches: joint.holders.filter { $0.shared > 0 }.map {
                DependencyCache(path: $0.path, sharedBytes: $0.shared, freesAlone: $0.alone.bytes)
            }, freedWithCaches: joint.freedWithHolders, cacheNote: cacheNote, everything: everything, errors: joint.errors)
    }

    /// The caches that exist, inside the home folder when isolated.
    func cachePaths(for managers: Set<PackageManager>) -> [String] {
        let wanted = caches ?? Dependencies.defaultCaches.filter { managers.contains($0.manager) }.map(\.path)
        return wanted.compactMap { raw in
            let p = raw == "~" || raw.hasPrefix("~/") ? home + raw.dropFirst(1) : raw
            if isolated && !p.hasPrefix(home + "/") { return nil }
            return Paths.isDir(p) ? p : nil
        }
    }
}

enum Dependencies {
    /// Stores that package managers link or clone installed files from. Caches that only keep
    /// archives (npm, Yarn classic, CocoaPods, Composer) share no blocks with a project.
    static let defaultCaches: [(path: String, manager: PackageManager)] = [
        ("~/.bun/install/cache", .bun), ("~/Library/pnpm/store", .pnpm), ("~/.local/share/pnpm/store", .pnpm),
        ("~/.pnpm-store", .pnpm), ("~/.yarn/berry/index", .yarn), ("~/.cache/uv", .uv),
    ]

    /// A kind of dependency folder: its name, what must sit beside and inside it, and the
    /// lockfiles that recreate it.
    struct Kind: Sendable {
        var beside: [String] = []
        var inside: [String] = []
        var locks: [(file: String, manager: PackageManager)]
    }

    static let kinds: [String: Kind] = [
        "node_modules": Kind(locks: [
            ("pnpm-lock.yaml", .pnpm), ("bun.lock", .bun), ("bun.lockb", .bun), ("yarn.lock", .yarn), ("package-lock.json", .npm),
            ("npm-shrinkwrap.json", .npm),
        ]),
        ".venv": Kind(
            inside: ["pyvenv.cfg"], locks: [("uv.lock", .uv), ("poetry.lock", .poetry), ("Pipfile.lock", .pipenv), ("pdm.lock", .pdm)]),
        "Pods": Kind(beside: ["Podfile"], locks: [("Podfile.lock", .cocoapods)]),
        "vendor": Kind(beside: ["composer.json"], inside: ["autoload.php"], locks: [("composer.lock", .composer)]),
    ]

    struct Hit: Sendable {
        var path: String
        var kind: String
        var repo: String?
        var parent: String { (path as NSString).deletingLastPathComponent }
    }

    /// Every dependency folder below `root`. A match ends the descent. Symlinks, other
    /// volumes and hidden folders (unless named like a dependency folder) are left alone.
    static func find(root: String, maxDepth: Int) -> [Hit] {
        var st = stat()
        guard stat(root, &st) == 0, let entries = Dir.read(root) else { return [] }
        let dev = st.st_dev
        var hits: [Hit] = []
        func visit(_ dir: String, _ entries: [DirEntry], _ depth: Int, _ repo: String?) {
            let names = Set(entries.map(\.name))
            let repo = names.contains(".git") ? dir : repo
            for e in entries where e.isDir && !e.isSymlink && e.name != ".git" {
                let path = dir + "/" + e.name
                var kids: [DirEntry]?
                if let kind = kinds[e.name], kind.beside.allSatisfy(names.contains) {
                    kids = Dir.read(path) ?? []
                    let inside = Set((kids ?? []).map(\.name))
                    if kind.inside.allSatisfy(inside.contains) {
                        hits.append(Hit(path: path, kind: e.name, repo: repo))
                        continue
                    }
                }
                guard depth + 1 < maxDepth, !e.name.hasPrefix(".") else { continue }
                var cst = stat()
                guard lstat(path, &cst) == 0, cst.st_dev == dev else { continue }
                visit(path, kids ?? Dir.read(path) ?? [], depth + 1, repo)
            }
        }
        visit(root, entries, 0, nil)
        return hits
    }

    // MARK: Lockfiles

    struct Lock: Sendable, Equatable {
        var root: String
        var file: String
        var manager: PackageManager
    }

    /// The lockfile that recreates a folder: next to it, or for a package of a workspace, at
    /// the workspace root above it (inside the same repository). nil when there is none.
    static func lock(for hit: Hit) -> Lock? {
        guard let kind = kinds[hit.kind] else { return nil }
        if let l = lock(in: hit.parent, kind) { return l }
        guard hit.kind == "node_modules", let repo = hit.repo, Paths.exists(hit.parent + "/package.json") else { return nil }
        var dir = hit.parent
        while dir != repo, dir.hasPrefix(repo + "/") {
            dir = (dir as NSString).deletingLastPathComponent
            if let l = lock(in: dir, kind) { return isWorkspaceRoot(dir) ? l : nil }
        }
        return nil
    }

    static func lock(in dir: String, _ kind: Kind) -> Lock? {
        let found = kind.locks.filter { Paths.exists(dir + "/" + $0.file) }
        guard var pick = found.first else { return nil }
        if Set(found.map(\.manager)).count > 1 {
            // Two managers left a lockfile: the one package.json names, else the newest file.
            let named = packageManager(dir).flatMap { n in found.first { $0.manager.rawValue == n } }
            pick = named ?? found.max { (Dir.mtime(dir + "/" + $0.file) ?? 0) < (Dir.mtime(dir + "/" + $1.file) ?? 0) } ?? pick
        }
        return Lock(root: dir, file: pick.file, manager: pick.manager)
    }

    static func packageJSON(_ dir: String) -> [String: Any]? {
        guard let data = FileManager.default.contents(atPath: dir + "/package.json") else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// `"packageManager": "pnpm@9.1.0"` gives ("pnpm", 9).
    static func packageManagerField(_ dir: String) -> (name: String, major: Int?)? {
        guard let field = packageJSON(dir)?["packageManager"] as? String else { return nil }
        let parts = field.split(separator: "@", maxSplits: 1)
        guard let name = parts.first, !name.isEmpty else { return nil }
        return (String(name), parts.count > 1 ? Int(parts[1].prefix { $0.isNumber }) : nil)
    }

    static func packageManager(_ dir: String) -> String? { packageManagerField(dir)?.name }

    static func isWorkspaceRoot(_ dir: String) -> Bool {
        Paths.exists(dir + "/pnpm-workspace.yaml") || packageJSON(dir)?["workspaces"] != nil
    }

    /// The command that recreates the folders from the lockfile, without changing the lockfile.
    static func command(_ lock: Lock) -> String {
        switch lock.manager {
        case .npm: return "npm ci"
        case .pnpm: return "pnpm install --frozen-lockfile"
        case .bun: return "bun install --frozen-lockfile"
        case .yarn:
            // Yarn 2 and later renamed the flag; they leave a `.yarnrc.yml`.
            let field = packageManagerField(lock.root)
            let modern = field?.name == "yarn" ? (field?.major ?? 1) >= 2 : Paths.exists(lock.root + "/.yarnrc.yml")
            return modern ? "yarn install --immutable" : "yarn install --frozen-lockfile"
        case .uv: return "uv sync --frozen"
        // Both make the environment elsewhere unless told to keep it in the project.
        case .poetry: return "POETRY_VIRTUALENVS_IN_PROJECT=true poetry install"
        // `--dev`: the develop packages too, as `pipenv install --dev` put them there.
        case .pipenv: return "PIPENV_VENV_IN_PROJECT=1 pipenv sync --dev"
        case .pdm: return "pdm sync"
        case .cocoapods: return "pod install"
        case .composer: return "composer install"
        }
    }

    static func restore(_ lock: Lock) -> String { "cd \(shellQuoted(lock.root)) && \(command(lock))" }

    static func shellQuoted(_ s: String) -> String {
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "/._-+@"))
        let plain = s.unicodeScalars.allSatisfy { $0.isASCII && safe.contains($0) }
        return plain && !s.isEmpty ? s : "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// "shop" for a repository or a lone project, "shop/apps/web" for a project inside one.
    static func name(of root: String, repo: String?) -> String {
        guard let repo, root == repo || root.hasPrefix(repo + "/") else { return (root as NSString).lastPathComponent }
        return Artifacts.relative(root, to: (repo as NSString).deletingLastPathComponent)
    }

    // MARK: Judging

    struct Plan: Sendable {
        var lock: Lock
        var repo: String?
        var hits: [Hit] = []
        /// Where activity is looked for: the repository, or the project folder without one.
        var project: String { repo ?? lock.root }
    }

    struct Verdict: Sendable {
        var skip: String?
        var activity: Int64 = 0
        var checked: [String] = []
    }

    /// Shells and terminal multiplexers: one working in a project is a terminal open in it, and that holds the project as a
    /// running program does (priorities 11e). Only the words differ.
    static let terminals: Set<String> = ["zsh", "bash", "sh", "fish", "dash", "ksh", "tcsh", "csh", "nu", "login", "tmux", "screen"]

    /// Why a project with `p` working in it stays: "a terminal is open in shop", "node is running in shop (pid 12)".
    static func busy(_ p: RunningProcess, in name: String) -> String {
        terminals.contains(p.name) ? "a terminal is open in \(name)" : "\(p.name) is running in \(name) (pid \(p.pid))"
    }

    static func judge(
        _ plan: Plan, git: Git, running: [RunningProcess]?, skipping: Set<String>, now: Int64, unusedDays: Int,
        editEntries: Int = editEntries, stores: [String] = [], agents: [(path: String, by: String)]? = [],
        derivedData: String? = nil
    ) -> Verdict {
        var v = Verdict()
        let name = (plan.project as NSString).lastPathComponent
        let skip = { (why: String) -> Verdict in
            v.skip = why
            return v
        }
        // Cheapest first; the look into each folder is last.
        let recent = now - Int64(unusedDays) * 86400
        switch activity(plan.project, skipping: skipping, recent: recent, maxEntries: editEntries, derivedData: derivedData) {
        case .tooMany: return skip("\(name) has too many files to tell when it was last edited")
        case .unreadable(let dir):
            let what = dir == plan.project ? name : "\(Artifacts.relative(dir, to: plan.project)) in \(name)"
            return skip("\(what) could not be read, so its last edit is unknown")
        case .builtElsewhere(let xcode) where xcode.hasSuffix("/WorkspaceSettings.xcsettings"):
            return skip(
                "the Xcode settings of \(name) (\(Artifacts.relative(xcode, to: plan.project))) build it outside DerivedData, "
                    + "so its last use is not known")
        case .builtElsewhere(let xcode):
            return skip(
                "\(name) holds an Xcode project (\(Artifacts.relative(xcode, to: plan.project))): Xcode builds outside the project, "
                    + "so its last use is not known (no Xcode build folder of it in DerivedData dates it)")
        case .at(let t): v.activity = t
        }
        guard v.activity > 0 else { return skip("nothing in \(name) shows when it was last used") }
        let age = max(0, now - v.activity)
        if v.activity > recent { return skip("you worked in \(name) \(Scanner.span(age)) ago") }
        v.checked.append("no edit and no git activity in \(name) for \(age / 86400) days")

        let real = Paths.resolved(plan.project)
        let me = getpid()
        guard let running else { return skip(Processes.unreadable) }
        if let p = running.first(where: { $0.pid != me && IgnoreList.inside($0.cwd, real) }) { return skip(busy(p, in: name)) }
        v.checked.append("no process is running in the project")
        // A LaunchAgent has no process while it waits for its next start.
        guard let agents else { return skip(LaunchAgentRefs.unreadable) }
        if let a = LaunchAgentRefs.first(in: agents, inside: plan.project) { return skip("\(a.by) runs from \(name)") }
        v.checked.append("no login item (LaunchAgent) runs from the project")

        if let repo = plan.repo {
            guard let changed = changedTrackedFiles(repo, git: git) else { return skip("could not read the git state of \(name)") }
            let lockfile = Artifacts.relative(plan.lock.root + "/" + plan.lock.file, to: repo)
            if changed.contains(lockfile) { return skip("\(plan.lock.file) has uncommitted changes") }
            for h in plan.hits {
                switch git.hasTrackedFiles(repo, Artifacts.relative(h.path, to: repo)) {
                case true?: return skip("git tracks files in it")
                case nil: return skip("could not ask git whether it tracks files here")
                case false?: break
                }
            }
            let n = changed.count
            let dirty =
                n == 0 ? "" : " (\(n) uncommitted source change\(n == 1 ? "" : "s") cannot be lost by removing dependencies)"
            v.checked.append("git tracks nothing in it and \(plan.lock.file) has no uncommitted changes" + dirty)
        } else {
            v.checked.append("not in a git repository")
        }

        for h in plan.hits where h.kind == "Pods" {
            // React Native and Flutter: the Podfile loads scripts from node_modules, so `pod install` alone fails once
            // those are gone too.
            guard let podfile = try? String(contentsOfFile: h.parent + "/Podfile", encoding: .utf8) else {
                return skip("its Podfile could not be read")
            }
            // Old React Native names node_modules; newer React Native and Expo find it with `require.resolve`, from a package.json above.
            var dir = h.parent
            var npm = Paths.exists(dir + "/package.json")
            // Up past the project too: an `ios` folder without git of its own is a project of its own here.
            while !npm, dir.count > 1, dir != Paths.home {
                dir = (dir as NSString).deletingLastPathComponent
                npm = Paths.exists(dir + "/package.json")
            }
            if npm || podfile.contains("node_modules") || podfile.contains("require.resolve") {
                return skip("its Podfile reads from node_modules: pod install alone would not bring it back")
            }
        }
        for h in plan.hits {
            switch userWork(h.path, deep: h.kind == "vendor") {
            case .authored(let why)?: return skip("holds \(why): not only installed packages")
            case .unknown(let why)?: return skip("could not check it for your own work (\(why))")
            case .tagged(let name)?: return skip(KeepSafe.holdsTagged(name))
            case nil: break
            }
            let state = notAsInstalled(
                h.path, project: plan.project, manager: plan.lock.manager, stores: plan.lock.manager == .pnpm ? stores : [],
                workspace: workspaceMarker(h, plan.lock))
            switch state.evidence {
            case .authored(let why)?: return skip(why)
            case .unknown(let why)?: return skip("could not check it for your own work (\(why))")
            case .tagged(let name)?: return skip(KeepSafe.holdsTagged(name))
            case nil: break
            }
            // No marker (bun, Yarn 2 and later, Composer, a Python environment, a workspace
            // package's own folder): a file changed by hand in it looks like any installed file, and the
            // restore command would not bring that change back. One such folder leaves the project out.
            guard state.marker != nil else {
                let what = plan.hits.count == 1 ? "it" : Artifacts.relative(h.path, to: plan.project)
                return skip("\(what) has no install marker to compare its files with, so a change you made inside it could not be seen")
            }
        }
        // A dependency folder is too big to read in full, so this says what was read instead.
        v.checked.append(
            "no .git, manifest or keypair file in its top folder or in any package folder (not read deeper), no link to a "
                + "package outside the project, and no file changed after the install")
        if !datedByInstall.contains(plan.lock.manager) {
            // The limit of the marker check and what it costs, said where the project is offered.
            v.checked.append(
                "A file you changed by hand inside it before the last install would not be seen; it goes to the Trash with the "
                    + "folder and `\(command(plan.lock))` does not bring it back.")
        }
        v.checked.append("\(plan.lock.file) recreates it: \(command(plan.lock))")
        return v
    }

    /// Tracked files with uncommitted changes, relative to the repository. nil when git cannot say.
    static func changedTrackedFiles(_ repo: String, git: Git) -> Set<String>? {
        let argv = ["git", "-C", repo, "-c", "core.fsmonitor=false", "status", "--porcelain=v1", "-z", "--untracked-files=no"]
        guard let r = git.runner.run(argv, git.timeout), r.status == 0 else { return nil }
        var out = Set<String>()
        for entry in r.output.split(separator: "\0", omittingEmptySubsequences: true) {
            // "XY path"; the old name of a rename follows as an entry of its own, with no status.
            let chars = Array(entry.prefix(3))
            let hasStatus = chars.count == 3 && chars[2] == " " && entry.count > 3
            out.insert(String(hasStatus ? entry.dropFirst(3) : entry))
        }
        return out
    }

    /// Where a checkout keeps its git state: `.git`, or the folder a worktree's `.git` file names.
    static func gitDir(_ root: String) -> String? {
        let dot = root + "/.git"
        if Paths.isDir(dot) { return dot }
        guard let data = FileManager.default.contents(atPath: dot), let text = String(data: data.prefix(4096), encoding: .utf8),
            let line = text.split(separator: "\n").first(where: { $0.hasPrefix("gitdir:") })
        else { return nil }
        let target = line.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
        return target.hasPrefix("/") ? target : root + "/" + target
    }

    /// When a project was last edited, as far as a bounded look can tell.
    enum LastEdit: Equatable, Sendable {
        /// Seconds since 1970; 0 when nothing in it carries a date.
        case at(Int64)
        /// The look read its limit of entries without finding a recent edit.
        case tooMany
        /// This folder could not be read, so an edit in it would be missed.
        case unreadable(String)
        /// It holds this Xcode project. Xcode builds into DerivedData in the Library, so a build today
        /// leaves no date in the project.
        case builtElsewhere(String)
    }

    /// Entries read in one project to date it. A big monorepo without its dependencies is ~30k.
    static let editEntries = 200_000

    /// Folders an install writes: a date in them is not an edit. Build output (`build`, `dist`, `out`,
    /// `target`, `coverage`, `__pycache__`, `DerivedData`) and `vendor` are not here: a file written there
    /// today means the project was built or run today, and `packages/build/src` is someone's source.
    /// A `vendor` that is Composer's own dependency folder is left out by `skipping`.
    static let installed: Set<String> = ["node_modules", "bower_components", "jspm_packages", "Pods", "Carthage", "venv"]

    /// Hidden folders a build or a run writes, and hidden folders of the user's own work (CI workflows, editor
    /// and Storybook settings), read in full when dating a project. Others (`.git`) are not read: git touching
    /// them is not the project being used; git's own files are dated on their own.
    static let hiddenBuilds: Set<String> = [
        ".next", ".nuxt", ".output", ".turbo", ".gradle", ".parcel-cache", ".svelte-kit", ".angular",
        // Also written on every build or run: Expo, Dart and Flutter, SwiftPM, Vercel's build output, Astro,
        // Gatsby and Parcel 1 (`.cache`), Docusaurus.
        ".expo", ".dart_tool", ".build", ".vercel", ".astro", ".cache", ".docusaurus",
        // Nx, Wrangler, Serverless, SST, Firebase's emulators and deploys, React Router, the Android NDK.
        ".nx", ".wrangler", ".serverless", ".sst", ".firebase", ".react-router", ".cxx",
        // Written by hand: an edit there is work on the project.
        ".github", ".vscode", ".idea", ".storybook",
    ]

    /// Newest sign of use: git's own files (a commit, a checkout, a staged change) and files written
    /// in the project, build output included, leaving out dependency folders and hidden folders that
    /// are not build output. Stops as soon as it finds a sign newer than `recent`, which is answer enough.
    /// A project holding an Xcode project is dated by its Xcode build folders in `derivedData` too (`xcodeUse`); without
    /// one that dates it, it stays `.builtElsewhere`.
    static func activity(
        _ root: String, skipping: Set<String>, recent: Int64, maxEntries: Int = editEntries, derivedData: String? = nil
    ) -> LastEdit {
        var newest: Int64 = 0
        if let git = gitDir(root) {
            for f in ["index", "HEAD", "logs/HEAD"] { newest = max(newest, Dir.mtime(git + "/" + f) ?? 0) }
        }
        if newest > recent { return .at(newest) }
        var edit = lastFileEdit(root, skipping: skipping, recent: recent, maxEntries: maxEntries)
        if case .builtElsewhere = edit, let derivedData, let built = xcodeUse(root, derivedData: derivedData, recent: recent) {
            if built > recent { return .at(built) }
            edit = lastFileEdit(root, skipping: skipping, recent: recent, maxEntries: maxEntries, xcodeDated: true)
            newest = max(newest, built)
        }
        guard case .at(let t) = edit else { return edit }
        return .at(max(newest, t))
    }

    /// Xcode's build folder in the default place, or nil when Xcode is set to build somewhere else.
    static func derivedData(home: String) -> String? {
        let prefs = home + "/Library/Preferences/com.apple.dt.Xcode.plist"
        if Paths.exists(prefs) {
            guard let p = Plist.dictionary(at: prefs)
            else { return nil }
            if p["IDECustomDerivedDataLocation"] != nil || p["IDEDerivedDataLocationStyle"] != nil { return nil }
        }
        return home + "/Library/Developer/Xcode/DerivedData"
    }

    /// When Xcode last opened or built a project inside `project`: the newest write in each DerivedData folder whose
    /// `info.plist` names a workspace inside it, and the `LastAccessedDate` Xcode records there. nil when none names
    /// it, or anything could not be read (an `info.plist`, a folder, too many entries): then nothing dates it.
    static func xcodeUse(_ project: String, derivedData: String, recent: Int64, maxEntries: Int = editEntries) -> Int64? {
        guard let entries = Dir.read(derivedData) else { return nil }
        let roots = [project, Paths.resolved(project)].map(Paths.fold)
        // Xcode's own bundles in the project: a build folder for a workspace of that name that no longer exists may be
        // this project's, reached by a path that is gone.
        let bundles = xcodeBundles(project)
        var newest: Int64?
        for e in entries where e.isDir && !e.isSymlink && !e.name.hasPrefix(".") && !derivedDataShared.contains(e.name) {
            let dir = derivedData + "/" + e.name
            guard let info = Plist.dictionary(at: dir + "/info.plist"),
                let workspace = info["WorkspacePath"] as? String
            else { return nil }
            guard let real = Paths.real(workspace) else {
                if bundles.contains(Paths.fold((workspace as NSString).lastPathComponent)) { return nil }
                continue
            }
            guard [workspace, real].map(Paths.fold).contains(where: { w in roots.contains { IgnoreList.inside(w, $0) } }) else {
                continue
            }
            var t = Int64((info["LastAccessedDate"] as? Date)?.timeIntervalSince1970 ?? 0)
            guard let written = newestWrite(dir, recent: recent, maxEntries: maxEntries) else { return nil }
            t = max(t, written)
            newest = max(newest ?? 0, t)
        }
        return newest
    }

    /// What DerivedData shares between projects: no `info.plist`, no project (`Rules/poo/apple.toml`, xcode.derived-data).
    static let derivedDataShared: Set<String> = [
        "ModuleCache.noindex", "CompilationCache.noindex", "SDKExplicitPrecompiledModules", "SymbolCache.noindex",
        "SDKStatCaches.noindex", "PrecompiledHeaders",
    ]

    /// Names (folded) of the Xcode projects and workspaces in a project, at most four levels down.
    static func xcodeBundles(_ root: String) -> Set<String> {
        // A Swift package Xcode opened is its own workspace: the folder itself, or one holding `.swiftpm`.
        var out: Set<String> = [Paths.fold((root as NSString).lastPathComponent)]
        var stack = [(root, 0)]
        while let (dir, depth) = stack.popLast() {
            for e in Dir.read(dir) ?? [] where e.isDir && !e.isSymlink {
                if e.name.hasSuffix(".xcodeproj") || e.name.hasSuffix(".xcworkspace") {
                    out.insert(Paths.fold(e.name))
                } else if e.name == ".swiftpm" {
                    out.insert(Paths.fold((dir as NSString).lastPathComponent))
                } else if depth < 4, !e.name.hasPrefix("."), !installed.contains(e.name) {
                    stack.append((dir + "/" + e.name, depth + 1))
                }
            }
        }
        return out
    }

    /// Whether a `WorkspaceSettings.xcsettings` moves builds out of the default DerivedData. Unreadable counts as moved.
    static func movesBuilds(_ file: String) -> Bool {
        guard let p = Plist.dictionary(at: file)
        else { return true }
        if p["DerivedDataCustomLocation"] != nil { return true }
        if let style = p["DerivedDataLocationStyle"], style as? String != "Default" { return true }
        if let style = p["BuildLocationStyle"], style as? String != "UseAppPreferences" { return true }
        return false
    }

    /// The newest file write under `dir`, hidden folders included; stops once it passes `recent`. nil when a folder
    /// cannot be read or there are more than `maxEntries` entries.
    static func newestWrite(_ dir: String, recent: Int64, maxEntries: Int) -> Int64? {
        var newest: Int64 = 0, seen = 0
        var stack = [dir]
        while let d = stack.popLast() {
            guard let entries = Dir.readDated(d) else { return nil }
            seen += entries.count
            for e in entries where !e.isSymlink {
                if e.isDir { stack.append(d + "/" + e.name) } else { newest = max(newest, e.mtime) }
            }
            if newest > recent { return newest }
            if seen >= maxEntries, !stack.isEmpty { return nil }
        }
        return newest
    }

    /// Newest change to a file in the project, at any depth. Folder dates are left out on purpose: a
    /// folder's date changes when anything in it is added or removed, so a cleaner taking a build folder
    /// (ours included) would make every project look worked on. Bounded by entries read, not depth: an
    /// edit is often deep (`apps/web/src/components/ui/button.tsx`). Reaching the bound without an edit
    /// newer than `recent` is no answer, and neither is a folder that cannot be read.
    /// `xcodeDated`: Xcode projects are read as any folder (their DerivedData dated the builds already).
    static func lastFileEdit(
        _ root: String, skipping: Set<String>, recent: Int64, maxEntries: Int = editEntries, xcodeDated: Bool = false
    ) -> LastEdit {
        var newest: Int64 = 0, seen = 0
        // `whole`: inside build output or a tool's cache, where every folder is read, hidden or not.
        var stack = [(dir: root, whole: false)]
        while let (dir, whole) = stack.popLast() {
            guard let entries = Dir.readDated(dir) else { return .unreadable(dir) }
            seen += entries.count
            for e in entries where !e.isSymlink {
                let p = dir + "/" + e.name
                if !e.isDir {
                    // A project that builds somewhere else of its own: DerivedData does not date it.
                    if xcodeDated, e.name == "WorkspaceSettings.xcsettings", movesBuilds(p) { return .builtElsewhere(p) }
                    // Hidden files are edited too (`.env`, `.eslintrc`); Finder writes `.DS_Store` by itself.
                    if e.name != ".DS_Store" { newest = max(newest, e.mtime) }
                } else if whole {
                    stack.append((p, true))
                } else if e.name.hasSuffix(".xcodeproj") || e.name.hasSuffix(".xcworkspace") || e.name == ".swiftpm" {
                    // `.swiftpm`: the workspace Xcode keeps for a Swift package it opened.
                    guard xcodeDated else { return .builtElsewhere(p) }
                    stack.append((p, true))
                } else if e.name == "node_modules" {
                    // Never read in full; only the caches build tools keep there, written on every run.
                    for cache in toolCaches.sorted() where Paths.isDir(p + "/" + cache) { stack.append((p + "/" + cache, true)) }
                } else if skipping.contains(p) || installed.contains(e.name) {
                    continue
                } else if hiddenBuilds.contains(e.name) {
                    stack.append((p, true))
                } else if !e.name.hasPrefix(".") {
                    stack.append((p, false))
                }
            }
            if newest > recent { return .at(newest) }
            if seen >= maxEntries, !stack.isEmpty { return .tooMany }
        }
        return .at(newest)
    }

    /// Names that mark someone's own work in a dependency folder: a manifest at its top, a
    /// `.git` or a `*-keypair.json` in the top folder or in a package folder. Scoped packages
    /// (`@scope/name`) and `src` (pip's editable checkouts) are read one level further; `deep`
    /// does that for every folder (Composer's `vendor/<vendor>/<package>`).
    /// A folder someone tagged as a cache by hand (`KeepSafe.taggedByHand`) is weaker evidence, so the
    /// search goes on. Fails closed: a folder that cannot be read is `unknown`, never "nothing here".
    static func userWork(_ path: String, deep: Bool = false) -> Artifacts.Evidence? {
        func check(_ entries: [DirEntry], top: Bool) -> String? {
            for e in entries {
                if top, Artifacts.manifests.contains(e.name), !e.isDir { return "a \(e.name)" }
                if BuildOutput.repositories.contains(e.name) { return "a \(e.name)" }
                if e.name.hasSuffix("-keypair.json"), !e.isDir { return "a keypair file (\(e.name))" }
            }
            return nil
        }
        guard let top = Dir.read(path) else { return .unknown("it could not be read") }
        if let why = check(top, top: true) { return .authored(why) }
        var tagged: String?
        for e in top where e.isDir && !e.isSymlink {
            let dir = path + "/" + e.name
            guard let entries = Dir.read(dir) else { return .unknown("\(e.name) could not be read") }
            if let why = check(entries, top: false) { return .authored("\(why) in \(e.name)") }
            if tagged == nil, !toolCaches.contains(e.name), KeepSafe.taggedByHand(dir, entries) { tagged = e.name }
            guard deep || e.name.hasPrefix("@") || e.name == "src" else { continue }
            for sub in entries where sub.isDir && !sub.isSymlink {
                guard let inner = Dir.read(dir + "/" + sub.name) else { return .unknown("\(e.name)/\(sub.name) could not be read") }
                if let why = check(inner, top: false) { return .authored("\(why) in \(e.name)/\(sub.name)") }
                if tagged == nil, KeepSafe.taggedByHand(dir + "/" + sub.name, inner) { tagged = "\(e.name)/\(sub.name)" }
            }
        }
        return tagged.map(Artifacts.Evidence.tagged)
    }

    /// What the restore command would not put back as it is, as a full reason: a package that is a link
    /// to a folder outside the project (`npm link`, `bun link`), or a file clearly newer than the
    /// folder's install marker (changed by hand after installing). Fails closed like `userWork`.
    /// `marker` is the install marker the folder's files were compared with, nil when it has none: then
    /// nothing says whether a file changed after the install. `stores` are folders outside the project
    /// that the restore command links into again (pnpm's store, for a pnpm project).
    static func notAsInstalled(
        _ path: String, project: String, manager: PackageManager, stores: [String] = [], workspace: (name: String, at: Int64)? = nil
    ) -> (evidence: Artifacts.Evidence?, marker: String?) {
        guard let top = Dir.read(path) else { return (.unknown("it could not be read"), nil) }
        if let link = linkOutside(path, top, project: project, stores: stores) { return (link, nil) }
        for e in top where e.isDir && !e.isSymlink && e.name.hasPrefix("@") {
            guard let entries = Dir.read(path + "/" + e.name) else { return (.unknown("\(e.name) could not be read"), nil) }
            if let link = linkOutside(path + "/" + e.name, entries, project: project, stores: stores, scope: e.name + "/") {
                return (link, nil)
            }
        }
        guard let marker = installMarker(path, top, manager: manager) ?? workspace else { return (nil, nil) }
        if let other = installMarkers.values.sorted().first(where: { $0 != marker.name && top.map(\.name).contains($0) }) {
            let why = "it holds the install markers of two package managers (\(marker.name) and \(other)), so which install "
            return (.authored(why + "wrote its files is not known"), marker.name)
        }
        let changed = changedAfterInstall(path, marker: marker.name, installed: marker.at, datedByInstall: datedByInstall.contains(manager))
        return (changed, marker.name)
    }

    /// The first link among `entries` that is not surely inside `project` or one of `stores`: both where
    /// its text points (`..` taken away, no link followed) and where it really leads must be inside. A
    /// link through another link to a folder outside is outside, and one that leads nowhere or cannot be
    /// read is unknown. pnpm's own links point into its `.pnpm` folder, and a workspace package into the
    /// project: those are fine.
    static func linkOutside(
        _ dir: String, _ entries: [DirEntry], project: String, stores: [String] = [], scope: String = ""
    ) -> Artifacts.Evidence? {
        let roots = [project, Paths.resolved(project)] + stores
        let inside = { (t: String) in roots.contains { IgnoreList.inside(t, $0) } }
        for e in entries where e.isSymlink {
            let link = dir + "/" + e.name
            let name = scope + e.name
            let outside = { (t: String) -> Artifacts.Evidence in
                // A pnpm store kept somewhere else (`store-dir`, another volume) is not recognised.
                let place = stores.isEmpty ? "outside the project" : "outside the project and pnpm's usual store folders"
                return .authored("holds \(name), a link to \(Paths.tilde(t)) \(place): the restore command would not bring it back")
            }
            guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: link) else {
                return .unknown("the link \(name) could not be read")
            }
            let resolved = lexical(target.hasPrefix("/") ? target : dir + "/" + target)
            guard inside(resolved) else { return outside(resolved) }
            guard let real = Paths.real(link) else { return .unknown("\(name) is a link to nothing that can be found") }
            guard inside(real) else { return outside(real) }
        }
        return nil
    }

    /// pnpm's stores in their usual places, as written and with links resolved. Only a link into one of
    /// these folders counts as pnpm's own: a path that merely has `pnpm/store` in it does not.
    static func storeRoots(home: String) -> [String] {
        var out: [String] = []
        for cache in defaultCaches where cache.manager == .pnpm {
            let path = home + cache.path.dropFirst(1)
            for p in [path, Paths.resolved(path)] where !out.contains(p) { out.append(p) }
        }
        return out
    }

    /// `/a/b/../c` as `/a/c`, without following links.
    static func lexical(_ path: String) -> String {
        var parts: [Substring] = []
        for p in path.split(separator: "/") {
            if p == "." { continue }
            if p == ".." { _ = parts.popLast() } else { parts.append(p) }
        }
        return "/" + parts.joined(separator: "/")
    }

    /// The file each package manager writes last when it installs: anything clearly newer was changed later.
    static let installMarkers: [PackageManager: String] = [
        .npm: ".package-lock.json", .pnpm: ".modules.yaml", .yarn: ".yarn-integrity",
        // `pod install` writes `Pods/Manifest.lock` (a copy of Podfile.lock) after it integrates the project.
        .cocoapods: "Manifest.lock",
    ]
    /// Package managers that give every file the time of the install that wrote it, so a file much older
    /// than the marker shows the folder was installed in steps. Measured with npm 11: a fresh install
    /// dates every file at the install, a later `npm install` (of one more package, or of nothing) moves
    /// only the marker. Not pnpm: its files keep the dates of its store (measured with pnpm 9), so a fresh
    /// install is full of files older than the marker. Yarn 1 was not measured.
    static let datedByInstall: Set<PackageManager> = [.npm]
    /// Folders build tools keep their caches in, inside `node_modules`: changed on every run, by design.
    static let toolCaches: Set<String> = [".cache", ".vite"]
    /// "Clearly newer": install scripts finish well within this after the marker is written.
    static let installSlack: Int64 = 3600
    /// Entries read in one folder to compare with its marker. More than that is not checked in full.
    static let markerEntries = 1_000_000

    /// The install marker of the project's own package manager and when it was written. nil when there
    /// is none (bun, Yarn 2 and later, a `.venv`): then nothing can be compared.
    static func installMarker(_ path: String, _ top: [DirEntry], manager: PackageManager) -> (name: String, at: Int64)? {
        guard let marker = installMarkers[manager], top.contains(where: { $0.name == marker && !$0.isDir }),
            let installed = Dir.mtime(path + "/" + marker)
        else { return nil }
        return (marker, installed)
    }

    /// The marker a workspace package's own folder is compared with: npm writes one install marker, in the
    /// workspace root's `node_modules`, for the whole tree, and dates every file it writes at that install, so
    /// a file in a package's folder changed by hand, or left by an earlier install, shows against it. nil for
    /// other package managers (their files keep older dates), a folder at the root, or a root without one.
    static func workspaceMarker(_ hit: Hit, _ lock: Lock) -> (name: String, at: Int64)? {
        guard hit.kind == "node_modules", datedByInstall.contains(lock.manager), hit.parent != lock.root,
            hit.parent.hasPrefix(lock.root + "/"), isWorkspaceRoot(lock.root)
        else { return nil }
        let root = lock.root + "/node_modules"
        return Dir.read(root).flatMap { installMarker(root, $0, manager: lock.manager) }
    }

    /// A file changed after the folder's install marker, or nil. With `datedByInstall`, also a file much
    /// older than the marker: a later install wrote the marker again and left that file alone, so a change
    /// made by hand before it has the same date as an installed file and cannot be seen. This look reads
    /// every folder, so it also finds one tagged by hand deeper than `userWork` looks.
    static func changedAfterInstall(
        _ path: String, marker: String, installed: Int64, datedByInstall: Bool = false, maxEntries: Int = markerEntries
    ) -> Artifacts.Evidence? {
        var seen = 0
        var stack = [path]
        while let dir = stack.popLast() {
            guard let entries = Dir.readDated(dir) else {
                return .unknown("\(Artifacts.relative(dir, to: path)) could not be read to compare with \(marker)")
            }
            seen += entries.count
            if dir != path, entries.contains(where: { KeepSafe.isTag($0.name, isDir: $0.isDir) }) {
                guard let plain = Dir.read(dir) else { return .unknown("\(Artifacts.relative(dir, to: path)) could not be read") }
                if KeepSafe.taggedByHand(dir, plain) { return .tagged(Artifacts.relative(dir, to: path)) }
            }
            for e in entries where !e.isSymlink {
                if e.isDir {
                    if !(dir == path && toolCaches.contains(e.name)) { stack.append(dir + "/" + e.name) }
                } else if e.mtime > installed + installSlack, !(dir == path && e.name == marker) {
                    let rel = Artifacts.relative(dir + "/" + e.name, to: path)
                    return .authored(
                        "a file in it changed after the install (\(rel), \(Scanner.span(e.mtime - installed)) after \(marker)): "
                            + "the restore command would undo that change")
                } else if datedByInstall, e.mtime < installed - installSlack {
                    let rel = Artifacts.relative(dir + "/" + e.name, to: path)
                    return .authored(
                        "a file in it is older than its last install (\(rel), \(Scanner.span(installed - e.mtime)) before \(marker)): "
                            + "it was installed in steps, so a change you made between them could not be seen")
                }
            }
            if seen >= maxEntries, !stack.isEmpty { return .unknown("too many files to compare with \(marker)") }
        }
        return nil
    }
}

struct DatedEntry: Sendable {
    var name: String
    var isDir: Bool
    var isSymlink: Bool
    var mtime: Int64
}

extension Dir {
    /// Like `read`, with each entry's modification time, from getattrlistbulk(2): many entries per call
    /// instead of an lstat each. nil when the folder or one of its entries cannot be read.
    static func readDated(_ path: String) -> [DatedEntry]? {
        Dataless.offline { listDated(path) }
    }

    private static func listDated(_ path: String) -> [DatedEntry]? {
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        let errorAttr: attrgroup_t = 0x2000_0000  // ATTR_CMN_ERROR
        var al = attrlist()
        al.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        al.commonattr =
            attrgroup_t(ATTR_CMN_RETURNED_ATTRS) | errorAttr | attrgroup_t(ATTR_CMN_NAME) | attrgroup_t(ATTR_CMN_OBJTYPE)
            | attrgroup_t(ATTR_CMN_MODTIME)
        let size = 64 * 1024
        let buf = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        defer { buf.deallocate() }
        var out: [DatedEntry] = []
        while true {
            let n = getattrlistbulk(fd, &al, buf, size, 0)
            if n < 0 && errno == EINTR { continue }
            if n < 0 { return nil }
            if n == 0 { return out }
            var entry = UnsafeRawPointer(buf)
            for _ in 0..<n {
                let len = Int(entry.loadUnaligned(as: UInt32.self))
                defer { entry += len }
                var q = entry + 4
                let returned = q.loadUnaligned(as: attribute_set_t.self)
                q += MemoryLayout<attribute_set_t>.size
                if returned.commonattr & errorAttr != 0 {
                    if q.loadUnaligned(as: UInt32.self) != 0 { return nil }
                    q += 4
                }
                let wanted = attrgroup_t(ATTR_CMN_NAME) | attrgroup_t(ATTR_CMN_OBJTYPE) | attrgroup_t(ATTR_CMN_MODTIME)
                guard returned.commonattr & wanted == wanted else { return nil }
                let nameRef = q
                q += MemoryLayout<attrreference_t>.size
                let type = q.loadUnaligned(as: fsobj_type_t.self)
                q += MemoryLayout<fsobj_type_t>.size
                let mtime = q.loadUnaligned(as: timespec.self)
                let name = String(cString: (nameRef + Int(nameRef.loadUnaligned(as: Int32.self))).assumingMemoryBound(to: CChar.self))
                out.append(
                    DatedEntry(
                        name: name, isDir: type == fsobj_type_t(VDIR.rawValue), isSymlink: type == fsobj_type_t(VLNK.rawValue),
                        mtime: Int64(mtime.tv_sec)))
            }
        }
    }
}

extension DependencyGroup {
    /// A folder named like installed dependencies (`node_modules`, `.venv`, `Pods`, `vendor`). By name alone,
    /// so it reads nothing: the one-click clean uses it to leave every such folder to this group.
    public static func isDependencyFolder(_ path: String) -> Bool {
        Dependencies.kinds[(path as NSString).lastPathComponent] != nil
    }

    /// Whether a file changed by hand in this package manager's folder before its last install would have
    /// been seen, and the project left out. false (pnpm, Yarn 1): such a change goes to the Trash unseen,
    /// and whoever asks before removing has to say so.
    public static func seesChangesBeforeTheLastInstall(_ manager: PackageManager) -> Bool {
        Dependencies.datedByInstall.contains(manager)
    }
}

// MARK: Old projects

extension Dependencies {
    /// The dependency folders at `paths` grouped by the project and package manager that recreate them (in a fixed
    /// order), and the folders no lockfile recreates. A name this group does not list (`venv`, `env`, ...) is read as a
    /// Python environment. `repo` names the repository above a folder.
    static func plans(for paths: [String], repo: (String) -> String?) -> (plans: [Plan], noLockfile: [String]) {
        var groups: [String: Plan] = [:]
        var none: [String] = []
        for path in paths {
            let name = (path as NSString).lastPathComponent
            let hit = Hit(path: path, kind: kinds[name] == nil ? ".venv" : name, repo: repo(path))
            guard let lock = lock(for: hit) else {
                none.append(path)
                continue
            }
            groups[lock.root + "\u{1}" + lock.manager.rawValue, default: Plan(lock: lock, repo: hit.repo)].hits.append(hit)
        }
        return (groups.keys.sorted().compactMap { groups[$0] }, none)
    }

    /// Whether a project's dependency folders are old and unused, and why not: the `clm deps` check (`judge`) with
    /// `days` as its unused time, then no install in the folders for `days` days either (someone ran `npm install`
    /// there, even with every source file old). A nil `skip` means old and unused; `activity` is the last use found.
    static func oldAndUnused(
        _ plan: Plan, days: Int, git: Git, skipping: Set<String>, now: Int64, home: String,
        agents: [(path: String, by: String)]?, derivedData: String?
    ) -> (skip: String?, activity: Int64) {
        let v = judge(
            plan, git: git, running: [], skipping: skipping, now: now, unusedDays: days, stores: storeRoots(home: home),
            agents: agents, derivedData: derivedData)
        if v.skip != nil { return (v.skip, v.activity) }
        if let marker = installMarkers[plan.lock.manager] {
            let installed = plan.hits.compactMap { Dir.mtime($0.path + "/" + marker) }.max() ?? 0
            let age = max(0, now - installed)
            if installed > 0, age < Int64(days) * 86400 { return ("installed \(age / 86400) days ago", v.activity) }
        }
        return (nil, v.activity)
    }
}
