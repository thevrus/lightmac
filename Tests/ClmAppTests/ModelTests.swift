// The app's view models against fakes. Nothing here touches the disk.
import Foundation
import Testing

@testable import CleanKit
@testable import ClmApp

private func item(_ path: String, _ bytes: UInt64, _ tier: Tier = .cold) -> Item {
    var m = Measure()
    m.bytes = bytes
    return Item(
        path: path, rule: "t", name: path, group: "caches", bucket: "caches", cost: .redownload, tier: tier, reasons: [], rebuild: nil,
        measure: m)
}

/// A remover that records what it was asked to move, and can refuse paths.
private final class RecordingRemover: Remover, @unchecked Sendable {
    let lock = NSLock()
    var refuse: [String: String] = [:]
    /// Paths the remover approves in a plan and then refuses at the move itself.
    var refuseAtExecute: [String: String] = [:]
    var log: [String] = []
    var executed: [RemovalPlan] = []
    var records: [RemovalRecord] = []

    func plan(_ items: [Item], maxTier: Tier, picked: Set<String>) -> RemovalPlan {
        let r = lock.withLock {
            log.append("plan")
            return refuse
        }
        return RemovalPlan(
            items: items.filter { r[$0.path] == nil && ($0.tier <= maxTier || picked.contains($0.path)) },
            refused: items.compactMap { i in r[i.path].map { Refusal(path: i.path, reason: $0) } })
    }

    func execute(_ plan: RemovalPlan) async throws -> RemovalRecord {
        lock.withLock {
            let late = refuseAtExecute
            let record = RemovalRecord(
                id: UUID().uuidString, date: Date(),
                moved: plan.items.filter { late[$0.path] == nil }.map {
                    MovedItem(original: $0.path, trashed: "/T/" + $0.path, bytes: $0.bytes)
                },
                refused: plan.refused + plan.items.compactMap { i in late[i.path].map { Refusal(path: i.path, reason: $0) } })
            log.append("execute")
            executed.append(plan)
            records.append(record)
            return record
        }
    }

    func undo(_ recordID: String) async throws -> UndoResult {
        lock.withLock {
            guard let i = records.firstIndex(where: { $0.id == recordID }) else { return UndoResult(restored: [], failed: []) }
            records[i].undone = true
            return UndoResult(restored: records[i].moved.map(\.original), failed: [])
        }
    }

    func history() -> [RemovalRecord] { lock.withLock { records } }
}

private final class Counter: @unchecked Sendable {
    let lock = NSLock()
    var n = 0
    func next() -> Int {
        lock.withLock {
            n += 1; return n
        }
    }
}

@MainActor private func settings(emptyTrash: Bool = false) -> AppSettings {
    let d = UserDefaults(suiteName: testSuite("clmfm-tests"))!
    let s = AppSettings(defaults: d)
    s.emptyTrashWhenCleaning = emptyTrash
    return s
}

// MARK: - Appearance

@MainActor @Test func appearanceIsDarkUntilChosenAndIsKept() {
    let name = testSuite("clmfm-tests")
    let d = UserDefaults(suiteName: name)!
    defer { d.removePersistentDomain(forName: name) }
    #expect(AppSettings(defaults: d).appearance == .dark)
    AppSettings(defaults: d).appearance = .light
    #expect(AppSettings(defaults: d).appearance == .light)
    // A value from another version is the default look, not a crash.
    d.set("sepia", forKey: AppSettings.appearanceKey)
    #expect(AppSettings(defaults: d).appearance == .dark)
}

// MARK: - Clean

