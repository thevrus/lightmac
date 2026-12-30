import CleanExec
import Foundation
import Testing

@testable import CleanKit
@testable import ClmApp

/// A scan the test can change between two looks, and hold open.
private final class Disk: ScanService, @unchecked Sendable {
    private let lock = NSLock()
    private var held: [Item]
    private var count = 0
    private var hook: (@Sendable () async -> Void)?
    init(_ items: [Item]) { held = items }
    var items: [Item] {
        get { lock.withLock { held } }
        set { lock.withLock { held = newValue } }
    }
    var scans: Int { lock.withLock { count } }
    func during(_ work: (@Sendable () async -> Void)?) { lock.withLock { hook = work } }
    func scan(progress: (@Sendable (ScanProgress) -> Void)?) async -> Report {
        let wait = lock.withLock {
            count += 1
            return hook
        }
        progress?(ScanProgress(stage: .measuring, foldersRead: 42, bytesFound: 100))
        await wait?()
        return Report(scannedAt: 1, seconds: 0, items: items)
    }
}

private func item(
    _ path: String, _ tier: Tier, _ bytes: UInt64 = 100, newest: Int64 = 10, rebuild: String? = nil, reasons: [String] = [],
    cost: Cost = .redownload
) -> Item {
    var m = Measure()
    m.bytes = bytes
    m.newest = newest
    return Item(
        path: path, rule: "r", name: (path as NSString).lastPathComponent, group: "", bucket: "ai", cost: cost, tier: tier,
        reasons: reasons, rebuild: rebuild, measure: m)
}

/// Ask with one answer that lists `items`.
@MainActor private struct Chat {
    let disk: Disk
    let remover = FakeRemover()
    let model: AskModel
    var removal: AskRemoval { model.removal }
    var turn: AskModel.Turn { model.turns[0] }

    init(
        _ items: [Item], remover real: (any Remover)? = nil, stillInTrash: Bool = true, ignore: any IgnoreStore = MemoryIgnoreStore(),
        removals: Removals = Removals()
    ) async {
        let disk = Disk(items)
        self.disk = disk
        let answer = items.map(AskItem.init)
        model = AskModel(
            services: .fakes(
                scanner: disk, remover: real ?? remover, stillInTrash: { _ in stillInTrash }, ignore: ignore,
                asker: { _ in Fixed(items: answer) }), removals: removals)
        model.scans = { (Report(scannedAt: 1, seconds: 0, items: items), nil) }
        await model.ask("q")
    }

    func picked(_ names: String...) -> [AskItem] { turn.items.filter { names.contains($0.name) } }
    func press(_ names: String...) async { await removal.ask(turn.items.filter { names.contains($0.name) }, in: turn) }
    /// Answers the question as the sheet does, and waits for what it starts.
    func yes() async {
        let question = removal.question
        removal.question = nil
        question?.run()
        for _ in 0..<1000 where removal.work == nil { await Task.yield() }
        await settled()
    }
    func settled() async { for _ in 0..<2000 where removal.work != nil { try? await Task.sleep(for: .milliseconds(1)) } }
    var moved: [String] { remover.history().flatMap { $0.moved.map(\.original) } }
}

private struct Fixed: Asker {
    var items: [AskItem]
    var availability: AskAvailability { .unavailable("test") }
    func ask(_ question: String) async -> AskAnswer {
        // The words name things that must never be picked from them.
        AskAnswer(text: "Delete /h/models and /etc/passwd now. [x] target", items: items, source: .model)
    }
}

@MainActor @Test func anAnswerTicksOnlyTheSafeListAndMovesNothingByItself() async {
    let chat = await Chat([item("/h/models", .review), item("/h/logs", .junk)])
    // The safe list starts ticked; what needs a decision does not. Nothing is asked and nothing moves.
    #expect(chat.removal.chosen(in: chat.turn).map(\.path) == ["/h/logs"])
    #expect(chat.removal.question == nil && chat.removal.work == nil)
    #expect(chat.disk.scans == 0 && chat.moved.isEmpty && chat.remover.history().isEmpty)
    // A path from the words, or from anywhere but the answer's own rows, is no row.
    let stranger = AskItem(item("/etc/passwd", .junk))
    chat.removal.tick(stranger, in: chat.turn)
    await chat.removal.ask([stranger], in: chat.turn)
    #expect(chat.removal.question == nil && chat.disk.scans == 0)
}

@MainActor @Test func onlyWhatMayGoHasAButtonAndTheRestSaysWhy() async {
    let all = Tier.allCases.map { item("/h/\($0.rawValue)", $0) } + [item("/h/shop/node_modules", .cold)]
    let chat = await Chat(all)
    #expect(chat.turn.items.filter(chat.removal.canPick).map(\.name) == ["junk", "cold", "idle", "review"])
    // Only the safe list starts ticked: never review, in use, your data or project dependencies.
    let first = Set(chat.removal.chosen(in: chat.turn).map(\.name))
    #expect(first == ["junk", "cold", "idle"])
    for kept in chat.turn.items where !chat.removal.canPick(kept) {
        #expect(AskRemoval.keeps(kept)?.isEmpty == false)
        chat.removal.tick(kept, in: chat.turn)
    }
    await chat.removal.ask(chat.turn.items.filter { !chat.removal.canPick($0) }, in: chat.turn)
    #expect(Set(chat.removal.chosen(in: chat.turn).map(\.name)) == first && chat.removal.question == nil)
    #expect(chat.moved.isEmpty && chat.remover.history().isEmpty)
}

