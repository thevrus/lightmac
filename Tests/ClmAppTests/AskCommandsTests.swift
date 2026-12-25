// Ask's slash commands, all read from the one table. Fakes only.
import BrewKit
import Foundation
import Testing
import Uninstall

@testable import CleanKit
@testable import ClmApp

/// Stands in for the AI: no command may reach it.
private struct NoAsker: Asker {
    var availability: AskAvailability { .unavailable("test") }
    func ask(_ question: String) async -> AskAnswer {
        Issue.record("A command was sent to the model: \(question)")
        return AskAnswer(text: "", items: [], source: .rules)
    }
}

@MainActor private func scannedApp(_ remover: FakeRemover = FakeRemover()) async -> AppModel {
    let left = Leftover(path: "/h/Library/Caches/gone", bytes: 5_000_000, confidence: .certain, reason: "r", preselected: true)
    let orphans = OrphanReport(groups: [OrphanGroup(identifier: "com.gone", name: "Gone", items: [left], kept: [])])
    let app = layoutApp(.fakes(remover: remover, asker: { _ in NoAsker() }, orphans: { orphans }))
    await app.clean.scan()
    app.place = .ask
    return app
}

@MainActor private func type(_ text: String, in app: AppModel) async -> AskModel.Turn? {
    app.ask.draft = text
    await app.ask.askDraft()
    return app.ask.turns.last
}

@Test func everyWordFindsOneCommandAndTypedInFullItIsFirst() {
    let words = AskCommand.all.flatMap { [$0.name] + $0.also }
    #expect(Set(words).count == words.count)
    #expect(AskCommand.matching("/") == AskCommand.all)
    for command in AskCommand.all {
        #expect(!command.detail.isEmpty && !command.detail.hasSuffix("."))
        for word in [command.name] + command.also {
            #expect(AskCommand.matching("/" + word).first == command, "\(word)")
            #expect(AskCommand.parse("/\(word.uppercased())  some words ")?.command == command)
            #expect(AskCommand.parse("/\(word)  some words ")?.filter == (command.filters ? "some words" : ""))
        }
    }
    #expect(AskCommand.matching("/apps x").isEmpty && AskCommand.matching("apps").isEmpty && AskCommand.parse("/app") == nil)
}

