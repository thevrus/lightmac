@testable import CleanExec
@testable import CleanKit
import AppKit
import Foundation
import SwiftUI
import Testing
import Uninstall
@testable import ClmApp

// MARK: Clean: ticks only ever take something out

private func cleanItem(_ path: String, _ tier: Tier = .junk, bucket: String = "caches") -> Item {
    var m = Measure()
    m.bytes = 1_000
    return Item(
        path: path, rule: "r", name: path, group: "", bucket: bucket, cost: .redownload, tier: tier, reasons: [], rebuild: nil, measure: m)
}

@MainActor private func scanned(_ items: [Item], _ remover: any Remover) async -> AppModel {
    let app = layoutApp(.fakes(scanner: FakeScanService(report: Report(scannedAt: 1, seconds: 0, items: items)), remover: remover))
    await app.clean.scan()
    return app
}

@MainActor @Test func cleanLeavesWhatWasUnticked() async {
    let remover = FakeRemover()
    let app = await scanned([cleanItem("/h/a"), cleanItem("/h/b"), cleanItem("/h/mine", .review)], remover)
    app.clean.tick([cleanItem("/h/a")], false)
    #expect(app.clean.chosenBytes == 1_000)
    await app.clean.clean()
    #expect(remover.history().flatMap(\.moved).map(\.original) == ["/h/b"])
}

@Test func anUntickedItemKeepsTheFolderThatHoldsItAndWhatItHolds() {
    let items = ["/h/c", "/h/c/inner", "/h/c/inner/deep", "/h/cache", "/h/other"].map { cleanItem($0) }
    // The folder around it would take it along; a neighbour with a longer name is not inside it.
    #expect(CleanModel.without(["/h/c/inner"], items).map(\.path) == ["/h/cache", "/h/other"])
    #expect(CleanModel.without([], items).count == 5)
}

@MainActor @Test func aTickShowsWhatCleanWillDo() async {
    let app = await scanned([cleanItem("/h/a"), cleanItem("/h/a/in"), cleanItem("/h/b", bucket: "ai")], FakeRemover())
    let clean = app.clean
    // What the plan holds decides the rows; a folder around an unticked item is not ticked either.
    clean.tick([cleanItem("/h/a/in")], false)
    for item in clean.plan?.items ?? [] { #expect(clean.isTicked(item) == clean.chosen.contains { $0.path == item.path }) }
    #expect(!clean.isTicked(cleanItem("/h/a")))
    // Ticking the folder takes what is in it too, so the press always does something.
    clean.tick([cleanItem("/h/a")], true)
    #expect(clean.isTicked(cleanItem("/h/a")) && clean.unticked.isEmpty)
    await clean.clean()
    #expect(clean.aiItems.isEmpty, "they are gone")
}

@MainActor @Test func cleaningOnlyTheAIToolsMovesNothingElse() async {
    let remover = FakeRemover()
    let app = await scanned(
        [cleanItem("/h/npm"), cleanItem("/h/cursor", bucket: "ai"), cleanItem("/h/models", .review, bucket: "ai")], remover)
    #expect(app.clean.aiItems.map(\.path) == ["/h/cursor"] && app.clean.aiReview.map(\.path) == ["/h/models"])
    // A list that names more than the plan adds nothing to it.
    await app.clean.clean(only: ["/h/cursor", "/h/models"])
    #expect(remover.history().flatMap(\.moved).map(\.original) == ["/h/cursor"])
}

/// A scan that finds whatever it is told to find next.
private final class ChangingScan: ScanService, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Item]
    init(_ items: [Item]) { self.items = items }
    func add(_ item: Item) { lock.withLock { items.append(item) } }
    func scan(progress: (@Sendable (ScanProgress) -> Void)?) async -> Report {
        Report(scannedAt: 1, seconds: 0, items: lock.withLock { items })
    }
}

@MainActor @Test func aScanBehindTheEmptyTrashQuestionAddsNothingToTheClean() async {
    let remover = FakeRemover()
    let scan = ChangingScan([cleanItem("/h/npm")])
    let clean = layoutApp(.fakes(scanner: scan, remover: remover)).clean
    await clean.scan()
    let asked = Set(clean.chosen.map(\.path))
    scan.add(cleanItem("/h/pip"))
    await clean.scan()
    #expect(clean.chosen.map(\.path).sorted() == ["/h/npm", "/h/pip"], "the new item is selected like any other")
    await clean.clean(only: asked)
    #expect(remover.history().flatMap(\.moved).map(\.original) == ["/h/npm"])
}

@MainActor @Test func aYesWhileNothingIsReadySaysSo() async {
    let remover = FakeRemover()
    let clean = layoutApp(.fakes(scanner: ChangingScan([cleanItem("/h/a")]), remover: remover)).clean
    await clean.clean(emptyTrashConfirmed: true, only: ["/h/a"])
    #expect(remover.history().isEmpty && clean.failure?.hasPrefix("Nothing moved") == true)
}

@MainActor @Test func withEverythingUntickedCleanDoesNothing() async {
    let remover = FakeRemover()
    let app = await scanned([cleanItem("/h/a")], remover)
    app.clean.tick(app.clean.items(.clean), false)
    await app.clean.clean()
    #expect(remover.history().isEmpty)
    // A new scan starts with everything ticked.
    await app.clean.scan()
    #expect(app.clean.chosen.count == 1)
}

// MARK: Uninstall several apps