@MainActor @Test func theCleanPlanComesFromTheUnfilteredScanNotTheShownReport() async {
    // The shown report is filtered by size and lacks the small item; the plan must still hold it.
    let shown = Report(scannedAt: 0, seconds: 0, items: [item("/h/big", 5_000_000_000)])
    let remover = RecordingRemover()
    let calls = Counter()
    let services = Services.fakes(
        scanner: FakeScanService(report: shown), remover: remover,
        planClean: { tier in
            _ = calls.next()
            return remover.plan([item("/h/big", 5_000_000_000), item("/h/small", 10)], maxTier: tier, picked: [])
        })
    let model = CleanModel(services: services, removals: Removals(), settings: settings())
    await model.scan()
    #expect(calls.n == 1)
    #expect(model.plan?.items.map(\.path) == ["/h/big", "/h/small"])
    #expect(model.plan?.bytes == 5_000_000_010)
    #expect(model.report?.items.count == 1)
}

/// The remover refuses a temporary folder that is not this account's own (`/var/folders`), so Clean never counts or lists
/// what is there: not in the one number, not in any Details list, not offered by Deep Clean.
@MainActor @Test func perUserTempItemsAreNeverShownOnClean() async {
    func tempItem(_ path: String, _ bytes: UInt64, _ tier: Tier) -> Item {
        var i = item(path, bytes, tier)
        i.reasons = [KeepSafe.perUserTempReason]
        return i
    }
    let temp = "/private/var/folders/zz/abc/C/clang/ModuleCache"
    // An expansion item never passes KeepSafe: its path alone keeps it off Clean.
    let found = [
        item("/h/a", 100), tempItem(temp, 5_000_000_000, .cold), tempItem("/private/var/folders/zz/abc/T/old", 7, .review),
        item("/var/folders/zz/abc/C/provider-found", 9),
    ]
    let remover = RecordingRemover()
    let services = Services.fakes(
        scanner: FakeScanService(report: Report(scannedAt: 0, seconds: 0, items: found)), remover: remover,
        planClean: { tier in remover.plan(found, maxTier: tier, picked: []) })
    let model = CleanModel(services: services, removals: Removals(), settings: settings())
    await model.scan()
    #expect(CleanModel.cannotTake(found[1]))
    #expect(!CleanModel.cannotTake(found[0]))
    #expect(model.plan?.items.map(\.path) == ["/h/a"])
    #expect(model.plan?.bytes == 100)
    for filter in DetailsFilter.allCases {
        #expect(!model.items(filter).contains { $0.path.hasPrefix("/private/var/folders/") }, "\(filter)")
    }
}

@MainActor @Test func oneScanFeedsTheScreenAndThePlan() async {
    let scanner = SteppedScanner()
    let model = CleanModel(services: .fakes(scanner: scanner), removals: Removals(), settings: settings())
    await model.scan()
    #expect(scanner.scans.n == 1)
    #expect(model.plan?.items.map(\.path) == ["/h/a"])
}

@MainActor @Test func theScanSaysHowManyProjectsItChecked() async {
    let scanner = SteppedScanner(stop: .projects(done: 34, total: 62))
    let model = CleanModel(services: .fakes(scanner: scanner), removals: Removals(), settings: settings())
    #expect(model.scanFraction == nil)
    let run = Task { await model.scan() }
    while model.progress == nil { await Task.yield() }
    #expect(model.scanLine == "Checking your projects, 34 of 62")
    #expect(model.scanFraction == 34.0 / 62.0)
    #expect(model.bytesSoFar == nil, "nothing is added up yet, so no number is shown")
    scanner.go.finish()
    await run.value
    #expect(model.scanFraction == nil)
}

/// Reports one stage, then waits for the test when it was given one.
private final class SteppedScanner: ScanService, @unchecked Sendable {
    let scans = Counter()
    let go: AsyncStream<Void>.Continuation
    private let wait: AsyncStream<Void>
    private let stop: ScanProgress.Stage?

    init(stop: ScanProgress.Stage? = nil) {
        self.stop = stop
        (wait, go) = AsyncStream<Void>.makeStream()
    }

    func scan(progress: (@Sendable (ScanProgress) -> Void)?) async -> Report {
        _ = scans.next()
        if let stop {
            progress?(ScanProgress(stage: stop, foldersRead: 0, bytesFound: 0))
            for await _ in wait {}
        }
        return Report(scannedAt: 0, seconds: 0, items: [item("/h/a", 100)])
    }
}

