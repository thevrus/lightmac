// In-memory stand-ins for every contract, so the app and other streams can be built and
// tested before the real implementations land. They never touch the disk or the network.
import Foundation

public enum Fakes {
    static func item(_ name: String, _ path: String, _ gb: Double, _ tier: Tier, _ bucket: String, _ why: String) -> Item {
        var m = Measure()
        m.bytes = UInt64(gb * 1_073_741_824)
        return Item(
            path: path, rule: "fake." + name.lowercased().replacingOccurrences(of: " ", with: "-"), name: name,
            group: groups[bucket] ?? bucket,
            bucket: bucket, cost: tier == .junk ? .none : .redownload, tier: tier, reasons: [why], rebuild: nil, measure: m)
    }

    static let groups = ["caches": "Developer caches", "xcode": "Xcode", "junk": "App caches", "deps": "Toolchains", "ai": "AI models"]

    public static let report = Report(
        scannedAt: 1_796_800_000, seconds: 0.9,
        items: [
            item("pnpm store", "~/Library/pnpm/store", 15.2, .cold, "caches", "last changed 40 d ago"),
            item("Simulators", "~/Library/Developer/CoreSimulator/Devices", 14.5, .cold, "xcode", "runtimes no longer installed"),
            item("Gradle caches", "~/.gradle/caches", 12.8, .idle, "caches", "last changed 5 d ago"),
            item("npm cache", "~/.npm/_cacache", 5.9, .cold, "caches", "last changed 31 d ago"),
            item("App caches", "~/Library/Caches", 2.9, .junk, "junk", "nothing to rebuild"),
            item("Xcode DerivedData", "~/Library/Developer/Xcode/DerivedData", 2.0, .idle, "xcode", "last changed 4 d ago"),
            item("Rust toolchains", "~/.rustup/toolchains", 4.8, .warm, "deps", "last changed 1 d ago"),
            item("Bun cache", "~/.bun/install/cache", 25.9, .hot, "caches", "bun is running"),
            item("Ollama models", "~/.ollama/models", 46.2, .review, "ai", "needs your decision"),
        ])

    /// `report` plus 34 items across five kinds that all need the user's decision: the Optional list grouped by kind.
    public static let manyDecisions: Report = {
        var r = report
        let kinds: [(bucket: String, names: [String], gb: Double)] = [
            (
                "ai",
                [
                    "Ollama models", "LM Studio models", "Hugging Face cache", "Whisper models", "Stable Diffusion checkpoints",
                    "Llama weights", "Mistral weights",
                ], 9.4
            ),
            (
                "installers",
                [
                    "Figma installer", "Docker installer", "Zoom installer", "Xcode 15 archive", "Blender installer",
                    "OBS installer", "Unity Hub installer", "Steam installer",
                ], 0.9
            ),
            (
                "leftovers",
                [
                    "Sketch support files", "Adobe Creative Cloud files", "Spotify data", "Discord data", "Notion cache",
                    "Slack old data", "Teams data",
                ], 0.6
            ),
            ("vms", ["Ubuntu VM", "Windows 11 VM", "Parallels snapshot", "UTM Debian", "Docker disk image", "Android emulator"], 12.0),
            (
                "archives",
                [
                    "Old iOS backups", "Photos export 2021", "Screen recordings", "Downloads archive", "Old project zips",
                    "Video exports",
                ], 3.1
            ),
        ]
        for kind in kinds {
            for (n, name) in kind.names.enumerated() {
                let slug = name.lowercased().replacingOccurrences(of: " ", with: "-")
                r.items.append(
                    item(name, "~/Demo/\(kind.bucket)/\(slug)", kind.gb / Double(n + 1), .review, kind.bucket, "needs your decision"))
            }
        }
        return r
    }()
}

extension Fakes {
    /// The sample report as the scan before might have found it: its biggest item 6 GB smaller, or gone.
    public static var beforeGrowth: Report {
        var before = report
        guard let i = before.items.indices.max(by: { before.items[$0].bytes < before.items[$1].bytes }) else { return before }
        before.items[i].measure.bytes -= min(before.items[i].bytes, 6_000_000_000)
        return comparable(before)
    }

    /// `report` with what a real scan writes beside its items, so two fakes can be compared.
    static func comparable(_ report: Report, scope: String? = "fake") -> Report {
        var r = report
        r.scope = scope
        r.totals = Dictionary(r.items.map { ($0.rule, $0.bytes) }, uniquingKeysWith: +)
        return r
    }
}

