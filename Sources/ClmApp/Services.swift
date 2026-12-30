import AppKit
import BrewKit
import CleanExec
import CleanKit
import Darwin
import Foundation
import Uninstall

/// Every engine the app talks to, injected once at launch. The app sees the contracts in
/// `CleanKit/Contracts.swift` plus a few closures for what the contracts do not cover (the unfiltered
/// clean plan, the saved report, the Trash). Real or fake is the one line in `ClmApp.services`.
struct Services: Sendable {
    var scanner: any ScanService
    var remover: any Remover
    /// Plans and moves an uninstall, and puts back any removal. Same journal and Trash as `remover`; its guard
    /// also allows a cask's own folder in a Homebrew `Caskroom`, which an uninstall record can hold. Cleaning
    /// never goes through it, so what Clean may take is unchanged.
    var uninstallRemover: UninstallRemover
    var uninstaller: any Uninstaller
    var installer: any AppInstaller
    /// Whether Homebrew is usable. Store and Updates show the install guide when it is not.
    var homebrew: any HomebrewSetup
    /// Opens a page, copies text, opens Terminal: the only things the install guide does.
    var handOff: any HandOff
    var updates: UpdateControl
    var fresh: (any FreshFinder)?
    /// Unused project dependencies: which projects qualify and what removing them together frees. Read-only.
    var dependencies: @Sendable () async -> DependencyReport
    /// Build folders in projects, for the Developer page. Read-only.
    var buildFolders: BuildFolderControl
    var scanForClean: @Sendable (_ progress: @escaping @Sendable (ScanProgress) -> Void) async -> CleanScan
    /// Scans every item the rules find again, however small, and plans a clean from all of them. Never plan a clean from a size-filtered report: a small item that
    /// must stay would no longer keep the folder around it.
    var planClean: @Sendable (_ maxTier: Tier) async -> RemovalPlan
    /// Which dependency folders Clean may take: an old project's only (OldProjects). Applied to every plan Clean makes.
    var oldProjects: OldProjects
    var lastReport: @Sendable () -> Report?
    /// The menu bar helper's rescan: low priority, read-only, saves the index like any scan.
    /// Incremental unless the engine has no index it can trust. `full` says what ran.
    var backgroundScan: @Sendable () async -> Report?
    var trash: TrashControl
    /// Anonymous usage counts (`Analytics.swift`). Off everywhere but a release build with a token.
    var analytics: Analytics = .off
    /// A soft sound when a headline action finishes (`SuccessSound.swift`). Silent on the fakes.
    var sounds: SuccessSounds = .silent
    /// True while at least one item of the removal is still where the journal says it is in the Trash,
    /// so Undo has something to put back. False once the Trash was emptied.
    var stillInTrash: @Sendable (RemovalRecord) -> Bool
    /// The first run's test file: makes it and says where. The fakes only name one; nothing touches the disk.
    var testFile: @Sendable () throws -> String = { "~/" + WelcomeModel.testName }
    /// False when macOS hides protected folders from us (no Full Disk Access).
    var diskAccess: @Sendable () -> ProblemReport.DiskAccess
    /// False only when access is surely off.
    var hasFullDiskAccess: @Sendable () -> Bool {
        let read = diskAccess
        return { read() != .denied }
    }
    /// My Mac: battery, disk, memory, what this Mac is. Read-only.
    var health: any MacHealth
    /// "Never show me this". Scans read it themselves; the app only edits it.
    var ignore: any IgnoreStore
    /// The cleaning rules, to tell what an ignored one covers. The fakes have none.
    var catalog: Catalog?
    var collections: @Sendable () -> Collections?
    /// What each app of Homebrew's list is for, or nil when the file cannot be read.
    var categories: @Sendable () -> Categories?
    var asker: @Sendable (AskContext) -> any Asker
    var askRules: [RuleNote]
    /// Live facts for Ask (processes, battery, apps, memory). `known` is the app list the Installed
    /// screen already read, if any, so asking about apps does not measure them again.
    var macFacts: @Sendable (_ known: [InstalledApp]?) -> any MacFactsProvider
    var newMacFacts: @Sendable () -> NewMacFacts
    /// Status > What is System Data?: reads the volume, then measures the listed roots and hands on each
    /// group as it is done. `scanItems` are the last scan's items, for the "not explained" remainder. Read-only.
    var space: SpaceMeasure
    /// Apps > Starts with your Mac: launch agents, daemons and login items outside Apple's own. Read-only.
    var startup: @Sendable () async -> StartupReport
    /// Startup's Stop Starting and Let It Start: `launchctl disable` / `enable` for the user's own agents.
    var startupSwitch: LaunchAgentSwitch
    /// Uninstall takes the app's privacy permissions away right before the app moves (`tccutil reset All`).
    var privacy: PrivacyGrants
    /// Status > Homebrew services: the list, and Stop, Start or Restart of one user-level service.
    var brewServices: BrewServiceControl
    /// Left behind by deleted apps: what may be offered and what stays, by app. Read-only.
    var orphans: @Sendable () async -> OrphanReport
    /// Duplicate files in Downloads, Desktop, Documents and the folders the user added. `stop` ends it early. Read-only.
    var duplicates: @Sendable (_ added: [String], _ stop: @escaping @Sendable () -> Bool) async -> DuplicateReport
    /// Right before a move: why a listed copy may no longer go, or nil. Reads both files in full. Read-only.
    var duplicateRecheck: @Sendable (DuplicateFile, _ keep: String) -> String?
    /// Live readings for Status and the menu bar panel. Blocks for a few milliseconds. Read-only.
    var metrics: @Sendable () -> LiveMetrics
    /// What each app uses, for Activity. Read only while that screen is open.
    var activity: ActivityControl
    /// The same readers, once, for Ask's questions about what apps use. Read only when such a question is asked.
    var askActivity: ActivityReader
    /// Asks an app to quit the normal way. Never forced, never a part of macOS.
    var quitter: AppQuitter
    /// Analyze: the items of one folder, handed on as they are measured. False when it cannot be opened. Read-only.
    var folderMap: @Sendable (_ folder: String, _ batch: @escaping @Sendable ([FolderEntry]) -> Void) async -> Bool
    /// Folders > Biggest files: the person's own big files in the home folder. `stop` ends it early. Read-only.
    var biggestFiles: @Sendable (_ stop: @escaping @Sendable () -> Bool) async -> BiggestFilesReport
    /// Optimize: what Run Maintenance reads, and the fixed repairs. The fakes read no folder and run nothing.
    var maintenance: Maintenance
    /// Developer > Docker: Docker's own prune behind a question. `.none` runs nothing and shows no row.
    var docker: DockerCleanup
    /// Updates > Remove Old Versions: `brew cleanup --prune=30` behind its preview.
    var brewCleanup: HomebrewCleanup
    /// Apps > Tools: Homebrew's formulae, and `brew uninstall` / `brew install` of named ones.
    var brewTools: HomebrewTools
    var system: AppSystem
    /// Why the cleaning rules cannot be trusted, for the user. Set: no scan runs. Nil when all of them loaded.
    var rulesProblem: String?
    var aiTools: AIToolsControl
    /// Settings > Developers: the links to `clm` and to the agent skill.
    var agentTools: AgentTools