@MainActor @Test func cleanPlansAgainAndNeverMovesMoreThanWasShown() async {
    let remover = RecordingRemover()
    let calls = Counter()
    let services = Services.fakes(
        remover: remover,
        planClean: { tier in
            // The second plan finds a new item the user never saw.
            let extra = calls.next() > 1 ? [item("/h/new", 99)] : []
            return remover.plan([item("/h/a", 100)] + extra, maxTier: tier, picked: [])
        })
    let model = CleanModel(services: services, removals: Removals(), settings: settings())
    await model.scan()
    await model.clean()
    #expect(calls.n == 2)
    #expect(remover.executed.map { $0.items.map(\.path) } == [["/h/a"]])
    guard case .cleaned(let record) = model.phase else { Issue.record("not cleaned"); return }
    #expect(record.bytes == 100)
}

@MainActor @Test func afterACleanOnlyWhatWasShownAndStayedIsListed() async {
    let remover = RecordingRemover()
    let calls = Counter()
    let services = Services.fakes(
        remover: remover,
        planClean: { _ in
            let held = calls.next() > 1
            return RemovalPlan(
                items: held ? [item("/h/a", 100)] : [item("/h/a", 100), item("/h/b", 5)],
                refused: [Refusal(path: "/h/models", reason: "review")] + (held ? [Refusal(path: "/h/b", reason: "in use")] : []))
        })
    let model = CleanModel(services: services, removals: Removals(), settings: settings())
    await model.scan()
    await model.clean()
    guard case .cleaned(let record) = model.phase else { Issue.record("not cleaned"); return }
    #expect(record.refused.map(\.path) == ["/h/b"])
}

@MainActor @Test func cleanNeverMovesAnItemAboveIdle() async {
    let remover = RecordingRemover()
    let services = Services.fakes(remover: remover, planClean: { _ in RemovalPlan(items: [item("/h/hot", 1, .review)], refused: []) })
    let model = CleanModel(services: services, removals: Removals(), settings: settings())
    await model.scan()
    await model.clean()
    #expect(remover.executed.isEmpty)
    #expect(model.failure != nil)
}

@MainActor @Test func theTrashIsEmptiedOnlyWhenTheSettingIsOn() async {
    let emptied = Counter()
    let trash = TrashControl(
        usage: { TrashShare(fromClmfm: 0, total: 0) },
        empty: { _, confirmed in
            guard confirmed else { return "not confirmed" }
            _ = emptied.next(); return nil
        })
    // Setting on or off, `clean()` alone never empties: only the dialog's yes does, and only with the setting on.
    for (on, confirmed) in [(false, false), (true, false), (false, true), (true, true)] {
        let model = CleanModel(
            services: .fakes(remover: RecordingRemover(), trash: trash), removals: Removals(), settings: settings(emptyTrash: on))
        await model.scan()
        if confirmed { await model.clean(emptyTrashConfirmed: true) } else { await model.clean() }
        #expect(model.trashEmptied == (on && confirmed))
        guard case .cleaned = model.phase else {
            Issue.record("not cleaned")
            return
        }
    }
    #expect(emptied.n == 1)
}

@MainActor @Test func theFirstScreenShowsTheSavedReportUntilTheScanEnds() async {
    let saved = Report(scannedAt: 1_700_000_000, seconds: 1, items: [item("/h/a", 300), item("/h/r", 900, .review)])
    let model = CleanModel(services: .fakes(lastReport: saved), removals: Removals(), settings: settings())
    await model.showPrevious()
    #expect(model.previousBytes == 300)
    #expect(model.previousDate == Date(timeIntervalSince1970: 1_700_000_000))
    await model.scan()
    #expect(model.previous == nil)
}

