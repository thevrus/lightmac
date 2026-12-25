import BrewKit
import CleanKit
import AppKit
import Foundation
import Observation

struct UpdateControl: Sendable {
    /// Reads only. Throws only when cancelled.
    var check: @Sendable () async throws -> AppUpdateReport
    var update: @Sendable (_ updates: [AppUpdate], _ events: @escaping @Sendable (InstallEvent) -> Void) async throws -> Void
    var openApps: @MainActor () -> Set<String> = { [] }
    /// Asks the app to quit, as its Quit command would; never forces it. True when it has quit.
    var quit: @MainActor (_ path: String) async -> Bool = { _ in false }
    var reopen: @MainActor (_ path: String) -> Void = { _ in }
    /// When each app was last used and when it came to this Mac, by path. Reads Spotlight, the app's own files'
    /// dates and, with Full Disk Access, Screen Time; never walks a folder.
    var dates: @Sendable (_ apps: [InstalledApp]) -> [String: AppDates] = { AppLastUse.read(apps: $0) }
    /// One app read again after its update: its version and size now. Reads only.
    var remeasure: @Sendable (_ app: InstalledApp) -> InstalledApp = { $0 }
}

/// Apps > Updates: what LightMac can update, one button for all of it, and every app we could not check said as such.
/// An app only its maker or the App Store updates is never counted: there is nothing to press here.
/// Checking reads; nothing updates without a press.
@MainActor @Observable
final class UpdatesModel {
    enum Status: Equatable {
        case waiting
        case updating(String?)
        case done(String?)
        case failed(String)
    }

    struct Group: Identifiable, Equatable {
        var id: String { title }
        var title: String
        var apps: [String]
        var names: String { apps.joined(separator: ", ") }
    }

    private(set) var report: AppUpdateReport?
    private(set) var checking = false
    private(set) var running = false
    private(set) var stopping = false
    private(set) var status: [String: Status] = [:]
    private(set) var queue: [String] = []
    private(set) var open: Set<String> = []
    /// Asked to quit for an update, not quit yet.
    private(set) var quitting: Set<String> = []
    /// Apps that did not quit when asked, by path.
    private(set) var stayedOpen: Set<String> = []
    private var waitingApps: [String: [AppUpdate]] = [:]
    /// Homebrew's own lines for each cask, shown only when it failed.
    private(set) var log: [String: [String]] = [:]
    private(set) var progress: [String: Double] = [:]
    private var stoppedOne: String?
    private var quitFirst: Set<String> = []
    private var reopenAfter: Set<String> = []
    var failure: String?
    @ObservationIgnored var isInstalling: () -> Bool = { false }
    /// Every app on this Mac, for the list under the updates. Nil until read.
    private(set) var installed: [InstalledApp]?
    private(set) var dates: [String: AppDates] = [:]
    /// Read with the list, never while drawing it: apps with an App Store receipt, and where each app really is.
    private var storeReceipts: Set<String> = []
    private var realPaths: [String: String] = [:]
    /// Apps updated in this run: only these are measured again after it.
    private var changed: Set<String> = []
    var sort = UninstallBatch.Sort.name
    var search = ""
    /// The command-line tools are listed, not only counted.
    var showsTools = false
    @ObservationIgnored var isCleaning: () -> Bool = { false }

    private var run: Task<Void, any Error>?
    private let services: Services
    /// Whether Homebrew is usable; the install guide replaces this screen when it is not.
    let homebrew: HomebrewModel
    init(services: Services, homebrew: HomebrewModel? = nil) {
        self.services = services
        self.homebrew = homebrew ?? HomebrewModel(services: services)
    }

    var showsHomebrewPanel: Bool { homebrew.showsPanel }

    // MARK: Looking

    /// The first visit checks; later ones keep the answer until Check Again. Without Homebrew
    /// nothing is checked: the guide shows instead.
    func load() async {
        await reading.run { [self] in
            await homebrew.checkOnce()
            if report == nil { await check(userAsked: false) }
            if installed == nil { await readInstalled() }
        }
    }

