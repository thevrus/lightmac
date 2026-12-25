// The menu bar helper against fakes: thresholds, refresh scheduling on an injected clock, and no clean
// from any menu path. Nothing here touches the disk, posts a banner or registers a login item.
import Foundation
import Testing

@testable import CleanKit
@testable import ClmApp

private let gb: UInt64 = 1_000_000_000

private func report(_ bytes: UInt64, tier: Tier = .cold, at date: Date = Date(timeIntervalSince1970: 0)) -> Report {
    var m = Measure()
    m.bytes = bytes
    let item = Item(
        path: "/c", rule: "t", name: "c", group: "caches", bucket: "caches", cost: .redownload, tier: tier, reasons: [], rebuild: nil,
        measure: m)
    return Report(scannedAt: Int64(date.timeIntervalSince1970), seconds: 0, items: [item])
}

/// The Mac the helper sees, every part settable.
private final class World: @unchecked Sendable {
    let lock = NSLock()
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    var power = PowerState(onAdapter: true, batteryPercent: nil)
    var disk = DiskSpace(free: 400 * gb, total: 1000 * gb)
    var trash: UInt64? = 0
    var scanBytes: UInt64 = 5 * gb
    var scanIsFull = false
    var scans: [Bool] = []
    var posted: [NudgeNote] = []
    var permissionAsks = 0
    var permission = true
    var otherCopy: Set<String> = []
    var ours: Set<String> = []
    var trashReads = 0
    var onSettle: (@Sendable () -> Void)?
    /// Runs while macOS shows its permission question.
    var whileAsking: (@MainActor @Sendable () async -> Void)?

    func advance(hours: Double) { lock.withLock { now = now.addingTimeInterval(hours * 3600) } }
    /// Free space on a 1000 GB disk: low under 100 GB.
    func free(_ bytes: UInt64) { lock.withLock { disk = DiskSpace(free: bytes, total: 1000 * gb) } }
    /// The disk recovers, is seen to, and fills up again: a new low-disk episode.
    @MainActor func newEpisode(_ helper: KeepCleanModel) async {
        free(400 * gb)
        await helper.evaluateNudges()
        free(10 * gb)
    }
}

private struct WorldNotifier: Notifier {
    let world: World
    func requestPermission() async -> Bool {
        await world.whileAsking?()
        return world.lock.withLock {
            world.permissionAsks += 1
            return world.permission
        }
    }
    func post(_ note: NudgeNote) async { world.lock.withLock { world.posted.append(note) } }
}

private func environment(_ w: World) -> HelperEnvironment {
    HelperEnvironment(
        now: { w.lock.withLock { w.now } },
        power: { w.lock.withLock { w.power } },
        disk: { w.lock.withLock { w.disk } },
        trashBytes: {
            w.lock.withLock {
                w.trashReads += 1
                return w.trash
            }
        },
        backgroundScan: {
            w.lock.withLock {
                w.scans.append(w.scanIsFull)
                return w.scanIsFull ? nil : report(w.scanBytes, at: w.now)
            }
        },
        notifier: WorldNotifier(world: w),
        loginItem: MemoryLoginItem(),
        otherCopyInstalled: { p in w.lock.withLock { w.otherCopy.contains(p) } },
        movedByClmfm: { p in w.lock.withLock { w.ours.contains(p) } },
        settle: { w.lock.withLock { w.onSettle }?() })
}

@MainActor private func freshSettings() -> HelperSettings {
    HelperSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-helper-tests"))!)
}

/// A user who turned every notification on in Settings (they are all off on a fresh install).
@MainActor private func noisySettings() -> HelperSettings {
    let s = freshSettings()
    s.weeklyNudge = true
    s.lowDiskNudge = true
    s.leftoversBanner = true
    return s
}

@MainActor private func helper(_ w: World, settings: HelperSettings? = nil) -> KeepCleanModel {
    KeepCleanModel(settings: settings ?? noisySettings(), env: environment(w))
}

// MARK: - Defaults

