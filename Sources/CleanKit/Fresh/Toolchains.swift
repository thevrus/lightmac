// Old toolchain versions: installed under a version manager, but neither the active version nor
// pinned by any project under the project roots. Picking the old ones is stream B's `versions`
// provider (Providers/VersionsProvider.swift); this file only says which version
// each manager has active and which ones projects pin, and feeds them in as `active`.
//
// Fails closed: when the active version is unknown, or any pin cannot be read, resolved or
// matched to an installed version, every version of that manager is kept.
import Darwin
import Foundation

enum Toolchains {
    struct Pins: Equatable {
        var specs: [String] = []
        /// A pin was there but could not be parsed: nothing of this language may be reported.
        var unreadable = false

        mutating func merge(_ other: Pins) {
            specs += other.specs
            unreadable = unreadable || other.unreadable
        }
    }

    /// Pins that apply to every language: set when a pin file or the project walk could not be read.
    static let everything = "*"
    /// Set when the project walk could not see every project (too deep, an unreadable folder, no
    /// project root): pins may be missing, so old versions are only a guess.
    static let incomplete = "?"

    /// A version manager: its versions folder, the language its pins name, and how it says which
    /// version is active.
    struct Manager {
        var id: String
        var name: String
        var language: String
        var dir: String
        var active: (_ home: String, _ installed: [String]) -> [String]?
        /// Turns a pin into a version (`lts/hydrogen` → `v18.20.0`), or nil when it cannot.
        var resolve: (_ home: String, _ spec: String, _ installed: [String]) -> String? = { _, s, _ in s }
    }

    static func managers(home: String) -> [Manager] {
        var m = [
            Manager(
                id: "nvm", name: "Node (nvm)", language: "node", dir: home + "/.nvm/versions/node",
                active: { h, installed in nvmDefault(h, installed: installed) },
                resolve: { h, s, installed in nvmResolve(h, s, installed: installed) }),
            Manager(id: "pyenv", name: "Python (pyenv)", language: "python", dir: home + "/.pyenv/versions") { h, _ in
                versionFile(h + "/.pyenv/version")
            },
            Manager(id: "rbenv", name: "Ruby (rbenv)", language: "ruby", dir: home + "/.rbenv/versions") { h, _ in
                versionFile(h + "/.rbenv/version")
            },
            Manager(id: "rustup", name: "Rust (rustup)", language: "rust", dir: home + "/.rustup/toolchains") { h, _ in
                rustupActive(h)
            },
        ]
        // mise and asdf: one folder per tool; the global pins say which version is active.
        for (id, root) in [("mise", home + "/.local/share/mise/installs"), ("asdf", home + "/.asdf/installs")] {
            for e in Dir.read(root) ?? [] where e.isDir && !e.name.hasPrefix(".") {
                let lang = language(e.name)
                m.append(
                    Manager(id: "\(id).\(e.name)", name: "\(e.name) (\(id))", language: lang, dir: root + "/" + e.name) { h, _ in
                        let g = globalPins(h)
                        if g[everything]?.unreadable == true || g[lang]?.unreadable == true { return nil }
                        return g[lang]?.specs
                    })
            }
        }
        return m
    }