private struct ThreeApps: Uninstaller {
    static func app(_ name: String, _ bytes: UInt64) -> InstalledApp {
        InstalledApp(bundleID: "x.\(name)", name: name, path: "/Applications/\(name).app", version: "1", bytes: bytes, cask: nil)
    }
    func installedApps() async -> [InstalledApp] { [Self.app("Bee", 30), Self.app("Ant", 10), Self.app("Cat", 20)] }
    func plan(for app: InstalledApp) async -> UninstallPlan {
        func left(_ kind: String, _ confidence: Confidence, _ preselected: Bool) -> Leftover {
            Leftover(path: "/h/Library/\(kind)/\(app.name)", bytes: 5, confidence: confidence, reason: kind, preselected: preselected)
        }
        return UninstallPlan(
            app: app, leftovers: [left("Caches", .certain, true), left("Data", .likely, false), left("Maybe", .possible, false)], notes: [])
    }
    func orphans() async -> [Leftover] { [] }
    /// Its leftovers are not on disk: nothing to check again before a move.
    func recheck(_ plan: UninstallPlan, picked: Set<String>) async -> [Refusal] { [] }
}

/// One app that saved no files elsewhere.
private struct BareApp: Uninstaller {
    func installedApps() async -> [InstalledApp] { [ThreeApps.app("Dog", 40)] }
    func plan(for app: InstalledApp) async -> UninstallPlan { UninstallPlan(app: app, leftovers: [], notes: []) }
    func orphans() async -> [Leftover] { [] }
    func recheck(_ plan: UninstallPlan, picked: Set<String>) async -> [Refusal] { [] }
}

/// Refuses one path, like the real remover does for an app in use.
private final class Refusing: Remover, @unchecked Sendable {
    let inner = FakeRemover()
    let path: String
    private let lock = NSLock()
    let reason: String
    private var quit = false
    private var asked = 0
    init(_ path: String, reason: String = "in use") {
        self.path = path
        self.reason = reason
    }
    /// How many plans were asked for.
    var plans: Int { lock.withLock { asked } }
    /// The app no longer runs.
    func lift() { lock.withLock { quit = true } }
    func plan(_ items: [Item], maxTier: Tier, picked: Set<String>) -> RemovalPlan {
        lock.withLock { asked += 1 }
        if lock.withLock({ quit }) { return inner.plan(items, maxTier: maxTier, picked: picked) }
        let p = inner.plan(items, maxTier: maxTier, picked: picked)
        return RemovalPlan(
            items: p.items.filter { $0.path != path },
            refused: p.refused + p.items.filter { $0.path == path }.map { Refusal(path: $0.path, reason: reason) })
    }
    func execute(_ plan: RemovalPlan) async throws -> RemovalRecord { try await inner.execute(plan) }
    func undo(_ recordID: String) async throws -> UndoResult { try await inner.undo(recordID) }
    func history() -> [RemovalRecord] { inner.history() }
}

@MainActor private func batch(_ remover: any Remover, tick names: [String]) async -> (AppModel, UninstallBatch) {
    let app = layoutApp(.fakes(remover: remover, uninstaller: ThreeApps()))
    await app.uninstall.load()
    for a in app.uninstall.apps where names.contains(a.name) { app.batch.toggle(a) }
    await settle(app.batch)
    return (app, app.batch)
}

@MainActor private func settle(_ batch: UninstallBatch) async {
    await whenObserved { batch.ready }
}

@MainActor @Test func severalAppsGoWithTheirSureLeftoversAndComeBackTogether() async {
    let remover = FakeRemover()
    let (_, batch) = await batch(remover, tick: ["Ant", "Cat"])
    #expect(batch.ready && batch.bytes == 10 + 20 + 5 + 5)
    #expect(batch.filesNote == " with their files", "the total is more than the rows show, and the bar says why")
    #expect(
        Set(batch.going.map(\.path)) == [
            "/Applications/Ant.app", "/Applications/Cat.app", "/h/Library/Caches/Ant", "/h/Library/Caches/Cat",
        ])
    await batch.remove(Set(batch.going.map(\.path)))
    // One record for each app, so one can be put back without the other.
    #expect(
        remover.history().map { $0.moved.map(\.original) } == [
            ["/Applications/Ant.app", "/h/Library/Caches/Ant"], ["/Applications/Cat.app", "/h/Library/Caches/Cat"],
        ])
    #expect(batch.ticked.isEmpty && batch.justRemoved.count == 2 && batch.gone("/Applications/Ant.app") != nil)
    await batch.undoAll()
    #expect(remover.history().allSatisfy(\.undone) && batch.justRemoved.isEmpty && batch.gone("/Applications/Ant.app") == nil)
}

/// The bar's total is more than the row's size only when files go too: said in the app's number, else not at all.
@MainActor @Test func theBarSaysFilesGoTooOnlyWhenTheyDo() async {
    let (_, one) = await batch(FakeRemover(), tick: ["Ant"])
    #expect(one.filesNote == " with its files")
    let (_, none) = await batch(FakeRemover(), tick: [])
    #expect(none.filesNote.isEmpty)
    let app = layoutApp(.fakes(remover: FakeRemover(), uninstaller: BareApp()))
    await app.uninstall.load()
    for a in app.uninstall.apps { app.batch.toggle(a) }
    await settle(app.batch)
    #expect(app.batch.ticked.count == 1 && app.batch.filesNote.isEmpty, "an app that saved nothing elsewhere")
}

/// The reason a group may go is left off its row only where the sentence over the list says the same.
@Test func aRowsReasonIsHiddenOnlyWhereTheSentenceOverTheListSaysIt() {
    #expect(["junk", "caches", "xcode"].allSatisfy(Bucket.saidOnce))
    #expect(!["leftovers", "logs", "trash", "installers", "ai"].contains(where: Bucket.saidOnce))
}