public struct FakeScanService: ScanService {
    public var report: Report
    public init(report: Report = Fakes.report) { self.report = report }
    public func scan(progress: (@Sendable (ScanProgress) -> Void)?) async -> Report {
        progress?(ScanProgress(foldersRead: 1200, bytesFound: report.items.reduce(0) { $0 + $1.bytes }))
        // A scan just ran: it is dated now, not when the sample was written.
        var fresh = report
        fresh.scannedAt = Int64(Date().timeIntervalSince1970)
        if fresh.scope == nil { fresh = Fakes.comparable(fresh) }
        return fresh
    }
}

/// Plans like the real remover should (tier cap, hand picks) and pretends to move items.
public final class FakeRemover: Remover, @unchecked Sendable {
    private let lock = NSLock()
    private var records: [RemovalRecord] = []
    private let stays: [String: String]
    public let trashFolders: [String]
    public init(stays: [String: String] = [:], trashFolders: [String] = [Paths.home + "/.Trash"]) {
        self.stays = stays
        self.trashFolders = trashFolders
    }

    public func plan(_ items: [Item], maxTier: Tier, picked: Set<String>) -> RemovalPlan {
        var ok: [Item] = []
        var refused: [Refusal] = []
        for i in items {
            if let reason = stays[i.path] {
                refused.append(Refusal(path: i.path, reason: reason))
            } else if i.tier.goes(upTo: maxTier) || (picked.contains(i.path) && i.tier != .protected) {
                ok.append(i)
            } else {
                refused.append(Refusal(path: i.path, reason: "\(i.tier.rawValue): \(i.tier.meaning)"))
            }
        }
        // The real remover's last step, on paths: a folder holding a refused item stays, an inner item goes with its folder.
        let nested = PlanNesting.apply(
            kept: ok.map { (key: $0.path, item: $0) }, refused: refused.map { (key: $0.path, path: $0.path) }, tilde: Paths.tilde)
        return RemovalPlan(items: nested.going.map(\.item), refused: refused + nested.refused)
    }

    public func execute(_ plan: RemovalPlan) async throws -> RemovalRecord { try await execute(plan) { _ in } }

    public func execute(_ plan: RemovalPlan, progress: @escaping @Sendable (UInt64) -> Void) async throws -> RemovalRecord {
        var moved: [MovedItem] = []
        var bytes: UInt64 = 0
        for item in plan.items {
            moved.append(
                MovedItem(original: item.path, trashed: "~/.Trash/" + (item.path as NSString).lastPathComponent, bytes: item.bytes))
            bytes += item.bytes
            progress(bytes)
        }
        let r = RemovalRecord(id: UUID().uuidString, date: Date(), moved: moved, refused: plan.refused)
        lock.withLock { records.append(r) }
        return r
    }

    public func undo(_ recordID: String) async throws -> UndoResult {
        lock.withLock {
            guard let i = records.firstIndex(where: { $0.id == recordID }) else {
                return UndoResult(restored: [], failed: [Refusal(path: recordID, reason: "no such removal")])
            }
            records[i].undone = true
            return UndoResult(restored: records[i].moved.map(\.original), failed: [])
        }
    }

    public func history() -> [RemovalRecord] { lock.withLock { records } }
}

public struct FakeUninstaller: Uninstaller {
    private let apps: [InstalledApp]
    public init(apps: [InstalledApp] = [Self.slack]) { self.apps = apps }
    /// One that came from the App Store: the remover does not take it.
    public static let xcode = InstalledApp(
        bundleID: "com.apple.dt.Xcode", name: "Xcode", path: "/Applications/Xcode.app", version: "27.2", bytes: 12_400_000_000, cask: nil)
    public static let slack = InstalledApp(
        bundleID: "com.tinyspeck.slackmacgap", name: "Slack", path: "/Applications/Slack.app", version: "4.47.0",
        bytes: 512_000_000, cask: "slack")
    public func installedApps() async -> [InstalledApp] { apps }
    public func plan(for app: InstalledApp) async -> UninstallPlan {
        if app == Self.xcode {
            let names = [
                "Application Support/com.apple.dt.Xcode", "HTTPStorages/com.apple.dt.Xcode", "Preferences/com.apple.dt.Xcode.plist",
            ]
            return UninstallPlan(
                app: app,
                leftovers: names.map {
                    Leftover(
                        path: "~/Library/" + $0, bytes: 40_000_000, confidence: .certain, reason: "named after the app's bundle ID",
                        preselected: true)
                }, notes: ["Quit Xcode first."])
        }
        return UninstallPlan(
            app: app,
            leftovers: [
                Leftover(
                    path: "~/Library/Application Support/Slack", bytes: 890_000_000, confidence: .certain,
                    reason: "listed in the cask's zap stanza", preselected: true),
                Leftover(
                    path: "~/Library/Caches/com.tinyspeck.slackmacgap", bytes: 120_000_000, confidence: .certain,
                    reason: "named after the app's bundle ID", preselected: true),
                Leftover(
                    path: "~/Library/Application Support/Slack Helper", bytes: 2_000_000, confidence: .possible,
                    reason: "name contains the app's name", preselected: false),
            ], notes: ["Quit \(app.name) first."])
    }
    public func orphans() async -> [Leftover] { [] }
    /// Its leftovers are not on disk: nothing to check again before a move.
    public func recheck(_ plan: UninstallPlan, picked: Set<String>) async -> [Refusal] { [] }
}

