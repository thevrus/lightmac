// Uninstalling apps from Ask. Fakes only: the remover keeps a record and touches no file.
import CleanExec
import Foundation
import Testing
import Uninstall

@testable import CleanKit
@testable import ClmApp

private func installed(_ name: String, cask: String? = nil, id: String? = nil) -> InstalledApp {
    InstalledApp(
        bundleID: id ?? "x.\(name.lowercased())", name: name, path: "/Applications/\(name).app", version: "1", bytes: 10, cask: cask)
}

/// Every app has one sure leftover and one held back.
private struct Shelf: Uninstaller {
    var apps: [InstalledApp]
    static func cache(_ name: String) -> String { "/h/Library/Caches/\(name)" }
    static func data(_ name: String) -> String { "/h/Library/Application Support/\(name)" }
    func installedApps() async -> [InstalledApp] { apps }
    func plan(for app: InstalledApp) async -> UninstallPlan {
        UninstallPlan(
            app: app,
            leftovers: [
                Leftover(path: Self.cache(app.name), bytes: 5, confidence: .certain, reason: "named after it", preselected: true),
                Leftover(path: Self.data(app.name), bytes: 7, confidence: .likely, reason: "may be shared", preselected: false),
            ], notes: [])
    }
    func orphans() async -> [Leftover] { [] }
    func recheck(_ plan: UninstallPlan, picked: Set<String>) async -> [Refusal] { [] }
}

private final class Open: @unchecked Sendable {
    private let lock = NSLock()
    private var held: Set<String>
    init(_ paths: Set<String>) { held = paths }
    var paths: Set<String> {
        get { lock.withLock { held } }
        set { lock.withLock { held = newValue } }
    }
}

private let slack = installed("Slack", cask: "slack")
private let zoom = installed("Zoom", cask: "zoom")
private let figma = installed("Figma", cask: "figma")
private let chrome = installed("Google Chrome", cask: "google-chrome")
private let all = [slack, zoom, figma, chrome, installed("CleanMyMac")]

@MainActor private struct Chat {
    let app: AppModel
    let remover: FakeRemover
    let open: Open
    var apps: AskApps { app.ask.apps }

    init(
        _ list: [InstalledApp] = all, stays: [String: String] = [:], open: Set<String> = [], days: [String: Double] = [:],
        times: [String: Int] = [:], stillInTrash: Bool = true, hidden: [String] = []
    ) {
        let remover = FakeRemover(stays: stays), running = Open(open)
        self.remover = remover
        self.open = running
        let ignore = MemoryIgnoreStore()
        for path in hidden { try? ignore.add(path) }
        var services = Services.fakes(remover: remover, uninstaller: Shelf(apps: list), stillInTrash: { _ in stillInTrash }, ignore: ignore)
        services.system.lastUse = { missing, _ in
            let read = missing.compactMap { app in
                days[app.name].map {
                    (app.id, AppDates(lastUse: AppLastUse(date: Date().addingTimeInterval(-$0 * 86_400), source: .spotlight)))
                }
            }
            return (Dictionary(read, uniquingKeysWith: { a, _ in a }), running.paths)
        }
        services.system.timesOpened = { times[$0.name] }
        app = layoutApp(services)
        app.place = .ask
    }

    @discardableResult func say(_ words: String) async -> AskModel.Turn {
        app.ask.draft = words
        await app.ask.askDraft()
        return app.ask.turns.last!
    }
    func listing(_ turn: AskModel.Turn) -> AskApps.Listing? { apps.listings[turn.id] }
    func names(_ turn: AskModel.Turn) -> [String] { listing(turn)?.apps.map(\.name) ?? [] }
    func ticked(_ turn: AskModel.Turn) -> Set<String> {
        Set((listing(turn)?.apps ?? []).filter { listing(turn)!.batch.isTicked($0) }.map(\.name))
    }
    /// Answers the question as the sheet does, and waits for what it starts.
    func yes(_ turn: AskModel.Turn) async {
        let question = apps.question
        apps.question = nil
        question?.run()
        let before = listing(turn)!.removed.count
        for _ in 0..<2000 where listing(turn)!.removed.count == before { try? await Task.sleep(for: .milliseconds(1)) }
    }
    var moved: Set<String> { Set(remover.history().filter { !$0.undone }.flatMap { $0.moved.map(\.original) }) }
}

