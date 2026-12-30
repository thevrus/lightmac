// Deep Clean: what it offers, what it costs, and that only what the question listed moves.
// The last part runs the real scanner and remover in a temp tree with its own Trash folder.
import AppKit
import Foundation
import SwiftUI
import Synchronization
import Testing

@testable import CleanExec
@testable import CleanKit
@testable import ClmApp

private let home = Paths.home
private let day: Int64 = 86_400

private func cache(
    _ path: String, _ bytes: UInt64 = 1_000_000_000, _ tier: Tier = .warm, cost: Cost = .rebuild, bucket: String = "caches",
    rule: String = "r", rebuild: String? = "the next build", newest: Int64 = 1_000, reasons: [String] = []
) -> Item {
    var m = Measure()
    m.bytes = bytes
    m.newest = newest
    return Item(
        path: home + "/" + path, rule: rule, name: path, group: "", bucket: bucket, cost: cost, tier: tier, reasons: reasons,
        rebuild: rebuild, measure: m)
}

private func report(_ items: [Item]) -> Report { Report(scannedAt: 1, seconds: 0, items: items) }

/// A scan that finds whatever it is told to find next.
private final class NextScan: ScanService, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Item]
    init(_ items: [Item]) { self.items = items }
    func now(_ next: [Item]) { lock.withLock { items = next } }
    func scan(progress: (@Sendable (ScanProgress) -> Void)?) async -> Report { report(lock.withLock { items }) }
}

@MainActor private func scanned(_ scan: NextScan, _ remover: any Remover = FakeRemover(), ignore: any IgnoreStore = MemoryIgnoreStore())
    async -> AppModel
{
    let app = layoutApp(.fakes(scanner: scan, remover: remover, ignore: ignore))
    await app.clean.scan()
    return app
}

/// Answers the open question with the rows that start ticked, as a person who only clicks the button does.
@MainActor private func yes(_ app: AppModel) async throws {
    let question = try #require(app.deep.question)
    question.answer(Set(question.rows.filter { $0.ticked == true }.map(\.id)))
    // The move runs in a task of its own.
    for _ in 0..<500 where app.deep.record == nil && app.deep.failure == nil { try await Task.sleep(for: .milliseconds(10)) }
    await app.deep.idle()
}

// MARK: What is offered

@Test func deepCleanOffersOnlyWarmCaches() {
    let items = [
        cache("a/warm"), cache("a/hot", .max / 8, .hot), cache("a/review", 9, .review), cache("a/mine", 9, .protected),
        cache("a/cold", 9_000_000_000, .cold), cache("a/junk", 9_000_000_000, .junk), cache("a/idle", 9_000_000_000, .idle),
        cache("app/node_modules"), cache("a/data", cost: .data), cache("a/tree", bucket: "worktrees"), cache("a/tiny", 1_000),
    ]
    #expect(DeepClean.offers(items).map(\.path) == [home + "/a/warm"])
    // Temp folders outside the home are never moved, so they are not offered either.
    var outside = cache("x")
    outside.path = "/private/var/folders/x/T/jest"
    #expect(DeepClean.offers([outside]).isEmpty)
}

@Test func nestedFindingsAreOneRowCountedOnce() {
    let items = [
        cache("g/caches", 3_000_000_000, newest: 10), cache("g/caches/8.11.1", 700_000_000, newest: 20),
        // Below the size that gets a row of its own, and something Clean would take: both go along.
        cache("g/caches/8.11.1/tiny", 1_000), cache("g/caches/old", 50_000_000, .cold), cache("g/caches-2", 40_000_000),
    ]
    let offers = DeepClean.offers(items)
    #expect(offers.map(\.path) == [home + "/g/caches", home + "/g/caches-2"])
    #expect(offers[0].bytes == 3_750_001_000 && offers[0].used == Date(timeIntervalSince1970: 1_000))
}

@Test func aCacheAroundSomethingThatStaysIsNotOffered() {
    let stays = [
        cache("g/c/in", 1, .hot), cache("g/c/in", 1, .review), cache("g/c/in", 1, .protected), cache("g/c/node_modules", 1, .cold),
    ]
    for held in stays {
        // The neighbour inside it has nothing to do with that, and can still go.
        #expect(DeepClean.offers([cache("g/c"), held, cache("g/c/other")]).map(\.path) == [home + "/g/c/other"])
    }
}