    /// The ignore list as it is now, with what its rules cover at and inside `picked`. Blocks: call it off the main actor.
    func ignored(at picked: [String]) -> IgnoreList {
        let list = ignore.list()
        return resolved(list, at: picked)
    }

    /// The same for a list already read. It looks at the disk when a rule is ignored.
    func resolved(_ list: IgnoreList, at picked: [String]) -> IgnoreList { catalog?.resolve(list, at: picked) ?? list }
}

typealias SpaceMeasure =
    @Sendable (_ scanItems: [(path: String, bytes: UInt64)], _ progress: @escaping @Sendable (SpaceProgress) -> Void) async ->
    SpaceReport

/// A scan's report to show, and the plan from every item it found. Planning replaces the remover's
/// approvals, so it is a separate step the caller runs behind the removal gate.
struct CleanScan: Sendable {
    var report: Report
    var all: Report
    var plan: @Sendable (_ maxTier: Tier) async -> RemovalPlan
}

/// The Trash, as far as the app may touch it: how much of it came from clmfm, and emptying it
/// only behind the user's setting and a confirmation (`TrashRemover.emptyTrash`).
struct TrashControl: Sendable {
    var usage: @Sendable () -> TrashShare
    /// Returns why the Trash was not emptied, or nil when it was. `confirmed` is the user's answer to the
    /// dialog and goes to the executor as it is: nothing here ever answers for them.
    var empty: @Sendable (_ policy: TrashPolicy, _ confirmed: Bool) throws -> String?
    /// How many of LightMac's moves from the last `TrashPolicy.recentDays` days are still in the Trash, leaving out the
    /// removal with this ID. Emptying ends Undo for them.
    var recent: @Sendable (_ except: String?) -> Int = { _ in 0 }
    /// This user's Trash folders. What is inside them is no answer's item.
    var folders: [String] = [Paths.home + "/.Trash"]
    /// Deletes what Clean moved a week ago (`TrashRemover.expireMoved`), in its two steps. Nil deletes nothing: fakes
    /// and tests.
    var expiry: Expiry?