    /// Old versions to report. `pins` are what projects ask for, by language.
    static func findings(home: String, isolated: Bool, catalog: Catalog?, pins: [String: Pins]) -> [(
        path: String, reason: String, sure: Bool
    )] {
        var out: [(path: String, reason: String, sure: Bool)] = []
        // What the home folder itself pins (~/.nvmrc, ~/.tool-versions, mise's global config) counts everywhere.
        var pins = pins
        for (k, v) in globalPins(home) { pins[k, default: Pins()].merge(v) }
        // A pin file could not be read: we do not know what projects need.
        if pins[everything]?.unreadable == true { return [] }
        let config = ExpansionConfig(projectRoots: [])
        for m in managers(home: home) where Paths.isDir(m.dir) {
            let entries = (Dir.read(m.dir) ?? []).filter { !$0.name.hasPrefix(".") }
            let names = entries.map(\.name)
            // Could not tell which version is active: keep everything.
            guard let active = m.active(home, names), !active.isEmpty else { continue }
            let pinned = pins[m.language] ?? Pins()
            if pinned.unreadable { continue }
            // Every spec must resolve and match something installed, or we do not understand this setup.
            let resolved = (active + pinned.specs).map { m.resolve(home, $0, names) }
            guard resolved.allSatisfy({ s in s.map { spec in names.contains { matches($0, spec) } } ?? false }) else { continue }
            let specs = resolved.compactMap { $0 }
            var keep = names.filter { n in specs.contains { matches(n, $0) } }.map { m.dir + "/" + $0 }
            // A link (`myenv` → `3.12.1/envs/myenv`, mise's `22` → `22.1.0`) keeps where it points.
            keep += entries.filter(\.isSymlink).map { m.dir + "/" + $0.name }
            guard !keep.isEmpty, let rule = versionsRule(id: "fresh." + m.id, name: m.name, dir: m.dir, active: keep) else { continue }
            for c in Providers.versionsIn(rule, dir: m.dir, config: config, isolated: isolated) {
                out.append((c.path, "\(m.name) version not active and not pinned by any project", true))
            }
        }
        // The imported toolchain rules (sdkman, Xcode installs, Android SDK, Unity, zig), with project pins on top.
        for r in catalog?.enabled ?? [] where r.providerTraits.contains(.listsVersions) && (r.tags ?? []).contains("toolchain") {
            let dir = r.paramList("path").first.map { Baseline.expand($0, home: home) } ?? ""
            let pinned = pins[(dir as NSString).lastPathComponent] ?? Pins()
            if pinned.unreadable { continue }
            let names = (Dir.read(dir) ?? []).map(\.name)
            // Only sdkman has a project file we read (.sdkmanrc). Nothing we parse pins Android
            // build-tools, Xcode, Unity or zig versions, so those are never more than a guess.
            let sure = dir.contains("/.sdkman/candidates/")
            guard pinned.specs.allSatisfy({ s in names.contains { matches($0, s) } }) else { continue }
            for c in Providers.versions(r, config: config, home: home, isolated: isolated) {
                let n = (c.path as NSString).lastPathComponent
                if pinned.specs.contains(where: { matches(n, $0) }) { continue }
                out.append((c.path, "\(r.name): older version" + (sure ? ", not pinned by any project" : ""), sure))
            }
        }
        return out
    }

    /// A `versions` rule that reports every entry of `dir` but the `active` ones.
    static func versionsRule(id: String, name: String, dir: String, active: [String]) -> Rule? {
        let json: [String: Any] = [
            "id": id, "name": name, "bucket": "toolchains", "kind": "provider", "provider": "versions", "cost": "redownload",
            "params": ["path": dir, "keep": 0, "active": active],
        ]
        guard let d = try? JSONSerialization.data(withJSONObject: json) else { return nil }
        return try? JSONDecoder().decode(Rule.self, from: d)
    }

    // MARK: Version specs

    /// `v22.1.0` matches `22`, `22.1` and `v22.1.0`; `stable-aarch64-apple-darwin` matches `stable`;
    /// `python-3.12.1` matches `3.12`.
    static func matches(_ installed: String, _ spec: String) -> Bool {
        let a = normalize(installed), b = normalize(spec)
        guard !b.isEmpty else { return false }
        return a == b || a.hasPrefix(b + ".") || a.hasPrefix(b + "-")
    }

    static func normalize(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for p in ["node-", "python-", "ruby-", "go", "v"] where t.hasPrefix(p) && t.dropFirst(p.count).first?.isNumber == true {
            t = String(t.dropFirst(p.count))
        }
        return t
    }

    static func language(_ tool: String) -> String {
        switch tool.lowercased() {
        case "nodejs", "node": "node"
        case "golang", "go": "go"
        case "python", "python3": "python"
        case "rust", "rustup": "rust"
        default: tool.lowercased()
        }
    }

