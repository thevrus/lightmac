// Homebrew services: the list, the three actions and their guards. brew never runs here: a scripted brew answers
// with JSON captured from `brew services info --all --json` / `list --json` (Homebrew 7.0) or written by hand.
import CleanKit
import Foundation
import Testing

@testable import BrewKit

private let me = "sam"

/// Hand-written entries for the statuses this Mac does not have, in `info --json`'s shape.
private let handWritten = Data(
    """
    [
      {"name":"postgresql@16","service_name":"homebrew.mxcl.postgresql@16","running":true,"loaded":true,"registered":true,
       "pid":812,"exit_code":0,"user":"sam","status":"started","file":"/Users/sam/Library/LaunchAgents/homebrew.mxcl.postgresql@16.plist"},
      {"name":"redis","running":false,"loaded":true,"registered":true,"pid":null,"exit_code":1,"user":"sam","status":"error",
       "file":"/Users/sam/Library/LaunchAgents/homebrew.mxcl.redis.plist"},
      {"name":"mysql","running":false,"loaded":false,"registered":false,"user":null,"status":"stopped","file":"/opt/homebrew/opt/mysql/homebrew.mxcl.mysql.plist"},
      {"name":"backup","running":false,"loaded":true,"registered":true,"user":"sam","status":"scheduled","file":"/Users/sam/Library/LaunchAgents/homebrew.backup.plist"},
      {"name":"nginx","running":true,"loaded":true,"registered":true,"pid":90,"user":"root","status":"started","file":"/Library/LaunchDaemons/homebrew.mxcl.nginx.plist"},
      {"name":"dnsmasq","status":"unknown","user":null},
      {"name":"weird","status":"some-new-word","extra":{"nested":[1,2]},"pid":"77"},
      {"status":"started"},
      42
    ]
    """.utf8)

@Test func theCapturedListsParse() throws {
    let info = try BrewServiceParser.parse(try fixture("services-info.json"), currentUser: me)
    let list = try BrewServiceParser.parse(try fixture("services-list.json"), currentUser: me)
    #expect(info.map(\.name) == ["atuin", "cloudflared", "ollama"])
    #expect(list.map(\.name) == info.map(\.name))
    for s in info + list {
        #expect(s.status == "none" && !s.running && !s.startsAtLogin && !s.asAdmin && s.user == nil)
        // The JSON names no user, so the words say nothing about one.
        #expect(s.detail == "Not running · does not start by itself")
    }
    #expect(info.first?.file == "/opt/homebrew/opt/atuin/sh.brew.atuin.plist")
}

@Test func eachStatusParsesAndReadsInWords() throws {
    let s = try BrewServiceParser.parse(handWritten, currentUser: me)
    let by = Dictionary(uniqueKeysWithValues: s.map { ($0.name, $0) })
    // An entry without a name and one that is not an object are skipped; the rest are kept.
    #expect(s.count == 7)
    #expect(by["postgresql@16"]?.detail == "Running · starts at login · runs as you")
    #expect(by["postgresql@16"]?.pid == 812)
    #expect(by["redis"]?.stateWords == "Stopped with an error (exit code 1)")
    #expect(by["redis"]?.startsAtLogin == true && by["redis"]?.running == false)
    #expect(by["mysql"]?.stateWords == "Not running")
    #expect(by["backup"]?.stateWords == "Runs on a schedule, not running now")
    #expect(by["dnsmasq"]?.stateWords == "State unknown")
    // An unknown status is kept as Homebrew wrote it, and a pid written as text still reads.
    #expect(by["weird"]?.status == "some-new-word" && by["weird"]?.stateWords == "Not running" && by["weird"]?.pid == 77)
}

@Test func listShapeWithoutRunningFieldsReadsTheStatus() throws {
    let data = Data(
        #"[{"name":"redis","status":"started","user":"sam","file":"/Users/sam/Library/LaunchAgents/homebrew.mxcl.redis.plist","exit_code":0},{"name":"pg","status":"none","user":null}]"#
            .utf8)
    let s = try BrewServiceParser.parse(data, currentUser: me)
    #expect(s[0].running && s[0].startsAtLogin && !s[0].asAdmin)
    #expect(!s[1].running && !s[1].startsAtLogin)
}

