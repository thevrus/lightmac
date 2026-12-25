import Foundation

/// Where AI coding tools and VS Code-family editors keep their files, in one list. Each caller still picks the places
/// it reads: this names them so two callers never spell one place two ways.
public enum ToolPlaces {
    /// The folders below the home folder coding agents make worktrees in (Codex, Claude Code, T3 Code), as `/.x/worktrees`.
    public static let agentWorktreeRoots = ["/.codex/worktrees", "/.claude/worktrees", "/.t3/worktrees"]

    /// Claude Code's config folders: `~/.claude` and any `~/.claude-*` (`CLAUDE_CONFIG_DIR`) that has `projects/`.
    public static func claudeConfigDirs(home: String) -> [String] {
        var out = [home + "/.claude"]
        for e in Dir.read(home) ?? [] where e.isDir && e.name.hasPrefix(".claude-") {
            let d = home + "/" + e.name
            if Paths.isDir(d + "/projects") { out.append(d) }
        }
        return out
    }

    /// VS Code and its kin, by their folder name in Application Support.
    public static let codeFamilyApps = ["Code", "Code - Insiders", "Cursor", "Windsurf", "VSCodium"]

    /// A VS Code-family editor's user folder (`app` as in `codeFamilyApps`).
    public static func editorUser(_ app: String, home: String) -> String {
        home + "/Library/Application Support/\(app)/User"
    }

    /// The editor's `storage.json`: the windows it has open and the folders it lists as recent.
    public static func editorStorage(_ app: String, home: String) -> String {
        editorUser(app, home: home) + "/globalStorage/storage.json"
    }

    /// Where VS Code and its forks keep extensions, below the home folder.
    public static let editorExtensionDirs = [
        "/.vscode/extensions", "/.vscode-insiders/extensions", "/.vscode-oss/extensions", "/.cursor/extensions",
        "/.windsurf/extensions",
    ]
}