    struct Expiry: Sendable {
        /// Checks and renames; belongs behind the removal gate. Only the removals named may start to go.
        var setAside: @Sendable (_ ids: Set<String>) throws -> ExpiryBatch
        var delete: @Sendable (ExpiryBatch) throws -> ExpiredMoves
    }
}

/// What the app does to this Mac outside the engines. The fakes do none of it, so a screenshot run or a test never
/// opens an app, changes the desktop, notifies or watches the Trash.
struct AppSystem: Sendable {
    /// How long Ask waits between words of an answer. Zero for the fakes, so tests do not wait.
    var pace: Duration
    /// When each app was last used and which are open: the missing apps' dates, the open ones of `all`. Nil: not read.
    var lastUse: (@Sendable (_ missing: [InstalledApp], _ all: [InstalledApp]) -> ([String: AppDates], Set<String>))?
    /// How often macOS recorded the app being opened. Nil: no record.
    var timesOpened: @Sendable (InstalledApp) -> Int?
    /// What the app says it is for (`LSApplicationCategoryType`), without Apple's prefix.
    var appType: @Sendable (InstalledApp) -> String?
    /// Where the app a cask installed is. Nil: it has none, or it is gone.
    var appPath: @Sendable @MainActor (_ token: String) -> String?
    var open: @Sendable @MainActor (URL) -> Void
    /// Finder's desktop icons, for Hide Desktop Icons.
    var desktop: @Sendable @MainActor () -> DesktopIcons
    /// Eject All Disks and Internet Speed, on the Tools page.
    var mac: @Sendable @MainActor () -> MacTools
    var settingsSuite: String?
    /// Runs the app's own background work on this Mac: the helper loop, the Trash watcher, Activity's watching,
    /// the launch scan and system notifications. False also lets the screenshot hook (`Demo`) press buttons.
    var backgroundWork: Bool

    static let live = AppSystem(
        pace: .milliseconds(24),
        lastUse: { missing, all in (AppLastUse.read(apps: missing), AppLastUse.runningPaths(in: all)) },
        timesOpened: { LiveMacFacts.spotlightTimesOpened($0.path) },
        appType: { app in
            let info = NSDictionary(contentsOfFile: app.path + "/Contents/Info.plist")
            return (info?["LSApplicationCategoryType"] as? String)?.replacingOccurrences(of: "public.app-category.", with: "")
        },
        appPath: { AppIcons.app(token: $0) },
        open: { NSWorkspace.shared.open($0) },
        desktop: { .live },
        mac: { .live },
        settingsSuite: nil,
        backgroundWork: true)

    static let fake = AppSystem(
        pace: .zero,
        lastUse: nil,
        timesOpened: { _ in nil },
        appType: { _ in nil },
        appPath: { "/Applications/\(StoreModel.name(from: $0)).app" },
        open: { _ in },
        desktop: { .inMemory() },
        mac: { .inMemory() },
        settingsSuite: "clmfm-demo",
        backgroundWork: false)
}

// MARK: - Real engines

extension Services {
    /// The two removers of the app. `clean` is the one every cleaning screen uses, as it is handed in
    /// (`TrashRemover(scope: .clean)` on this Mac): its guard is not touched here. The uninstall remover has a guard of its
    /// own that also reaches a Homebrew `Caskroom`, and takes from one only the folder of the cask being
    /// uninstalled. With `CLM_HOME` set (`sandboxed`) the clean remover's own rule stands for both: that home
    /// and its Trash folder, nothing outside.
    static func removers(clean: TrashRemover, sandboxed: Bool, home: String, env: UninstallEnvironment, mover: any TrashMover) -> (
        clean: TrashRemover, uninstall: UninstallRemover
    ) {
        let wide = sandboxed ? clean : TrashRemover(scope: .uninstall(roots: env.removalRoots), sandboxed: false, home: home, mover: mover)
        return (clean, UninstallRemover(inner: wide, caskrooms: env.caskrooms))
    }