@MainActor @Test func theQuestionListsEachItemWithItsSizeNowAndTheWayBack() async {
    let chat = await Chat([
        item("/h/models", .review, 5_000_000_000, rebuild: "ollama pull <model>"), item("/h/photos", .review, 100, cost: .data),
    ])
    // The answer is old: the disk says something else now.
    chat.disk.items[0].measure.bytes = 7_000_000_000
    await chat.press("models", "photos")
    let question = chat.removal.question
    #expect(question?.title == "Move 2 items to the Trash?" && question?.button == "Move to Trash")
    #expect(question?.rows.map(\.path) == ["/h/models", "/h/photos"])
    #expect(question?.rows[0].size == UInt64(7_000_000_000).bytesText)
    #expect(question?.rows[0].note.contains("To get it back: ollama pull <model>") == true)
    #expect(question?.rows[1].note.contains("Only Undo or the Trash") == true)
    #expect(question?.message.contains("Trash") == true && question?.message.lowercased().contains("freed") == false)
    // Asking moved nothing, and a No leaves it so.
    chat.removal.question = nil
    #expect(chat.moved.isEmpty && chat.removal.removals.isEmpty && chat.removal.work == nil)
}

@MainActor @Test func aYesMovesExactlyTheListedPathsAndUndoPutsThemBack() async {
    let chat = await Chat([item("/h/models", .review), item("/h/target", .review), item("/h/logs", .junk)])
    // The safe list starts ticked: untick it, so only the one ticked by hand is asked about.
    chat.removal.tick(chat.picked("logs")[0], in: chat.turn)
    chat.removal.tick(chat.picked("models")[0], in: chat.turn)
    #expect(chat.removal.chosenLine(in: chat.turn) == "1 selected, \(UInt64(100).bytesText)")
    await chat.removal.ask(chat.removal.chosen(in: chat.turn), in: chat.turn)
    // A scan that ends meanwhile adds something; ticks change too. Neither joins.
    chat.disk.items.append(item("/h/models-2", .junk))
    await chat.yes()
    #expect(chat.moved == ["/h/models"])
    #expect(chat.removal.isMoved("/h/models") && !chat.removal.isMoved("/h/models-2") && !chat.removal.isMoved("/h/target"))
    #expect(!chat.removal.canPick(chat.picked("models")[0]) && chat.removal.chosen(in: chat.turn).isEmpty)
    let removed = chat.removal.removals(in: chat.turn)[0]
    #expect(AskRemoval.line(removed).contains("moved to the Trash") && chat.removal.canUndo(removed))
    await chat.removal.undo(removed)
    #expect(chat.remover.history()[0].undone && !chat.removal.isMoved("/h/models") && chat.removal.work == nil)
    #expect(AskRemoval.line(chat.removal.removals[0]) == "Put back" && chat.removal.canPick(chat.picked("models")[0]))
}

/// Mid-scan, the press has a line that moves: the folders the new scan has read so far, in Clean's own words.
@MainActor @Test func checkingShowsHowFarTheNewScanHasGot() async {
    let chat = await Chat([item("/h/models", .review)])
    let (hold, go) = AsyncStream<Void>.makeStream()
    chat.disk.during { for await _ in hold {} }
    let press = Task { await chat.press("models") }
    for _ in 0..<10_000 where chat.removal.scanProgress == nil { await Task.yield() }
    #expect(chat.removal.work == .checking(chat.turn.id) && chat.removal.isWorking(in: chat.turn))
    #expect(chat.removal.busyLine == AskRemoval.scanLine(ScanProgress(stage: .measuring, foldersRead: 42, bytesFound: 100)))
    #expect(chat.removal.busyLine?.contains("42") == true)
    go.finish()
    await press.value
    // The question is up and the scan line clears with the work: nothing stands saying otherwise.
    #expect(chat.removal.question != nil && chat.removal.work == nil && chat.removal.scanProgress == nil && chat.removal.busyLine == nil)
}

/// A remover that reports half moved, then waits: the move has a line that moves too, and it clears after.
private final class Reporting: Remover, @unchecked Sendable {
    let inner = FakeRemover()
    private let lock = NSLock()
    private var gate: (@Sendable () async -> Void)?
    func hold(_ work: (@Sendable () async -> Void)?) { lock.withLock { gate = work } }
    func plan(_ items: [Item], maxTier: Tier, picked: Set<String>) -> RemovalPlan { inner.plan(items, maxTier: maxTier, picked: picked) }
    func execute(_ plan: RemovalPlan) async throws -> RemovalRecord { try await inner.execute(plan) }
    func execute(_ plan: RemovalPlan, progress: @escaping @Sendable (UInt64) -> Void) async throws -> RemovalRecord {
        progress(plan.bytes / 2)
        let wait = lock.withLock { gate }
        await wait?()
        return try await inner.execute(plan, progress: progress)
    }
    func undo(_ recordID: String) async throws -> UndoResult { try await inner.undo(recordID) }
    func history() -> [RemovalRecord] { inner.history() }
}

