// Review one by one: staged decisions, their undo, the key map, and what Apply hands the remover. Fakes only.
import AppKit
import Darwin
import Foundation
import Testing

@testable import CleanExec
@testable import CleanKit
@testable import ClmApp

private func item(_ path: String, _ bytes: UInt64, _ tier: Tier = .review, rule: String = "t") -> Item {
    var m = Measure()
    m.bytes = bytes
    return Item(
        path: path, rule: rule, name: "Kind", group: "g", bucket: "b", cost: .data, tier: tier, reasons: ["old"], rebuild: nil,
        measure: m)
}

private func card(_ path: String, trash: Bool = false) -> DeckCard {
    DeckCard(path: path, name: path, bytes: 10, why: "", changed: nil, startsTrash: trash)
}

/// Records what it is asked to move. Moves nothing.
private final class Recorder: Remover, @unchecked Sendable {
    let lock = NSLock()
    var executed: [RemovalPlan] = []
    var records: [RemovalRecord] = []
    var undone: [String] = []

    func plan(_ items: [Item], maxTier: Tier, picked: Set<String>) -> RemovalPlan {
        RemovalPlan(items: items.filter { $0.tier <= maxTier || picked.contains($0.path) }, refused: [])
    }

    func execute(_ plan: RemovalPlan) async throws -> RemovalRecord {
        lock.withLock {
            let record = RemovalRecord(
                id: UUID().uuidString, date: Date(),
                moved: plan.items.map { MovedItem(original: $0.path, trashed: "/T" + $0.path, bytes: $0.bytes) }, refused: [])
            executed.append(plan)
            records.append(record)
            return record
        }
    }

    func undo(_ recordID: String) async throws -> UndoResult {
        lock.withLock {
            undone.append(recordID)
            guard let i = records.firstIndex(where: { $0.id == recordID }) else { return UndoResult(restored: [], failed: []) }
            records[i].undone = true
            return UndoResult(restored: records[i].moved.map(\.original), failed: [])
        }
    }

    func history() -> [RemovalRecord] { lock.withLock { records } }
}

@MainActor private func model(_ found: [Item], _ remover: Recorder) async -> CleanModel {
    let services = Services.fakes(
        scanner: FakeScanService(report: Report(scannedAt: 0, seconds: 0, items: found)), remover: remover,
        planClean: { tier in remover.plan(found, maxTier: tier, picked: []) })
    let m = CleanModel(
        services: services, removals: Removals(), settings: AppSettings(defaults: UserDefaults(suiteName: testSuite("deck"))!))
    await m.scan()
    return m
}

// MARK: Staging

@MainActor @Test func everyCardStartsAsKeepUnlessItsListSelectsIt() {
    let deck = ReviewDeck([card("/a"), card("/b", trash: true), card("/c")])
    #expect(deck.toTrash.map(\.path) == ["/b"])
    #expect(deck.current?.card.path == "/a")
    #expect(deck.current?.decision == .keep)
}

@MainActor @Test func decisionsAreStagedInOrderAndOnlyTrashIsHandedOn() {
    let deck = ReviewDeck([card("/a"), card("/b", trash: true), card("/c")])
    deck.decide(.trash)
    deck.decide(.keep)
    #expect(deck.current?.card.path == "/c")
    deck.decide(.keep)
    #expect(deck.isDone)
    #expect(deck.current == nil)
    deck.decide(.trash)  // past the end: nothing changes
    #expect(deck.toTrash.map(\.path) == ["/a"])
    #expect(deck.summary == "1 to the Trash · \(UInt64(10).bytesText)")
    #expect(ReviewDeck([card("/x")]).summary == "Nothing chosen yet")
}

@MainActor @Test func undoTakesBackTheLastDecisionAndShowsThatCardAgain() {
    let deck = ReviewDeck([card("/a"), card("/b", trash: true)])
    #expect(!deck.canUndo)
    deck.decide(.trash)
    deck.decide(.keep)
    #expect(deck.toTrash.map(\.path) == ["/a"])
    deck.undo()
    // "/b" goes back to what its list said, not to Keep.
    #expect(deck.current?.card.path == "/b")
    #expect(deck.current?.decision == .trash)
    deck.undo()
    #expect(deck.current?.card.path == "/a")
    #expect(deck.toTrash.map(\.path) == ["/b"])
    deck.undo()  // empty stack: nothing changes
    #expect(deck.index == 0)
}

