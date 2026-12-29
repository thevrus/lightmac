import Foundation

/// Whether git can read a repository's files without starting a program the repository chose.
///
/// `git status` compares file contents, and a repository's own settings can name a program that does the comparing
/// (`filter.<name>.clean` or `.process`). An unpacked download can bring such a `.git` folder, so a scan that asked
/// `git status` there would run it. Filters from the user's own or the system's settings (Git LFS) are fine: the user
/// put them there. `status` looks into submodules with their own settings, so those are checked too.
///
/// The other commands we run (`ls-files`, `check-ignore`, `rev-list`, `rev-parse`, `remote`, `config`) never do this,
/// as long as `core.fsmonitor=false` goes with them: `ls-files` and `check-ignore` start that program too.
enum GitTrust {
    /// More submodules than this is no answer.
    static let maxRepositories = 200

    /// Whether these arguments (without `git`) are a command that reads the working tree's files.
    static func readsFiles(_ args: [String]) -> Bool { command(args) == "status" }

    /// The folder `-C` names.
    static func folder(_ args: [String]) -> String? {
        guard let i = args.firstIndex(of: "-C"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// The subcommand: the first argument that is not an option of git itself.
    private static func command(_ args: [String]) -> String? {
        var i = 0
        while i < args.count {
            if args[i] == "-C" || args[i] == "-c" { i += 2 } else if args[i].hasPrefix("-") { i += 1 } else { return args[i] }
        }
        return nil
    }

    /// False when the repository or a submodule names a program, points git at another folder, or could not be read.
    static func runsNothing(_ folder: String, ask: ([String]) -> CommandResult?) -> Bool {
        var pending = [top(folder)]
        var seen = Set<String>()
        while let repo = pending.popLast() {
            guard seen.insert(repo).inserted else { continue }
            func read(_ args: [String]) -> CommandResult? {
                ask(["-C", repo, "-c", "core.fsmonitor=false"] + args).flatMap { $0.status == 0 ? $0 : nil }
            }
            guard seen.count <= maxRepositories,
                // An empty answer: git takes this very folder as the top. A broken `.git` sends it to a repository
                // further up, and `ls-files` here would leave out that one's submodules.
                let up = read(["rev-parse", "--show-cdup"]), up.output.allSatisfy(\.isWhitespace),
                let config = read(["config", "--show-scope", "--list", "-z"]), isHarmless(config.output, repo: repo),
                let files = read(["ls-files", "--stage", "-z"])
            else { return false }
            // "160000 <commit> <stage>\t<path>" is a submodule, listed in `.gitmodules` or not.
            for entry in files.output.split(separator: "\0") where entry.hasPrefix("160000 ") {
                guard let tab = entry.firstIndex(of: "\t") else { return false }
                let inner = repo + "/" + entry[entry.index(after: tab)...]
                if Paths.exists(inner + "/.git") { pending.append(inner) }
            }
        }
        return true
    }

    /// `git config --show-scope --list -z`: a scope, then "name\nvalue" (or only the name), each ended by NUL.
    static func isHarmless(_ output: String, repo: String) -> Bool {
        let fields = output.split(separator: "\0", omittingEmptySubsequences: false).dropLast()
        guard fields.count.isMultiple(of: 2) else { return false }
        for i in stride(from: 0, to: fields.count, by: 2) {
            // The user's own settings and the system's. Everything else came with the repository, or git cannot tell.
            if ["system", "global", "command"].contains(fields[i]) { continue }
            let parts = fields[i + 1].split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
            let name = parts[0].lowercased()
            // Git LFS, a filter the user may have for every project, starts what a project names in these two.
            if ["filter.", "lfs.extension.", "lfs.customtransfer."].contains(where: name.hasPrefix) { return false }
            if name == "core.worktree" {
                // A submodule names its own folder here. Any other folder, and git's answers are about that one.
                guard parts.count == 2, let dir = Dependencies.gitDir(repo),
                    isSame(parts[1].hasPrefix("/") ? String(parts[1]) : dir + "/" + parts[1], repo)
                else { return false }
            }
        }
        return true
    }

    /// The folder git takes as the repository's: the nearest one at or above `folder` with a `.git`.
    private static func top(_ folder: String) -> String {
        var p = folder
        while p.count > 1 {
            if Paths.exists(p + "/.git") { return p }
            p = (p as NSString).deletingLastPathComponent
        }
        return folder
    }

    private static func isSame(_ a: String, _ b: String) -> Bool {
        var x = stat(), y = stat()
        return stat(a, &x) == 0 && stat(b, &y) == 0 && x.st_dev == y.st_dev && x.st_ino == y.st_ino
    }
}