@Test func onlyWhatComesBackByItselfStartsTicked() {
    func hard(_ i: Item) -> String? { DeepClean.offers([i]).first.map { $0.hard ?? "" } }
    #expect(hard(cache("a")) == "" && hard(cache("a", cost: .redownload)) == "" && hard(cache("a", cost: .none)) == "")
    let costly = [
        cache("a", cost: .redownload, rebuild: nil), cache("a", cost: .redownload, bucket: "ai"),
        cache("a", 6_000_000_000, cost: .redownload), cache("a", rule: "unity.library"),
        cache("a", cost: .redownload, rule: "browsers.playwright", rebuild: "npx playwright install"),
    ]
    for item in costly { #expect(hard(item)?.hasPrefix("Not selected: ") == true, "\(item.rule) \(item.bucket)") }
    // A costly one inside makes the whole row costly.
    #expect(DeepClean.offers([cache("g"), cache("g/in", rule: "unity.library")]).first?.hard != nil)
}

@MainActor @Test func theRowCountsWhatStartsTickedAndHasAFloor() async {
    let app = await scanned(NextScan([cache("a", 600_000_000), cache("b", 9_000_000_000, rule: "unity.library"), cache("c", 5, .junk)]))
    #expect(app.deep.isWorthIt && app.deep.bytes == 600_000_000)
    #expect(app.deep.title(nothingElse: false) == "600 MB more, used recently")
    #expect(app.deep.title(nothingElse: true) == "600 MB can still go to the Trash", "nothing to clean must not sound like a clean Mac")
    #expect(!(await scanned(NextScan([cache("a", 499_000_000)]))).deep.isWorthIt)
}

@Test func theWayBackReadsWellForCommandsAndSentences() {
    #expect(DeepClean.back(cache("a", cost: .redownload, rebuild: "pnpm install")) == "Downloads again: pnpm install")
    #expect(DeepClean.back(cache("a", rebuild: "Refilled by the next build")) == "Rebuilds on this Mac. Refilled by the next build")
    #expect(DeepClean.back(cache("a", rebuild: nil)) == "Rebuilds on this Mac")
}

@Test func onlyCachesThatRebuildThemselvesAreOffered() {
    let never = ["deps", "containers", "android", "elsewhere"].map { cache("a", bucket: $0) } + [cache("a", rule: "simulator.devices")]
    for item in never {
        #expect(DeepClean.why(item) != nil && DeepClean.offers([item]).isEmpty, "\(item.rule) \(item.bucket)")
        // One inside a cache keeps that cache too: it would go along without a row of its own.
        var inside = item
        inside.path = home + "/g/in"
        #expect(DeepClean.offers([cache("g"), inside]).isEmpty, "\(item.rule) \(item.bucket)")
    }
}

// MARK: Clean's number and this one never count the same file

/// A warm cache with old folders inside, which Clean takes by itself.
private let mixed = [cache("g", 2_000_000_000), cache("g/old", 600_000_000, .cold), cache("j", 100_000_000, .junk)]

@MainActor @Test func theOneNumberCountsTheRecentRowOnce() async throws {
    let app = await scanned(NextScan(mixed))
    #expect(app.clean.chosenBytes == 2_700_000_000, "the old folder inside counts once, in its row")
    #expect(app.clean.chosen.map(\.path).sorted() == [home + "/g", home + "/j"])
    #expect(app.deep.bytes == 2_000_000_000, "the old folder inside is in Clean’s number already")
    app.deep.ask()
    #expect(app.deep.question?.rows.first?.size == "2.6 GB", "the question names all that moves")
}

@MainActor @Test func afterDeepCleanTheCleanButtonCountsOnlyWhatIsStillThere() async throws {
    let app = await scanned(NextScan(mixed))
    app.deep.ask()
    try await yes(app)
    #expect(app.clean.chosenBytes == 100_000_000 && app.clean.chosen.map(\.path) == [home + "/j"])
    #expect(app.clean.items(.clean).map(\.path) == [home + "/j"])
    await app.deep.undo()
    #expect(app.removals.undos == 1, "Clean is told, and what stays in the Trash is not deleted by itself")
    #expect(app.clean.chosenBytes == 2_700_000_000 && app.clean.chosen.count == 2, "Undo brings Clean’s items back")
    #expect(app.deep.bytes == 2_000_000_000)
}

@MainActor @Test func aCleanThatEmptiesTheTrashEndsDeepCleansUndo() async throws {
    let emptied = Flag()
    let app = layoutApp(
        .fakes(
            scanner: NextScan([cache("a"), cache("j", 5, .junk)]),
            trash: TrashControl(
                usage: { TrashShare(fromClmfm: 0, total: 0) },
                empty: { _, _ in
                    emptied.raise()
                    return nil
                }),
            stillInTrash: { _ in !emptied.up }))
    app.settings.emptyTrashWhenCleaning = true
    await app.clean.scan()
    app.deep.ask()
    try await yes(app)
    #expect(app.deep.canUndo)
    await app.clean.clean(emptyTrashConfirmed: true)
    #expect(app.clean.trashEmptied && !app.deep.canUndo && app.deep.resultTitle == "1.0 GB freed")
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var raised = false
    var up: Bool { lock.withLock { raised } }
    func raise() { lock.withLock { raised = true } }
}

@MainActor @Test func theQuestionAndTheResultSayWhenTheNextCleanEndsUndo() async throws {
    let model = DeepCleanModel(services: .fakes(scanner: NextScan([cache("a")])), removals: Removals())
    model.adopt([cache("a")])
    for (on, words) in [(false, "Until then, Undo puts everything back."), (true, "The next Clean empties it too")] {
        model.cleanEmptiesTrash = { on }
        model.ask()
        #expect(model.question?.message.contains("Empty the Trash to get the space. " + words) == true)
    }
    await model.move(model.offers)
    #expect(model.resultNote.contains("The next Clean empties it too"))
}

@MainActor @Test func whileXcodeIsOpenItsFoldersStartUnselected() throws {
    let model = DeepCleanModel(services: .fakes(), removals: Removals())
    var open = true
    model.readXcodeIsOpen = { open }
    // As the rules file them: Xcode's own rules, ours and the ported ones (bucket xcode), and the caches it shares with Swift and the simulators.
    let xcodes = [
        cache("x", rule: "xcode.derived-data"), cache("y", bucket: "xcode", rule: "clmfm.xcode.derived-data-folder"),
        cache("p", rule: "swift.swiftpm-cache"), cache("s", rule: "simulator.caches"), cache("r", rule: "simulator.runtimes"),
        cache("m", bucket: "xcode", rule: "ported.dev.simulator-runtime-cache"), cache("b", bucket: "xcode"),
    ]
    model.adopt(xcodes + [cache("a")])
    #expect(model.bytes == 1_000_000_000)
    model.ask()
    #expect(model.question?.rows.map(\.ticked) == [true] + xcodes.map { _ in false }, "\(model.question?.rows.map(\.path) ?? [])")
    #expect(model.question?.rows.last?.note.contains("Xcode is open") == true)
    open = false
    model.ask()
    #expect(model.question?.rows.allSatisfy { $0.ticked == true } == true && model.bytes == 8_000_000_000)
}

@MainActor @Test func aCacheHoldingWhatYouLeftOutOfCleanStartsUnselected() async throws {
    let app = await scanned(NextScan([cache("g"), cache("g/old", 600_000_000, .cold), cache("h")]))
    app.clean.tick(app.clean.chosen.filter { $0.path == home + "/g" }, false)
    #expect(app.deep.bytes == 1_000_000_000, "only the cache that holds nothing left out")
    app.deep.ask()
    let rows = try #require(app.deep.question?.rows)
    #expect(rows.map(\.path) == [home + "/h", home + "/g"] && rows.map(\.ticked) == [true, false])
    #expect(rows[1].note.contains("Not selected: holds ~/g, which you left out of Clean"))
}

@MainActor @Test func noSizeIsShownWhileAScanRuns() async {
    let scan = SlowScan(report([cache("a", 3_000_000_000), cache("j", 300_000_000, .junk)]))
    let app = layoutApp(.fakes(scanner: scan))
    let run = Task { await app.clean.scan() }
    while app.clean.progress == nil { await Task.yield() }
    #expect(app.clean.headline.bytes == nil && app.clean.headline.words == "Scanning this Mac")
    // Whatever the headline shows while a scan streams, it does not roll: a rolling digit is drawn blurred.
    #expect(app.clean.isScanning)
    scan.go()
    await run.value
    #expect(app.clean.headline.bytes == 3_300_000_000, "the recent cache is in the one number")
    #expect(!app.clean.isScanning, "the result rolls into place once")
}

/// Says it has measured a lot, then waits for the test.
private final class SlowScan: ScanService, @unchecked Sendable {
    let result: Report
    private let (wait, open) = AsyncStream<Void>.makeStream()
    init(_ result: Report) { self.result = result }
    func go() { open.finish() }
    func scan(progress: (@Sendable (ScanProgress) -> Void)?) async -> Report {
        progress?(ScanProgress(stage: .measuring, foldersRead: 9_000, bytesFound: 36_600_000_000))
        for await _ in wait {}
        return result
    }
}

@MainActor @Test func keptNamesWhatIsLeftAndNotWhatDeepCleanOffers() async {
    let app = await scanned(
        NextScan([cache("a"), cache("h", 4_000_000_000, .hot), cache("r", 2_000_000_000, .review), cache("j", 5, .junk)]))
    #expect(app.clean.items(.kept).map(\.path) == [home + "/h"])
    #expect(app.clean.note(.kept) == "In use 4.0 GB" && app.clean.note(.review) == "r 2.0 GB")
}

@MainActor @Test func keptSaysWhyByReasonAndListsNameTheLargestGroups() async {
    let app = await scanned(
        NextScan([
            cache("h1", 4_000_000_000, .hot), cache("h2", 3_000_000_000, .hot), cache("mine", 2_000_000_000, .protected),
            cache("app/node_modules", 1_000_000_000, .hot),
        ]))
    #expect(app.clean.note(.kept) == "In use 7.0 GB · Yours 2.0 GB · Projects 1.0 GB")
    let many = ["a", "b", "c", "d"].enumerated().map { cache($1, UInt64(4 - $0) * 1_000_000_000, .review) }
    #expect(CleanModel.largest(many, by: CleanModel.kind) == "a 4.0 GB · b 3.0 GB · c 2.0 GB", "three at most, largest first")
}

// MARK: Overview

private let disk = (free: UInt64(169_000_000_000), total: UInt64(926_000_000_000))

/// A Trash that holds `bytes` until it is emptied.
private final class FakeTrash: @unchecked Sendable {
    private let lock = NSLock()
    private var held: UInt64?
    init(_ bytes: UInt64?) { held = bytes }
    var control: TrashControl {
        TrashControl(
            usage: { TrashShare(fromClmfm: 0, total: self.lock.withLock { self.held }) },
            empty: { _, confirmed in
                guard confirmed else { return "not confirmed" }
                self.lock.withLock { self.held = 0 }
                return nil
            })
    }
}

@MainActor private func overviewed(_ items: [Item], xcodeOpen: Bool = false, trash: FakeTrash = FakeTrash(nil)) async -> AppModel {
    let app = layoutApp(.fakes(scanner: NextScan(items), remover: FakeRemover(), trash: trash.control))
    app.clean.readDisk = { disk }
    app.deep.readXcodeIsOpen = { xcodeOpen }
    await app.clean.scan()
    return app
}

/// Only the page that says when a clean leaves the Trash lets it leave: AI Tools promises that nothing is deleted.
@MainActor @Test func onlyACleanWhosePageShowsTheDayExpires() async throws {
    for shows in [false, true] {
        let app = await overviewed([cache("a/old", 2_000_000_000, .cold)])
        await app.clean.clean(showsDay: shows)
        guard case .cleaned(let record) = app.clean.phase else {
            Issue.record("nothing moved")
            return
        }
        #expect((app.settings.leavesTrash(record) != nil) == shows)
        await app.clean.undo()
        #expect(app.settings.leavesTrash(record) == nil, "wanted back: never deleted, even when Undo fails")
    }
}

/// An Undo that failed still says the person wants it back, and none starts on what is being deleted.
@MainActor @Test func undoAndTheWeeksEndNeverMeetHalfway() async throws {
    let asked = Asked()
    var trash = FakeTrash(nil).control
    trash.expiry = .init(
        setAside: { ids in
            asked.ids.withLock { $0.append(ids) }
            return ExpiryBatch()
        },
        delete: { _ in
            // Deleting takes as long as the test needs.
            asked.go.wait()
            return ExpiredMoves()
        })
    let remover = FakeRemover()
    let app = layoutApp(.fakes(scanner: NextScan([cache("a/old", 2_000_000_000, .cold)]), remover: remover, trash: trash))
    let item = cache("a/old", 2_000_000_000, .cold)
    func moved() async throws -> RemovalRecord {
        let record = try await remover.execute(remover.plan([item], maxTier: .idle, picked: []))
        app.settings.willExpire(record)
        return record
    }
    let later = Date().addingTimeInterval(8 * 86_400)
    let wanted = try await moved()
    // This remover does not know the removal: the Undo fails whole.
    _ = try await app.removals.undo(wanted.id, with: FakeRemover())
    let old = try await moved()
    async let expiring = app.history.expireMoved(app.settings, now: later)
    while asked.ids.withLock({ $0.isEmpty }) { await Task.yield() }
    #expect(asked.ids.withLock { $0 } == [[old.id]])
    #expect(!app.removals.mayUndo(old))
    let late = try await app.removals.undo(old.id, with: remover)
    #expect(late.restored.isEmpty && late.failed.count == 1)
    #expect(remover.history().first { $0.id == old.id }?.undone == false)
    asked.go.signal()
    _ = await expiring
    #expect(app.removals.leaving.isEmpty)
}

private final class Asked: Sendable {
    let ids = Mutex<[Set<String>]>([])
    let go = DispatchSemaphore(value: 0)
}

/// What can go, as paths: everything the buttons on screen would move.
@MainActor private func going(_ app: AppModel) -> [String] {
    app.clean.plan?.items.map(\.path) ?? []
}

@MainActor @Test func theBarAddsUpToTheDiskAndCountsNothingTwice() async throws {
    let app = await overviewed([
        cache("j", 1_000_000_000, .junk), cache("w", 3_000_000_000), cache("w/old", 500_000_000, .cold),
        cache("r", 2_000_000_000, .review), cache("h", 4_000_000_000, .hot), cache("mine", 6_000_000_000, .protected),
    ])
    let o = try #require(app.overview)
    #expect(o.canGo + o.decide + o.kept + o.other + o.free == o.total)
    #expect(o.parts.reduce(0) { $0 + $1.bytes } + o.free == o.total)
    #expect(o.canGo == app.clean.chosenBytes, "the bar says what the one number says")
    #expect(o.canGo == 4_500_000_000 && o.decide == 2_000_000_000 && o.kept == 10_000_000_000)
    // No path is in two parts, nor inside a path of another part.
    let parts = [going(app), app.clean.items(.review).map(\.path), app.clean.items(.kept).map(\.path)]
    for (i, a) in parts.enumerated() {
        for (j, b) in parts.enumerated() where i != j {
            for path in a { #expect(!Paths.isIn(Set(b), path), "\(path) is counted twice") }
        }
    }
}

@MainActor @Test func whatTheUserUnticksStaysInItsKindAsNotSelected() async throws {
    let app = await overviewed([cache("j", 1_000_000_000, .junk), cache("c", 2_000_000_000, .cold), cache("h", 4_000_000_000, .hot)])
    let before = try #require(app.overview)
    let j = try #require(app.clean.plan?.items.first { $0.path == home + "/j" })
    app.clean.tick([j], false)
    let o = try #require(app.overview)
    #expect(o.canGo == before.canGo - 1_000_000_000 && o.notChosen == 1_000_000_000)
    #expect(o.other == before.other, "never in the grey rest")
    #expect(o.kept == before.kept)
    #expect(o.canGo + o.notChosen + o.decide + o.kept + o.other + o.free == o.total)
    let part = try #require(o.parts.first { $0.name == "Not selected" })
    #expect(!part.chosen && part.bytes == 1_000_000_000)
}

@MainActor @Test func theBarCountsOnlyTheStartupDisk() async throws {
    // A volume name nothing mounts: only its name is looked at, never anything inside.
    let elsewhere = "/Volumes/clm-fixture-" + UUID().uuidString
    var review = cache("r", 5_000_000_000, .review), mine = cache("m", 7_000_000_000, .protected)
    review.path = elsewhere + "/models"
    mine.path = elsewhere + "/photos"
    let app = await overviewed([cache("j", 1_000_000_000, .junk), cache("r2", 2_000_000_000, .review), review, mine])
    let o = try #require(app.overview)
    #expect(o.decide == 2_000_000_000 && o.kept == 0)
    #expect(app.clean.heldBack == nil, "the line says what the bar says")
    #expect(app.clean.items(.review).count == 2, "the lists still show both volumes")
    #expect(!Disk.onStartupVolume(elsewhere + "/x") && Disk.onStartupVolume(home + "/x") && Disk.onStartupVolume("~/x"))
}

@MainActor @Test func theBarSaysWhatTheOneNumberSays() async throws {
    let app = await overviewed([cache("w", 3_000_000_000), cache("j", 100_000_000, .junk)])
    let o = try #require(app.overview)
    #expect(o.canGo == app.clean.chosenBytes && o.canGo == 3_100_000_000)
}

@MainActor @Test func nothingInTheTrashIsOfferedOrCountedAgain() async throws {
    let app = await overviewed([
        cache(".Trash/movie.mov", 6_000_000_000, .review, cost: .data), cache(".Trash/old", 1_000_000_000, .junk),
        cache("r", 2_000_000_000, .review), cache("j", 1_000_000_000, .junk),
    ])
    #expect(app.clean.trashBytes == 7_000_000_000)
    let trash = home + "/.Trash"
    #expect(app.clean.items(.review).map(\.path) == [home + "/r"])
    #expect(!(app.clean.plan?.items ?? []).contains { Paths.isIn([trash], $0.path) })
    #expect(app.clean.items(.kept).isEmpty && app.clean.heldBack?.bytes ?? 0 < 6_000_000_000)
    #expect(app.clean.everything?.items.count == 4, "Analyze still sees the Trash, to warn before a move")
    #expect(try #require(app.overview).decide == 2_000_000_000)
}

@MainActor @Test func theTrashRowFollowsTheTrashAfterItIsEmptied() async throws {
    let trash = FakeTrash(7_000_000_000)
    let app = await overviewed([cache(".Trash/movie.mov", 6_000_000_000, .review), cache("j", 1_000_000_000, .junk)], trash: trash)
    #expect(app.clean.trashBytes == 7_000_000_000, "the Trash’s own size wins over the scan’s")
    app.settings.emptyTrashWhenCleaning = true
    await app.clean.clean(emptyTrashConfirmed: true)
    #expect(app.clean.trashEmptied)
    #expect(app.clean.trashBytes == 0, "an emptied Trash hides the row")
}

@MainActor @Test func aTrashThatCannotBeReadKeepsTheScansMeasure() async {
    let app = await overviewed([cache(".Trash/movie.mov", 6_000_000_000, .review)])
    #expect(app.clean.trashBytes == 6_000_000_000)
}

@MainActor @Test func theBarWaitsForAResultAndForTheDisk() async {
    let app = layoutApp(.fakes(scanner: NextScan([cache("j", 1_000_000_000, .junk)]), remover: FakeRemover()))
    app.clean.readDisk = { nil }
    #expect(app.overview == nil)
    await app.clean.scan()
    #expect(app.overview == nil, "no disk, no bar")
}

@Test func scanAgeSaysJustNowThenMinutes() {
    let now = Date(timeIntervalSince1970: 1_000_000)
    #expect(scanAge(nil, now: now) == "" && scanAge(0, now: now) == "")
    #expect(scanAge(1_000_000 - 59, now: now) == "Scanned just now")
    #expect(scanAge(1_000_000 - 120, now: now).hasPrefix("Scanned ") && scanAge(1_000_000 - 120, now: now).contains("2"))
}

@Test func otherNeverGoesBelowNothing() {
    let o = Overview(canGo: 50, decide: 50, kept: 50, free: 900, total: 1_000)
    #expect(o.other == 0)
}

@MainActor @Test func cleanKeepsItsOwnItemsInsideARowThatStartsUnselected() async throws {
    let remover = FakeRemover()
    let app = layoutApp(
        .fakes(
            scanner: NextScan([
                cache("x", 2_000_000_000, rule: "xcode.derived-data"), cache("x/old", 600_000_000, .cold), cache("a", 3_000_000_000),
                cache("j", 100_000_000, .junk),
            ]), remover: remover))
    app.deep.readXcodeIsOpen = { true }
    await app.clean.scan()
    #expect(app.clean.chosen.map(\.path).sorted() == [home + "/a", home + "/j", home + "/x/old"], "the Xcode row is not in Clean")
    await app.clean.clean()
    #expect(Set(remover.history().flatMap(\.moved).map(\.original)) == [home + "/a", home + "/j", home + "/x/old"])
}

@MainActor @Test func keptHidesOnlyRowsThatCleanListsAsRecent() async {
    // However small, a cache that starts ticked is in Ready to clean; the unselected one stays in Kept.
    let small = await scanned(NextScan([cache("a", 300_000_000), cache("u", 6_000_000_000, rule: "unity.library")]))
    #expect(small.clean.items(.kept).isEmpty)
    #expect(Set(small.clean.items(.clean).map(\.path)) == [home + "/a", home + "/u"])
    #expect(small.clean.chosen.map(\.path) == [home + "/a"], "the slow one starts unticked")
}

@MainActor @Test func theButtonOnlyAsksAndNamesEveryRowWithItsCost() async throws {
    let remover = FakeRemover()
    let app = await scanned(
        NextScan([cache("a", 2_000_000_000, rebuild: "swift build"), cache("b", rule: "unity.library"), cache("c", 3_000_000_000, .hot)]),
        remover)
    let number = app.clean.chosenBytes
    app.deep.ask()
    let q = try #require(app.deep.question)
    #expect(q.rows.map(\.path) == [home + "/a", home + "/b"] && q.rows.map(\.ticked) == [true, false])
    #expect(q.rows[0].note.contains("last used") && q.rows[0].note.contains("Rebuilds on this Mac: swift build"))
    #expect(q.rows[0].size == "2.0 GB")
    #expect(q.rows[1].note.contains("Not selected: "))
    #expect(q.totalLine([q.rows[0].id]) == "1 of 2 selected, 2.0 GB" && q.totalLine([]) == "Nothing is selected")
    #expect(remover.history().isEmpty && app.clean.chosenBytes == number)
    // With every box cleared the answer moves nothing.
    q.answer([])
    try await Task.sleep(for: .milliseconds(50))
    #expect(remover.history().isEmpty && !app.deep.working)
}

@MainActor @Test func aScanBehindTheQuestionAddsNothing() async throws {
    let remover = FakeRemover()
    let scan = NextScan([cache("a")])
    let app = await scanned(scan, remover)
    app.deep.ask()
    scan.now([cache("a"), cache("new"), cache("junk", 5, .junk)])
    await app.clean.scan()
    #expect(app.deep.offers.count == 2 && app.deep.question != nil)
    try await yes(app)
    #expect(remover.history().flatMap(\.moved).map(\.original) == [home + "/a"])
}

@MainActor @Test func eachRowIsJudgedAgainAndWhatStaysSaysWhy() async throws {
    let remover = FakeRemover()
    let names = ["ok", "hot", "run", "new", "big", "gone", "holds", "mine"]
    let scan = NextScan(names.map { cache($0) })
    let app = await scanned(scan, remover)
    app.deep.ask()
    scan.now([
        cache("ok"), cache("hot", tier: .hot, reasons: ["last changed 2 min ago"]),
        cache("run", tier: .hot, reasons: ["gradle is running"]),
        cache("new", newest: 2_000), cache("big", 2_000_000_000), cache("holds"), cache("holds/in", 1, .review),
        cache("mine", tier: .review),
    ])
    try await yes(app)
    let record = try #require(app.deep.record)
    #expect(record.moved.map(\.original) == [home + "/ok"])
    let why = Dictionary(uniqueKeysWithValues: record.refused.map { (($0.path as NSString).lastPathComponent, $0.reason) })
    #expect(Set(why.keys) == Set(names).subtracting(["ok"]))
    #expect(why["hot"] == "in use now: last changed 2 min ago" && why["run"] == "in use now: gradle is running")
    #expect(why["new"] == "changed since you were asked" && why["big"] == "changed since you were asked")
    #expect(why["gone"]?.contains("does not find it") == true && why["holds"]?.contains("which stays") == true)
}

private func cache(_ path: String, tier: Tier, reasons: [String] = []) -> Item { cache(path, 1_000_000_000, tier, reasons: reasons) }

@MainActor @Test func oneClickCleanStillTakesNoWarmItemOutsideItsRows() async {
    let remover = FakeRemover()
    let app = await scanned(NextScan([cache("a", rule: "unity.library"), cache("j", 5, .junk)]), remover)
    await app.clean.clean()
    #expect(remover.history().flatMap(\.moved).map(\.original) == [home + "/j"])
    #expect(app.deep.offers.count == 1, "the second row is still there after Clean")
}

@MainActor @Test func deepCleanSaysInTheTrashAndUndoBringsTheOfferBack() async throws {
    let remover = FakeRemover()
    let app = await scanned(NextScan([cache("a", 2_000_000_000), cache("j", 5, .junk)]), remover)
    app.deep.ask()
    try await yes(app)
    #expect(app.deep.resultTitle == "2.0 GB more in the Trash" && app.deep.canUndo)
    #expect(app.clean.items(.kept).isEmpty, "what is in the Trash is not listed as kept")
    app.deep.ask()
    await app.deep.undo()
    #expect(app.deep.record == nil && app.deep.isWorthIt && app.clean.items(.kept).isEmpty, "offered again, so not kept")
    #expect(remover.history().map(\.undone) == [true])
}

@MainActor @Test func undoneInHistoryOrEmptiedInFinderIsNoticed() async throws {
    let remover = FakeRemover()
    let app = await scanned(NextScan([cache("a")]), remover)
    app.deep.ask()
    try await yes(app)
    _ = try await remover.undo(try #require(app.deep.record).id)
    await app.deep.refresh()
    #expect(app.deep.record == nil)

    let emptied = DeepCleanModel(services: .fakes(scanner: NextScan([cache("a")]), stillInTrash: { _ in false }), removals: Removals())
    emptied.adopt([cache("a")])
    await emptied.move(emptied.offers)
    await emptied.refresh()
    #expect(emptied.resultTitle == "1.0 GB freed" && !emptied.canUndo)
}

@MainActor @Test func cleaningInsideAnOfferedCacheTakesItOffTheRow() async {
    // Clean just changed that folder, so a move now would be refused: better not to offer it.
    let app = await scanned(NextScan([cache("g"), cache("g/old", 50_000_000, .cold), cache("b")]))
    #expect(app.deep.offers.count == 2)
    let b = app.clean.chosen.filter { $0.path == home + "/b" }
    app.clean.tick(b, false)
    await app.clean.clean()
    #expect(app.deep.offers.map(\.path) == [home + "/b"], "Clean moved g with what was in it; b was left out")
}

// MARK: The ignore list

@MainActor @Test func theQuestionNamesWhatTheIgnoreListKeeps() async throws {
    let store = MemoryIgnoreStore()
    let app = await scanned(NextScan([cache("a"), cache("b"), cache("c")]), ignore: store)
    // Changed behind the app's back, after the scan.
    try store.add(home + "/a")
    try store.add(home + "/b/mine")
    app.deep.ask()
    let q = try #require(app.deep.question)
    #expect(q.rows.map(\.path) == [home + "/c", home + "/b"] && q.rows.map(\.ticked) == [true, nil])
    #expect(q.rows[1].note.contains("~/b/mine, which you chose to hide"))
}

/// A home in the system temp folder, its own Trash folder, real rules, the real scanner and the real remover.
private final class DeepTree: @unchecked Sendable {
    let root = NSTemporaryDirectory() + "clm-deep-" + UUID().uuidString
    var home: String { root + "/home" }
    let fm = FileManager.default
    /// What another app holds open, relative to the caches folder.
    let open: String?
    private let lock = NSLock()
    private var list = IgnoreList()

    init(open: String? = nil) {
        self.open = open
        for dir in ["one", "two", "two/inner"] { write("Library/Caches/\(dir)/f") }
        let rules = root + "/Rules/test"
        try! fm.createDirectory(atPath: rules, withIntermediateDirectories: true)
        let toml = ["one", "two", "two/inner"].map {
            """
            [[rule]]
            id = "t.\($0.replacingOccurrences(of: "/", with: "-"))"
            name = "\($0)"
            bucket = "caches"
            kind = "path"
            paths = ["\(home)/Library/Caches/\($0)"]
            cost = "rebuild"
            """
        }
        try! Data(toml.joined(separator: "\n").utf8).write(to: URL(fileURLWithPath: rules + "/t.toml"))
        age(days: 2)
    }
    deinit { try? fm.removeItem(atPath: root) }

    func write(_ rel: String, bytes: Int = 12_000_000) {
        let path = home + "/" + rel
        try! fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try! Data(repeating: 1, count: bytes).write(to: URL(fileURLWithPath: path))
    }
    func age(days: Double) {
        let caches = home + "/Library/Caches"
        for rel in fm.subpaths(atPath: caches) ?? [] {
            try! fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -days * 86_400)], ofItemAtPath: caches + "/" + rel)
        }
    }
    func there(_ rel: String) -> Bool { fm.fileExists(atPath: home + "/Library/Caches/" + rel) }
    func ignore(_ change: @Sendable (inout IgnoreList) -> Void) { lock.withLock { change(&list) } }
    var ignored: IgnoreList { lock.withLock { list } }

    /// `scanKnowsTheList` false: the scan ran with an older list, so only Deep Clean's own check can stop it.
    @MainActor func model(scanKnowsTheList: Bool = true) -> DeepCleanModel {
        let open = open.map { [(path: Paths.fold(Paths.real(home)! + "/Library/Caches/" + $0), by: "tool")] } ?? []
        let remover = TrashRemover(
            guardian: RemovalGuard(home: home, allowed: [], uid: getuid(), openFiles: { _ in OpenFiles(held: open) }),
            mover: FolderTrash(folder: root + "/Trash"))
        var services = Services.fakes(remover: remover, ignore: Reader(tree: self))
        let catalog = Catalog.load(from: URL(fileURLWithPath: root + "/Rules"))
        services.scanForClean = { [unowned self] progress in
            var options = ScanOptions()
            options.index = .off
            options.ignore = scanKnowsTheList ? ignored : IgnoreList()
            options.home = home
            let scan = Scanner(catalog: catalog, options: options).runAll(progress: progress)
            return CleanScan(report: scan.report, all: scan.all) { _ in RemovalPlan(items: [], refused: []) }
        }
        scan = services.scanForClean
        return DeepCleanModel(services: services, removals: Removals(), home: home)
    }
    @MainActor var scan: (@Sendable (@escaping @Sendable (ScanProgress) -> Void) async -> CleanScan)!
    @MainActor func adopt(_ model: DeepCleanModel) async { model.adopt(await scan { _ in }.all.items) }

    struct Reader: IgnoreStore {
        unowned let tree: DeepTree
        func list() -> IgnoreList { tree.ignored }
        func add(_ entry: String) throws {}
        func remove(_ entry: String) throws {}
    }
}

