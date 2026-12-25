// Old projects: the dependency folders the one-click clean may take (owner's rulings 6 and 6b, 2026-12-11). A filter on
// top of the tiers: it only ever takes dependency folders out of a plan, never adds one or changes a tier.
// Read-only.
import Darwin
import Dispatch
import Foundation

/// A project whose dependency folders Clean takes in one click, and the command that brings them back.
public struct OldProject: Codable, Sendable, Equatable, Identifiable {
    public var id: String { root }
    public var name: String
    public var root: String
    public var folders: [String]
    public var restore: String
    public var ageDays: Int
    /// What the plan's items for these folders free: a clone or hard link kept elsewhere is not in it.
    public var bytes: UInt64
}

/// Who has a project open: a process (a terminal's shell is one of `Dependencies.terminals`) or an editor window.
/// A string literal is a process name.
public enum Opener: Codable, Sendable, Equatable, ExpressibleByStringLiteral {
    case process(String)
    case editorWindow(app: String)

    public init(stringLiteral name: String) { self = .process(name) }

    /// The words for who: "zsh", "node", "an editor window of Code".
    public var by: String {
        switch self {
        case .process(let name): return name
        case .editorWindow(let app): return "an editor window of \(app)"
        }
    }
}

/// Why an item is never ticked for the user, whatever its tier. The tier says how recently a thing was used; this says
/// it is in use, or that nobody could tell. Everything that ticks or counts items asks for it (`DeepClean.why`).
public enum ProjectHold: Codable, Sendable, Equatable {
    case open(Opener)
    /// What has projects open could not be read.
    case unchecked
    /// A check that would let it go could not finish. The words are the item's own reason.
    case unsure(String)
    /// Its project has uncommitted changes and was worked on in the last days.
    case uncommitted
    /// An agent's worktree that is open, just written or one of the newest, with which.
    case worktree(String)

    /// The reason an item carries, for the project folder `name`: "a terminal is open in shop", "node has shop open",
    /// "could not check what has shop open".
    public func reason(_ name: String) -> String {
        switch self {
        case .open(.process(let p)) where Dependencies.terminals.contains(p): return "a terminal is open in \(name)"
        case .open(let o): return "\(o.by) has \(name) open"
        case .unchecked: return "could not check what has \(name) open"
        case .unsure(let why), .worktree(let why): return why
        case .uncommitted: return "\(name) has uncommitted changes"
        }
    }
}

/// What has projects open: each path with who.
public typealias HeldOpen = [(path: String, by: Opener)]

/// Which dependency folders of a plan count. A project's folders count only when all of these hold:
/// no file in it changed for `days` (dependency folders not read); a lockfile recreates the folders; nothing has
/// the project open; and the `clm deps` check passes (an install marker, no file changed after it, nothing of the
/// user's own inside, no folder git tracks). Git state is not asked: removing dependencies never touches source
/// (ruling 6b). Every other dependency folder leaves the plan, with the reason.
public struct OldProjects: Sendable {
    public static let days = 90
    public var now = Int64(Date().timeIntervalSince1970)
    public var home = Paths.home
    public var runner: CommandRunner = .live
    /// Each folder a process works in and each file or folder it holds open, with the process name. nil when
    /// that could not be read: then every project stays.
    public var open: @Sendable () -> [(path: String, by: String)]? = {
        Paths.isolated ? [] : OldProjects.openByProcesses()
    }

    public init() {}

    /// The folders this filter governs: what the Developer page lists (`node_modules`, `.venv`, `Pods`,
    /// `vendor`) and every Python environment the rules find (`venv`, `env`, ...).
    public static func governs(_ item: Item) -> Bool {
        DependencyGroup.isDependencyFolder(item.path) || RuleTraits.of(item.rule).pythonEnvironment
    }

