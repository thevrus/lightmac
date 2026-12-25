import CleanKit
import Foundation
import Testing

@testable import ClmApp

@MainActor private func askedModel() async -> AskModel {
    let model = AskModel(services: .fakes, removals: Removals())
    await model.ask("How is my Mac doing?")
    #expect(model.turns.count == 1)
    return model
}

@MainActor @Test(arguments: ["/clear", "  /Clear ", "/CLEAR\n", "/cle", "/clear my disk", "/new"])
func aClearCommandClearsAndIsNeverAsked(_ typed: String) async {
    let model = await askedModel()
    model.draft = typed
    if typed == "/cle" { model.choose(1) }  // Clean comes first
    #expect(model.canAsk)
    await model.askDraft()
    #expect(model.turns.isEmpty && model.draft.isEmpty && model.menu.isEmpty)
    #expect(model.cleared?.map(\.question) == ["How is my Mac doing?"])
}

@MainActor @Test func clearOnAnEmptyPageIsNotAskedEither() async {
    let model = AskModel(services: .fakes, removals: Removals())
    model.draft = "/clear"
    await model.askDraft()
    #expect(model.turns.isEmpty && model.draft.isEmpty && model.cleared == nil)
}

@MainActor @Test(arguments: ["/nope", "/cleared", "/Users/x/Library", "clear"])
func anyOtherSlashWordIsAQuestion(_ typed: String) async {
    let model = await askedModel()
    model.draft = typed
    #expect(model.menu.isEmpty)
    await model.askDraft()
    #expect(model.turns.map(\.question) == ["How is my Mac doing?", typed])
}

@MainActor @Test func escClosesTheListUntilTheNextKeyAndTheArrowsStayInIt() async {
    let model = await askedModel()
    model.draft = "/c"
    let count = model.menu.count
    model.choose(-1)
    #expect(model.chosen == count - 1)
    model.choose(1)
    #expect(model.chosen == 0)
    model.closeMenu()
    #expect(model.menu.isEmpty)
    // Closed: a part of a command is only text again, a whole one still runs.
    model.draft = "/cl"
    #expect(model.menu.map(\.name) == ["clean", "clear"])
    model.closeMenu()
    await model.askDraft()
    #expect(model.turns.map(\.question).last == "/cl")
    model.draft = "/clear"
    model.closeMenu()
    await model.askDraft()
    #expect(model.turns.isEmpty)
}

@MainActor @Test func clearingStopsTheAnswerKeepsTheDraftAndCanBeUndone() async {
    let model = await askedModel()
    model.pace = .milliseconds(50)
    let asked = Task { await model.ask("What is taking the most space?") }
    for _ in 0..<2000 where model.turns.last?.isWriting != true { try? await Task.sleep(for: .milliseconds(2)) }
    #expect(model.isBusy)
    model.draft = "half a question"
    model.clear()
    #expect(model.turns.isEmpty && !model.isBusy && model.draft == "half a question")
    await asked.value
    #expect(model.turns.isEmpty)
    model.undoClear()
    #expect(model.turns.count == 2 && model.turns.allSatisfy(\.isDone) && model.cleared == nil)
}

@MainActor @Test func undoOfClearEndsWithTheTimeOrTheNextQuestion() async {
    let model = await askedModel()
    model.clear()
    await model.ask("Which apps don’t I use?")
    #expect(model.cleared == nil)
    model.undoClear()
    #expect(model.turns.map(\.question) == ["Which apps don’t I use?"])

    model.undoTime = .milliseconds(5)
    model.clear()
    for _ in 0..<2000 where model.cleared != nil { try? await Task.sleep(for: .milliseconds(2)) }
    #expect(model.cleared == nil)
}

@MainActor @Test func clearingTouchesNoFileAndNoHistory() async throws {
    let remover = FakeRemover()
    let item = Fakes.report.items[0]
    _ = try await remover.execute(remover.plan([item], maxTier: .idle, picked: []))
    let model = AskModel(services: .fakes(remover: remover), removals: Removals())
    await model.ask("What can I delete safely?")
    model.clear()
    #expect(remover.history().count == 1 && remover.history()[0].undone == false)
}
