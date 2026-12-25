import CleanKit
import Foundation
import Observation
import Uninstall

/// Uninstall: pick an app, see its leftovers with confidence, preselected ones ticked, one button.
/// What goes is decided by the remover (`Remover.plan(uninstall:picked:)`), never by the uninstaller's list.
@MainActor @Observable
final class UninstallModel {
    private(set) var apps: [InstalledApp] = []
    private(set) var loaded = false
    /// What the uninstaller found, with everything the ignore list covers under `kept`: named, never a row to tick.
    private(set) var plan: UninstallPlan?
    /// The same before the ignore list, so an item taken off that list is offered again.
    private var whole: UninstallPlan?
    /// The remover's answer for the current ticks: what would move and what it refuses. The "will remove" total.
    private(set) var removal: RemovalPlan?
    private(set) var removed: [String: RemovalRecord] = [:]
    private(set) var undone: [String: UndoResult] = [:]
    /// Leftovers that moved although the app itself stayed, and could not be put back at once. Shown by name.
    private(set) var stranded: [String: [Refusal]] = [:]
    /// What happened to each uninstalled app's privacy permissions. Undo does not bring them back.
    private(set) var permissions: [String: PrivacyGrants.Outcome] = [:]
    /// The permissions sentence for this app, kept out of `failure` so a batch can show every app's after the
    /// first failure. Nil when they went the way the question said, or nothing was tried.
    private(set) var permissionNote: String?
    private(set) var working = false
    private(set) var ticked: Set<String> = []
    /// The remover has answered for this app at least once.
    private var answered = false
    /// A leftover that was held back (not preselected) and that the user is ticking: it waits for a confirmation.
    var pendingHeld: Leftover?
    /// Set by the batch while it removes several apps: the batch sounds once at the end, not per app.
    @ObservationIgnored var soundSuppressed = false
    var failure: String?
    var selected: InstalledApp.ID?

    private let services: Services
    private let removals: Removals
    private var planning: Task<Void, Never>?
    private var planRequest = 0
    init(services: Services, removals: Removals) {
        self.services = services
        self.removals = removals
    }

    /// One app of a batch: nothing is listed and the other apps are not read.
    convenience init(services: Services, removals: Removals, only app: InstalledApp) {
        self.init(services: services, removals: removals)
        apps = [app]
        loaded = true
        selected = app.id
    }

    var selectedApp: InstalledApp? { apps.first { $0.id == selected } }

    /// How many of these apps would take their privacy permissions with them, for the question. Asks
    /// LaunchServices and `tccutil list`, so it runs off the main actor: building a question must not freeze.
    func resetsPermissions(_ apps: [InstalledApp]) async -> Int {
        let privacy = services.privacy, folders = services.remover.trashFolders
        return await Background.run {
            apps.filter { !$0.isTrashed(in: folders) && privacy.refusal($0) == nil }.count
        }
    }

    /// Forgets the permissions sentence, as clearing `failure` does. The batch clears both together.
    func forgetPermissionNote() { permissionNote = nil }

    /// What the remover will move, from its own plan. Nil while it is still planning.
    var willRemoveBytes: UInt64? { removal?.bytes }

    /// The person hid the app in Settings: it stays, whether or not it is open.
    private(set) var isHidden = false

    /// This app's own bundle: it can't uninstall itself, and asking it to quit would only close it.
    @ObservationIgnored var own = Bundle.main.bundleIdentifier

    /// The app itself is refused: nothing will move, not even its leftovers.
    var appRefusal: Refusal? {
        guard let plan, !isTrashed(plan.app) else { return nil }
        if let own, plan.app.bundleID == own { return Refusal(path: plan.app.path, reason: Refusal.itself) }
        guard let removal, !removal.items.contains(where: { $0.path == plan.app.path }) else {
            return nil
        }
        return removal.refused.first { $0.path == plan.app.path }
    }

    /// What is under the app can be chosen: the remover has answered, and the app itself can go.
    var offers: Bool { answered && appRefusal == nil }

    /// The warm-up and the page share one read of the list.
    private let reading = SharedRead()

    func load() async {
        await reading.run(until: { loaded }) { [self] in await readList() }
    }