    /// The warm-up and the page share one first read.
    private let reading = SharedRead()

    /// The apps on this Mac with their sizes, then when each was last used. Reads only. Read again after a check and
    /// after a run, so an updated app shows its new version.
    func readInstalled() async {
        let apps = await services.uninstaller.installedApps()
        let paths = apps.map(\.path)
        let (receipts, real) = await Background.run(qos: .utility) {
            let fm = FileManager.default
            return (
                Set(paths.filter { fm.fileExists(atPath: $0 + "/Contents/_MASReceipt/receipt") }),
                Dictionary(paths.map { ($0, URL(fileURLWithPath: $0).resolvingSymlinksInPath().path) }) { a, _ in a }
            )
        }
        storeReceipts = receipts
        realPaths = real
        installed = apps
        let read = services.updates.dates
        let found = await Background.run(qos: .utility) { read(apps) }
        dates.merge(found) { _, new in new }
    }

    /// Reads again only the apps at these paths, after their update.
    func remeasure(_ paths: Set<String>) async {
        let stale = (installed ?? []).filter { paths.contains($0.path) }
        guard !stale.isEmpty else { return }
        let control = services.updates
        let (fresh, found) = await Background.run(qos: .utility) { (stale.map(control.remeasure), control.dates(stale)) }
        for app in fresh {
            if let i = installed?.firstIndex(where: { $0.path == app.path }) { installed?[i] = app }
        }
        dates.merge(found) { _, new in new }
    }

    func homebrewBecameUsable() async {
        await load()
        // A read already running when Homebrew became usable skipped the check.
        if report == nil { await check(userAsked: false) }
    }

    /// A check the page starts by itself stays quiet when it fails, as it always has; one the user asked for says why.
    func check(userAsked: Bool = true) async {
        guard homebrew.isUsable, !checking, !running, quitting.isEmpty else { return }
        checking = true
        defer { checking = false }
        let fresh: AppUpdateReport
        do {
            fresh = try await services.updates.check()
        } catch {
            // The last list stays.
            if userAsked { failure = "Couldn't check for updates. " + ((error as? BrewError)?.description ?? error.localizedDescription) }
            return
        }
        report = fresh
        status = [:]
        queue = []
        refreshOpen()
        await readInstalled()
    }

    // MARK: Open apps

    /// An open app is a normal state: it waits for its own button, which quits it first.
    func refreshOpen() {
        open = services.updates.openApps()
        stayedOpen.formIntersection(open)
        // Homebrew refused one that was opened while it waited: that is not a failure either. Other failures stay.
        for u in updates where isOpen(u) && status[u.key] == .failed(AppUpdater.openLine(for: u.app)) { status[u.key] = nil }
    }

    func isOpen(_ update: AppUpdate) -> Bool { open.contains(URL(fileURLWithPath: update.path).resolvingSymlinksInPath().path) }

    var busy: Bool { running || !quitting.isEmpty }

    func buttonTitle(_ update: AppUpdate) -> String { isOpen(update) ? "Quit and Update" : "Update" }

    /// Quits the app politely, updates it, and opens it again whatever happened: LightMac closed it, so LightMac
    /// opens it. An app that will not quit is left open, and nothing runs.
    func quitAndUpdate(_ update: AppUpdate) async {
        guard canUpdate, status[update.key] != .waiting, !isUpdating(update.key) else { return }
        // Quit at its turn, so it is not closed while other apps download.
        quitFirst.insert(update.path)
        await start([update])
    }

    /// Asks the app to quit just before its update. False when it stayed open: it is then left alone.
    private func quitForUpdate(_ update: AppUpdate) async -> Bool {
        quitting.insert(update.path)
        let quit = await services.updates.quit(update.path)
        quitting.remove(update.path)
        refreshOpen()
        guard quit, !isOpen(update) else {
            stayedOpen.insert(update.path)
            return false
        }
        stayedOpen.remove(update.path)
        reopenAfter.insert(update.path)
        return true
    }