public struct FakeInstaller: AppInstaller {
    public init() {}
    public var homebrewInstalled: Bool { true }
    public func catalog() async throws -> [CatalogApp] {
        [
            CatalogApp(
                token: "firefox", name: "Firefox", summary: "Web browser", homepage: "https://www.mozilla.org/firefox/",
                pricing: .openSource, installs30d: 40_000, installed: false),
            CatalogApp(
                token: "ghostty", name: "Ghostty", summary: "Terminal emulator", homepage: "https://ghostty.org/", pricing: .openSource,
                installs30d: 30_000, installed: true),
            CatalogApp(
                token: "visual-studio-code", name: "Visual Studio Code", summary: "Code editor",
                homepage: "https://code.visualstudio.com/", pricing: .free, installs30d: 90_000, installed: false),
        ]
    }
    public func groups() -> [AppGroup] {
        [
            AppGroup(id: "browsers", title: "Browsers", tokens: ["firefox"], pick: "firefox"),
            AppGroup(id: "terminals", title: "Terminals", tokens: ["ghostty"], pick: "ghostty"),
            AppGroup(id: "editors", title: "Code editors", tokens: ["visual-studio-code"], pick: "visual-studio-code"),
        ]
    }
    public func install(_ tokens: [String], events: @escaping @Sendable (InstallEvent) -> Void) async throws {
        for t in tokens {
            events(.started(token: t))
            events(.output(token: t, line: "==> Installing Cask \(t) (pretend)"))
            events(.finished(token: t, ok: true, message: nil))
        }
    }
}

extension Fakes {
    static func project(
        _ name: String, _ manager: PackageManager, _ lockfile: String, _ command: String, days: Int, gb: Double, aloneGB: Double,
        folders: [String] = ["node_modules"]
    ) -> DependencyProject {
        let root = "/Users/demo/Developer/" + name
        return DependencyProject(
            name: name, root: root, folders: folders.map { root + "/" + $0 }, manager: manager, lockfile: lockfile,
            restore: "cd \(root) && \(command)", lastActivity: 1_796_800_000 - Int64(days) * 86400, ageDays: days,
            sizeOnDisk: UInt64(gb * 1e9), freesAlone: UInt64(aloneGB * 1e9), files: UInt64(gb * 40_000),
            checked: [
                "no edit and no git activity in \(name) for \(days) days", "no process is running in the project",
                "git tracks nothing in it and \(lockfile) has no uncommitted changes",
            ])
    }

    /// A believable group: five unused projects that share most of their data, and a few folders left out.
    public static let dependencies = DependencyReport(
        scannedAt: 1_796_800_000, seconds: 0.4, unusedDays: 14, check: DependencyGroup.check(days: 14),
        projects: [
            project("shop", .pnpm, "pnpm-lock.yaml", "pnpm install --frozen-lockfile", days: 212, gb: 3.9, aloneGB: 0.3),
            project(
                "shop/apps/admin", .pnpm, "pnpm-lock.yaml", "pnpm install --frozen-lockfile", days: 212, gb: 2.8, aloneGB: 0.1),
            project("blog", .npm, "package-lock.json", "npm ci", days: 96, gb: 1.6, aloneGB: 1.6),
            project("ml-notes", .uv, "uv.lock", "uv sync --frozen", days: 41, gb: 2.2, aloneGB: 0.9, folders: [".venv"]),
            project("ios-client", .cocoapods, "Podfile.lock", "pod install", days: 330, gb: 0.7, aloneGB: 0.7, folders: ["Pods"]),
        ],
        skipped: [
            DependencySkip(path: "/Users/demo/Developer/api/node_modules", reason: "you worked in api 2 d ago"),
            DependencySkip(path: "/Users/demo/Developer/site/node_modules", reason: "you worked in site 6 d ago"),
            DependencySkip(path: "/Users/demo/Developer/web/node_modules", reason: "node is running in web (pid 4312)"),
            DependencySkip(
                path: "/Users/demo/Developer/old-experiment/node_modules", reason: "no lockfile next to it: nothing could bring it back"),
            DependencySkip(
                path: "/Users/demo/Developer/scratch/node_modules", reason: "no lockfile next to it: nothing could bring it back"),
        ],
        freed: 6_300_000_000, sizeOnDisk: 8_100_000_000, duBytes: 11_200_000_000, heldElsewhere: 1_800_000_000,
        caches: [DependencyCache(path: "/Users/demo/Library/pnpm/store", sharedBytes: 1_800_000_000, freesAlone: 400_000_000)],
        freedWithCaches: 8_100_000_000, cacheNote: nil, everything: nil, errors: 0)
}