    private func readList() async {
        apps = await services.uninstaller.installedApps().sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        loaded = true
        // Setting the selection plans it, through the view's onChange.
        if selected == nil { selected = apps.first?.id } else { await planSelected() }
    }

    /// Reads the list again: apps installed or removed since the first read.
    func reload() async {
        loaded = false
        await load()
    }

    /// An app the user dragged to the Trash: only its leftovers can go, the bundle is already in the Trash.
    /// In the remover's Trash folders, or in this user's Trash on another volume (`/Volumes/X/.Trashes/<uid>`).
    func isTrashed(_ app: InstalledApp) -> Bool { app.isTrashed(in: services.remover.trashFolders) }

    /// Why the leftovers of a trashed app may not go, or nil when they may. Checked when the screen opens
    /// and again right before the move: the app may have been put back, or another copy may hold its data.
    /// A trashed app that still runs keeps using its data, and the trashed branch has no bundle in its plan
    /// for the remover to refuse: so the process list is checked here, and an empty list refuses too.
    @ObservationIgnored var trashedAppCheck: @Sendable (_ path: String) -> String? = { path in
        TrashedApp.refusal(path, processes: TrashedApp.runningPaths(), runningBundleIDs: TrashedApp.runningBundleIDs())
    }
    /// The bundle ID at a Trash path right now, read from disk.
    @ObservationIgnored var trashedBundleID: @Sendable (_ path: String) -> String? = { TrashedApp.bundleID($0) }

    /// Opens the screen on an app bundle that is in the Trash (from the menu bar helper's offer).
    func focus(trashedApp path: String) async {
        await load()
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let check = trashedAppCheck
        let readID = trashedBundleID
        // The checks and the bundle's Info.plist are read off the main actor.
        let (why, bundleID, shown, version) = await Background.run { () -> (String?, String?, String?, String?) in
            let info = TrashedApp.info(path)
            return (
                check(path), readID(path), (info?["CFBundleDisplayName"] as? String) ?? (info?["CFBundleName"] as? String),
                info?["CFBundleShortVersionString"] as? String
            )
        }
        // Whatever was known about this Trash path is forgotten: a different app may sit there now.
        apps.removeAll { $0.path == path }
        removed[path] = nil
        undone[path] = nil
        stranded[path] = nil
        if plan?.app.path == path {
            plan = nil
            whole = nil
            removal = nil
        }
        guard why == nil, let bundleID else {
            failure = "\(name)'s leftovers stay where they are: \(why ?? "the app's information file can't be read")."
            // Nothing to show for it: back to an installed app.
            selected = apps.first?.id
            await planSelected()
            return
        }
        let app = InstalledApp(bundleID: bundleID, name: shown ?? name, path: path, version: version, bytes: 0, cask: nil)
        apps.insert(app, at: 0)
        selected = path
        await planSelected()
    }

    /// The remover's plan for the current ticks. For a trashed app, the leftovers alone: the bundle in the
    /// Trash is protected, and the all-or-nothing rule is about an app that would stay installed.
    /// `ignore` is the list as it is now: what it covers is refused here, whatever is ticked.
    nonisolated static func removalPlan(
        _ plan: UninstallPlan, picked: Set<String>, remover: UninstallRemover, ignore: IgnoreList
    ) -> RemovalPlan {
        let offered = plan.offered(ignore)
        var refused = offered.kept.dropFirst(plan.kept.count).filter { picked.contains($0.path) }
        if let what = plan.appRefusal(ignore, folders: remover.trashFolders) {
            refused.insert(Refusal(path: plan.app.path, reason: what), at: 0)
            return RemovalPlan(items: [], refused: Array(refused))
        }
        var result: RemovalPlan
        if plan.app.isTrashed(in: remover.trashFolders) {
            result = remover.plan(
                leftovers: offered.leftovers.filter { picked.contains($0.path) }.map {
                    Item.picked(path: $0.path, bytes: $0.bytes, name: plan.app.name, reason: $0.reason)
                })
        } else {
            result = remover.plan(uninstall: offered, picked: picked)
        }
        result.refused += refused
        return result
    }