    /// What each app of Homebrew's list is for, or nil when the file cannot be read. The fakes read the same file.
    static let categoriesFile: @Sendable () -> Categories? = { Categories.defaultURL().flatMap { try? Categories.load($0) } }

    /// The engines that work on this Mac. With `CLM_HOME` set, the remover keeps to that home and its own Trash folder.
    static func live() -> Services {
        let rules = Resources.rules()
        let catalog = Catalog.load(from: rules)
        let rulesProblem = Resources.rulesProblem(catalog)
        let scanner = IndexedScanService(catalog: catalog)
        let uninstaller = LeftoverUninstaller()
        let sampler = LiveMetricsSampler()
        let sandboxed = TrashRemover.sandboxed
        let (remover, uninstallRemover) = removers(
            clean: TrashRemover(scope: .clean), sandboxed: sandboxed, home: Paths.home, env: uninstaller.env, mover: FinderTrash())
        let fresh = Resources.baseline().flatMap { try? Baseline.load($0) }.map {
            OwnerMapFinder(config: FreshConfig(baseline: $0, catalog: catalog), uninstaller: uninstaller)
        }
        return Services(
            scanner: scanner,
            remover: remover,
            uninstallRemover: uninstallRemover,
            uninstaller: uninstaller,
            installer: HomebrewInstaller.live(),
            homebrew: HomebrewSetups.live(opener: ApplesInstaller()),
            handOff: SystemHandOff(),
            updates: .live(),
            fresh: fresh,
            dependencies: { await Background.run { DependencyGroup().report() } },
            // Without all the rules there is no telling what a folder is.
            buildFolders: rulesProblem == nil ? .live(BuildFolderGroup(catalog: catalog)) : .none,
            scanForClean: { progress in
                let scan = await scanner.scanAll(progress: progress)
                return CleanScan(report: scan.report, all: scan.all) { maxTier in
                    await Background.run { remover.plan(scan.all.items, maxTier: maxTier, picked: []) }
                }
            },
            planClean: { maxTier in
                let all = await scanner.scanAll(progress: nil).all.items
                return await Background.run { remover.plan(all, maxTier: maxTier, picked: []) }
            },
            oldProjects: OldProjects(),
            lastReport: { scanner.lastReport() },
            backgroundScan: {
                guard rulesProblem == nil else { return nil }
                var options = ScanOptions()
                options.now = Int64(Date().timeIntervalSince1970)
                // The index is replayed or left alone, at low priority: a full walk is the window's job.
                options.index.maxAge = .max
                options.index.allowFullWalk = false
                options.index.priority = .utility
                let run = Scanner(catalog: catalog, options: options)
                return await withCheckedContinuation { c in
                    // Not .background: macOS may stall that for minutes, and the window's Scan waits for this.
                    DispatchQueue.global(qos: .utility).async {
                        let r = run.runAll(progress: nil)
                        c.resume(returning: r.stats.needsFullWalk ? nil : r.report)
                    }
                }
            },
            trash: TrashControl(
                usage: {
                    let u = remover.trashUsage(); return TrashShare(fromClmfm: u.fromClmfm, total: u.total)
                },
                empty: { try remover.emptyTrash($0, confirmed: $1) },
                recent: { remover.recentInTrash(except: $0) },
                folders: sandboxed ? [Paths.home + "/.Trash"] : FinderTrash().trashFolders,
                expiry: .init(setAside: { try remover.setAsideExpired(of: $0) }, delete: { try remover.deleteAside($0) })),
            analytics: .live(),
            sounds: .live(),
            stillInTrash: { record in
                record.moved.contains { m in
                    var st = stat()
                    return lstat(m.trashed, &st) == 0
                }
            },
            testFile: { try WelcomeModel.makeTestFile() },
            diskAccess: { ProblemReport.diskAccess(home: Paths.home) },
            health: SystemMacHealth(),
            ignore: FileIgnoreStore(),
            catalog: catalog,
            collections: { Collections.defaultURL().flatMap { try? Collections.load($0) } },
            categories: Self.categoriesFile,
            asker: { AskEngine.asker($0) },
            askRules: catalog.rules.map(RuleNote.init),
            macFacts: { known in
                LiveMacFacts(installedApps: {
                    if let known, !known.isEmpty { return known }
                    return await uninstaller.installedApps()
                })
            },
            newMacFacts: { NewMacFacts.read() },
            space: { items, progress in await SystemDataBreakdown().run(scanItems: items, progress: progress) },
            // A few folder listings and small plist reads, off the main thread.
            startup: { await Task.detached(priority: .userInitiated) { StartupFinder.live.find() }.value },
            startupSwitch: .live,
            privacy: .live(uninstaller.env),
            brewServices: .live(),
            // Folder listings, sizes and a few `pkgutil` reads, off the main thread.
            orphans: { await Task.detached(priority: .userInitiated) { await uninstaller.orphanReport() }.value },
            // Reads and hashes files on the walker's threads, never the main one.
            duplicates: { added, stop in
                await Task.detached(priority: .userInitiated) { DuplicateFinder(added: added).find(stop: stop) }.value
            },
            duplicateRecheck: { DuplicateFinder.recheck($0, keep: $1) },
            metrics: { sampler.sample() },
            activity: .live(),
            // Ask's own samplers, as `clm` has: a question never shifts the menu bar's or Activity's CPU or network window.
            askActivity: .live(),
            quitter: .live,
            folderMap: { folder, batch in
                guard let entries = FolderMap.list(folder) else { return false }
                await FolderMap.measure(entries, batch: batch)
                return true
            },
            biggestFiles: { stop in
                await Task.detached(priority: .userInitiated) { BiggestFilesFinder().find(stop: stop) }.value
            },
            maintenance: .live,
            docker: sandboxed ? .none : DockerCleanup(runner: .live),
            brewCleanup: sandboxed ? HomebrewCleanup(brew: nil) : .live(),
            brewTools: sandboxed ? HomebrewTools(brew: nil, prefix: "") : .live(),
            system: .live,
            rulesProblem: rulesProblem,
            aiTools: .live(home: Paths.home),
            agentTools: .live(home: Paths.home, sandboxed: sandboxed))
    }
}

