// Ollama's downloaded models, read from its manifests (small JSON files) and removed only by `ollama rm`, never by
// path. Layout and `ollama rm` behavior checked on 2026-12-13 against ollama/ollama `manifest/manifest.go`,
// `manifest/paths.go` and docs/faq.mdx: manifests under `models/manifests/<host>/<namespace>/<model>/<tag>` (and the
// newer `manifests-v2`), blobs shared between models, removed by Ollama only when no model uses them.
//
// Ollama keeps no record of when a model last ran: it never sets a blob's times, and APFS updates the access time
// only when it is older than the change time. So "not used" here is the date it was pulled, and nothing starts ticked.
import CryptoKit
import Darwin
import Foundation

/// One downloaded model: its name as `ollama` spells it and the blobs it needs.
public struct OllamaModel: Sendable, Equatable, Identifiable {
    public var id: String { name }
    /// `llama3:latest`, `me/tuned:1b`, `hf.co/org/model:q4`.
    public var name: String
    public var manifest: String
    /// Blob digest → size, from the manifest. The config blob is one of them.
    public var blobs: [String: UInt64]
    /// When the manifest was written: the pull. Seconds since 1970.
    public var pulled: Int64
    /// SHA-256 of the manifest's bytes; `ollama list` shows its first 12 digits as the ID.
    public var digest: String

    public init(name: String, manifest: String, blobs: [String: UInt64], pulled: Int64, digest: String = "") {
        self.name = name
        self.manifest = manifest
        self.blobs = blobs
        self.pulled = pulled
        self.digest = digest
    }

    public var bytes: UInt64 { blobs.values.reduce(0, +) }
}

/// What the page shows: models that may go, and the rest with the reason they stay.
public struct OllamaReport: Sendable, Equatable {
    public var models: [OllamaModel] = []
    /// Not loaded, pulled over 30 days ago.
    public var offered: [OllamaModel] = []
    public var kept: [Refusal] = []
    /// Ollama's server answers. When it does not, nothing is run: removing needs it, and asking would start it.
    public var serverUp = false

    public init() {}

    /// What removing `chosen` frees: blobs no other model needs, each counted once.
    public func freed(_ chosen: Set<String>) -> UInt64 {
        let staying = models.filter { !chosen.contains($0.name) }.reduce(into: Set<String>()) { $0.formUnion($1.blobs.keys) }
        var going: [String: UInt64] = [:]
        for m in models where chosen.contains(m.name) {
            for (d, size) in m.blobs where !staying.contains(d) { going[d] = size }
        }
        return going.values.reduce(0, +)
    }
}

public struct OllamaModels: Sendable {
    public static let unusedDays = 30
    /// Process names of Ollama's server and app. Without one running, `ollama` is never run: its CLI starts the app
    /// when the server does not answer.
    public static let serverProcesses: Set<String> = ["ollama", "Ollama"]

    /// The models folder: `OLLAMA_MODELS`, else `~/.ollama/models`.
    public var root: String
    public var binary: String
    public var runner: CommandRunner
    /// Names of running processes; nil when the list cannot be read.
    public var processes: @Sendable () -> Set<String>?
    /// `OLLAMA_HOST`. When it names another computer, `ollama` would talk to that one: nothing is offered then.
    public var host: String?

    public init(
        root: String, binary: String = "ollama", runner: CommandRunner,
        processes: @escaping @Sendable () -> Set<String>? = { Processes.runningNamesOrNil() }, host: String? = nil
    ) {
        self.root = root
        self.binary = binary
        self.runner = runner
        self.processes = processes
        self.host = host
    }

    public static let none = OllamaModels(root: "/nonexistent", runner: .none, processes: { nil })