    /// The plan with the leftovers the ignore list covers moved to `kept`, each with its reason.
    nonisolated static func offered(_ plan: UninstallPlan, _ ignore: IgnoreList) -> UninstallPlan { plan.offered(ignore) }

    /// What the last look found for one list and one plan: ticking does not look at the disk again.
    private var looked: (list: IgnoreList, paths: [String], now: IgnoreList)?

    /// The ignore list for everything the uninstall could take, and the plan without what it covers. Off the main
    /// actor. `fresh`, right before a move, trusts nothing seen earlier.
    private func look(_ plan: UninstallPlan, fresh: Bool = false) async -> (ignore: IgnoreList, offered: UninstallPlan) {
        let services = services, known = fresh ? nil : looked
        let paths = [plan.app.path] + plan.leftovers.map(\.path)
        let (seen, offered) = await Background.run { () -> ((list: IgnoreList, paths: [String], now: IgnoreList), UninstallPlan) in
            let list = services.ignore.list()
            if let known, known.list == list, known.paths == paths { return (known, Self.offered(plan, known.now)) }
            let now = services.resolved(list, at: paths)
            return ((list, paths, now), Self.offered(plan, now))
        }
        looked = seen
        return (seen.now, offered)
    }

    func planSelected() async {
        guard let app = selectedApp else {
            plan = nil
            removal = nil
            return
        }
        if plan?.app.id == app.id { return }
        plan = nil
        removal = nil
        answered = false
        // A Trash path can be planned twice for two different apps: only the newest request may land.
        planRequest += 1
        let request = planRequest
        let next = await services.uninstaller.plan(for: app)
        let offered = await look(next).offered
        guard selected == app.id, request == planRequest else { return }
        whole = next
        plan = offered
        ticked = Set(offered.leftovers.filter(\.preselected).map(\.id))
        await planRemoval()
    }

    /// Quitting an app lifts its refusal, and the note that asked for it: both are asked for again. A tick stays, and
    /// nothing new is ticked. An app of another account stays so whatever the user quits: it is not asked about again.
    func lookAgain() async {
        // Another account's app stays whatever the user quits.
        guard let refusal = appRefusal, refusal.reason != Refusal.notYours else { return }
        await planAgain()
    }

    /// After the user quit the app from its page: the note that asked for it, and any refusal, are asked for again.
    func quitApp() async {
        guard appRefusal?.reason != Refusal.notYours else { return }
        await planAgain()
    }

    private func planAgain() async {
        guard !working, let app = selectedApp else { return }
        planRequest += 1
        let request = planRequest
        let next = await services.uninstaller.plan(for: app)
        let offered = await look(next).offered
        guard selected == app.id, request == planRequest, !working else { return }
        whole = next
        plan = offered
        ticked.formIntersection(offered.leftovers.map(\.id))
        await planRemoval()
    }

    func set(_ leftover: Leftover, ticked on: Bool) {
        guard offers, isOffered(leftover) else { return }
        if on && !leftover.preselected && !ticked.contains(leftover.id) {
            pendingHeld = leftover
            return
        }
        if on { ticked.insert(leftover.id) } else { ticked.remove(leftover.id) }
        replan()
    }

    func confirmHeld() {
        guard let held = pendingHeld else { return }
        pendingHeld = nil
        guard offers, isOffered(held) else { return }
        ticked.insert(held.id)
        replan()
    }

    /// Ticks one held-back leftover the user agreed to in a list, without asking again for each.
    func tickConfirmed(_ leftover: Leftover) {
        guard offers, isOffered(leftover) else { return }
        ticked.insert(leftover.id)
        replan()
    }

    private func isOffered(_ leftover: Leftover) -> Bool { plan?.leftovers.contains { $0.id == leftover.id } == true }

    /// The ignore list changed: what it covers now is kept, what it no longer covers can be ticked again.
    func ignoresChanged() { if plan != nil, !working { replan() } }

    private func replan() {
        planning?.cancel()
        removal = nil
        planning = Task { await planRemoval() }
    }

