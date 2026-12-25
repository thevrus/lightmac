import Darwin
import Foundation

/// Where and how the fresh-Mac finder looks. Tests point `home` at a fixture and pass fixed
/// tools and a fake runner; nothing here changes the disk.
public struct FreshConfig: Sendable {
    public var baseline: Baseline
    public var catalog: Catalog?
    public var home: String
    /// Only look inside `home`: no `/Library`, no `/Applications`, no tools run.
    public var isolated: Bool
    public var projectRoots: [String]
    public var runner: CommandRunner
    public var tools: ToolLocator
    /// Read login items with `sfltool dumpbtm`. Off unless asked for: read-only, but macOS may
    /// show a password dialog for it.
    public var readLoginItems: Bool
    public var simulatorRuntimes: Bool
    /// What the user chose never to see. nil reads `ignore.json` under `home`.
    public var ignore: IgnoreList?

    public init(
        baseline: Baseline, catalog: Catalog? = nil, home: String = Paths.home, isolated: Bool = Paths.isolated,
        projectRoots: [String]? = nil, runner: CommandRunner = .live, tools: ToolLocator = .live
    ) {
        self.baseline = baseline
        self.catalog = catalog
        self.home = home
        self.isolated = isolated
        self.projectRoots = projectRoots ?? ExpansionConfig().projectRoots
        self.runner = runner
        self.tools = tools
        readLoginItems = false
        simulatorRuntimes = !isolated
    }
}

/// Finds what a fresh install would not have and nothing owns: every path beyond the baseline
/// gets an owner (installed app, installed tool, the user) or becomes a finding. Read-only.
public struct OwnerMapFinder: FreshFinder {
    public var config: FreshConfig
    /// App leftovers come from the uninstaller's `orphans()` (stream D); its app list counts only
    /// for apps whose bundle is on disk.
    public var uninstaller: any Uninstaller

    public init(config: FreshConfig, uninstaller: any Uninstaller = FakeUninstaller()) {
        self.config = config
        self.uninstaller = uninstaller
    }

    /// Bytes and items nothing owns and that we are sure about. Guesses (`possible`) and AI
    /// models are never in the score.
    public func score(_ findings: [FreshFinding]) -> FreshScore {
        Self.total(findings.filter { $0.owner == .none && $0.kind != .aiModel && $0.confidence != .possible })
    }

    /// What nothing seems to own but is only a guess: shown apart, "you might check".
    public func possible(_ findings: [FreshFinding]) -> FreshScore {
        Self.total(findings.filter { $0.owner == .none && $0.kind != .aiModel && $0.confidence == .possible })
    }

    static func total(_ f: [FreshFinding]) -> FreshScore { FreshScore(bytes: f.reduce(0) { $0 + $1.bytes }, items: f.count) }

    func context() async -> Context {
        let home = config.home
        var apps = AppIndex.scan(home: home, isolated: config.isolated)
        let known = Set(apps.map(\.bundleID))
        apps += await uninstaller.installedApps().filter {
            !known.contains($0.bundleID) && Paths.exists(Baseline.expand($0.path, home: home))
        }
        return Context(config: config, apps: AppIndex(apps))
    }

    /// Every path beyond the baseline in `~`, `~/Library` and `/Library` with its owner: an app, a
    /// tool, the user, or nobody. Not sized. `findings()` is the part of it nobody owns.
    public func ownerMap() async -> [FreshFinding] {
        let ctx = await context()
        return (ctx.homeEntries() + ctx.libraryEntries()).sorted { $0.path < $1.path }
    }

