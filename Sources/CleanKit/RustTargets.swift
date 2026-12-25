// Owner ruling (2026-12-13): a Rust `target` folder goes `idle` under the rules
// for old projects' dependency folders (`OldProjects`), when all of these hold:
// - no file of the project's own changed for 30 days (build and package folders, wherever they sit, do not count;
//   a commit or checkout does, and so does a file added or removed at the project's top);
// - the folder itself was not built into for 30 days. Only a build is seen here: running a binary writes nothing to
//   the folder, so a binary run every day but built long ago looks unused. `cargo run` builds first, so it counts;
//   a link to a binary in it from `~/bin`, `~/.local/bin`, `/usr/local/bin` or `/opt/homebrew/bin` holds it too;
// - nothing has the project open: no process works in it or holds a file in it, no editor window shows it;
// - the folder holds only build output, read in full (`BuildOutput`, as the Developer page's check reads it).
// Otherwise it keeps the tier the scan gave it. Only `warm` is raised, and `review` only when this pass asks again
// what put it there (`Verdict.rechecked`): `hot` is a build within the hour, `protected` is git-tracked files or work
// of the user's, and a lower tier already goes in one click. Nothing a keep guard holds is raised (`Verdict.guarded`).
// What cannot be read in full, or in time, keeps the tier: a nested repository (its files are left out of the
// project's look), a folder that cannot be read, or a look past `rustCheckSeconds`.
// Read-only: git is asked with `--no-optional-locks`.
import Dispatch
import Foundation

extension Scanner {
    /// Days without a change to the project's own files, and without a build into the folder, before its `target`
    /// may go `idle`.
    static let rustIdleDays = 30
    /// The longest the look at one project and its `target` may take; past it, the target keeps its tier.
    static let rustCheckSeconds: Double = 10

    /// Raises the Rust `target` folders of projects nobody touched for `rustIdleDays` to `idle`. `open` lists each
    /// folder a process works in or holds open and each editor window's folder, with who; nil (could not be read)
    /// raises nothing. `guarded` are the paths a keep guard held; `rechecked` the `review` holds this pass asks again.
    /// `binLinks` are the links programs are run through (`binLinks(home:)`); nil (could not be read) raises nothing.
    func idleRustTargets(
        _ items: inout [Item], open: () -> HeldOpen?, git: Git, guarded: Set<String> = [],
        rechecked: [String: Verdict.Recheck] = [:], seconds: Double = Scanner.rustCheckSeconds, trace: Trace? = nil,
        binLinks: (() -> [String]?)? = nil
    ) {
        let wanted = items.indices.filter { i in
            guard RuleTraits.of(items[i].rule).rustTarget, !guarded.contains(items[i].path) else { return false }
            return items[i].tier == .warm || (items[i].tier == .review && rechecked[items[i].path] != nil)
        }
        guard !wanted.isEmpty, let held = open(),
            let links = binLinks.map({ $0() }) ?? Self.binLinks(home: options.home ?? Paths.home)
        else { return }
        let matcher = ArtifactMatcher(catalog.enabled)
        for i in wanted {
            let roots = [items[i].path, Paths.resolved(items[i].path)]
            if links.contains(where: { l in roots.contains { IgnoreList.inside(l, $0) } }) {
                trace?.mark("rust target \(items[i].path): a link runs a binary in it")
                continue
            }
            let idle = rustTargetIdle(items[i], held: held, git: git, matcher: matcher, recheck: rechecked[items[i].path], seconds: seconds)
            trace?.mark("rust target \(items[i].path) (\(items[i].bytes >> 20) MB): \(idle == nil ? "kept" : "idle")")
            guard let idle else { continue }
            items[i].tier = .idle
            items[i].projectHold = nil
            items[i].reasons = [idle]
        }
    }