/// Where the rule files and the macOS baseline live: beside the binary, or in the source tree for `swift run`.
enum Resources {
    static let packs = RuleResources.packs

    static func rules() -> URL { RuleResources.folder() }

    /// Why the rules cannot be trusted, in words for the user, or nil when all of them loaded. A scan with
    /// missing rules finds less and looks clean, so the app does not scan at all.
    /// `CLM_RULES` may point at a single pack, so then no pack has to be there.
    static func rulesProblem(_ catalog: Catalog, packs: [String] = RuleResources.required) -> String? {
        RuleResources.problem(catalog, packs: packs).map {
            "LightMac did not scan, because its cleaning rules are missing or damaged. Download LightMac again. (\($0))"
        }
    }

    static func baseline() -> URL? { Baseline.locate() }
}

/// Runs blocking engine work off the main actor.
enum Background {
    static func run<T: Sendable>(qos: DispatchQoS.QoSClass = .userInitiated, _ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { c in
            DispatchQueue.global(qos: qos).async { c.resume(returning: work()) }
        }
    }
}

/// macOS gives no API to ask whether we have Full Disk Access. Reading a folder it always protects tells:
/// `EPERM` means no. When none of them exist we cannot tell, and assume yes rather than nag.
enum FullDiskAccess {
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!
}

extension Leftover {
    /// True when part of it could not be read, so `bytes` is only a lower bound.
    var sizeUnknown: Bool { !sizeKnown }
}

// MARK: - Fakes

extension Services {
    /// In-memory engines from `CleanKit/Fakes.swift`. Nothing touches the disk or the network.
    static var fakes: Services { fakes() }