@MainActor @Test func aPathListedTwiceIsOneCard() {
    let deck = ReviewDeck([card("/a"), card("/a", trash: true), card("/b")])
    #expect(deck.cards.map(\.path) == ["/a", "/b"])
    #expect(deck.toTrash.isEmpty)
}

// MARK: Keys

@Test func keysMapToDecisionsAndNothingElse() {
    let none: NSEvent.ModifierFlags = []
    #expect(DeckKey.of(keyCode: 123, modifiers: none, isRepeat: false) == .trash)
    #expect(DeckKey.of(keyCode: 124, modifiers: none, isRepeat: false) == .keep)
    #expect(DeckKey.of(keyCode: 49, modifiers: none, isRepeat: false) == .preview)
    #expect(DeckKey.of(keyCode: 6, modifiers: .command, isRepeat: false) == .undo)
    // Function and numeric-pad flags that arrows carry do not count as modifiers.
    #expect(DeckKey.of(keyCode: 123, modifiers: [.function, .numericPad], isRepeat: false) == .trash)
    // A modifier leaves the key to the window: ⌘← moves the cursor, ⌥→ and ⌃Space belong to macOS.
    #expect(DeckKey.of(keyCode: 123, modifiers: .command, isRepeat: false) == nil)
    #expect(DeckKey.of(keyCode: 124, modifiers: .option, isRepeat: false) == nil)
    #expect(DeckKey.of(keyCode: 49, modifiers: .control, isRepeat: false) == nil)
    #expect(DeckKey.of(keyCode: 123, modifiers: .shift, isRepeat: false) == nil)
    // Z alone, ⌘⇧Z (redo) and ⌥Z are not undo.
    #expect(DeckKey.of(keyCode: 6, modifiers: none, isRepeat: false) == nil)
    #expect(DeckKey.of(keyCode: 6, modifiers: [.command, .shift], isRepeat: false) == nil)
    #expect(DeckKey.of(keyCode: 6, modifiers: .option, isRepeat: false) == nil)
    // Return, Delete and Escape are not deck keys: Return never answers, Escape closes the sheet.
    for code: UInt16 in [36, 51, 53, 117] { #expect(DeckKey.of(keyCode: code, modifiers: none, isRepeat: false) == nil) }
}

@Test func aHeldKeyDecidesOnce() {
    for code: UInt16 in [123, 124, 49] { #expect(DeckKey.of(keyCode: code, modifiers: [], isRepeat: true) == nil) }
    #expect(DeckKey.of(keyCode: 6, modifiers: .command, isRepeat: true) == nil)
}

@MainActor @Test func keysDriveTheDeckAndPreviewIsLeftToTheView() {
    let deck = ReviewDeck([card("/a"), card("/b")])
    #expect(deck.handle(.trash))
    #expect(deck.handle(.keep))
    #expect(!deck.handle(.preview))
    #expect(deck.handle(.undo))
    #expect(deck.current?.card.path == "/b")
    #expect(deck.toTrash.map(\.path) == ["/a"])
}

// MARK: Apply

@Test func aHandPickIsOnlyNamedItemsThatNeedADecision() {
    let items = [item("/h/r", 1), item("/h/cold", 2, .cold), item("/h/kept", 3, .protected), item("/h/other", 4)]
    let picked = CleanModel.handPicked(items, named: ["/h/r", "/h/cold", "/h/kept", "/h/nowhere"])
    #expect(picked.map(\.path) == ["/h/r"])
}

@MainActor @Test func applyMovesOnlyTheNamedReviewItemsThroughTheRemoverAndUndoPutsThemBack() async {
    let remover = Recorder()
    let m = await model([item("/h/r1", 100), item("/h/r2", 50), item("/h/c", 7, .cold)], remover)
    #expect(Set(m.reviewItems.map(\.path)) == ["/h/r1", "/h/r2"])

    await m.moveReviewed(["/h/r1", "/h/c"])
    #expect(remover.executed.map { $0.items.map(\.path) } == [["/h/r1"]])
    #expect(m.reviewed?.moved.map(\.original) == ["/h/r1"])
    #expect(m.reviewItems.map(\.path) == ["/h/r2"])

    await m.undoReviewed()
    #expect(remover.undone.count == 1)
    #expect(m.reviewed == nil)
    #expect(Set(m.reviewItems.map(\.path)) == ["/h/r1", "/h/r2"])
}

@MainActor @Test func applyWithNothingNamedMovesNothing() async {
    let remover = Recorder()
    let m = await model([item("/h/r1", 100)], remover)
    await m.moveReviewed([])
    await m.moveReviewed(["/h/not-found"])
    #expect(remover.executed.isEmpty)
    #expect(m.reviewed == nil)
}

@MainActor @Test func theDeckStartsOnlyTheOldInstallersAsTrash() async {
    let installer = item("/h/Install macOS Ventura.app", 12_000, rule: CleanModel.installerRule)
    let m = await model([item("/h/small", 5), installer, item("/h/big", 900), item("/h/c", 7, .cold)], Recorder())
    let deck = ReviewDeck(m.deckCards)
    #expect(deck.cards.map(\.path) == [installer.path, "/h/big", "/h/small"])
    #expect(deck.toTrash.map(\.path) == [installer.path])
    m.tick(installer: installer, false)
    #expect(ReviewDeck(m.deckCards).toTrash.isEmpty)
}

// MARK: Review fixes: what the remover sees, undone elsewhere, stale decks

/// A scan whose report the test can change between scans. Reads nothing.
private final class ChangingScan: ScanService, @unchecked Sendable {
    let lock = NSLock()
    var items: [Item]
    init(_ items: [Item]) { self.items = items }
    func scan(progress: (@Sendable (ScanProgress) -> Void)?) async -> Report {
        Report(scannedAt: Int64(Date().timeIntervalSince1970), seconds: 0, items: lock.withLock { items })
    }
}

@Test func theRemoverSeesWhatLivesInsideAHandPick() {
    let items = [item("/h/dir", 10), item("/h/dir/keep", 0, .protected), item("/h/dir2", 1), item("/h/other", 2)]
    let picked = CleanModel.handPicked(items, named: ["/h/dir"])
    #expect(CleanModel.planInput(items, picked: picked).map(\.path) == ["/h/dir", "/h/dir/keep"])
}

/// A folder named for the Trash that holds an item that stays, read by the real remover on a temp home. Nothing moves.
@MainActor @Test func aFolderMarkedTrashHoldingAKeepItemIsRefusedAndNothingMoves() async throws {
    let base = NSTemporaryDirectory() + "clmfm-deck-\(UUID().uuidString)"
    try FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: base) }
    let root = String(cString: realpath(base, nil))
    let home = root + "/home", trash = root + "/Trash"
    for rel in ["Library/Caches/app/big", "Library/Caches/app/session/empty", "Library/Caches/app2/note"] {
        let path = home + "/" + rel
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Data(repeating: 1, count: rel.hasSuffix("empty") ? 0 : 5000).write(to: URL(fileURLWithPath: path))
    }
    try FileManager.default.createDirectory(atPath: trash, withIntermediateDirectories: true)
    func measured(_ rel: String, _ tier: Tier) -> Item {
        var i = item(home + "/" + rel, 0, tier)
        i.measure = Walker.measure(home + "/" + rel)
        return i
    }
    // The folder is measured whole: only the remover's "which stays" rule can keep it. The inner Keep item is zero bytes
    // (a protected one) and a review item the user kept.
    let found = [
        measured("Library/Caches/app", .review), measured("Library/Caches/app/session/empty", .protected),
        measured("Library/Caches/app2", .review), measured("Library/Caches/app2/note", .review),
    ]
    let guardian = RemovalGuard(home: home, allowed: [], uid: getuid(), openFiles: { _ in OpenFiles(held: []) })
    let remover = TrashRemover(guardian: guardian, mover: FolderTrash(folder: trash))
    let services = Services.fakes(scanner: FakeScanService(report: Report(scannedAt: 0, seconds: 0, items: found)), remover: remover)
    let m = CleanModel(
        services: services, removals: Removals(), settings: AppSettings(defaults: UserDefaults(suiteName: testSuite("deck"))!))
    await m.scan()

    await m.moveReviewed([home + "/Library/Caches/app", home + "/Library/Caches/app2"])
    #expect(m.reviewed == nil)
    #expect(m.failure?.contains("which stays") == true, "\(m.failure ?? "nil")")
    for rel in ["Library/Caches/app/big", "Library/Caches/app/session/empty", "Library/Caches/app2/note"] {
        #expect(FileManager.default.fileExists(atPath: home + "/" + rel))
    }
    #expect((try? FileManager.default.contentsOfDirectory(atPath: trash))?.isEmpty ?? true)
}

