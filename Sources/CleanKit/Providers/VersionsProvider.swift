// Partly ported from other projects (`versions`, `version_key`, the keep-if-newer check, `active_file`): see NOTICE.
import Darwin
import Foundation

extension Providers {
    /// Old versions in a versions folder (the `versions` provider): keeps the one an `active` link points
    /// into, plus the newest `keep` others. 50 of the 64 imported provider rules use it.
    ///
    /// Params: `path` (folder or list, globs allowed), `pattern` (names to consider), `keep`
    /// (default 1), `sort` (`mtime`, or `version` to compare the numbers in the names), `active`
    /// (links whose target marks the version in use), `active_command` (a command printing it), `active_file` (a file
    /// whose first line names the entry in use, as the Claude app's `claude-code-vm/.sdk-version`).
    /// `keep_distinct` (true, with `sort = "version"`) counts `keep` in distinct version numbers, not folders, and keeps
    /// every entry whose numbers equal a kept one: two device models or a beta and a release of the same OS version.
    /// `keep_running` (true) also keeps every version a running process was started from, works in or names, and counts
    /// `keep` from the newest whether or not it is in use. When the active version is asked for and cannot be found, or
    /// the running processes cannot be listed, everything is kept.
    static func versions(
        _ rule: Rule, config: ExpansionConfig, home: String, isolated: Bool, usedPaths: () -> [String]? = Processes.usedPaths
    ) -> [Scanner.Candidate] {
        var out: [Scanner.Candidate] = []
        for d in rule.paramList("path") {
            let pattern = Paths.expand(d)
            if isolated && !(pattern == home || pattern.hasPrefix(home + "/")) { continue }
            let dirs = Paths.hasGlob(pattern) ? Paths.glob(pattern) : [pattern]
            for dir in dirs where Paths.isDir(dir) {
                out += versionsIn(rule, dir: dir, config: config, isolated: isolated, usedPaths: usedPaths)
            }
        }
        return out
    }

    static func versionsIn(
        _ rule: Rule, dir: String, config: ExpansionConfig, isolated: Bool, usedPaths: () -> [String]? = Processes.usedPaths
    ) -> [Scanner.Candidate] {
        let keep = max(0, rule.paramInt("keep") ?? 1)
        let byVersion = rule.paramString("sort") == "version"
        let pattern = rule.paramString("pattern")

        // The version in use: where an `active` link points, or what `active_command` prints.
        var targets: [String] = rule.paramList("active").compactMap { Paths.real(Paths.expand($0)) }
        let command = rule.paramList("active_command")
        if !command.isEmpty, !isolated,
            let r = config.runner.run(command, 10), r.status == 0,
            let p = Paths.real(r.output.trimmingCharacters(in: .whitespacesAndNewlines))
        {
            targets.append(p)
        }
        let activeFile = rule.paramString("active_file")
        if let activeFile, let name = Self.activeName(Paths.expand(activeFile)), let p = Self.realEntry(dir + "/" + name) {
            targets.append(p)
        }
        let wantsActive = !rule.paramList("active").isEmpty || !command.isEmpty || activeFile != nil
        let keepRunning = rule.param("keep_running") == .bool(true)
        let keepDistinct = byVersion && rule.param("keep_distinct") == .bool(true)
        var running: [String] = []
        if keepRunning {
            guard let paths = usedPaths() else { return [] }
            running = paths
        }

        var entries: [(path: String, name: String, mtime: Int64)] = (Dir.read(dir) ?? [])
            .filter { !$0.name.hasPrefix(".") && (pattern == nil || fnmatch(pattern!, $0.name, 0) == 0) }
            .map { (dir + "/" + $0.name, $0.name, Dir.mtime(dir + "/" + $0.name) ?? 0) }
        let active = Set(
            entries.filter { e in
                let c = Paths.real(e.path) ?? e.path
                return (targets + running).contains { $0 == c || $0.hasPrefix(c + "/") }
            }.map(\.path))
        // Could not tell which version is in use: keep everything.
        if wantsActive && active.isEmpty { return [] }

        if byVersion {
            // A name with no number cannot be ordered: keep the whole folder.
            let keys = entries.map { versionKey($0.name) }
            if keys.contains(where: { $0 == nil }) { return [] }
            entries.sort {
                let a = versionKey($0.name)!, b = versionKey($1.name)!
                return a == b ? $0.mtime > $1.mtime : a > b
            }
        } else {
            entries.sort { $0.mtime > $1.mtime }
        }
        var kept = 0
        var keptNumbers: [[Int]] = []
        var out: [Scanner.Candidate] = []
        // An app's framework (Chrome, Edge, Brave): `keep` goes only to a version newer than Current, which is an
        // update staged for the next launch. One older than Current is never run again.
        let current = Self.isAppFrameworkVersions(dir) ? entries.first { active.contains($0.path) } : nil
        // The scan's own check sees only this user's apps. A browser another logged-in user runs may still load an older
        // version, so its old versions all stay. No answer counts as running.
        if current != nil, isolated || rule.running_apps.map({ anyUserRuns($0, config.runner) }) ?? true { return [] }
        for (i, e) in entries.enumerated() {
            if active.contains(e.path) || (keepRunning && i < keep) { continue }
            if let current, !Self.isNewer(e, than: current) {
                var v = Verdict(label: "\(e.name) (\(rule.name))", reasons: ["older than the version in use, \(current.name)"])
                v.olderThanInUse = true
                out.append(Scanner.Candidate(path: e.path, rule: rule, fromEach: false, verdict: v))
                continue
            }
            if keepDistinct, let n = versionKey(e.name)?.numbers {
                if keptNumbers.contains(n) { continue }
                if !keepRunning && keptNumbers.count < keep { keptNumbers.append(n); continue }
            } else if !keepRunning && kept < keep {
                kept += 1
                continue
            }
            let v = Verdict(
                label: "\(e.name) (\(rule.name))",
                reasons: [
                    keepRunning
                        ? "older build: nothing on disk says which one the app uses"
                        : byVersion ? "older version, newer ones kept" : "superseded version"
                ])
            out.append(Scanner.Candidate(path: e.path, rule: rule, fromEach: false, verdict: v))
        }
        return out
    }

