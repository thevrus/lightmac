// Build output in the worktrees coding agents make (`~/.t3/worktrees`, `~/.claude/worktrees`, `~/.codex/worktrees`).
//
// An agent works in a worktree for hours, then moves on to a new one, and its build output stays behind. So clean
// ones nobody worked in for 6 hours are idle, unless a process
// still has the worktree as its working folder (a terminal, an agent, a build) or it is one of the two newest
// checkouts of its repository, which an agent is likely to pick up again.
import Darwin
import Foundation

public enum AgentWorktrees {
    static let idleHours = 6
    /// The rule that offers whole finished worktrees (`Providers.agentWorktrees`).
    static let wholeRule = "clmfm.agent-worktrees"
    /// Checkouts of one repository that keep their build output whatever their age.
    static let keepNewest = 2

    struct Use: Sendable, Equatable {
        var root: String
        var activity: Int64
    }

    static func isAgentWorktree(_ root: String) -> Bool {
        ToolPlaces.agentWorktreeRoots.contains { root.contains($0 + "/") }
    }

    /// The repository a checkout belongs to: the git folder all its worktrees share, or the folder that holds it.
    static func repository(_ root: String) -> String {
        if let dir = Dependencies.gitDir(root), let r = dir.range(of: "/worktrees/", options: .backwards) {
            return String(dir[..<r.lowerBound])
        }
        return (root as NSString).deletingLastPathComponent
    }

    /// When git last moved in a checkout: its index, HEAD and HEAD log.
    static func gitActivity(_ root: String) -> Int64 {
        guard let dir = Dependencies.gitDir(root) else { return 0 }
        return ["index", "HEAD", "logs/HEAD"].map { Dir.mtime(dir + "/" + $0) ?? 0 }.max() ?? 0
    }

    /// A process working in a checkout (a terminal, an agent, a build).
    static func occupant(of root: String, _ running: [RunningProcess]) -> RunningProcess? {
        let real = Paths.resolved(root)
        return running.first { $0.cwd == root || IgnoreList.inside($0.cwd, real) }
    }

    /// The reason a worktree's build output must stay, or nil when it may go. `known` has the worktrees the scan
    /// judged, with their activity; their siblings on disk count too.
    static func hold(_ use: Use, known: [Use], processes: [RunningProcess], newestWrite: Int64, now: Int64) -> String? {
        if let p = occupant(of: use.root, processes) { return "\(p.name) has it open" }
        if newestWrite > 0, now - newestWrite < Int64(idleHours) * 3600 { return "written \(Scanner.span(max(0, now - newestWrite))) ago" }
        let repo = repository(use.root)
        var activity: [String: Int64] = [:]
        let parent = (use.root as NSString).deletingLastPathComponent
        for name in (try? FileManager.default.contentsOfDirectory(atPath: parent)) ?? [] {
            let p = parent + "/" + name
            guard Paths.exists(p + "/.git"), repository(p) == repo else { continue }
            activity[p] = gitActivity(p)
        }
        for k in known where repository(k.root) == repo { activity[k.root] = max(activity[k.root] ?? 0, k.activity) }
        activity[use.root] = max(activity[use.root] ?? 0, use.activity)
        let newest = activity.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(keepNewest).map(\.key)
        return newest.contains(use.root) ? "one of the \(keepNewest) newest checkouts of its repository" : nil
    }
}

extension Scanner {
    /// Agent worktree build output the verdict made idle by age, checked against processes and its siblings now. Returns
    /// the paths it held: they are guarded, so no later pass (`idleRustTargets`) lowers them again.
    @discardableResult
    static func holdAgentWorktrees(
        _ items: inout [Item], uses: [String: AgentWorktrees.Use], now: Int64,
        processes: () -> [RunningProcess]? = Processes.workingDirectoriesOrNil
    ) -> Set<String> {
        guard !uses.isEmpty else { return [] }
        var held = Set<String>()
        let running = processes()
        let known = Array(uses.values)
        for i in items.indices {
            guard let use = uses[items[i].path], items[i].tier <= .idle else { continue }
            // No process list (or an empty one, which cannot be: this scan runs), no proof that nothing has it open.
            let why =
                running?.isEmpty != false
                ? Processes.unreadable
                : AgentWorktrees.hold(use, known: known, processes: running ?? [], newestWrite: items[i].measure.newest, now: now)
            guard let why else { continue }
            let name = (use.root as NSString).lastPathComponent
            items[i].tier = .warm
            items[i].projectHold = .worktree(why)
            items[i].reasons = ["agent worktree \(name), worked in \(span(max(0, now - use.activity))) ago: \(why)"]
            held.insert(items[i].path)
        }
        return held
    }
}