    /// "2 apps are open: Slack, Zoom". Update All leaves these for their own buttons.
    var openLine: String? {
        let names = pending.filter(isOpen).map(\.app)
        guard !names.isEmpty, !running else { return nil }
        return "\(StoreModel.apps(names.count).capitalized) \(names.count == 1 ? "is" : "are") open: \(names.joined(separator: ", "))"
    }

    var updates: [AppUpdate] { report?.brewUpdates ?? [] }

    static func face(_ update: AppUpdate) -> AppFace {
        update.tool == nil
            ? AppIcons.face(path: update.path, token: update.token, name: update.app)
            : AppIcons.face(path: nil, token: update.token, name: update.app, tool: true)
    }

    /// What this run has updated so far: one by its name and picture, several by count. An app updated by an earlier
    /// press is not counted again.
    var updatedNotice: SuccessNotice? {
        let done = queue.filter { if case .done = status[$0] { true } else { false } }
        guard let first = done.first else { return nil }
        guard done.count == 1, let one = (updates + tools).first(where: { $0.key == first }) else {
            return SuccessNotice(text: "Updated \(L10n.apps(done.count))")
        }
        return SuccessNotice(text: "Updated \(one.app)", icon: Self.face(one))
    }

    /// Newer versions LightMac does not install: the App Store's, or the app's own.
    var others: [AppUpdate] { report?.elsewhere ?? [] }

    func settled(_ update: AppUpdate) -> Bool {
        if case .done = status[update.key] { return true }
        return false
    }

    /// What Update All takes: all of them not updated yet.
    var pending: [AppUpdate] { updates.filter { !settled($0) } }

    // MARK: Command-line tools

    /// Formulae, and casks that put only command-line tools on the Mac, that Homebrew says are behind. Never mixed in
    /// with the apps. Any other cask with no app found here (an installer, an app moved or deleted) is not updated from here.
    var tools: [AppUpdate] {
        guard let report else { return [] }
        let toolCasks = report.toolCasks ?? []
        let casks = report.otherCasks.filter { !$0.pinned && toolCasks.contains($0.name) }.map { AppUpdate.tool($0, .cask) }
        let formulae = (report.formulae ?? []).map { AppUpdate.tool($0, .formula) }
        return (casks + formulae).sorted { $0.app.localizedStandardCompare($1.app) == .orderedAscending }
    }

    var pendingTools: [AppUpdate] { tools.filter { !settled($0) } }

    /// The tools' known total installed size, for the group row's right side: a cask tool matched to
    /// its installed app counts that app's bytes. A formula's size is not known offline, so a group
    /// with none known shows none rather than a made-up number.
    var toolsTotalText: String? {
        let byToken = Dictionary(installedApps.map { ($0.cask ?? $0.name.lowercased(), $0.bytes) }, uniquingKeysWith: { first, _ in first })
        let byName = Dictionary(installedApps.map { ($0.name.lowercased(), $0.bytes) }, uniquingKeysWith: { first, _ in first })
        let total = tools.reduce(UInt64(0)) { sum, tool in sum + (byToken[tool.token] ?? byName[tool.app.lowercased()] ?? 0) }
        return total > 0 ? total.bytesText : nil
    }

    /// A run in progress takes them too: they join its end. Off only when every tool already waits or runs.
    var canUpdateAllTools: Bool {
        canUpdate && pendingTools.contains { status[$0.key] != .waiting && !isUpdating($0.key) }
    }

    func updateAllTools() async { await update(pendingTools) }

    // MARK: Installed apps

    /// The apps on this Mac without an update waiting, found and sorted as asked.
    var installedApps: [InstalledApp] {
        let behind = Set((report?.updates ?? []).map(\.path))
        let list = (installed ?? []).filter { !behind.contains($0.path) }
        return sorted(search.isEmpty ? list : list.filter { $0.name.localizedStandardContains(search) })
    }