@Test func rootAndOtherUsersAndDaemonsAreAdmin() throws {
    let s = try BrewServiceParser.parse(handWritten, currentUser: me)
    let nginx = try #require(s.first { $0.name == "nginx" })
    #expect(nginx.asAdmin)
    #expect(nginx.detail == "Running · starts with the Mac · runs as root")
    let other = try BrewServiceParser.parse(Data(#"[{"name":"a","status":"started","user":"someone"}]"#.utf8), currentUser: me)
    #expect(other[0].asAdmin)
    let daemon = try BrewServiceParser.parse(
        Data(#"[{"name":"b","status":"none","user":null,"loaded_file":"/Library/LaunchDaemons/homebrew.mxcl.b.plist"}]"#.utf8),
        currentUser: me)
    #expect(daemon[0].asAdmin)
    #expect(daemon[0].detail == "Not running · does not start by itself")
    #expect(s.filter { !$0.asAdmin }.count == 6)
    // No user and a plist outside /Library/LaunchDaemons: the user's own, so it keeps its buttons.
    #expect(s.first { $0.name == "mysql" }?.asAdmin == false)
}

@Test func theLineCountsWhatRuns() throws {
    let s = try BrewServiceParser.parse(handWritten, currentUser: me)
    #expect(BrewServicesState.loaded(s).line == "Homebrew services: 2 running")
    #expect(
        BrewServicesState.loaded(try BrewServiceParser.parse(try fixture("services-info.json"), currentUser: me)).line
            == "Homebrew services: none running")
    #expect(BrewServicesState.loaded([]).line == "Homebrew services: none")
    #expect(BrewServicesState.noHomebrew.line == nil)
    #expect(BrewServicesState.failed("Homebrew could not list its services.").line == "Homebrew could not list its services.")
}

@Test func notAListIsAnError() {
    #expect(throws: BrewServiceParser.NotAList.self) { try BrewServiceParser.parse(Data("{}".utf8), currentUser: me) }
    #expect(throws: BrewServiceParser.NotAList.self) { try BrewServiceParser.parse(Data("Error: no".utf8), currentUser: me) }
    // Lines brew prints before the JSON are dropped.
    #expect((try? BrewServiceParser.parse(Data("==> note\n[]".utf8), currentUser: me)) == [])
}

// MARK: - Reading through brew

private func control(_ brew: ScriptedServicesBrew?, timeout: Duration = .seconds(5)) -> BrewServicesControl {
    BrewServicesControl(brew: brew, currentUser: me, timeout: timeout)
}

@Test func listAsksInfoOnce() async throws {
    let brew = ScriptedServicesBrew(services: try BrewServiceParser.parse(handWritten, currentUser: me))
    let state = await control(brew).list()
    #expect(state.services.count == 7)
    #expect(brew.calls == [["services", "info", "--all", "--json"]])
}

@Test func noHomebrewRunsNothing() async {
    #expect(await control(nil).list() == .noHomebrew)
    #expect(await control(nil).perform(.stop, "redis", in: []) != .done)
}

@Test func failingCommandsGiveOneSentence() async throws {
    let failing = ScriptedServicesBrew(services: [])
    failing.listStatus = 1
    #expect(await control(failing).list() == .failed("Homebrew could not list its services."))
    // info first, then list, as older Homebrew versions have no `info --all`.
    #expect(failing.calls == [["services", "info", "--all", "--json"], ["services", "list", "--json"]])

    let garbled = ScriptedServicesBrew(services: [])
    garbled.listOutput = Data("Error: something\n at /opt/homebrew/Library/Homebrew/x.rb:12".utf8)
    #expect(await control(garbled).list() == .failed("Homebrew's list of services could not be read."))

    let broken = ScriptedServicesBrew(services: [])
    broken.spawnFails = true
    #expect(await control(broken).list() == .failed("LightMac could not run Homebrew to read its services."))

    let slow = ScriptedServicesBrew(services: [])
    slow.hang = true
    #expect(
        await control(slow, timeout: .milliseconds(100)).list()
            == .failed("Homebrew did not answer in time, so its services are not shown."))
}

// MARK: - Actions

@Test func eachActionRunsExactlyItsCommand() async throws {
    let services = try BrewServiceParser.parse(handWritten, currentUser: me)
    for action in BrewServiceAction.allCases {
        let brew = ScriptedServicesBrew(services: services)
        #expect(await control(brew).perform(action, "postgresql@16", in: services) == .done)
        #expect(brew.calls == [["services", action.rawValue, "postgresql@16"]])
    }
    #expect(BrewServiceAction.allCases.map(\.rawValue) == ["start", "stop", "restart"])
}

@Test func anActionChangesWhatTheNextListSays() async throws {
    let services = try BrewServiceParser.parse(handWritten, currentUser: me)
    let brew = ScriptedServicesBrew(services: services)
    let c = control(brew)
    #expect(await c.perform(.stop, "postgresql@16", in: services) == .done)
    let after = await c.list().services.first { $0.name == "postgresql@16" }
    #expect(after?.running == false && after?.startsAtLogin == false)
}

@Test func refusedNamesIssueNoCommand() async throws {
    let services = try BrewServiceParser.parse(handWritten, currentUser: me)
    let brew = ScriptedServicesBrew(services: services)
    let c = control(brew)
    for name in ["--all", "-v", "postgres", "postgresql@16 --all", "", "nginx", "../redis"] {
        for action in BrewServiceAction.allCases {
            if case .done = await c.perform(action, name, in: services) { Issue.record("\(action) \(name) ran") }
        }
    }
    #expect(brew.calls.isEmpty)
    #expect(await c.perform(.stop, "nginx", in: services) == .refused("nginx: Started as admin; LightMac will not change it."))
    #expect(await c.perform(.stop, "-v", in: services) == .refused("That is not a Homebrew service."))
    #expect(await c.perform(.stop, "postgres", in: services) == .refused("postgres is not in Homebrew's list of services."))
}

@Test func noCommandEverAsksForAdminOrRemovesAnything() async throws {
    let services = try BrewServiceParser.parse(handWritten, currentUser: me)
    let brew = ScriptedServicesBrew(services: services)
    let c = control(brew)
    _ = await c.list()
    for s in services { for a in BrewServiceAction.allCases { _ = await c.perform(a, s.name, in: services) } }
    let words = Set(brew.calls.flatMap { $0 })
    #expect(!brew.calls.isEmpty)
    for banned in ["sudo", "cleanup", "uninstall", "run", "kill", "--sudo-service-user", "rm", "remove"] {
        #expect(!words.contains(banned))
    }
    #expect(brew.calls.allSatisfy { $0.first == "services" })
}

@Test func failedActionsReadInOneSentence() async throws {
    let services = try BrewServiceParser.parse(handWritten, currentUser: me)
    let brew = ScriptedServicesBrew(services: services)
    brew.actionStatus = 1
    brew.actionLines = ["==> Stopping `redis`...", "Error: Failure while executing; `/bin/launchctl bootout gui/501` exited with 5."]
    #expect(
        await control(brew).perform(.stop, "redis", in: services)
            == .failed("Homebrew could not stop redis: Failure while executing; `/bin/launchctl bootout gui/501` exited with 5."))
    brew.actionLines = ["sudo: a password is required"]
    #expect(
        await control(brew).perform(.start, "redis", in: services)
            == .failed("Homebrew asked for an admin password to start redis, and LightMac never gives one."))
    brew.actionLines = []
    brew.actionStatus = 3
    #expect(
        await control(brew).perform(.restart, "redis", in: services)
            == .failed("Homebrew could not restart redis (it stopped with status 3)."))
    // brew said Error but exited 0: still a failure.
    brew.actionStatus = 0
    brew.actionLines = ["Error: Service `redis` is not started."]
    #expect(
        await control(brew).perform(.stop, "redis", in: services)
            == .failed("Homebrew could not stop redis: Service `redis` is not started."))
}

