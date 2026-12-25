// The app's one door to the Trash: execute and undo behind the one gate, the words after Undo, the one
// journal callback and the one list of who is at work. Fakes only: nothing here touches a disk.
import Foundation
import Testing

@testable import CleanKit
@testable import ClmApp

/// Counts the undos it is asked for. Moves nothing.
private final class CountingRemover: Remover, @unchecked Sendable {
    let lock = NSLock()
    var undone: [String] = []
    func plan(_ items: [Item], maxTier: Tier, picked: Set<String>) -> RemovalPlan { RemovalPlan(items: items, refused: []) }
    func execute(_ plan: RemovalPlan) async throws -> RemovalRecord {
        RemovalRecord(id: "r", date: Date(), moved: [], refused: [])
    }
    func undo(_ recordID: String) async throws -> UndoResult {
        lock.withLock { undone.append(recordID) }
        return UndoResult(restored: ["/h/a"], failed: [])
    }
    func history() -> [RemovalRecord] { [] }
    var count: Int { lock.withLock { undone.count } }
}

@MainActor @Test func undoWaitsBehindTheGateForAnotherScreensMove() async throws {
    let removals = Removals(), remover = CountingRemover()
    var undo: Task<UndoResult, Error>?
    await removals.exclusive {
        undo = Task { try await removals.undo("r1", with: remover) }
        for _ in 0..<20 { await Task.yield() }
        #expect(remover.count == 0, "an undo never runs between another screen's plan and its move")
    }
    let result = try await #require(undo).value
    #expect(remover.undone == ["r1"] && result.restored == ["/h/a"])
}

@MainActor @Test func idleReturnsOnceNothingRunsBehindTheGate() async {
    let removals = Removals()
    await removals.idle()
    let (held, release) = AsyncStream<Void>.makeStream()
    let work = Task { await removals.exclusive { for await _ in held {} } }
    for _ in 0..<20 { await Task.yield() }
    var done = false
    let waiter = Task {
        await removals.idle()
        done = true
    }
    for _ in 0..<20 { await Task.yield() }
    #expect(!done)
    release.finish()
    await work.value
    await waiter.value
    #expect(done)
}

/// A screen registered busy while it looks or scans, before any removal of its runs, still holds `idle`:
/// Clean must not start a second scan over it.
@MainActor @Test func idleWaitsForARegisteredBusyScreen() async {
    let removals = Removals()
    var asking = true
    removals.register("ask") { asking }
    var done = false
    let waiter = Task {
        await removals.idle("ask")
        done = true
    }
    for _ in 0..<20 { await Task.yield() }
    #expect(!done)
    asking = false
    await removals.exclusive(name: "ask") {}
    await waiter.value
    #expect(done)
}

@MainActor @Test func theBusyListIsOneSetForEveryReader() {
    let removals = Removals()
    var cleaning = false, asking = false
    removals.register("clean") { cleaning }
    removals.register("ask") { asking }
    #expect(!removals.isBusy())
    asking = true
    #expect(removals.isBusy() && !removals.isBusy(except: "ask"))
    cleaning = true
    #expect(removals.isBusy(except: "ask"))
}

@Test func theWordsAfterUndoAreTheSameOnEveryScreen() {
    let back = UndoResult(restored: ["/h/a", "/h/b"], failed: [])
    let part = UndoResult(restored: ["/h/a"], failed: [Refusal(path: "/h/b", reason: "gone")])
    #expect(Removals.undoneTitle(back) == "Put back" && Removals.undoneTitle(part) == "Partly put back")
    #expect(Removals.undoneLine(back) == "2 items back where they were.")
    #expect(Removals.undoneLine(part) == "Some items could not go back:")
}

/// The wiring: a screen inside a named removal is busy without registering, and the helper and Ask read it.
@MainActor @Test func aNamedRemovalMarksItsScreenBusy() async {
    let app = AppModel(services: .fakes)
    #expect(!app.keep.isBusy() && !app.ask.removal.othersBusy())
    var told = 0
    app.removals.onJournalChanged = { told += 1 }
    await app.removals.exclusive(name: "deep") {
        #expect(app.removals.isBusy() && app.ask.removal.othersBusy())
        #expect(!app.removals.isBusy(except: "deep"))
    }
    #expect(!app.removals.isBusy() && told == 1, "busy ends and Clean is told the journal changed")
    await app.removals.idle("deep")
}

/// The one callback hears a direct journal change and a named removal that fails; an unnamed removal stays silent.
@MainActor @Test func oneCallbackHearsTheJournalChanged() async {
    let removals = Removals()
    var told = 0
    removals.onJournalChanged = { told += 1 }
    await removals.journalChanged()
    #expect(told == 1)
    await removals.exclusive {}
    #expect(told == 1, "an unnamed removal does not tell Clean")
    do {
        try await removals.exclusive(name: "x") { throw NSError(domain: "test", code: 1) }
    } catch {}
    #expect(told == 2, "a named removal that fails still tells Clean once")
}
