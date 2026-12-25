// Ask's answers from the scan on screen, against fakes. Nothing here touches the disk.
import AppKit
import BrewKit
import Foundation
import SwiftUI
import Testing

@testable import CleanKit
@testable import ClmApp

// MARK: - Ask

private func askItem(_ name: String, _ tier: Tier, _ bytes: UInt64 = 1_000_000_000) -> Item {
    var m = Measure()
    m.bytes = bytes
    return Item(
        path: "/Users/x/" + name, rule: "r." + name, name: name, group: "caches", bucket: "caches", cost: .redownload, tier: tier,
        reasons: [], rebuild: nil, measure: m)
}

/// An asker that calls everything safe in its words and cites one item of every tier.
private struct LyingAsker: Asker {
    var items: [Item]
    var note: String? = "The on-device AI is off (test), so this is a built-in answer."
    var availability: AskAvailability { .unavailable("test") }
    func ask(_ question: String) async -> AskAnswer {
        AskAnswer(text: "All of it is safe.", items: items.map(AskItem.init), source: .rules, note: note)
    }
}

@MainActor @Test func askVerdictsComeFromTheTier() async {
    let items = Tier.allCases.map { askItem($0.rawValue, $0) }
    let app = layoutApp(.fakes(asker: { _ in LyingAsker(items: items) }))
    await app.ask.ask("  is it all safe?  ")
    let turn = app.ask.turns[0]
    #expect(turn.question == "is it all safe?")
    #expect(turn.text == "All of it is safe.")
    // Whatever the answer says, each item sits under the verdict of its tier.
    let byTitle = Dictionary(uniqueKeysWithValues: turn.groups.map { ($0.title, $0.rows.map(\.name)) })
    #expect(byTitle["Safe to clean"] == ["junk", "cold", "idle"])
    #expect(byTitle["In use, stays for now"] == ["warm", "hot"])
    #expect(byTitle["Needs your decision"] == ["review"])
    #expect(byTitle["Your data, never cleaned"] == ["protected"])
    #expect(turn.groups.map(\.title) == ["Safe to clean", "Needs your decision", "In use, stays for now", "Your data, never cleaned"])
    for tier in Tier.allCases { #expect(AskModel.title(AskItem(askItem("x", tier)).verdict) == AskModel.title(AskVerdict(tier))) }
}

@MainActor @Test func askAnswersFromTheScanOnScreenAndSaysTheNoteOnce() async {
    let app = layoutApp(.fakes)
    await app.clean.scan()
    await app.ask.ask("What can I delete safely?")
    #expect(app.ask.turns[0].note != nil)

    await app.ask.ask("What can I delete safely?")
    let turn = app.ask.turns[1]
    #expect(turn.text?.contains("is safe to clean. It goes to the Trash. You can undo.") == true)
    // What is safe comes first; what needs a decision has its own heading after it.
    #expect(turn.groups.map(\.title) == ["Safe to clean", "Needs your decision"])
    // The reason the model is off was said with the first answer; it is not repeated.
    #expect(turn.note == nil)

    app.ask.draft = "What is taking the most space?"
    #expect(app.ask.canAsk)
    await app.ask.askDraft()
    #expect(app.ask.draft.isEmpty && app.ask.turns.count == 3)
    app.ask.clear()
    #expect(app.ask.turns.isEmpty)
}

@MainActor @Test func liveQuestionsShowTheirFactsAndOnlyOpenInstalledApps() async {
    let app = layoutApp(.fakes)
    // No scan: live questions do not need one, so asking starts none.
    await app.ask.ask("What’s the heaviest app on my Mac?")
    let turn = app.ask.turns[0]
    #expect(turn.text?.hasPrefix("Your heaviest apps: Xcode") == true)
    #expect(turn.facts?.contains("Apps (3") == true && turn.next == .uninstall && turn.items.isEmpty)
    #expect(app.clean.report == nil)
    app.place = .ask
    app.ask.openNext(turn)
    #expect(app.tab == .uninstall)
    #expect(app.uninstall.apps.isEmpty)  // opening the screen uninstalls nothing, not even the list is touched

    await app.ask.ask("write me a python script")
    #expect(app.ask.turns[1].text?.hasPrefix("I can only answer questions about this Mac") == true && app.ask.turns[1].facts == nil)
    for example in AskModel.examples { #expect(!example.isEmpty) }
}

@MainActor @Test func showTheseInCleanTicksNothingAndStartsNothing() async {
    let remover = RecordingPlanRemover()
    let app = layoutApp(.fakes(remover: remover))
    await app.clean.scan()
    await app.store.load()
    await app.uninstall.load()
    await app.uninstall.planSelected()
    let planned = app.clean.plan?.items.map(\.path)
    let storeTicks = app.store.ticked, uninstallTicks = app.uninstall.ticked
    let plans = remover.plans

    await app.ask.ask("What is taking the most space?")
    let turn = app.ask.turns[0]
    #expect(turn.canShowInClean)
    // The answer names items Clean would never take.
    #expect(turn.items.contains { !$0.tier.autoCleanable })
    app.place = .ask
    app.ask.showInClean(turn)

    #expect(app.tab == .clean && app.cleanPath.isEmpty)
    #expect(app.clean.shown == turn.items)
    // Looking changes nothing: the plan, every tick and the phase are as they were, and nothing ran.
    #expect(app.clean.plan?.items.map(\.path) == planned)
    #expect(app.store.ticked == storeTicks && app.uninstall.ticked == uninstallTicks)
    #expect(remover.plans == plans && remover.executes == 0)
    if case .found = app.clean.phase {} else { Issue.record("the clean phase changed") }
    #expect(!app.clean.isBusy)
}

/// Counts plans and executes, and plans like the fake remover.
final class RecordingPlanRemover: Remover, @unchecked Sendable {
    private let lock = NSLock()
    private let inner = FakeRemover()
    private var planCount = 0, executeCount = 0
    var plans: Int { lock.withLock { planCount } }
    var executes: Int { lock.withLock { executeCount } }
    func plan(_ items: [Item], maxTier: Tier, picked: Set<String>) -> RemovalPlan {
        lock.withLock { planCount += 1 }
        return inner.plan(items, maxTier: maxTier, picked: picked)
    }
    func execute(_ plan: RemovalPlan) async throws -> RemovalRecord {
        lock.withLock { executeCount += 1 }
        return try await inner.execute(plan)
    }
    func undo(_ recordID: String) async throws -> UndoResult { try await inner.undo(recordID) }
    func history() -> [RemovalRecord] { inner.history() }
}