@MainActor @Test func onDiskDeepCleanMovesWhatWasAskedAndUndoPutsItBack() async throws {
    let tree = DeepTree()
    let model = tree.model()
    await tree.adopt(model)
    #expect(model.offers.map(\.name) == ["two", "one"], "the folder inside is part of its row")
    let two = try #require(model.offers.first)
    await model.move([two])
    let record = try #require(model.record)
    #expect(record.moved.map(\.original) == [two.path] && record.refused.isEmpty && record.bytes == two.bytes)
    #expect(!tree.there("two") && tree.there("one/f"))
    await model.undo()
    #expect(model.record == nil && tree.there("two/inner/f") && tree.there("one/f"))
}

@MainActor @Test func onDiskWhatChangedOrIsOpenStays() async throws {
    let tree = DeepTree()
    let model = tree.model()
    await tree.adopt(model)
    tree.write("Library/Caches/two/inner/more", bytes: 10)
    await model.move(model.offers)
    #expect(model.record?.moved.map(\.original) == [tree.home + "/Library/Caches/one"])
    #expect(model.record?.refused.first?.reason.hasPrefix("in use now: ") == true && tree.there("two/inner/f"))
}

@MainActor @Test func onDiskNothingGoesAloneFromAFolderInUse() async throws {
    // The remover refuses the row, and would still take the folder inside it. The question never named that one.
    let tree = DeepTree(open: "two/f")
    let model = tree.model()
    await tree.adopt(model)
    await model.move(model.offers)
    #expect(model.record?.moved.map(\.original) == [tree.home + "/Library/Caches/one"])
    #expect(model.record?.refused.map(\.path) == [tree.home + "/Library/Caches/two"])
    #expect(model.record?.refused.first?.reason.contains("tool") == true && tree.there("two/inner/f"))
}