@MainActor @Test func defaultsAreQuiet() {
    let s = freshSettings()
    #expect(s.menuBarShown)
    // Every notification is off until the user turns it on.
    #expect(!s.weeklyNudge)
    #expect(s.weeklyThreshold == 2 * gb)
    #expect(!s.lowDiskNudge)
    #expect(s.trashThreshold == nil)
    #expect(!s.leftoversBanner)
    for nudge in Nudge.allCases { #expect(!s.isOn(nudge)) }
    // The quiet menu row for a trashed app stays.
    #expect(s.offerLeftovers)
    #expect(!s.loginAsked)
}

// MARK: - Refresh scheduling

@MainActor @Test func refreshesAtMostEverySixHours() async {
    let w = World()
    let h = helper(w)
    await h.tick()
    #expect(w.scans.count == 1)
    w.advance(hours: 5.9)
    await h.tick()
    #expect(w.scans.count == 1)
    w.advance(hours: 0.2)
    await h.tick()
    #expect(w.scans.count == 2)
}

/// The menu's number is what Clean would tick: recently used caches too, nothing held, Xcode's only while it is closed.
@MainActor @Test func theMenuCountsWhatCleanTicks() {
    let h = helper(World())
    func cache(_ name: String, _ tier: Tier, bucket: String = "caches") -> Item {
        var m = Measure()
        m.bytes = gb
        return Item(
            path: Paths.home + "/" + name, rule: "r", name: name, group: "", bucket: bucket, cost: .rebuild, tier: tier, reasons: [],
            rebuild: "the next build", measure: m)
    }
    var held = cache("held", .warm)
    held.projectHold = .unchecked
    let items = [cache("old", .cold), cache("recent", .warm), held, cache("dd", .warm, bucket: "xcode"), cache("mine", .review)]
    h.adopt(Report(scannedAt: 1, seconds: 0, items: items))
    #expect(h.reclaimable == 3 * gb)
    h.xcodeIsOpen = { true }
    h.adopt(Report(scannedAt: 1, seconds: 0, items: items))
    #expect(h.reclaimable == 2 * gb)
}

/// Only a clean whose page showed the day expires; turned off, nothing already moved does.
@MainActor @Test func onlyRemovalsThatShowedTheirDateExpire() throws {
    let defaults = try #require(UserDefaults(suiteName: testSuite("clmfm-expiry-tests")))
    let settings = AppSettings(defaults: defaults)
    func record(_ id: String) -> RemovalRecord {
        RemovalRecord(id: id, date: Date(), moved: [MovedItem(original: "/a", trashed: "/t/a", bytes: 1)], refused: [])
    }
    let shown = record("shown")
    settings.willExpire(shown)
    #expect(settings.leavesTrash(shown) == shown.date.addingTimeInterval(7 * 86_400))
    #expect(settings.leavesTrash(record("uninstall")) == nil)
    #expect(AppSettings(defaults: defaults).expiring == ["shown"], "a later launch still knows")
    settings.expireMoved = false
    settings.expireMoved = true
    #expect(settings.leavesTrash(shown) == nil && AppSettings(defaults: defaults).expiring.isEmpty)
}

@MainActor @Test func aScanInTheWindowCountsAsARefresh() async {
    let w = World()
    let h = helper(w)
    h.adopt(report(3 * gb))
    w.advance(hours: 1)
    await h.tick()
    #expect(w.scans.isEmpty)
    #expect(h.reclaimable == 3 * gb)
}

@MainActor @Test func refreshesOnlyOnAdapterOrAboveHalfBattery() async {
    let w = World()
    w.power = PowerState(onAdapter: false, batteryPercent: 50)
    let h = helper(w)
    await h.tick()
    #expect(w.scans.isEmpty)
    w.power = PowerState(onAdapter: false, batteryPercent: 51)
    await h.tick()
    #expect(w.scans.count == 1)
    w.advance(hours: 7)
    w.power = PowerState(onAdapter: true, batteryPercent: 10)
    await h.tick()
    #expect(w.scans.count == 2)
}

@MainActor @Test func noBackgroundScanWhileTheWindowIsBusy() async {
    let w = World()
    let h = helper(w)
    h.isBusy = { true }
    await h.tick()
    #expect(w.scans.isEmpty)
}

@MainActor @Test func aRefreshThatNeedsAFullWalkChangesNothingAndWaitsADay() async {
    let w = World()
    w.scanIsFull = true  // no index yet, or one the engine could not trust
    let h = helper(w)
    await h.tick()
    #expect(h.reclaimable == nil)
    for _ in 0..<3 {
        w.advance(hours: 6)
        await h.tick()
    }
    #expect(w.scans.count == 1)  // 6, 12, 18 h: backing off
    w.advance(hours: 6)
    await h.tick()
    #expect(w.scans.count == 2)
}

@MainActor @Test func noBackgroundScanInLowPowerMode() async {
    let w = World()
    w.power = PowerState(onAdapter: true, batteryPercent: 90, lowPowerMode: true)
    let h = helper(w)
    await h.tick()
    #expect(w.scans.isEmpty)
}

// MARK: - Nudges

@MainActor @Test func weeklyNudgeOnlyAboveTheThresholdAndOnlyWeekly() async {
    let w = World()
    w.scanBytes = 1 * gb
    let h = helper(w)
    await h.tick()
    w.advance(hours: 24 * 7)
    await h.tick()
    #expect(w.posted.isEmpty)  // 1.0 GB is below the 2.0 GB default

    w.scanBytes = 3 * gb
    w.advance(hours: 6)
    await h.tick()
    #expect(w.posted.map(\.nudge) == [.weekly])
    #expect(w.posted[0].title == "3.0 GB can go safely")
    h.opened(.weekly)

    w.advance(hours: 24 * 6)
    await h.tick()
    #expect(w.posted.count == 1)
    w.advance(hours: 24)
    await h.tick()
    #expect(w.posted.count == 2)
}

@Test func lowDiskBelowTenPercentOrTwentyGB() {
    #expect(!DiskSpace(free: 100 * gb, total: 500 * gb).isLow)  // 20%
    #expect(DiskSpace(free: 40 * gb, total: 500 * gb).isLow)  // 8%
    #expect(DiskSpace(free: 15 * gb, total: 100 * gb).isLow)  // 15%, but under 20.0 GB
    #expect(!DiskSpace(free: 21 * gb, total: 100 * gb).isLow)
}

@MainActor @Test func lowDiskWarnsOnceUntilTheDiskHasRecovered() async {
    let w = World()
    w.free(12 * gb)
    w.scanBytes = 8_400_000_000
    let s = noisySettings()
    s.weeklyNudge = false
    let h = helper(w, settings: s)
    await h.tick()
    #expect(w.posted.map(\.nudge) == [.lowDisk])
    #expect(w.posted.first?.body == "12.0 GB left. 8.4 GB can go safely.")
    h.opened(.lowDisk)
    for _ in 0..<10 {
        w.advance(hours: 24)
        await h.tick()
    }
    #expect(w.posted.count == 1, "days go by in the same episode")

    // A relaunch is the same episode.
    let relaunched = helper(w, settings: s)
    await relaunched.tick()
    #expect(w.posted.count == 1)

    // Hovering around the line is too.
    for free in [101, 99, 119, 95] as [UInt64] {
        w.free(free * gb)
        await relaunched.tick()
    }
    #expect(w.posted.count == 1)

    // Recovered, then low again: a new episode, also when the recovery was seen by an earlier launch.
    w.free(120 * gb)
    await relaunched.tick()
    #expect(w.posted.count == 1)
    w.free(99 * gb)
    await helper(w, settings: s).tick()
    #expect(w.posted.map(\.nudge) == [.lowDisk, .lowDisk])
}

/// On a small disk the 20 GB line counts, and recovered is 25 GB.
@MainActor @Test func aSmallDiskHasRecoveredAt25GB() async {
    let w = World()
    let s = noisySettings()
    let h = helper(w, settings: s)
    for (free, posts) in [(15, 1), (24, 1), (15, 1), (25, 1), (15, 2)] as [(UInt64, Int)] {
        w.disk = DiskSpace(free: free * gb, total: 100 * gb)
        await h.evaluateNudges()
        #expect(w.posted.count == posts)
    }
}

@MainActor @Test func lowDiskSaysNoNumberItDoesNotKnow() async {
    // (what the scan found, hours since it)
    for (found, age) in [(nil, 0), (0, 0), (8 * gb, 24)] as [(UInt64?, Double)] {
        let w = World()
        w.free(12 * gb)
        let h = helper(w)
        if let found { h.adopt(report(found, at: w.now)) }
        w.advance(hours: age)
        await h.evaluateNudges()
        #expect(w.posted.map(\.body) == ["12.0 GB left. Open LightMac to free some space."])
    }
}

@MainActor @Test func aLowDiskWarningNobodyCouldSeeIsStillOwed() async {
    let w = World()
    w.permission = false
    w.free(12 * gb)
    let h = helper(w)
    await h.evaluateNudges()
    #expect(w.posted.isEmpty)
    w.permission = true
    await h.evaluateNudges()
    await h.evaluateNudges()
    #expect(w.posted.map(\.nudge) == [.lowDisk])
}

@MainActor @Test func quittingAtThePermissionQuestionKeepsTheLowDiskWarningOwed() async {
    let w = World()
    w.free(12 * gb)
    let s = noisySettings()
    // The first launch never gets past the question; the next one, with the same settings, is allowed to post.
    w.whileAsking = {
        w.whileAsking = nil
        await helper(w, settings: s).evaluateNudges()
        w.permission = false
    }
    await helper(w, settings: s).evaluateNudges()
    #expect(w.posted.map(\.nudge) == [.lowDisk])
}

@MainActor @Test func trashNudgeOffUntilTheUserSetsASize() async {
    let w = World()
    w.trash = 80 * gb
    let s = freshSettings()
    let h = helper(w, settings: s)
    await h.tick()
    #expect(w.posted.isEmpty)
    s.trashThreshold = 50 * gb
    await h.evaluateNudges()
    #expect(w.posted.map(\.nudge) == [.trash])
}

@MainActor @Test func aNudgeIgnoredTwiceTurnsItselfOffAndSaysSoOnce() async {
    let w = World()
    w.disk = DiskSpace(free: 10 * gb, total: 1000 * gb)
    let s = noisySettings()
    let h = helper(w, settings: s)
    await h.tick()  // 1st, ignored
    await w.newEpisode(h)
    await h.tick()  // 2nd, ignored
    await w.newEpisode(h)
    await h.tick()  // instead of a 3rd: the note that they are off
    #expect(w.posted.count == 3)
    #expect(w.posted.last?.isFinal == true)
    #expect(w.posted.last?.title == "No more low disk warnings")
    #expect(!s.lowDiskNudge)
    await w.newEpisode(h)
    await h.tick()
    #expect(w.posted.count == 3)  // said once, then silent
}

@MainActor @Test func openingANudgeResetsTheIgnoreCount() async {
    let w = World()
    w.disk = DiskSpace(free: 10 * gb, total: 1000 * gb)
    let s = noisySettings()
    let h = helper(w, settings: s)
    for _ in 0..<4 {
        await h.tick()
        h.opened(.lowDisk)
        await w.newEpisode(h)
    }
    #expect(w.posted.count == 4)
    #expect(w.posted.allSatisfy { !$0.isFinal })
    #expect(s.lowDiskNudge)
}

// MARK: - Apps dragged to the Trash

@MainActor @Test func trashedAppIsAnOfferOnlyWhenTheSettingIsOn() async {
    let w = World()
    let s = noisySettings()
    let h = helper(w, settings: s)
    await h.appsTrashed(["/Users/u/.Trash/Slack.app"])
    #expect(h.trashedApps == ["/Users/u/.Trash/Slack.app"])
    #expect(w.posted.first?.path == "/Users/u/.Trash/Slack.app")
    await h.appsTrashed(["/Users/u/.Trash/Slack.app"])
    #expect(w.posted.count == 1)

    s.offerLeftovers = false
    await h.appsTrashed(["/Users/u/.Trash/Zoom.app"])
    #expect(h.trashedApps.count == 1)
    #expect(w.posted.count == 1)
}

@MainActor @Test func trashWatcherReportsOnlyAppBundles() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clmfm-trash-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir.appendingPathComponent("Slack.app"), withIntermediateDirectories: true)
    try Data().write(to: dir.appendingPathComponent("notes.txt"))
    defer { try? FileManager.default.removeItem(at: dir) }
    #expect(TrashWatcher.apps(in: dir.path) == ["Slack.app"])
    #expect(TrashWatcher.apps(in: dir.path + "/missing") == nil)
}