@Test func theLiveBrewNeverGetsAPasswordHelper() {
    let env = BrewServicesControl.environment(
        homebrew: Homebrew(brew: URL(fileURLWithPath: "/opt/homebrew/bin/brew")),
        base: ["HOME": "/Users/sam", "SUDO_ASKPASS": "/tmp/x", "HOMEBREW_FORCE_API_AUTO_UPDATE": "1"])
    #expect(env["SUDO_ASKPASS"] == nil)
    #expect(env["HOMEBREW_FORCE_API_AUTO_UPDATE"] == nil)
    #expect(env["HOMEBREW_NO_AUTO_UPDATE"] == "1")
}

// MARK: - Words

@Test func confirmTextSaysWhatStopsWorking() {
    let pg = BrewServiceConfirm(.stop, "postgresql@16")
    #expect(pg.title == "Stop postgresql@16?")
    #expect(pg.message == "It stops now and no longer starts at login. Apps using PostgreSQL will lose their connection.")
    #expect(pg.button == "Stop")
    let unknown = BrewServiceConfirm(.stop, "foo-daemon")
    #expect(
        unknown.message
            == "It stops now and no longer starts at login. Anything that uses foo-daemon will stop working until it runs again.")
    let restart = BrewServiceConfirm(.restart, "redis")
    #expect(
        restart.message
            == "It stops and starts again right away, and starts at login from now on. Apps using Redis will lose their connection.")
    let start = BrewServiceConfirm(.start, "redis")
    #expect(
        start.title == "Start redis?"
            && start.message == "It starts now and every time you log in, and runs in the background until you stop it.")
}

@Test func theCommandLinePrintsOneLinePerService() throws {
    let s = try BrewServiceParser.parse(handWritten, currentUser: me)
    let lines = BrewServiceLines.lines(.loaded(Array(s.prefix(5))))
    #expect(
        lines == [
            "5 Homebrew services, 2 running.",
            "  postgresql@16 · Running · starts at login · runs as you",
            "  redis · Stopped with an error (exit code 1) · starts at login · runs as you",
            "  mysql · Not running · does not start by itself",
            "  backup · Runs on a schedule, not running now · starts at login · runs as you",
            "  nginx · Running · starts with the Mac · runs as root · Started as admin; LightMac will not change it.",
            "Nothing was started or stopped. To stop, start or restart one, open Status > About This Mac > Homebrew services in LightMac.",
        ])
    #expect(BrewServiceLines.lines(.loaded([])) == ["Homebrew has no services on this Mac."])
    #expect(BrewServiceLines.lines(.noHomebrew) == ["Homebrew is not installed, so there are no Homebrew services."])
    #expect(BrewServiceLines.lines(.failed("Homebrew could not list its services.")) == ["Homebrew could not list its services."])
    #expect(BrewServiceLines.lines(.loaded([s[0]])).first == "1 Homebrew service, 1 running.")
}
