import CleanKit
import Foundation
import Testing

@testable import ClmApp

/// Answers only when told to, so a question can be stopped while it is being read.
private actor Gate {
    private var open = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    func wait() async { if !open { await withCheckedContinuation { waiting.append($0) } } }
    func release() {
        open = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}

private struct GatedAsker: Asker {
    var gate: Gate
    var availability: AskAvailability { .unavailable("test") }
    func ask(_ question: String) async -> AskAnswer {
        await gate.wait()
        return AskAnswer(text: "Answer to \(question). It needs your decision.", items: [], source: .rules)
    }
}

/// Waits until it is so. The minute only ends a wait that would never end: a busy Mac can take ten seconds.
@MainActor func until(_ done: () -> Bool) async {
    let deadline = ContinuousClock.now + .seconds(60)
    while !done(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(2)) }
    #expect(done())
}

@Test func anAnswerIsWrittenInWholeWordsAndEndsWhole() {
    let text = "You can free 4 GB.\n\nTwo items  need you."
    let ends = AskModel.steps(text)
    #expect(ends == ends.sorted() && ends.last == text.count)
    for end in ends.dropLast() {
        let next = text[text.index(text.startIndex, offsetBy: end)]
        #expect(next.isWhitespace)
    }
    let long = AskModel.steps(Array(repeating: "word", count: 1000).joined(separator: " "))
    #expect(long.count <= 81 && long.last == 4999)
    #expect(AskModel.steps("") == [0])
}

@MainActor @Test func wordsComeOneStepAtATimeAndTheDetailsAfterThem() async {
    let gate = Gate()
    await gate.release()
    let model = AskModel(services: .fakes(asker: { _ in GatedAsker(gate: gate) }), removals: Removals())
    model.pace = .milliseconds(20)
    let asked = Task { await model.ask("one") }
    await until { model.turns.first.map { $0.isWriting && !$0.shown.isEmpty } ?? false }
    let turn = model.turns[0]
    #expect(turn.text?.hasPrefix(turn.shown) == true && turn.shown != turn.text && !turn.isDone)
    // The next question does not wait for the words: the answer is there, so it is shown whole.
    #expect(!model.asking && model.isBusy)
    model.draft = "two"
    #expect(model.canAsk)
    await model.askDraft()
    #expect(model.turns[0].isDone && model.turns[0].shown == model.turns[0].text)
    await asked.value
    #expect(model.turns.count == 2 && model.turns[1].isDone && !model.isBusy)
}

@MainActor @Test func stopWhileWritingShowsTheWholeAnswer() async {
    let gate = Gate()
    await gate.release()
    let model = AskModel(services: .fakes(asker: { _ in GatedAsker(gate: gate) }), removals: Removals())
    model.pace = .milliseconds(50)
    let asked = Task { await model.ask("one") }
    await until { model.turns.first?.isWriting == true }
    model.stop()
    // The caution at the end is never cut off.
    #expect(model.turns[0].shown == "Answer to one. It needs your decision." && model.turns[0].isDone && !model.turns[0].stopped)
    await asked.value
}

@MainActor @Test func aStoppedOrClearedQuestionIsNeverAnsweredLater() async {
    let gate = Gate()
    let model = AskModel(services: .fakes(asker: { _ in GatedAsker(gate: gate) }), removals: Removals())
    let first = Task { await model.ask("one") }
    await until { model.asking }
    #expect(!model.turns[0].status.isEmpty)
    model.stop()
    #expect(!model.asking && model.turns[0].stopped && model.turns[0].text == nil)

    let second = Task { await model.ask("two") }
    await until { model.asking }
    model.clear()
    #expect(model.turns.isEmpty && !model.isBusy)

    let third = Task { await model.ask("three") }
    await until { model.asking }
    await gate.release()
    _ = await (first.value, second.value, third.value)
    #expect(model.turns.map(\.question) == ["three"])
    #expect(model.turns[0].text?.hasPrefix("Answer to three") == true)
}