// MARK: - Launch at login

@MainActor @Test func askOnceAfterTheFirstCleanNoMeansNever() {
    let w = World()
    let s = freshSettings()
    let h = helper(w, settings: s)
    #expect(!h.askingLogin)
    h.cleanSucceeded()
    #expect(h.askingLogin)
    h.answerLogin(false)
    #expect(!h.askingLogin)
    #expect(!h.opensAtLogin)
    h.cleanSucceeded()
    #expect(!h.askingLogin)
    #expect(s.loginAsked)
}

@MainActor @Test func yesOpensAtLoginAndShowsTheMenuBar() {
    let w = World()
    let s = freshSettings()
    s.menuBarShown = false
    let h = helper(w, settings: s)
    h.cleanSucceeded()
    h.answerLogin(true)
    #expect(h.opensAtLogin)
    #expect(s.menuBarShown)
    h.cleanSucceeded()
    #expect(!h.askingLogin)
}

// MARK: - The menu never cleans

private final class CountingRemover: Remover, @unchecked Sendable {
    let lock = NSLock()
    var executes = 0
    func plan(_ items: [Item], maxTier: Tier, picked: Set<String>) -> RemovalPlan {
        RemovalPlan(items: items.filter { $0.tier <= maxTier || picked.contains($0.path) }, refused: [])
    }
    func execute(_ plan: RemovalPlan) async throws -> RemovalRecord {
        lock.withLock { executes += 1 }
        return RemovalRecord(id: "x", date: Date(), moved: [], refused: [])
    }
    func undo(_ recordID: String) async throws -> UndoResult { UndoResult(restored: [], failed: []) }
    func history() -> [RemovalRecord] { [] }
}