@MainActor @Test func aClearRequestOpensItsQuestionWithEveryPathAndMovesNothingBeforeYes() async {
    let chat = Chat()
    let turn = await chat.say("delete Slack and Zoom")
    #expect(chat.names(turn) == ["Slack", "Zoom"] && chat.ticked(turn) == ["Slack", "Zoom"])
    let question = chat.apps.question
    #expect(question?.title == "Move 2 apps and their leftovers to the Trash?" && question?.button == "Move to Trash")
    let paths = [slack.path, Shelf.cache("Slack"), zoom.path, Shelf.cache("Zoom")]
    #expect(Set(question?.rows.map(\.path) ?? []) == Set(paths))
    #expect(chat.moved.isEmpty && chat.remover.history().isEmpty)
    #expect(!chat.app.ask.canClear)

    await chat.yes(turn)
    // What was held back stays.
    #expect(chat.moved == Set(paths))
    #expect(chat.listing(turn)?.removed.count == 2 && chat.apps.canUndo(chat.listing(turn)!))
    // The Uninstall page was not touched by any of it.
    #expect(chat.app.batch.ticked.isEmpty && chat.app.batch.sessions.isEmpty)
}

@MainActor @Test(arguments: ["Slack, Zoom", "can I delete Slack?", "delete chorme", "delete all apps for designers", "/uninstall"])
func anythingLessThanAClearRequestOpensNoQuestion(_ words: String) async {
    let chat = Chat()
    await chat.app.uninstall.load()
    let turn = await chat.say(words)
    #expect(chat.apps.question == nil && chat.moved.isEmpty, "\(words): \(turn.text ?? "")")
    #expect(turn.text?.isEmpty == false && chat.ticked(turn).isEmpty)
}

@MainActor @Test func aTypoAsksAndTicksNothing() async {
    let chat = Chat()
    let turn = await chat.say("uninstall figam")
    #expect(turn.text?.contains("Did you mean Figma?") == true)
    #expect(chat.names(turn) == ["Figma"] && chat.ticked(turn).isEmpty && chat.apps.question == nil)
}

@MainActor @Test func anAppThatIsNotHereSaysSo() async {
    let chat = Chat()
    let turn = await chat.say("uninstall spotify")
    #expect(turn.text?.contains("spotify") == true && chat.listing(turn) == nil && chat.apps.question == nil)
}

@MainActor @Test func typingNeverQuitsAnOpenAppAndOneThatWillNotQuitStays() async {
    let chat = Chat(stays: [slack.path: "it is open"], open: [slack.path])
    let turn = await chat.say("delete Slack")
    let listing = chat.listing(turn)!
    var asked: [String] = []
    listing.batch.quit = { asked.append($0.name) }
    #expect(chat.apps.question == nil && chat.ticked(turn) == ["Slack"])
    #expect(listing.batch.quitFirst(listing.apps) && asked.isEmpty)

    await chat.apps.press(listing)
    #expect(asked == ["Slack"] && chat.apps.question == nil && chat.moved.isEmpty)
    #expect(listing.note?.contains("Slack is still open") == true && !listing.asking)
}

@MainActor @Test func aPressQuitsTheOpenAppFirstThenAsks() async {
    let chat = Chat(open: [slack.path])
    let turn = await chat.say("delete Slack")
    let listing = chat.listing(turn)!, open = chat.open
    #expect(chat.apps.question == nil)
    listing.batch.quit = { open.paths.remove($0.path) }
    await chat.apps.press(listing)
    #expect(chat.apps.question != nil && chat.moved.isEmpty && !listing.batch.quitFirst(listing.apps))
}

@MainActor @Test func aCancelledRequestLeavesNothingForTheNext() async {
    let chat = Chat()
    let first = await chat.say("delete Slack")
    chat.apps.question = nil
    chat.apps.includeData(chat.listing(first)!)
    chat.apps.question?.run()
    chat.apps.question = nil
    let second = await chat.say("delete Zoom")
    #expect(Set(chat.apps.question?.rows.map(\.path) ?? []) == [zoom.path, Shelf.cache("Zoom")])
    await chat.yes(second)
    #expect(chat.moved == [zoom.path, Shelf.cache("Zoom")])
    // The same app asked for again starts afresh: the data included before is held back again.
    _ = await chat.say("delete Slack")
    #expect(Set(chat.apps.question?.rows.map(\.path) ?? []) == [slack.path, Shelf.cache("Slack")])
}

@MainActor @Test func undoPutsBackOnlyWhatItsOwnAnswerMoved() async {
    let chat = Chat()
    let first = await chat.say("delete Slack")
    await chat.yes(first)
    let second = await chat.say("delete Zoom")
    await chat.yes(second)
    #expect(chat.moved.contains(slack.path) && chat.moved.contains(zoom.path))
    await chat.apps.undo(chat.listing(first)!)
    #expect(chat.moved == [zoom.path, Shelf.cache("Zoom")])
    #expect(chat.listing(first)!.removed.isEmpty && chat.listing(second)!.removed == [zoom.id])
}

