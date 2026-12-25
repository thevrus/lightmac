import Darwin
import Foundation

extension Providers {
    // MARK: Rotated logs in dot-folders

    /// Rotated copies of a log (`x.N`, `x.old`, `x.N.gz`, `x.log.gz`) in a `logs` or `log` folder, or one folder below
    /// it, under a dot-folder of home. Only next to the live log `x`: without it `log.1` may be a database's or a ring
    /// log's current data. Chat logs, histories and archives are the user's and never matched. A folder holding a
    /// `.git`, or a bare repository, is not read: branch names end up as files under `logs/`. A file a process has open
    /// is held.
    static func rotatedLogs(
        _ rule: Rule, home: String, now: Int64, openFiles: () -> [String: String]? = Processes.openFiles
    ) -> [Scanner.Candidate] {
        var files: [String] = []
        for e in Dir.read(home) ?? [] where e.isDir && !e.isSymlink && e.name.hasPrefix(".") && e.name != ".Trash" {
            var budget = 5_000  // folders per dot-folder, so one huge tree cannot stall the scan
            findRotated(home + "/" + e.name, depth: 0, belowLogs: nil, budget: &budget, into: &files)
        }
        files.removeAll { isKeptRecord(String($0.dropFirst(home.count + 1))) }
        guard !files.isEmpty else { return [] }
        let open = openFiles()
        return files.sorted().map { path in
            let age = now - (Dir.mtime(path) ?? now)
            var v = Verdict(tier: age > 7 * 86400 ? .junk : .warm, label: "\((path as NSString).lastPathComponent) (\(rule.name))")
            v.reasons = ["rotated log, last written \(Scanner.span(max(0, age))) ago"]
            let holder = open.map { $0[(Paths.real(path) ?? path).lowercased()] } ?? "an unknown process"
            if let holder {
                v.floor = .hot
                v.reasons.insert(open == nil ? "could not check whether it is open" : "\(holder) has it open", at: 0)
            }
            return Scanner.Candidate(path: path, rule: rule, fromEach: false, verdict: v)
        }
    }