@MainActor @Test func noMenuPathCleans() async {
    let remover = CountingRemover()
    let services = Services.fakes(remover: remover)
    let app = AppModel(
        services: services, settings: AppSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-t"))!),
        helperSettings: freshSettings(), helper: environment(World()))
    var opened = 0
    app.openMainWindow = { opened += 1 }
    app.go(.uninstall)

    app.menuCleanNow()
    #expect(app.tab == .clean)
    // "Clean now" with no result starts a read-only scan; let it finish.
    for _ in 0..<200 where !isFound(app.clean.phase) { try? await Task.sleep(for: .milliseconds(10)) }
    #expect(isFound(app.clean.phase))
    app.menuCleanNow()
    app.menuOpen()
    app.openFromNudge(.weekly, path: nil)
    app.openFromNudge(.lowDisk, path: nil)
    #expect(opened == 5)
    #expect(remover.lock.withLock { remover.executes } == 0)
    // The window then shows the result with its own Clean button; the menu left it there.
    #expect(isFound(app.clean.phase))
}

func isFound(_ phase: CleanModel.Phase) -> Bool {
    if case .found = phase { return true }
    return false
}

@MainActor @Test func theWindowScanFeedsTheMenuNumber() async {
    let services = Services.fakes()
    let app = AppModel(
        services: services, settings: AppSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-t"))!),
        helperSettings: freshSettings(), helper: environment(World()))
    #expect(app.keep.reclaimable == nil)
    await app.clean.scan()
    #expect(app.keep.reclaimable != nil)
}

// MARK: - Leftovers of a trashed app

private final class FixedUninstaller: Uninstaller, @unchecked Sendable {
    let leftovers: [Leftover]
    init(_ leftovers: [Leftover]) { self.leftovers = leftovers }
    func installedApps() async -> [InstalledApp] { [] }
    func plan(for app: InstalledApp) async -> UninstallPlan { UninstallPlan(app: app, leftovers: leftovers, notes: []) }
    func orphans() async -> [Leftover] { [] }
    /// Its leftovers are not on disk: nothing to check again before a move.
    func recheck(_ plan: UninstallPlan, picked: Set<String>) async -> [Refusal] { [] }
}

/// Refuses anything in the Trash, as the real remover's protected list does.
private final class TrashGuardRemover: Remover, @unchecked Sendable {
    let lock = NSLock()
    var executed: [RemovalPlan] = []
    var trashFolders: [String] { ["/u/.Trash"] }
    func plan(_ items: [Item], maxTier: Tier, picked: Set<String>) -> RemovalPlan {
        let ok = items.filter { !$0.path.contains("/.Trash/") && ($0.tier <= maxTier || picked.contains($0.path)) }
        let no = items.filter { $0.path.contains("/.Trash/") }.map { Refusal(path: $0.path, reason: "protected") }
        return RemovalPlan(items: ok, refused: no)
    }
    func execute(_ plan: RemovalPlan) async throws -> RemovalRecord {
        lock.withLock { executed.append(plan) }
        return RemovalRecord(
            id: UUID().uuidString, date: Date(),
            moved: plan.items.map { MovedItem(original: $0.path, trashed: "/T" + $0.path, bytes: $0.bytes) },
            refused: plan.refused)
    }
    func undo(_ recordID: String) async throws -> UndoResult { UndoResult(restored: [], failed: []) }
    func history() -> [RemovalRecord] { [] }
}