    public func findings() async -> [FreshFinding] {
        let home = config.home
        let ctx = await context()
        var found = (ctx.homeEntries() + ctx.libraryEntries()).filter { $0.owner == .none }
        found += LaunchItems.findings(home: home, isolated: config.isolated, apps: ctx.apps)
        if config.readLoginItems, let r = config.runner.run(["sfltool", "dumpbtm"], 30), r.status == 0 {
            found += LaunchItems.loginFindings(LaunchItems.parseBTM(r.output, uid: getuid()), home: home, uid: getuid())
        }
        found += ctx.toolchains()
        if config.simulatorRuntimes { found += Simulators.findings(runner: config.runner) }
        found += ctx.aiModels()
        found += await uninstaller.orphans().map {
            FreshFinding(
                path: Baseline.expand($0.path, home: home), bytes: $0.bytes, kind: .appLeftover, owner: .none,
                confidence: $0.preselected ? $0.confidence : .possible, reason: $0.reason)
        }
        return (config.ignore ?? IgnoreList.load(home: home)).apply(ctx.finish(found))
    }
}

extension OwnerMapFinder {
    struct Context {
        var config: FreshConfig
        var apps: AppIndex
        var home: String { config.home }
        var baseline: Baseline { config.baseline }
        let homeBins: Set<String>

        init(config: FreshConfig, apps: AppIndex) {
            self.config = config
            self.apps = apps
            homeBins = Self.homeBins(config.home)
        }

        /// Commands installed inside the home folder, where `PATH` checks miss them in a GUI app.
        static func homeBins(_ home: String) -> Set<String> {
            var dirs = [
                ".cargo/bin", ".local/bin", ".bun/bin", ".deno/bin", "go/bin", ".volta/bin", "Library/pnpm", ".npm-global/bin",
                ".local/share/mise/shims", ".asdf/shims", ".pyenv/shims", ".rbenv/shims", ".dotnet/tools", ".lmstudio/bin",
                ".orbstack/bin", ".docker/bin", ".claude/local", ".ghcup/bin", ".pub-cache/bin", ".pulumi/bin",
            ].map { home + "/" + $0 }
            for v in Dir.read(home + "/.nvm/versions/node") ?? [] { dirs.append(home + "/.nvm/versions/node/\(v.name)/bin") }
            for c in Dir.read(home + "/.sdkman/candidates") ?? [] { dirs.append(home + "/.sdkman/candidates/\(c.name)/current/bin") }
            var out = Set<String>()
            for d in dirs { for e in Dir.read(d) ?? [] { out.insert(e.name) } }
            return out
        }

        func installed(_ command: String) -> Bool { homeBins.contains(command) || config.tools.exists(command) }

        func owner(_ hint: ToolHint, at path: String) -> Owner? {
            for a in hint.apps { if let app = apps.owner(of: a) { return .app(bundleID: app.bundleID) } }
            for m in hint.markers where Paths.exists(path + "/" + m) { return .tool(name: hint.tool) }
            for c in hint.commands where installed(c) { return .tool(name: c) }
            return nil
        }

        /// Who a dotfile or dot folder in `~` (or an entry of `~/.config`) belongs to. In order:
        /// kept paths and plain files are the user's; then an installed app or tool; then a git
        /// repository or a `~/.config` folder is the user's; what is left has no owner, and since
        /// that rests on a name match it is only ever a guess (`possible`).
        func classify(_ name: String, at path: String, isDir: Bool, userConfig: Bool) -> FreshFinding {
            func entry(_ owner: Owner, _ reason: String) -> FreshFinding {
                FreshFinding(path: path, bytes: 0, kind: .dotfile, owner: owner, confidence: .possible, reason: reason)
            }
            if baseline.isKept(path, home: home) { return entry(.user, "yours: keys, credentials or your data") }
            // A file in ~ is config you (or a tool, for you) wrote: .aliases, .pgpass, .zshrc.local.
            if !isDir { return entry(.user, "your file") }
            let hint = Hints.hint(for: name)
            if let hint, let o = owner(hint, at: path) { return entry(o, "\(hint.tool) is installed") }
            if Self.isGitRepo(path) { return entry(.user, "your git repository") }
            let guess = hint ?? Hints.inferred(name)
            if hint == nil, let o = owner(guess, at: path) { return entry(o, "\(guess.tool) is installed") }
            if userConfig { return entry(.user, "your configuration") }
            return entry(
                .none, hint != nil ? "left by \(guess.tool), which is not installed" : "no installed app or tool named \(guess.tool)")
        }