@MainActor @Test func aDeckMoveUndoneElsewhereGivesItsItemsBackAndDropsItsUndo() async throws {
    let remover = Recorder()
    let m = await model([item("/h/r1", 100), item("/h/r2", 50)], remover)
    await m.moveReviewed(["/h/r1"])
    let record = try #require(m.reviewed)
    #expect(m.reviewItems.map(\.path) == ["/h/r2"])
    // History (or the main Undo) puts it back through the journal.
    _ = try await remover.undo(record.id)
    await m.refreshUndoable()
    #expect(m.reviewed == nil)
    #expect(Set(m.reviewItems.map(\.path)) == ["/h/r1", "/h/r2"])
}

@MainActor @Test func aSecondApplyKeepsTheLatestUndoAndTheEarlierOneStillComesBackFromHistory() async throws {
    let remover = Recorder()
    let m = await model([item("/h/r1", 100), item("/h/r2", 50), item("/h/r3", 5)], remover)
    await m.moveReviewed(["/h/r1"])
    let first = try #require(m.reviewed)
    await m.moveReviewed(["/h/r2"])
    let second = try #require(m.reviewed)
    #expect(first.id != second.id)
    #expect(m.reviewItems.map(\.path) == ["/h/r3"])
    _ = try await remover.undo(first.id)
    await m.refreshUndoable()
    #expect(m.reviewed?.id == second.id)
    #expect(Set(m.reviewItems.map(\.path)) == ["/h/r1", "/h/r3"])
    await m.undoReviewed()
    #expect(m.reviewed == nil)
    #expect(Set(m.reviewItems.map(\.path)) == ["/h/r1", "/h/r2", "/h/r3"])
}

