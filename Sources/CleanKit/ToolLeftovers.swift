// Folders AI tools leave in the home folder after the tool itself is gone. Owner hints come from Fresh/Owners.swift
// (`Hints.byName`). LM Studio's homes (`~/.lmstudio`, the older `~/.cache/lm-studio`) are from its own
// findLMStudioHome; checked 2026-12-13.
import Darwin
import Foundation

public struct ToolLeftover: Sendable, Equatable, Identifiable {
    public var id: String { folder }
    public var tool: String
    public var folder: String
    /// What moves: the folder's contents, one level down. The remover never takes a folder right in the home.
    public var items: [PathSize]
    public var modelBytes: UInt64

    public var bytes: UInt64 { items.reduce(0) { $0 + $1.bytes } }
}

public struct PathSize: Sendable, Equatable {
    public var path: String
    public var bytes: UInt64
    public init(path: String, bytes: UInt64) {
        self.path = path
        self.bytes = bytes
    }
}

public struct LeftoverReport: Sendable, Equatable {
    public var offered: [ToolLeftover] = []
    /// Folders found and kept, with the reason ("LM Studio is still on this Mac").
    public var kept: [Refusal] = []
    public var partial = false
    public init() {}
}

public struct ToolLeftovers: Sendable {
    public static let quietDays = 30

    struct Candidate {
        var folder: String
        var hint: String
        /// Folder names of its editor extension, up to the version (`openai.chatgpt-0.4.1-darwin-arm64`).
        var extensions: [String] = []
    }

    static let candidates: [Candidate] = [
        Candidate(folder: ".lmstudio", hint: "lmstudio"),
        Candidate(folder: ".cache/lm-studio", hint: "lm-studio"),
        Candidate(folder: ".ollama", hint: "ollama"),
        Candidate(folder: ".cursor", hint: "cursor"),
        // The Codex IDE extension is `openai.chatgpt` (marketplace.visualstudio.com, checked 2026-12-13).
        Candidate(folder: ".codex", hint: "codex", extensions: ["openai.chatgpt-"]),
    ]

    /// Where VS Code and its forks keep extensions, under the home folder.
    static let extensionDirs = ToolPlaces.editorExtensionDirs

    public var home: String
    public var tools: ToolLocator
    var apps: @Sendable () -> AppIndex
    /// Command folders outside the home that a GUI app's PATH may miss: Nix profiles.
    var systemBins: [String]

    public init(home: String = Paths.home, tools: ToolLocator = .live, isolated: Bool = Paths.isolated) {
        self.home = home
        self.tools = tools
        self.apps = { AppIndex(AppIndex.scan(home: home, isolated: isolated)) }
        let user = ProcessInfo.processInfo.environment["USER"].flatMap { $0.isEmpty ? nil : $0 } ?? NSUserName()
        self.systemBins = ["/etc/profiles/per-user/\(user)/bin/", "/run/current-system/sw/bin/"]
    }

    init(home: String, tools: ToolLocator, apps: [InstalledApp], systemBins: [String] = []) {
        self.home = home
        self.tools = tools
        self.apps = { AppIndex(apps) }
        self.systemBins = systemBins
    }

