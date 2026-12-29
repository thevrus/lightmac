import AppKit
import CleanKit
import QuickLook
import SwiftUI

@main
struct ClmApp: App {
    static let services: Services = {
        #if DEBUG
            // Screenshot runs that press buttons must never drive real engines.
            if DemoSettings.current.raw != nil { return .demo }
        #endif
        return .live()
    }()

    /// Screenshot runs on the fakes keep their settings apart, so pressing a button there never changes the real ones.
    static let settings: AppSettings = {
        guard let suite = services.system.settingsSuite, let apart = UserDefaults(suiteName: suite) else { return AppSettings() }
        apart.removePersistentDomain(forName: suite)
        return AppSettings(defaults: apart)
    }()

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.openWindow) private var openWindow
    @State private var model = AppModel(services: ClmApp.services, settings: ClmApp.settings)

    var body: some Scene {
        Window(L10n.t("LightMac"), id: "main") {
            RootView()
                .environment(model)
                // The title hides: it stands in no window (System Settings shows none), kept for the Window menu.
                .background { TitledWindow() }
        }
        .defaultSize(Look.windowStart)
        // No title bar, as in System Settings: traffic lights alone over the window's glass, content beneath them.
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands { MainCommands(model: model) }

        Window(L10n.t("Report a Problem"), id: ProblemReportWindow.id) {
            ProblemReportView()
                .environment(model)
        }
        .defaultSize(Look.reportStart)
        .defaultLaunchBehavior(.suppressed)

        // A window of its own, laid out as System Settings: it stays open beside the page it changes.
        Window(L10n.t("Settings"), id: SettingsView.windowID) {
            SettingsView()
                .environment(model)
                // Settings' own button rows, capsules and switches: the main window's pages set their
                // own looks, so the chain stands here only, not in the shared shell.
                .rows().quietCapsules().switches()
        }
        .defaultSize(Look.settingsWindow)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        MenuBarExtra(isInserted: Bindable(model.keep.settings).menuBarShown) {
            MenuBarView()
                .environment(model)
        } label: {
            MenuBarLabel().environment(model)
        }
        .menuBarExtraStyle(.window)

    }

}

/// Hides the window's title words (kept for the Window menu and VoiceOver): the page's name stands in
/// the header instead, and the panel's traffic lights sit over empty panel, as in System Settings.
private struct TitledWindow: NSViewRepresentable {
    final class Finder: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // The title bar's ground shows (the header floats on it), its words do not. The opaque
            // ground is macOS 26's spelling; on macOS 15 it is unproven and may cover the header
            // or take its clicks, so it is not set there.
            window?.titleVisibility = .hidden
            if #available(macOS 26, *) {
                window?.titlebarAppearsTransparent = false
            }
        }
    }
    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ view: Finder, context: Context) {}
}

/// The main window's menu commands.
struct MainCommands: Commands {
    var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button(L10n.t("Settings…")) { openWindow(id: SettingsView.windowID) }
                .keyboardShortcut(",", modifiers: .command)
            #if canImport(Sparkle)
                CheckForUpdatesButton()
            #endif
        }
        // There is nothing to make new; the first thing to do here is a scan.
        CommandGroup(replacing: .newItem) {
            Button(L10n.t("Scan")) {
                model.menuOpen()
                Task { await model.clean.scan() }
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])
            .disabled(model.clean.isBusy || model.welcome != nil)
        }
        // The sections, Ask, History and the tabs, from the keyboard and the View menu.
        CommandGroup(after: .sidebar) {
            Group {
                ForEach(Area.topBar) { area in sectionButton(area) }
                Button(L10n.t("Ask AI")) {
                    model.spot = Spot(place: .ask)
                    model.openMainWindow()
                }
                .keyboardShortcut(KeyEquivalent(Character("\(Area.askKey)")), modifiers: .command)
                ForEach(Area.onTools) { area in sectionButton(area) }
                Button(L10n.t("History")) { model.showHistory() }
                    .keyboardShortcut("y", modifiers: .command)
                Button(L10n.t("Search places and commands…")) { model.paletteOpen.toggle() }
                    .keyboardShortcut("k", modifiers: .command)
                    .help(L10n.t("Every place and safe command, in plain words. It only opens pages; it never removes anything."))
                Divider()
                Button(L10n.t("Previous Tab")) { model.stepTab(-1) }
                    .keyboardShortcut("[", modifiers: [.command, .shift])
                    .disabled(model.tabs.count < 2)
                Button(L10n.t("Next Tab")) { model.stepTab(1) }
                    .keyboardShortcut("]", modifiers: [.command, .shift])
                    .disabled(model.tabs.count < 2)
            }
            // The first run covers the pages these open.
            .disabled(model.welcome != nil)
            Divider()
        }
        ToolsCommands(model: model)
        ProblemReportCommands(model: model)
    }

    /// A section from the View menu, on its ⌘ digit (`Area.key`).
    private func sectionButton(_ area: Area) -> some View {
        Button(area.title) {
            model.choose(area)
            model.openMainWindow()
        }
        .keyboardShortcut(KeyEquivalent(Character("\(area.key)")), modifiers: .command)
    }
}