    /// Asks the remover what the current ticks would move. Measuring takes a moment, so it runs off the main actor.
    func planRemoval() async {
        guard let app = plan?.app, let whole else { return }
        // A refusal stays on screen until the next answer: it moves nothing, and would only flicker.
        if appRefusal == nil { removal = nil }
        let (ignore, plan) = await look(whole)
        guard !Task.isCancelled, self.plan?.app.id == app.id, whole.app.id == app.id else { return }
        self.plan = plan
        ticked.formIntersection(plan.leftovers.map(\.id))
        let picked = ticked
        let remover = services.uninstallRemover
        // Waits while a clean or an uninstall is between its plan and its move: this plan would cancel theirs.
        let next = await removals.exclusive {
            await Background.run { Self.removalPlan(plan, picked: picked, remover: remover, ignore: ignore) }
        }
        guard !Task.isCancelled, self.plan?.app.id == plan.app.id, ticked == picked else { return }
        removal = next
        isHidden = plan.appRefusal(ignore, folders: remover.trashFolders) != nil
        answered = true
        if appRefusal != nil { pendingHeld = nil }
    }

    /// Plans again right before moving (the remover runs only its newest plan) and moves only what the
    /// shown plan held: an item the remover kept back on screen never goes because its holder quit since.
    /// All or nothing for the app: if the bundle stays, at plan time or at the move itself, nothing else goes.
    func uninstall() async {
        guard let plan, let shown = removal, !working else { return }
        working = true
        defer { working = false }
        let picked = ticked
        let remover = services.uninstallRemover
        let uninstaller = services.uninstaller
        let appPath = plan.app.path
        permissions[plan.app.id] = nil
        permissionNote = nil
        do {
            let trashed = isTrashed(plan.app)
            let check = trashedAppCheck, readID = trashedBundleID, planned = plan.app.bundleID
            let outcome = try await removals.exclusive {
                try await remover.uninstall(
                    app: appPath, trashed: trashed, shown: shown,
                    plan: { @MainActor in
                        // The ignore list as it is now: something may have been added while the question was open.
                        let ignore = await self.look(plan, fresh: true).ignore
                        return await Background.run { Self.removalPlan(plan, picked: picked, remover: remover, ignore: ignore) }
                    },
                    recheck: { await uninstaller.recheck(plan, picked: $0) },
                    beforeMove: { @MainActor going in
                        if trashed {
                            let why = await Background.run { () -> String? in
                                if let why = check(appPath) { return why }
                                // The plan was made for one app; the bundle at this Trash path must still be that app.
                                let same = readID(appPath) == planned && !planned.isEmpty
                                return same ? nil : "a different app is at that place in the Trash now"
                            }
                            if let why { throw HelperError("Nothing moved: \(why).") }
                        }
                        // Right before the move: once the app is in the Trash, macOS no longer finds it to reset. Only when the app goes.
                        if !trashed, going.items.contains(where: { $0.path == appPath }) {
                            let privacy = self.services.privacy, app = plan.app
                            self.permissions[app.id] = await Background.run { privacy.reset(app) }
                        }
                        self.removal = going
                    })
            }
            if !outcome.stranded.isEmpty { stranded[plan.app.id] = outcome.stranded }
            removed[plan.app.id] = outcome.record
            if !outcome.record.moved.isEmpty {
                if !soundSuppressed { services.sounds.play(.uninstalled) }
                services.analytics.track(.appUninstalled)
            }
        } catch {
            failure = error.localizedDescription
        }
        await removals.journalChanged()
        // The question said the permissions go with the app: say so when that did not happen, after any error.
        // Kept in `permissionNote`, out of `failure`: a batch shows every app's note, not one app's.
        let outcome = permissions[plan.app.id]
        let appWent = removed[plan.app.id]?.moved.contains { $0.original == appPath } == true
        permissionNote = UninstallWords.permissionsAfter(
            app: plan.app.name, reset: outcome == .reset, failed: outcome == .failed, appWent: appWent,
            timedOut: outcome == .timedOut)
    }

    /// Puts back what the uninstall moved, through the remover's history like any other removal.
    func undo(_ appID: InstalledApp.ID) async {
        guard let record = removed[appID], !working else { return }
        working = true
        defer { working = false }
        do {
            undone[appID] = try await removals.undo(record.id, with: services.uninstallRemover)
        } catch {
            failure = error.localizedDescription
        }
        await removals.journalChanged()
    }
}