@MainActor @Test func nothingUnderAnAppThatStaysIsOfferedOrMoves() async {
    let remover = Refusing("/Applications/Ant.app")
    let (_, batch) = await batch(remover, tick: ["Ant", "Cat"])
    #expect(batch.refused.map(\.path) == ["/Applications/Ant.app"])
    #expect(batch.heldBack.map(\.leftover.path) == ["/h/Library/Data/Cat"], "the data of an app that stays is not asked about")
    await batch.remove(["/Applications/Ant.app", "/h/Library/Caches/Ant", "/Applications/Cat.app", "/h/Library/Caches/Cat"])
    #expect(remover.history().flatMap(\.moved).allSatisfy { $0.original.hasSuffix("/Cat") || $0.original.hasSuffix("/Cat.app") })
}

@MainActor @Test func anAppThatWasRefusedIsAskedAboutAgain() async throws {
    for comesBack in [true, false] {
        let remover = Refusing("/Applications/Ant.app")
        let (app, batch) = await batch(remover, tick: ["Ant"])
        let ant = try #require(app.uninstall.apps.first { $0.name == "Ant" })
        let session = try #require(batch.sessions[ant.id])
        #expect(session.appRefusal != nil)
        remover.lift()
        // Back from quitting it, or its row opened again.
        if comesBack { batch.becameActive() } else { batch.expand(ant) }
        await whenObserved { session.appRefusal == nil && session.removal != nil }
        #expect(session.appRefusal == nil && session.offers)
        #expect(batch.going.map(\.path).sorted() == ["/Applications/Ant.app", "/h/Library/Caches/Ant"], "nothing new is ticked")
    }
}

/// Quitting cannot make an app of another account the user's, so coming back does not ask about it again.
@MainActor @Test func anAppOfAnotherAccountIsNotAskedAboutAgain() async throws {
    let remover = Refusing("/Applications/Ant.app", reason: Refusal.notYours)
    let session = UninstallModel(
        services: .fakes(remover: remover, uninstaller: ThreeApps()), removals: Removals(), only: ThreeApps.app("Ant", 10))
    await session.planSelected()
    #expect(session.appRefusal?.reason == Refusal.notYours)
    let before = remover.plans
    await session.lookAgain()
    #expect(remover.plans == before && session.appRefusal?.reason == Refusal.notYours)
}

@MainActor @Test func aRefusalOrNoAnswerYetLeavesNothingToTick() async throws {
    let remover = Refusing("/Applications/Ant.app")
    let ant = ThreeApps.app("Ant", 10)
    let session = UninstallModel(services: .fakes(remover: remover, uninstaller: ThreeApps()), removals: Removals(), only: ant)
    #expect(!session.offers, "nothing is known yet")
    let data = try #require(await ThreeApps().plan(for: ant).leftovers.first { $0.reason == "Data" })
    session.pendingHeld = data
    await session.planSelected()
    #expect(session.appRefusal != nil && session.pendingHeld == nil, "a question about a file that stays goes away")
    let before = session.ticked
    session.set(data, ticked: true)
    #expect(session.pendingHeld == nil)
    session.pendingHeld = data
    session.confirmHeld()
    session.tickConfirmed(data)
    #expect(session.ticked == before)
}

@Test func anAppOfAnotherAccountSaysWhatToDo() {
    let store = Refusal(path: "/Applications/Xcode.app", reason: Refusal.notYours).words(for: "Xcode")
    #expect(store.count == 2 && store[1].contains("Finder"))
    #expect(Refusal(path: "/x", reason: "in use").words(for: "Ant") == ["LightMac can’t uninstall Ant: in use."])
}

/// An open app is refused until it quits: the button has to stay pressable, since pressing is what quits it.
@MainActor @Test func anOpenAppAloneCanBePressed() async {
    let (app, batch) = await batch(Refusing("/Applications/Ant.app"), tick: ["Ant"])
    #expect(!batch.canPress(app.uninstall.apps) && batch.stuck(app.uninstall.apps).count == 1)
    batch.note([:], running: ["/Applications/Ant.app"])
    #expect(batch.canPress(app.uninstall.apps) && batch.stuck(app.uninstall.apps).isEmpty)
    #expect(batch.stillOpen(app.uninstall.apps) == "Ant is still open. Quit it and try again.")
}

/// An App Store app stays even once it quits: it is never asked to quit, and the bar says what to do instead.
@MainActor @Test func anAppStoreAppIsExplainedAndNeverQuit() async {
    let (app, batch) = await batch(Refusing("/Applications/Ant.app", reason: Refusal.notYours), tick: ["Ant"])
    batch.note([:], running: ["/Applications/Ant.app"])
    var quit: [String] = []
    batch.quit = { quit.append($0.name) }
    await batch.quitTicked(app.uninstall.apps)
    let stuck = batch.stuck(app.uninstall.apps)
    #expect(quit.isEmpty && !batch.canPress(app.uninstall.apps))
    #expect(UninstallBatch.stuckTitle(stuck) == "LightMac can’t uninstall Ant")
    #expect(UninstallBatch.stuckDetail(stuck).contains("Finder"))
}

/// A locked app stays even once it quits, so it is never quit for nothing.
@MainActor @Test func aLockedOpenAppIsNeverQuit() async {
    let (app, batch) = await batch(Refusing("/Applications/Ant.app", reason: "locked or protected by macOS"), tick: ["Ant"])
    batch.note([:], running: ["/Applications/Ant.app"])
    var quit: [String] = []
    batch.quit = { quit.append($0.name) }
    await batch.quitTicked(app.uninstall.apps)
    #expect(quit.isEmpty && !batch.canPress(app.uninstall.apps) && batch.stuck(app.uninstall.apps).count == 1)
}