    static func fakes(
        scanner: any ScanService = FakeScanService(), remover: any Remover = FakeRemover(),
        uninstaller: any Uninstaller = FakeUninstaller(), fresh: (any FreshFinder)? = FakeFreshFinder(),
        dependencies: (@Sendable () async -> DependencyReport)? = nil,
        planClean: (@Sendable (Tier) async -> RemovalPlan)? = nil, lastReport: Report? = nil,
        trash: TrashControl? = nil, sounds: SuccessSounds = .silent,
        stillInTrash: (@Sendable (RemovalRecord) -> Bool)? = nil, fullDiskAccess: Bool = true,
        backgroundScan: (@Sendable () async -> Report?)? = nil,
        installer: any AppInstaller = FakeInstaller(), homebrew: any HomebrewSetup = FakeHomebrewSetup(),
        handOff: any HandOff = RecordingHandOff(),
        updates: UpdateControl = .fake(), health: any MacHealth = FakeMacHealth(),
        ignore: any IgnoreStore = MemoryIgnoreStore(), collections: Collections? = nil,
        asker: (@Sendable (AskContext) -> any Asker)? = nil, macFacts: (any MacFactsProvider)? = nil,
        newMac: NewMacFacts = NewMacFacts(setupDate: nil, appCount: 0),
        space: SpaceMeasure? = nil,
        startup: StartupReport? = nil,
        startupSwitch: LaunchAgentSwitch = FakeStartup.launchctl,
        privacy: PrivacyGrants = .none,
        brewServices: BrewServiceControl = .fake(),
        brewTools: HomebrewTools = FakeBrewTools.control(),
        orphans: (@Sendable () async -> OrphanReport)? = nil,
        rulesProblem: String? = nil,
        aiTools: AIToolsControl = .demo,
        asLive: Bool = false
    ) -> Services {
        Services(
            scanner: scanner,
            remover: remover,
            uninstallRemover: UninstallRemover(inner: remover, caskrooms: []),
            uninstaller: uninstaller,
            installer: installer,
            homebrew: homebrew,
            handOff: handOff,
            updates: updates,
            fresh: fresh,
            dependencies: dependencies ?? { Fakes.dependencies },
            buildFolders: .none,
            scanForClean: { [scanner, remover] progress in
                let report = await scanner.scan(progress: progress)
                return CleanScan(report: report, all: report) { maxTier in
                    if let planClean { return await planClean(maxTier) }
                    return remover.plan(report.items, maxTier: maxTier, picked: [])
                }
            },
            planClean: planClean ?? { [scanner, remover] maxTier in
                remover.plan(await scanner.scan(progress: nil).items, maxTier: maxTier, picked: [])
            },
            // No fake of its own: the real filter, as before. Tests that need another set `oldProjects`.
            oldProjects: OldProjects(),
            lastReport: { lastReport },
            backgroundScan: backgroundScan ?? { [scanner] in await scanner.scan(progress: nil) },
            trash: trash
                ?? TrashControl(usage: { TrashShare(fromClmfm: 0, total: 0) }, empty: { _, confirmed in confirmed ? nil : "not confirmed" }),
            sounds: sounds,
            stillInTrash: stillInTrash ?? { _ in true },
            diskAccess: { fullDiskAccess ? .granted : .denied },
            health: health,
            ignore: ignore,
            collections: { collections },
            categories: Self.categoriesFile,
            asker: asker ?? { RuleAsker(context: $0) },
            askRules: [],
            macFacts: { _ in macFacts ?? FakeMacFacts() },
            newMacFacts: { newMac },
            space: space ?? { _, progress in
                let r = FakeSpace.report
                progress(.volume(r.volume))
                for g in r.groups { progress(.group(g)) }
                return r
            },
            startup: { startup ?? FakeStartup.report },
            startupSwitch: startupSwitch,
            privacy: privacy,
            brewServices: brewServices,
            orphans: orphans ?? { OrphanReport() },
            duplicates: { _, _ in FakeDuplicates.report },
            duplicateRecheck: { _, _ in nil },
            metrics: { FakeMetrics.sample() },
            activity: .fake(),
            askActivity: ActivityReader(read: {
                ActivityReading(sample: FakeActivity.sample(now: Date(), n: 1), metrics: FakeMetrics.sample())
            }),
            quitter: .fake(),
            folderMap: FakeFolders.map,
            biggestFiles: { _ in FakeFolders.biggest },
            maintenance: .fake,
            docker: .none,
            brewCleanup: HomebrewCleanup(brew: nil),
            brewTools: brewTools,
            system: asLive ? .live : .fake,
            rulesProblem: rulesProblem,
            aiTools: aiTools,
            agentTools: .fake(DemoSettings.current.agents))
    }
}

/// When this Mac was set up and how many apps it has. Read from two folders, nothing else.
struct NewMacFacts: Sendable, Equatable {
    var setupDate: Date?
    var appCount: Int

    static func read() -> NewMacFacts {
        let done = try? URL(fileURLWithPath: "/var/db/.AppleSetupDone").resourceValues(forKeys: [.creationDateKey])
        let apps = (try? FileManager.default.contentsOfDirectory(atPath: "/Applications"))?.filter { $0.hasSuffix(".app") }.count ?? 0
        return NewMacFacts(setupDate: done?.creationDate, appCount: apps)
    }
}

