// Hooks and MCP servers in AI tools' settings that run a program which is gone. Which files hold them, the 1 MiB limit
// and never showing what they hold (they may carry keys) follow another project (NOTICE).
// Shapes checked 2026-12-13: code.claude.com/docs/en/hooks and /mcp, modelcontextprotocol.io
// (claude_desktop_config.json), the Codex docs for hooks.json and `[mcp_servers.*]`, Cursor's docs for hooks.json and
// mcp.json.
import CryptoKit
import Darwin
import Foundation

public struct ToolConfigFile: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// `hooks` → event → handlers, at any depth (Claude Code, Codex, Cursor).
        case jsonHooks
        /// `mcpServers` → name → server; `projects.<path>.mcpServers` too when `perProject`.
        case jsonMCP(perProject: Bool)
        /// `[mcp_servers.<name>]` tables.
        case tomlMCP
    }

    public var path: String
    public var tool: String
    public var kind: Kind
    /// Process names (or the first word they were started with) of the tool that reads the file.
    public var processes: [String]
}

public struct ToolConfigEntry: Sendable, Equatable, Identifiable {
    public enum Place: Sendable, Equatable, Hashable {
        case json([JSONStep])
        case toml([String])
    }

    public var id: String { file + "#" + "\(place)" }
    public var file: String
    public var tool: String
    public var name: String
    /// The path that no longer exists. Never the rest of the command: it may hold a key.
    public var missing: String
    public var place: Place
}

public struct ToolConfigReport: Sendable, Equatable {
    public var offered: [ToolConfigEntry] = []
    /// Entries and whole files kept, with the reason. `path` is the file, or the file and the entry's name.
    public var kept: [Refusal] = []
    public init() {}
}

public struct ToolConfigEdit: Sendable, Equatable {
    public var file: String
    public var original: Data
    public var edited: Data
    public var removed: [ToolConfigEntry]
    public var mode: mode_t
}

public enum ToolConfigError: Error, Equatable, LocalizedError {
    case changed(String)
    case cannotEdit(String)
    case cannotWrite(String)

    public var errorDescription: String? {
        switch self {
        case .changed(let f): "\((f as NSString).lastPathComponent) changed while it was being checked, so it was left alone."
        case .cannotEdit(let f): "\((f as NSString).lastPathComponent) could not be changed safely, so it was left alone."
        case .cannotWrite(let f): "\((f as NSString).lastPathComponent) could not be written."
        }
    }
}

public struct ToolConfigs: Sendable {
    public static let maxBytes = 1 << 20
    /// A hook may be added before its script is written.
    public static let quietSeconds: Int64 = 86_400
    /// Run with their first argument as the program: a missing script makes them orphaned.
    static let interpreters: Set<String> = ["node", "python3", "bash", "sh", "zsh"]

    public var home: String
    /// The running processes; nil when they cannot be listed, which holds every file.
    public var processes: @Sendable () -> [ProcessCommand]?

    public init(home: String = Paths.home, processes: @escaping @Sendable () -> [ProcessCommand]? = { Processes.commands() }) {
        self.home = home
        self.processes = processes
    }

    /// The files, for `~/.claude` and every `~/.claude-*` config folder.
    public func files() -> [ToolConfigFile] {
        let claude = ["claude"], desktop = ["Claude"], codex = ["codex", "Codex"], cursor = ["Cursor", "cursor-agent"]
        var out: [ToolConfigFile] = []
        for dir in ToolPlaces.claudeConfigDirs(home: home) {
            out.append(ToolConfigFile(path: dir + "/settings.json", tool: "Claude Code", kind: .jsonHooks, processes: claude))
            if dir != home + "/.claude" {
                out.append(
                    ToolConfigFile(path: dir + "/.claude.json", tool: "Claude Code", kind: .jsonMCP(perProject: true), processes: claude))
            }
        }
        out += [
            ToolConfigFile(path: home + "/.claude.json", tool: "Claude Code", kind: .jsonMCP(perProject: true), processes: claude),
            ToolConfigFile(
                path: home + "/Library/Application Support/Claude/claude_desktop_config.json", tool: "Claude app",
                kind: .jsonMCP(perProject: false),
                processes: desktop),
            ToolConfigFile(path: home + "/.codex/hooks.json", tool: "Codex", kind: .jsonHooks, processes: codex),
            ToolConfigFile(path: home + "/.codex/config.toml", tool: "Codex", kind: .tomlMCP, processes: codex),
            ToolConfigFile(path: home + "/.cursor/hooks.json", tool: "Cursor", kind: .jsonHooks, processes: cursor),
            ToolConfigFile(path: home + "/.cursor/mcp.json", tool: "Cursor", kind: .jsonMCP(perProject: false), processes: cursor),
        ]
        return out
    }