        func homeEntries() -> [FreshFinding] {
            let containers = baseline.containers.map { Baseline.expand($0, home: home) }
            var out: [FreshFinding] = []
            for e in Dir.read(home) ?? [] {
                let path = home + "/" + e.name
                // Folders and files without a dot are the user's own: never a finding.
                guard e.name.hasPrefix("."), !baseline.has(e.name, in: .home) else { continue }
                if containers.contains(where: { $0 == path || $0.hasPrefix(path + "/") }) { continue }
                out.append(classify(e.name, at: path, isDir: e.isDir && !e.isSymlink, userConfig: false))
            }
            for c in containers where Paths.isDir(c) && !Paths.isSymlink(c) {
                let config = c == home + "/.config"
                for e in Dir.read(c) ?? [] where e.name != ".DS_Store" {
                    out.append(classify(e.name, at: c + "/" + e.name, isDir: e.isDir && !e.isSymlink, userConfig: config))
                }
            }
            return out
        }

        /// Top-level entries of `~/Library` and `/Library` that macOS does not make, with owners.
        func libraryEntries() -> [FreshFinding] {
            var out: [FreshFinding] = []
            var areas: [(String, Baseline.Area)] = [(home + "/Library", .homeLibrary)]
            if !config.isolated { areas.append(("/Library", .library)) }
            for (root, area) in areas {
                for e in Dir.read(root) ?? [] where !baseline.has(e.name, in: area) {
                    let path = root + "/" + e.name
                    func entry(_ owner: Owner, _ reason: String) -> FreshFinding {
                        FreshFinding(path: path, bytes: 0, kind: .other, owner: owner, confidence: .possible, reason: reason)
                    }
                    let hint = Hints.hint(for: e.name) ?? Hints.inferred(e.name)
                    if baseline.isKept(path, home: home) {
                        out.append(entry(.user, "yours: keys, credentials or your data"))
                    } else if let o = owner(hint, at: path) {
                        out.append(entry(o, "\(hint.tool) is installed"))
                    } else {
                        out.append(entry(.none, "not made by macOS, and no installed app or tool named \(hint.tool)"))
                    }
                }
            }
            return out
        }

        func toolchains() -> [FreshFinding] {
            let roots = ExpansionConfig(projectRoots: config.projectRoots).existingRoots(home: home, isolated: config.isolated)
            var pins = Toolchains.projectPins(roots: roots)
            let configured = config.projectRoots.map { Baseline.expand($0, home: home) }
            if Toolchains.rootDropped(configured: configured, walked: roots) {
                pins[Toolchains.incomplete, default: Toolchains.Pins()].unreadable = true
            }
            // Not every project was seen: a pin may be missing, so these are guesses, out of the score.
            let guess = pins[Toolchains.incomplete]?.unreadable == true
            return Toolchains.findings(home: home, isolated: config.isolated, catalog: config.catalog, pins: pins).map {
                var reason = $0.reason
                if !$0.sure { reason += " (no project file we read pins these, so check before removing)" }
                if guess { reason += " (could not read every project, so a pin may be missing)" }
                return FreshFinding(
                    path: $0.path, bytes: 0, kind: .toolchain, owner: .none, confidence: $0.sure && !guess ? .likely : .possible,
                    reason: reason)
            }
        }

        static let defaultModelPaths = [
            "~/.ollama/models", "~/.lmstudio/models", "~/.cache/lm-studio/models", "~/.cache/huggingface/hub",
            "~/.cache/torch", "~/ComfyUI/models",
        ]