    /// This Mac's Ollama: its models folder and binary, where the app or Homebrew put it.
    public static func live(home: String = Paths.home, env: [String: String] = ProcessInfo.processInfo.environment) -> OllamaModels {
        let root = env["OLLAMA_MODELS"].flatMap { $0.isEmpty ? nil : Paths.expand($0) } ?? home + "/.ollama/models"
        let app = "/Applications/Ollama.app/Contents/Resources/ollama"
        let binary = LiveCommand.resolve("ollama") ?? (FileManager.default.isExecutableFile(atPath: app) ? app : "ollama")
        return OllamaModels(root: root, binary: binary, runner: .live, host: env["OLLAMA_HOST"])
    }

    // MARK: Reading

    /// Every model with a manifest that parses. Never reads a blob.
    public func models() -> [OllamaModel] {
        var out: [OllamaModel] = []
        var seen = Set<String>()
        for dir in ["manifests", "manifests-v2"] {
            let base = root + "/" + dir
            for host in Self.list(base) {
                for ns in Self.list(base + "/" + host) {
                    for model in Self.list(base + "/" + host + "/" + ns) {
                        let folder = [base, host, ns, model].joined(separator: "/")
                        for tag in Self.list(folder, folders: false) {
                            let path = folder + "/" + tag
                            let name = Self.name(host: host, namespace: ns, model: model, tag: tag)
                            guard !seen.contains(name), let m = Self.read(path, name: name) else { continue }
                            seen.insert(name)
                            out.append(m)
                        }
                    }
                }
            }
        }
        return out.sorted { $0.name < $1.name }
    }

    /// `registry.ollama.ai/library/llama3/latest` → `llama3:latest`; another namespace keeps it, another host keeps both.
    static func name(host: String, namespace: String, model: String, tag: String) -> String {
        let official = host == "registry.ollama.ai" || host == "ollama.com"
        if official && namespace == "library" { return "\(model):\(tag)" }
        if official { return "\(namespace)/\(model):\(tag)" }
        return "\(host)/\(namespace)/\(model):\(tag)"
    }

    /// A manifest: `config` and `layers`, each with `digest` and `size`. At most 1 MiB; nil when it does not parse.
    static func read(_ path: String, name: String) -> OllamaModel? {
        var st = stat()
        // The v2 layout links each manifest to a blob; the date is the link's, made at the pull.
        guard lstat(path, &st) == 0 else { return nil }
        let pulled = Int64(st.st_mtimespec.tv_sec)
        guard st.st_size <= 1 << 20 || (st.st_mode & S_IFMT) == S_IFLNK,
            let data = Dataless.offline({ FileManager.default.contents(atPath: path) }), data.count <= 1 << 20,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        var blobs: [String: UInt64] = [:]
        let layers = (json["layers"] as? [[String: Any]] ?? []) + [json["config"] as? [String: Any] ?? [:]]
        for l in layers {
            guard let d = l["digest"] as? String, let size = (l["size"] as? NSNumber)?.uint64Value else { continue }
            blobs[d] = size
        }
        guard !blobs.isEmpty else { return nil }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return OllamaModel(name: name, manifest: path, blobs: blobs, pulled: pulled, digest: digest)
    }

    private static func list(_ dir: String, folders: Bool = true) -> [String] {
        (Dir.read(dir) ?? []).filter { !$0.name.hasPrefix(".") && (folders ? $0.isDir : !$0.isDir) }.map(\.name).sorted()
    }

    /// `OLLAMA_HOST` is unset, or names this Mac.
    public var hostIsLocal: Bool {
        guard var h = host?.trimmingCharacters(in: .whitespaces).lowercased(), !h.isEmpty else { return true }
        if let r = h.range(of: "://") { h = String(h[r.upperBound...]) }
        h = String(h.prefix { $0 != "/" })
        if h.hasPrefix("[") {
            h = String(h.dropFirst().prefix { $0 != "]" })
        } else if h.filter({ $0 == ":" }).count == 1 {
            h = String(h.prefix { $0 != ":" })
        }
        return ["", "localhost", "127.0.0.1", "::1", "0.0.0.0"].contains(h)
    }

    /// The server is running. Unknown counts as not: then nothing runs.
    public func serverUp() -> Bool {
        guard let names = processes() else { return false }
        return !names.isDisjoint(with: Self.serverProcesses)
    }

