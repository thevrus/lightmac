import Darwin
import Foundation

/// The folders the user's own LaunchAgents run from. An agent that is idle, scheduled or between restarts has no process
/// for the "is anything running in the project" check to find, yet removing its project's `node_modules`, `.venv` or
/// build output breaks it at its next start. Ported from another project (NOTICE):
/// the same keys, a malformed plist skipped, an unreadable one failing closed. Read-only.
public enum LaunchAgentRefs {
    /// Each path a plist straight inside `home/Library/LaunchAgents` may run from or use (`paths(in:)`), with what names
    /// it. `~` is the home folder; each path is real as far as it exists. No folder: none. nil when the folder, or a plist
    /// in it, cannot be read: a caller holds every project then.
    public static func read(home: String) -> [(path: String, by: String)]? {
        let dir = LaunchJobs.userAgents(home: home)
        var st = stat()
        if lstat(dir, &st) != 0 { return errno == ENOENT ? [] : nil }
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return nil }
        var out: [(path: String, by: String)] = []
        for name in names.sorted() where name.hasSuffix(".plist") && !name.hasPrefix(".") {
            let file = dir + "/" + name
            // A link to nothing names nothing; one to a file reads through (a dotfiles checkout often links its agents).
            if stat(file, &st) != 0 { if errno == ENOENT { continue } else { return nil } }
            guard (st.st_mode & S_IFMT) == S_IFREG else { continue }
            // Root-owned 0600 plists exist: one that cannot be read may still name a project.
            guard let data = FileManager.default.contents(atPath: file) else { return nil }
            // One malformed plist must not stop the others.
            guard let plist = Plist.dictionary(data) else { continue }
            var seen = Set<String>()
            for raw in paths(in: plist, home: home) {
                if let p = canonical(raw, home: home), seen.insert(p).inserted { out.append((p, "the login item \(name)")) }
            }
        }
        return out
    }

    /// Build folders of a project a LaunchAgent runs from, or of any project when the agents cannot be read, wait for
    /// the user at `review`. Only candidates that name their project (`Scanner.Candidate.project`) are looked at;
    /// `agents` is read once, and only when there is one.
    static func hold(_ found: [Scanner.Candidate], agents read: () -> [(path: String, by: String)]?) -> [Scanner.Candidate] {
        guard found.contains(where: { $0.project != nil }) else { return found }
        let agents = read()
        var byProject: [String: String?] = [:]
        return found.map { c in
            guard let project = c.project else { return c }
            let why: String?
            if let known = byProject[project] {
                why = known
            } else {
                let name = (project as NSString).lastPathComponent
                why = agents.map { first(in: $0, inside: project).map { "\($0.by) runs from \(name)" } } ?? unreadable
                byProject[project] = why
            }
            guard let why else { return c }
            var c = c
            var v = c.verdict ?? Verdict()
            v.floor = max(v.floor ?? .review, .review)
            v.reasons.insert(why, at: 0)
            v.guarded = true
            c.verdict = v
            return c
        }
    }

    /// The values that may name a path: every known key, since a missed path loses a project
    /// and an extra one only holds a folder. `Program`, `WorkingDirectory`, the standard streams, `WatchPaths` and
    /// `QueueDirectories` as written; every argument and every environment value read as a shell would split it
    /// (`tokens`), and each token, or what follows its first `=`, split on `:` as `PATH` is. A relative token counts
    /// from `WorkingDirectory`. `~`, `$HOME` and `${HOME}` are the home folder.
    static func paths(in plist: [String: Any], home: String = "") -> [String] {
        var out: [String] = []
        let wd = (plist["WorkingDirectory"] as? String).map { expandHome($0, home: home) }
        for key in ["Program", "WorkingDirectory", "RootDirectory", "StandardInPath", "StandardOutPath", "StandardErrorPath"] {
            if let s = plist[key] as? String { out.append(s) }
        }
        for key in ["WatchPaths", "QueueDirectories"] { out += (plist[key] as? [Any] ?? []).compactMap { $0 as? String } }
        var texts = LaunchJobs.arguments(plist, allStrings: false) ?? []
        if let env = plist["EnvironmentVariables"] as? [String: Any] { texts += env.keys.sorted().compactMap { env[$0] as? String } }
        for text in texts {
            // A whole argument is one path even with spaces in it (`/Users/me/My Projects/run.sh`).
            out.append(text)
            for token in tokens(text) {
                var parts = [token]
                if let eq = token.firstIndex(of: "=") { parts.append(String(token[token.index(after: eq)...])) }
                for part in parts {
                    for piece in [part] + part.split(separator: ":").map(String.init) {
                        let p = expandHome(piece, home: home)
                        if p.hasPrefix("/") || p.hasPrefix("~") {
                            out.append(p)
                        } else if let wd, !p.isEmpty, !p.hasPrefix("-"), !p.hasPrefix("$") {
                            out.append(wd + "/" + p)
                        }
                    }
                }
            }
        }
        return out
    }

    /// The words of a shell command line: split at blanks and at `;`, `&`, `|`, `(`, `)`, `<`, `>` and backquotes, with
    /// quotes and backslashes taken out as the shell does; then the same text split without regard to quotes, so an
    /// unbalanced quote loses nothing. Over-reads on purpose: a word that is no path names nothing on disk.
    static func tokens(_ text: String) -> [String] {
        let breaks: Set<Character> = [";", "&", "|", "(", ")", "<", ">", "`"]
        var out: [String] = []
        var word = ""
        var quote: Character?
        var escaped = false
        for ch in text {
            if escaped {
                word.append(ch)
                escaped = false
            } else if let q = quote {
                if ch == q {
                    quote = nil
                } else if ch == "\\" && q == "\"" {
                    escaped = true
                } else {
                    word.append(ch)
                }
            } else if ch == "\\" {
                escaped = true
            } else if ch == "\"" || ch == "'" {
                quote = ch
            } else if ch.isWhitespace || breaks.contains(ch) {
                if !word.isEmpty { out.append(word) }
                word = ""
            } else {
                word.append(ch)
            }
        }
        if !word.isEmpty { out.append(word) }
        let loose = text.split { $0.isWhitespace || breaks.contains($0) || $0 == "\"" || $0 == "'" }.map(String.init)
        let seen = Set(out)
        return out + loose.filter { !seen.contains($0) }
    }

    /// `$HOME` and `${HOME}` at the start of a path, as the shell an agent runs would read them.
    private static func expandHome(_ s: String, home: String) -> String {
        guard !home.isEmpty else { return s }
        for prefix in ["${HOME}", "$HOME"] where s == prefix || s.hasPrefix(prefix + "/") { return home + s.dropFirst(prefix.count) }
        return s
    }

    /// An absolute path, or `~`-relative, with links resolved as far as it exists and the rest kept as written.
    /// nil for anything else and for `/`.
    static func canonical(_ raw: String, home: String) -> String? {
        var path: String
        if raw == "~" {
            path = home
        } else if raw.hasPrefix("~/") {
            path = home + raw.dropFirst()
        } else if raw.hasPrefix("/") {
            path = raw
        } else {
            return nil
        }
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        guard path != "/" else { return nil }
        // A dead network mount blocks `lstat` and `realpath`: such a path is kept as written, `..` folded.
        if Processes.onNetworkVolume(path) { return fold(path) }
        var head = path, tail: [String] = []
        var st = stat()
        while head.count > 1, lstat(head, &st) != 0 {
            tail.insert((head as NSString).lastPathComponent, at: 0)
            head = (head as NSString).deletingLastPathComponent
        }
        let real = Paths.resolved(head)
        return fold((real == "/" ? "" : real) + tail.map { "/" + $0 }.joined())
    }

    /// `.` and `..` taken out of an absolute path by its words alone; nil for `/`.
    private static func fold(_ path: String) -> String? {
        var parts: [Substring] = []
        for part in path.split(separator: "/") {
            if part == "." { continue }
            if part == ".." { _ = parts.popLast() } else { parts.append(part) }
        }
        return parts.isEmpty ? nil : "/" + parts.joined(separator: "/")
    }

    /// The first path that is `project` or inside it, either as written or as the disk resolves it.
    static func first(in refs: [(path: String, by: String)], inside project: String) -> (path: String, by: String)? {
        let roots = Set([project, Paths.resolved(project)])
        return refs.first { r in roots.contains { IgnoreList.inside(r.path, $0) } }
    }

    /// Why a project stays when the LaunchAgents cannot be read.
    static let unreadable = "your login items (~/Library/LaunchAgents) could not be read, so one may run from this project"
}