    /// The entry a version file names: its first line, trimmed. Nil unless it is a plain version name that starts with a
    /// digit and cannot leave the folder. Read only when it is a small file.
    static func activeName(_ file: String) -> String? {
        var st = stat()
        guard lstat(file, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, st.st_size <= 4096,
            let data = FileManager.default.contents(atPath: file)
        else { return nil }
        let first = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false).first ?? ""
        let name = String(first.filter { !$0.isWhitespace })
        guard let c = name.first, c.isASCII, c.isNumber, !name.contains("/"), !name.contains("..") else { return nil }
        return name
    }

    /// The real path of a version entry that is itself a folder or a file, never a link. When the named one
    /// is a link or missing, every version is kept.
    static func realEntry(_ path: String) -> String? {
        var st = stat()
        guard lstat(path, &st) == 0, (st.st_mode & S_IFMT) != S_IFLNK else { return nil }
        return Paths.real(path)
    }

    /// Some user on this Mac runs a process with one of these exact names (`pgrep -x`, every user). Unknown is yes.
    static func anyUserRuns(_ names: [String], _ runner: CommandRunner) -> Bool {
        guard !names.isEmpty else { return true }
        return names.contains { name in
            guard let r = runner.run(["/usr/bin/pgrep", "-x", name], 5) else { return true }
            return r.status != 1
        }
    }

    /// `<x>.app/Contents/Frameworks/<y>.framework/Versions`: versions of a framework inside an app bundle.
    static func isAppFrameworkVersions(_ dir: String) -> Bool {
        let parts = dir.split(separator: "/")
        guard parts.count >= 5, parts[parts.count - 1] == "Versions" else { return false }
        return parts[parts.count - 2].hasSuffix(".framework") && parts[parts.count - 3] == "Frameworks"
            && parts[parts.count - 4] == "Contents" && parts[parts.count - 5].hasSuffix(".app")
    }

    /// Newer by its version number or, for a staged update, by its date. Either one keeps it.
    static func isNewer(_ e: (path: String, name: String, mtime: Int64), than current: (path: String, name: String, mtime: Int64)) -> Bool {
        if e.mtime > current.mtime { return true }
        guard let a = versionKey(e.name), let b = versionKey(current.name) else { return true }
        return a > b
    }

    struct VersionKey: Comparable, Equatable {
        var numbers: [Int]
        var build: String
        static func < (a: VersionKey, b: VersionKey) -> Bool {
            for (x, y) in zip(a.numbers, b.numbers) where x != y { return x < y }
            if a.numbers.count != b.numbers.count { return a.numbers.count < b.numbers.count }
            return a.build < b.build
        }
    }

    /// The numbers in a version-like name, for ordering: "iPhone15,2 17.5.1 (21F90)" sorts by 17.5.1
    /// then build 21F90; "1.82.0-aarch64" by 1.82.0. nil when the name has no number.
    static func versionKey(_ name: String) -> VersionKey? {
        var rest = Substring(name)
        // Skip a leading device model ("iPhone15,2 ") so the OS version decides.
        // A bare device model ("iPhone15,2") names no OS version: its numbers are the model's.
        if rest.contains(","), !rest.contains(" ") { return nil }
        if let sp = rest.firstIndex(of: " "), rest[..<sp].contains(",") { rest = rest[rest.index(after: sp)...] }
        guard let start = rest.firstIndex(where: { $0.isASCII && $0.isNumber }) else { return nil }
        let tail = rest[start...]
        let end = tail.firstIndex { !($0.isASCII && $0.isNumber) && $0 != "." } ?? tail.endIndex
        let nums = tail[..<end].split(separator: ".").compactMap { Int($0) }
        guard !nums.isEmpty else { return nil }
        var build = ""
        if let open = rest.firstIndex(of: "("), let close = rest[open...].firstIndex(of: ")") {
            build = String(rest[rest.index(after: open)..<close])
        }
        return VersionKey(numbers: nums, build: build)
    }
}
