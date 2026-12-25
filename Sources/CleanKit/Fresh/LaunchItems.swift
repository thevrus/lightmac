// Launch agents, daemons and login items whose program is gone. Report only: unloading
// (`launchctl bootout`) or resetting login items needs a human.
// Approach after objective-see/KnockKnock (GPL-3.0) `Plugins/LaunchItems.m`: read each plist's
// Program / ProgramArguments and check the target; login items come from the Background Task
// Management store, which `sfltool dumpbtm` prints without root.
import Darwin
import Foundation

enum LaunchItems {
    static func folders(home: String, isolated: Bool) -> [String] {
        [LaunchJobs.userAgents(home: home)] + (isolated ? [] : LaunchJobs.systemFolders)
    }

    static let interpreters: Set<String> = [
        "sh", "bash", "zsh", "dash", "fish", "env", "python", "python3", "node", "ruby", "perl", "osascript", "open", "bun",
        "deno",
    ]

    /// The file a launch item runs. `direct` when launchd runs it itself (`Program`, or the first
    /// of `ProgramArguments`); otherwise it was read from an interpreter's arguments.
    struct Target: Equatable {
        var path: String
        var direct: Bool
    }

    static func findings(home: String, isolated: Bool, apps: AppIndex) -> [FreshFinding] {
        var out: [FreshFinding] = []
        for dir in folders(home: home, isolated: isolated) {
            for e in Dir.read(dir) ?? [] where e.name.hasSuffix(".plist") && !e.isDir {
                let path = dir + "/" + e.name
                guard let target = target(ofPlist: path), isMissing(Baseline.expand(target.path, home: home)) else { continue }
                let what = dir.hasSuffix("Daemons") ? "launch daemon" : "launch agent"
                let label = (e.name as NSString).deletingPathExtension
                let app = apps.owner(of: label).map { " (\($0.name) is installed but no longer ships it)" } ?? ""
                out.append(
                    FreshFinding(
                        path: path, bytes: fileSize(path), kind: .launchItem, owner: .none,
                        confidence: target.direct ? .certain : .likely,
                        reason: "\(what) runs \(target.path), which no longer exists\(app)"))
            }
        }
        return out
    }

    /// Gone for sure: the path does not exist (ENOENT). A path we may not look at, a disk that is
    /// not plugged in or a network share is unknown, not missing.
    static func isMissing(_ path: String) -> Bool {
        for volume in ["/Volumes/", "/Network/", "/net/"] where path.hasPrefix(volume) { return false }
        var st = stat()
        if stat(path, &st) == 0 { return false }
        return errno == ENOENT
    }

    static let shells: Set<String> = ["sh", "bash", "zsh", "dash"]
    /// Shell flags that take no value, so the argument after them is still the script.
    static let shellFlags = Set("ulxe")

    /// What a launchd plist runs, or nil when it cannot be told for sure, so nothing unclear is
    /// ever reported. Through an interpreter only these shapes count: the script as the first
    /// argument (`python3 /opt/x/agent.py`), a shell's no-value flags before it (`bash -x -e`),
    /// and a shell's `-c` whose whole command is one path. Any other flag may take a value
    /// (`python3 -W x`, `perl -I lib`, `node --require hook.js`), so the plist is left alone.
    static func target(ofPlist path: String) -> Target? {
        guard let plist = LaunchJobs.read(path)
        else { return nil }
        let args = LaunchJobs.arguments(plist, allStrings: true) ?? []
        let program = LaunchJobs.program(plist, allStrings: true)
        guard let program, !program.isEmpty else { return nil }
        func isPath(_ s: String) -> Bool { s.hasPrefix("/") || s.hasPrefix("~/") }
        let base = (program as NSString).lastPathComponent
        if !interpreters.contains(base) && !base.hasPrefix("python") {
            // Sure only for an absolute path: launchd does not expand `~`.
            return isPath(program) ? Target(path: program, direct: program.hasPrefix("/")) : nil
        }
        var rest = args.dropFirst()[...]
        while let a = rest.first {
            rest = rest.dropFirst()
            if a.hasPrefix("-") {
                guard shells.contains(base), !a.hasPrefix("--"), a.count > 1 else { return nil }
                var letters = a.dropFirst()
                let command = letters.last == "c"
                if command { letters = letters.dropLast() }
                guard letters.allSatisfy(shellFlags.contains) else { return nil }
                if command { return rest.first.flatMap(singlePath).map { Target(path: $0, direct: false) } }
                continue
            }
            if base == "env", a.contains("="), !isPath(a) { continue }
            return isPath(a) ? Target(path: a, direct: false) : nil
        }
        return nil
    }