@MainActor @Test func cleanSaysWhatGrewSinceTheLastScanAndWhichListHoldsIt() async throws {
    let was = Fakes.comparable(Report(scannedAt: 1, seconds: 1, items: [item("/h/a", 1_000_000_000)]))
    let now = Report(scannedAt: 2, seconds: 1, items: [item("/h/a", 1_000_000_000), item("/h/r", 6_000_000_000, .review)])
    let services = Services.fakes(scanner: FakeScanService(report: now), lastReport: was)
    let model = CleanModel(services: services, removals: Removals(), settings: settings())
    await model.showPrevious()
    await model.scan()
    let grew = try #require(model.grewLine)
    #expect(grew.text == "/h/r grew by 6.0 GB since the last scan" && grew.list == .review && grew.search == "/h/r")
    // Scanned again with nothing new, there is nothing to say; nor after a first scan.
    await model.scan()
    #expect(model.grewLine == nil)
    let first = CleanModel(services: .fakes(scanner: FakeScanService(report: now)), removals: Removals(), settings: settings())
    await first.scan()
    #expect(first.grewLine == nil)
    // What an undo put back did not grow, and a list with something hidden from it is no measure.
    let undone = Removals()
    let after = CleanModel(services: services, removals: undone, settings: settings())
    await after.showPrevious()
    _ = try? await undone.undo("x", with: services.remover)
    await after.scan()
    #expect(after.grewLine == nil && after.report?.scope != nil)
    // An undo made with `clm`: the journal tells.
    let remover = RecordingRemover()
    let moved = try await remover.execute(RemovalPlan(items: [item("/h/r", 1)], refused: []))
    let journaled = Services.fakes(scanner: FakeScanService(report: now), remover: remover, lastReport: was)
    let other = CleanModel(services: journaled, removals: Removals(), settings: settings())
    await other.showPrevious()
    _ = try await remover.undo(moved.id)
    await other.scan()
    #expect(other.grewLine == nil && other.report?.scope != nil)
    after.applyIgnores(IgnoreList(paths: ["/h/r"]))
    #expect(after.report?.scope == nil)
}

@MainActor @Test func undoOffersTheNewestRemovalWhateverTheHistoryOrder() async throws {
    let remover = RecordingRemover()
    let old = try await remover.execute(RemovalPlan(items: [item("/h/old", 1)], refused: []))
    try await Task.sleep(for: .milliseconds(5))
    let new = try await remover.execute(RemovalPlan(items: [item("/h/new", 2)], refused: []))
    remover.records.reverse()  // the real remover lists newest first
    let model = CleanModel(services: .fakes(remover: remover), removals: Removals(), settings: settings())
    await model.refreshUndoable()
    #expect(model.undoable?.id == new.id)
    #expect(model.undoable?.id != old.id)
}

// MARK: - Uninstall

@MainActor @Test func tickingAHeldLeftoverWaitsForConfirmation() async throws {
    let model = UninstallModel(services: .fakes(remover: RecordingRemover()), removals: Removals())
    await model.load()
    await model.planSelected()
    let held = try #require(model.plan?.leftovers.first { !$0.preselected })
    model.set(held, ticked: true)
    #expect(!model.ticked.contains(held.id))
    #expect(model.pendingHeld == held)
    model.confirmHeld()
    #expect(model.ticked.contains(held.id))
    #expect(model.pendingHeld == nil)
    // A preselected one ticks straight away.
    let sure = try #require(model.plan?.leftovers.first { $0.preselected })
    model.set(sure, ticked: false)
    model.set(sure, ticked: true)
    #expect(model.pendingHeld == nil && model.ticked.contains(sure.id))
}

@MainActor @Test func theWillRemoveTotalIsTheRemoversPlan() async throws {
    let remover = RecordingRemover()
    remover.refuse["~/Library/Caches/com.tinyspeck.slackmacgap"] = "open in another app"
    let model = UninstallModel(services: .fakes(remover: remover), removals: Removals())
    await model.load()
    await model.planSelected()
    // The app (512 MB) and one of the two ticked leftovers (890 MB); the refused one is not counted.
    #expect(model.willRemoveBytes == 512_000_000 + 890_000_000)
}