    // MARK: Reading

    public func report(now: Date = Date()) -> ToolConfigReport {
        let running = processes()
        var r = ToolConfigReport()
        for file in files() {
            switch check(file, running: running, now: now) {
            case .none: continue
            case .held(let why): r.kept.append(Refusal(path: file.path, reason: why))
            case .read(_, let offered, let kept):
                r.offered += offered
                r.kept += kept
            }
        }
        return r
    }

    enum Check {
        case none
        /// The whole file stays.
        case held(String)
        case read(Data, offered: [ToolConfigEntry], kept: [Refusal])
    }

    /// Reads one file and proves each entry. Every check that holds the whole file comes first.
    func check(_ file: ToolConfigFile, running: [ProcessCommand]?, now: Date) -> Check {
        Dataless.offline {
            var st = stat()
            guard lstat(file.path, &st) == 0 else { return .none }
            if (st.st_mode & S_IFMT) == S_IFLNK { return .held("File is managed elsewhere") }
            guard (st.st_mode & S_IFMT) == S_IFREG else { return .none }
            if st.st_flags & (Dataless.flag | Dataless.testFlag) != 0 { return .held("Only in iCloud, not read") }
            if st.st_size > Self.maxBytes { return .held("File is over 1 MB, not read") }
            guard let data = FileManager.default.contents(atPath: file.path), data.count <= Self.maxBytes else {
                return .held("Couldn't read the file")
            }
            guard let (entries, kept) = Self.entries(file, data, home: home) else { return .held("File couldn't be read as settings") }
            if entries.isEmpty { return .read(data, offered: [], kept: kept) }
            if Int64(now.timeIntervalSince1970) - Int64(st.st_mtimespec.tv_sec) < Self.quietSeconds {
                return .held("Changed in the last day")
            }
            guard let running else { return .held("Couldn't list running apps") }
            if Self.runs(file.processes, running) { return .held("In use now") }
            return .read(data, offered: entries, kept: kept)
        }
    }

    /// The tool runs: a process by that name, or one started as that command (Claude Code's binary is named after its
    /// version, so only its first argument says `claude`).
    static func runs(_ names: [String], _ running: [ProcessCommand]) -> Bool {
        running.contains { p in
            names.contains(p.name) || names.contains(((p.args.first ?? "") as NSString).lastPathComponent)
        }
    }

