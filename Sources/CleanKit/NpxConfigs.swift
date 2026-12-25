// The packages AI tools start with `npx` or `bunx`: an MCP server or hook a tool runs every day lives in
// `~/.npm/_npx/<hash>` (or is cloned from bun's cache), and starting it again writes nothing there. The entry's age is
// its install age, not proof it is unused (orchestrator ruling, 2026-12-13), so an entry holding a package one of these
// files names is never offered, and neither is an entry a path in them points into.
// The files are those the AI Tools page reads (`ToolConfigs.files`), Gemini's settings, other editors' MCP settings
// (`editorFiles`), the project files of every project Claude Code or Cursor lists, and Claude Code plugins' own.
// Read-only. When in doubt an entry stays: a file that cannot be read holds every entry. Comments and trailing commas
// (JSONC: VS Code, Zed, opencode) are taken out before a file is parsed; anything else that does not parse still holds.
import Darwin
import Foundation

struct ConfigStarts: Sendable, Equatable {
    /// Packages started with `npx` or `npm exec`; nil when one cannot be told apart (every `_npx` entry stays).
    var npx: Set<String>? = []
    /// Packages started with `bunx` or `bun x`; nil when one cannot be told apart (every bun entry stays).
    var bunx: Set<String>? = []
    /// A held bunx package depends on a git or tarball package: every bun entry `bunPackage` cannot name stays.
    var bunUnnamed = false
    /// Every string in the settings that holds a path, `~` and `$HOME` written out: an entry one names stays.
    var paths: [String] = []
}

enum NpxConfigs {
    /// Larger files are not read, and hold every entry.
    static let maxBytes = 32 << 20
    /// How deep the plugin folders are looked through for their settings.
    static let pluginDepth = 8

    enum Runner { case npx, bunx }