/// Run straight from `swift run` (no bundle), the app still needs a Dock icon and focus.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Before the first window, so it never shows in the other look first.
    func applicationWillFinishLaunching(_ notification: Notification) {
        ClmApp.settings.appearance.apply()
        if ClmApp.settings.appIcon != .original { ClmApp.settings.appIcon.apply() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let intent = LaunchIntent.current()
        LaunchIntent.atLaunch = intent
        #if DEBUG
            if Demo.behind { return }
        #endif
        NSApp.setActivationPolicy(.regular)
        // macOS brings a launched app forward itself; only a bare binary (`swift run`) has to ask. Never
        // forcing it keeps an unmarked relaunch at login (reopened windows) in the background, unscanned.
        if intent == .user, Bundle.main.bundleIdentifier == nil { NSApp.activate() }
        #if DEBUG
            if Demo.active { return }
        #endif
        #if canImport(Sparkle)
            ReleaseUpdates.start()
        #endif
        // The helper does not depend on a window appearing.
        NotifierTarget.shared.model?.launched(intent)
    }

    /// Here, not in the window: the scan that waits for this must not miss it when the window is closed.
    func applicationDidBecomeActive(_ notification: Notification) {
        Task { await NotifierTarget.shared.model?.becameActive() }
    }

    /// With the menu bar item on, the helper keeps running after the window closes.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Never while Homebrew is replacing an app: brew writes to a pipe only we read.
        !UserDefaults.standard.bool(forKey: "menuBarShown") && !(NotifierTarget.shared.model?.brewIsRunning ?? false)
    }

    /// Quitting while Homebrew replaces an app could leave it missing: brew writes to a pipe only we read.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let model = NotifierTarget.shared.model, !model.brewIsRunning, model.isMovingFiles {
            return quitWhileMoving(model)
        }
        guard NotifierTarget.shared.model?.brewIsRunning ?? false else { return .terminateNow }
        let alert = NSAlert()
        guard let model = NotifierTarget.shared.model else { return .terminateNow }
        if model.brewCleanup.working && !model.store.installing && !model.updates.running {
            alert.messageText = L10n.t("Homebrew cleanup is running")
            alert.informativeText = L10n.t("It will finish in a moment. Quitting now stops it partway.")
            alert.addButton(withTitle: L10n.t("Cancel"))
            alert.addButton(withTitle: L10n.t("Quit Anyway"))
            return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
        }
        alert.messageText = L10n.t("%@ is running", model.brewActivity)
        alert.informativeText = L10n.t("Quitting now could leave an app half installed. Click Stop first, then quit.")
        alert.addButton(withTitle: L10n.t("OK"))
        alert.runModal()
        return .terminateCancel
    }

    /// Cmd-Q mid-clean: quitting could leave files half moved and Undo short of them. Offers to quit once done.
    private func quitWhileMoving(_ model: AppModel) -> NSApplication.TerminateReply {
        let alert = NSAlert()
        alert.messageText = L10n.t("LightMac is still cleaning")
        alert.informativeText = L10n.t("Quitting now stops it partway. LightMac can quit by itself as soon as it is done.")
        alert.addButton(withTitle: L10n.t("Quit When Done"))
        alert.addButton(withTitle: L10n.t("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        // AppKit keeps the run loop going (modal panel mode) until the reply, so the clean finishes meanwhile.
        Task { @MainActor in
            while model.isMovingFiles { try? await Task.sleep(for: .milliseconds(200)) }
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// Quitting deletes a downloaded Homebrew installer, unless an Installer is still running with it.
    func applicationWillTerminate(_ notification: Notification) {
        NotifierTarget.shared.model?.homebrew.tidyAtQuit()
        // macOS would drop the assertion with the process; letting go first leaves nothing to chance.
        if KeepAwake.shared.isOn { KeepAwake.shared.toggle() }
    }
}

/// Why the app is starting. Only a launch the user asked for may scan at once.
enum LaunchIntent: Sendable {
    case user
    /// Opened by macOS at login (the "Open at login" setting).
    case login

    /// What the app delegate saw, for a model the delegate could not reach in time.
    @MainActor static var atLaunch = LaunchIntent.user

    /// macOS marks a launch at login in the open-application event. `CLM_LAUNCH=login` forces it for a manual check.
    @MainActor static func current() -> LaunchIntent {
        if ProcessInfo.processInfo.environment["CLM_LAUNCH"] == "login" { return .login }
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication,
            event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        else { return .user }
        return .login
    }
}

@MainActor @Observable
final class AppModel {
    var place = Place.tab(.clean)
    var cleanPath: [CleanPage] = []
    var storePath: [StorePage] = []
    /// Optimize's Fix a Problem list is open over its hero.
    var showsFixes = false
    private(set) var lastTab: [Area: Tab] = [:]
    /// A new Mac's first launch: Apps > Install is titled "Pick Your Apps" until the user installs or skips.
    private(set) var firstRun = false
    let clean: CleanModel
    /// Clean's second row: recently used caches, after a question.
    let deep: DeepCleanModel
    let homebrew: HomebrewModel
    let store: StoreModel
    let updates: UpdatesModel
    let uninstall: UninstallModel
    let batch: UninstallBatch
    let status: StatusModel
    let optimize: OptimizeModel
    let analyze: AnalyzeModel
    let biggest: BiggestFilesModel
    let fresh: FreshModel
    let deps: DependenciesModel
    /// Developer > Docker: Docker's own prune, after a question.
    let docker: DockerModel
    /// Updates > Remove Old Versions: Homebrew's own cleanup, after a question.
    let brewCleanup: BrewCleanupModel
    let orphans: OrphansModel
    let aiTools: AIToolsModel
    let duplicates: DuplicatesModel
    let history: HistoryModel
    /// The one door to the Trash every screen moves and puts back through.
    let removals: Removals
    /// What each app uses right now. Reads only while its screen is open.
    let activity: ActivityModel
    let mac: MyMacModel
    /// My Mac's battery rows: a reading a minute, in memory only.
    let battery: BatteryModel
    let statusTiles: StatusTilesModel
    let systemData: SystemDataModel
    let startup: StartupModel
    let brewServices: BrewServicesModel
    /// Apps > Tools: Homebrew's formulae, with Remove and Reinstall behind a question.
    let brewTools: BrewToolsModel
    let ask: AskModel
    let ignore: IgnoreModel
    let tools: QuickTools
    let settings: AppSettings
    /// The menu bar helper: background refresh, nudges, Trash offers, the login question.
    let keep: KeepCleanModel
    /// Runs the helper, the Trash watcher, Activity's watching and the launch scan. False on the fakes, where the
    /// screenshot hook may press buttons instead.
    let backgroundWork: Bool
    /// Opens apps, files and pages; does nothing on the fakes.
    var openURL: @MainActor (URL) -> Void { services.system.open }

    /// Privacy & Security > Full Disk Access in System Settings: the sidebar note, System Data and Settings all go here.
    func openAccessSettings() { openURL(FullDiskAccess.settingsURL) }
    /// The app's one Homebrew lock: Install, Updates and cleanup register with it.
    let brewWork = BrewWork()
    /// The toolbar tab just clicked, until its page is built.
    var picked: Tab?
    /// The screen that sent you to this one with a button (System Data's "View simulators…"): its page header shows
    /// Back to it. Cleared once you go anywhere yourself.
    var cameFrom: Tab?

    /// Opens `tab` from a button on another screen, remembering that screen for Back.
    func send(to tab: Tab, route: [Route] = []) {
        let from = self.tab
        go(tab, route: route)
        cameFrom = from != tab ? from : nil
    }

    /// The section's pages built so far, kept until the window leaves the section. See `Area.keepsPages`.
    var kept: [Tab] = []
    /// Xcode or a folder only developer tools make, read once. Tests set this so Developer does not follow this Mac.
    var developerAtHome = DeveloperSignals.atHome()
    /// Full Disk Access, nil until checked. The app works without it, with fewer findings.
    private(set) var diskAccess: ProblemReport.DiskAccess?
    /// False only when access is surely off; nil until checked.
    var fullDiskAccess: Bool? { diskAccess.map { $0 != .denied } }
    private let services: Services

    /// Settings shows the usage switch only when a release build has somewhere to send to.
    var analyticsAvailable: Bool { services.analytics.isAvailable }

    /// The usage switch moved: saved, and the provider stops or starts at once.
    func shareUsage(_ on: Bool) {
        settings.shareUsage = on
        services.analytics.setEnabled(on)
    }

    /// Settings > Scanning & Safety's unused span moved: the Uninstall filter and the unused-apps count
    /// follow it at once. Ask reads the setting itself with each question.
    func synchronizeUnusedApps() {
        batch.unusedAfter = settings.unusedAppsAfter
        statusTiles.recompute()
    }

    /// Settings plays the finished sound when the person turns sounds on, picks one or presses the speaker, so they hear what they chose.
    func previewSuccessSound() {
        services.sounds.preview()
    }

    /// Settings > Developers: `clm` for Terminal and the skill for coding agents.
    var agentTools: AgentTools { services.agentTools }

    /// Brings the main window up. Views hand in SwiftUI's `openWindow`; tests pass a no-op.
    var openMainWindow: @MainActor () -> Void = {}
    /// Brings the Settings window up. The root view hands in SwiftUI's `openWindow`; tests leave it a no-op.
    var openSettingsWindow: @MainActor () -> Void = {}
    /// The Settings page to land on, asked for by whoever opens Settings (the command bar, a demo step).
    /// SettingsView takes it once and clears it.
    var settingsPage: SettingsPage?

    /// Settings, on the page used last or on the one asked for.
    func openSettings(_ page: SettingsPage? = nil) {
        settingsPage = page
        openSettingsWindow()
    }
    private var watcher: TrashWatcher?
    private var startingWatcher = false

    init(
        services: Services, settings: AppSettings = AppSettings(), helperSettings: HelperSettings = HelperSettings(),
        helper: HelperEnvironment? = nil, battery: BatteryModel? = nil
    ) {
        self.services = services
        self.settings = settings
        let removals = Removals()
        self.removals = removals
        clean = CleanModel(services: services, removals: removals, settings: settings)
        deep = DeepCleanModel(services: services, removals: removals)
        let brew = HomebrewModel(services: services)
        homebrew = brew
        store = StoreModel(services: services, homebrew: brew)
        updates = UpdatesModel(services: services, homebrew: brew)
        uninstall = UninstallModel(services: services, removals: removals)
        let newBatch = UninstallBatch(services: services, removals: removals)
        newBatch.unusedAfter = settings.unusedAppsAfter
        batch = newBatch
        status = StatusModel(services: services)
        optimize = OptimizeModel(services: services, removals: removals)
        analyze = AnalyzeModel(services: services, removals: removals)
        biggest = BiggestFilesModel(services: services, removals: removals)
        fresh = FreshModel(services: services)
        deps = DependenciesModel(services: services, removals: removals)
        docker = DockerModel(docker: services.docker)
        brewCleanup = BrewCleanupModel(cleanup: services.brewCleanup)
        orphans = OrphansModel(services: services, removals: removals)
        aiTools = AIToolsModel(services: services, removals: removals, settings: settings)
        duplicates = DuplicatesModel(services: services, removals: removals, settings: settings)
        history = HistoryModel(services: services, removals: removals)
        removals.onUndo = { [settings] in settings.expired([$0]) }
        activity = ActivityModel(services: services)
        mac = MyMacModel(health: services.health)
        self.battery = battery ?? (services.system.backgroundWork ? .live() : .demo())
        statusTiles = StatusTilesModel(services: services, settings: settings)
        systemData = SystemDataModel(services: services)
        startup = StartupModel(services: services, removals: removals)
        brewServices = BrewServicesModel(control: services.brewServices)
        brewTools = BrewToolsModel(tools: services.brewTools)
        ask = AskModel(services: services, removals: removals, settings: settings)
        ignore = IgnoreModel(store: services.ignore)
        tools = QuickTools(desktop: services.system.desktop(), mac: services.system.mac(), quitter: services.quitter)
        activity.onReading = { [mac, battery = self.battery] reading in
            // The charge moved: read the charger with it, so the two rows never disagree.
            if mac.take(reading) { battery.checkCharger() }
        }
        backgroundWork = services.system.backgroundWork
        welcomesNewPeople = services.system.backgroundWork
        let background = services.system.backgroundWork
        var env = helper ?? (background ? .live(services: services, notifier: SilentNotifier()) : .fakes(services: services))
        if helper == nil, background {
            // Clicks on a banner come back here; the notifier needs `self`, so it is made after.
            env.notifier = SystemNotifier { nudge, path in NotifierTarget.shared.model?.openFromNudge(nudge, path: path) }
        }
        keep = KeepCleanModel(settings: helperSettings, env: env)
        NotifierTarget.shared.model = self
        keep.isBusy = { [weak removals] in removals?.isBusy() ?? false }
        keep.xcodeIsOpen = { [weak self] in self?.clean.xcodeIsOpen() ?? false }
        clean.onFound = { [weak self] bytes in
            self?.keep.found(bytes, oldFolders: self?.clean.oldFolders ?? [])
            Task {
                guard let self else { return }
                if await self.history.expireMoved(self.settings) { await self.clean.refreshUndoable() }
            }
        }
        clean.onScanned = { [weak self] report in
            self?.keep.adopt(report)
            self?.readDeveloperSignals()
            self?.deep.adopt((self?.clean.everything?.items ?? []).filter { !CleanModel.inTrash($0) && !CleanModel.cannotTake($0) })
            self?.clean.takenByDeepClean = []
            // Its rows that start ticked are Clean's too: one number, one button.
            self?.clean.adoptRecent(self?.deep.offers ?? [], off: self?.deep.startsUnticked ?? [:])
            // The line on Clean needs the group's total: read once per launch, after the scan. Read-only.
            Task {
                await self?.deps.load()
                await self?.deps.refresh()
                self?.readDeveloperSignals()
                // The same for what deleted apps left behind. Read-only; ticks nothing the user did not see.
                await self?.orphans.load()
                // Then the quick tabs, one at a time and once per launch, so their first click shows a list. Not awaited, so
                // nothing at the scan's priority waits on it and raises it.
                Task(priority: .utility) { await self?.warmUp() }
            }
        }
        analyze.lastScan = { [weak self] in self?.clean.everything }
        biggest.mover.lastScan = { [weak self] in self?.clean.everything }
        analyze.openUninstall = { [weak self] path in
            guard let self else { return false }
            if !uninstall.loaded { await uninstall.load() }
            let at = Paths.fold(path)
            guard let app = uninstall.apps.first(where: { Paths.fold($0.path) == at }) else { return false }
            paletteUninstall(app)
            return true
        }
        deep.readXcodeIsOpen = { !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dt.Xcode").isEmpty }
        deep.cleanEmptiesTrash = { settings.emptyTrashWhenCleaning }
        clean.xcodeIsOpen = { !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dt.Xcode").isEmpty }
        deep.leftOutOfClean = { [weak self] in self?.clean.unticked ?? [] }
        deep.onChange = { [weak self] in
            self?.clean.takenByDeepClean = self?.deep.taken ?? []
        }
        // Deep Clean lets a scan on screen finish first. From then on Clean's own scans wait for it (below).
        deep.waitForScans = { [weak self] in
            await self?.clean.idle()
            await self?.keep.idle()
        }
        clean.onCleaned = { [weak self] record in
            self?.services.sounds.play(.cleaned)
            self?.services.analytics.track(.cleanFinished(freedBytes: record.bytes))
            self?.deep.leaveOut(around: record.moved.map(\.original))
            self?.keep.cleaned(record.bytes)
            self?.keep.cleanSucceeded()
            // This clean may have emptied the Trash, and with it what Deep Clean could put back.
            await self?.deep.refresh()
        }
        // Project dependencies were never in the reclaimable number, and what the Developer page moved was never taken
        // off it, so putting them back does not add to it.
        clean.onUndone = { [weak self] record in
            self?.services.sounds.play(.undone)
            self?.services.analytics.track(.cleanUndone)
            self?.keep.undone(self?.deps.countedOnUndo(record) ?? 0)
            self?.deps.forgetMoved(Set(record.moved.map(\.original)))
        }
        clean.waitForBackground = { [weak self] in
            await self?.keep.idle()
            await self?.ask.removal.idle()
            await self?.deep.idle()
        }
        clean.onHistory = { [weak self] in
            await self?.ask.removal.refresh()
            await self?.ask.apps.refresh()
        }
        ignore.onChange = { [weak self] list in
            self?.clean.applyIgnores(list)
            self?.deep.applyIgnores(list)
            self?.fresh.applyIgnores(list)
            Task { await self?.ask.removal.refresh() }
            self?.batch.ignoresChanged()
            self?.aiTools.refreshHidden()
            self?.startup.refreshHidden()
            self?.ask.apps.ignoresChanged()
            Task { await self?.orphans.refresh() }
        }
        // One Homebrew command at a time: every screen that runs `brew` registers, and each waits for the others.
        brewWork.register(.install) { [weak self] in self?.store.installing ?? false }
        brewWork.register(
            .update, running: { [weak self] in self?.updates.running ?? false }, busy: { [weak self] in self?.updates.busy ?? false })
        brewWork.register(.cleanup) { [weak self] in self?.brewCleanup.working ?? false }
        brewWork.register(.remove) { [weak self] in self?.brewTools.working ?? false }
        let work = brewWork
        updates.isInstalling = { work.isBusy(except: .update) }
        store.isUpdating = { work.isBusy(except: .install) }
        store.isCleaning = { work.holds(.cleanup) }
        updates.isCleaning = { work.holds(.cleanup) }
        store.onInstall = { [weak self] in self?.finishFirstRun(skipped: false) }
        // Homebrew arrived while the guide showed: both screens load, ticks and pasted lists kept.
        homebrew.onUsable = { [weak self] in
            await self?.store.homebrewBecameUsable()
            await self?.updates.homebrewBecameUsable()
        }
        ask.scans = { [weak self] in (self?.clean.report ?? self?.clean.previous, self?.clean.earlier) }
        ask.fresh = { [weak self] in self?.fresh.summary }
        ask.onShow = { [weak self] items in self?.showInClean(items) }
        ask.onOpen = { [weak self] in self?.open($0) }
        ask.onCommand = { [weak self] command, filter in await self?.answer(command, filter: filter) }
        ask.ensureScan = { [weak self] step in await self?.scanForAsk(step) }
        ask.scanLine = { [weak self] in self?.clean.scanLine }
        for module in Modules.all { module.attach(to: self) }
        // Who is at work, in one list: Ask waits for the others, the menu bar helper for all of them.
        // A screen is busy while inside `removals.exclusive(name:)` or `undo(name:)`. Listed here only the screens
        // whose busy state is more than that: a scan, a look before asking, a row action that moves nothing.
        // Not Deep Clean: its look runs inside the gate, and its wait for scans before it must not count, or Clean
        // (which waits for Deep Clean) and Deep Clean (which waits for Clean) wait for each other forever.
        removals.register("clean") { [weak self] in self?.clean.isBusy ?? false }
        removals.register("deps") { [weak self] in self?.deps.working ?? false }
        removals.register("startup") { [weak self] in self?.startup.working ?? false }
        removals.register("uninstall") { [weak self] in self?.uninstall.working ?? false }
        removals.register("batch") { [weak self] in self?.batch.working ?? false }
        removals.register("askapps") { [weak self] in self?.ask.apps.isWorking ?? false }
        removals.register(AskRemoval.name) { [weak self] in self?.ask.removal.work != nil }
        aiTools.clean = AIToolsModel.CleanHook(
            isTicked: { [weak self] in self?.clean.isTicked($0) ?? false }, isBusy: { [weak self] in self?.clean.isBusy ?? false },
            clean: { [weak self] in await self?.clean.clean(only: $0) })
        ask.removal.othersBusy = { [weak self, weak removals] in
            // One question at a time in the chat.
            (removals?.isBusy(except: AskRemoval.name) ?? true) || self?.ask.apps.isHeld ?? false
        }
        removals.onJournalChanged = { [weak self] in await self?.clean.refreshUndoable() }
        ask.removal.waitForBackground = { [weak self] in await self?.keep.idle() }
        // One list of apps for the Uninstall page and Ask.
        ask.apps.uninstall = uninstall
        ask.apps.isOnScreen = { [weak self] in self?.place == .ask }
        ask.apps.leftBehind = { [weak self] in self?.orphans.report?.groups.filter { !$0.items.isEmpty }.map(\.name) ?? [] }
        ask.knownApps = { [weak self] in self?.uninstall.apps }
        // The breakdown Ask measured is shown on the screen too, and the screen's is reused by Ask.
        ask.systemData = { [weak self] in self?.systemData.report }
        ask.onSystemData = { [weak self] report in self?.systemData.adopt(report) }
        systemData.scanItems = { [weak self] in (self?.clean.report ?? self?.clean.previous)?.items ?? [] }
        // System Data only routes: each action opens the screen that already handles it.
        systemData.onOpen = { [weak self] action in
            guard let self else { return }
            switch action {
            case .clean: send(to: .clean)
            case .uninstall: send(to: .uninstall)
            case .aiTools: send(to: .clean, route: [.page(.ai)])
            case .developer: send(to: .developer)
            case .oldVersions: send(to: .updates)
            }
        }
        systemData.canOpen = { [weak self] action in
            guard let self else { return false }
            switch action {
            case .clean, .uninstall: return true
            case .aiTools: return showsAITools
            case .developer: return showsDeveloper
            // Updates shows Remove Old Versions only once Homebrew's preview found something.
            case .oldVersions: return (brewCleanup.bytes ?? 0) > 0
            }
        }
        // The same Settings page as the sidebar's Full Disk Access note.
        systemData.onOpenAccessSettings = { [weak self] in self?.openAccessSettings() }
        // Startup: Open Login Items goes to System Settings.
        startup.onOpen = { [weak self] in self?.openURL($0) }
        // A service action waits while Homebrew installs or updates apps.
        brewServices.isBrewBusy = { work.isBusy() }
        brewCleanup.isBrewBusy = { work.isBusy() }
        brewTools.isBrewBusy = { work.isBusy(except: .remove) }
        brewTools.serviceRuns = { [weak self] name in
            guard let self else { return false }
            await brewServices.load()
            guard case .loaded(let list)? = brewServices.state else { return nil }
            return list.contains { $0.name == name && ($0.running || $0.startsAtLogin) }
        }
    }

    // MARK: Moving around. None of these scans, ticks or cleans.

    /// The one way to a tab, with the pages to push on it.
    /// Opens a tab. A module's tab whose module is not registered, or not available now, is refused.
    func go(_ tab: Tab, route: [Route] = []) {
        guard tab.area != nil, tab.module?.isAvailable(in: self) ?? true else { return }
        spot = Spot(place: .tab(tab), route: route)
    }

    /// A toolbar tab was clicked. The control shows it in this frame; the page follows once that frame is on screen, so
    /// building a long list never holds the highlight back. Nothing moves: the page swaps at once, as Apple's tabs do.
    func pick(_ next: Tab) {
        guard next != tab else { return picked = nil }
        picked = next
        // A timer fires only on a later turn of the run loop, after the frame with the highlight is committed.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1))
            // Another click, the sidebar or Back came first.
            guard let self, self.picked == next else { return }
            self.go(next)
        }
    }

    /// The item the Report a Problem window is about, from "This Should Not Be Here…". Nil: a general report.
    var reportedItem: ProblemReport.ItemFacts?
    /// Bumped on each report, so the window starts clean even for the same item.
    var reportRequest = 0

    /// Starts a report about one Clean item: its rule, tier and path shape. Open the report window after it.
    func report(_ item: Item) {
        reportRequest += 1
        reportedItem = ProblemReport.ItemFacts(item: item, rule: services.catalog?.rules.first { $0.id == item.rule })
    }

    /// The fixed report fields. The view adds the user's note. Nothing is sent.
    func problemReportFacts() async -> ProblemReport.Facts {
        let remover = services.remover
        let access = services.diskAccess
        return await Background.run {
            let last = remover.history().filter { !$0.moved.isEmpty }.max { $0.date < $1.date }
            return ProblemReport.facts(lastClean: last, diskAccess: access())
        }
    }

    /// History is one click inside Clean, from its toolbar and Command Y.
    /// Status should scroll to its This Mac group: set by `showThisMac`, spent by the dashboard.
    var thisMacRequested = false

    /// The command bar is over the window, and the last entry used there (Command K, Return repeats it).
    var paletteOpen = false {
        // The row under the pointer as the bar opens: the bar itself covers it a moment later.
        didSet { if paletteOpen, !oldValue { paletteItem = pointed } }
    }
    var paletteLastID: String?
    /// The file row under the pointer (`pointsAt`): what Space shows in Quick Look and Command K's "This item". Read
    /// only by the key monitor and `paletteOpen`, never by a view, so hovering redraws nothing.
    @ObservationIgnored var pointed: PointedFile?
    /// `pointed` when the bar opened, offered at the top of its list.
    var paletteItem: PointedFile?
    /// The file Quick Look shows, over the window; nil when its panel is closed.
    var previewURL: URL?
    /// The command bar's entry to open with it (`Palette.opening`), cleared when the bar closes.
    var paletteOpening: String?

    /// "About This Mac" by its old name: the Status dashboard, scrolled to the group at its foot.
    func showThisMac() {
        settings.activityMode = .basic
        go(.activity)
        thisMacRequested = true
    }

    func showHistory() {
        go(.clean, route: [.page(.history)])
        openMainWindow()
    }

    // MARK: New Mac first run

    let firstRunTitle = "Pick Your Apps"
    let firstRunLine = "Select the apps you want and install them together."

    /// Decides once per Mac. A Mac that is not new is never asked later.
    func decideFirstRun() async {
        guard !settings.firstRunDecided else { return }
        let read = services.newMacFacts
        let facts = await Background.run { read() }
        if FirstRun.offersStore(facts, decided: false) {
            firstRun = true
            go(.install)
        } else {
            settings.firstRunDecided = true
        }
    }

    func finishFirstRun(skipped: Bool) {
        guard firstRun || !settings.firstRunDecided else { return }
        settings.firstRunDecided = true
        let was = firstRun
        firstRun = false
        if skipped && was { go(.clean) }
    }

    /// "Show these in Clean", from an answer. The list opens in Details. Nothing is ticked or planned.
    func showInClean(_ items: [AskItem]) {
        go(.clean)
        clean.shown = items
        if clean.report != nil { clean.details = .clean }
    }

    /// Whether the developer screens show: Settings › General decides, and on Automatic this Mac's developer tools do.
    /// Clean's number counts developer junk either way.
    var showsDeveloper: Bool {
        switch settings.developerMode {
        case .always: true
        case .never: false
        case .automatic: hasDeveloperTools
        }
    }

    /// AI Tools is for anyone with large models, not only developers: hidden only when Settings says Never.
    var showsAITools: Bool { settings.developerMode != .never }

    /// Signs already found: Xcode or a developer's folder in the home folder, or a project, package cache or build
    /// folder in the scan or the dependency list.
    var hasDeveloperTools: Bool { developerAtHome || developerFilesFound }

    /// Read once per scan result and per dependency list, never per drawing. Once true it stays true for the launch,
    /// so a tab never disappears under the person after a clean.
    private(set) var developerFilesFound = false

    func readDeveloperSignals() {
        guard !developerFilesFound else { return }
        if let report = deps.report, !report.projects.isEmpty || !report.skipped.isEmpty { return developerFilesFound = true }
        let items = clean.report?.items ?? clean.previous?.items ?? []
        developerFilesFound =
            items.contains { $0.isProjectDependency || Self.developerBucket.contains($0.bucket) }
            || DeveloperSignals.found(in: items.map(\.path), exists: FileManager.default.fileExists)
    }

    /// Buckets the rules use for developer tools, not for ordinary app files.
    private static let developerBucket: Set<String> = ["xcode", "deps", "build", "android", "worktrees"]

    // MARK: Menu bar paths. None of them cleans: they open the window where the user presses the button.

    func menuOpen() {
        sawNudges()
        go(.clean)
        openMainWindow()
    }

    /// "Clean now": the main window on the result. A scan (read-only) starts when there is no result yet.
    func menuCleanNow() {
        sawNudges()
        go(.clean)
        openMainWindow()
        // The first run says what a scan is before one starts.
        if welcome == nil, case .idle = clean.phase { Task { await clean.scan() } }
    }

    /// The command bar's Uninstall an App: Uninstall on that one app, the list narrowed to it, its row open and ticked
    /// so the bar's Uninstall is one press away. Nothing is removed here; the button still asks first.
    func paletteUninstall(_ installed: InstalledApp) {
        go(.uninstall)
        openMainWindow()
        batch.search = installed.name
        uninstall.selected = installed.id
        batch.show(installed, tick: true)
    }

    /// "Remove its leftovers too?": the Uninstall screen on the trashed app. Nothing is removed until its button.
    func menuLeftovers(_ path: String) {
        keep.dismissTrashed(path)
        go(.uninstall)
        openMainWindow()
        Task {
            await uninstall.focus(trashedApp: path)
            // Open with its leftovers listed, ticked so one press is left. A refused path opened nothing.
            if let app = uninstall.selectedApp, app.path == path { batch.show(app, tick: true) }
        }
    }

    /// Opening clmfm after a reminder counts as acting on it, banner clicked or not.
    func sawNudges() {
        for nudge in [Nudge.weekly, .lowDisk, .trash] { keep.opened(nudge) }
    }

    func openFromNudge(_ nudge: Nudge, path: String?) {
        keep.opened(nudge)
        if nudge == .leftovers, let path { menuLeftovers(path) } else { menuOpen() }
    }

    private(set) var intent = LaunchIntent.user
    private var helperStarted = false
    private var wasLaunched = false
    /// Tests turn this off: the loop then ticks without watching the real `~/.Trash`.
    var watchesRealTrash = true

    /// From the app delegate, before any window. At login the helper starts at once and nothing scans:
    /// its first tick refreshes incrementally at background priority. A launch by the user scans in
    /// `start()` first; the helper follows it, or starts anyway when no window shows up.
    func launched(_ intent: LaunchIntent) {
        guard !wasLaunched else { return }
        wasLaunched = true
        self.intent = intent
        services.analytics.track(.appOpened(atLogin: intent == .login))
        // Activity's "Not used lately" counts only time watched, so watching starts with LightMac.
        if backgroundWork {
            activity.use.startLive()
            battery.start()
        }
        // A Homebrew installer a crash or force quit left in the temp folder goes now, not when Apps opens.
        homebrew.tidyAtLaunch()
        SpacePreview.install(self)
        GlobalKey.pressed = { [weak self] in
            NSApp.activate()
            self?.openMainWindow()
            // Called from another app: no row of ours is under the pointer.
            self?.pointed = nil
            if self?.welcome == nil { self?.paletteOpen = true }
        }
        if keep.settings.globalKey, !GlobalKey.set(true) { keep.settings.globalKey = false }
        // Decided before the helper's first tick, which scans, also when no window shows up: a first run comes first.
        _ = startWelcome()
        if intent == .login { return startHelper() }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            self?.startHelper()
        }
    }

    /// The helper's loop: a tick now and every 15 minutes; it refreshes at most every 6 hours.
    func startHelper() {
        // Its first tick scans: not behind the first run, which ends with a scan of its own.
        guard backgroundWork, !helperStarted, welcome == nil else { return }
        helperStarted = true
        Task { [weak self] in
            // The model is not held across the sleep.
            while !Task.isCancelled, await self?.helperTick() != nil {
                try? await Task.sleep(for: .seconds(15 * 60))
            }
        }
    }

    private func helperTick() async {
        // A Trash the watcher could not list (no Full Disk Access yet) is tried again each tick.
        if watchesRealTrash { watchTrash(keep.settings.offerLeftovers) }
        await keep.tick()
    }

    func watchTrash(_ on: Bool) {
        guard backgroundWork else { return }
        if on, watcher == nil, !startingWatcher {
            startingWatcher = true
            let w = TrashWatcher { paths in Task { @MainActor in await NotifierTarget.shared.model?.keep.appsTrashed(paths) } }
            Task {
                // Listing the Trash happens off the main actor.
                let running = await Background.run(qos: .utility) { w.start() }
                startingWatcher = false
                if running, keep.settings.offerLeftovers { watcher = w } else { await Background.run(qos: .utility) { w.stop() } }
            }
        } else if !on {
            watcher?.stop()
            watcher = nil
        }
    }

    var brewIsRunning: Bool { brewWork.isRunning }
    /// A clean, uninstall, Undo or Empty Trash is moving files right now.
    var isMovingFiles: Bool {
        if removals.isMoving { return true }
        switch clean.phase {
        case .cleaning, .undoing: return true
        default: return false
        }
    }

    var brewIsBusy: Bool { brewWork.isBusy() }

    var brewActivity: String { brewWork.activity }

    func checkAccess() {
        diskAccess = services.diskAccess()
    }

    private var started = false
    /// The quick tabs were read once after the launch scan (`warmUp`).
    var warmed = false
    let warming = SharedRead()

    /// Launch: the last saved result at once, then a fresh scan (read-only) that replaces it. Once per launch.
    /// Not at login: the window's scan walks the whole home folder at full priority once the index is a day
    /// old, and nobody is waiting for it. The saved result stays, the helper refreshes it, Scan is one click.
    func start() async {
        guard !started else { return }
        started = true
        launched(LaunchIntent.atLaunch)  // no-op when the delegate already did
        checkAccess()
        guard !startWelcome() else { return }
        await open(asked: false)
    }

    // MARK: First run

    /// The first run's screens, over the window until they are finished.
    private(set) var welcome: WelcomeModel?
    /// The fakes open on their page; tests of the first run and its demo step turn this on.
    @ObservationIgnored var welcomesNewPeople: Bool

    /// Shows the first run to someone who never used LightMac here. True while it is on screen.
    func startWelcome() -> Bool {
        if welcome != nil { return true }
        guard welcomesNewPeople, !settings.welcomed else { return false }
        // Someone who updated: settled without reading the saved scan or the journal.
        if settings.firstRunDecided, settings.welcomeStep == 0 {
            settings.welcomed = true
            return false
        }
        guard WelcomeModel.isDue(settings, hasReport: services.lastReport() != nil, hasHistory: !services.remover.history().isEmpty)
        else {
            settings.welcomed = true
            return false
        }
        let model = WelcomeModel(
            services: services, removals: removals, settings: settings,
            offersApps: FirstRun.offersStore(services.newMacFacts(), decided: settings.firstRunDecided))
        model.onDone = { [weak self] in
            self?.welcome = nil
            Task { await self?.open(asked: true) }
        }
        welcome = model
        return true
    }

    /// The window's own start. `asked`: the person pressed the first run's last button, so the scan starts at once.
    private func open(asked: Bool) async {
        await decideFirstRun()
        await clean.showPrevious()
        readDeveloperSignals()
        // Home's one health line. Read-only, and quick.
        Task { await mac.load() }
        guard backgroundWork, asked || intent == .user else { return }
        // Not in front: perhaps reopened at login without the mark. The scan waits for the user.
        guard asked || isActive() else { scanWhenActive = true; return }
        await launchScan()
    }

    var isActive: () -> Bool = { NSApp?.isActive ?? true }
    private var scanWhenActive = false

    func becameActive() async {
        guard scanWhenActive else { return }
        scanWhenActive = false
        await launchScan()
    }

    private func launchScan() async {
        // Fresh findings stay one click from Details. The read runs alongside the scan.
        async let fresh: Void = fresh.load()
        await clean.scan()
        await fresh
        startHelper()
    }
}

/// The one app model, reachable from notification and FSEvents callbacks that outlive any view.
@MainActor
final class NotifierTarget {
    static let shared = NotifierTarget()
    weak var model: AppModel?
}

extension AppModel {
    var showsReview: Bool { clean.details != nil && (clean.canShowDetails || !clean.shown.isEmpty) }

    /// The tab on screen; nil in Ask.
    var tab: Tab? {
        if case .tab(let tab) = place { return tab }
        return nil
    }

    /// The tabs the toolbar offers here: Developer only to developers, a module's tab while it is available, and the tab
    /// on screen.
    var tabs: [Tab] {
        guard let tab else { return [] }
        return (tab.area?.tabs ?? []).filter { offers($0) || $0 == tab }
    }

    /// History is on screen: Clean's pushed page, opened from the Tools page.
    var inHistory: Bool { place == .tab(.clean) && route.last == .page(.history) }
    /// A page opened from a Tools tile is on screen (Ask, Tidy Up, Startup, History), so Tools wears the chosen pill.
    var inTools: Bool { inHistory || place == .ask || (tab?.area?.inTools ?? false) }

    /// A section's tabs that may be offered: Developer only to developers.
    func tabs(of area: Area) -> [Tab] { area.tabs.filter(offers) }

    func offers(_ tab: Tab) -> Bool {
        if tab == .developer { return showsDeveloper }
        // Leftovers has a pill only once a deleted app left something behind.
        if tab == .leftovers { return orphans.entryLine != nil }
        return tab.module?.isAvailable(in: self) ?? true
    }

    var spot: Spot {
        get { Spot(place: place, route: route) }
        set {
            picked = nil
            cameFrom = nil
            cleanPath = []
            storePath = []
            showsFixes = false
            clean.details = nil
            place = newValue.place
            if let tab, tab.area?.keepsPages == true {
                if kept.first?.area != tab.area { kept = [] }
                if !kept.contains(tab) { kept.append(tab) }
            } else {
                kept = []
            }
            if let tab, let area = tab.area { lastTab[area] = tab }
            route = newValue.route
        }
    }

    /// A row of the sidebar was clicked. A section opens on the tab used last; the row of the section you are in goes
    /// to its first tab and first page.
    func choose(_ next: Spot) {
        guard case .tab(let picked) = next.place, let area = picked.area else { return spot = next }
        choose(area)
    }

    func choose(_ area: Area) {
        guard tab?.area == area else {
            // A tab hidden since, such as Developer under Never, is not opened again.
            let last = lastTab[area].flatMap { tabs(of: area).contains($0) ? $0 : nil }
            return go(last ?? area.first)
        }
        // Only Folders' own row starts its walk again; coming from Duplicates or System Data just shows it.
        let onFolders = tab == .folders
        go(area.first)
        store.search = ""
        if onFolders, analyze.folder != nil { Task { await analyze.start() } }
    }

    /// The tab before or after this one, from Command Shift [ and ].
    func stepTab(_ by: Int) {
        guard let tab, let at = tabs.firstIndex(of: tab) else { return }
        let next = at + by
        if tabs.indices.contains(next) { go(tabs[next]) }
    }

    func open(_ page: Route) {
        picked = nil
        route.append(page)
    }

    var route: [Route] {
        get {
            switch place {
            case .tab(.clean):
                if cleanPath.isEmpty { return showsReview ? [.list(clean.details ?? .clean)] : [] }
                return cleanPath.map(Route.page)
            case .tab(.install): return storePath.map(Route.store)
            case .tab(.speedUp): return showsFixes ? [.fixes] : []
            default: return []
            }
        }
        set {
            var pages: [CleanPage] = [], store: [StorePage] = [], list: DetailsFilter?
            for step in newValue {
                switch step {
                case .list(let l): list = l
                case .page(let p): pages.append(p)
                case .store(let s): store.append(s)
                case .fixes: break
                }
            }
            switch place {
            case .tab(.clean):
                cleanPath = pages
                clean.details = list
            case .tab(.install): storePath = store
            case .tab(.speedUp): showsFixes = newValue.contains(.fixes)
            default: break
            }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow
    /// What the page on screen registers for its template: header actions and pills, its search field,
    /// and its bottom bar's selection (CONTAINERS.md sections 2.2 and 2.9's composition shape).
    @State private var pageState = PageState()

    var body: some View {
        @Bindable var model = app
        // One stack for both, so what starts with the window starts once.
        ZStack {
            if let welcome = app.welcome {
                WelcomeView(model: welcome)
            } else {
                Shell(place: $model.spot) { page }
            }
        }
        // The whole shell is inside the registry's reach: the header's trailing edge (outside the
        // page) reads the same search and actions the page registered.
        .environment(pageState)
        .frame(minWidth: Look.window.width, minHeight: Look.window.height)
        .overlay { CommandBarHost() }
        .quickLookPreview($model.previewURL)
        .sheet(item: Bindable(app.tools).question) { ConfirmSheet(question: $0) }
        .alert(
            "Desktop Icons", isPresented: Binding(get: { app.tools.failure != nil }, set: { if !$0 { app.tools.failure = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(app.tools.failure ?? "")
        }
        .onAppear {
            app.openMainWindow = { [openWindow] in MenuBarView.show(openWindow) }
            app.openSettingsWindow = { [openWindow] in openWindow(id: SettingsView.windowID) }
        }
        .task {
            #if DEBUG
                if Demo.active { return await Demo.run(app) }
            #endif
            await app.start()
        }
        // Granting access happens in System Settings; look again when the user comes back.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            app.checkAccess()
            app.batch.becameActive()
            app.ask.apps.becameActive()
            // Homebrew is installed outside the app; look again when the user comes back.
            Task { await app.homebrew.becameActive() }
            // Opening clmfm from the Dock after a reminder counts as acting on it.
            app.sawNudges()
        }
    }

    @ViewBuilder private var page: some View {
        #if DEBUG
            if Demo.env["CLM_DEMO"] == "gallery" { ListPage { Gallery() } } else { here }
        #else
            here
        #endif
    }

    @ViewBuilder private var here: some View {
        let spot = app.spot
        switch spot.route.last {
        case .list(let filter): ReviewView(filter: filter).id(filter)
        case .page(.history): HistoryView()
        case .page(.ai): AIToolsView()
        case .page(.fresh): FreshView()
        case .page(.orphans): LeftoversForward()
        case .fixes: OptimizeFixesView()
        case .store, nil:
            switch spot.place {
            case .ask: AskView()
            case .tab(let tab):
                if tab.area?.keepsPages == true { SectionPages(current: tab, kept: app.kept) } else { Self.view(tab) }
            }
        }
    }

    /// A module's tab shows its module's page, and nothing while the module is not registered.
    @ViewBuilder fileprivate static func view(_ tab: Tab) -> some View {
        switch tab {
        case .clean: CleanView()
        case .uninstall: UninstallView()
        case .leftovers: OrphansView()
        case .updates: UpdatesView()
        case .install: StoreView()
        case .startup: StartupView()
        case .speedUp: OptimizeView()
        case .folders: AnalyzeView()
        case .systemData: SystemDataView()
        case .developer: DeveloperView()
        case .activity: ActivityView()
        case .toolkit: ToolsView()
        case .duplicates, .tools: tab.module?.page()
        }
    }
}

/// A section's pages, each built once and kept behind the one on screen until the window leaves the section. Only the
/// page on screen can be seen, clicked, read aloud or fill the toolbar.
private struct SectionPages: View {
    var current: Tab
    var kept: [Tab]

    var body: some View {
        ZStack {
            ForEach(kept.contains(current) ? kept : kept + [current]) { tab in
                let on = tab == current
                RootView.view(tab)
                    .opacity(on ? 1 : 0)
                    .allowsHitTesting(on)
                    .disabled(!on)
                    .accessibilityHidden(!on)
                    .environment(\.pageActive, on)
                    .zIndex(on ? 1 : 0)
            }
        }
    }
}

/// One calm line when macOS hides protected folders from us. The app works without it.
struct AccessNote: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        LeaveActionRow(
            title: "Full Disk Access is off", note: "Some folders are locked to LightMac, so it may find less to clean.",
            doing: "Open Settings"
        ) {
            app.openAccessSettings()
        }
    }
}
