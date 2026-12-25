import CleanKit
import Foundation
import Testing
import Uninstall

@testable import ClmApp

/// One app with two sure leftovers; the recheck right before the move says the cache is no longer the app's.
private struct Rechecking: Uninstaller {
    static let app = InstalledApp(bundleID: "x.ant", name: "Ant", path: "/Applications/Ant.app", version: "1", bytes: 10, cask: nil)
    static let cache = "/h/Library/Caches/Ant"
    static let prefs = "/h/Library/Preferences/x.ant.plist"
    func installedApps() async -> [InstalledApp] { [Self.app] }
    func plan(for app: InstalledApp) async -> UninstallPlan {
        let rows = [Self.cache, Self.prefs].map {
            Leftover(path: $0, bytes: 5, confidence: .certain, reason: "named after it", preselected: true)
        }
        return UninstallPlan(app: app, leftovers: rows, notes: [])
    }
    func orphans() async -> [Leftover] { [] }
    func recheck(_ plan: UninstallPlan, picked: Set<String>) async -> [Refusal] {
        picked.contains(Self.cache) ? [Refusal(path: Self.cache, reason: "it no longer matches Ant")] : []
    }
}

@MainActor @Test func aLeftoverTheRecheckRefusesStaysAndIsSaidToStay() async {
    let remover = FakeRemover()
    let app = layoutApp(.fakes(remover: remover, uninstaller: Rechecking()))
    await app.uninstall.load()
    let ant = try! #require(app.uninstall.apps.first)
    app.batch.toggle(ant)
    await whenObserved { app.batch.ready }
    #expect(app.batch.ready)
    #expect(Set(app.batch.going.map(\.path)) == [Rechecking.app.path, Rechecking.cache, Rechecking.prefs])

    await app.batch.remove(Set(app.batch.going.map(\.path)))
    let moved = remover.history().flatMap(\.moved).map(\.original)
    #expect(Set(moved) == [Rechecking.app.path, Rechecking.prefs])
    #expect(
        app.batch.sessions[ant.id]?.removal?.refused.contains { $0.path == Rechecking.cache && $0.reason == "it no longer matches Ant" }
            == true)
}

/// Uninstalling the app resets its privacy permissions once, before it moves (macOS no longer finds an app in the
/// Trash); Undo does not run it again.
@MainActor @Test func uninstallingTheAppResetsItsPrivacyPermissions() async {
    let calls = PrivacyCalls()
    let remover = FakeRemover()
    var services = Services.fakes(remover: remover, uninstaller: Rechecking())
    services.privacy = PrivacyGrants(
        runner: CommandRunner { argv, _ in
            guard argv.dropFirst().first == "reset" else { return CommandResult(status: 0, output: "granted:\nCamera\n") }
            // Nothing has moved yet.
            calls.add(argv + (remover.history().isEmpty ? [] : ["after the move"]))
            return CommandResult(status: 0, output: "")
        }, registered: { _ in [] }, own: nil)
    let app = layoutApp(services)
    await app.uninstall.load()
    let ant = try! #require(app.uninstall.apps.first)
    app.batch.toggle(ant)
    for _ in 0..<300 where !app.batch.ready { try? await Task.sleep(for: .milliseconds(10)) }
    await app.batch.remove(Set(app.batch.going.map(\.path)))

    #expect(calls.all == [["/usr/bin/tccutil", "reset", "All", "x.ant"]])
    #expect(app.batch.sessions[ant.id]?.permissions[ant.id] == .reset)

    await app.batch.undo(ant.id)
    #expect(calls.all.count == 1)
}

private final class PrivacyCalls: @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [[String]] = []
    var all: [[String]] { lock.withLock { seen } }
    func add(_ argv: [String]) { lock.withLock { seen.append(argv) } }
}

/// A remover whose move fails: the app stays where it is.
private struct FailingMove: Remover {
    let inner = FakeRemover()
    func plan(_ items: [Item], maxTier: Tier, picked: Set<String>) -> RemovalPlan { inner.plan(items, maxTier: maxTier, picked: picked) }
    func execute(_ plan: RemovalPlan) async throws -> RemovalRecord { throw HelperError("The Trash said no.") }
    func undo(_ recordID: String) async throws -> UndoResult { try await inner.undo(recordID) }
    func history() -> [RemovalRecord] { [] }
}