    /// The versions a file names, one per line or space (`.python-version` may list several).
    static func versionFile(_ path: String) -> [String]? {
        guard let s = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        let v = s.split(whereSeparator: { $0.isWhitespace }).map(String.init).filter { !$0.hasPrefix("#") && $0 != "system" }
        return v.isEmpty ? nil : v
    }

    static func isVersion(_ s: String) -> Bool {
        s.first?.isNumber == true || (s.hasPrefix("v") && s.dropFirst().first?.isNumber == true)
    }

    /// What an nvm version or alias means: `22`, `lts/hydrogen` → `v18.20.0`, `lts/*` → `lts/jod` →
    /// `v22.11.0`, `node` → the newest installed. nil when the alias is not known here.
    static func nvmResolve(_ home: String, _ raw: String, installed: [String]) -> String? {
        var spec = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for _ in 0..<6 {
            if isVersion(spec) { return spec }
            if ["node", "stable", "current"].contains(spec) {
                let none = Providers.VersionKey(numbers: [], build: "")
                return installed.max { (Providers.versionKey($0) ?? none) < (Providers.versionKey($1) ?? none) }
            }
            guard !spec.isEmpty, !spec.contains(".."), let s = try? String(contentsOfFile: home + "/.nvm/alias/" + spec, encoding: .utf8)
            else { return nil }
            spec = s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    /// nvm's default alias, or where `~/.nvm/current` points (nvm_symlink_current).
    static func nvmDefault(_ home: String, installed: [String]) -> [String]? {
        if let v = nvmResolve(home, "default", installed: installed) { return [v] }
        if let p = Paths.real(home + "/.nvm/current") { return [(p as NSString).lastPathComponent] }
        return nil
    }

    static func rustupActive(_ home: String) -> [String]? {
        guard let s = try? String(contentsOfFile: home + "/.rustup/settings.toml", encoding: .utf8) else { return nil }
        var out: [String] = []
        var inOverrides = false
        for line in s.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("[") { inOverrides = line == "[overrides]"; continue }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces).trimmingCharacters(
                in: CharacterSet(charactersIn: "\""))
            if inOverrides || key == "default_toolchain" { out.append(value) }
        }
        return out.isEmpty ? nil : out
    }

    /// What the home folder pins for every project without its own: `~/.nvmrc`, `~/.tool-versions`,
    /// mise's global config and the like, by language.
    static func globalPins(_ home: String) -> [String: Pins] {
        var files = [".tool-versions", ".nvmrc", ".node-version", ".python-version", ".ruby-version", ".mise.toml", "mise.toml"]
            .map { home + "/" + $0 }
        files += miseConfigs(in: home)
        var out: [String: Pins] = [:]
        for f in files where Paths.exists(f) {
            for (k, v) in pinsIn(file: f) { out[k, default: Pins()].merge(v) }
        }
        return out
    }

    /// mise config files kept in folders of `dir` rather than as a file in it.
    static func miseConfigs(in dir: String) -> [String] {
        var out = [".mise/config.toml", ".config/mise/config.toml", "mise/config.toml", ".config/mise.toml"].map { dir + "/" + $0 }
        let confd = dir + "/.config/mise/conf.d"
        out += (Dir.read(confd) ?? []).filter { $0.name.hasSuffix(".toml") }.map { confd + "/" + $0.name }
        return out.filter(Paths.exists)
    }

    // MARK: Project pins

    static let pinFiles: Set<String> = [
        ".nvmrc", ".node-version", ".python-version", ".ruby-version", ".tool-versions", "rust-toolchain",
        "rust-toolchain.toml", ".sdkmanrc", "mise.toml", ".mise.toml", "mise.local.toml", ".mise.local.toml",
    ]
    /// A file that pins versions: one of `pinFiles`, or mise's per-environment `mise.<env>.toml`.
    static func isPinFile(_ name: String) -> Bool {
        pinFiles.contains(name) || fnmatch("mise.*.toml", name, 0) == 0 || fnmatch(".mise.*.toml", name, 0) == 0
    }
    static let skipDirs: Set<String> = [
        "node_modules", ".git", "target", "build", "dist", ".build", "DerivedData", "Pods", ".venv", "venv", "vendor",
        ".next", ".cache",
    ]