    /// Names `ollama ps` lists as loaded. Nil when the server is closed or did not answer: then nothing is offered as
    /// safe to remove.
    public func loaded() -> Set<String>? {
        guard serverUp(), let r = runner.run([binary, "ps"], 10), r.status == 0 else { return nil }
        return Self.loaded(psOutput: r.output)
    }

    /// NAME → ID from `ollama list`: the models the running server has, and which manifest each one is.
    func listed() -> [String: String]? {
        guard serverUp(), let r = runner.run([binary, "list"], 10), r.status == 0 else { return nil }
        var out: [String: String] = [:]
        for line in r.output.split(separator: "\n").dropFirst() {
            let cols = line.split(separator: " ", omittingEmptySubsequences: true)
            if cols.count >= 2 { out[String(cols[0])] = String(cols[1]) }
        }
        return out
    }

    /// The NAME column of `ollama ps` (it has no JSON output).
    static func loaded(psOutput: String) -> Set<String> {
        var out = Set<String>()
        for line in psOutput.split(separator: "\n").dropFirst() {
            if let name = line.split(separator: " ", omittingEmptySubsequences: true).first { out.insert(String(name)) }
        }
        return out
    }

    /// Reads the models and judges each one.
    public func report(now: Date = Date()) -> OllamaReport {
        var r = OllamaReport()
        r.models = models()
        guard !r.models.isEmpty else { return r }
        guard hostIsLocal else {
            r.kept = r.models.map { Refusal(path: $0.name, reason: "Ollama is set to use another computer") }
            return r
        }
        let loaded = loaded()
        r.serverUp = loaded != nil
        let cutoff = Int64(now.timeIntervalSince1970) - Int64(Self.unusedDays) * 86_400
        for m in r.models {
            if let why = Self.hold(m, loaded: loaded, cutoff: cutoff, now: now) {
                r.kept.append(Refusal(path: m.name, reason: why))
            } else {
                r.offered.append(m)
            }
        }
        return r
    }

    static func hold(_ m: OllamaModel, loaded: Set<String>?, cutoff: Int64, now: Date) -> String? {
        if let loaded, loaded.contains(m.name) { return "In use now" }
        if m.pulled >= cutoff {
            let days = max(0, (Int64(now.timeIntervalSince1970) - m.pulled) / 86_400)
            return days == 0 ? "Downloaded today" : "Downloaded \(days) day\(days == 1 ? "" : "s") ago"
        }
        return nil
    }

    // MARK: Removing

    /// Runs `ollama rm <name>` for each name a fresh look still offers, one by one, and only when the running server
    /// lists that name with the same manifest this read: a server using another models folder is never asked. Nothing
    /// runs when the server is closed. Returns the names Ollama removed and the rest with the reason.
    public func remove(_ names: [String], now: Date = Date()) -> (removed: [String], refused: [Refusal]) {
        let fresh = report(now: now)
        guard fresh.serverUp, let listed = listed() else {
            return ([], names.map { Refusal(path: $0, reason: "Ollama is not open") })
        }
        let digests = Dictionary(fresh.models.map { ($0.name, $0.digest) }, uniquingKeysWith: { a, _ in a })
        let offered = Set(fresh.offered.map(\.name))
        let why = Dictionary(fresh.kept.map { ($0.path, $0.reason) }, uniquingKeysWith: { a, _ in a })
        var removed: [String] = []
        var refused: [Refusal] = []
        for name in names {
            guard offered.contains(name) else {
                refused.append(Refusal(path: name, reason: why[name] ?? "no longer there"))
                continue
            }
            guard let id = listed[name], id.count == 12, let digest = digests[name], digest.hasPrefix(id.lowercased()) else {
                refused.append(Refusal(path: name, reason: "Ollama has a different copy of it"))
                continue
            }
            if let r = runner.run([binary, "rm", name], 60), r.status == 0 {
                removed.append(name)
            } else {
                refused.append(Refusal(path: name, reason: "Ollama could not remove it"))
            }
        }
        return (removed, refused)
    }
}