    /// Orphaned entries and kept ones of a file's text. Nil when it does not parse.
    static func entries(_ file: ToolConfigFile, _ data: Data, home: String) -> ([ToolConfigEntry], [Refusal])? {
        var offered: [ToolConfigEntry] = []
        var kept: [Refusal] = []
        func judge(_ name: String, _ argv: [String]?, url: Bool, _ place: ToolConfigEntry.Place, home: String) {
            let label = file.path + " · " + name
            if url { kept.append(Refusal(path: label, reason: "Connects to a web address")); return }
            guard let argv, !argv.isEmpty else {
                kept.append(Refusal(path: label, reason: "Runs a shell line, so it can't be checked")); return
            }
            switch proof(argv, home: home) {
            case .orphaned(let missing):
                offered.append(ToolConfigEntry(file: file.path, tool: file.tool, name: name, missing: missing, place: place))
            case .kept(let why): kept.append(Refusal(path: label, reason: why))
            }
        }
        switch file.kind {
        case .tomlMCP:
            guard let text = String(data: data, encoding: .utf8), let doc = TOMLValue.document(text) else { return nil }
            guard case .table(let servers)? = doc["mcp_servers"] else { return ([], []) }
            for (name, server) in servers.sorted(by: { $0.key < $1.key }) {
                let place = ToolConfigEntry.Place.toml(["mcp_servers", name])
                var argv: [String]?
                if let cmd = server["command"]?.string {
                    argv = [cmd]
                    if case .array(let args)? = server["args"] {
                        let words = args.compactMap(\.string)
                        if words.count != args.count { argv = nil } else { argv! += words }
                    }
                }
                let entryName = "MCP server \(name)"
                // Only a table with a header of its own can be cut out by itself.
                if argv != nil, server["url"] == nil, TOMLTables.span(of: ["mcp_servers", name], in: text) == nil {
                    kept.append(Refusal(path: file.path + " · " + entryName, reason: "Written in a form this page doesn't change"))
                    continue
                }
                judge(entryName, argv, url: server["url"] != nil, place, home: home)
            }
        case .jsonHooks, .jsonMCP:
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], JSONSpans.parse([UInt8](data)) != nil else {
                return nil
            }
            if case .jsonHooks = file.kind {
                for (path, handler) in hookHandlers(root["hooks"], at: [.key("hooks")]) {
                    let event = path.dropFirst().first.flatMap { if case .key(let k) = $0 { k } else { nil } } ?? "hook"
                    let argv = (handler["command"] as? String).flatMap(ShellWords.split)
                    judge("Hook (\(event))", argv, url: false, .json(path), home: home)
                }
            } else {
                var servers: [([JSONStep], String, [String: Any])] = []
                for (name, v) in (root["mcpServers"] as? [String: Any] ?? [:]).sorted(by: { $0.key < $1.key }) {
                    if let d = v as? [String: Any] { servers.append(([.key("mcpServers"), .key(name)], name, d)) }
                }
                if case .jsonMCP(true) = file.kind {
                    for (project, v) in (root["projects"] as? [String: Any] ?? [:]).sorted(by: { $0.key < $1.key }) {
                        for (name, s) in ((v as? [String: Any])?["mcpServers"] as? [String: Any] ?? [:]).sorted(by: { $0.key < $1.key }) {
                            if let d = s as? [String: Any] {
                                let label = "\(name) (\((project as NSString).lastPathComponent))"
                                servers.append(([.key("projects"), .key(project), .key("mcpServers"), .key(name)], label, d))
                            }
                        }
                    }
                }
                for (path, name, server) in servers {
                    let url = server["url"] != nil || ["http", "sse", "streamable-http"].contains(server["type"] as? String ?? "")
                    judge("MCP server \(name)", mcpArgv(server), url: url, .json(path), home: home)
                }
            }
        }
        return (offered, kept)
    }

    /// A server's program and arguments. A command with spaces and no `args` is read as a shell line.
    static func mcpArgv(_ server: [String: Any]) -> [String]? {
        guard let cmd = server["command"] as? String else { return nil }
        guard let args = server["args"] else { return cmd.contains(" ") ? ShellWords.split(cmd) : [cmd] }
        guard let list = args as? [Any] else { return nil }
        let words = list.compactMap { $0 as? String }
        return words.count == list.count ? [cmd] + words : nil
    }

    /// Every object with a `command` that sits in an array under `hooks`, with where it is.
    static func hookHandlers(_ value: Any?, at path: [JSONStep]) -> [([JSONStep], [String: Any])] {
        var out: [([JSONStep], [String: Any])] = []
        if let d = value as? [String: Any] {
            for k in d.keys.sorted() { out += hookHandlers(d[k], at: path + [.key(k)]) }
        } else if let a = value as? [Any] {
            for (i, v) in a.enumerated() {
                if let d = v as? [String: Any], d["command"] != nil {
                    out.append((path + [.index(i)], d))
                } else {
                    out += hookHandlers(v, at: path + [.index(i)])
                }
            }
        }
        return out
    }

    // MARK: Proof

    enum Proof: Equatable {
        case orphaned(String)
        case kept(String)
    }

    /// Orphaned only when the program, or the script an interpreter runs, is a full path in a folder this checks and
    /// that path is gone. A bare name, a URL or a path on another disk is never orphaned.
    static func proof(_ argv: [String], home: String) -> Proof {
        if hasVariable(argv[0]) { return .kept("Uses a variable, so it can't be checked") }
        let exe = expand(argv[0], home: home)
        if exe.hasPrefix("/") {
            guard checkable(exe, home: home) else { return .kept("Runs a program outside the folders this checks") }
            if missing(exe, home: home) { return .orphaned(exe) }
            guard interpreters.contains((exe as NSString).lastPathComponent) else { return .kept("The program is still there") }
        } else if !interpreters.contains(exe) {
            return .kept("Runs a command by name, so it can't be checked")
        }
        guard argv.count > 1 else { return .kept("Runs a command by name, so it can't be checked") }
        if hasVariable(argv[1]) { return .kept("Uses a variable, so it can't be checked") }
        let script = expand(argv[1], home: home)
        guard script.hasPrefix("/") else { return .kept("Runs a command by name, so it can't be checked") }
        guard checkable(script, home: home) else { return .kept("Runs a program outside the folders this checks") }
        return missing(script, home: home) ? .orphaned(script) : .kept("The program is still there")
    }

    /// A `$` anywhere but a leading `$HOME/` or `${HOME}/`. Claude Code fills in `${VAR}` and `${VAR:-default}` in an
    /// MCP server's `command` and `args` when it starts it (code.claude.com/docs/en/mcp, checked 2026-12-13), Cursor
    /// `${env:VAR}` and `${userHome}`: the path it runs is not the text written, so it is never judged gone.
    static func hasVariable(_ word: String) -> Bool {
        var rest = Substring(word)
        for prefix in ["$HOME/", "${HOME}/"] where rest.hasPrefix(prefix) {
            rest = rest.dropFirst(prefix.count)
            break
        }
        return rest.contains("$")
    }

    static func expand(_ word: String, home: String) -> String {
        for prefix in ["~/", "$HOME/", "${HOME}/"] where word.hasPrefix(prefix) { return home + "/" + word.dropFirst(prefix.count) }
        return word
    }

    /// Under the home folder, `/usr/local`, `/opt/homebrew` or `/Applications`, as a plain full path.
    static func checkable(_ path: String, home: String) -> Bool {
        guard !path.contains("/../"), !path.contains("/./"), !path.hasSuffix("/.."), !path.contains("//") else { return false }
        return ([home] + Paths.homebrewPrefixes + ["/Applications"]).contains { path.hasPrefix($0 + "/") }
    }

    /// Gone for sure: `lstat` says there is no such file (not "can't tell", as for a folder only in iCloud), and the
    /// nearest folder above it that is there is a plain folder under the same root. Through a link (`~/dev` to a disk
    /// that is not plugged in) it can't be told, so it is not gone.
    static func missing(_ path: String, home: String = Paths.home) -> Bool {
        var st = stat()
        if lstat(path, &st) == 0 { return false }
        guard errno == ENOENT || errno == ENOTDIR else { return false }
        var parent = (path as NSString).deletingLastPathComponent
        while parent.count > 1, lstat(parent, &st) != 0 { parent = (parent as NSString).deletingLastPathComponent }
        guard parent.count > 1, (st.st_mode & S_IFMT) == S_IFDIR, let real = realpath(parent, nil) else { return false }
        defer { free(real) }
        let resolved = String(cString: real)
        guard resolved == parent || resolved == Self.realHome(home) + parent.dropFirst(home.count) else { return false }
        return checkable(path, home: home)
    }

    /// The home folder with its own links resolved (`/Users/x` is plain, but a test's `/var/...` is `/private/var/...`).
    static func realHome(_ home: String) -> String {
        guard let real = realpath(home, nil) else { return home }
        defer { free(real) }
        return String(cString: real)
    }

    // MARK: Editing

    /// Reads the file again and proves the entries again, then cuts each one out. The result must parse to the original
    /// minus exactly those entries. Throws when the file changed, or when the cut is not clean: nothing is changed then.
    public func prepare(_ file: ToolConfigFile, entries ids: Set<String>, now: Date = Date()) throws -> ToolConfigEdit {
        guard case .read(let data, let offered, _) = check(file, running: processes(), now: now) else {
            throw ToolConfigError.changed(file.path)
        }
        let chosen = offered.filter { ids.contains($0.id) }
        guard chosen.count == ids.count, !chosen.isEmpty else { throw ToolConfigError.changed(file.path) }
        let edited: Data
        switch file.kind {
        case .tomlMCP:
            guard var text = String(data: data, encoding: .utf8) else { throw ToolConfigError.cannotEdit(file.path) }
            for e in chosen {
                guard case .toml(let path) = e.place, let next = TOMLTables.removing(path, from: text) else {
                    throw ToolConfigError.cannotEdit(file.path)
                }
                text = next
            }
            edited = Data(text.utf8)
        case .jsonHooks, .jsonMCP:
            let paths = chosen.compactMap { e -> [JSONStep]? in if case .json(let p) = e.place { p } else { nil } }
            guard paths.count == chosen.count, let out = Self.cut(paths, from: data) else { throw ToolConfigError.cannotEdit(file.path) }
            edited = out
        }
        var st = stat()
        guard lstat(file.path, &st) == 0 else { throw ToolConfigError.changed(file.path) }
        return ToolConfigEdit(file: file.path, original: data, edited: edited, removed: chosen, mode: st.st_mode & 0o7777)
    }

    /// The JSON text with every path cut out, the last positions first so earlier ones still point where they did.
    /// Checked against the parsed original with the same entries removed.
    static func cut(_ paths: [[JSONStep]], from data: Data) -> Data? {
        guard var expected = try? JSONSerialization.jsonObject(with: data) else { return nil }
        var bytes = [UInt8](data)
        for path in paths.sorted(by: { later($0, $1) }) {
            guard let next = JSONSpans.removing(path, from: bytes), let value = JSONSpans.removing(path, from: expected) else { return nil }
            bytes = next
            expected = value
        }
        let out = Data(bytes)
        guard let after = try? JSONSerialization.jsonObject(with: out), (after as AnyObject).isEqual(expected) else { return nil }
        return out
    }

    /// `a` comes after `b` in the document order of their steps.
    static func later(_ a: [JSONStep], _ b: [JSONStep]) -> Bool {
        for (x, y) in zip(a, b) where x != y {
            switch (x, y) {
            case (.index(let i), .index(let j)): return i > j
            case (.key(let k), .key(let l)): return k > l
            default: return false
            }
        }
        return a.count > b.count
    }

    /// Copies the file as it is now into `folder` for the backup. Returns the copy's path.
    public static func backup(_ edit: ToolConfigEdit, into folder: String) throws -> String {
        let fm = FileManager.default
        try fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
        var path = folder + "/" + (edit.file as NSString).lastPathComponent
        var n = 2
        while Paths.exists(path) {
            path = folder + "/\(n)-" + (edit.file as NSString).lastPathComponent
            n += 1
        }
        guard fm.createFile(atPath: path, contents: edit.original, attributes: [.posixPermissions: 0o600]) else {
            throw ToolConfigError.cannotWrite(path)
        }
        return path
    }

    /// Writes the edited text over the file, only if the file is still exactly what was read: a new file in `scratch`
    /// with the same permissions, renamed over the original. Returns the hash of what was written.
    public static func write(_ edit: ToolConfigEdit, scratch: String) throws -> String {
        try replace(edit.file, with: edit.edited, mode: edit.mode, scratch: scratch, ifHash: hash(edit.original))
    }

    /// Puts the backup's bytes back, only if the file is still what was written (`written`, a hash). False: it changed
    /// since, and was left alone.
    public static func restore(_ file: String, from backup: String, written: String, scratch: String) throws -> Bool {
        guard let data = FileManager.default.contents(atPath: backup) else { throw ToolConfigError.cannotWrite(file) }
        var st = stat()
        guard lstat(file, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { return false }
        do {
            _ = try replace(file, with: data, mode: st.st_mode & 0o7777, scratch: scratch, ifHash: written)
            return true
        } catch ToolConfigError.changed {
            return false
        }
    }

    private static func replace(_ file: String, with data: Data, mode: mode_t, scratch: String, ifHash: String) throws -> String {
        var st = stat()
        guard lstat(file, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, let now = FileManager.default.contents(atPath: file),
            hash(now) == ifHash
        else { throw ToolConfigError.changed(file) }
        try FileManager.default.createDirectory(atPath: scratch, withIntermediateDirectories: true)
        let temp = scratch + "/." + (file as NSString).lastPathComponent + "-" + UUID().uuidString
        guard FileManager.default.createFile(atPath: temp, contents: data, attributes: [.posixPermissions: 0o600]),
            chmod(temp, mode) == 0, rename(temp, file) == 0
        else {
            unlink(temp)  // our own temp copy, never the user's file
            throw ToolConfigError.cannotWrite(file)
        }
        return hash(data)
    }

    public static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// Splits a hook's command line into words, only when it is a plain list of words: no pipes, `&&`, `;`, `$(`,
/// backticks, redirections, globs or braces, or variables other than `$HOME`. Quotes are taken off; a backslash makes it unreadable.
enum ShellWords {
    static func split(_ line: String) -> [String]? {
        for bad in ["|", "&", ";", "$(", "`", ">", "<", "\\", "\n", "*", "?", "[", "{"] where line.contains(bad) { return nil }
        var words: [String] = []
        var word = ""
        var quote: Character?
        var started = false
        for c in line {
            if let q = quote {
                if c == q { quote = nil } else { word.append(c) }
            } else if c == "\"" || c == "'" {
                quote = c
                started = true
            } else if c == " " || c == "\t" {
                if started { words.append(word) }
                word = ""
                started = false
            } else {
                word.append(c)
                started = true
            }
        }
        guard quote == nil else { return nil }
        if started { words.append(word) }
        // `FOO=bar cmd` sets a variable first; `$VAR` other than HOME is unknown here.
        guard let first = words.first, !first.contains("=") else { return nil }
        for w in words where w.contains("$") && !(w.hasPrefix("$HOME/") || w.hasPrefix("${HOME}/")) { return nil }
        return words
    }
}