    /// The last used first, as someone looking for an app they use expects; never opened goes last. The newest install first.
    func sorted(_ apps: [InstalledApp]) -> [InstalledApp] {
        let byName = apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let old = Date.distantPast
        switch sort {
        case .name: return byName
        case .size: return byName.sorted { $0.bytes > $1.bytes }
        case .lastUsed: return byName.sorted { (dates[$0.path]?.lastUsed ?? old) > (dates[$1.path]?.lastUsed ?? old) }
        case .installed: return byName.sorted { (dates[$0.path]?.added ?? old) > (dates[$1.path]?.added ?? old) }
        }
    }

    func found(_ list: [AppUpdate]) -> [AppUpdate] {
        search.isEmpty ? list : list.filter { $0.app.localizedStandardContains(search) }
    }

    func source(_ app: InstalledApp) -> String? {
        if app.cask != nil { return "Homebrew" }
        if app.path.contains("/Setapp/") { return "Setapp" }
        let store = (report?.unchecked ?? []).contains { $0.path == app.path && $0.reason == .store }
        if store || storeReceipts.contains(app.path) { return "App Store" }
        return nil
    }

    static func source(_ update: AppUpdate) -> String {
        if update.how == .brew { return "Homebrew" }
        // A report saved before keepers existed: its note said who.
        switch update.keeper ?? (update.source == .appStore ? .appStore : update.note == nil ? .itself : .website) {
        case .appStore: return "App Store"
        case .itself: return "Updates itself"
        case .website: return "From its website"
        }
    }

    /// "Active now" when it is open, else when it was last opened, in words. Nil when nobody recorded it.
    func lastUsed(_ app: InstalledApp, now: Date = Date()) -> String? {
        if open.contains(realPaths[app.path] ?? app.path) { return Self.activeNow }
        guard let date = dates[app.path]?.lastUsed else { return nil }
        return "used " + date.formatted(.relative(presentation: .named, unitsStyle: .wide))
    }

    static let activeNow = "Active now"

    func bits(_ update: AppUpdate) -> [LineBit] {
        let versions = LineBit(text: update.available, tone: .accent, before: "\(update.installed) → ")
        let busy = status[update.key] != nil || stayedOpen.contains(update.path) || (update.how == .brew && isOpen(update))
        // A failure says why in full under the row; its line only says that it did not happen.
        if case .failed = status[update.key] { return [versions, LineBit(text: "Didn’t update")] }
        if busy, update.how == .brew, let words = line(update) { return [versions, LineBit(text: words)] }
        // Who keeps it current only when it is something to act on: Homebrew and "updates itself" are the usual case.
        guard update.tool == nil, update.how != .brew else { return [versions] }
        let source = Self.source(update)
        return source == "Updates itself" ? [versions] : [versions, LineBit(text: source)]
    }

    /// An installed app's line: version · size · last used · who keeps it current. Only what is known.
    func bits(_ app: InstalledApp) -> [LineBit] {
        var bits: [LineBit] = []
        if let version = app.version, !version.isEmpty { bits.append(LineBit(text: version)) }
        if app.bytes > 0 { bits.append(LineBit(text: app.bytes.bytesText)) }
        if let used = lastUsed(app) { bits.append(LineBit(text: used, tone: used == Self.activeNow ? .good : .plain)) }
        if let source = source(app) { bits.append(LineBit(text: source)) }
        return bits
    }

    var unchecked: [Group] {
        AppUpdateReport.Unchecked.Reason.appTitles.compactMap { reason, title in
            let apps = (report?.unchecked ?? []).filter { $0.reason == reason }.map(\.app)
            return apps.isEmpty ? nil : Group(title: title, apps: apps)
        }
    }

    // MARK: Words