    /// The path a shell command line consists of, when it is nothing but one path: `/opt/a/run.sh`,
    /// `/opt/My\ App/run.sh`, `"/opt/My App/run.sh"`. Anything with arguments, operators or
    /// expansions is a command line we do not interpret.
    static func singlePath(_ command: String) -> String? {
        var s = Substring(command.trimmingCharacters(in: .whitespacesAndNewlines))
        var quoted = false
        if let q = s.first, q == "\"" || q == "'", s.count >= 2, s.last == q {
            s = s.dropFirst().dropLast()
            if s.contains(q) { return nil }
            quoted = true
        }
        var out = "", escaped = false
        for c in s {
            if escaped { out.append(c); escaped = false; continue }
            if c == "\\" && !quoted { escaped = true; continue }
            if "\"'`$;&|<>()*?{}!\n\\".contains(c) || (c.isWhitespace && !quoted) { return nil }
            out.append(c)
        }
        guard !escaped, out.hasPrefix("/") || out.hasPrefix("~/") else { return nil }
        return out
    }

    static func fileSize(_ p: String) -> UInt64 {
        var st = stat()
        return lstat(p, &st) == 0 ? UInt64(st.st_size) : 0
    }

    // MARK: Login items (Background Task Management)

    struct BTMRecord: Equatable {
        var fields: [String: String] = [:]
        var type: String { fields["Type"] ?? "" }
        var url: String? { fields["URL"].flatMap { $0 == "(null)" ? nil : $0 } }
    }

    static func parseBTM(_ text: String, uid: uid_t) -> [BTMRecord] {
        var out: [BTMRecord] = [], cur: BTMRecord?, mine = false
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("Records for UID") {
                if let c = cur, mine { out.append(c) }
                cur = nil
                mine = line.hasPrefix("Records for UID \(uid) ") || line == "Records for UID \(uid)"
                continue
            }
            guard mine else { continue }
            if line.hasPrefix("#"), line.hasSuffix(":"), raw.hasPrefix(" #") {
                if let c = cur { out.append(c) }
                cur = BTMRecord()
                continue
            }
            guard cur != nil, let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]), value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if cur!.fields[key] == nil { cur!.fields[key] = value }
        }
        if let c = cur, mine { out.append(c) }
        return out
    }

    /// The path a BTM record's URL names: a `file://` URL's path, or the text as it is (a plain or
    /// relative path). nil when a URL does not parse: no path, so no finding.
    static func filePath(ofURL u: String, parse: (String) -> URL? = { URL(string: $0) }) -> String? {
        if u.hasPrefix("file://") {
            guard let path = parse(u)?.path, path.hasPrefix("/"), path != "/" else { return nil }
            return path
        }
        // Empty, or some other scheme (https://, smb://): not a file on this Mac.
        return u.isEmpty || u.contains("://") ? nil : u
    }

    /// Login items and modern (SMAppService) agents whose app or bundle is gone. Legacy agents
    /// are their plists, checked above.
    static func loginFindings(_ records: [BTMRecord], home: String, uid: uid_t) -> [FreshFinding] {
        let byID = Dictionary(records.compactMap { r in r.fields["Identifier"].map { ($0, r) } }, uniquingKeysWith: { a, _ in a })
        func resolve(_ r: BTMRecord, depth: Int = 0) -> String? {
            guard depth < 4, var u = r.url.flatMap({ filePath(ofURL: $0) }) else { return nil }
            // sfltool prints the home folder as /Users/<uid>.
            for prefix in ["/Users/\(uid)/", "/Users/\(NSUserName())/"] where u.hasPrefix(prefix) {
                u = home + "/" + u.dropFirst(prefix.count)
            }
            if u.hasPrefix("/") { return u.trimmingSuffix("/") }
            guard let parent = r.fields["Parent Identifier"].flatMap({ byID[$0] }), let base = resolve(parent, depth: depth + 1)
            else { return nil }
            return base + "/" + u
        }
        var out: [FreshFinding] = []
        for r in records {
            let t = r.type
            let kind: FreshKind
            if t.hasPrefix("login item") || t.hasPrefix("app ") {
                kind = .loginItem
            } else if t.hasPrefix("agent ") || t.hasPrefix("daemon ") {
                kind = .launchItem
            } else {
                continue
            }
            guard let p = resolve(r), isMissing(p) else { continue }
            // Reported once: the missing app, not each helper inside it.
            if let parent = r.fields["Parent Identifier"].flatMap({ byID[$0] }), let pp = resolve(parent), isMissing(pp),
                p.hasPrefix(pp + "/")
            {
                continue
            }
            let name = r.fields["Name"].flatMap { $0 == "(null)" ? nil : $0 } ?? (p as NSString).lastPathComponent
            let state = (r.fields["Disposition"] ?? "").contains("enabled") ? "enabled" : "disabled"
            out.append(
                FreshFinding(
                    path: p, bytes: 0, kind: kind, owner: .none, confidence: .likely,
                    reason: "\(kind == .loginItem ? "login item" : "background item") \(name) (\(state)) points at an app that is gone"))
        }
        return out
    }
}