    /// Versions pinned by projects under the roots, by language. No depth limit: the folder budget
    /// is the only bound. Hidden folders are walked, and links are followed when they stay inside
    /// a root (each folder once, so loops end). When the walk cannot see everything (no root, a
    /// folder it cannot read, a link that leaves the roots, the budget) `incomplete` is marked.
    static func projectPins(roots: [String], maxFolders: Int = 50_000) -> [String: Pins] {
        var out: [String: Pins] = [:], seen = 0
        func unseen() { out[incomplete, default: Pins()].unreadable = true }
        var files = Set<String>()
        func read(_ file: String) {
            // Once each: `.config/mise.toml` is found from its project and again inside `.config`.
            guard files.insert(file).inserted else { return }
            for (k, v) in pinsIn(file: file) { out[k, default: Pins()].merge(v) }
        }
        let real = roots.compactMap { Paths.real($0) }
        if roots.isEmpty || real.count != roots.count { unseen() }
        var visited = Set<String>()
        var queue = real
        while let dir = queue.popLast() {
            var st = stat()
            guard stat(dir, &st) == 0 else {
                unseen()
                continue
            }
            guard visited.insert("\(st.st_dev):\(st.st_ino)").inserted else { continue }
            seen += 1
            if seen > maxFolders {
                unseen()
                break
            }
            guard let entries = Dir.read(dir) else {
                unseen()
                continue
            }
            miseConfigs(in: dir).forEach(read)
            for e in entries {
                let p = dir + "/" + e.name
                if e.isSymlink {
                    // A dangling link holds nothing. A link to a folder is walked when it stays
                    // inside a root; one that leaves is projects we did not look at.
                    guard let target = Paths.real(p) else { continue }
                    if Paths.isDir(target) {
                        if skipDirs.contains(e.name) { continue }
                        if real.contains(where: { target == $0 || target.hasPrefix($0 + "/") }) { queue.append(target) } else { unseen() }
                    } else if isPinFile(e.name) {
                        read(p)
                    }
                } else if e.isDir {
                    if !skipDirs.contains(e.name) { queue.append(p) }
                } else if isPinFile(e.name) {
                    read(p)
                }
            }
        }
        return out
    }

    /// A configured project root the walk did not get (a cloud folder, one outside an isolated
    /// home): its projects' pins are unknown.
    static func rootDropped(configured: [String], walked: [String]) -> Bool {
        let kept = walked.map { Paths.real($0) ?? $0 }
        return configured.contains { c in
            guard let r = Paths.real(c), Paths.isDir(r) else { return false }
            return !kept.contains { r == $0 || r.hasPrefix($0 + "/") }
        }
    }

    /// The pins one file makes, by language. A file that cannot be read or parsed marks its
    /// language (or `everything`) unreadable.
    static func pinsIn(file path: String) -> [String: Pins] {
        let name = (path as NSString).lastPathComponent
        let single = [".nvmrc": "node", ".node-version": "node", ".python-version": "python", ".ruby-version": "ruby"]
        guard let s = try? String(contentsOfFile: path, encoding: .utf8) else {
            return [single[name] ?? (name.hasPrefix("rust-toolchain") ? "rust" : everything): Pins(unreadable: true)]
        }
        let lines = s.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter {
            !$0.isEmpty && !$0.hasPrefix("#")
        }
        func words(_ l: String) -> [String] { l.split(whereSeparator: \.isWhitespace).map(String.init).filter { $0 != "system" } }
        var out: [String: Pins] = [:]
        switch name {
        case ".nvmrc", ".node-version", ".ruby-version":
            out[single[name]!] = Pins(specs: lines.first.map { words($0).prefix(1).map { $0 } } ?? [])
        case ".python-version":
            out["python"] = Pins(specs: lines.flatMap(words))
        case "rust-toolchain" where !lines.contains { $0.hasPrefix("[") || $0.contains("=") }:
            // The legacy one-line form; the same name may also hold TOML (below).
            out["rust"] = Pins(specs: Array(lines.prefix(1)))
        case ".tool-versions":
            for l in lines {
                let parts = words(String(l.split(separator: "#").first ?? ""))
                guard parts.count >= 2 else { continue }
                out[language(parts[0]), default: Pins()].specs += parts.dropFirst()
            }
        case ".sdkmanrc":
            for l in lines {
                guard let eq = l.firstIndex(of: "=") else { continue }
                out[String(l[..<eq]).trimmingCharacters(in: .whitespaces), default: Pins()].specs.append(
                    unquote(String(l[l.index(after: eq)...])))
            }
        default:
            out = tomlPins(lines, rust: name.hasPrefix("rust-toolchain"))
        }
        return out
    }