private actor Count {
    private(set) var n = 0
    func add() { n += 1 }
}

@MainActor @Test func aStoppedSystemDataQuestionIsJoinedNotMeasuredAgain() async {
    let gate = Gate(), runs = Count()
    let report = SystemDataBreakdown.report(volume: nil, groups: [], scanItems: [], seconds: 1, complete: true)
    let model = AskModel(
        services: .fakes(space: { _, _ in
            await runs.add()
            await gate.wait()
            return report
        }), removals: Removals())
    var handed = 0
    model.onSystemData = { _ in handed += 1 }
    let first = Task { await model.ask("What is System Data?") }
    await until { model.waitingForMeasure == 1 }
    model.stop()
    let second = Task { await model.ask("What is System Data?") }
    // Joined, not only asked: on a busy Mac the first measure could otherwise end before the second got to it.
    await until { model.waitingForMeasure == 2 }
    await gate.release()
    _ = await (first.value, second.value)
    #expect(await runs.n == 1 && handed == 1)
    #expect(model.turns[0].stopped && model.turns[0].text == nil && model.turns[1].isDone)
}

@Test func aNumberIsNeverWrittenOutWithoutItsUnit() {
    let text = "Google Chrome is using the most memory: 4.2 GB. CPU 34% busy on 8 cores."
    for end in AskModel.steps(text).dropLast() {
        let before = text[..<text.index(text.startIndex, offsetBy: end)]
        #expect(before.last?.isNumber == false, "\(before)")
    }
}

@MainActor @Test func withReduceMotionTheAnswerAppearsWhole() async {
    let gate = Gate()
    let model = AskModel(services: .fakes(asker: { _ in GatedAsker(gate: gate) }), removals: Removals())
    model.pace = .milliseconds(50)
    model.reduceMotion = { true }
    let asked = Task { await model.ask("one") }
    await until { model.asking }
    await gate.release()
    await until { model.turns.first?.text != nil }
    // The same change that put the words there finished them: no frame shows part of it.
    #expect(model.turns[0].written == nil && model.turns[0].isDone && model.turns[0].shown == model.turns[0].text)
    await asked.value
}

@MainActor @Test func clearWhileWritingEndsItCleanlyAndUndoBringsTheWholeAnswer() async {
    let gate = Gate()
    await gate.release()
    let model = AskModel(services: .fakes(asker: { _ in GatedAsker(gate: gate) }), removals: Removals())
    model.pace = .milliseconds(50)
    let asked = Task { await model.ask("one") }
    await until { model.turns.first.map { $0.isWriting && !$0.shown.isEmpty } ?? false }
    model.clear()
    #expect(model.turns.isEmpty && !model.isBusy)
    await asked.value
    #expect(model.turns.isEmpty, "the writing loop changed nothing after the clear")
    model.undoClear()
    #expect(model.turns.count == 1 && model.turns[0].isDone && model.turns[0].shown == "Answer to one. It needs your decision.")
}

@MainActor @Test func anActivityQuestionReadsActivityAndOpensIt() async throws {
    let app = layoutApp(.fakes())
    app.place = .ask
    #expect(AskModel.status(.activity([.energy])) == "Reading what each app uses")
    await app.ask.ask("What’s killing my battery?")
    let turn = try #require(app.ask.turns.last)
    #expect(turn.isDone && turn.next == .activity && turn.items.isEmpty)
    #expect(turn.text?.hasPrefix("Google Chrome is using the most") == true)
    #expect(turn.facts?.contains("Energy impact: Google Chrome (23 processes)") == true)
    app.ask.openNext(turn)
    #expect(app.tab == .activity)
}

/// The app's real engines answer Activity questions from the live readers, never the demo's fake apps. Building the
/// services reads nothing.
@MainActor @Test func theLiveAppNeverAnswersFromTheFakeActivityReader() {
    #expect(Services.live().askActivity.isLive)
    #expect(!Services.fakes().askActivity.isLive)
}