        /// AI models are always the user's call: reported with their owner, never auto-cleaned.
        func aiModels() -> [FreshFinding] {
            // Model stores are the review-tier `models` rules (logs and app caches of the same tools are not).
            let rules = (config.catalog?.enabled ?? []).filter {
                $0.kind == .path && $0.tier == .review && ($0.tags ?? []).contains("models")
            }
            let patterns = rules.isEmpty ? Self.defaultModelPaths : rules.flatMap { $0.paths ?? [] }
            var out: [FreshFinding] = []
            for raw in patterns {
                let pattern = Baseline.expand(raw, home: home)
                if config.isolated && !pattern.hasPrefix(home + "/") { continue }
                for p in Paths.hasGlob(pattern) ? Paths.glob(pattern) : [pattern] where Paths.exists(p) && !Paths.isSymlink(p) {
                    let key = modelOwnerKey(p)
                    let hint = Hints.hint(for: key) ?? Hints.inferred(key)
                    let owner = self.owner(hint, at: home + "/" + key) ?? .none
                    let why = owner == .none ? "\(hint.tool) is no longer installed" : "\(hint.tool) is installed"
                    out.append(
                        FreshFinding(
                            path: p, bytes: 0, kind: .aiModel, owner: owner, confidence: .possible,
                            reason: "AI models, your call (\(why))"))
                }
            }
            return out
        }

        /// The folder that names a model store's tool: `.ollama` for `~/.ollama/models`,
        /// `huggingface` for `~/.cache/huggingface/hub`.
        func modelOwnerKey(_ p: String) -> String {
            let rel = p.hasPrefix(home + "/") ? String(p.dropFirst(home.count + 1)) : p
            let parts = rel.split(separator: "/").map(String.init)
            guard let first = parts.first else { return rel }
            let containers = baseline.containers.map { Baseline.expand($0, home: home) }
            if parts.count > 1, containers.contains(home + "/" + first) { return parts[1] }
            return first
        }

        static func isGitRepo(_ p: String) -> Bool { Paths.exists(p + "/.git") }

        /// The parts of a finding that hold nothing the user keeps: the finding itself, or, when a
        /// kept path sits inside it, its entries without the kept ones (as deep as needed).
        func aroundKept(_ f: FreshFinding, depth: Int = 0) -> [FreshFinding] {
            if baseline.isKept(f.path, home: home) { return [] }
            guard baseline.holdsKept(f.path, home: home) else { return [f] }
            // Too deep, or a folder we cannot list: drop it rather than guess.
            guard depth < 8, let entries = Dir.read(f.path) else { return [] }
            return entries.flatMap { e -> [FreshFinding] in
                var part = f
                part.path = f.path + "/" + e.name
                part.bytes = 0
                return aroundKept(part, depth: depth + 1)
            }
        }

        static let maxPieces = 20

        /// The parts of a finding that hold no key, wallet or credentials file: the finding itself,
        /// or its entries without the secret ones. Unknown (unreadable, too big, too deep, too
        /// many pieces) drops it.
        func aroundSecrets(_ f: FreshFinding, depth: Int = 0) -> [FreshFinding] {
            if baseline.isSecret(name: (f.path as NSString).lastPathComponent, at: f.path) { return [] }
            guard Paths.isDir(f.path) else { return [f] }
            switch baseline.secretScan(f.path) {
            case .clean: return [f]
            case .unknown: return []
            case .found:
                guard depth < 8, let entries = Dir.read(f.path) else { return [] }
                var out: [FreshFinding] = []
                for e in entries where !e.isSymlink {
                    var part = f
                    part.path = f.path + "/" + e.name
                    part.bytes = 0
                    out += aroundSecrets(part, depth: depth + 1)
                    if out.count > 500 { return [] }
                }
                return out
            }
        }