@MainActor @Test func trashedAppRemovesOnlyItsLeftoversAndOnlyOnThePress() async {
    let left = [
        Leftover(path: "/u/Library/Caches/com.slack", bytes: 300, confidence: .certain, reason: "bundle id", preselected: true),
        Leftover(path: "/u/Library/Maybe", bytes: 50, confidence: .possible, reason: "name", preselected: false),
    ]
    let remover = TrashGuardRemover()
    let model = UninstallModel(services: Services.fakes(remover: remover, uninstaller: FixedUninstaller(left)), removals: Removals())
    model.trashedAppCheck = { _ in nil }
    model.trashedBundleID = { _ in "com.slack" }
    await model.focus(trashedApp: "/u/.Trash/Slack.app")
    #expect(model.selectedApp?.path == "/u/.Trash/Slack.app")
    #expect(model.removal?.items.map(\.path) == ["/u/Library/Caches/com.slack"])
    #expect(model.appRefusal == nil)
    #expect(remover.executed.isEmpty)  // opening the offer moves nothing

    await model.uninstall()
    #expect(remover.executed.count == 1)
    #expect(remover.executed[0].items.map(\.path) == ["/u/Library/Caches/com.slack"])
    #expect(model.removed["/u/.Trash/Slack.app"]?.moved.count == 1)
}

// MARK: - Review fixes

@MainActor @Test func aCleanLowersTheMenuNumberAndUndoRaisesIt() async {
    let w = World()
    let h = helper(w)
    h.adopt(report(10 * gb))
    h.cleaned(4 * gb)
    #expect(h.reclaimable == 6 * gb)
    h.undone(4 * gb)
    #expect(h.reclaimable == 10 * gb)
    h.cleaned(20 * gb)
    #expect(h.reclaimable == 0)
}

@MainActor @Test func nudgesTheUserNeverSawAreNeverCountedAsIgnored() async {
    let w = World()
    w.permission = false
    w.disk = DiskSpace(free: 10 * gb, total: 1000 * gb)
    let s = noisySettings()
    let h = helper(w, settings: s)
    for _ in 0..<4 {
        await h.tick()
        w.advance(hours: 24)
    }
    #expect(w.posted.isEmpty)
    #expect(s.lowDiskNudge)
}

@MainActor @Test func leftoverOffersAreNeverTurnedOffForBeingIgnored() async {
    let w = World()
    let s = noisySettings()
    let h = helper(w, settings: s)
    await h.appsTrashed(["/T/.Trash/A.app", "/T/.Trash/B.app", "/T/.Trash/C.app", "/T/.Trash/D.app"])
    #expect(w.posted.count == 4)
    #expect(w.posted.allSatisfy { !$0.isFinal })
    #expect(s.leftoversBanner)
}

@MainActor @Test func noOfferWhenAnotherCopyIsInstalledOrClmfmMovedIt() async {
    let w = World()
    w.otherCopy = ["/T/.Trash/Slack.app"]
    w.ours = ["/T/.Trash/Zoom.app"]
    let h = helper(w)
    await h.appsTrashed(["/T/.Trash/Slack.app", "/T/.Trash/Zoom.app", "/T/.Trash/Arc.app"])
    #expect(h.trashedApps == ["/T/.Trash/Arc.app"])
    #expect(w.posted.map(\.path) == ["/T/.Trash/Arc.app"])
}

@MainActor @Test func aTrashedAppThatFailsTheCheckPlansAndMovesNothing() async {
    let left = [Leftover(path: "/u/Library/Caches/com.slack", bytes: 300, confidence: .certain, reason: "bundle id", preselected: true)]
    let remover = TrashGuardRemover()
    let model = UninstallModel(services: Services.fakes(remover: remover, uninstaller: FixedUninstaller(left)), removals: Removals())
    model.trashedBundleID = { _ in "com.slack" }
    model.trashedAppCheck = { _ in "another copy is still installed and uses the same data" }
    await model.focus(trashedApp: "/u/.Trash/Slack.app")
    #expect(model.plan == nil)
    #expect(model.failure?.contains("another copy") == true)
    // A refused offer leaves nothing selected for it.
    #expect(model.selected != "/u/.Trash/Slack.app")
    #expect(!model.apps.contains { $0.path == "/u/.Trash/Slack.app" })

    // Allowed when the screen opened, then put back before the press: nothing moves.
    model.failure = nil
    model.trashedAppCheck = { _ in nil }
    await model.focus(trashedApp: "/u/.Trash/Slack.app")
    #expect(model.removal != nil)
    model.trashedAppCheck = { _ in "it is no longer in the Trash" }
    await model.uninstall()
    #expect(remover.executed.isEmpty)
    #expect(model.failure?.contains("no longer in the Trash") == true)
}

// MARK: - Owner decision: no notifications by default

@MainActor @Test func aFreshInstallPostsNothingAndNeverAsksForPermission() async {
    let w = World()
    w.disk = DiskSpace(free: 5 * gb, total: 1000 * gb)  // nearly full
    w.scanBytes = 80 * gb  // far above the weekly threshold
    w.trash = 200 * gb
    let h = helper(w, settings: freshSettings())
    await h.appsTrashed(["/T/.Trash/Slack.app"])
    for _ in 0..<60 {
        await h.tick()
        w.advance(hours: 12)
    }
    #expect(w.posted.isEmpty)
    #expect(w.permissionAsks == 0)
    #expect(w.trashReads == 0)
    // The trashed app is still a quiet row in the menu.
    #expect(h.trashedApps == ["/T/.Trash/Slack.app"])
}