@MainActor @Test func onDiskTheIgnoreListKeepsFoldersWholeAtTheMove() async throws {
    // After the question: the ignored path itself, one inside a row that no rule knows, one whose rule is ignored,
    // and a list that cannot be read. With a scan that knows the list and with one that does not.
    typealias Change = @Sendable (inout IgnoreList, String) -> Void
    let itself: Change = { list, home in list.paths = [home + "/Library/Caches/two"] }
    let inside: Change = { list, home in list.paths = [home + "/Library/Caches/two/f"] }
    let otherCase: Change = { list, home in list.paths = [home + "/LIBRARY/Caches/Two/Inner"] }
    let byRule: Change = { list, _ in list.rules = ["t.two-inner"] }
    let damaged: Change = { list, _ in list.damaged = true }
    let holds = "which you chose to hide"
    let changes = [
        ("on your hidden list", itself), (holds, inside), (holds, otherCase), (holds, byRule), ("can’t be read", damaged),
    ]
    for knows in [true, false] {
        for (reason, change) in changes {
            let tree = DeepTree()
            let model = tree.model(scanKnowsTheList: knows)
            await tree.adopt(model)
            let two = try #require(model.offers.first { $0.name == "two" })
            let path = tree.home
            tree.ignore { change(&$0, path) }
            await model.move([two])
            #expect(model.record?.moved.isEmpty == true && tree.there("two/inner/f") && tree.there("two/f"))
            let said = model.record?.refused.first?.reason ?? ""
            // A scan that dropped the folder inside by its rule says it through the folder's tier.
            #expect(said.contains(reason) || said.contains("you chose to hide"), "\(said)")
        }
    }
}

