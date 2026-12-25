// My Mac > Homebrew services, on a scripted brew. Nothing here runs brew or touches a real service.
import BrewKit
import Foundation
import Testing

@testable import CleanKit
@testable import ClmApp

private let pg = BrewService(name: "postgresql@16", status: "started", running: true, startsAtLogin: true, user: NSUserName(), pid: 812)
private let redis = BrewService(name: "redis", status: "none", running: false, startsAtLogin: false)
private let nginx = BrewService(name: "nginx", status: "started", running: true, startsAtLogin: true, user: "root", asAdmin: true)

@MainActor private func model(_ brew: ScriptedServicesBrew?) -> (AppModel, BrewServicesModel) {
    let control = BrewServicesControl(brew: brew, currentUser: NSUserName(), timeout: .seconds(5))
    let app = AppModel(services: .fakes(brewServices: .from(control)))
    return (app, app.brewServices)
}

@MainActor @Test func theLineCountsRunningServicesAndHidesWithoutHomebrew() async {
    let (_, m) = model(ScriptedServicesBrew(services: [pg, redis, nginx]))
    #expect(m.linkTitle == nil)  // nothing shown before brew answered
    await m.load()
    #expect(m.linkTitle == "Homebrew services: 2 running")  // the one check of the wording
    #expect(m.rows.map(\.name) == ["postgresql@16", "redis", "nginx"])

    let (_, none) = model(nil)
    await none.load()
    #expect(none.linkTitle == nil)
    #expect(none.rows.isEmpty)
}

@MainActor @Test func aFailingBrewGivesOneSentence() async {
    let brew = ScriptedServicesBrew(services: [pg])
    brew.listStatus = 1
    let (_, m) = model(brew)
    await m.load()
    #expect(m.failure != nil && m.linkTitle == m.failure, "the line says the failure")
    #expect(m.rows.isEmpty)
}

@MainActor @Test func buttonsFollowTheStateAndAdminHasNone() async throws {
    let (_, m) = model(ScriptedServicesBrew(services: [pg, redis, nginx]))
    await m.load()
    let by = Dictionary(uniqueKeysWithValues: m.rows.map { ($0.name, $0) })
    #expect(by["postgresql@16"]?.actions == [.stop, .restart])
    #expect(by["redis"]?.actions == [.start])
    #expect(by["nginx"]?.actions == [])
    #expect(by["nginx"]?.adminNote != nil && by["postgresql@16"]?.adminNote == nil)
}

@MainActor @Test func anAdminServiceIsNeverAskedAboutOrRun() async {
    let brew = ScriptedServicesBrew(services: [pg, nginx])
    let (_, m) = model(brew)
    await m.load()
    m.ask(.stop, "nginx")
    #expect(m.confirm == nil)
    #expect(m.message?.contains("nginx") == true, "the refusal names the service")
    // Even a confirm made up by hand is refused before brew.
    await m.run(BrewServiceConfirm(.stop, "nginx"))
    m.ask(.stop, "--all")
    #expect(m.confirm == nil)
    #expect(brew.calls.allSatisfy { $0 == BrewServicesControl.infoArguments })
}

@MainActor @Test func stopAsksFirstThenRunsAndShowsTheNewState() async throws {
    let brew = ScriptedServicesBrew(services: [pg, redis])
    let (_, m) = model(brew)
    await m.load()
    m.ask(.stop, "postgresql@16")
    let confirm = try #require(m.confirm)
    #expect(brew.calls == [BrewServicesControl.infoArguments])  // asking runs nothing
    await m.run(confirm)
    // The list is read again right before the command, and again after it.
    let info = BrewServicesControl.infoArguments
    #expect(brew.calls == [info, info, ["services", "stop", "postgresql@16"], info])
    #expect(m.rows.first { $0.name == "postgresql@16" }?.actions == [.start], "shown stopped")
    #expect(m.message == nil && m.acting == nil && m.confirm == nil)
}

@MainActor @Test func aServiceThatChangedSinceTheListIsRefused() async throws {
    let brew = ScriptedServicesBrew(services: [pg, redis])
    let (_, m) = model(brew)
    await m.load()
    m.ask(.stop, "postgresql@16")
    let stop = try #require(m.confirm)
    m.ask(.start, "redis")
    let start = try #require(m.confirm)
    // Meanwhile postgresql was restarted with sudo, and redis was uninstalled.
    var rootPg = pg
    rootPg.user = "root"
    rootPg.asAdmin = true
    brew.replace([rootPg])
    await m.run(stop)
    #expect(m.message?.contains("postgresql@16") == true, "refused: now run as admin")
    await m.run(start)
    #expect(m.message?.contains("redis") == true, "refused: no longer listed")
    #expect(brew.calls.allSatisfy { $0 == BrewServicesControl.infoArguments })
    #expect(m.rows.map(\.name) == ["postgresql@16"] && m.rows.first?.actions == [])
}

@MainActor @Test func aFailedActionSaysWhyAndStillReloads() async throws {
    let brew = ScriptedServicesBrew(services: [pg, redis])
    brew.actionStatus = 1
    brew.actionLines = ["Error: Failure while executing."]
    let (_, m) = model(brew)
    await m.load()
    m.ask(.start, "redis")
    await m.run(try #require(m.confirm))
    #expect(m.message?.contains("Failure while executing.") == true, "brew's own reason is passed on")
    #expect(brew.calls.last == BrewServicesControl.infoArguments)
}

@MainActor @Test func oneActionAtATimeAndNotWhileAppsInstall() async throws {
    let brew = ScriptedServicesBrew(services: [pg, redis])
    let (_, m) = model(brew)
    await m.load()
    m.isBrewBusy = { true }
    m.ask(.start, "redis")
    #expect(m.confirm == nil)
    #expect(m.message != nil, "says why nothing was asked")
    m.isBrewBusy = { false }
    m.ask(.start, "redis")
    let confirm = try #require(m.confirm)
    // Two presses of the same confirm: brew is asked once.
    async let first: Void = m.run(confirm)
    async let second: Void = m.run(confirm)
    _ = await (first, second)
    #expect(brew.calls.filter { $0[1] == "start" }.count == 1)
}

@MainActor @Test func askUsesTheSameList() async {
    let brew = ScriptedServicesBrew(services: [pg, redis])
    let (app, _) = model(brew)
    await app.ask.ask("is postgres running")
    #expect(app.ask.turns.last?.text?.hasPrefix("postgresql@16: running, starts at login.") == true)
}