extension Services {
    static var demo: Services {
        let collections = Collections.defaultURL().flatMap { try? Collections.load($0) }
        let settings = DemoSettings.current, step = settings.step
        // `CLM_DEMO=firstrun` pretends this Mac was set up yesterday.
        let isNew = step == .firstrun
        let facts = NewMacFacts(setupDate: isNew ? Date().addingTimeInterval(-86_400) : nil, appCount: 2)
        // `CLM_BREW=missing` (or `CLM_DEMO=nobrew`) pretends Homebrew is not here; `CLM_BREW=fails` that nothing installs.
        let brew = settings.brew
        let left = demoLeftovers
        let remover = FakeRemover(stays: [
            FakeUninstaller.xcode.path: Refusal.notYours,
            // macOS's own words for a protected folder, as the real remover passes them on.
            left.items[1].path: "could not move to the Trash: Error Domain=NSCocoaErrorDomain Code=513 \"no permission\"",
        ])
        var demo = fakes(
            scanner: step == .scanning
                ? EndlessScanService()
                : FakeScanService(
                    report: step?.isDeep == true
                        ? Fakes.buildMac(
                            nothingToClean: step == .deeponly, cleanGB: step == .deepsecond ? 1.6 : 0.3,
                            bunEntries: step == .recentGroup ? 107 : 0)
                        : step == .reviewMany || step == .reviewDeck ? Fakes.manyDecisions : Fakes.report),
            remover: remover,
            uninstaller: FakeUninstaller(apps: [FakeUninstaller.slack, FakeUninstaller.xcode] + demoApps),
            dependencies: { .demo },
            lastReport: step == .grew ? Fakes.beforeGrowth : nil,
            // What `Fakes.buildMac` puts in the Trash.
            trash: TrashControl(usage: { TrashShare(fromClmfm: 0, total: 7_300_000_000) }, empty: { _, _ in nil }),
            fullDiskAccess: !settings.noFullDiskAccess,
            installer: DemoInstaller(collections: collections, fails: brew == "fails"),
            homebrew: FakeHomebrewSetup(brew == "missing" || step == .nobrew ? .notInstalled : .ready),
            updates: .fake(Self.demoUpdates, open: [FakeUninstaller.slack.path]), collections: collections, newMac: facts)
        demo.buildFolders = .demo(slow: step == .depsChecking)
        if step == .leftovers || step == .leftoversMoved {
            demo.orphans = {
                var now = left
                let gone = Set(remover.history().filter { !$0.undone }.flatMap(\.moved).map(\.original))
                for i in now.groups.indices { now.groups[i].items.removeAll { gone.contains($0.path) } }
                return now
            }
        }
        if step == .askSlow {
            // Some use to talk about: one app open, one barely used.
            let now = Date(), days: [String: Double] = ["Slack": 1, "Firefox": 210, "Keynote": 400, "Raycast": 0, "My Tool": 140]
            demo.system.lastUse = { missing, _ in
                let read = missing.compactMap { app in
                    days[app.name].map {
                        (app.id, AppDates(lastUse: AppLastUse(date: now.addingTimeInterval(-$0 * 86_400), source: .spotlight)))
                    }
                }
                return (Dictionary(read, uniquingKeysWith: { a, _ in a }), ["/Applications/Raycast.app"])
            }
            demo.system.timesOpened = { ["Slack": 734, "Raycast": 32, "Firefox": 12, "Keynote": 3][$0.name] }
        }
        return demo
    }

    private static var demoLeftovers: OrphanReport {
        func group(_ id: String, _ name: String, _ items: [(String, UInt64, Bool)]) -> OrphanGroup {
            OrphanGroup(
                identifier: id, name: name,
                items: items.map {
                    Leftover(
                        path: Paths.home + "/Library/" + $0.0 + "/" + id, bytes: $0.1, confidence: $0.2 ? .likely : .possible,
                        reason: $0.2 ? "only this app makes it" : "its name is the only proof, so not selected", preselected: $0.2)
                }, kept: [])
        }
        return OrphanReport(groups: [
            group("md.obsidian", "Obsidian", [("Caches", 18_400_000, true), ("Containers", 2_100_000, true)]),
            group("com.figma.Desktop", "Figma", [("Caches", 3_200_000, true), ("Application Support", 41_000_000, false)]),
        ])
    }