@MainActor @Test func undoFromHistoryIsSeenByTheAnswer() async throws {
    let chat = Chat()
    let turn = await chat.say("delete Slack")
    await chat.yes(turn)
    _ = try await chat.remover.undo(try #require(chat.remover.history().first).id)
    await chat.apps.refresh()
    #expect(chat.listing(turn)!.removed.isEmpty && !chat.listing(turn)!.isGone(slack))
}

@MainActor @Test func aKindListsItsAppsWithNothingTicked() async {
    let chat = Chat()
    let design = await chat.say("delete all apps for designers like Figma or something")
    #expect(chat.names(design) == ["Figma"] && chat.ticked(design).isEmpty)
    let cleaning = await chat.say("hey, delete apps that do Mac cleaning")
    #expect(chat.names(cleaning) == ["CleanMyMac"] && chat.ticked(cleaning).isEmpty)
    #expect(chat.apps.question == nil && chat.moved.isEmpty)
    // Ticked by hand, then the same question.
    let listing = chat.listing(cleaning)!
    listing.tickAll()
    #expect(listing.allTicked)
    await chat.apps.press(listing)
    #expect(chat.apps.question?.title == "Move CleanMyMac and its leftovers to the Trash?")
}

@MainActor @Test func barelyUsedAppsAreListedOldestFirstWithNothingTicked() async {
    let chat = Chat(open: [zoom.path], days: ["Slack": 1, "Zoom": 300, "Figma": 120, "Google Chrome": 400])
    let turn = await chat.say("what apps do I barely use?")
    // Zoom is open now, CleanMyMac has no date: neither is called unused.
    #expect(chat.names(turn) == ["Google Chrome", "Figma"] && chat.ticked(turn).isEmpty && chat.apps.question == nil)
    #expect(turn.text?.contains("1 app has no last-used date") == true, "\(turn.text ?? "")")
}

@MainActor @Test func mostUsedAppsComeFromWhatMacOSCounted() async {
    let chat = Chat(days: ["Slack": 1, "Zoom": 200], times: ["Slack": 734, "Zoom": 900])
    let turn = await chat.say("what apps do I use the most and what apps I barely use?")
    #expect(turn.text?.hasPrefix("You open Slack the most.") == true)
    #expect(turn.text?.contains("Slack: opened 734 times") == true)
    // Opened more, but not for months: that is barely used.
    #expect(turn.text?.contains("Zoom: opened") == false && chat.names(turn) == ["Zoom"])
    let none = await Chat().say("what apps do I use the most?")
    #expect(none.text?.contains("no record") == true)
}

@MainActor @Test func anAppOfAnotherAccountCannotBeTickedAndSaysWhy() async {
    let chat = Chat(stays: [slack.path: Refusal.notYours])
    let turn = await chat.say("delete Slack")
    let listing = chat.listing(turn)!
    #expect(!listing.canTick(slack) && chat.ticked(turn).isEmpty && chat.apps.question == nil)
    #expect(turn.text?.contains("can\u{2019}t be uninstalled") == true)
}

@MainActor @Test func theCommandTakesBareNames() async {
    let chat = Chat()
    let turn = await chat.say("/uninstall slack zoom")
    #expect(chat.names(turn) == ["Slack", "Zoom"] && chat.apps.question != nil && chat.moved.isEmpty)
}

@MainActor @Test func aQuestionAboutSomethingElseStillGetsItsOwnAnswer() async {
    let chat = Chat()
    let turn = await chat.say("What can I delete safely?")
    #expect(chat.listing(turn) == nil && chat.apps.question == nil)
    let battery = await chat.say("What's killing my battery?")
    #expect(chat.listing(battery) == nil)
}

@MainActor @Test func stopWhileTheAnswerIsWrittenOpensNoQuestion() async {
    let chat = Chat()
    chat.app.ask.reduceMotion = { false }
    chat.app.ask.pace = .milliseconds(30)
    let asking = Task { await chat.say("delete Slack") }
    for _ in 0..<2000 where chat.app.ask.turns.last?.isWriting != true { try? await Task.sleep(for: .milliseconds(1)) }
    #expect(chat.app.ask.turns.last?.isWriting == true)
    chat.app.ask.stop()
    _ = await asking.value
    #expect(chat.apps.question == nil && chat.moved.isEmpty)
}

@MainActor @Test func aQuestionNeverOpensBehindAnotherPage() async {
    let chat = Chat()
    chat.app.place = .tab(.clean)
    let turn = await chat.say("delete Slack")
    #expect(chat.apps.question == nil && !chat.apps.isHeld && chat.ticked(turn) == ["Slack"])
    chat.app.place = .ask
    await chat.apps.press(chat.listing(turn)!)
    #expect(chat.apps.question != nil)
}

@MainActor @Test func onlyOneQuestionIsOpenAtATime() async {
    let chat = Chat()
    let first = await chat.say("delete Slack")
    let title = chat.apps.question?.title
    #expect(chat.app.ask.removal.isBusy)
    let second = await chat.say("delete Zoom")
    await chat.apps.press(chat.listing(second)!)
    #expect(chat.apps.question?.title == title && title?.contains("Slack") == true)
    #expect(chat.listing(first) != nil && chat.moved.isEmpty)
}

@MainActor @Test func oneThatWillNotQuitStaysAndTheOthersGo() async {
    let chat = Chat(stays: [slack.path: "it is open"], open: [slack.path])
    let turn = await chat.say("delete Slack and Zoom")
    let listing = chat.listing(turn)!
    listing.batch.quit = { _ in }
    await chat.apps.press(listing)
    #expect(chat.apps.question?.title == "Move Zoom and its leftovers to the Trash?")
    await chat.yes(turn)
    #expect(chat.moved == [zoom.path, Shelf.cache("Zoom")] && listing.removed == [zoom.id])
}

@MainActor @Test func anAppThatStaysIsNamedWithItsReason() async {
    let chat = Chat(stays: [slack.path: "you hid it"])
    let turn = await chat.say("delete Slack")
    #expect(turn.text?.contains("can\u{2019}t be uninstalled") == true && chat.ticked(turn).isEmpty && chat.apps.question == nil)
    #expect(chat.listing(turn)?.refusal(slack)?.reason == "you hid it")
}

@MainActor @Test func whatTheQuestionDidNotListStays() async {
    let chat = Chat()
    let turn = await chat.say("delete Slack and Zoom")
    let listing = chat.listing(turn)!
    // More goes with Slack than the sheet showed: Slack stays, Zoom goes.
    let session = listing.batch.sessions[slack.id]!
    session.tickConfirmed(session.plan!.leftovers.first { !$0.preselected }!)
    for _ in 0..<2000 where !listing.batch.ready { try? await Task.sleep(for: .milliseconds(1)) }
    await chat.yes(turn)
    #expect(chat.moved == [zoom.path, Shelf.cache("Zoom")] && listing.removed == [zoom.id])
    #expect(chat.apps.failure?.contains("Slack stays") == true)
}

@MainActor @Test func theirDataGoesOnlyOnceIncluded() async {
    let chat = Chat()
    let turn = await chat.say("delete Slack")
    let listing = chat.listing(turn)!
    chat.apps.question = nil
    chat.apps.includeData(listing)
    #expect(chat.apps.question?.rows.map(\.path) == [Shelf.data("Slack")])
    chat.apps.question?.run()
    chat.apps.question = nil
    await chat.apps.press(listing)
    #expect(Set(chat.apps.question?.rows.map(\.path) ?? []) == [slack.path, Shelf.cache("Slack"), Shelf.data("Slack")])
    await chat.yes(turn)
    #expect(chat.moved == [slack.path, Shelf.cache("Slack"), Shelf.data("Slack")])
}

@MainActor @Test func oneUndoBringsBackEveryAppOfItsAnswer() async {
    let chat = Chat()
    let turn = await chat.say("delete Slack and Zoom")
    await chat.yes(turn)
    await chat.apps.undo(chat.listing(turn)!)
    #expect(chat.moved.isEmpty && chat.listing(turn)!.removed.isEmpty)
}

@MainActor @Test func anEmptiedTrashOffersNoUndo() async {
    let chat = Chat(stillInTrash: false)
    let turn = await chat.say("delete Slack")
    await chat.yes(turn)
    await chat.apps.refresh()
    #expect(!chat.apps.canUndo(chat.listing(turn)!) && chat.listing(turn)!.undoable.isEmpty)
}

@MainActor @Test func theUninstallPageKeepsItsOwnTicks() async {
    let chat = Chat()
    await chat.app.uninstall.load()
    chat.app.batch.toggle(figma)
    let turn = await chat.say("delete Slack")
    await chat.yes(turn)
    #expect(chat.app.batch.ticked == [figma.id] && !chat.moved.contains(figma.path))
}

@MainActor @Test func aHiddenAppStaysAndIsNotQuitForNothing() async {
    let chat = Chat(open: [slack.path], hidden: [slack.path])
    let turn = await chat.say("delete Slack")
    let listing = chat.listing(turn)!
    var asked = 0
    listing.batch.quit = { _ in asked += 1 }
    #expect(turn.text?.contains("can\u{2019}t be uninstalled") == true && !listing.canTick(slack))
    listing.toggle(slack)
    await chat.apps.press(listing)
    #expect(asked == 0 && chat.ticked(turn).isEmpty && chat.apps.question == nil && listing.refusal(slack) != nil)
}