@MainActor @Test func aRefusedAppBundleMovesNothing() async throws {
    let remover = RecordingRemover()
    remover.refuse["/Applications/Slack.app"] = "owned by root"
    let model = UninstallModel(services: .fakes(remover: remover), removals: Removals())
    await model.load()
    await model.planSelected()
    #expect(model.appRefusal?.reason == "owned by root")
    await model.uninstall()
    let record = try #require(model.removed["/Applications/Slack.app"])
    #expect(record.moved.isEmpty)
    #expect(record.refused.contains { $0.path == "/Applications/Slack.app" })
    #expect(record.refused.contains { $0.reason == "kept because the app itself cannot be removed" })
}

@MainActor @Test func uninstallUndoGoesThroughTheRemoversHistory() async throws {
    let remover = RecordingRemover()
    let model = UninstallModel(services: .fakes(remover: remover), removals: Removals())
    await model.load()
    await model.planSelected()
    await model.uninstall()
    let history = HistoryModel(services: .fakes(remover: remover), removals: Removals())
    await history.refresh()
    let record = try #require(history.records.first)
    await history.undo(record)
    #expect(history.records.first?.undone == true)
}

@MainActor @Test func historyGroupsByDayAndOpensOnlyWhatCanBeUndone() async throws {
    func record(_ id: String, _ date: Date, undone: Bool = false) -> RemovalRecord {
        RemovalRecord(
            id: id, date: date, moved: [MovedItem(original: "/h/" + id, trashed: "/t/" + id, bytes: 5)], refused: [], undone: undone)
    }
    let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_760_000_000))!
    let before = noon.addingTimeInterval(-86_400)
    let remover = RecordingRemover()
    remover.records = [
        record("a", before), record("b", noon), record("c", noon.addingTimeInterval(60)),
        record("d", noon.addingTimeInterval(-3 * 86_400), undone: true),
    ]
    let history = HistoryModel(services: .fakes(remover: remover, stillInTrash: { $0.id == "b" }), removals: Removals())
    await history.refresh()
    let days = history.days
    #expect(days.map { $0.records.map(\.id) } == [["c", "b"], ["a"], ["d"]])
    #expect(days[0].bytes == 10)
    #expect(days.map(history.startsOpen) == [true, false, false])
    #expect(days.map(history.state) == [nil, "Trash emptied", "Put back"])
    #expect(history.note(days[0]) == "2 cleans \u{00B7} 1 can be undone")
    #expect(history.note(days[1]) == "1 clean \u{00B7} Trash emptied")
    await history.undo(try #require(days[0].records.last))
    #expect(history.startsOpen(history.days[0]), "the day does not close over the Undo just pressed")
}

// MARK: - Fresh

@MainActor @Test func theFreshScoreLeavesOutGuessesAndAIModels() async {
    let model = FreshModel(services: .fakes())
    await model.load()
    #expect(model.score == FreshScore(bytes: 1_400_000_000 + 4_000 + 1_100_000_000, items: 3))
    #expect(model.guesses.map(\.path) == ["~/.oldtool"])
    #expect(model.aiModels.map(\.path) == ["~/.ollama/models"])
    let grouped = model.groups.flatMap(\.findings).map(\.path)
    #expect(!grouped.contains("~/.oldtool") && !grouped.contains("~/.ollama/models"))
}

@MainActor @Test func withoutABaselineFreshSaysSo() async {
    let model = FreshModel(services: .fakes(fresh: nil))
    await model.load()
    #expect(model.phase == .unavailable)
}

// MARK: - Review fixes

@MainActor @Test func anAppRefusedAtTheMoveTakesItsLeftoversBack() async throws {
    // The plan approves the bundle; the move itself refuses it (in use by then). Its leftovers must not stay moved.
    let remover = RecordingRemover()
    remover.refuseAtExecute["/Applications/Slack.app"] = "in use by Slack Helper"
    let model = UninstallModel(services: .fakes(remover: remover), removals: Removals())
    await model.load()
    await model.planSelected()
    #expect(model.appRefusal == nil)
    await model.uninstall()
    let record = try #require(model.removed["/Applications/Slack.app"])
    #expect(record.moved.isEmpty)
    #expect(record.refused.contains { $0.path == "/Applications/Slack.app" && $0.reason == "in use by Slack Helper" })
    #expect(remover.records.count == 1 && remover.records[0].undone)
    #expect(model.stranded.isEmpty)
}