@MainActor @Test func permissionIsAskedWhenTheUserTurnsANotificationOn() async {
    let w = World()
    let h = helper(w, settings: freshSettings())
    await h.notificationsWanted()
    #expect(w.permissionAsks == 1)
    #expect(w.posted.isEmpty)
}

// MARK: - Pre-merge review fixes

/// A bundle with an Info.plist inside a fake Trash under the temp folder.
private func trashedBundle(id: String) throws -> (root: URL, path: String) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("clmfm-k-\(UUID().uuidString)")
    let app = root.appendingPathComponent(".Trash/Demo.app")
    try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
    let plist = try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id], format: .xml, options: 0)
    try plist.write(to: app.appendingPathComponent("Contents/Info.plist"))
    return (root, app.path)
}

@Test func aTrashedAppThatStillRunsKeepsItsLeftovers() throws {
    let id = "test.clmfm.k.\(UUID().uuidString)"
    let (root, path) = try trashedBundle(id: id)
    defer { try? FileManager.default.removeItem(at: root) }
    // Running from inside the bundle: refused.
    let fromBundle = TrashedApp.refusal(
        path, processes: ["/sbin/launchd", path + "/Contents/MacOS/Demo"], runningBundleIDs: [])
    #expect(fromBundle?.contains("still open") == true)
    let helper = path + "/Contents/Helpers/Demo Helper.app/Contents/MacOS/h"
    #expect(TrashedApp.refusal(path, processes: [helper], runningBundleIDs: []) != nil)
    // The process list could not be read: refused (fail closed).
    #expect(TrashedApp.refusal(path, processes: [], runningBundleIDs: []) != nil)
    #expect(TrashedApp.isRunning(path, processes: []))
    // Not running, no other copy: allowed.
    let other = "/Applications/Other.app/Contents/MacOS/Other"
    #expect(TrashedApp.refusal(path, processes: ["/sbin/launchd", other], runningBundleIDs: []) == nil)
    // The list could not be trusted (a process would not give its path): refused.
    #expect(TrashedApp.refusal(path, processes: nil, runningBundleIDs: []) != nil)
    // A copy running from somewhere else (an ejected disk image, a translocated path): same bundle id, refused.
    #expect(TrashedApp.refusal(path, processes: ["/sbin/launchd"], runningBundleIDs: [id])?.contains("still open") == true)
    #expect(TrashedApp.refusal(path, processes: ["/sbin/launchd"], runningBundleIDs: ["com.other"]) == nil)
    // Gone from the Trash, or unreadable: refused.
    #expect(TrashedApp.refusal(path + "x", processes: ["/sbin/launchd"], runningBundleIDs: []) != nil)
}

@Test func theBundleIDIsReadFromDiskEachTime() throws {
    let (root, path) = try trashedBundle(id: "com.first")
    defer { try? FileManager.default.removeItem(at: root) }
    #expect(TrashedApp.bundleID(path) == "com.first")
    let plist = try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "com.second"], format: .xml, options: 0)
    try plist.write(to: URL(fileURLWithPath: path + "/Contents/Info.plist"))
    #expect(TrashedApp.bundleID(path) == "com.second")
    #expect(TrashedApp.bundleID(path + "/missing") == nil)
}