@MainActor @Test func onDiskAnUnreadableIgnoreListIsSaidInsteadOfAsking() async {
    let tree = DeepTree()
    let model = tree.model()
    await tree.adopt(model)
    tree.ignore { $0.damaged = true }
    model.ask()
    #expect(model.question == nil && model.failure?.contains("can’t be read") == true)
}

@Test func anIgnoreListKnowsWhatAFolderHolds() {
    let list = IgnoreList(paths: ["/h/a/b"])
    #expect(list.holds(path: "/h/a") == "/h/a/b" && list.holds(path: "/H/A/B") == "/h/a/b")
    #expect(list.holds(path: "/h/a/b/c") == nil && list.holds(path: "/h/a/bc") == nil && list.hides(path: "/h/a/b/c"))
}

/// Clean, mid-scan, waits for Deep Clean; Deep Clean, before its gate, waits for Clean. Deep Clean's wait must not
/// count as Deep Clean at work, or the two wait for each other forever.
@MainActor @Test func deepCleanWaitingForAScanDoesNotHoldCleansWait() async {
    var services = Services.fakes
    services.scanForClean = Services.fakes(scanner: NextScan([cache("a")])).scanForClean
    let app = AppModel(services: services)
    let deep = app.deep
    deep.adopt([cache("a")])
    let scansDone = deep.waitForScans
    deep.waitForScans = {
        // What a Clean scan started meanwhile does before it goes on.
        await app.clean.waitForBackground?()
        await scansDone?()
    }
    Task { await deep.move(deep.offers) }
    await whenObserved { deep.record != nil }
    #expect(deep.record != nil, "Deep Clean finished instead of waiting for Clean forever")
}