@MainActor @Test func anItemHeldInTheShownPlanNeverMovesBecauseItsHolderQuit() async throws {
    let held = "~/Library/Caches/com.tinyspeck.slackmacgap"
    let remover = RecordingRemover()
    remover.refuse[held] = "open in another app"
    let model = UninstallModel(services: .fakes(remover: remover), removals: Removals())
    await model.load()
    await model.planSelected()
    #expect(model.removal?.items.contains { $0.path == held } == false)
    remover.refuse = [:]  // the holder quit: a new plan would now approve it
    await model.uninstall()
    let moved = try #require(remover.executed.last).items.map(\.path)
    #expect(moved.contains("/Applications/Slack.app"))
    #expect(!moved.contains(held))
}

@MainActor @Test func undoIsNotOfferedOnceTheItemsLeftTheTrash() async throws {
    let remover = RecordingRemover()
    _ = try await remover.execute(RemovalPlan(items: [item("/h/a", 1)], refused: []))
    let services = Services.fakes(remover: remover, stillInTrash: { _ in false })
    let clean = CleanModel(services: services, removals: Removals(), settings: settings())
    await clean.refreshUndoable()
    #expect(clean.undoable == nil)
    let history = HistoryModel(services: services, removals: Removals())
    await history.refresh()
    #expect(history.inTrash.isEmpty)
    await history.undo(try #require(history.records.first))
    #expect(remover.records[0].undone == false)
}

@MainActor @Test func aCleanUndoneElsewhereStopsOfferingUndo() async throws {
    let remover = RecordingRemover()
    let clean = CleanModel(services: .fakes(remover: remover), removals: Removals(), settings: settings())
    await clean.scan()
    await clean.clean()
    guard case .cleaned(let record) = clean.phase else {
        Issue.record("not cleaned")
        return
    }
    #expect(clean.undoable?.id == record.id)
    _ = try await remover.undo(record.id)  // History did it
    await clean.refreshUndoable()
    #expect(clean.undoable == nil)
    if case .cleaned = clean.phase { Issue.record("still offers Undo for an undone clean") }
}

@MainActor @Test func noOtherScreenPlansBetweenACleansPlanAndItsMove() async throws {
    let remover = RecordingRemover()
    let removals = Removals()
    let services = Services.fakes(
        remover: remover,
        planClean: { tier in
            let plan = remover.plan([item("/h/a", 100)], maxTier: tier, picked: [])
            try? await Task.sleep(for: .milliseconds(150))  // room for another screen to plan in between
            return plan
        })
    let clean = CleanModel(services: services, removals: removals, settings: settings())
    let uninstall = UninstallModel(services: services, removals: removals)
    await clean.scan()
    await uninstall.load()
    await uninstall.planSelected()
    remover.lock.withLock { remover.log = [] }
    async let cleaning: Void = clean.clean()
    try await Task.sleep(for: .milliseconds(40))
    await uninstall.planRemoval()
    await cleaning
    #expect(remover.log == ["plan", "execute", "plan"])
}

// MARK: - Quit hint

/// After a clean, one quiet line names the open app whose quitting would free the most more (priorities 11c).
@MainActor @Test func aCleanNamesTheAppToQuitOnlyWhileItRuns() async {
    var held = item("/h/slack", 1_200_000_000, .hot)
    held.appHold = AppHold(app: "Slack", tier: .cold)
    let found = [item("/h/a", 100), held]
    let remover = RecordingRemover()
    let services = Services.fakes(
        scanner: FakeScanService(report: Report(scannedAt: 0, seconds: 0, items: found)), remover: remover,
        planClean: { tier in remover.plan(found, maxTier: tier, picked: []) })
    let model = CleanModel(services: services, removals: Removals(), settings: settings())
    model.runningApps = { ["Slack": "Slack"] }
    await model.scan()
    await model.clean()
    #expect(model.quitHint?.line == "Quit Slack to free 1.2 GB more.")
    // The hint is words only: the held item never joined the clean.
    #expect(remover.executed.last?.items.map(\.path) == ["/h/a"])
    // Quit before the clean ended: no line.
    model.runningApps = { [:] }
    await model.scan()
    await model.clean()
    #expect(model.quitHint == nil)
}

// MARK: - Empty Trash

/// A Trash that only counts: it is never the user's. `left` is what stays after emptying (a locked item).
private func fakeTrash(
    _ emptied: Counter, holds: UInt64 = 5_000, left: UInt64 = 0, fails: Bool = false, failsPartWay: Bool = false,
    waits: DispatchSemaphore? = nil
) -> TrashControl {
    let state = Counter()
    return TrashControl(
        usage: { TrashShare(fromClmfm: 0, total: state.lock.withLock { state.n } > 0 ? left : holds) },
        empty: { _, confirmed in
            guard confirmed else { return "not confirmed" }
            _ = emptied.next()
            waits?.wait()
            if fails { throw ExecErrorStub() }
            _ = state.next()
            if failsPartWay { throw ExecErrorStub() }
            return nil
        }, folders: ["/nonexistent-test-trash"])
}

private struct ExecErrorStub: LocalizedError {
    var errorDescription: String? { "Finder did not empty the Trash" }
}

@MainActor @Test func emptyTrashNeedsTheConfirmation() async {
    let emptied = Counter()
    let remover = RecordingRemover()
    let model = CleanModel(
        services: .fakes(remover: remover, trash: fakeTrash(emptied), stillInTrash: { _ in true }), removals: Removals(),
        settings: settings())
    await model.scan()
    await model.clean()
    #expect(await model.emptyTrash(confirmed: false) == .notConfirmed)
    #expect(emptied.n == 0)
    #expect(!model.trashEmptied)
    #expect(model.undoable != nil)
}

@MainActor @Test func emptyTrashCallsFinderOnceAndEndsUndo() async {
    let emptied = Counter()
    let remover = RecordingRemover()
    let removals = Removals()
    let services = Services.fakes(remover: remover, trash: fakeTrash(emptied), stillInTrash: { _ in true })
    let model = CleanModel(services: services, removals: removals, settings: settings())
    let history = HistoryModel(services: services, removals: removals)
    await model.scan()
    await model.clean()
    #expect(model.undoable != nil)
    #expect(await model.emptyTrash(confirmed: true) == .freed(5_000))
    #expect(emptied.n == 1)
    #expect(model.trashEmptied)
    #expect(model.trashFreed == 5_000)
    // The fake still says the items are in the Trash: Undo stops because the Trash was emptied, not by luck.
    #expect(model.undoable == nil)
    await model.undo()
    #expect(remover.records.allSatisfy { !$0.undone })
    await history.refresh()
    #expect(history.inTrash.isEmpty)
    #expect(history.trashUsage?.total == 0)
    #expect(emptied.n == 1)
}

@MainActor @Test func emptyTrashSaysWhatStayedOrWhyItFailed() async {
    let partly = await Removals().emptyTrash(fakeTrash(Counter(), holds: 5_000, left: 1_000), confirmed: true)
    #expect(partly == .partly(freed: 4_000, left: 1_000))
    #expect(partly.problem?.contains("stayed in the Trash") == true)
    let removals = Removals()
    let failed = await removals.emptyTrash(fakeTrash(Counter(), fails: true), confirmed: true)
    #expect(failed.problem?.hasPrefix("Finder did not empty the Trash") == true)
    // Nothing was emptied, so Undo stays as it was.
    #expect(removals.trashEmptiedAt == nil)
}

@MainActor @Test func aFinderErrorAfterSomeWentIsPartlyAndEndsUndo() async {
    let removals = Removals()
    let result = await removals.emptyTrash(fakeTrash(Counter(), holds: 5_000, left: 1_000, failsPartWay: true), confirmed: true)
    #expect(result == .partly(freed: 4_000, left: 1_000))
    #expect(removals.trashEmptiedAt != nil)
}

@MainActor @Test func undoAndASecondEmptyAreRefusedWhileTheTrashEmpties() async throws {
    let emptied = Counter()
    let gate = DispatchSemaphore(value: 0)
    let remover = RecordingRemover()
    let removals = Removals()
    let services = Services.fakes(remover: remover, trash: fakeTrash(emptied, waits: gate), stillInTrash: { _ in true })
    let model = CleanModel(services: services, removals: removals, settings: settings())
    let history = HistoryModel(services: services, removals: removals)
    await model.scan()
    await model.clean()
    await history.refresh()
    let record = try #require(history.records.first)
    let running = Task { await model.emptyTrash(confirmed: true) }
    while emptied.lock.withLock({ emptied.n }) == 0 { try await Task.sleep(for: .milliseconds(5)) }
    #expect(removals.emptying && model.emptyingTrash && history.emptying)
    // Refused, not queued: had they waited at the gate they would run after the Trash is gone.
    await model.undo()
    await history.undo(record)
    #expect(await removals.emptyTrash(services.trash, confirmed: true) == .busy)
    gate.signal()
    #expect(await running.value == .freed(5_000))
    #expect(!removals.emptying)
    #expect(remover.records.allSatisfy { !$0.undone })
    #expect(emptied.n == 1)
}

/// The fake remover, telling each move and pausing after it, so a watcher on the main actor sees every step.
private struct PacedRemover: Remover {
    let inner = FakeRemover()
    func plan(_ items: [Item], maxTier: Tier, picked: Set<String>) -> RemovalPlan { inner.plan(items, maxTier: maxTier, picked: picked) }
    func execute(_ plan: RemovalPlan) async throws -> RemovalRecord { try await inner.execute(plan) }
    func execute(_ plan: RemovalPlan, progress: @escaping @Sendable (UInt64) -> Void) async throws -> RemovalRecord {
        var moved: UInt64 = 0
        for item in plan.items {
            moved += item.bytes
            progress(moved)
            try? await Task.sleep(for: .milliseconds(30))
        }
        return try await inner.execute(plan)
    }
    func undo(_ recordID: String) async throws -> UndoResult { try await inner.undo(recordID) }
    func history() -> [RemovalRecord] { inner.history() }
}

@MainActor @Test func cleanShowsProgressThatRisesToTheTotalAndUndoStillWorks() async {
    let remover = PacedRemover()
    let items = [item("/h/a", 100), item("/h/b", 300), item("/h/c", 600)]
    let services = Services.fakes(remover: remover, planClean: { tier in remover.plan(items, maxTier: tier, picked: []) })
    let model = CleanModel(services: services, removals: Removals(), settings: settings())
    await model.scan()
    #expect(model.cleanProgress == nil)
    let cleaning = Task { await model.clean() }
    var seen: [CleanModel.CleanProgress] = []
    while true {
        if let p = model.cleanProgress, seen.last != p { seen.append(p) }
        if case .cleaned = model.phase { break }
        await Task.yield()
    }
    await cleaning.value
    let moved = seen.compactMap { if case .moving(let m, let t) = $0 { (m, t) } else { nil } }
    #expect(seen.first == .checking)
    #expect(moved.allSatisfy { $0.1 == 1000 } && moved.map(\.0) == moved.map(\.0).sorted())
    #expect(moved.last?.0 == 1000)
    // Done, the button's progress is gone; Undo puts back exactly what moved.
    #expect(model.cleanProgress == nil)
    guard case .cleaned(let record) = model.phase else { Issue.record("not cleaned"); return }
    #expect(record.bytes == 1000)
    await model.undo()
    guard case .undone(_, let result) = model.phase else { Issue.record("not undone"); return }
    #expect(Set(result.restored) == ["/h/a", "/h/b", "/h/c"])
}