private final class Box<T: Sendable>: @unchecked Sendable {
    let lock = NSLock()
    private var stored: T
    init(_ value: T) { stored = value }
    var value: T {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

@MainActor @Test func aDifferentAppAtTheSameTrashPathNeverUsesTheOldPlan() async {
    let left = [Leftover(path: "/u/Library/Caches/com.a", bytes: 300, confidence: .certain, reason: "bundle id", preselected: true)]
    let remover = TrashGuardRemover()
    let model = UninstallModel(services: Services.fakes(remover: remover, uninstaller: FixedUninstaller(left)), removals: Removals())
    let id = Box("com.a")
    model.trashedAppCheck = { _ in nil }
    model.trashedBundleID = { _ in id.value }
    await model.focus(trashedApp: "/u/.Trash/App.app")
    #expect(model.plan?.app.bundleID == "com.a")

    // The Trash was emptied and another app landed at the same path before the press.
    id.value = "com.b"
    await model.uninstall()
    #expect(remover.executed.isEmpty)
    #expect(model.failure?.contains("different app") == true)

    // Opening the offer again plans from scratch for the app that is there now.
    await model.focus(trashedApp: "/u/.Trash/App.app")
    #expect(model.plan?.app.bundleID == "com.b")
    #expect(model.apps.filter { $0.path == "/u/.Trash/App.app" }.count == 1)
    #expect(model.removed["/u/.Trash/App.app"] == nil)
}

@MainActor @Test func aCopyThatAppearsAMomentLaterCancelsTheOffer() async {
    let w = World()
    // An updater: the old bundle goes to the Trash, the new one is registered a moment later.
    w.onSettle = { w.lock.withLock { w.otherCopy = ["/T/.Trash/Slack.app"] } }
    let h = helper(w)
    await h.appsTrashed(["/T/.Trash/Slack.app", "/T/.Trash/Arc.app"])
    #expect(h.trashedApps == ["/T/.Trash/Arc.app"])
    #expect(w.posted.map(\.path) == ["/T/.Trash/Arc.app"])
}

@MainActor @Test func theTrashIsMeasuredAtMostDaily() async {
    let w = World()
    w.trash = 10 * gb
    let s = freshSettings()
    s.trashThreshold = 50 * gb
    let h = helper(w, settings: s)
    for _ in 0..<8 {
        await h.tick()
        w.advance(hours: 6)
    }
    #expect(w.trashReads == 2)  // 48 h of ticks
    #expect(w.posted.isEmpty)
}

@Test func theTrashNudgeCountsOnlyTheUsersOwnItems() {
    #expect(TrashShare(fromClmfm: 30 * gb, total: 80 * gb).userBytes == 50 * gb)
    #expect(TrashShare(fromClmfm: 90 * gb, total: 80 * gb).userBytes == 0)
    #expect(TrashShare(fromClmfm: 1, total: nil).userBytes == nil)
}

@MainActor @Test func theLoginQuestionShownOnceIsNeverShownAgain() {
    let w = World()
    let s = freshSettings()
    let first = helper(w, settings: s)
    first.cleanSucceeded()
    #expect(first.askingLogin)
    // Quit without answering, launch again, clean again.
    let second = helper(w, settings: s)
    second.cleanSucceeded()
    #expect(!second.askingLogin)
}

@MainActor @Test func openingClmfmCountsAsSeeingTheReminders() async {
    let w = World()
    w.disk = DiskSpace(free: 10 * gb, total: 1000 * gb)
    let s = noisySettings()
    let app = AppModel(
        services: Services.fakes(), settings: AppSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-t"))!),
        helperSettings: s, helper: environment(w))
    for _ in 0..<4 {
        await app.keep.tick()
        app.sawNudges()  // the Dock icon, the menu or a banner: all of them call this
        await w.newEpisode(app.keep)
    }
    #expect(w.posted.count == 4)
    #expect(s.lowDiskNudge)
}

// MARK: - Re-check fixes

private final class CountingScanner: ScanService, @unchecked Sendable {
    let count = Box(0)
    func scan(progress: (@Sendable (ScanProgress) -> Void)?) async -> Report {
        count.value += 1
        return report(3 * gb)
    }
}

@MainActor private func launchedApp(_ scanner: CountingScanner, _ intent: LaunchIntent, inFront: Bool = true) async -> AppModel {
    // `asLive`: fake engines the app treats as real, so the launch scan is not skipped for being fake.
    let app = AppModel(
        services: Services.fakes(scanner: scanner, lastReport: report(7 * gb), asLive: true),
        settings: AppSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-t"))!),
        helperSettings: freshSettings(), helper: environment(World()))
    app.watchesRealTrash = false
    app.isActive = { inFront }
    app.launched(intent)
    await app.start()
    return app
}

@MainActor @Test func aLaunchAtLoginNeverRunsTheWindowScan() async {
    let scanner = CountingScanner()
    let app = await launchedApp(scanner, .login)
    #expect(scanner.count.value == 0)
    // The saved result is still on screen, and Scan is one click away.
    #expect(app.clean.previousBytes == 7 * gb)
    if case .idle = app.clean.phase {} else { Issue.record("the window should be idle after a login launch") }
}

@MainActor @Test func aLaunchByTheUserScans() async {
    let scanner = CountingScanner()
    _ = await launchedApp(scanner, .user)
    #expect(scanner.count.value > 0)
}

/// Reopened at login without the login mark: it looks like a user launch, but nobody is looking.
@MainActor @Test func aLaunchNobodyIsLookingAtScansOnlyOnceInFront() async {
    let scanner = CountingScanner()
    let app = await launchedApp(scanner, .user, inFront: false)
    #expect(scanner.count.value == 0)
    await app.becameActive()
    let scans = scanner.count.value
    #expect(scans > 0)
    await app.becameActive()
    #expect(scanner.count.value == scans)
}

@MainActor @Test func offersWhoseBundleLeftTheTrashAreDroppedWhenTheMenuOpens() async {
    let w = World()
    var env = environment(w)
    let present = Box<Set<String>>(["/T/.Trash/A.app", "/T/.Trash/B.app"])
    env.exists = { present.value.contains($0) }
    let h = KeepCleanModel(settings: freshSettings(), env: env)
    await h.appsTrashed(["/T/.Trash/A.app", "/T/.Trash/B.app"])
    present.value = ["/T/.Trash/B.app"]  // A was put back
    await h.pruneTrashed()
    #expect(h.trashedApps == ["/T/.Trash/B.app"])
}

/// Holds the plan for one bundle id until released, so a test can order two plans.
private final class GatedUninstaller: Uninstaller, @unchecked Sendable {
    let lock = NSLock()
    let hold: String
    var waiter: CheckedContinuation<Void, Never>?
    init(hold: String) { self.hold = hold }
    var isWaiting: Bool { lock.withLock { waiter != nil } }
    func release() { lock.withLock { waiter }?.resume() }
    func installedApps() async -> [InstalledApp] { [] }
    func plan(for app: InstalledApp) async -> UninstallPlan {
        if app.bundleID == hold { await withCheckedContinuation { c in lock.withLock { waiter = c } } }
        let left = Leftover(
            path: "/u/Library/Caches/" + app.bundleID, bytes: 10, confidence: .certain, reason: "bundle id", preselected: true)
        return UninstallPlan(app: app, leftovers: [left], notes: [])
    }
    func orphans() async -> [Leftover] { [] }
    /// Its leftovers are not on disk: nothing to check again before a move.
    func recheck(_ plan: UninstallPlan, picked: Set<String>) async -> [Refusal] { [] }
}

@MainActor @Test func aLatePlanForTheOldAppNeverReplacesTheNewOne() async {
    let uninstaller = GatedUninstaller(hold: "com.a")
    let remover = TrashGuardRemover()
    let model = UninstallModel(services: Services.fakes(remover: remover, uninstaller: uninstaller), removals: Removals())
    let id = Box("com.a")
    model.trashedAppCheck = { _ in nil }
    model.trashedBundleID = { _ in id.value }
    // The first offer is still planning (slow) ...
    let first = Task { await model.focus(trashedApp: "/u/.Trash/App.app") }
    for _ in 0..<500 where !uninstaller.isWaiting { try? await Task.sleep(for: .milliseconds(5)) }
    #expect(uninstaller.isWaiting)
    // ... when another app lands at the same Trash path and its offer is opened and planned.
    id.value = "com.b"
    await model.focus(trashedApp: "/u/.Trash/App.app")
    #expect(model.plan?.app.bundleID == "com.b")
    // The old plan arrives late: it is dropped.
    uninstaller.release()
    await first.value
    #expect(model.plan?.app.bundleID == "com.b")
    #expect(model.plan?.leftovers.map(\.path) == ["/u/Library/Caches/com.b"])
    #expect(model.removal?.items.map(\.path) == ["/u/Library/Caches/com.b"])
}

/// Reads the live machine. A sandboxed session cannot see launchd's path at all, and there every offer is refused by
/// design: that is the sandbox, not a bug, so the test runs only where pid 1's path can be read.
private let launchdIsVisible: Bool = {
    var path = [CChar](repeating: 0, count: 4096)
    return proc_pidpath(1, &path, UInt32(path.count)) > 0
}()

/// A process whose program file was replaced while it ran (an app that updated itself and was never restarted) has
/// no path to read, and then every offer is refused by design too. That is this Mac's state, not a bug.
private let noProgramIsGone: Bool = {
    let count = proc_listallpids(nil, 0)
    guard count > 0 else { return false }
    var pids = [pid_t](repeating: 0, count: Int(count) + 64)
    let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
    var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    for pid in pids.prefix(Int(max(0, n))) where pid > 0 {
        errno = 0
        if proc_pidpath(pid, &path, UInt32(path.count)) <= 0, errno == ENOENT { return false }
    }
    return true
}()

@Test(
    .enabled(if: launchdIsVisible, "this session cannot read launchd's path (a sandbox)"),
    .enabled(if: noProgramIsGone, "a running process's program file is gone (an app updated without a restart)"))
func theProcessListIsReadableOnThisMac() {
    // Read-only: the same call the offer makes. It must answer, or every offer would be refused.
    let paths = TrashedApp.runningPaths()
    #expect(paths?.contains { $0.hasSuffix("/launchd") } == true)
}

@Test func oneUnresolvablePidMakesTheProcessListUntrusted() {
    let paths: [pid_t: Result<String, TrashedApp.PidError>] = [
        1: .success("/sbin/launchd"), 2: .failure(.init(code: ESRCH)), 3: .success("/Applications/A.app/Contents/MacOS/A"),
    ]
    // An exited process (ESRCH) is skipped: it runs nothing.
    #expect(TrashedApp.trustedPaths(pids: [1, 2, 3]) { paths[$0]! } == ["/sbin/launchd", "/Applications/A.app/Contents/MacOS/A"])
    // A live process that will not give its path: the whole list is untrusted.
    #expect(TrashedApp.trustedPaths(pids: [1, 4, 3]) { paths[$0] ?? .failure(.init(code: EPERM)) } == nil)
    #expect(TrashedApp.trustedPaths(pids: [2]) { paths[$0]! } == nil)
    #expect(TrashedApp.trustedPaths(pids: []) { paths[$0]! } == nil)
}

@MainActor @Test func theHelperWaitsForTheFirstRunAfterALoginLaunch() async {
    let w = World()
    let app = AppModel(
        services: Services.fakes(scanner: CountingScanner(), asLive: true),
        settings: AppSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-t"))!),
        helperSettings: freshSettings(), helper: environment(w))
    app.watchesRealTrash = false
    app.launched(.login)
    for _ in 0..<60 where app.keep.reclaimable == nil { try? await Task.sleep(for: .milliseconds(5)) }
    #expect(app.welcome != nil && app.keep.reclaimable == nil)
    #expect(w.lock.withLock { w.scans.isEmpty })
}

@MainActor @Test func theHelperRunsAfterALoginLaunchWithNoWindow() async {
    let w = World()
    let scanner = CountingScanner()
    // Someone past the first run: a new person gets that first, and the helper after it.
    let settings = AppSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-t"))!)
    settings.welcomed = true
    let app = AppModel(
        services: Services.fakes(scanner: scanner, asLive: true),
        settings: settings,
        helperSettings: freshSettings(), helper: environment(w))
    app.watchesRealTrash = false
    // What the app delegate does. `start()` (the window's task) is never called.
    app.launched(.login)
    for _ in 0..<400 where app.keep.reclaimable == nil { try? await Task.sleep(for: .milliseconds(5)) }
    #expect(w.lock.withLock { w.scans.count } == 1)  // the helper's incremental refresh
    #expect(scanner.count.value == 0)  // never the window scan
    #expect(app.keep.reclaimable == 5 * gb)
}