@MainActor private func uninstallAnt(remover: any Remover, reset status: Int32) async -> UninstallModel? {
    var services = Services.fakes(remover: remover, uninstaller: Rechecking())
    services.privacy = PrivacyGrants(
        runner: CommandRunner { argv, _ in
            CommandResult(status: argv.dropFirst().first == "list" ? 0 : status, output: "granted:\nCamera\n")
        },
        registered: { _ in [] }, own: nil)
    let app = layoutApp(services)
    await app.uninstall.load()
    let ant = try! #require(app.uninstall.apps.first)
    app.batch.toggle(ant)
    for _ in 0..<300 where !app.batch.ready { try? await Task.sleep(for: .milliseconds(10)) }
    await app.batch.remove(Set(app.batch.going.map(\.path)))
    return app.batch.sessions[ant.id]
}

/// The permissions went but the app stayed: the error says both, the permissions in their own note.
@MainActor @Test func anAppThatStaysAfterItsResetIsSaidToHaveLostItsPermissions() async {
    let session = await uninstallAnt(remover: FailingMove(), reset: 0)
    #expect(session?.permissions[Rechecking.app.id] == .reset)
    #expect(session?.failure?.contains("The Trash said no.") == true)
    #expect(session?.failure?.contains("privacy permissions") != true)
    #expect(session?.permissionNote?.contains("Ant stayed where it is, but its privacy permissions were already removed") == true)
}

/// The app went but tccutil said no: the question promised otherwise, so the user is told.
@MainActor @Test func aResetThatFailedIsSaid() async {
    let session = await uninstallAnt(remover: FakeRemover(), reset: 1)
    #expect(session?.permissions[Rechecking.app.id] == .failed)
    #expect(session?.failure?.contains("privacy permissions") != true)
    #expect(session?.permissionNote?.contains("Ant is in the Trash, but its privacy permissions couldn't be removed") == true)
}

/// Every tccutil call, list included, so "not even asked" can be said.
private func recordingGrants(_ calls: PrivacyCalls) -> PrivacyGrants {
    PrivacyGrants(
        runner: CommandRunner { argv, _ in
            calls.add(argv)
            return CommandResult(status: 0, output: "granted:\nCamera\n")
        }, registered: { _ in [] }, running: { [] }, own: nil)
}

private struct OneApp: Uninstaller {
    let app: InstalledApp
    func installedApps() async -> [InstalledApp] { [app] }
    func plan(for app: InstalledApp) async -> UninstallPlan {
        UninstallPlan(
            app: app,
            leftovers: [Leftover(path: Rechecking.cache, bytes: 5, confidence: .certain, reason: "named after it", preselected: true)],
            notes: [])
    }
    func orphans() async -> [Leftover] { [] }
    func recheck(_ plan: UninstallPlan, picked: Set<String>) async -> [Refusal] { [] }
}

/// The app is already inside one of the remover's Trash folders: only its leftovers go, and tccutil is never asked.
/// The folder is not called `.Trash`, so only the model's own guard stands between the app and a reset.
@MainActor @Test func aTrashedAppInTheRemoversFoldersKeepsItsPermissionsUntried() async {
    let calls = PrivacyCalls()
    let trashed = InstalledApp(bundleID: "x.ant", name: "Ant", path: "/h/Bin/Ant.app", version: "1", bytes: 10, cask: nil)
    var services = Services.fakes(
        remover: FakeRemover(trashFolders: ["/h/Bin"]), uninstaller: OneApp(app: trashed))
    services.privacy = recordingGrants(calls)
    let model = UninstallModel(services: services, removals: Removals())
    model.trashedAppCheck = { _ in nil }
    model.trashedBundleID = { _ in "x.ant" }
    await model.load()
    await model.planSelected()
    #expect(model.isTrashed(trashed))
    await model.uninstall()
    #expect(model.removed[trashed.id]?.moved.map(\.original) == [Rechecking.cache])
    #expect(calls.all.isEmpty)
    #expect(model.permissions.isEmpty)
    #expect(model.permissionNote == nil)
}

/// The app's own item is refused, so nothing goes: tccutil is never asked, and no permission entry appears.
@MainActor @Test func aRefusedAppBundleIsNeverReset() async {
    let calls = PrivacyCalls()
    var services = Services.fakes(
        remover: FakeRemover(stays: [Rechecking.app.path: "owned by root"]), uninstaller: Rechecking())
    services.privacy = recordingGrants(calls)
    let model = UninstallModel(services: services, removals: Removals())
    await model.load()
    await model.planSelected()
    #expect(model.appRefusal?.reason == "owned by root")
    await model.uninstall()
    #expect(model.removed[Rechecking.app.id]?.moved.isEmpty == true)
    #expect(calls.all.isEmpty)
    #expect(model.permissions.isEmpty)
    #expect(model.permissionNote == nil)
}