    /// Every settings file to read. nil when a list of them (a project list, the plugin folders) cannot be read, naming
    /// in `unreadable` the file or folder that made it nil.
    static func files(home: String, unreadable: inout String?) -> [String]? {
        var out = ToolConfigs(home: home, processes: { [] }).files().map(\.path)
        out.append(home + "/.gemini/settings.json")
        out += editorFiles(home: home)
        // Project files: `.mcp.json` and `.cursor/mcp.json`, and the project's own Claude Code settings (hooks).
        var projects: [String] = []
        for f in out where f.hasSuffix("/.claude.json") {
            guard let listed = claudeProjects(f) else {
                unreadable = f
                return nil
            }
            projects += listed
        }
        guard let cursor = cursorProjects(home: home) else {
            unreadable = cursorStorage(home: home)
            return nil
        }
        projects += cursor
        for p in projects {
            out += [
                p + "/.mcp.json", p + "/.cursor/mcp.json", p + "/.claude/settings.json", p + "/.claude/settings.local.json",
            ]
        }
        for dir in ToolPlaces.claudeConfigDirs(home: home) {
            guard let found = pluginFiles(dir + "/plugins") else {
                unreadable = dir + "/plugins"
                return nil
            }
            out += found
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0).inserted }
    }

    /// Other tools' user MCP settings, read whole: a `command` anywhere in them counts (holding more is safe).
    /// Shapes checked 2026-12-13 against each tool's docs:
    /// - VS Code: the profile `mcp.json` (`servers.<name>.command` + `args`) in its user folder, and the older
    ///   `mcp.servers` in `settings.json`; Copilot's own `~/.copilot/mcp-config.json` (`mcpServers`).
    /// - Windsurf: `~/.codeium/windsurf/mcp_config.json` (`mcpServers`); its successor Devin `~/.config/devin/mcp_config.json`.
    /// - Zed: `context_servers` in `~/.config/zed/settings.json`; `command` a string beside `args`, or (older) `{path, args}`.
    /// - opencode: `~/.config/opencode/opencode.json` or `.jsonc`, `mcp[.servers].<name>.command` an array of words.
    static func editorFiles(home: String) -> [String] {
        let code = ToolPlaces.editorUser("Code", home: home)
        return [
            code + "/mcp.json", code + "/settings.json", home + "/.copilot/mcp-config.json",
            home + "/.codeium/windsurf/mcp_config.json", home + "/.config/devin/mcp_config.json",
            home + "/.config/zed/settings.json",
            home + "/.config/opencode/opencode.json", home + "/.config/opencode/opencode.jsonc",
        ]
    }

    /// What the settings start. nil when one of them exists and cannot be read: then no entry can be told apart and
    /// every one stays. `unreadable` names the file or folder that made it nil, for the scan's trace.
    static func read(home: String, unreadable: inout String?) -> ConfigStarts? {
        guard let files = files(home: home, unreadable: &unreadable) else { return nil }
        var out = ConfigStarts()
        for f in files {
            guard let doc = document(f) else {
                unreadable = f
                return nil
            }
            guard let doc = doc else { continue }
            for argv in commands(doc) {
                let npx = packages(argv, .npx), bunx = packages(argv, .bunx)
                out.npx = npx.flatMap { n in out.npx?.union(n) }
                out.bunx = bunx.flatMap { n in out.bunx?.union(n) }
            }
            out.paths += strings(doc).map { expand($0, home: home) }.filter { $0.contains("/") }
        }
        return out
    }

    // MARK: Files

    /// A parsed settings file: `.some(nil)` when there is no such file, nil when it cannot be read or parsed.
    enum Doc { case json(Any), toml(TOMLValue) }

    static func document(_ file: String) -> Doc?? {
        Dataless.offline {
            var st = stat()
            // A link reads through: a dotfiles checkout often links these. A project folder that is gone has none.
            if stat(file, &st) != 0 { return errno == ENOENT || errno == ENOTDIR ? .some(nil) : nil }
            guard (st.st_mode & S_IFMT) == S_IFREG else { return .some(nil) }
            if st.st_flags & (Dataless.flag | Dataless.testFlag) != 0 || st.st_size > maxBytes { return nil }
            guard let data = FileManager.default.contents(atPath: file) else { return nil }
            if file.hasSuffix(".toml") {
                guard let text = String(data: data, encoding: .utf8), let doc = TOMLValue.document(text) else { return nil }
                return .toml(doc)
            }
            if let root = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) { return .json(root) }
            guard let plain = withoutComments(data),
                let root = try? JSONSerialization.jsonObject(with: plain, options: [.fragmentsAllowed])
            else { return nil }
            return .json(root)
        }
    }

    /// JSONC as plain JSON: `//` and `/* */` comments outside strings become spaces, and a comma with only space before
    /// a closing `}` or `]` goes. nil for a comment that never ends; whatever else is wrong is left for the parser.
    static func withoutComments(_ data: Data) -> Data? {
        let b = [UInt8](data)
        let quote = UInt8(ascii: "\""), slash = UInt8(ascii: "/"), star = UInt8(ascii: "*"), backslash = UInt8(ascii: "\\")
        let nl = UInt8(ascii: "\n"), space = UInt8(ascii: " ")
        var out: [UInt8] = []
        out.reserveCapacity(b.count)
        var i = 0
        var inString = false
        while i < b.count {
            let c = b[i]
            if inString {
                out.append(c)
                if c == backslash, i + 1 < b.count {
                    out.append(b[i + 1])
                    i += 2
                    continue
                }
                if c == quote { inString = false }
                i += 1
            } else if c == quote {
                inString = true
                out.append(c)
                i += 1
            } else if c == slash, i + 1 < b.count, b[i + 1] == slash {
                while i < b.count, b[i] != nl { i += 1 }
                out.append(space)
            } else if c == slash, i + 1 < b.count, b[i + 1] == star {
                i += 2
                while i + 1 < b.count, !(b[i] == star && b[i + 1] == slash) { i += 1 }
                guard i + 1 < b.count else { return nil }
                i += 2
                out.append(space)
            } else {
                out.append(c)
                i += 1
            }
        }
        // Trailing commas, outside strings: the comments are gone, so only space can sit between.
        var plain: [UInt8] = []
        plain.reserveCapacity(out.count)
        inString = false
        i = 0
        while i < out.count {
            let c = out[i]
            if inString {
                plain.append(c)
                if c == backslash, i + 1 < out.count {
                    plain.append(out[i + 1])
                    i += 2
                    continue
                }
                if c == quote { inString = false }
            } else if c == quote {
                inString = true
                plain.append(c)
            } else if c == UInt8(ascii: ",") {
                var k = i + 1
                while k < out.count, [space, nl, UInt8(ascii: "\t"), UInt8(ascii: "\r")].contains(out[k]) { k += 1 }
                if k == out.count || (out[k] != UInt8(ascii: "}") && out[k] != UInt8(ascii: "]")) { plain.append(c) }
            } else {
                plain.append(c)
            }
            i += 1
        }
        return Data(plain)
    }

    /// Each object's `command` with its `args`, at any depth (MCP servers, per-project servers, hooks). [] when there is
    /// no such file; nil when it cannot be read or parsed.
    static func commands(in file: String) -> [[String]]? {
        guard let doc = document(file) else { return nil }
        return doc.map(commands) ?? []
    }

    static func commands(_ doc: Doc) -> [[String]] {
        switch doc {
        case .json(let v): return json(v)
        case .toml(let v): return toml(v)
        }
    }

    /// The projects a `.claude.json` lists (its `projects` map). [] when there is no such file; nil when it cannot be read.
    static func claudeProjects(_ file: String) -> [String]? {
        guard let doc = document(file) else { return nil }
        guard case .json(let root)? = doc else { return [] }
        return ((root as? [String: Any])?["projects"] as? [String: Any]).map { Array($0.keys).filter { $0.hasPrefix("/") }.sorted() } ?? []
    }

    /// The folders Cursor lists as recent or open (`file://` addresses in its storage). [] when there is no such file;
    /// nil when it exists and cannot be read or parsed, so a project's own settings are never skipped unseen.
    static func cursorProjects(home: String) -> [String]? {
        guard let doc = document(cursorStorage(home: home)) else { return nil }
        guard case .json(let root)? = doc else { return [] }
        return strings(.json(root)).compactMap { s in
            guard s.hasPrefix("file://"), let url = URL(string: s), url.isFileURL else { return nil }
            return url.path
        }
    }

    static func cursorStorage(home: String) -> String {
        ToolPlaces.editorStorage("Cursor", home: home)
    }

    /// The settings files in Claude Code's plugin folders: `.mcp.json`, `plugin.json` and `hooks.json`. [] when there is
    /// no such folder; nil when it cannot be looked through.
    /// A link to a folder inside is followed too (a plugin version linked into a dev checkout), within the same depth.
    static func pluginFiles(_ dir: String, depth: Int = pluginDepth) -> [String]? {
        Dataless.offline {
            var st = stat()
            // A link reads through, like the settings files: a dotfiles checkout often links this folder.
            if stat(dir, &st) != 0 { return errno == ENOENT || errno == ENOTDIR ? [] : nil }
            guard (st.st_mode & S_IFMT) == S_IFDIR else { return [] }
            var failed = false
            guard
                let walk = FileManager.default.enumerator(
                    at: URL(fileURLWithPath: dir).resolvingSymlinksInPath(),
                    includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [],
                    errorHandler: { _, _ in
                        failed = true
                        return true
                    })
            else { return nil }
            var out: [String] = []
            for case let url as URL in walk {
                let name = url.lastPathComponent
                if name == "node_modules" || name == ".git" || walk.level > depth {
                    walk.skipDescendants()
                    continue
                }
                if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
                    var lt = stat()
                    if stat(url.path, &lt) == 0, (lt.st_mode & S_IFMT) == S_IFDIR {
                        guard depth > walk.level, let inner = pluginFiles(url.path, depth: depth - walk.level) else { return nil }
                        out += inner
                        continue
                    }
                }
                if [".mcp.json", "plugin.json", "hooks.json"].contains(name) { out.append(url.path) }
            }
            return failed ? nil : out.sorted()
        }
    }

    static func json(_ v: Any) -> [[String]] {
        var out: [[String]] = []
        if let d = v as? [String: Any] {
            let args = ((d["args"] as? [Any]) ?? []).compactMap { $0 as? String }
            if let cmd = d["command"] as? String {
                out.append([cmd] + args)
            } else if let cmd = d["command"] as? [String: Any], let path = cmd["path"] as? String {
                // Zed's older form: `"command": {"path": "npx", "args": [...]}`.
                out.append([path] + ((cmd["args"] as? [Any]) ?? []).compactMap { $0 as? String } + args)
            } else if let cmd = d["command"] as? [Any] {
                // opencode: `"command": ["npx", "-y", "pkg"]`, the executable followed by its arguments.
                let words = cmd.compactMap { $0 as? String }
                if !words.isEmpty { out.append(words + args) }
            }
            for k in d.keys.sorted() { out += json(d[k]!) }
        } else if let a = v as? [Any] {
            for x in a { out += json(x) }
        }
        return out
    }

    static func toml(_ v: TOMLValue) -> [[String]] {
        switch v {
        case .table(let d):
            var out: [[String]] = []
            if let cmd = d["command"]?.string {
                var argv = [cmd]
                if case .array(let args)? = d["args"] { argv += args.compactMap(\.string) }
                out.append(argv)
            }
            for k in d.keys.sorted() { out += toml(d[k]!) }
            return out
        case .array(let a): return a.flatMap(toml)
        default: return []
        }
    }

    static func strings(_ doc: Doc) -> [String] {
        func json(_ v: Any) -> [String] {
            if let s = v as? String { return [s] }
            if let d = v as? [String: Any] { return d.keys.sorted().flatMap { json(d[$0]!) } }
            if let a = v as? [Any] { return a.flatMap(json) }
            return []
        }
        func toml(_ v: TOMLValue) -> [String] {
            switch v {
            case .table(let d): return d.keys.sorted().flatMap { toml(d[$0]!) }
            case .array(let a): return a.flatMap(toml)
            default: return v.string.map { [$0] } ?? []
            }
        }
        switch doc {
        case .json(let v): return json(v)
        case .toml(let v): return toml(v)
        }
    }

    /// `~/`, `$HOME` and `${HOME}` written out as the home folder.
    static func expand(_ s: String, home: String) -> String {
        var s = s.replacingOccurrences(of: "${HOME}", with: home).replacingOccurrences(of: "$HOME", with: home)
        if s.hasPrefix("~/") { s = home + s.dropFirst() }
        for c in [" ", "=", ":", "'", "\""] { s = s.replacingOccurrences(of: c + "~/", with: c + home + "/") }
        return s
    }

    // MARK: Commands

    /// A command's words, a shell line in one string too. A shell separator (`;`, `&&`, `||`, `|`, `&`, a new line, a
    /// subshell or backquote) is the word `;`.
    static func words(_ argv: [String]) -> [String] {
        argv.flatMap { a in
            var s = a
            for sep in ["&&", "||", ";", "|", "\n", "`", "$(", "(", ")"] { s = s.replacingOccurrences(of: sep, with: " ; ") }
            return s.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\r" }).map {
                $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            }
        }.filter { !$0.isEmpty }.map { $0 == "&" ? ";" : $0 }
    }

    /// The end of one command: a separator, a redirection (`>/dev/null`, `2>&1`) or a word of a shell's own (`]`, `then`).
    static func shellSyntax(_ w: String) -> Bool {
        if [";", "]", "]]", "then", "do", "fi", "done", "else", "esac"].contains(w) { return true }
        return w.drop(while: \.isNumber).first.map { $0 == ">" || $0 == "<" } ?? false
    }

    /// The packages `npx [flags] <pkg>[@version]`, `npx -p <pkg>` or `npm [flags] exec|x <pkg>` (with `.bunx`: `bunx` and
    /// `bun [flags] x`) name in one command, read word by word. Every name-like word up to the end of the command counts:
    /// a flag's own value (`--loglevel silent`) cannot be told from the package, and holding more is safe. nil when the
    /// package, the first word that is not a flag, or a `-p` value, is not a plain registry name.
    static func packages(_ argv: [String], _ runner: Runner = .npx) -> Set<String>? {
        let words = words(argv)
        let (tool, sub, subs): (String, String, Set<String>) =
            switch runner {
            case .npx: ("npx", "npm", ["exec", "x"])
            case .bunx: ("bunx", "bun", ["x"])
            }
        var out = Set<String>()
        var i = 0
        while i < words.count {
            let base = (words[i] as NSString).lastPathComponent
            var start: Int?
            if base == tool {
                start = i + 1
            } else if base == sub {
                // `npm --prefix dir exec pkg`: the subcommand may come after flags and their values.
                var k = i + 1
                while k < words.count, !shellSyntax(words[k]) {
                    if subs.contains(words[k]) { start = k + 1; break }
                    k += 1
                }
            }
            guard var j = start else {
                i += 1
                continue
            }
            var first = true
            while j < words.count, !shellSyntax(words[j]) {
                let w = words[j]
                if w.hasPrefix("--package=") {
                    guard let n = name(String(w.dropFirst("--package=".count))) else { return nil }
                    out.insert(n)
                    first = false
                } else if w == "-p" || w == "--package" {
                    guard j + 1 < words.count, let n = name(words[j + 1]) else { return nil }
                    out.insert(n)
                    first = false
                    j += 1
                } else if w == "-c" || w == "--call" {
                    // A shell line: its own words are read as they come.
                    break
                } else if !w.hasPrefix("-") {
                    if let n = name(w) {
                        out.insert(n)
                    } else if first {
                        return nil
                    }
                    first = false
                }
                j += 1
            }
            i = j + 1
        }
        return out
    }

    /// `pkg`, `pkg@1.2`, `@scope/pkg@latest` or `npm:pkg` as `pkg` / `@scope/pkg`, lowercased; nil for anything else.
    static func name(_ spec: String) -> String? {
        var s = Substring(spec.lowercased())
        if s.hasPrefix("npm:") { s = s.dropFirst(4) }
        var scope = ""
        if s.hasPrefix("@") {
            guard let slash = s.firstIndex(of: "/") else { return nil }
            scope = String(s[...slash])
            s = s[s.index(after: slash)...]
        }
        if let at = s.firstIndex(of: "@") { s = s[..<at] }
        let ok = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-._~")
        guard !s.isEmpty, !s.hasPrefix("."), s.unicodeScalars.allSatisfy(ok.contains),
            scope.isEmpty || (scope.count > 2 && scope.dropFirst().dropLast().unicodeScalars.allSatisfy(ok.contains))
        else { return nil }
        return scope + s
    }

    // MARK: Entries

    /// The packages an `_npx/<hash>` entry holds: its `node_modules` (scoped ones too) and its `package.json`
    /// dependencies, lowercased. nil when they cannot be read.
    static func entryPackages(_ entry: String) -> Set<String>? {
        let modules = entry + "/node_modules"
        var out = Set<String>()
        func list(_ dir: String) -> [String]? {
            if !Paths.exists(dir) { return [] }
            return (try? FileManager.default.contentsOfDirectory(atPath: dir))?.filter { !$0.hasPrefix(".") }
        }
        guard let names = list(modules) else { return nil }
        for n in names {
            if n.hasPrefix("@") {
                guard let inner = list(modules + "/" + n) else { return nil }
                out.formUnion(inner.map { n + "/" + $0 })
            } else {
                out.insert(n)
            }
        }
        if Paths.exists(entry + "/package.json") {
            guard let data = FileManager.default.contents(atPath: entry + "/package.json"),
                let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return nil }
            out.formUnion((json["dependencies"] as? [String: Any] ?? [:]).keys)
        }
        return Set(out.map { $0.lowercased() })
    }

    /// The package a bun cache entry holds, lowercased: `<name>@<version>@@@1` is `<name>`, and in a scope folder
    /// `@scope/<name>`. nil for a tarball or git entry (`@T@…`, `@G@…`), which no registry name points at.
    static func bunPackage(_ entry: String) -> String? {
        let base = (entry as NSString).lastPathComponent
        guard !base.hasPrefix("@"), let at = base.firstIndex(of: "@"), at > base.startIndex else { return nil }
        let n = base[..<at].lowercased()
        let parent = ((entry as NSString).deletingLastPathComponent as NSString).lastPathComponent
        return Scanner.isScope(parent) ? parent.lowercased() + "/" + n : n
    }

    /// Most bun entries `bunHeld` reads before it gives up and holds them all.
    static let maxBunHeld = 10_000

    /// What a held bun package pulls in: registry names, and whether a dependency was a git or tarball package, which
    /// bun keeps under a name `bunPackage` cannot read (`@T@…`, `@G@…`) and no registry name points at.
    struct BunDeps: Sendable, Equatable {
        var names: Set<String> = []
        var unnamed = false
    }

    /// The bun packages that stay: those named, and every package their entries' `package.json` depends on
    /// (`dependencies`, `optionalDependencies`, non-optional `peerDependencies`, an `npm:` alias's target) that has an entry among
    /// `entries` too, transitively. Every version of a name counts: which one a range picks is not worked out.
    /// A git or tarball dependency cannot be matched to its entry, so it holds every entry whose name is not
    /// `name@version` (`unnamed`), and those entries' own dependencies are walked too.
    /// nil, which holds every bun entry, when a walked entry's `package.json` is missing or cannot be read, or more than
    /// `cap` entries would have to be read.
    static func bunHeld(_ named: Set<String>, entries: [String], cap: Int = maxBunHeld) -> BunDeps? {
        var byName: [String: [String]] = [:]
        var unnamedEntries: [String] = []
        for e in entries {
            if let n = bunPackage(e) { byName[n, default: []].append(e) } else { unnamedEntries.append(e) }
        }
        var out = BunDeps(names: named)
        var queue = named.sorted().flatMap { byName[$0] ?? [] }
        var read = 0
        while let e = queue.popLast() {
            read += 1
            guard read <= cap, let deps = bunDependencies(e) else { return nil }
            for d in deps.names.sorted() where byName[d] != nil && out.names.insert(d).inserted { queue += byName[d]! }
            if deps.unnamed && !out.unnamed {
                out.unnamed = true
                queue += unnamedEntries
            }
        }
        return out
    }

    /// What a bun entry's `package.json` depends on, names lowercased. A dependency kept outside the cache (`file:`,
    /// `link:`, `workspace:`, `portal:`, a path) adds nothing; a git or tarball one sets `unnamed`. A `null` or `[]`
    /// list is empty. A peer marked optional is left out: bun never installs one by itself
    /// (bun.com/docs/pm/cli/install, "Peer dependencies"), so a bunx start does not read it. nil when the file is missing or cannot be read, or a list or its entries are not what npm writes.
    static func bunDependencies(_ entry: String) -> BunDeps? {
        guard case .json(let root)?? = document(entry + "/package.json"), let pkg = root as? [String: Any] else { return nil }
        var out = BunDeps()
        // A mark that is not exactly `{"optional": true}` leaves the peer held.
        let peerMarks = pkg["peerDependenciesMeta"] as? [String: Any] ?? [:]
        for key in ["dependencies", "optionalDependencies", "peerDependencies"] {
            guard let v = pkg[key], !(v is NSNull) else { continue }
            if let a = v as? [Any], a.isEmpty { continue }
            guard let deps = v as? [String: Any] else { return nil }
            for (k, spec) in deps {
                guard let n = name(k), let raw = spec as? String else { return nil }
                if key == "peerDependencies", (peerMarks[k] as? [String: Any])?["optional"] as? Bool == true { continue }
                let s = raw.trimmingCharacters(in: .whitespaces).lowercased()
                if s.hasPrefix("npm:") {
                    guard let target = name(s) else { return nil }
                    out.names.formUnion([n, target])
                } else if ["file:", "link:", "workspace:", "portal:", "/", "./", "../", "~/"].contains(where: s.hasPrefix)
                    || s == "." || s == ".."
                {
                    // A local tarball is unpacked into the cache like a remote one (`@T@…`): it holds as one.
                    if [".tgz", ".tar.gz", ".tar"].contains(where: s.hasSuffix) {
                        out.names.insert(n)
                        out.unnamed = true
                    }
                    continue
                } else if ["git", "github:", "gitlab:", "bitbucket:", "gist:", "http:", "https:", "patch:"].contains(where: s.hasPrefix)
                    || s.contains("/") || s.contains(":")
                {
                    // Bun may still keep it under its own name too: holding that name costs nothing.
                    out.names.insert(n)
                    out.unnamed = true
                } else {
                    out.names.insert(n)
                }
            }
        }
        return out
    }

    /// The settings' paths that may point into a cache at `root`: those that name it or its real path.
    static func paths(_ starts: ConfigStarts, into root: String) -> [String] {
        let roots = Set([root, Paths.resolved(root)])
        return starts.paths.filter { s in roots.contains(where: s.contains) }
    }

    /// Whether one of `paths` names something inside `entry` (or the entry itself).
    static func pathInside(_ entry: String, _ paths: [String]) -> Bool {
        guard !paths.isEmpty else { return false }
        let roots = Set([entry, Paths.resolved(entry)])
        // A longer name that starts with the entry's is held too: holding more is safe.
        return paths.contains { s in roots.contains(where: s.contains) }
    }
}
