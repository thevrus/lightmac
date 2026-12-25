// Updates > Remove Old Versions, on a scripted brew. Nothing here runs brew.
import BrewKit
import Foundation
import Testing

@testable import ClmApp

/// Answers the preview and records every command. Runs nothing.
private final class CleanupBrew: BrewServicesBrew, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [[String]] = []
    var preview =
        "Would remove: /opt/homebrew/Cellar/git/2.40.0 (1,500 files, 50MB)\n==> This operation would free approximately 1.5GB of disk space.\n"
    var calls: [[String]] { lock.withLock { log } }
    func capture(_ arguments: [String]) async throws -> (status: Int32, output: Data) {
        lock.withLock { log.append(arguments) }
        return (0, Data(preview.utf8))
    }
    func run(_ arguments: [String], onLine: @Sendable (String) -> Void) async throws -> Int32 {
        lock.withLock { log.append(arguments) }
        preview = ""
        return 0
    }
}

/// Holds `brew cleanup` until released, so the test can look at the working state.
private final class HeldBrew: BrewServicesBrew, @unchecked Sendable {
    private let lock = NSLock()
    private var released = false
    func release() { lock.withLock { released = true } }
    func capture(_ arguments: [String]) async throws -> (status: Int32, output: Data) { (0, Data()) }
    func run(_ arguments: [String], onLine: @Sendable (String) -> Void) async throws -> Int32 {
        while !lock.withLock({ released }) { try await Task.sleep(nanoseconds: 5_000_000) }
        return 0
    }
}

@MainActor @Test func oldVersionsShowThePreviewAskThenRunOnlyBrewCleanup() async {
    let brew = CleanupBrew()
    var services = Services.fakes
    services.brewCleanup = HomebrewCleanup(brew: brew)
    let app = AppModel(services: services)
    let model = app.brewCleanup
    await model.load()
    #expect(model.bytes == 1_500_000_000)
    #expect(model.shows)
    #expect(brew.calls == [["cleanup", "-n", "--prune=30"]], "the preview only lists")
    model.ask()
    #expect(model.question?.message.contains("can’t be undone") == true)
    #expect(brew.calls.count == 1, "asking runs nothing")
    await model.run()
    #expect(brew.calls.filter { !$0.contains("-n") } == [["cleanup", "--prune=30"]])
    #expect(model.result?.hasPrefix("Homebrew freed") == true)
}

@MainActor @Test func oldVersionsWaitWhileHomebrewIsBusy() async {
    let brew = CleanupBrew()
    let model = BrewCleanupModel(cleanup: HomebrewCleanup(brew: brew))
    model.isBrewBusy = { true }
    await model.load()
    await model.run()
    #expect(brew.calls.isEmpty)
    #expect(model.result == "Homebrew is busy. Try again when it finishes.")
}

@MainActor @Test func noHomebrewNoOldVersionsRow() async {
    let app = AppModel(services: .fakes)
    await app.brewCleanup.load()
    #expect(!app.brewCleanup.shows)
}

@MainActor @Test func installsAndUpdatesWaitWhileOldVersionsAreRemoved() async {
    let app = AppModel(services: .fakes)
    #expect(!app.brewIsRunning)
    #expect(app.store.isUpdating() == false)
    #expect(app.updates.isInstalling() == false)
}

@MainActor @Test func installsAndUpdatesGatesTurnTrueWhileCleanupWorks() async {
    let brew = HeldBrew()
    var services = Services.fakes
    services.brewCleanup = HomebrewCleanup(brew: brew)
    let app = AppModel(services: services)
    let task = Task { await app.brewCleanup.run() }
    while !app.brewCleanup.working { await Task.yield() }
    #expect(app.brewIsRunning)
    #expect(app.store.isUpdating())
    #expect(app.updates.isInstalling())
    #expect(app.store.isCleaning() && app.updates.isCleaning())
    brew.release()
    await task.value
    #expect(!app.store.isUpdating())
    #expect(!app.updates.isInstalling())
}

@MainActor @Test func theBusyAnswerGoesAwayWhenHomebrewIsFree() async {
    let brew = CleanupBrew()
    let model = BrewCleanupModel(cleanup: HomebrewCleanup(brew: brew))
    var busy = true
    model.isBrewBusy = { busy }
    await model.run()
    #expect(model.line == "Homebrew is busy. Try again when it finishes.")
    busy = false
    #expect(model.line.hasPrefix("Old versions"), "the row shows the size again")
    await model.load()
    #expect(model.result == nil)
}
