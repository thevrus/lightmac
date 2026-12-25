// Ask with no scan yet: it has Clean make one and answers the same question from it. Fakes only.
import CleanKit
import Foundation
import Testing

@testable import ClmApp

/// Counts scans, and holds them until `go()` when told to.
private final class HeldScanner: ScanService, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private let hold: AsyncStream<Void>?
    private let sink: AsyncStream<Void>.Continuation?
    init(held: Bool = false) {
        guard held else { (hold, sink) = (nil, nil); return }
        let made = AsyncStream<Void>.makeStream()
        (hold, sink) = (made.stream, made.continuation)
    }
    var scans: Int { lock.withLock { count } }
    func go() { sink?.finish() }
    func scan(progress: (@Sendable (ScanProgress) -> Void)?) async -> Report {
        lock.withLock { count += 1 }
        progress?(ScanProgress(stage: .measuring, foldersRead: 1200, bytesFound: 100))
        if let hold { for await _ in hold {} }
        return await FakeScanService().scan(progress: nil)
    }
}

@MainActor private func type(_ text: String, in app: AppModel) async -> AskModel.Turn? {
    app.ask.draft = text
    await app.ask.askDraft()
    return app.ask.turns.last
}

@MainActor
@Test(arguments: [
    "What can I delete safely?", "I need 20 GB", "free 8 GB", "Should I keep my Xcode stuff?", "Give me a full checkup",
    "how big is the sleepimage",
    "/clean", "/space", "/review", "/checkup",
])
func aQuestionThatNeedsAScanMakesOneAndIsAnswered(_ question: String) async throws {
    let scanner = HeldScanner()
    let app = layoutApp(.fakes(scanner: scanner))
    let turn = try #require(await type(question, in: app))
    #expect(scanner.scans == 1 && isFound(app.clean.phase), "Clean has the result too")
    let text = try #require(turn.text)
    #expect(!text.localizedCaseInsensitiveContains("no scan yet") && !turn.scans && !app.ask.asking)
    // The very answer a scan made beforehand gives.
    let other = layoutApp(.fakes(scanner: HeldScanner()))
    await other.clean.scan()
    let same = try #require(await type(question, in: other))
    #expect(same.text == text && same.items == turn.items && same.next == turn.next)
    // The scan is kept: the next question makes no other.
    _ = await type(question, in: app)
    #expect(scanner.scans == 1)
}

@MainActor
@Test(arguments: [
    "What's killing my battery?", "How is my Mac doing?", "what starts with my Mac", "What's the heaviest app on my Mac?",
    "I need to know why Chrome uses 8 GB of memory", "how big is Xcode", "delete Slack", "hello", "write me a python script", "/health",
    "/apps", "/startup", "/help",
])
func aQuestionThatNeedsNoScanMakesNone(_ question: String) async throws {
    let scanner = HeldScanner()
    let app = layoutApp(.fakes(scanner: scanner))
    let turn = try #require(await type(question, in: app))
    let text = try #require(turn.text)
    #expect(!text.localizedCaseInsensitiveContains("no scan yet"))
    #expect(scanner.scans == 0 && app.clean.report == nil)
}

@MainActor @Test func theSavedScanAnswersWhenTheAppHasNotReadItYet() async throws {
    let scanner = HeldScanner()
    let app = layoutApp(.fakes(scanner: scanner, lastReport: Fakes.report))
    let turn = try #require(await type("/clean", in: app))
    #expect(scanner.scans == 0 && turn.items.isEmpty == false)
}

@MainActor @Test func whileItScansTheTurnShowsCleansOwnLine() async throws {
    let scanner = HeldScanner(held: true)
    let app = layoutApp(.fakes(scanner: scanner))
    let asked = Task { await app.ask.ask("What can I delete safely?") }
    await until { app.clean.bytesSoFar != nil }
    let turn = try #require(app.ask.turns.last)
    #expect(turn.scans && turn.text == nil && app.ask.status(turn) == app.clean.scanLine)
    scanner.go()
    await asked.value
    #expect(app.ask.turns.last?.text != nil)
}

@MainActor @Test(arguments: ["What can I delete safely?", "/clean"])
func aScanCleanAlreadyRunsIsWaitedForNotRepeated(_ question: String) async throws {
    let scanner = HeldScanner(held: true)
    let app = layoutApp(.fakes(scanner: scanner))
    let scan = Task { await app.clean.scan() }
    await until { scanner.scans == 1 }
    let asked = Task { await type(question, in: app) }
    await until { app.ask.turns.last?.status == "Waiting for Clean to finish" }
    scanner.go()
    let turn = try #require(await asked.value)
    await scan.value
    #expect(scanner.scans == 1 && !turn.items.isEmpty)
}

@MainActor @Test(arguments: ["What can I delete safely?", "/checkup"])
func stopEndsTheAnswerAndTheScanGoesOnForClean(_ question: String) async throws {
    let scanner = HeldScanner(held: true)
    let app = layoutApp(.fakes(scanner: scanner))
    let asked = Task { await type(question, in: app) }
    await until { scanner.scans == 1 }
    app.ask.stop()
    #expect(!app.ask.asking && app.clean.isBusy)
    scanner.go()
    _ = await asked.value
    let turn = try #require(app.ask.turns.last)
    #expect(turn.stopped && turn.text == nil && turn.items.isEmpty)
    #expect(isFound(app.clean.phase) && scanner.scans == 1)
}

/// Stopped before its scan began: nothing is left to start one for.
@MainActor @Test func aStoppedQuestionStartsNoScan() async {
    let app = layoutApp(.fakes)
    var steps = 0
    let why = await app.scanForAsk { _ in
        steps += 1
        return false
    }
    #expect(why == nil && steps == 1 && app.clean.report == nil && !app.clean.isBusy)
}

@MainActor @Test(arguments: ["What can I delete safely?", "/clean", "/checkup"])
func aScanThatCannotRunSaysWhyInTheAnswer(_ question: String) async throws {
    let scanner = HeldScanner()
    let app = layoutApp(.fakes(scanner: scanner, rulesProblem: "The cleaning rules are damaged."))
    let turn = try #require(await type(question, in: app))
    #expect(turn.text == "The cleaning rules are damaged." && turn.isDone && !turn.stopped && turn.items.isEmpty)
    #expect(app.clean.failure == nil, "Clean would say the same again")
    #expect(scanner.scans == 0 && !app.ask.asking)
}

/// Whether a name is an app is asked before the scan and after it: the apps are read once.
@MainActor @Test func theAppsAreListedOnceForAQuestion() async {
    let apps = CountedApps()
    let app = layoutApp(.fakes(macFacts: apps))
    await app.ask.ask("how big is the sleepimage")
    #expect(app.clean.report != nil && apps.reads == 1)
}

private final class CountedApps: MacFactsProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var reads: Int { lock.withLock { count } }
    func apps() async -> AppFacts? {
        lock.withLock { count += 1 }
        return await FakeMacFacts().apps()
    }
    func processes() async -> ProcessFacts? { await FakeMacFacts().processes() }
    func power() async -> PowerFacts { await FakeMacFacts().power() }
    func systemState() async -> SystemFacts { await FakeMacFacts().systemState() }
}