extension Fakes {
    /// A Mac of someone who builds every day: little for Clean, a lot of caches used in the last days.
    /// `cleanGB`: what Clean finds besides, in old logs. `bunEntries`: how many packages of the Bun cache go one by one.
    public static func buildMac(nothingToClean: Bool, cleanGB: Double = 0.3, bunEntries: Int = 0) -> Report {
        func cache(
            _ name: String, _ path: String, _ gb: Double, _ cost: Cost, _ hours: Double, _ rebuild: String?, rule: String = "demo",
            tier: Tier = .warm, group: String = ""
        ) -> Item {
            var m = Measure()
            m.bytes = UInt64(gb * 1e9)
            m.newest = Int64(Date().timeIntervalSince1970 - hours * 3600)
            return Item(
                path: path, rule: rule, name: name, group: group, bucket: "caches", cost: cost, tier: tier, reasons: [], rebuild: rebuild,
                measure: m)
        }
        var items = [
            cache("pnpm store", "~/Library/pnpm/store", 3.8, .redownload, 26, "pnpm install"),
            cache("Gradle caches", "~/.gradle/caches", 2.7, .redownload, 30, "Refilled by the next ./gradlew build"),
            cache(
                "Gradle caches of one version", "~/.gradle/caches/8.11.1", 1.2, .rebuild, 50, "Recreated by the next build on that version"),
            cache(
                "Xcode module cache", "~/Library/Developer/Xcode/DerivedData/ModuleCache.noindex", 2.1, .rebuild, 49,
                "Rebuilt by the next Xcode build"),
            cache("Go build cache", "~/Library/Caches/go-build", 2, .rebuild, 18, "Refilled by the next go build or go test"),
            cache("CocoaPods cache", "~/Library/Caches/CocoaPods", 1.2, .redownload, 28, "pod install"),
            cache(
                "Playwright browsers", "~/Library/Caches/ms-playwright/chromium-1248", 0.4, .redownload, 33, "npx playwright install",
                rule: "browsers.playwright"),
            cache("Bun cache", "~/.bun/install/cache", 5.9, .redownload, 0.2, "bun install", tier: .hot),
            // Yours to decide, never offered.
            cache("Llama 3 8B", "~/.ollama/models/blobs/llama3", 4.7, .redownload, 700, nil, tier: .review, group: "AI models"),
            cache("Qwen 2.5 7B", "~/.ollama/models/blobs/qwen2.5", 4.4, .redownload, 900, nil, tier: .review, group: "AI models"),
            cache("old-app build", "~/Developer/old-app/build", 1.9, .rebuild, 2000, nil, tier: .review, group: "Build folders"),
            cache("iOS backups", "~/Library/Application Support/MobileSync/Backup", 23, .data, 4000, nil, tier: .protected),
            // Thrown away already: the app leaves these out and only says how much the Trash holds.
            cache("Old video.mov", "~/.Trash/Old video.mov", 6.1, .data, 300, nil, tier: .review, group: "Trash"),
            cache("Installer.dmg", "~/.Trash/Installer.dmg", 1.2, .data, 300, nil, tier: .review, group: "Trash"),
        ]
        for n in 0..<bunEntries {
            items.append(
                cache(
                    "Bun install cache, entry", "~/.bun/install/cache/package-\(n)@1.0.0", 0.04, .redownload, 20, "bun install",
                    rule: "bun.cache"))
        }
        if !nothingToClean {
            items.append(cache("App logs", "~/Library/Logs/Old", cleanGB, .none, 900, nil, tier: .junk))
        }
        return Report(scannedAt: Int64(Date().timeIntervalSince1970), seconds: 0.9, items: items)
    }
}

/// Reports that it has read a lot, then never ends: for a picture of the scan on screen.
public struct EndlessScanService: ScanService {
    public init() {}
    public func scan(progress: (@Sendable (ScanProgress) -> Void)?) async -> Report {
        progress?(ScanProgress(stage: .measuring, foldersRead: 182_400, bytesFound: 36_600_000_000))
        try? await Task.sleep(for: .seconds(3600))
        return Report(scannedAt: 0, seconds: 0, items: [])
    }
}