    var title: String {
        guard let report else { return "Checking your apps" }
        let left = AppUpdateReport.casks(pending)
        if left > 0 { return left == 1 ? "1 update" : "\(left) updates" }
        if !updates.isEmpty { return "Updated \(StoreModel.apps(AppUpdateReport.casks(updates)))" }
        // Apps behind that others update: nothing to do here, but not up to date either.
        if !others.isEmpty { return "No updates here" }
        // "Up to date" is only for a check that saw everything.
        let fine = report.unchecked.isEmpty && report.problems.isEmpty
        return fine ? "All apps are up to date" : "No updates found"
    }

    var subtitle: String? {
        guard let report else { return nil }
        var parts: [String] = []
        if !report.upToDate.isEmpty { parts.append("\(report.upToDate.count) up to date") }
        if !report.unchecked.isEmpty { parts.append("\(report.unchecked.count) not checked") }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    func versions(_ update: AppUpdate) -> String { "\(update.installed) → \(update.available)" }

    /// The line under an app: what is happening to it, or what to know before acting.
    func line(_ update: AppUpdate) -> String? {
        switch status[update.key] {
        case .waiting: quitting.contains(update.path) ? "Quitting" : stopping ? "Will not be updated" : "Waiting"
        case .updating(let line):
            // Only the engine knows whether the app is already being replaced and must be finished.
            // Otherwise the ring on the row shows the download coming in: the line does not repeat it.
            if line == AppUpdater.finishingLine(for: update.app) {
                line
            } else if stopping {
                "Stopping"
            } else if stayedOpen.contains(update.path) {
                "\(update.app) didn’t quit. Quit it yourself, then update."
            } else if isOpen(update) {
                "Open now"
            } else {
                update.note
            }
        case .done(let note): note ?? "Updated"
        case .failed(let message): message
        case nil:
            if stayedOpen.contains(update.path) {
                "\(update.app) didn’t quit. Quit it yourself, then update."
            } else if isOpen(update) {
                "Open now"
            } else {
                update.note
            }
        }
    }

    var buttonTitle: String {
        let n = AppUpdateReport.casks(ready)
        return n == 0 ? "Update" : "Update \(StoreModel.apps(n).capitalized)"
    }

    var canUpdate: Bool {
        homebrew.isUsable && !(pending.isEmpty && pendingTools.isEmpty) && !stopping && !checking && quitting.isEmpty && !isInstalling()
    }

    var ready: [AppUpdate] { pending.filter { !isOpen($0) } }

    var canUpdateAll: Bool { canUpdate && !running && !ready.isEmpty }

    /// "Downloading… 42%", "Installing…": what a row says while Homebrew works on it.
    nonisolated static func words(_ stage: String, _ progress: Double?) -> String {
        if stage == "Downloading", let progress { return "Downloading… \(Int(progress * 100))%" }
        return stage + "…"
    }

    /// The ring can stop a download only: once Homebrew replaces the app it must finish.
    func canStop(_ update: AppUpdate) -> Bool {
        isUpdating(update.key) && !stopping && Self.stage(log[update.key] ?? []) == "Downloading"
    }

    func stopDownload(_ update: AppUpdate) {
        guard canStop(update) else { return }
        stoppedOne = update.key
        run?.cancel()
    }

    /// Homebrew's output as a few plain words. A line that says nothing new keeps the stage before it.
    nonisolated static func stage(_ lines: [String]) -> String {
        for line in lines.reversed() {
            let l = line.lowercased()
            if l.contains("successfully upgraded") || l.contains("successfully installed") || l.hasPrefix("==> purging") {
                return "Finishing"
            }
            if l.hasPrefix("==> upgrading") || l.hasPrefix("==> installing") || l.hasPrefix("==> moving")
                || l.hasPrefix("==> removing") || l.hasPrefix("==> backing") || l.hasPrefix("==> uninstalling")
                || l.hasPrefix("==> linking") || l.contains(" -> ")
            {
                return "Installing"
            }
            if l.hasPrefix("==> fetching") || l.hasPrefix("==> downloading") || l.hasPrefix("already downloaded")
                || l.hasPrefix("#") || l.hasPrefix("==> verifying")
            {
                return "Downloading"
            }
        }
        // `brew fetch` runs first.
        return "Downloading"
    }

    var footerLine: String {
        if stopping { return "Stopping" }
        if running {
            let finished = queue.filter { t in
                switch status[t] {
                case .done, .failed: true
                default: false
                }
            }.count
            return "Updating \(min(finished + 1, queue.count)) of \(queue.count)"
        }
        if isCleaning() { return BrewWork.waitLine(for: .cleanup) }
        if isInstalling() { return "Updates wait until the install is done." }
        return "Updates run one at a time. Quit an app before you update it."
    }

    // MARK: Updating

    func updateAll() async {
        refreshOpen()
        await update(ready)
    }

    func update(_ picked: [AppUpdate]) async {
        guard quitting.isEmpty else { return }
        await start(picked)
    }

    /// Runs only what was pressed, one app at a time: two brew processes collide on Homebrew's locks. Pressed while a
    /// run is going, the app joins the end of it. An app that is open is left alone and says so.
    private func start(_ picked: [AppUpdate]) async {
        let picked = picked.filter { $0.how == .brew && !settled($0) && status[$0.key] != .waiting && !isUpdating($0.key) }
        guard homebrew.isUsable, !picked.isEmpty, !checking, !stopping, !isInstalling() else {
            // Never quit, so nothing to open again.
            for u in picked { quitFirst.remove(u.path) }
            return
        }
        if !running { queue = [] }
        var added: Set<String> = []
        for u in picked {
            // Pressed again after it ran or left: it goes to the end, never ahead of the others.
            if added.insert(u.key).inserted {
                queue.removeAll { $0 == u.key }
                queue.append(u.key)
            }
            waitingApps[u.key, default: []].append(u)
            status[u.key] = .waiting
            log[u.key] = nil
        }
        // The run in progress picks them up.
        guard !running else { return }
        running = true
        defer {
            // Stopped before their turn: nothing happened to them.
            for t in queue where status[t] == .waiting { leave(t) }
            running = false
            stopping = false
            run = nil
            refreshOpen()
            // Updated apps show their new versions and sizes; the others did not change.
            if queue.contains(where: { if case .done = status[$0] { true } else { false } }) {
                services.sounds.play(.updated)
            }
            let paths = changed
            changed = []
            if !paths.isEmpty { Task { await remeasure(paths) } }
        }
        run: while !stopping, let token = queue.first(where: { status[$0] == .waiting }) {
            let apps = waitingApps[token] ?? []
            for u in apps where quitFirst.contains(u.path) {
                quitFirst.remove(u.path)
                guard await quitForUpdate(u) else {
                    leave(token)
                    continue run
                }
            }
            // Stop was pressed while it quit: it opens again, and nothing runs.
            if stopping { break }
            waitingApps[token] = nil
            await runOne(token, apps)
        }
    }

    /// A waiting app leaves the run before its turn.
    func cancel(_ token: String) {
        guard status[token] == .waiting, !quitting.contains(where: { p in waitingApps[token]?.contains { $0.path == p } == true }) else {
            return
        }
        leave(token)
    }

    private func leave(_ token: String) {
        status[token] = nil
        queue.removeAll { $0 == token }
        let apps = waitingApps.removeValue(forKey: token) ?? []
        for u in apps { quitFirst.remove(u.path) }
        reopen(apps)
    }

    private func reopen(_ apps: [AppUpdate]) {
        for u in apps where reopenAfter.contains(u.path) {
            reopenAfter.remove(u.path)
            services.updates.reopen(u.path)
        }
    }

    private func runOne(_ token: String, _ apps: [AppUpdate]) async {
        // Events arrive off the main actor; the stream keeps their order.
        let (events, sink) = AsyncStream<InstallEvent>.makeStream()
        let update = services.updates.update
        let task = Task.detached {
            defer { sink.finish() }
            try await update(apps) { sink.yield($0) }
        }
        run = task
        for await event in events { apply(event) }
        do {
            try await task.value
        } catch is CancellationError {
        } catch {
            if !isFinished(token) { status[token] = .failed((error as? BrewError)?.description ?? error.localizedDescription) }
        }
        // Whatever the engine did not report on did not happen; a download stopped on purpose did not fail.
        if !isFinished(token) || stoppedOne == token { status[token] = nil }
        if case .done = status[token] { changed.formUnion(apps.filter { $0.tool == nil }.map(\.path)) }
        stoppedOne = nil
        reopen(apps)
        refreshOpen()
    }

    private func isUpdating(_ token: String) -> Bool {
        if case .updating = status[token] { return true }
        return false
    }

    func stop() {
        guard running, !stopping else { return }
        stopping = true
        run?.cancel()
    }

    private func isFinished(_ token: String) -> Bool {
        switch status[token] {
        case .done, .failed: true
        default: false
        }
    }

    private func apply(_ event: InstallEvent) {
        switch event {
        case .started(let t):
            status[t] = .updating(nil)
            progress[t] = nil
        case .progress(let t, let fraction): progress[t] = fraction
        case .output(let t, let line):
            status[t] = .updating(line)
            log[t, default: []].append(line)
        case .finished(let t, let ok, let message):
            progress[t] = nil
            status[t] = ok ? .done(message) : .failed(message ?? "Couldn’t update. Try again.")
        }
    }
}

extension UpdateControl {
    static func live() -> UpdateControl {
        UpdateControl(
            check: { try await AppUpdates().check() },
            update: { try await AppUpdater().update($0, events: $1) },
            openApps: {
                Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL?.resolvingSymlinksInPath().path })
            },
            quit: { path in
                let target = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
                let apps = NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.resolvingSymlinksInPath().path == target }
                for a in apps { a.terminate() }
                // The app may ask to save first; ten seconds, then it is left alone.
                for _ in 0..<40 where !apps.allSatisfy(\.isTerminated) { try? await Task.sleep(for: .milliseconds(250)) }
                return apps.allSatisfy(\.isTerminated)
            },
            reopen: { path in
                // Gone after a failed update: nothing to open.
                guard FileManager.default.fileExists(atPath: path) else { return }
                NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: .init())
            },
            remeasure: { app in
                var app = app
                // From the file, not `Bundle(path:)`: that keeps the first answer for a path for the whole session.
                let info = NSDictionary(contentsOfFile: app.path + "/Contents/Info.plist")
                app.version = info?["CFBundleShortVersionString"] as? String ?? app.version
                app.bytes = Walker.measure(app.path).bytes
                return app
            })
    }
}