    static func unquote(_ v: String) -> String {
        v.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    }

    /// Pins in a TOML file: `channel = "1.82"` under `[toolchain]` (rust-toolchain), and mise's
    /// `[tools]` in all its shapes: `node = "22"`, `node = ["18", "20"]`,
    /// `python = { version = "3.11" }`, and a `[tools.ruby]` table with `version = "3.3"`.
    /// A value in any other shape (a multi-line array, a table without a version) is unreadable.
    static func tomlPins(_ lines: [String], rust: Bool) -> [String: Pins] {
        var out: [String: Pins] = [:], section = ""
        for l in lines {
            if l.hasPrefix("[") {
                section = l.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
                continue
            }
            guard let eq = l.firstIndex(of: "=") else {
                // A line that is not `key = value`: the rest of a multi-line value we could not read.
                if section == "tools" || section.hasPrefix("tools.") { out[everything, default: Pins()].unreadable = true }
                continue
            }
            // The full dotted key: `[tools]` + `node.version`, `tools.node.version` and a
            // `[tools.node]` table's `version` are all the same key.
            let key = l[..<eq].trimmingCharacters(in: .whitespaces)
            let parts = ((section.isEmpty ? "" : section + ".") + key).split(separator: ".").map { unquote(String($0)) }
            let value = String(l[l.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            if rust {
                if parts == ["toolchain", "channel"] { out["rust", default: Pins()].specs.append(unquote(stripComment(value))) }
                continue
            }
            guard parts.first == "tools", parts.count >= 2 else { continue }
            // `tools.node` holds the version itself; `tools.node.version` too. Other fields of a
            // tool's table (`postinstall`, `virtualenv`) say nothing about versions.
            guard parts.count == 2 || (parts.count == 3 && parts[2] == "version") else { continue }
            let lang = language(parts[1])
            if let specs = tomlVersions(value) {
                out[lang, default: Pins()].specs += specs
            } else {
                out[lang, default: Pins()].unreadable = true
            }
        }
        return out
    }

    static func stripComment(_ v: String) -> String {
        guard let hash = v.range(of: " #"), v[..<hash.lowerBound].filter({ $0 == "\"" }).count % 2 == 0 else { return v }
        return String(v[..<hash.lowerBound]).trimmingCharacters(in: .whitespaces)
    }

    /// The versions a mise value names, or nil when its shape is not one we read.
    static func tomlVersions(_ raw: String) -> [String]? {
        let v = stripComment(raw)
        func isString(_ s: String) -> Bool {
            let q = s.first
            return s.count >= 2 && (q == "\"" || q == "'") && s.last == q && !s.dropFirst().dropLast().contains(q!)
        }
        if isString(v) { return [unquote(v)] }
        if v.hasPrefix("["), v.hasSuffix("]") {
            let items = v.dropFirst().dropLast().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter {
                !$0.isEmpty
            }
            return items.allSatisfy(isString) ? items.map(unquote) : nil
        }
        if v.hasPrefix("{"), v.hasSuffix("}") {
            for field in v.dropFirst().dropLast().split(separator: ",") {
                let kv = field.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if kv.count == 2, kv[0] == "version", isString(kv[1]) { return [unquote(kv[1])] }
            }
        }
        return nil
    }
}