/// LightMac in its own list: never quit, never moved, not even its leftovers, and the other ticked app still goes.
@MainActor @Test func lightMacNeverQuitsOrUninstallsItself() async {
    let remover = FakeRemover()
    let (app, batch) = await batch(remover, tick: ["Ant", "Cat"])
    batch.sessions["/Applications/Ant.app"]?.own = "x.Ant"
    batch.note([:], running: ["/Applications/Ant.app"])
    var quit: [String] = []
    batch.quit = { quit.append($0.name) }
    await batch.quitTicked(app.uninstall.apps)
    let stuck = batch.stuck(app.uninstall.apps)
    #expect(quit.isEmpty && stuck.map(\.app.name) == ["Ant"])
    #expect(UninstallBatch.stuckTitle(stuck) == "LightMac can’t uninstall itself")
    #expect(!batch.going.isEmpty && !batch.going.contains { $0.path.contains("Ant") })
    await batch.remove(Set(batch.going.map(\.path)))
    #expect(batch.justRemoved == ["/Applications/Cat.app"])
}

@MainActor @Test func dataGoesOnlyAfterAYesAndAGuessNeverDoes() async {
    let remover = FakeRemover()
    let (_, batch) = await batch(remover, tick: ["Ant"])
    #expect(batch.heldBack.map(\.leftover.path) == ["/h/Library/Data/Ant"], "the uncertain one is not offered in bulk")
    batch.tickHeldBack([])
    await settle(batch)
    #expect(batch.heldBack.count == 1, "nothing is ticked that the list did not name")
    batch.tickHeldBack(["/h/Library/Data/Ant"])
    #expect(!batch.canRemove, "the total on the button must be the new one first")
    await settle(batch)
    await batch.remove(Set(batch.going.map(\.path)))
    #expect(
        remover.history().flatMap(\.moved).map(\.original).sorted() == [
            "/Applications/Ant.app", "/h/Library/Caches/Ant", "/h/Library/Data/Ant",
        ])
}

@MainActor @Test func anAppThatCannotGoKeepsItsLeftoversAndTheOthersStillGo() async {
    let remover = Refusing("/Applications/Ant.app")
    let (_, batch) = await batch(remover, tick: ["Ant", "Bee"])
    #expect(batch.refused.map(\.path) == ["/Applications/Ant.app"])
    await batch.remove(Set(batch.going.map(\.path)))
    #expect(remover.history().flatMap(\.moved).map(\.original) == ["/Applications/Bee.app", "/h/Library/Caches/Bee"])
    #expect(batch.ticked == ["/Applications/Ant.app"], "it stays ticked, with its reason on its row")
    #expect(!batch.canRemove)
}

@MainActor @Test func onlyAppsTheQuestionNamedGo() async {
    let remover = FakeRemover()
    let (app, batch) = await batch(remover, tick: ["Ant"])
    let named = Set(batch.going.map(\.path))
    // The menu bar's offer ticks another app while the question is open, and it is ready to go.
    batch.show(app.uninstall.apps.first { $0.name == "Cat" }!, tick: true)
    await settle(batch)
    #expect(batch.canRemove && batch.ticked.count == 2)
    await batch.remove(named)
    #expect(remover.history().flatMap(\.moved).map(\.original) == ["/Applications/Ant.app", "/h/Library/Caches/Ant"])
    #expect(batch.ticked == ["/Applications/Cat.app"] && batch.failure == nil)
}

@MainActor @Test func anAppWhoseListGrewSinceTheQuestionStays() async {
    let remover = FakeRemover()
    let (_, batch) = await batch(remover, tick: ["Ant"])
    let named = Set(batch.going.map(\.path))
    batch.tickHeldBack(["/h/Library/Data/Ant"])
    await settle(batch)
    await batch.remove(named)
    #expect(remover.history().isEmpty && batch.ticked == ["/Applications/Ant.app"])
    #expect(batch.failure?.hasPrefix("Ant stays") == true)
}

private struct SharedLeftover: Uninstaller {
    func installedApps() async -> [InstalledApp] { await ThreeApps().installedApps() }
    func plan(for app: InstalledApp) async -> UninstallPlan {
        let shared = Leftover(path: "/h/Library/Shared", bytes: 5, confidence: .certain, reason: "both", preselected: true)
        return UninstallPlan(app: app, leftovers: [shared], notes: [])
    }
    func orphans() async -> [Leftover] { [] }
    /// Its leftovers are not on disk: nothing to check again before a move.
    func recheck(_ plan: UninstallPlan, picked: Set<String>) async -> [Refusal] { [] }
}

@MainActor @Test func aLeftoverTwoAppsShareIsListedAndCountedOnce() async {
    let app = layoutApp(.fakes(remover: FakeRemover(), uninstaller: SharedLeftover()))
    await app.uninstall.load()
    for a in app.uninstall.apps where a.name != "Bee" { app.batch.toggle(a) }
    await settle(app.batch)
    #expect(app.batch.going.map(\.path).sorted() == ["/Applications/Ant.app", "/Applications/Cat.app", "/h/Library/Shared"])
    #expect(app.batch.bytes == 10 + 20 + 5)
    let rows = [ListedQuestion.Row(path: "/h/a", note: "one"), .init(path: "/h/a", note: "two")]
    #expect(Set(rows.map(\.id)).count == 2)
}