// MARK: - Pretend

extension UpdateControl {
    /// For tests and screenshots: a fixed report and updates that only send events.
    static func fake(_ report: AppUpdateReport = .sample, open: Set<String> = [], mac: FakeApps? = nil) -> UpdateControl {
        let mac = mac ?? FakeApps(open: open)
        let whyNot: @Sendable (AppUpdate) -> String? = {
            if $0.how != .brew { return "\($0.app) wasn’t installed by Homebrew, so LightMac can’t update it." }
            return mac.isOpen(URL(fileURLWithPath: $0.path).resolvingSymlinksInPath().path) ? AppUpdater.openLine(for: $0.app) : nil
        }
        return UpdateControl(
            check: { report },
            update: { updates, events in
                for u in updates {
                    events(.started(token: u.key))
                    if let why = whyNot(u) {
                        events(.finished(token: u.key, ok: false, message: why))
                        continue
                    }
                    events(.output(token: u.key, line: "==> Upgrading \(u.token) (pretend)"))
                    events(.finished(token: u.key, ok: true, message: nil))
                }
            },
            openApps: { mac.openNow() }, quit: { mac.quit($0) }, reopen: { mac.reopen($0) },
            // Pretend dates from the name, the same on every run; nothing is read from the disk.
            dates: { apps in
                Dictionary(
                    apps.map { app in
                        let seed = app.path.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 9973 }
                        return (
                            app.path,
                            AppDates(
                                lastUse: AppLastUse(
                                    date: Date(timeIntervalSinceNow: -Double(seed % 60) * 86_400 - 3_600), source: .spotlight),
                                added: Date(timeIntervalSinceNow: -Double(seed % 400 + 30) * 86_400))
                        )
                    }
                ) { a, _ in a }
            })
    }
}

