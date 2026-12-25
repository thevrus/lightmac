import Darwin
import Foundation

public struct ExpansionConfig: Sendable {
    public var projectRoots: [String]
    public var maxDepth = 6
    public var runner: CommandRunner = .live

    public init(projectRoots: [String]? = nil) {
        self.projectRoots = projectRoots ?? Self.configuredRoots() ?? Self.defaultRoots
    }

    /// Where developers keep code: the list of Mole (github.com/tw93/Mole, GPL-3.0), plus the folders AI agents make worktrees in.
    public static let defaultRoots =
        [
            "~/Developer", "~/Projects", "~/code", "~/src", "~/GitHub",
            "~/dev", "~/www", "~/Workspace", "~/Repos", "~/Development",
        ] + ToolPlaces.agentWorktreeRoots.map { "~" + $0 }

    /// `CLM_PROJECT_ROOTS=/a:/b` replaces the default list.
    static func configuredRoots() -> [String]? {
        guard let v = ProcessInfo.processInfo.environment["CLM_PROJECT_ROOTS"], !v.isEmpty else { return nil }
        return v.split(separator: ":").map(String.init)
    }

    /// The roots that exist, once each (`~/code` and `~/Code` are one folder on a case-insensitive
    /// disk), outermost only, and inside `home` when isolated. Cloud folders are left out: walking
    /// them downloads file metadata and risks deleting across devices.
    func existingRoots(home: String, isolated: Bool) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for raw in projectRoots {
            let p = Paths.expand(raw).trimmingSuffix("/")
            if isolated && !(p == home || p.hasPrefix(home + "/")) { continue }
            if Self.isCloud(p, home: home) { continue }
            var st = stat()
            guard stat(p, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else { continue }
            guard seen.insert("\(st.st_dev):\(st.st_ino)").inserted else { continue }
            out.append(p)
        }
        // A root inside another root is walked by the outer one.
        return out.filter { r in !out.contains { $0 != r && r.hasPrefix($0 + "/") } }
    }

    static func isCloud(_ p: String, home: String) -> Bool {
        for c in ["/Library/CloudStorage", "/Library/Mobile Documents"] {
            let root = home + c
            if p == root || p.hasPrefix(root + "/") { return true }
        }
        return false
    }
}