@MainActor @Test func openingAnAppTicksNothing() async {
    let (app, batch) = await batch(FakeRemover(), tick: [])
    batch.expand(app.uninstall.apps[0])
    #expect(batch.ticked.isEmpty && !batch.canRemove)
    batch.sort = .size
    #expect(batch.list(app.uninstall.apps).map(\.name) == ["Bee", "Cat", "Ant"])
    batch.search = "an"
    #expect(batch.list(app.uninstall.apps).map(\.name) == ["Ant"])
}

// MARK: Analyze

@Test func treemapTilesFillTheAreaInProportionAndNeverOverlap() {
    let weights: [Double] = [130, 68, 57, 46, 39, 26, 12, 10, 8, 6]
    let box = CGRect(x: 0, y: 0, width: 780, height: 520)
    let tiles = Treemap.tiles(weights, in: box)
    #expect(tiles.count == weights.count)
    let total = weights.reduce(0, +)
    for t in tiles {
        #expect(abs(t.rect.width * t.rect.height - weights[t.index] / total * 780 * 520) < 1)
        #expect(box.insetBy(dx: -0.01, dy: -0.01).contains(t.rect))
        for other in tiles where other.index != t.index {
            let cut = t.rect.intersection(other.rect)
            #expect(cut.isNull || cut.width < 0.01 || cut.height < 0.01)
        }
    }
    #expect(Treemap.tiles([], in: box).isEmpty && Treemap.tiles([1], in: .zero).isEmpty)
    #expect(Treemap.tiles([5], in: box).first?.rect == box)
}

@Test func crumbsStartAtTheDiskAndNameTheHomeFolderOnce() {
    #expect(AnalyzeModel.crumbs("/").map(\.path) == ["/"])
    #expect(AnalyzeModel.crumbs("/Applications/Xcode.app").map(\.path) == ["/", "/Applications", "/Applications/Xcode.app"])
    #expect(AnalyzeModel.crumbs(Paths.home + "/Library").map(\.path) == ["/", Paths.home, Paths.home + "/Library"])
}

/// A home in the system temp folder, its own Trash folder, and the real remover.
private final class AnalyzeTree: @unchecked Sendable {
    let root = NSTemporaryDirectory() + "clm-analyze-" + UUID().uuidString
    var home: String { root + "/home" }
    let fm = FileManager.default
    init() {
        for dir in ["Library/Caches/big", "Documents/thesis"] {
            try! fm.createDirectory(atPath: home + "/" + dir, withIntermediateDirectories: true)
            try! Data(repeating: 1, count: 50_000).write(to: URL(fileURLWithPath: home + "/" + dir + "/f"))
        }
    }
    deinit { try? fm.removeItem(atPath: root) }
    func remover() -> TrashRemover {
        TrashRemover(
            guardian: RemovalGuard(home: home, allowed: [], uid: getuid(), openFiles: { _ in OpenFiles(held: []) }),
            mover: FolderTrash(folder: root + "/Trash"))
    }
    @MainActor func analyze(_ other: (any Remover)? = nil) -> AnalyzeModel {
        var services = Services.fakes(remover: other ?? remover())
        services.folderMap = { folder, batch in
            guard let entries = FolderMap.list(folder) else { return false }
            await FolderMap.measure(entries, batch: batch)
            return true
        }
        let model = AnalyzeModel(services: services, removals: Removals())
        model.lastScan = { Report(scannedAt: Int64(Date().timeIntervalSince1970), seconds: 0, items: []) }
        return model
    }
}

@MainActor @Test func onDiskAnalyzeMovesOnlyThePickedFolderAndUndoPutsItBack() async {
    let tree = AnalyzeTree()
    let model = tree.analyze()
    #expect(model.folder == nil, "nothing is read before the button")
    await model.open(tree.home + "/Library/Caches")
    #expect(model.entries.map(\.name) == ["big"] && !model.measuring)
    await model.trash(model.entries[0], warned: [])
    #expect(model.failure == nil && model.moved?.moved.count == 1 && model.entries.isEmpty)
    #expect(!tree.fm.fileExists(atPath: tree.home + "/Library/Caches/big"))
    await model.undo()
    #expect(tree.fm.fileExists(atPath: tree.home + "/Library/Caches/big/f"))
    #expect(model.entries.map(\.name) == ["big"] && model.moved == nil)
}

/// The remover asks git about a worktree before it moves one, with nothing set up for it here. This folder is no worktree:
/// the check cannot vouch for it, and it stays.
@MainActor @Test func onDiskAnalyzeAsksGitAgainAboutAScannedWorktree() async {
    let tree = AnalyzeTree()
    let model = tree.analyze()
    let path = tree.home + "/Library/Caches/big"
    let item = Item(
        path: path, rule: AgentWorktrees.wholeRule, name: "big", group: "", bucket: "worktrees", cost: .rebuild, tier: .review, reasons: [],
        rebuild: nil, measure: Walker.measure(path))
    model.lastScan = { Report(scannedAt: Int64(Date().timeIntervalSince1970), seconds: 0, items: [item]) }
    await model.open(tree.home + "/Library/Caches")
    await model.trash(model.entries[0], warned: [path])
    #expect(model.failure?.contains("used since the scan") == true && model.moved == nil, "\(model.failure ?? "moved")")
    #expect(tree.fm.fileExists(atPath: path + "/f"))
}

@MainActor @Test func onDiskAnalyzeCannotTakeYourDocuments() async {
    let tree = AnalyzeTree()
    let model = tree.analyze()
    await model.open(tree.home)
    for name in ["Documents", "Library"] {
        await model.trash(model.entries.first { $0.name == name }!, warned: [])
        #expect(model.failure?.hasPrefix("\(name) stays: ") == true && model.moved == nil)
        #expect(tree.fm.fileExists(atPath: tree.home + "/" + name))
        model.failure = nil
    }
}