// MARK: One number, one button: the recently used caches Deep Clean would select are rows of Clean

@MainActor @Test func preTickedRecentCachesAreInTheOneNumber() async throws {
    let app = await scanned(NextScan([cache("w", 2_000_000_000), cache("j", 1_000_000_000, .junk)]))
    #expect(app.clean.headline.bytes == 3_000_000_000)
    let row = try #require(app.clean.plan?.items.first { $0.path == home + "/w" })
    #expect(row.bucket == CleanModel.recentBucket && app.clean.isTicked(row))
    #expect(Bucket.reason(row.bucket)?.contains("next start is a bit slower") == true, "the slower start is said once, on the row")
}

@MainActor @Test func aCachesManyEntriesAreOneLineWithOneTickAndEachPathStillGoes() async throws {
    func entry(_ path: String, _ bytes: UInt64, rule: String = "bun.cache", reason: String = "fresh") -> Item {
        var item = cache(path, bytes, rule: rule, reasons: [reason, "shared"])
        item.name = "Bun install cache, entry"
        return item
    }
    let remover = FakeRemover()
    let app = await scanned(
        NextScan([
            entry("bun/a", 1_000_000_000), entry("bun/b", 2_000_000_000, reason: "older"), entry("bun/@scope/c", 3_000_000_000),
            entry("other/d", 1_000_000_000), entry("bun/e", 1_000_000_000, rule: "npm.cache"),
            cache("bun/f", 1_500_000_000, rule: "bun.cache"),
        ]), remover)
    let model = app.clean
    let group = try #require(ItemGroup.of(model.items(.clean)).first { $0.id == CleanModel.recentBucket })
    let folds = ItemFold.of(group)
    // Another folder, another rule and another name each keep a line.
    #expect(folds.map(\.items.count).sorted() == [1, 1, 1, 3])
    #expect(folds.flatMap(\.items).map(\.path).sorted() == group.items.map(\.path).sorted(), "no path is lost")
    let bun = try #require(folds.first)
    #expect(bun.items.count == 3 && bun.bytes == 6_000_000_000 && bun.name == "Bun install cache" && bun.folder == home + "/bun")
    #expect(bun.why.contains("shared") && !bun.why.contains("fresh"), "only what is true of all of them")
    let all = try #require(model.headline.bytes)
    model.set(bun.items, false, .clean)
    #expect(bun.items.allSatisfy { !model.isTicked($0) } && model.headline.bytes == all - bun.bytes)
    model.set([bun.items[0]], true, .clean)
    #expect(bun.items.filter(model.isTicked).count == 1, "one of them alone is still possible")
    model.set(bun.items, true, .clean)
    #expect(bun.items.allSatisfy(model.isTicked) && model.headline.bytes == all)
    await model.clean()
    #expect(Set(remover.history().flatMap(\.moved).map(\.original)).isSuperset(of: bun.items.map(\.path)), "each path goes by itself")
    // Any other group lists every item: one that needs a decision is never one of many.
    #expect(ItemFold.of(ItemGroup(id: "caches", title: "", items: bun.items)).count == 3)
}