/// Pretend open apps: which are open, which refuse to quit, and which were opened again.
final class FakeApps: @unchecked Sendable {
    private let lock = NSLock()
    private var open: Set<String>
    private var stubborn: Set<String>
    private(set) var reopened: [String] = []

    init(open: Set<String> = [], stubborn: Set<String> = []) {
        self.open = open
        self.stubborn = stubborn
    }

    func isOpen(_ path: String) -> Bool { lock.withLock { open.contains(path) } }
    func openNow() -> Set<String> { lock.withLock { open } }
    func launch(_ path: String) { lock.withLock { _ = open.insert(path) } }
    func quit(_ path: String) -> Bool {
        lock.withLock {
            if !stubborn.contains(path) { open.remove(path) }
            return !open.contains(path)
        }
    }
    func unstick(_ path: String) { lock.withLock { _ = stubborn.remove(path) } }
    func reopen(_ path: String) {
        lock.withLock {
            open.insert(path)
            reopened.append(path)
        }
    }
}

extension AppUpdateReport {
    static var sample: AppUpdateReport {
        func brew(_ app: String, _ token: String, _ from: String, _ to: String) -> AppUpdate {
            AppUpdate(
                app: app, bundleID: "demo.\(token)", path: "/Applications/\(app).app", installed: from, available: to,
                source: .homebrew, how: .brew, token: token)
        }
        func tool(_ name: String, _ from: String, _ to: String) -> OutdatedPackage {
            OutdatedPackage(name: name, installed: from, available: to, pinned: false)
        }
        return AppUpdateReport(
            updates: [
                brew("Ghostty", "ghostty", "1.1.2", "1.2.0"),
                brew("Obsidian", "obsidian", "1.8.4", "1.8.10"),
                AppUpdate(
                    app: "Zed", bundleID: "demo.zed", path: "/Applications/Zed.app", installed: "0.180.2", available: "0.181.0",
                    source: .catalog, how: .openApp, token: "zed", keeper: .itself),
                AppUpdate(
                    app: "Telegram", bundleID: "demo.telegram", path: "/Applications/Telegram.app", installed: "13.3.0",
                    available: "13.5.0", source: .appStore, how: .openApp, token: "telegram",
                    note: "This copy comes from the App Store. Update it there; the store may get this version later.", keeper: .appStore),
            ],
            upToDate: [
                .init(app: "Firefox", bundleID: "demo.firefox", path: "/Applications/Firefox.app", installed: "137.0"),
                .init(app: "Raycast", bundleID: "demo.raycast", path: "/Applications/Raycast.app", installed: "1.95.0"),
            ],
            unchecked: [
                .init(app: "Xcode", path: "/Applications/Xcode.app", reason: .store),
                .init(app: "Keynote", path: "/Applications/Keynote.app", reason: .store),
                .init(app: "My Tool", path: "/Applications/My Tool.app", reason: .notInCatalog),
            ],
            otherCasks: [tool("claude-code", "2.0.14", "2.0.22")], toolCasks: ["claude-code"],
            formulae: [
                tool("atuin", "18.4.0", "18.6.1"), tool("bat", "0.25.0", "0.26.0"), tool("cloudflared", "2025.4.0", "2025.5.0"),
                tool("ffmpeg", "7.1.1", "7.1.2"), tool("gh", "2.72.0", "2.74.0"), tool("node", "23.11.0", "24.1.0"),
            ])
    }
}