        /// The safety gate every finding passes, whatever found it: nothing kept, nothing that
        /// holds something kept, no key or credentials inside, no git repository. Then merges
        /// duplicates, sizes what is left and stops nested findings counting bytes twice.
        func finish(_ raw: [FreshFinding]) -> [FreshFinding] {
            let priority: [FreshKind] = [.launchItem, .loginItem, .toolchain, .aiModel, .appLeftover, .dotfile, .other]
            // Folders that came from a name match or the uninstaller may hold anything; a version
            // manager's version folder or a model store is known content (and full of public .pem files).
            let searched: Set<FreshKind> = [.dotfile, .other, .appLeftover]
            var byPath: [String: FreshFinding] = [:]
            let parts = raw.flatMap { aroundKept($0) }.flatMap { f -> [FreshFinding] in
                guard searched.contains(f.kind) else { return [f] }
                if Self.isGitRepo(f.path) { return [] }
                // A folder with secrets all over it is not worth cutting into pieces: leave it be.
                let pieces = aroundSecrets(f)
                return pieces.count > Self.maxPieces ? [] : pieces
            }
            for f in parts {
                if f.owner == .user || f.owner == .system { continue }
                if let old = byPath[f.path], priority.firstIndex(of: old.kind)! <= priority.firstIndex(of: f.kind)! { continue }
                byPath[f.path] = f
            }
            var out = Array(byPath.values)
            let sized: Set<FreshKind> = [.dotfile, .other, .toolchain, .aiModel, .appLeftover]
            let toMeasure = out.indices.filter { sized.contains(out[$0].kind) && out[$0].bytes == 0 && Paths.exists(out[$0].path) }
            let measures = toMeasure.isEmpty ? [] : Walk().run(toMeasure.map { out[$0].path })
            for (i, m) in zip(toMeasure, measures) { out[i].bytes = m.bytes }
            Self.subtractNested(&out)
            out.sort {
                let a = FreshKind.allCases.firstIndex(of: $0.kind)!, b = FreshKind.allCases.firstIndex(of: $1.kind)!
                return a != b ? a < b : $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.path < $1.path
            }
            return out
        }

        /// A finding inside another finding: the outer one reports only what is left.
        static func subtractNested(_ fs: inout [FreshFinding]) {
            let key = fs.map { $0.path.replacingOccurrences(of: "/", with: "\u{1}") }
            let order = fs.indices.sorted { key[$0] < key[$1] }
            var stack: [Int] = []
            for i in order {
                while let top = stack.last, !fs[i].path.hasPrefix(fs[top].path + "/") { stack.removeLast() }
                if let parent = stack.last { fs[parent].bytes -= min(fs[parent].bytes, fs[i].bytes) }
                stack.append(i)
            }
        }
    }
}

/// Simulator runtimes no simulator uses and that are not the newest of their platform.
/// Removed with `xcrun simctl runtime delete`, never by moving files.
enum Simulators {
    static func findings(runner: CommandRunner) -> [FreshFinding] {
        guard let r = runner.run(["xcrun", "simctl", "runtime", "list", "-j"], 60), r.status == 0,
            let runtimes = try? JSONSerialization.jsonObject(with: Data(r.output.utf8)) as? [String: [String: Any]],
            let d = runner.run(["xcrun", "simctl", "list", "devices", "-j"], 60), d.status == 0,
            let devices = (try? JSONSerialization.jsonObject(with: Data(d.output.utf8)) as? [String: Any])?["devices"] as? [String: [Any]]
        else { return [] }
        let list = runtimes.values.filter { ($0["deletable"] as? Bool) == true }
        let zero = Providers.VersionKey(numbers: [], build: "")
        func key(_ r: [String: Any]) -> Providers.VersionKey { Providers.versionKey((r["version"] as? String) ?? "") ?? zero }
        var newest: [String: Providers.VersionKey] = [:]
        for r in list {
            let p = (r["platformIdentifier"] as? String) ?? ""
            if newest[p].map({ $0 < key(r) }) ?? true { newest[p] = key(r) }
        }
        var out: [FreshFinding] = []
        for r in list {
            guard let id = r["runtimeIdentifier"] as? String, let uuid = r["identifier"] as? String else { continue }
            if !(devices[id] ?? []).isEmpty || newest[(r["platformIdentifier"] as? String) ?? ""] == key(r) { continue }
            let name = ((r["runtimeBundlePath"] as? String).map { ($0 as NSString).lastPathComponent } ?? id)
            out.append(
                FreshFinding(
                    path: (r["path"] as? String) ?? id, bytes: (r["sizeBytes"] as? NSNumber)?.uint64Value ?? 0, kind: .toolchain,
                    owner: .none, confidence: .likely,
                    reason: "\(name): no simulator uses it and a newer one is installed (xcrun simctl runtime delete \(uuid))"))
        }
        return out
    }
}