    static let demoApps = [
        InstalledApp(
            bundleID: "org.mozilla.firefox", name: "Firefox", path: "/Applications/Firefox.app", version: "137.0", bytes: 412_000_000,
            cask: "firefox"),
        InstalledApp(
            bundleID: "com.raycast.macos", name: "Raycast", path: "/Applications/Raycast.app", version: "1.95.0", bytes: 268_000_000,
            cask: "raycast"),
        InstalledApp(
            bundleID: "com.apple.iWork.Keynote", name: "Keynote", path: "/Applications/Keynote.app", version: "14.4",
            bytes: 731_000_000, cask: nil),
        InstalledApp(
            bundleID: "demo.mytool", name: "My Tool", path: "/Applications/My Tool.app", version: "2.1", bytes: 18_400_000, cask: nil),
    ]
}

extension Services {
    /// `CLM_UPDATES=none`: no app that updates itself, so the page has no folded line.
    static var demoUpdates: AppUpdateReport {
        var report = AppUpdateReport.sample
        if DemoSettings.current.noSelfUpdates { report.updates.removeAll { $0.how != .brew } }
        return report
    }
}

/// Whether to open on Apps > Install with "Pick Your Apps": only on a Mac set up within the last few days that
/// has few apps, and only until the user chose once (installed or skipped).
enum FirstRun {
    static let maxDays = 7.0
    static let maxApps = 5

    static func offersStore(_ facts: NewMacFacts, now: Date = Date(), decided: Bool) -> Bool {
        guard !decided, let setup = facts.setupDate else { return false }
        let age = now.timeIntervalSince(setup)
        return age >= 0 && age <= maxDays * 86_400 && facts.appCount <= maxApps
    }
}

/// A believable fresh-Mac result: sure findings, a guess and an AI model. Never touches the disk.
struct FakeFreshFinder: FreshFinder {
    func findings() async -> [FreshFinding] {
        [
            FreshFinding(
                path: "~/Library/Application Support/Spotify", bytes: 1_400_000_000, kind: .appLeftover, owner: .none,
                confidence: .certain, reason: "Spotify is no longer installed"),
            FreshFinding(
                path: "~/Library/LaunchAgents/com.google.keystone.agent.plist", bytes: 4_000, kind: .launchItem, owner: .none,
                confidence: .certain, reason: "starts a deleted app in the background"),
            FreshFinding(
                path: "~/.rustup/toolchains/1.70.0-aarch64-apple-darwin", bytes: 1_100_000_000, kind: .toolchain, owner: .none,
                confidence: .likely, reason: "an older version no project uses"),
            FreshFinding(
                path: "~/.oldtool", bytes: 3_000_000, kind: .dotfile, owner: .none, confidence: .possible,
                reason: "no installed tool by that name"),
            FreshFinding(
                path: "~/.ollama/models", bytes: 46_200_000_000, kind: .aiModel, owner: .none, confidence: .certain,
                reason: "downloaded models; yours to decide"),
        ]
    }

    func score(_ findings: [FreshFinding]) -> FreshScore {
        let sure = findings.filter { $0.owner == .none && $0.kind != .aiModel && $0.confidence != .possible }
        return FreshScore(bytes: sure.reduce(0) { $0 + $1.bytes }, items: sure.count)
    }
}

/// How much of the Trash clmfm put there, beside the Trash's total (nil when macOS will not let us read it).
struct TrashShare: Sendable, Equatable {
    var fromClmfm: UInt64
    var total: UInt64?
    /// The user's own items: the total without what clmfm moved there.
    var userBytes: UInt64? { total.map { $0 > fromClmfm ? $0 - fromClmfm : 0 } }
}

/// One plan at a time, and no plan between another screen's plan and its execute: the remover runs only
/// its newest plan, so a plan made elsewhere in between would cancel the approvals of the one about to run.
@MainActor
final class RemovalGate {
    private var held = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func exclusive<T>(_ work: () async throws -> T) async rethrows -> T {
        // A waiter is handed the gate in turn; `held` stays true across the handoff.
        if held { await withCheckedContinuation { waiters.append($0) } } else { held = true }
        defer { if waiters.isEmpty { held = false } else { waiters.removeFirst().resume() } }
        return try await work()
    }
}

extension RemovalRecord {
    var title: String {
        let first =
            moved.max { $0.bytes < $1.bytes }.map { $0.original.split(separator: "/").suffix(2).joined(separator: "/") } ?? "Removal"
        return andMore(first, rest: moved.count - 1)
    }
}