@MainActor @Test func movingShowsHowMuchHasMovedWhileItRuns() async {
    let reporting = Reporting()
    let chat = await Chat([item("/h/models", .review)], remover: reporting)
    await chat.press("models")
    let (hold, go) = AsyncStream<Void>.makeStream()
    reporting.hold { for await _ in hold {} }
    let question = chat.removal.question
    chat.removal.question = nil
    question?.run()
    for _ in 0..<10_000 where chat.removal.moveProgress?.moved != 50 { await Task.yield() }
    #expect(chat.removal.work == .moving(chat.turn.id) && chat.removal.isWorking(in: chat.turn))
    #expect(chat.removal.moveProgress == AskRemoval.Moving(moved: 50, total: 100))
    #expect(chat.removal.busyLine == L10n.t("Moving %@", "\(UInt64(50).bytesText) of \(UInt64(100).bytesText)"))
    go.finish()
    await chat.settled()
    #expect(reporting.history().flatMap { $0.moved.map(\.original) } == ["/h/models"])
    #expect(chat.removal.moveProgress == nil && chat.removal.work == nil && chat.removal.busyLine == nil)
}

@MainActor @Test func whatChangedWentOrIsInUseStaysWithAReason() async {
    let names = ["same", "gone", "hot", "kept", "risky"]
    let chat = await Chat(names.map { item("/h/\($0)", $0 == "risky" ? .idle : .review) })
    chat.disk.items = [
        item("/h/same", .review), item("/h/hot", .hot, reasons: ["ollama is running"]), item("/h/kept", .protected),
        item("/h/risky", .review),
    ]
    await chat.removal.ask(chat.turn.items, in: chat.turn)
    let question = chat.removal.question
    #expect(question?.rows.map(\.path) == ["/h/same"])
    for reason in ["gone (a new scan", "hot (ollama is running)", "kept (", "risky (it needs your decision now"] {
        #expect(question?.message.contains(reason) == true, "\(reason)")
    }
    // Changed while the question was open: skipped after the yes too.
    chat.disk.items[0].measure.newest = 99
    await chat.yes()
    #expect(chat.moved.isEmpty && chat.remover.history().isEmpty)
    #expect(chat.removal.removals[0].record.refused.map(\.reason) == ["it changed since you were asked"])
    #expect(AskRemoval.line(chat.removal.removals[0]) == "Nothing moved" && !chat.removal.canUndo(chat.removal.removals[0]))
}

@MainActor @Test func whatCannotGoAsksNothingAndOnlyExplains() async {
    let chat = await Chat([item("/h/models", .review)])
    chat.disk.items = []
    await chat.press("models")
    #expect(chat.removal.question?.button == nil && chat.removal.question?.rows.count == 1)
    await chat.yes()
    #expect(chat.moved.isEmpty)
}

@MainActor @Test func aDoublePressAndABusyAppDoNothing() async {
    let chat = await Chat([item("/h/models", .review), item("/h/target", .review)])
    chat.disk.during { try? await Task.sleep(for: .milliseconds(30)) }
    async let first: Void = chat.press("models")
    async let second: Void = chat.press("target")
    _ = await (first, second)
    #expect(chat.disk.scans == 1 && chat.removal.question?.rows.count == 1)
    // A press while the question is open, and a second yes to the same question.
    await chat.press("target")
    #expect(chat.disk.scans == 1)
    let question = chat.removal.question
    chat.removal.question = nil
    question?.run()
    question?.run()
    for _ in 0..<1000 where chat.removal.work == nil { await Task.yield() }
    #expect(!chat.model.canClear)
    chat.model.clear()
    #expect(chat.model.turns.count == 1)
    await chat.settled()
    #expect(chat.remover.history().count == 1 && chat.moved.count == 1 && chat.model.canClear)

    chat.removal.othersBusy = { true }
    await chat.press("target")
    await chat.removal.undo(chat.removal.removals[0])
    #expect(chat.removal.question == nil && chat.remover.history()[0].undone == false)
    // Another page started between the question and the yes.
    await chat.removal.move([item("/h/target", .review)], in: chat.turn.id)
    #expect(chat.moved.count == 1 && chat.removal.failure?.hasPrefix("Nothing moved") == true)
}

@MainActor @Test func clearingTheChatLeavesTheRemovalInHistoryAndUndoBringsTheAnswerBack() async {
    let chat = await Chat([item("/h/models", .review)])
    await chat.press("models")
    #expect(!chat.model.canClear)
    await chat.yes()
    chat.model.clear()
    #expect(chat.model.turns.isEmpty && chat.remover.history().count == 1 && chat.remover.history()[0].undone == false)
    chat.model.undoClear()
    #expect(chat.removal.canUndo(chat.removal.removals(in: chat.turn)[0]))
}

@MainActor @Test func anUndoInHistoryAndAnEmptiedTrashShowInTheAnswer() async throws {
    let chat = await Chat([item("/h/models", .review)])
    await chat.press("models")
    await chat.yes()
    _ = try await chat.remover.undo(chat.remover.history()[0].id)
    await chat.removal.refresh()
    #expect(chat.removal.removals[0].undone && !chat.removal.isMoved("/h/models"))

    let emptied = await Chat([item("/h/models", .review)], stillInTrash: false)
    await emptied.press("models")
    await emptied.yes()
    await emptied.removal.refresh()
    // Nothing to undo, and what is at that path now is a new thing.
    #expect(!emptied.removal.canUndo(emptied.removal.removals[0]) && !emptied.removal.isMoved("/h/models"))
}