@MainActor @Test func onDiskAnalyzeKeepsWhatTheScanProtects() async {
    let tree = AnalyzeTree()
    let model = tree.analyze()
    let caches = tree.home + "/Library/Caches"
    await model.open(caches)
    let big = model.entries[0]
    func item(_ path: String, _ tier: Tier) -> Item {
        Item(
            path: path, rule: "r", name: "Notes data", group: "", bucket: "b", cost: .data, tier: tier, reasons: ["holds data"],
            rebuild: nil, measure: Measure())
    }
    let now = Int64(Date().timeIntervalSince1970)
    // The item itself, something in it and something around it all keep it, in any spelling; so do an old scan
    // and no scan at all.
    let held = [
        item(big.path, .protected), item(big.path + "/f", .hot), item(caches, .protected), item(big.path.uppercased() + "/F", .protected),
    ]
    let reports: [Report?] =
        held.map { Report(scannedAt: now, seconds: 0, items: [$0]) } + [Report(scannedAt: now - 3600, seconds: 0, items: []), nil]
    for report in reports {
        model.lastScan = { report }
        await model.trash(big, warned: [])
        #expect(model.failure?.hasPrefix("big stays: ") == true && model.moved == nil)
        #expect(tree.fm.fileExists(atPath: big.path + "/f"))
        model.failure = nil
    }
    // A neighbour with the same start of name does not.
    #expect(AnalyzeModel.refusal("/h/a", Report(scannedAt: now, seconds: 0, items: [item("/h/ab", .protected)])) == nil)
}

/// Holds a move open until told to go on, so a test can act in between.
private final class Slow: Remover, @unchecked Sendable {
    let inner: any Remover
    let (gate, open) = AsyncStream<Void>.makeStream()
    let (reached, arrive) = AsyncStream<Void>.makeStream()
    init(_ inner: any Remover) { self.inner = inner }
    func plan(_ items: [Item], maxTier: Tier, picked: Set<String>) -> RemovalPlan { inner.plan(items, maxTier: maxTier, picked: picked) }
    func execute(_ plan: RemovalPlan) async throws -> RemovalRecord {
        arrive.yield()
        for await _ in gate { break }
        return try await inner.execute(plan)
    }
    func undo(_ recordID: String) async throws -> UndoResult { try await inner.undo(recordID) }
    func history() -> [RemovalRecord] { inner.history() }
}

@MainActor @Test func onDiskAnalyzeNamesWhatNeedsYourEyeBeforeItGoes() async {
    let tree = AnalyzeTree()
    let model = tree.analyze()
    await model.open(tree.home + "/Library/Caches")
    let big = model.entries[0]
    model.ask(big)
    #expect(model.question?.rows.isEmpty == true)
    let mine = cleanItem(big.path + "/f", .review)
    model.lastScan = { Report(scannedAt: Int64(Date().timeIntervalSince1970), seconds: 0, items: [mine]) }
    // A yes to the question from before the scan does not cover what the scan found.
    await model.trash(big, warned: [])
    #expect(model.moved == nil && model.failure != nil && tree.fm.fileExists(atPath: big.path))
    model.failure = nil
    model.ask(big)
    #expect(model.question?.rows.map(\.path) == [mine.path])
    await model.trash(big, warned: [mine.path])
    #expect(model.moved?.moved.count == 1)
}

@MainActor @Test func onDiskAnalyzeKeepsUndoWhenItCouldNotPutBack() async {
    let tree = AnalyzeTree()
    let model = tree.analyze()
    let big = tree.home + "/Library/Caches/big"
    await model.open(tree.home + "/Library/Caches")
    await model.trash(model.entries[0], warned: [])
    // Something took its place.
    try! tree.fm.createDirectory(atPath: big, withIntermediateDirectories: true)
    await model.undo()
    #expect(model.moved != nil && model.failure?.contains("big could not go back") == true)
    try! tree.fm.removeItem(atPath: big)
    await model.undo()
    #expect(model.moved == nil && tree.fm.fileExists(atPath: big + "/f"))
}

@Test func whatStayedIsNamed() {
    func r(_ n: String) -> Refusal { Refusal(path: "/h/" + n, reason: "in use") }
    #expect([r("a")].stayedLine == "a was left alone.")
    #expect([r("a"), r("b"), r("c"), r("d")].stayedLine == "a, b, and 2 more were left alone.")
}

@MainActor @Test func onDiskAMoveLeavesTheFolderOpenedMeanwhileAlone() async {
    let tree = AnalyzeTree()
    let slow = Slow(tree.remover())
    let model = tree.analyze(slow)
    await model.open(tree.home + "/Library/Caches")
    let picked = model.entries[0]
    let move = Task { await model.trash(picked, warned: []) }
    for await _ in slow.reached { break }
    await model.open(tree.home + "/Documents")
    slow.open.yield()
    await move.value
    #expect(model.moved?.moved.count == 1 && model.entries.map(\.name) == ["thesis"])
    // The folder it came from is read again, not shown from before the move.
    await model.open(tree.home + "/Library/Caches")
    #expect(model.entries.isEmpty)
}

@MainActor @Test func ticksAreSettledOnceCleanRuns() async {
    let slow = Slow(FakeRemover())
    let app = await scanned([cleanItem("/h/a"), cleanItem("/h/b")], slow)
    let clean = Task { await app.clean.clean() }
    for await _ in slow.reached { break }
    app.clean.tick([cleanItem("/h/a")], false)
    #expect(app.clean.isTicked(cleanItem("/h/a")) && !app.clean.canTick, "it is going, so it may not look like it stays")
    slow.open.yield()
    await clean.value
    #expect(slow.history().flatMap(\.moved).count == 2)
}