    /// The plan with only old projects' dependency folders left in it, and those projects. A `picked` item stays.
    public func filter(_ plan: RemovalPlan, picked: Set<String> = []) -> (plan: RemovalPlan, projects: [OldProject]) {
        let deps = plan.items.filter { Self.governs($0) && !picked.contains($0.path) }
        guard !deps.isEmpty else { return (plan, []) }
        var why: [String: String] = [:]
        let (all, noLockfile) = Dependencies.plans(for: deps.map(\.path)) { Self.repo(above: $0, home: home) }
        for path in noLockfile { why[path] = "no lockfile next to it, so no one command brings it back" }
        // Fail closed: what cannot be checked for an open project keeps every project.
        let processes = all.isEmpty ? [] : open(), windows = all.isEmpty ? [] : editorWindows()
        guard let processes, let windows else {
            for p in all { for h in p.hits { why[h.path] = "could not check what has it open" } }
            return Self.split(plan, why: why, projects: [])
        }
        let held = processes.map { (path: $0.path, by: Opener.process($0.by)) } + windows
        let skipping = Set(deps.map(\.path))
        let agents = all.isEmpty ? [] : LaunchAgentRefs.read(home: home)
        let derivedData = Dependencies.derivedData(home: home)
        let box = Locked<[Int: (skip: String?, activity: Int64)]>([:])
        DispatchQueue.concurrentPerform(iterations: all.count) { i in
            let v = judge(all[i], held: held, skipping: skipping, agents: agents, derivedData: derivedData)
            box.update { $0[i] = v }
        }
        let verdicts = box.get
        var projects: [OldProject] = []
        let bytes = Dictionary(deps.map { ($0.path, $0.bytes) }, uniquingKeysWith: { a, _ in a })
        for (i, p) in all.enumerated() {
            let v = verdicts[i] ?? (skip: "could not be checked", activity: 0)
            if let skip = v.skip {
                for h in p.hits { why[h.path] = skip }
                continue
            }
            projects.append(
                OldProject(
                    name: Dependencies.name(of: p.lock.root, repo: p.repo), root: p.lock.root, folders: p.hits.map(\.path),
                    restore: Dependencies.restore(p.lock), ageDays: Int(max(0, now - v.activity) / 86400),
                    bytes: p.hits.reduce(0) { $0 + (bytes[$1.path] ?? 0) }))
        }
        projects.sort { ($0.bytes, $1.root) > ($1.bytes, $0.root) }
        return Self.split(plan, why: why, projects: projects)
    }

    /// The plan without the folders in `why`, which move to its refused list with their reason.
    static func split(_ plan: RemovalPlan, why: [String: String], projects: [OldProject]) -> (
        plan: RemovalPlan, projects: [OldProject]
    ) {
        let out = plan.items.filter { why[$0.path] != nil }
        return (
            RemovalPlan(
                items: plan.items.filter { why[$0.path] == nil },
                refused: plan.refused + out.map { Refusal(path: $0.path, reason: reason(why[$0.path]!)) }), projects
        )
    }

    /// The words a left-out folder carries in a plan.
    public static func reason(_ why: String) -> String { "project dependencies, taken only from an old project: \(why)" }

    /// The cheap checks first: git present, nothing open, then the `clm deps` check (dates, marker), then git's state.
    func judge(
        _ plan: Dependencies.Plan, held: HeldOpen, skipping: Set<String>,
        agents: [(path: String, by: String)]? = [], derivedData: String? = nil
    ) -> (
        skip: String?, activity: Int64
    ) {
        let name = (plan.project as NSString).lastPathComponent
        if let by = Self.openBy(plan.project, in: held) { return (ProjectHold.open(by).reason(name), 0) }
        // Git is read only for the `clm deps` check (a folder git tracks, a lockfile with changes). Whether the
        // source is committed or pushed does not matter: removing dependencies never touches it (ruling 6b).
        return Dependencies.oldAndUnused(
            plan, days: Self.days, git: Git(runner: runner), skipping: skipping, now: now, home: home, agents: agents,
            derivedData: derivedData)
    }

    /// The nearest folder above `path` that holds a `.git`, not above the home folder.
    static func repo(above path: String, home: String) -> String? {
        var dir = (path as NSString).deletingLastPathComponent
        while dir.count > 1 {
            if Paths.exists(dir + "/.git") { return dir }
            if dir == home { return nil }
            dir = (dir as NSString).deletingLastPathComponent
        }
        return nil
    }