    /// The live log a rotated copy was cut from, nil for any other name.
    static func liveLogName(_ name: String) -> String? {
        // `.N` only after a non-digit: `app.2026.12.13` is a date, and may be the live log.
        if let m = name.wholeMatch(of: #/(.*[^0-9])\.[0-9]{1,3}(\.gz)?/#) { return String(m.1) }
        if let m = name.wholeMatch(of: #/(.+)\.old|(.+\.log)\.gz/#) { return (m.1 ?? m.2).map(String.init) }
        return nil
    }

    /// Chat logs (`.weechatlog.1` too), histories, archives, audit trails, transcripts, sessions, journals and
    /// backups: records someone keeps, not diagnostics.
    private static func isKeptRecord(_ relative: String) -> Bool {
        let p = relative.lowercased()
        return ["chat", "irc", "history", "archive", "audit", "transcript", "session", "journal", "backup"].contains {
            p.contains($0)
        }
    }

    /// `belowLogs` counts folders under the nearest `logs` or `log`, nil outside one. Only 0 and 1 are read as logs.
    private static func findRotated(_ dir: String, depth: Int, belowLogs: Int?, budget: inout Int, into out: inout [String]) {
        guard budget > 0, let entries = Dir.read(dir) else { return }
        budget -= 1
        let names = Set(entries.map(\.name))
        if names.contains(".git") || (names.contains("HEAD") && names.contains("objects")) { return }
        // The live log must be a real file: a dangling link or a pipe named `x.log` proves nothing writes it.
        let live = Set(entries.filter { !$0.isDir && !$0.isSymlink && isRegularFile(dir + "/" + $0.name) }.map(\.name))
        for e in entries where !e.isSymlink {
            let path = dir + "/" + e.name
            if e.isDir {
                let n = e.name.lowercased()
                if depth >= 4 || n == ".git" || n == "node_modules" || n == "worktrees" || n == "registry" || n.contains("cache") {
                    continue
                }
                // Already below a logs folder, a nested `log` does not start the count again.
                let below = belowLogs.map { $0 + 1 } ?? (n == "logs" || n == "log" ? 0 : nil)
                findRotated(path, depth: depth + 1, belowLogs: below, budget: &budget, into: &out)
            } else if let belowLogs, belowLogs <= 1, let x = liveLogName(e.name), live.contains(x), isRegularFile(path) {
                out.append(path)
            }
        }
    }

    static func isRegularFile(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0 && st.st_mode & S_IFMT == S_IFREG
    }

    // MARK: AI models inside apps

    /// Model files (`*.gguf`, `*.safetensors`, `*.mlmodelc`) over `min_mb` (100) MB that apps keep for themselves, in a
    /// models folder under `~/Library/Application Support/<app>` or in `~/.<app>/models`. Always `review`. Ollama's and
    /// LM Studio's are the AI Tools page's; recordings are the user's own.
    static func appModels(_ rule: Rule, home: String) -> [Scanner.Candidate] {
        let min = Int64(rule.paramInt("min_mb") ?? 100) * 1_000_000
        var roots: [(path: String, inModels: Bool)] = []
        let support = home + "/Library/Application Support"
        for e in Dir.read(support) ?? [] where e.isDir && !e.isSymlink && !ownedElsewhere(e.name) {
            roots.append((support + "/" + e.name, false))
        }
        for e in Dir.read(home) ?? [] where e.isDir && !e.isSymlink && e.name.hasPrefix(".") && !ownedElsewhere(e.name) {
            let models = home + "/" + e.name + "/models"
            if Paths.isDir(models) && !Paths.isSymlink(models) { roots.append((models, true)) }
        }
        var found: [String] = []
        for root in roots {
            var budget = 2_000
            findModels(root.path, depth: 0, inModels: root.inModels, min: min, budget: &budget, into: &found)
        }
        return found.sorted().map { path in
            let v = Verdict(
                label: "\((path as NSString).lastPathComponent) (\(rule.name))",
                reasons: ["an AI model in an app's folder: a downloaded one may come back, one you added yourself will not"])
            return Scanner.Candidate(path: path, rule: rule, fromEach: false, verdict: v)
        }
    }

    private static func ownedElsewhere(_ name: String) -> Bool {
        let n = name.lowercased().filter { $0.isLetter }
        return n.contains("ollama") || n.contains("lmstudio")
    }

    private static func findModels(_ dir: String, depth: Int, inModels: Bool, min: Int64, budget: inout Int, into out: inout [String]) {
        guard budget > 0, let entries = Dir.read(dir) else { return }
        budget -= 1
        for e in entries where !e.isSymlink && !ownedElsewhere(e.name) {
            let path = dir + "/" + e.name
            let ext = (e.name as NSString).pathExtension.lowercased()
            if e.isDir {
                let n = e.name.lowercased()
                if ext == "mlmodelc" {
                    if inModels && logicalSize(path) > min { out.append(path) }
                } else if depth < 6 && n != "meetings" && n != "recordings" {
                    findModels(path, depth: depth + 1, inModels: inModels || n.contains("model"), min: min, budget: &budget, into: &out)
                }
            } else if inModels && (ext == "gguf" || ext == "safetensors") && logicalSize(path) > min {
                out.append(path)
            }
        }
    }

    /// The bytes of a file, or of the files in a folder; links are not followed.
    private static func logicalSize(_ path: String) -> Int64 {
        var st = stat()
        guard lstat(path, &st) == 0 else { return 0 }
        if st.st_mode & S_IFMT == S_IFREG { return Int64(st.st_size) }
        guard st.st_mode & S_IFMT == S_IFDIR else { return 0 }
        return (Dir.read(path) ?? []).reduce(0) { $0 + logicalSize(path + "/" + $1.name) }
    }
}