private struct TwoApps: Uninstaller {
    static let ant = InstalledApp(bundleID: "x.ant", name: "Ant", path: "/Applications/Ant.app", version: "1", bytes: 10, cask: nil)
    static let bee = InstalledApp(bundleID: "x.bee", name: "Bee", path: "/Applications/Bee.app", version: "1", bytes: 10, cask: nil)
    func installedApps() async -> [InstalledApp] { [Self.ant, Self.bee] }
    func plan(for app: InstalledApp) async -> UninstallPlan {
        UninstallPlan(
            app: app,
            leftovers: [
                Leftover(path: "/h/Library/Caches/\(app.name)", bytes: 5, confidence: .certain, reason: "named after it", preselected: true)
            ],
            notes: [])
    }
    func orphans() async -> [Leftover] { [] }
    func recheck(_ plan: UninstallPlan, picked: Set<String>) async -> [Refusal] { [] }
}

/// Two apps in one batch, both resets refused by tccutil: the batch failure carries both notes, by name,
/// after the first failure; neither session's own failure carries its permissions line.
@MainActor @Test func aBatchShowsEveryAppsPermissionsNote() async {
    var services = Services.fakes(remover: FakeRemover(), uninstaller: TwoApps())
    services.privacy = PrivacyGrants(
        runner: CommandRunner { argv, _ in
            CommandResult(status: argv.dropFirst().first == "list" ? 0 : 1, output: "granted:\nCamera\n")
        }, registered: { _ in [] }, own: nil)
    let app = layoutApp(services)
    await app.uninstall.load()
    for ant in app.uninstall.apps { app.batch.toggle(ant) }
    for _ in 0..<300 where !app.batch.ready { try? await Task.sleep(for: .milliseconds(10)) }
    #expect(app.batch.ready)
    await app.batch.remove(Set(app.batch.going.map(\.path)))

    let failure = try! #require(app.batch.failure)
    let antLine = "Ant is in the Trash, but its privacy permissions couldn't be removed"
    let beeLine = "Bee is in the Trash, but its privacy permissions couldn't be removed"
    #expect(failure.contains(antLine))
    #expect(failure.contains(beeLine))
    if let antRange = failure.range(of: antLine), let beeRange = failure.range(of: beeLine) {
        #expect(antRange.lowerBound < beeRange.lowerBound)
    }
    for id in [TwoApps.ant.id, TwoApps.bee.id] {
        let session = try! #require(app.batch.sessions[id])
        #expect(session.failure?.contains("privacy permissions") != true)
        #expect(session.permissionNote?.contains("privacy permissions couldn't be removed") == true)
    }
}

/// A reset that times out: the note says the permissions may not have been removed, not that they failed.
@MainActor @Test func aTimedOutResetIsSaidMayNotHaveBeenRemoved() async {
    var services = Services.fakes(remover: FakeRemover(), uninstaller: Rechecking())
    services.privacy = PrivacyGrants(
        runner: CommandRunner { argv, _ in
            argv.dropFirst().first == "list" ? CommandResult(status: 0, output: "granted:\nCamera\n") : nil
        }, registered: { _ in [] }, own: nil)
    let app = layoutApp(services)
    await app.uninstall.load()
    let ant = try! #require(app.uninstall.apps.first)
    app.batch.toggle(ant)
    for _ in 0..<300 where !app.batch.ready { try? await Task.sleep(for: .milliseconds(10)) }
    await app.batch.remove(Set(app.batch.going.map(\.path)))
    let session = try! #require(app.batch.sessions[ant.id])
    #expect(session.permissions[ant.id] == .timedOut)
    #expect(session.permissionNote?.contains("may not have been removed") == true)
    #expect(app.batch.failure?.contains("may not have been removed") == true)
}

/// The question's count: an open app is not promised a reset, a closed one is.
@MainActor @Test func resetsPermissionsCountsOnlyClosedAppsThatHoldAny() async {
    let calls = PrivacyCalls()
    var services = Services.fakes(remover: FakeRemover(), uninstaller: TwoApps())
    services.privacy = PrivacyGrants(
        runner: CommandRunner { argv, _ in
            calls.add(argv + [Thread.isMainThread ? "main" : "background"])
            return CommandResult(status: 0, output: "granted:\nCamera\n")
        },
        registered: { _ in [] }, running: { ["/Applications/Bee.app/Contents/MacOS/Bee"] }, own: nil)
    let model = UninstallModel(services: services, removals: Removals())
    #expect(await model.resetsPermissions([TwoApps.ant, TwoApps.bee]) == 1)
    #expect(await model.resetsPermissions([TwoApps.ant]) == 1)
    #expect(await model.resetsPermissions([TwoApps.bee]) == 0)
    // LaunchServices and tccutil were asked off the main actor, never on it.
    #expect(!calls.all.isEmpty)
    #expect(calls.all.allSatisfy { $0.last == "background" })
}