    public func report(now: Date = Date()) -> LeftoverReport {
        var r = LeftoverReport()
        let found = Self.candidates.map { home + "/" + $0.folder }.enumerated().filter { Paths.isDir($0.element) }
        guard !found.isEmpty else { return r }
        let index = apps()
        let cutoff = Int64(now.timeIntervalSince1970) - Int64(Self.quietDays) * 86_400
        for (i, folder) in found {
            guard let hint = Hints.byName[Self.candidates[i].hint] else { continue }
            if let why = installed(hint, extensions: Self.candidates[i].extensions, index: index) {
                r.kept.append(Refusal(path: folder, reason: why))
                continue
            }
            // Kept sign-in items are still walked: their dates, iCloud state and read errors count for the whole
            // folder, so a token refreshed yesterday keeps the rest from being offered.
            var secrets: [String] = []
            let walked = Dataless.offline { () -> [(String, Measure)] in
                var names: [String] = []
                for e in Dir.read(folder) ?? [] where !e.isSymlink {
                    let path = folder + "/" + e.name
                    if Self.holdsSecret(path, isDir: e.isDir) { secrets.append(path) }
                    names.append(path)
                }
                return Array(zip(names, names.isEmpty ? [] : Walk().run(names)))
            }
            for path in secrets { r.kept.append(Refusal(path: path, reason: "May hold a sign-in or key")) }
            let parts = walked.filter { !secrets.contains($0.0) }
            let newest = walked.map(\.1.newest).max() ?? 0
            if walked.contains(where: { $0.1.inCloud > 0 }) {
                r.kept.append(Refusal(path: folder, reason: "Only in iCloud, not read"))
            } else if walked.contains(where: { $0.1.errors > 0 }) {
                r.partial = true
                r.kept.append(Refusal(path: folder, reason: "Some of it couldn't be read"))
            } else if newest >= cutoff {
                let days = max(0, (Int64(now.timeIntervalSince1970) - newest) / 86_400)
                r.kept.append(Refusal(path: folder, reason: "Used \(days) day\(days == 1 ? "" : "s") ago"))
            } else if !parts.isEmpty {
                let items = parts.map { PathSize(path: $0.0, bytes: $0.1.bytes) }.sorted { $0.bytes > $1.bytes }
                let models = parts.filter { ($0.0 as NSString).lastPathComponent == "models" }.reduce(UInt64(0)) { $0 + $1.1.bytes }
                r.offered.append(ToolLeftover(tool: hint.tool, folder: folder, items: items, modelBytes: models))
            }
        }
        return r
    }

    /// Why the tool still counts as on this Mac: its app, its editor extension, or its command outside the folder
    /// itself. Nil: gone.
    func installed(_ hint: ToolHint, extensions: [String] = [], index: AppIndex) -> String? {
        if let app = hint.apps.lazy.compactMap({ index.owner(of: $0) }).first { return "\(app.name) is still on this Mac" }
        let bins = Self.homeBins.map { home + $0 } + systemBins
        for c in hint.commands where tools.exists(c) || bins.contains(where: { !Paths.glob($0 + c).isEmpty || Paths.isSymlink($0 + c) }) {
            return "The \(c) command is still on this Mac"
        }
        for dir in Self.extensionDirs where !extensions.isEmpty {
            let names = (Dir.read(home + dir) ?? []).map { $0.name.lowercased() }
            if names.contains(where: { n in extensions.contains { n.hasPrefix($0) } }) {
                return "Its extension is still in \(Paths.tilde(home + dir))"
            }
        }
        return nil
    }

    /// Where a GUI app's PATH does not look but installers put commands: npm, bun, volta, pnpm and nvm globals, Nix's
    /// own profile, and mise and asdf shims and installs.
    static let homeBins = [
        "/.local/bin/", "/bin/", "/.npm-global/bin/", "/.bun/bin/", "/.volta/bin/", "/Library/pnpm/", "/.nvm/versions/node/*/bin/",
        "/.nix-profile/bin/", "/.local/state/nix/profile/bin/", "/.local/share/mise/shims/", "/.local/share/mise/installs/*/*/bin/",
        "/.asdf/shims/", "/.asdf/installs/*/*/bin/",
    ]

    /// A name that may hold a sign-in: `auth.json`, a token, a credential, a key (`id_ed25519`, `*.pem`).
    static func secretName(_ name: String) -> Bool {
        let n = name.lowercased()
        return ["auth", "token", "credential", "key", "secret", "password"].contains { n.contains($0) } || n.hasPrefix("id_")
            || n.hasSuffix(".pem")
    }

    /// The item has such a name, or is a folder with such a file or folder anywhere inside it (links not followed). It
    /// never moves.
    static func holdsSecret(_ path: String, isDir: Bool) -> Bool {
        if secretName((path as NSString).lastPathComponent) { return true }
        guard isDir else { return false }
        var stack = [path]
        while let dir = stack.popLast() {
            for e in Dir.read(dir) ?? [] {
                if secretName(e.name) { return true }
                if e.isDir && !e.isSymlink { stack.append(dir + "/" + e.name) }
            }
        }
        return false
    }
}