    /// Folders VS Code and its kin (Cursor, Windsurf, VSCodium) have open in a window, or reopen at their
    /// next start: `windowsState` in their `storage.json`, and the folders of a multi-root `.code-workspace`.
    /// nil when a `storage.json` or a workspace file is there but cannot be read: then every project stays.
    func editorWindows() -> HeldOpen? {
        var out: HeldOpen = []
        for app in ToolPlaces.codeFamilyApps {
            let file = ToolPlaces.editorStorage(app, home: home)
            guard Paths.exists(file) else { continue }
            guard let data = FileManager.default.contents(atPath: file),
                let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                let state = json["windowsState"] as? [String: Any]
            else { return nil }
            let windows = [state["lastActiveWindow"]] + ((state["openedWindows"] as? [Any]) ?? [])
            for case let w as [String: Any] in windows {
                if let uri = w["folder"] as? String {
                    if let url = URL(string: uri), url.isFileURL { out.append((url.path, .editorWindow(app: app))) }
                    continue
                }
                // A multi-root workspace: `workspaceIdentifier.configURIPath` (a URI), or `workspace.configPath` in older versions.
                let ws = (w["workspaceIdentifier"] ?? w["workspace"]) as? [String: Any]
                guard let ws else { continue }  // an empty window
                guard let config = (ws["configURIPath"] ?? ws["configPath"]) as? String else { return nil }
                let url = config.hasPrefix("/") ? URL(fileURLWithPath: config) : URL(string: config)
                guard let url else { return nil }
                guard url.isFileURL else { continue }  // a remote workspace: nothing on this disk
                guard let folders = Self.workspaceFolders(url.path) else { return nil }
                out += folders.map { ($0, .editorWindow(app: app)) }
            }
        }
        return out
    }

    /// The folders a `.code-workspace` file lists, relative paths read from its own folder. nil when it cannot be read.
    static func workspaceFolders(_ file: String) -> [String]? {
        guard let data = FileManager.default.contents(atPath: file),
            let json = (try? JSONSerialization.jsonObject(with: data, options: [.json5Allowed])) as? [String: Any],
            let folders = json["folders"] as? [[String: Any]]
        else { return nil }
        let base = (file as NSString).deletingLastPathComponent
        var out: [String] = []
        for f in folders {
            if let path = f["path"] as? String {
                out.append(Dependencies.lexical(path.hasPrefix("/") ? path : base + "/" + path))
            } else if let uri = f["uri"] as? String, let url = URL(string: uri) {
                if url.isFileURL { out.append(url.path) }
            } else {
                return nil
            }
        }
        return out
    }

    /// Who has `project` open in `held` (`openByProcesses` plus editor windows), or nil: a process working in it or holding
    /// something in it, or an editor window on it or on a folder above it.
    /// Each root's `/`-ended form is built once: a scan asks this of tens of thousands of open files.
    static func openBy(_ project: String, in held: HeldOpen) -> Opener? {
        let roots = Array(Set([project, Paths.resolved(project)]).map { $0.trimmingSuffix("/") })
        let prefixes = roots.map { $0 + "/" }
        return held.first { h in
            for (root, prefix) in zip(roots, prefixes) where h.path == root || h.path.hasPrefix(prefix) { return true }
            guard case .editorWindow = h.by else { return false }
            return roots.contains { IgnoreList.inside($0, h.path) }
        }?.by
    }

    /// `openBy` for many projects in one pass over `held`: each open path looks up its own folders, so the cost is the
    /// open list times its depth, not times the projects. Projects nothing has open are left out.
    static func openBy(_ projects: Set<String>, in held: HeldOpen) -> [String: Opener] {
        var byRoot: [String: [String]] = [:]
        for p in projects {
            for r in Set([p, Paths.resolved(p)]) { byRoot[String(r.trimmingSuffix("/")), default: []].append(p) }
        }
        var out: [String: Opener] = [:]
        for h in held {
            if case .editorWindow = h.by {
                for (root, ps) in byRoot where IgnoreList.inside(root, h.path) || IgnoreList.inside(h.path, root) {
                    for p in ps where out[p] == nil { out[p] = h.by }
                }
                continue
            }
            var path = Substring(h.path.trimmingSuffix("/"))
            while !path.isEmpty {
                if let ps = byRoot[String(path)] { for p in ps where out[p] == nil { out[p] = h.by } }
                guard let slash = path.lastIndex(of: "/") else { break }
                path = path[..<slash]
            }
        }
        return out
    }

    /// One pass over this account's processes: each one's working folder (a terminal's shell counts) and
    /// every file or folder it holds open, watches included.
    /// nil when the process list or every process's working folder could not be read.
    public static func openByProcesses() -> [(path: String, by: String)]? {
        guard let processes = OpenFilesReader.read(programs: false, skippingSelf: true) else { return nil }
        var out: [(path: String, by: String)] = []
        var cwds = 0
        for p in processes {
            if let cwd = p.cwd {
                cwds += 1
                if cwd.count > 1 { out.append((cwd, p.name)) }
            }
            for f in p.files where f.path.count > 1 { out.append((f.path, p.name)) }
        }
        return cwds > 0 ? out : nil
    }
}