    /// Where each link in the folders programs are run from leads (`~/bin`, `~/.local/bin`, `/usr/local/bin`,
    /// `/opt/homebrew/bin`), resolved. A folder that is not there has none; nil when one is there and cannot be read.
    static func binLinks(home: String, dirs: [String]? = nil) -> [String]? {
        var out: [String] = []
        for dir in dirs ?? [home + "/bin", home + "/.local/bin", "/usr/local/bin", "/opt/homebrew/bin"] where Paths.exists(dir) {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return nil }
            for n in names where Paths.isSymlink(dir + "/" + n) {
                out.append(Paths.resolved(dir + "/" + n))
            }
        }
        return out
    }

    /// Build and package folders of a project something has open never go in one click (priorities 11e): a terminal or
    /// a dev server working in it, a program holding a file in it, an editor window on it. Such an item is `hot`, with the
    /// reason; when what has projects open could not be read, it is `warm`, marked `unchecked`. A `warm` item is held the
    /// same way: the app ticks recently used caches (`DeepClean`), so being used this week is no protection.
    /// `projects` maps an item's path to its project (`Candidate.project`).
    func holdOpenProjects(_ items: inout [Item], projects: [String: String], open: () -> HeldOpen?) {
        let wanted = items.indices.filter { items[$0].tier <= .warm && projects[items[$0].path] != nil }
        guard !wanted.isEmpty else { return }
        let held = open()
        let openBy = held.map { OldProjects.openBy(Set(wanted.compactMap { projects[items[$0].path] }), in: $0) } ?? [:]
        for i in wanted {
            guard let project = projects[items[i].path] else { continue }
            let name = (project as NSString).lastPathComponent
            guard let held else {
                // Held for a reason of its own already: that one says more.
                guard items[i].projectHold == nil else { continue }
                items[i].tier = .warm
                items[i].projectHold = .unchecked
                items[i].reasons = [ProjectHold.unchecked.reason(name)]
                continue
            }
            guard let by = openBy[project] else { continue }
            items[i].tier = .hot
            items[i].projectHold = .open(by)
            items[i].reasons = [ProjectHold.open(by).reason(name)]
        }
    }

    /// What has a project open right now: processes (`processes`, none when isolated) and editor windows. nil when
    /// either could not be read.
    static func projectsOpen(home: String, processes: [(path: String, by: String)]?) -> HeldOpen? {
        var o = OldProjects()
        o.home = home
        guard let processes, let windows = o.editorWindows() else { return nil }
        return processes.map { (path: $0.path, by: Opener.process($0.by)) } + windows
    }

    /// Why a `target` may go `idle`, or nil when it keeps its tier. `recheck` is what put a `review` target there.
    func rustTargetIdle(
        _ item: Item, held: HeldOpen, git: Git, matcher: ArtifactMatcher, recheck: Verdict.Recheck? = nil,
        seconds: Double = Scanner.rustCheckSeconds
    ) -> String? {
        let target = item.path
        let line = Int64(Self.rustIdleDays) * 86400
        guard item.measure.errors == 0 else { return nil }
        // A build within the month is use (`cargo run` builds first). Running a binary from here writes nothing: a link
        // to one from a `bin` folder is checked by the caller.
        guard item.measure.newest > 0, options.now - item.measure.newest >= line else { return nil }
        let home = options.home ?? Paths.home
        let repo = OldProjects.repo(above: target, home: home)
        // A hold on git's answers is lifted only by asking git again.
        if recheck == .git, repo == nil { return nil }
        let project = repo ?? (target as NSString).deletingLastPathComponent
        let name = (project as NSString).lastPathComponent
        // Open in a terminal, a running program or an editor window (on it or on a folder above it).
        guard OldProjects.openBy(project, in: held) == nil else { return nil }
        // The cheap times first: the project folder's own (a file added, renamed or removed at its top is work) and
        // git's record of commits, checkouts and staging.
        var newest = Dir.mtime(project) ?? 0
        if let g = Dependencies.gitDir(project) {
            for f in ["index", "HEAD", "logs/HEAD"] { newest = max(newest, Dir.mtime(g + "/" + f) ?? 0) }
        }
        guard options.now - newest >= line else { return nil }
        // Git must say it tracks nothing in the folder; changes elsewhere are fine only beside cargo's own marker.
        if let repo {
            let rel = Artifacts.relative(target, to: repo)
            guard git.hasTrackedFiles(repo, rel) == false, let dirty = git.dirtyFiles(repo, ignoringUntracked: [rel]) else { return nil }
            if dirty > 0, Artifacts.toolMarker(target) == nil { return nil }
        }
        // The last edit at every depth, read to the end, in time.
        let stop = Self.deadline(seconds)
        let edits = Artifacts.lastEdit(
            project, skipping: [target], budget: BuildFolderGroup.editBudget, matcher: matcher, strict: true, stop: stop)
        newest = max(newest, edits.newest)
        let age = options.now - newest
        guard edits.complete, !stop.stopped, newest > 0, age >= line else { return nil }
        guard BuildOutput(root: target, git: git, rule: item.rule).read(stop) == .onlyOutput, !stop.stopped else { return nil }
        return "nothing in \(name) changed for \(Self.span(age)), nothing has it open, and it holds only build output"
    }

    static func deadline(_ seconds: Double) -> StopFlag {
        let stop = StopFlag()
        if seconds <= 0 {
            stop.stop()
        } else {
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { stop.stop() }
        }
        return stop
    }
}