@MainActor @Test func untickingAFoldedLineKeepsEveryPathInItThroughTheClean() async throws {
    let paths = (0..<40).map { "bun/\($0)" }
    let items = paths.map { path in
        var item = cache(path, 50_000_000, rule: "bun.cache")
        item.name = "Bun install cache, entry"
        return item
    }
    let remover = FakeRemover()
    let app = await scanned(NextScan(items + [cache("w", 2_000_000_000)]), remover)
    let group = try #require(ItemGroup.of(app.clean.items(.clean)).first { $0.id == CleanModel.recentBucket })
    let fold = try #require(ItemFold.of(group).first { $0.items.count == 40 })
    app.clean.set(fold.items, false, .clean)
    await app.clean.clean()
    #expect(remover.history().flatMap(\.moved).map(\.original) == [home + "/w"])
}

/// The list behind a row's (i) draws its ticks and pictures: unticking changes the picture of the list, and a list with
/// neither column would not change. Its rows are under no `Fold`, so nothing else tells them their columns.
@MainActor @Test func theListBehindARowsInfoDrawsItsTicksAndPictures() async throws {
    let app = await scanned(NextScan([cache("a", 2_000_000_000), cache("b", 1_000_000_000)]))
    let group = try #require(ItemGroup.of(app.clean.items(.clean)).first { $0.id == CleanModel.recentBucket })
    func picture(_ ticks: RowTicks) async throws -> (rep: NSBitmapImageRep, scale: Double) {
        let view = GroupList(group: group, ticks: ticks).environment(app).environment(\.colorScheme, .dark)
            .frame(width: Look.sheetWidth, height: 200, alignment: .topLeading).background(Color.black)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: Look.sheetWidth, height: 200)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        return (rep, Double(rep.pixelsWide) / host.bounds.width)
    }
    /// Whether two pictures differ, or one has any ink, between two distances from the left, below the title.
    func differ(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep?, _ columns: Range<Int>) -> Bool {
        (a.pixelsHigh / 5..<a.pixelsHigh).contains { y in
            columns.contains { x in
                let one = a.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)?.greenComponent ?? 0
                return abs(one - (b?.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)?.greenComponent ?? 0)) > 0.1
            }
        }
    }
    let on = try await picture(.clean)
    app.clean.set(group.items, false, .clean)
    let off = try await picture(.clean)
    func px(_ from: CGFloat, _ width: CGFloat) -> Range<Int> { Int(from * on.scale)..<Int((from + width) * on.scale) }
    #expect(differ(on.rep, off.rep, px(0, FoldColumns.tickWidth)), "the ticks are drawn")
    let icons = FoldColumns.tickWidth + Space.item + FoldColumns.indent
    #expect(differ(on.rep, nil, px(icons, FoldColumns.iconWidth)), "and the pictures")
    #expect(!differ(try await picture(.none).rep, nil, px(0, FoldColumns.indent)), "a list only to look at has no tick column")
}

@MainActor @Test func recentCachesDeepCleanLeavesUntickedAreNotInTheNumber() async {
    let app = layoutApp(
        .fakes(
            scanner: NextScan([
                cache("u", 6_000_000_000, rule: "unity.library"), cache("x", 2_000_000_000, rule: "xcode.derived-data"),
                cache("d", 6_000_000_000, cost: .redownload, rebuild: "pull it"), cache("j", 1_000_000_000, .junk),
            ])))
    app.deep.readXcodeIsOpen = { true }
    await app.clean.scan()
    #expect(app.clean.headline.bytes == 1_000_000_000, "slow, Xcode's while open, and a big download: none counted")
    // Still reachable: unticked rows of their own group in Ready to clean, never in Left alone.
    #expect(Set(app.clean.items(.clean).map(\.path)) == [home + "/j", home + "/u", home + "/x", home + "/d"])
    let slow = app.clean.items(.clean).filter { $0.bucket == CleanModel.recentSlowBucket }
    #expect(slow.count == 3 && slow.allSatisfy { !app.clean.isTicked($0) && !$0.reasons.isEmpty })
    #expect(app.clean.items(.kept).isEmpty)
    #expect(Bucket.title(CleanModel.recentSlowBucket) == "Slow to come back")
}

@MainActor @Test func aRecentRowIsCountedOnceAndListedOnce() async {
    let app = await scanned(
        NextScan([
            cache("g", 2_000_000_000), cache("g/old", 600_000_000, .cold), cache("g/w", 100_000_000), cache("r", 1_000_000_000, .review),
            cache("h", 1_000_000_000, .hot),
        ]))
    let ready = app.clean.items(.clean).map(\.path)
    #expect(ready == [home + "/g"] && app.clean.chosenBytes == 2_700_000_000)
    for path in app.clean.items(.review).map(\.path) + app.clean.items(.kept).map(\.path) {
        #expect(!Paths.isIn(Set(ready), path), "\(path) is in two lists")
    }
    // A row inside something Clean takes anyway adds nothing.
    let folder = cache("t", 5, .junk), row = cache("t/w", 9)
    #expect(CleanModel.withRecent([folder], [row]).map(\.path) == [home + "/t"])
}

@MainActor @Test func onlyAWarmRowTheFreshLookLetGoMayMove() {
    let named: Set<String> = [home + "/w"]
    let check = RecentCheck(named: named, picked: named)
    #expect(CleanModel.mayTakeRecent(cache("w"), check))
    #expect(!CleanModel.mayTakeRecent(cache("w"), RecentCheck(named: named)), "the remover must have it as a pick")
    for tier in [Tier.hot, .review, .protected] {
        #expect(!CleanModel.mayTakeRecent(cache("w", 9, tier), check), "\(tier) never goes in one click")
    }
    #expect(!CleanModel.mayTakeRecent(cache("other"), check))
    #expect(!Tier.warm.autoCleanable, "the tier rule is unchanged")
}

@MainActor @Test func cleanChecksRecentRowsAgainAndWhatChangedStays() async throws {
    let scan = NextScan([cache("w", 2_000_000_000, newest: 10), cache("v", 1_000_000_000), cache("j", 1_000_000_000, .junk)])
    let remover = FakeRemover()
    let app = await scanned(scan, remover)
    #expect(app.clean.chosenBytes == 4_000_000_000)
    // Since the scan: w is in use, v was used again.
    scan.now([cache("w", 2_000_000_000, .hot, newest: 10), cache("v", 1_000_000_000, newest: 5_000), cache("j", 1_000_000_000, .junk)])
    await app.clean.clean()
    guard case .cleaned(let record) = app.clean.phase else { Issue.record("did not clean"); return }
    #expect(record.moved.map(\.original) == [home + "/j"])
    let why = Dictionary(record.refused.map { ($0.path, $0.reason) }, uniquingKeysWith: { a, _ in a })
    #expect(why[home + "/w"]?.contains("in use") == true && why[home + "/v"] == "changed since you were asked")
}

@MainActor @Test func xcodesRowStaysWhenXcodeOpensBeforeClean() async throws {
    let remover = FakeRemover()
    let app = await scanned(NextScan([cache("x", 2_000_000_000, rule: "xcode.derived-data"), cache("j", 1_000_000_000, .junk)]), remover)
    #expect(app.clean.chosen.count == 2)
    app.clean.xcodeIsOpen = { true }
    await app.clean.clean()
    guard case .cleaned(let record) = app.clean.phase else { Issue.record("did not clean"); return }
    #expect(record.moved.map(\.original) == [home + "/j"])
    #expect(record.refused.first { $0.path == home + "/x" }?.reason == "Xcode is open and may need it")
}