@MainActor @Test func aRescanOrTierChangeBeforeTheMoveMovesNothingStale() async {
    let remover = Recorder()
    let scan = ChangingScan([item("/h/r1", 100), item("/h/r2", 50)])
    let services = Services.fakes(scanner: scan, remover: remover)
    let m = CleanModel(
        services: services, removals: Removals(), settings: AppSettings(defaults: UserDefaults(suiteName: testSuite("deck"))!))
    await m.scan()
    // The question named both; then a rescan finds r1 now cold and r2 gone.
    scan.lock.withLock { scan.items = [item("/h/r1", 100, .cold)] }
    await m.scan()
    await m.moveReviewed(["/h/r1", "/h/r2"])
    #expect(remover.executed.isEmpty)
    #expect(m.reviewed == nil)
}

@MainActor @Test func nothingMovesUnlessTheScanIsOnScreen() async {
    let remover = Recorder()
    let found = [item("/h/r1", 100)]
    let services = Services.fakes(scanner: FakeScanService(report: Report(scannedAt: 0, seconds: 0, items: found)), remover: remover)
    let m = CleanModel(
        services: services, removals: Removals(), settings: AppSettings(defaults: UserDefaults(suiteName: testSuite("deck"))!))
    await m.moveReviewed(["/h/r1"])
    await m.moveInstallers(["/h/r1"])
    #expect(remover.executed.isEmpty)
}

@MainActor @Test func theDuplicatesDeckNeverSelectsTheKeeperOrACopyThatStaysAndACancelPutsTheSelectionBack() async {
    let model = DuplicatesModel(
        services: .fakes, removals: Removals(),
        settings: {
            let s = AppSettings(defaults: UserDefaults(suiteName: testSuite("deck-dupes"))!)
            s.duplicatesAsked = true
            return s
        }())
    await model.load()
    let files = model.groups.flatMap(\.files)
    let keep = files.first(where: \.keep)!.path
    let stays = files.first { $0.stays != nil }!.path
    let movable = files.first { !$0.keep && $0.stays == nil && !model.ticked.contains($0.path) }!.path
    let start = model.ticked
    #expect(!model.deckCards.map(\.path).contains(keep))
    #expect(!model.deckCards.map(\.path).contains(stays))

    let before = model.select(only: [keep, stays, movable])
    #expect(before == start)
    #expect(model.ticked == [movable])
    model.restore(selection: before)
    #expect(model.ticked == start)
}