@MainActor @Test func analyzeSeesItemsTooSmallToShow() async {
    var services = Services.fakes()
    let small = cleanItem("/h/app/settings", .protected)
    let now = Int64(Date().timeIntervalSince1970)
    services.scanForClean = { _ in
        CleanScan(report: Report(scannedAt: now, seconds: 0, items: []), all: Report(scannedAt: now, seconds: 0, items: [small])) { _ in
            RemovalPlan(items: [], refused: [])
        }
    }
    let app = layoutApp(services)
    #expect(app.analyze.lastScan() == nil, "a saved scan is not enough")
    await app.clean.scan()
    #expect(AnalyzeModel.refusal("/h/app", app.analyze.lastScan()) != nil)
}

@MainActor @Test func theOtherListsAreOfferedBeforeTheFirstScan() {
    let texts = layoutApp(.fakes()).besideClean.map(\.text)
    #expect(texts.contains("Left behind by deleted apps") && texts.contains("What a fresh Mac wouldn’t have"))
}

@MainActor @Test func aFolderThatCannotBeReadIsSaid() async {
    let model = AnalyzeTree().analyze()
    await model.open("/nowhere/at/all")
    #expect(model.unreadable && !model.measuring && model.entries.isEmpty)
}

// MARK: Status (Optimize is in OptimizeTests)

@Test func totalsLeaveOutWhatWasPutBack() {
    func record(_ path: String, undone: Bool = false) -> RemovalRecord {
        RemovalRecord(
            id: path, date: Date(), moved: [MovedItem(original: path, trashed: "/t", bytes: 10)], refused: [], undone: undone)
    }
    let t = CleanTotals([record("/Applications/A.app"), record("/h/cache"), record("/h/other", undone: true)])
    #expect(t.bytes == 20 && t.appsRemoved == 1 && t.cleans == 1)
}

@MainActor @Test func statusKeepsAShortHistoryAndSortsTheList() async {
    let status = StatusModel(services: .fakes)
    for i in 0..<60 { status.take(LiveMetrics(takenAt: Date(timeIntervalSince1970: Double(i)))) }
    #expect(status.history.count == StatusModel.kept && status.history.last?.takenAt == Date(timeIntervalSince1970: 59))
    await status.readProcesses()
    status.sort = .cpu
    #expect(status.rows.map(\.cpu) == status.rows.map(\.cpu).sorted(by: >) && !status.rows.isEmpty)
}

// MARK: After a clean

/// Leaves /h/b when it gets to it, and the first time puts back everything but /h/c.
private final class Picky: Remover, @unchecked Sendable {
    let inner = FakeRemover()
    var undos = 0

    func plan(_ items: [Item], maxTier: Tier, picked: Set<String>) -> RemovalPlan { inner.plan(items, maxTier: maxTier, picked: picked) }
    func execute(_ plan: RemovalPlan) async throws -> RemovalRecord {
        var less = plan
        less.items.removeAll { $0.path == "/h/b" }
        var record = try await inner.execute(less)
        record.refused.append(Refusal(path: "/h/b", reason: "in use"))
        return record
    }
    func undo(_ recordID: String) async throws -> UndoResult {
        undos += 1
        // The second time only what is still in the Trash is left to move.
        if undos > 1 { return UndoResult(restored: ["/h/c"], failed: []) }
        var result = try await inner.undo(recordID)
        result.restored.removeAll { $0 == "/h/c" }
        result.failed.append(Refusal(path: "/h/c", reason: "not in the Trash"))
        return result
    }
    func history() -> [RemovalRecord] { inner.history() }
}

@MainActor @Test func anUndoThatLeftSomethingCanBeTriedAgain() async {
    let clean = await scanned([cleanItem("/h/a"), cleanItem("/h/b"), cleanItem("/h/c")], Picky()).clean
    await clean.clean()
    await clean.undo()
    #expect(clean.canRetryUndo)
    var told: [[String]] = []
    clean.onUndone = { told.append($0.moved.map(\.original)) }
    await clean.undo()
    #expect(!clean.canRetryUndo)
    #expect(told == [["/h/c"]], "what came back the first time is not counted twice")
    if case .undone(_, let result) = clean.phase { #expect(Set(result.restored) == ["/h/a", "/h/c"]) } else { Issue.record("not undone") }
}

/// An item whose place an app took again can never go back: the page must still offer the next scan, not Undo alone.
@MainActor @Test func aPartialUndoStillOffersAScan() async throws {
    let app = await scanned([cleanItem("/h/a"), cleanItem("/h/b"), cleanItem("/h/c")], Picky())
    await app.clean.clean()
    await app.clean.undo()
    #expect(app.clean.canRetryUndo)
    let host = NSHostingView(rootView: CleanView().environment(app).frame(width: 900, height: 700))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: .titled, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(700))
    if let out = ProcessInfo.processInfo.environment["CLM_SHOT_OUT"], let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
    }
    // Return is the page's main button: it scans.
    let key = try #require(
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
    #expect(window.performKeyEquivalent(with: key))
    for _ in 0..<100 where app.clean.result != .found { try await Task.sleep(for: .milliseconds(20)) }
    #expect(app.clean.result == .found)
}