@Test func helpListsTheWholeTable() {
    for command in AskCommand.all { #expect(AskCommand.help.text.contains("/\(command.name): \(command.detail)")) }
}

/// Each command from the table answers with no model, moves, installs and updates nothing, and ticks only the safe
/// list in the chat. (/leftovers reads that list as a first visit to its page does, with the page's own first ticks.)
@MainActor @Test(arguments: AskCommand.all.filter { $0.kind != .clear }.map(\.name))
func aCommandAnswersAndTicksOnlyTheSafeListInTheChat(_ name: String) async throws {
    let remover = FakeRemover()
    let app = await scannedApp(remover)
    let turn = try #require(await type("/" + name, in: app))
    #expect(turn.question == "/" + name && turn.text?.isEmpty == false && turn.isDone && turn.note == nil)
    #expect(app.ask.draft.isEmpty && app.place == .ask)
    let ticked = app.ask.removal.ticked[turn.id] ?? []
    #expect(ticked == Set(turn.items.filter { $0.verdict == .safe && app.ask.removal.canPick($0) }.map(\.path)))
    #expect(remover.history().isEmpty && app.ask.removal.question == nil)
    #expect(!app.updates.running)
    app.ask.openNext(turn)
    #expect(remover.history().isEmpty && !app.updates.running)
}

/// The same words as the plain question, so the two can never disagree.
@MainActor
@Test(arguments: [
    ("/clean", "What can I delete safely?"), ("/space", "What is taking the most space?"), ("/startup", "what starts with my Mac"),
    ("/health", "How is my Mac doing?"), ("/checkup", "Give me a full checkup"),
])
func aCommandSaysWhatTheQuestionGets(_ command: String, _ question: String) async throws {
    let app = layoutApp(.fakes)
    await app.clean.scan()
    let one = try #require(await type(command, in: app))
    let other = try #require(await type(question, in: app))
    #expect(one.text == other.text && one.items == other.items && one.next == other.next)
}

@MainActor @Test func eachAnswerOpensItsOwnPage() async throws {
    let app = await scannedApp()
    let goes: [(String, (AppModel) -> Bool)] = [
        ("/clean", { $0.tab == .clean && $0.cleanPath.isEmpty }), ("/space", { $0.tab == .folders }),
        ("/projects", { $0.tab == .developer }),
        ("/leftovers", { $0.tab == .clean && $0.cleanPath == [.orphans] }),
        ("/apps", { $0.tab == .uninstall }), ("/updates", { $0.tab == .updates }),
        ("/startup", { $0.tab == .startup }),
    ]
    for (command, isThere) in goes {
        app.place = .ask
        app.ask.openNext(try #require(await type(command, in: app)))
        #expect(isThere(app), "\(command)")
    }
}

@MainActor @Test func aFilterNarrowsAndSaysWhenNothingMatches() async throws {
    let app = await scannedApp()
    let decide = app.clean.report!.items.filter { $0.tier == .review }
    let one = try #require(decide.first)
    let review = try #require(await type("/review \(one.name)", in: app))
    #expect(!review.items.isEmpty && review.items.allSatisfy { $0.name.localizedCaseInsensitiveContains(one.name) })
    for command in AskCommand.all where command.filters {
        let turn = try #require(await type("/\(command.name) zzqq", in: app))
        #expect(
            turn.question == "/\(command.name) zzqq" && turn.text?.contains("zzqq") == true && turn.items.isEmpty,
            "\(command.name): \(turn.text ?? "")")
    }
    // Words after any other command are ignored, not asked.
    #expect(await type("/clean zzqq", in: app)?.question == "/clean")
}

@MainActor @Test func reviewListsOnlyWhatNeedsADecision() async throws {
    let app = await scannedApp()
    let turn = try #require(await type("/review", in: app))
    #expect(!turn.items.isEmpty && turn.items.allSatisfy { $0.verdict == .decide })
    #expect(app.ask.removal.ticked.isEmpty)
}

@MainActor @Test func scanScansAndThenSaysWhatCanGo() async throws {
    let app = layoutApp(.fakes(asker: { _ in NoAsker() }))
    #expect(app.clean.report == nil)
    let turn = try #require(await type("/scan", in: app))
    #expect(app.clean.report != nil && turn.next == .clean)
    #expect(turn.text == (await type("/clean", in: app))?.text)
}

@MainActor @Test func historyNamesWhatWasMovedAndUndoesNothing() async throws {
    let remover = FakeRemover()
    let app = await scannedApp(remover)
    #expect(await type("/history", in: app)?.text == "LightMac has moved nothing yet.")
    _ = try await remover.execute(remover.plan([Fakes.report.items[0]], maxTier: .idle, picked: []))
    let turn = try #require(await type("/history", in: app))
    #expect(turn.text?.contains(remover.history()[0].title) == true && turn.next == .history)
    #expect(remover.history().count == 1 && !remover.history()[0].undone)
}

/// A check that did not see everything never says all is well.
@Test func theListsSayWhatTheyCouldNotSee() {
    #expect(AskAnswer.updates(nil, usable: true, filter: "").text.contains("could not check"))
    #expect(AskAnswer.updates(AppUpdateReport(), usable: false, filter: "").text.contains("Homebrew"))
    #expect(AskAnswer.updates(AppUpdateReport(), usable: true, filter: "").text == "Every app is up to date.")
    var partly = AppUpdateReport()
    partly.problems = ["x"]
    #expect(AskAnswer.updates(partly, usable: true, filter: "").text == "No newer version found. Some apps could not be checked.")
    #expect(AskAnswer.leftovers(OrphanReport(), filter: "").text.hasPrefix("No deleted app"))
    #expect(AskAnswer.leftovers(OrphanReport(notes: ["x"]), filter: "").text.contains("could not be read"))
    #expect(AskAnswer.projects(nil, filter: "").text.contains("could not"))
}

@MainActor @Test func askAgainRunsTheCommandOnceMore() async throws {
    let app = await scannedApp()
    let turn = try #require(await type("/apps zzqq", in: app))
    await app.ask.again(turn)
    #expect(app.ask.turns.map(\.question) == ["/apps zzqq", "/apps zzqq"])
}