// MARK: Optional: the pick list

private func kind(_ path: String, _ bytes: UInt64, _ bucket: String, _ tier: Tier = .review) -> Item {
    var i = item(path, bytes, tier)
    i.bucket = bucket
    i.reasons = ["needs your decision"]
    return i
}

@MainActor @Test func optionalItemsStartUnticked() async {
    let m = await model([kind("/h/a", 10, "ai"), kind("/h/b", 20, "vms"), kind("/h/c", 5, "b", .cold)], Recorder())
    #expect(m.shownItems(.review).count == 2)
    #expect(m.pickedOptional.isEmpty)
    #expect(!m.shownItems(.review).contains(where: m.isPicked))
}

@MainActor @Test func tickingAGroupTicksOnlyItsItems() async {
    let m = await model([kind("/h/a1", 10, "ai"), kind("/h/a2", 30, "ai"), kind("/h/v", 20, "vms")], Recorder())
    let groups = ItemGroup.of(m.shownItems(.review))
    // Biggest first: the two AI items (40) over the one VM (20).
    #expect(groups.map(\.id) == ["ai", "vms"])
    m.set(groups[0].items, true, .optional)
    #expect(Set(m.pickedOptional.map(\.path)) == ["/h/a1", "/h/a2"])
    // Optional's ticks are not Clean's: nothing in Clean's own set changed.
    #expect(m.unticked.isEmpty)
    m.set(groups[0].items, false, .optional)
    #expect(m.pickedOptional.isEmpty)
}

@MainActor @Test func cleanNeverTakesOptionalItemsEvenWhenTicked() async {
    let remover = Recorder()
    let m = await model([kind("/h/r", 100, "ai"), item("/h/c", 7, .cold), item("/h/j", 3, .junk)], remover)
    m.pick(m.shownItems(.review), true)
    #expect(m.pickedOptional.map(\.path) == ["/h/r"])
    #expect(!m.chosen.contains { $0.tier == .review })
    await m.clean()
    let moved = remover.executed.flatMap { $0.items }
    #expect(!moved.isEmpty)
    #expect(moved.allSatisfy { $0.tier.autoCleanable })
    #expect(!moved.map(\.path).contains("/h/r"))
}

@MainActor @Test func moveToTrashFromOptionalMovesExactlyTheTickedItemsAfterTheQuestion() async throws {
    let remover = Recorder()
    let m = await model([kind("/h/r1", 100, "ai"), kind("/h/r2", 50, "ai"), kind("/h/r3", 70, "vms"), item("/h/c", 7, .cold)], remover)
    m.pick([try #require(m.shownItems(.review).first { $0.path == "/h/r1" })], true)
    m.pick([try #require(m.shownItems(.review).first { $0.path == "/h/r3" })], true)
    let question = try #require(m.reviewQuestion(m.pickedOptional.map(\.path)))
    #expect(question.rows.map(\.path) == ["/h/r1", "/h/r3"])
    // Asking moves nothing; only the yes does.
    #expect(remover.executed.isEmpty)
    question.answer([])
    for _ in 0..<200 where m.reviewed == nil { try await Task.sleep(for: .milliseconds(10)) }
    #expect(remover.executed.map { Set($0.items.map(\.path)) } == [["/h/r1", "/h/r3"]])
    #expect(m.pickedOptional.isEmpty)
    #expect(m.shownItems(.review).map(\.path) == ["/h/r2"])
    // The same Undo the deck's move has.
    await m.undoReviewed()
    #expect(remover.undone.count == 1)
}

@Test func optionalRowsDropTheDecisionSuffix() {
    #expect(ReviewItemRow.optionalWhy(kind("/h/a", 1, "ai")) == "Kind")
    #expect(DeckCard(item: kind("/h/a", 1, "ai")).why == "Kind")
}