@MainActor @Test func whatAFreshLookNoLongerOffersSaysWhyItStayed() async {
    let items = [cleanItem("/h/a"), cleanItem("/h/b")]
    var services = Services.fakes(
        scanner: FakeScanService(report: Report(scannedAt: 1, seconds: 0, items: items)), remover: FakeRemover())
    services.planClean = { _ in RemovalPlan(items: [items[0]], refused: []) }
    let clean = layoutApp(services).clean
    await clean.scan()
    await clean.clean()
    guard case .cleaned(let record) = clean.phase else {
        Issue.record("not cleaned")
        return
    }
    #expect(record.refused.map(\.path) == ["/h/b"] && record.refused.allSatisfy { !$0.reason.isEmpty })
}

@Test func aPathIsInAFolderOnlyByWholeNames() {
    #expect(Paths.isIn(["/h/a"], "/h/a/in/deep") && Paths.isIn(["/h/a"], "/h/a"))
    #expect(!Paths.isIn(["/h/a"], "/h/ab") && !Paths.isIn([], "/h/a"))
}

/// An app's own button moves that app alone, ticked or not, and leaves the apps ticked for the bar as they were.
@MainActor @Test func anAppsOwnButtonMovesOnlyThatApp() async throws {
    let remover = FakeRemover()
    let (app, batch) = await batch(remover, tick: ["Cat"])
    let ant = try #require(app.uninstall.apps.first { $0.name == "Ant" })
    batch.expand(ant)
    let session = try #require(batch.sessions[ant.id])
    await whenObserved { session.removal != nil }
    let items = try #require(session.removal?.items)
    await batch.remove(ant.id, named: Set(items.map(\.path)))
    #expect(remover.history().map { $0.moved.map(\.original) } == [["/Applications/Ant.app", "/h/Library/Caches/Ant"]])
    #expect(batch.ticked == ["/Applications/Cat.app"] && batch.gone(ant.id) != nil)
}

/// What goes changed after the question was asked: the app stays, and the page says so instead of doing nothing.
@MainActor @Test func anAppsOwnButtonSaysWhenItsListChanged() async throws {
    let (app, batch) = await batch(FakeRemover(), tick: [])
    let ant = try #require(app.uninstall.apps.first { $0.name == "Ant" })
    batch.expand(ant)
    let session = try #require(batch.sessions[ant.id])
    await whenObserved { session.removal != nil }
    await batch.remove(ant.id, named: ["/h/Library/Caches/Ant"])
    #expect(batch.gone(ant.id) == nil && batch.failure?.contains("Look at the list and try again") == true)
}

/// One Undo on screen: the bar's for what was just removed together, the row's once the bar shows something else.
@MainActor @Test func aRemovedAppHasOneUndoOnScreen() async throws {
    let (app, batch) = await batch(FakeRemover(), tick: ["Ant"])
    await batch.remove(Set(batch.going.map(\.path)))
    let ant = try #require(app.uninstall.apps.first { $0.name == "Ant" })
    #expect(batch.barUndoes(ant.id))
    let cat = try #require(app.uninstall.apps.first { $0.name == "Cat" })
    batch.toggle(cat)
    #expect(!batch.barUndoes(ant.id), "the bar now counts Cat, so the row has the Undo")
}

/// Says to quit the app until it is quit: its own Quit looks again, and the note goes.
private final class QuitNote: Uninstaller, @unchecked Sendable {
    private let lock = NSLock()
    private var quit = false
    func letGo() { lock.withLock { quit = true } }
    func installedApps() async -> [InstalledApp] { [ThreeApps.app("Ant", 10)] }
    func plan(for app: InstalledApp) async -> UninstallPlan {
        UninstallPlan(app: app, leftovers: [], notes: lock.withLock { quit } ? [] : ["Quit Ant first."])
    }
    func orphans() async -> [Leftover] { [] }
    /// Its leftovers are not on disk: nothing to check again before a move.
    func recheck(_ plan: UninstallPlan, picked: Set<String>) async -> [Refusal] { [] }
}

@MainActor @Test func quittingAnAppFromItsPageTakesTheNoteAway() async throws {
    let uninstaller = QuitNote()
    let app = layoutApp(.fakes(remover: FakeRemover(), uninstaller: uninstaller))
    await app.uninstall.load()
    let ant = try #require(app.uninstall.apps.first)
    app.batch.expand(ant)
    let session = try #require(app.batch.sessions[ant.id])
    await whenObserved { session.removal != nil }
    #expect(session.plan?.notes == ["Quit Ant first."])
    uninstaller.letGo()
    await session.quitApp()
    #expect(session.plan?.notes == [])
}

/// An app picked on the Space map opens Uninstall for it, which takes what it left behind too; it never goes straight
/// to the Trash. An app Uninstall does not list stays, with where to go instead.
@MainActor @Test func onDiskAnalyzeSendsAnAppToUninstall() async throws {
    let tree = AnalyzeTree()
    try tree.fm.createDirectory(atPath: tree.home + "/Library/Caches/Old.app/Contents", withIntermediateDirectories: true)
    let model = tree.analyze()
    var opened: [String] = []
    var listed = true
    model.openUninstall = { path in
        opened.append(path)
        return listed
    }
    await model.open(tree.home + "/Library/Caches")
    let app = try #require(model.entries.first { $0.name == "Old.app" })
    model.ask(app)
    for _ in 0..<100 where opened.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
    #expect(opened == [app.path] && model.question == nil && model.failure == nil)
    listed = false
    model.ask(app)
    for _ in 0..<100 where model.failure == nil { try await Task.sleep(for: .milliseconds(10)) }
    #expect(model.failure?.contains("Uninstall in Apps") == true && model.question == nil)
    // Straight to the move, the app still stays.
    model.failure = nil
    await model.trash(app, warned: [])
    #expect(model.failure?.contains("Uninstall in Apps") == true && model.moved == nil)
    #expect(tree.fm.fileExists(atPath: app.path))
}