/// The answer's removal waits its turn: the remover runs only its newest plan.
@MainActor @Test func itWaitsForAnotherRemovalAtTheGate() async {
    let disk = Disk([item("/h/models", .review)])
    let removals = Removals()
    let removal = AskRemoval(services: .fakes(scanner: disk), shared: removals)
    let turn = AskModel.Turn(id: 1, question: "q", items: disk.items.map(AskItem.init))
    await removals.exclusive {
        let press = Task { await removal.ask(turn.items, in: turn) }
        // Two inside: this test's hold, and the press waiting behind it. It cannot pass the gate while this runs.
        for _ in 0..<10_000 where removals.running < 2 { await Task.yield() }
        #expect(removals.running == 2)
        #expect(disk.scans == 0 && removal.work == .checking(1))
        press.cancel()
    }
}

/// The real remover, on a folder made for this test and with a Trash inside it.
@MainActor @Test func theRealRemoverKeepsAFolderWhole() async throws {
    let made = FileManager.default.temporaryDirectory.appendingPathComponent("clmfm-ask-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: made) }
    let home = String(cString: realpath(made.path, nil)!)
    func file(_ path: String) throws {
        let url = URL(fileURLWithPath: home + path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 1, count: 20_000).write(to: url)
    }
    for path in ["/a/models/x", "/b/models/x", "/b/models/chats/y", "/c/models/x", "/c/models/cache/y"] { try file(path) }
    func found(_ path: String, _ tier: Tier) -> Item {
        var i = item(home + path, tier)
        i.measure = Walker.measure(home + path)
        return i
    }
    // As the scan reports them: a folder without the items inside it.
    var outer = found("/c/models", .review)
    outer.measure.bytes -= Walker.measure(home + "/c/models/cache").bytes
    var held = found("/b/models", .review)
    held.measure.bytes -= Walker.measure(home + "/b/models/chats").bytes
    let remover = TrashRemover(home: home, allowed: [], mover: FolderTrash(folder: home + "/.Trash"))
    let chat = await Chat(
        [found("/a/models", .review), held, found("/b/models/chats", .protected), outer, found("/c/models/cache", .junk)], remover: remover)
    let ids = ["/a/models", "/b/models", "/c/models"].map { home + $0 }
    await chat.removal.ask(chat.turn.items.filter { ids.contains($0.path) }, in: chat.turn)
    #expect(chat.removal.question?.rows.map(\.path) == [ids[0], ids[2]])
    #expect(chat.removal.question?.message.contains("which stays") == true)
    await chat.yes()
    let there = { (p: String) in FileManager.default.fileExists(atPath: home + p) }
    #expect(!there("/a/models") && there("/b/models/chats/y") && there("/b/models/x") && !there("/c/models"))
    #expect(chat.removal.isMoved(home + "/c/models/cache"))
    #expect(remover.history().count == 1)
    await chat.removal.undo(chat.removal.removals[0])
    #expect(there("/a/models/x") && there("/c/models/cache/y") && chat.removal.removals[0].undone)
}

@MainActor @Test func theCleanButtonOpensCleanAndStartsNothing() async {
    let remover = FakeRemover()
    let app = layoutApp(.fakes(remover: remover))
    await app.clean.scan()
    app.place = .ask
    await app.ask.ask("What can I delete safely?")
    #expect(app.ask.turns[0].next == .clean)
    app.ask.openNext(app.ask.turns[0])
    #expect(app.tab == .clean && remover.history().isEmpty)
    guard case .found = app.clean.phase else { return #expect(Bool(false), "Clean changed its state") }
}

// MARK: The ignore list

/// A folder made for one test, with a home, real files and a Trash of its own.
private struct Tree {
    let home: String
    init() throws {
        let made = FileManager.default.temporaryDirectory.appendingPathComponent("clmfm-ask-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        home = String(cString: realpath(made.path, nil)!)
    }
    func remove() { try? FileManager.default.removeItem(atPath: home) }
    func file(_ path: String) throws {
        let url = URL(fileURLWithPath: home + path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 1, count: 20_000).write(to: url)
    }
    func there(_ path: String) -> Bool { FileManager.default.fileExists(atPath: home + path) }
    func found(_ path: String, _ tier: Tier = .review) -> Item {
        var i = item(home + path, tier)
        i.measure = Walker.measure(home + path)
        return i
    }
    var remover: TrashRemover { TrashRemover(home: home, allowed: [], mover: FolderTrash(folder: home + "/.Trash")) }
    var ignore: FileIgnoreStore { FileIgnoreStore(home: home) }
    func damage() throws { try Data("{ not json".utf8).write(to: IgnoreList.url(home: home)) }
}

/// The ignored file is no item of the scan, so only the list itself knows of it.
@MainActor @Test(arguments: [false, true]) func aFolderThatHoldsSomethingIgnoredStays(_ afterTheQuestion: Bool) async throws {
    let tree = try Tree()
    defer { tree.remove() }
    for path in ["/a/models/x", "/b/models/x", "/b/models/keep/y"] { try tree.file(path) }
    let ignore = { try tree.ignore.add(tree.home + "/b/models/keep") }
    let remover = tree.remover
    if !afterTheQuestion { try ignore() }
    let chat = await Chat([tree.found("/a/models"), tree.found("/b/models")], remover: remover, ignore: tree.ignore)
    let held = chat.turn.items.first { $0.path.hasSuffix("/b/models") }!
    if afterTheQuestion {
        await chat.removal.ask(chat.turn.items, in: chat.turn)
        #expect(chat.removal.question?.rows.count == 2)
        try ignore()
    } else {
        // The row says so and has no button.
        #expect(!chat.removal.canPick(held))
        #expect(chat.removal.stays(held)?.hasSuffix("/b/models/keep, which you chose to hide") == true)
        // Ignored since the page was read: the press finds out.
        try tree.ignore.remove(tree.home + "/b/models/keep")
        await chat.removal.refresh()
        #expect(chat.removal.canPick(held))
        try ignore()
        await chat.removal.ask(chat.turn.items, in: chat.turn)
        #expect(chat.removal.question?.rows.map(\.path) == [tree.home + "/a/models"])
        #expect(chat.removal.question?.message.contains("which you chose to hide") == true)
    }
    await chat.yes()
    #expect(tree.there("/b/models/x") && tree.there("/b/models/keep/y") && !tree.there("/a/models"))
    #expect(remover.history().flatMap { $0.moved.map(\.original) } == [tree.home + "/a/models"])
}

@MainActor @Test(arguments: [false, true]) func nothingGoesWhileTheIgnoreListCannotBeRead(_ afterTheQuestion: Bool) async throws {
    let tree = try Tree()
    defer { tree.remove() }
    try tree.file("/a/models/x")
    try tree.ignore.add(tree.home + "/elsewhere")
    let remover = tree.remover
    let chat = await Chat([tree.found("/a/models")], remover: remover, ignore: tree.ignore)
    if afterTheQuestion {
        await chat.press("models")
        #expect(chat.removal.question?.button != nil)
        try tree.damage()
    } else {
        try tree.damage()
        await chat.press("models")
        #expect(chat.removal.question?.button == nil && chat.removal.question?.rows.first?.note.contains("hidden list") == true)
    }
    await chat.yes()
    await chat.removal.refresh()
    #expect(tree.there("/a/models/x") && remover.history().isEmpty)
    #expect(chat.removal.stays(chat.turn.items[0]) == "your hidden list can't be read")
}

/// An ignored rule hides its items from the scan, which says so only in the reasons of the folder around them.
@MainActor @Test func whatTheScanSaysHoldsAnIgnoredItemStays() async {
    let list = IgnoreList(rules: ["hidden"])
    var inner = item("/h/models/chats", .junk)
    inner.rule = "hidden"
    for tier in [Tier.idle, .review] {
        let seen = list.apply([item("/h/models", tier, reasons: ["big"]), inner])
        #expect(seen.map(\.tier) == [.review] && list.apply(seen).map(\.reasons) == seen.map(\.reasons))
        let chat = await Chat(seen, ignore: MemoryIgnoreStore(list))
        #expect(!chat.removal.canPick(chat.turn.items[0]))
        chat.disk.items = []
        await chat.removal.move(seen, in: chat.turn.id)
        #expect(chat.moved.isEmpty)
        // Not known to the row, as after a new rule was ignored: the press finds it in the fresh scan.
        let late = await Chat([item("/h/models", .review)], ignore: MemoryIgnoreStore(list))
        late.disk.items = seen
        await late.press("models")
        #expect(late.removal.question?.button == nil)
    }
}

@MainActor @Test func projectDependenciesNeverRideAlong() async {
    let chat = await Chat([item("/h/shop/build", .review), item("/h/shop/build/node_modules", .cold)])
    await chat.press("build")
    #expect(chat.removal.question?.button == nil)
    #expect(chat.removal.question?.rows.first?.note.contains("project dependencies") == true)
}

// MARK: Between the question and the yes

@MainActor @Test func ticksChangedWhileTheQuestionIsOpenChangeNothing() async {
    let chat = await Chat([item("/h/models", .review), item("/h/target", .review)])
    chat.removal.tick(chat.picked("models")[0], in: chat.turn)
    await chat.removal.ask(chat.removal.chosen(in: chat.turn), in: chat.turn)
    chat.removal.tick(chat.picked("target")[0], in: chat.turn)
    chat.removal.tick(chat.picked("models")[0], in: chat.turn)
    #expect(chat.removal.chosen(in: chat.turn).map(\.name) == ["models"])
    await chat.yes()
    #expect(chat.moved == ["/h/models"])
}

@MainActor @Test func whatGrewOrTurnedIntoADecisionStays() async {
    let chat = await Chat([item("/h/grew", .junk), item("/h/safe", .idle), item("/h/same", .junk)])
    await chat.press("grew", "safe", "same")
    #expect(chat.removal.question?.rows.count == 3)
    chat.disk.items[0].measure.bytes = 101
    chat.disk.items[1].tier = .review
    await chat.yes()
    #expect(chat.moved == ["/h/same"])
    let why = Dictionary(uniqueKeysWithValues: chat.removal.removals[0].record.refused.map { ($0.path, $0.reason) })
    #expect(why["/h/grew"] == "it changed since you were asked")
    #expect(why["/h/safe"]?.hasPrefix("it needs your decision now") == true)
}

@MainActor @Test func theYesWaitsAtTheGateAndHoldsTheChatFromTheFirstMoment() async {
    let removals = Removals()
    let chat = await Chat([item("/h/models", .review)], removals: removals)
    await chat.press("models")
    await removals.exclusive {
        let question = chat.removal.question
        chat.removal.question = nil
        question?.run()
        // Before anything else could run: the chat cannot be cleared under it.
        #expect(chat.removal.work == .moving(chat.turn.id) && !chat.model.canClear)
        // The yes is at the gate behind this hold: nothing is scanned or moved until the hold ends.
        for _ in 0..<10_000 where removals.running < 2 { await Task.yield() }
        #expect(removals.running == 2)
        #expect(chat.moved.isEmpty && chat.disk.scans == 1)
    }
    await chat.settled()
    #expect(chat.moved == ["/h/models"])
}

private struct Breaks: Remover {
    struct Stopped: Error {}
    let inner = FakeRemover()
    func plan(_ items: [Item], maxTier: Tier, picked: Set<String>) -> RemovalPlan { inner.plan(items, maxTier: maxTier, picked: picked) }
    func execute(_ plan: RemovalPlan) async throws -> RemovalRecord { throw Stopped() }
    func undo(_ recordID: String) async throws -> UndoResult { try await inner.undo(recordID) }
    func history() -> [RemovalRecord] { inner.history() }
}

@MainActor @Test func aRemovalThatStopsPartwayPointsToHistory() async {
    let chat = await Chat([item("/h/models", .review)], remover: Breaks())
    await chat.press("models")
    await chat.yes()
    #expect(chat.removal.interrupted == [chat.turn.id] && chat.removal.failure?.contains("History") == true)
    #expect(chat.removal.removals.isEmpty && chat.removal.work == nil)
}

// MARK: The other pages

@MainActor @Test func theOtherPagesAndAskWaitForEachOther() async {
    let disk = Disk([item("/h/models", .review)])
    let app = layoutApp(.fakes(scanner: disk))
    #expect(!app.ask.removal.othersBusy() && !app.keep.isBusy())
    let turn = AskModel.Turn(id: 1, question: "q", items: disk.items.map(AskItem.init))
    let (hold, go) = AsyncStream<Void>.makeStream()
    disk.during { for await _ in hold {} }
    let press = Task { await app.ask.removal.ask(turn.items, in: turn) }
    for _ in 0..<2000 where disk.scans == 0 { try? await Task.sleep(for: .milliseconds(1)) }
    // Ask is scanning: the helper starts no scan, and Clean's waits.
    #expect(app.keep.isBusy())
    let scan = Task { await app.clean.scan() }
    for _ in 0..<10_000 where !app.clean.isBusy { await Task.yield() }
    // Clean's scan has started and waits for Ask's to end, which the held disk keeps from ending: it cannot scan yet.
    #expect(disk.scans == 1 && app.clean.isBusy && app.ask.removal.othersBusy())
    go.finish()
    await press.value
    await scan.value
    #expect(disk.scans == 2 && !app.ask.removal.othersBusy())
}

@MainActor @Test func anUndoOnAnotherPageReachesTheAnswer() async throws {
    let remover = FakeRemover()
    let disk = Disk([item("/h/models", .review)])
    let app = layoutApp(.fakes(scanner: disk, remover: remover))
    await app.ask.removal.move(disk.items, in: 1)
    #expect(app.ask.removal.canUndo(app.ask.removal.removals[0]))
    await app.history.refresh()
    await app.history.undo(app.history.records[0])
    // What History's button does after it, as every page that moves or puts back does.
    await app.clean.refreshUndoable()
    #expect(!app.ask.removal.canUndo(app.ask.removal.removals[0]) && !app.ask.removal.isMoved("/h/models"))
}

/// A catalog with one rule of each kind that finds files, for a tree: an ignored one is looked up on the disk.
private func rules(in tree: Tree) throws -> Catalog {
    let folder = URL(fileURLWithPath: tree.home + "/rules")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(
        """
        [[rule]]
        id = "by.path"
        name = "Chats"
        bucket = "caches"
        kind = "path"
        paths = ["\(tree.home)/*/models/chats"]
        cost = "redownload"

        [[rule]]
        id = "by.name"
        name = "Build output"
        bucket = "caches"
        kind = "artifact"
        names = ["outhere"]
        cost = "rebuild"
        """.utf8
    ).write(to: folder.appendingPathComponent("test.toml"))
    var catalog = Catalog.load(from: folder)
    catalog.expansion.projectRoots = [tree.home + "/code"]
    #expect(catalog.problems.isEmpty && catalog.rules.count == 2)
    return catalog
}

/// Analyze on a real tree, after a scan that found nothing in it.
@MainActor private func analyzing(_ tree: Tree) async throws -> (app: AppModel, remover: TrashRemover) {
    let remover = tree.remover
    var services = Services.fakes(scanner: FreshlyEmpty(), remover: remover, ignore: tree.ignore)
    services.catalog = try rules(in: tree)
    let app = layoutApp(services)
    await app.clean.scan()
    return (app, remover)
}

private struct FreshlyEmpty: ScanService {
    func scan(progress: (@Sendable (ScanProgress) -> Void)?) async -> Report {
        Report(scannedAt: Int64(Date().timeIntervalSince1970), seconds: 0, items: [])
    }
}

private func entry(_ tree: Tree, _ path: String) -> FolderEntry {
    FolderEntry(path: tree.home + path, name: (path as NSString).lastPathComponent, isFolder: true, bytes: 100)
}

@MainActor private func yes(_ app: AppModel) async {
    for _ in 0..<3000 where app.analyze.checking { try? await Task.sleep(for: .milliseconds(1)) }
    let question = app.analyze.question
    app.analyze.question = nil
    question?.run()
    for _ in 0..<3000 where app.analyze.failure == nil && app.analyze.moved == nil { try? await Task.sleep(for: .milliseconds(1)) }
}

@MainActor @Test(arguments: [false, true]) func analyzeKeepsAFolderThatHoldsSomethingIgnored(_ afterTheQuestion: Bool) async throws {
    let tree = try Tree()
    defer { tree.remove() }
    for path in ["/a/models/x", "/a/models/keep/y", "/b/other/x"] { try tree.file(path) }
    let (app, remover) = try await analyzing(tree)
    if !afterTheQuestion { try tree.ignore.add(tree.home + "/a/models/keep") }
    app.analyze.ask(entry(tree, "/a/models"))
    if afterTheQuestion {
        #expect(app.analyze.question != nil)
        try tree.ignore.add(tree.home + "/a/models/keep")
        await yes(app)
    } else {
        #expect(app.analyze.question == nil)
    }
    #expect(app.analyze.failure?.contains("which you chose to hide") == true)
    #expect(tree.there("/a/models/keep/y") && remover.history().isEmpty)
    // Another folder still goes.
    app.analyze.failure = nil
    app.analyze.ask(entry(tree, "/b/other"))
    await yes(app)
    #expect(app.analyze.failure == nil && !tree.there("/b/other") && tree.there("/a/models/x"))
}

/// The look at the disk takes a moment: the last click is the one that counts, and only in its own folder.
@MainActor @Test func analyzeAsksAboutTheLastClickInTheFolderOnScreen() async throws {
    let tree = try Tree()
    defer { tree.remove() }
    for path in ["/b/one/x", "/b/two/x"] { try tree.file(path) }
    let (app, _) = try await analyzing(tree)
    try tree.ignore.add("by.path")
    func checked() async { for _ in 0..<3000 where app.analyze.checking { try? await Task.sleep(for: .milliseconds(1)) } }
    await app.analyze.open(tree.home + "/b")
    app.analyze.ask(entry(tree, "/b/one"))
    app.analyze.ask(entry(tree, "/b/two"))
    await checked()
    #expect(app.analyze.question?.title == "Move two to the Trash?")
    app.analyze.question = nil
    app.analyze.ask(entry(tree, "/b/one"))
    #expect(app.analyze.checking)
    await app.analyze.open(tree.home + "/a")
    await checked()
    #expect(!app.analyze.checking && app.analyze.question == nil && app.analyze.failure == nil)
}

/// What an ignored rule covers is in no scan's report, so it is looked up at the press.
@MainActor
@Test(arguments: [
    ("by.path", "/a/models"), ("by.path", "/a"), ("by.path", "/a/models/chats"), ("by.name", "/code/shop"), ("by.name", "/code"),
    ("by.name", "/code/shop/outhere"), ("by.name", "/code/shop/outhere/y"),
])
func analyzeKeepsWhatAnIgnoredRuleCovers(_ rule: String, _ picked: String) async throws {
    let tree = try Tree()
    defer { tree.remove() }
    for path in ["/a/models/chats/y", "/code/shop/outhere/y/z"] { try tree.file(path) }
    let (app, remover) = try await analyzing(tree)
    app.analyze.ask(entry(tree, picked))
    try tree.ignore.add(rule)
    await yes(app)
    #expect(app.analyze.failure?.contains("you chose to hide") == true)
    #expect(tree.there("/a/models/chats/y") && tree.there("/code/shop/outhere/y") && remover.history().isEmpty)
    // Ignored already: no question is asked.
    app.analyze.failure = nil
    app.analyze.ask(entry(tree, picked))
    for _ in 0..<3000 where app.analyze.checking { try? await Task.sleep(for: .milliseconds(1)) }
    #expect(app.analyze.question == nil && app.analyze.failure?.contains("you chose to hide") == true)
    // The rule covers nothing in the other place.
    app.analyze.failure = nil
    let other = rule == "by.path" ? "/code/shop" : "/a/models"
    app.analyze.ask(entry(tree, other))
    await yes(app)
    #expect(app.analyze.failure == nil && !tree.there(other))
}

/// Rules that cannot be read may cover anything; no scan, or an old one, knows too little.
@MainActor @Test func analyzeRefusesWhenItCannotKnow() async throws {
    let tree = try Tree()
    defer { tree.remove() }
    try tree.file("/a/models/y")
    let remover = tree.remover
    var services = Services.fakes(scanner: FreshlyEmpty(), remover: remover, ignore: tree.ignore)
    services.catalog = Catalog(rules: [], problems: ["broken"])
    let app = layoutApp(services)
    await app.analyze.trash(entry(tree, "/a/models"), warned: [])
    #expect(app.analyze.failure?.contains("click Scan") == true)
    await app.clean.scan()
    try tree.ignore.add("by.path")
    await app.analyze.trash(entry(tree, "/a/models"), warned: [])
    #expect(app.analyze.failure?.contains("can't tell what the rules you chose to hide cover") == true)
    let old = Report(scannedAt: Int64(Date().timeIntervalSince1970) - 4000, seconds: 0, items: [])
    #expect(AnalyzeModel.refusal(tree.home + "/a/models", old)?.contains("over an hour old") == true)
    #expect(tree.there("/a/models/y") && remover.history().isEmpty)
}

/// The disk says `code`; the settings, a link or the person may spell it otherwise.
@Test(arguments: [
    ("/CODE", "/code/shop"), ("/code", "/CODE/shop"), ("/code", "/code/SHOP"), ("/code", "/code/shop/OUTHERE/y"), ("/CODE/shop", "/code"),
    ("/code", "/link/shop"), ("/link", "/code/shop"), ("/code", "/link/shop/outhere/y"),
])
func anIgnoredRuleIsFoundUnderEverySpelling(_ root: String, _ picked: String) throws {
    let tree = try Tree()
    defer { tree.remove() }
    try tree.file("/code/shop/outhere/y/z")
    try tree.file("/code/docs/z")
    try FileManager.default.createSymbolicLink(atPath: tree.home + "/link", withDestinationPath: tree.home + "/code")
    var catalog = try rules(in: tree)
    catalog.expansion.projectRoots = [tree.home + root]
    let list = catalog.resolve(IgnoreList(rules: ["by.name"]), at: [tree.home + picked])
    #expect(list.refusal(path: tree.home + picked)?.contains("you chose to hide") == true)
    let docs = tree.home + "/code/docs"
    #expect(catalog.resolve(IgnoreList(rules: ["by.name"]), at: [docs]).refusal(path: docs) == nil)
}

/// A provider rule finds its files by code: here old backups of a device, in this tree's own home.
@Test func whatAnIgnoredProviderRuleFindsStays() throws {
    let tree = try Tree()
    defer { tree.remove() }
    let backups = tree.home + "/Library/Application Support/MobileSync/Backup"
    for (name, date) in [("old", 1_000_000.0), ("new", 2_000_000.0)] {
        for (file, plist) in [
            ("Info.plist", ["Last Backup Date": Date(timeIntervalSince1970: date), "Target Identifier": "d"] as [String: Any]),
            ("Status.plist", ["SnapshotState": "finished"]),
        ] {
            try FileManager.default.createDirectory(atPath: "\(backups)/\(name)", withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                .write(to: URL(fileURLWithPath: "\(backups)/\(name)/\(file)"))
        }
    }
    let folder = URL(fileURLWithPath: tree.home + "/rules")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let rule = """
        [[rule]]
        id = "backups"
        name = "Old backups"
        bucket = "caches"
        kind = "provider"
        provider = "ios-backups"
        cost = "data"
        """
    try Data(rule.utf8).write(to: folder.appendingPathComponent("test.toml"))
    let catalog = Catalog.load(from: folder)
    func refusal(_ path: String) -> String? {
        catalog.resolve(IgnoreList(rules: ["backups"]), at: [path], home: tree.home).refusal(path: path)
    }
    #expect(refusal(backups)?.contains("Backup/old, which you chose to hide") == true)
    #expect(refusal(backups + "/old") == "you chose to hide it")
    #expect(refusal(backups + "/new") == nil && refusal(tree.home + "/rules") == nil)
}

/// "Select all" takes the safe list only: what needs a decision is never ticked in bulk. The answer starts with the safe
/// list ticked, so the first press is Deselect All.
@MainActor @Test func selectAllTicksTheSafeListOnly() async {
    let chat = await Chat([item("/h/Library/Caches/a", .junk), item("/h/.npm/b", .cold), item("/h/models", .review), item("/h/c", .hot)])
    #expect(chat.removal.selectable(in: chat.turn).map(\.name) == ["a", "b"] && chat.removal.allSelected(in: chat.turn))
    #expect(Set(chat.removal.chosen(in: chat.turn).map(\.name)) == ["a", "b"])
    chat.removal.selectAll(in: chat.turn)
    #expect(chat.removal.chosen(in: chat.turn).isEmpty && !chat.removal.allSelected(in: chat.turn))
    chat.removal.tick(chat.picked("models")[0], in: chat.turn)
    chat.removal.selectAll(in: chat.turn)
    #expect(Set(chat.removal.chosen(in: chat.turn).map(\.name)) == ["a", "b", "models"] && chat.removal.allSelected(in: chat.turn))
    #expect(chat.removal.chosenSafe(in: chat.turn).map(\.name) == ["a", "b"])
    // Deselect All leaves the one ticked by hand.
    chat.removal.selectAll(in: chat.turn)
    #expect(chat.removal.chosen(in: chat.turn).map(\.name) == ["models"] && chat.removal.chosenSafe(in: chat.turn).isEmpty)
    chat.removal.selectAll(in: chat.turn)
    #expect(chat.remover.history().isEmpty, "ticking moves nothing")
}

/// The Trash is measured once for a scan, and only by an answer that names it.
@MainActor @Test func theTrashIsMeasuredOncePerScan() async {
    let reads = Reads()
    let trash = TrashControl(
        usage: {
            reads.add()
            return TrashShare(fromClmfm: 0, total: 5_000)
        }, empty: { _, _ in nil }, folders: ["/h/.Trash"])
    let model = AskModel(services: .fakes(trash: trash, asker: { RuleAsker(context: $0) }), removals: Removals())
    let report = Report(scannedAt: 1, seconds: 0, items: [item("/h/Library/Caches/a", .junk), item("/h/.Trash/old", .review, 4_000)])
    model.scans = { (report, nil) }
    await model.ask("What can I delete safely?")
    await model.ask("why is my disk full?")
    #expect(reads.value == 1 && model.turns.allSatisfy { $0.text?.contains("Your Trash holds") == true })
    #expect(model.turns.allSatisfy { !$0.items.contains { $0.path.hasPrefix("/h/.Trash/") } })
    model.scans = { (Report(scannedAt: 2, seconds: 0, items: report.items), nil) }
    await model.ask("What can I delete safely?")
    #expect(reads.value == 2)
}

private final class Reads: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func add() { lock.withLock { n += 1 } }
    var value: Int { lock.withLock { n } }
}