@MainActor @Test func oneCleanMovesRecentRowsAndUndoPutsAllOfItBack() async throws {
    let remover = FakeRemover()
    let app = await scanned(
        NextScan([cache("w", 2_000_000_000), cache("w/old", 500_000_000, .cold), cache("j", 1_000_000_000, .junk)]), remover)
    await app.clean.clean()
    guard case .cleaned(let record) = app.clean.phase else { Issue.record("did not clean"); return }
    #expect(Set(record.moved.map(\.original)) == [home + "/w", home + "/j"], "w/old goes inside its folder")
    #expect(remover.history().count == 1, "one Clean, one journal entry")
    await app.clean.undo()
    guard case .undone(_, let result) = app.clean.phase else { Issue.record("did not undo"); return }
    #expect(Set(result.restored) == [home + "/w", home + "/j"] && result.failed.isEmpty)
}

@MainActor @Test func anUntickedRecentRowStays() async throws {
    let remover = FakeRemover()
    let app = await scanned(NextScan([cache("w", 2_000_000_000), cache("j", 1_000_000_000, .junk)]), remover)
    let row = try #require(app.clean.plan?.items.first { $0.path == home + "/w" })
    app.clean.tick([row], false)
    #expect(app.clean.headline.bytes == 1_000_000_000)
    await app.clean.clean()
    #expect(remover.history().flatMap(\.moved).map(\.original) == [home + "/j"])
}

@MainActor @Test func aSlowRowStartsUntickedAndOnceTickedMovesThroughTheFreshCheck() async throws {
    let scan = NextScan([
        cache("u", 6_000_000_000, rule: "unity.library"), cache("u/old", 500_000_000, .cold), cache("j", 1_000_000_000, .junk),
    ])
    let remover = FakeRemover()
    let app = await scanned(scan, remover)
    let row = try #require(app.clean.plan?.items.first { $0.path == home + "/u" })
    #expect(!app.clean.isTicked(row) && row.bucket == CleanModel.recentSlowBucket)
    #expect(app.clean.headline.bytes == 1_500_000_000, "the slow row is not counted; what Clean takes inside it is")
    #expect(row.bytes == 6_000_000_000, "the row counts only what Clean does not take already")
    app.clean.tick([row], true)
    #expect(app.clean.headline.bytes == 7_500_000_000)
    // Changed since: the fresh check keeps it, and Clean still takes its own items.
    scan.now([
        cache("u", 6_000_000_000, rule: "unity.library", newest: 9_000), cache("u/old", 500_000_000, .cold),
        cache("j", 1_000_000_000, .junk),
    ])
    await app.clean.clean()
    guard case .cleaned(let record) = app.clean.phase else { Issue.record("did not clean"); return }
    #expect(Set(record.moved.map(\.original)) == [home + "/j", home + "/u/old"])
    #expect(record.refused.first { $0.path == home + "/u" }?.reason == "changed since you were asked")
}

@MainActor @Test func aTickedSlowRowThatIsStillTheSameMovesWithWhatIsInIt() async throws {
    let remover = FakeRemover()
    let app = await scanned(NextScan([cache("u", 6_000_000_000, rule: "unity.library"), cache("u/old", 500_000_000, .cold)]), remover)
    let row = try #require(app.clean.plan?.items.first { $0.path == home + "/u" })
    app.clean.tick([row], true)
    await app.clean.clean()
    guard case .cleaned(let record) = app.clean.phase else { Issue.record("did not clean"); return }
    #expect(record.moved.map(\.original) == [home + "/u"], "u/old goes inside its folder")
}

@MainActor @Test func xcodeIsReadAfterTheFreshScan() async throws {
    let scan = NextScan([cache("x", 2_000_000_000, rule: "xcode.derived-data"), cache("j", 1_000_000_000, .junk)])
    let app = await scanned(scan)
    var reads = 0
    app.clean.xcodeIsOpen = {
        reads += 1
        return true
    }
    await app.clean.clean()
    #expect(reads == 1)
    guard case .cleaned(let record) = app.clean.phase else { Issue.record("did not clean"); return }
    #expect(record.refused.first { $0.path == home + "/x" }?.reason == "Xcode is open and may need it")
}

@MainActor @Test func tickingWhatIsInsideASlowRowLeavesTheRowUnticked() async throws {
    let app = await scanned(
        NextScan([cache("u", 6_000_000_000, rule: "unity.library"), cache("u/old", 500_000_000, .cold), cache("j", 1_000_000_000, .junk)]))
    let row = try #require(app.clean.plan?.items.first { $0.path == home + "/u" })
    let old = try #require(app.clean.plan?.items.first { $0.path == home + "/u/old" })
    let before = try #require(app.clean.headline.bytes)
    app.clean.tick([old], false)
    app.clean.tick([old], true)
    #expect(!app.clean.isTicked(row) && app.clean.headline.bytes == before)
    let group = try #require(ItemGroup.of(app.clean.items(.clean)).first { $0.items.contains { $0.path == old.path } })
    app.clean.tick(group.items, true)
    #expect(!app.clean.isTicked(row) && app.clean.headline.bytes == before, "only the row's own box ticks it")
}

@MainActor @Test func aHiddenListChangeKeepsTheUsersTicks() async throws {
    let app = await scanned(NextScan([cache("u", 6_000_000_000, rule: "unity.library"), cache("j", 1_000_000_000, .junk)]))
    let row = try #require(app.clean.plan?.items.first { $0.path == home + "/u" })
    app.clean.tick([row], true)
    app.clean.applyIgnores(IgnoreList())
    #expect(app.clean.isTicked(row) && app.clean.headline.bytes == 7_000_000_000)
}

@MainActor @Test func everythingThatStartsUntickedIsARowOfItsOwn() async throws {
    let app = await scanned(
        NextScan([
            cache("p", 100_000_000, .cold), cache("p/u", 6_000_000_000, rule: "unity.library"),
            cache("v", 6_000_000_000, rule: "unity.library"), cache("j", 1_000_000_000, .junk),
        ]))
    let rows = Set((app.clean.plan?.items ?? []).map(\.path))
    #expect(!app.clean.unticked.isEmpty && app.clean.unticked.allSatisfy(rows.contains), "no planned item is unticked without its row")
    #expect(app.clean.unticked == app.clean.recentOffShown)
}

/// A guard, not a reproduction: today a folder that holds a slow cache is never planned, so no slow row can surface
/// from under one. If that ever changes, a row that surfaces after a hidden-list change must still start unticked.
@MainActor @Test func aSlowRowThatSurfacesAfterAHiddenListChangeStartsUnticked() async throws {
    let app = await scanned(
        NextScan([
            cache("p", 100_000_000, .cold, rule: "parent"), cache("p/u", 6_000_000_000, rule: "unity.library"),
            cache("j", 1_000_000_000, .junk),
        ]))
    app.clean.applyIgnores(IgnoreList(rules: ["parent"]))
    let slow = home + "/p/u"
    #expect(app.clean.unticked.contains(slow), "a slow row that surfaces starts unticked")
    #expect(!app.clean.chosen.contains { $0.path == slow } && app.clean.headline.bytes == 1_000_000_000)
}
