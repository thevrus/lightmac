// Ask about Homebrew services: the code reads the list and writes the sentence. No model, no brew here.
import Foundation
import Testing

@testable import CleanKit

private let pg = BrewService(name: "postgresql@16", status: "started", running: true, startsAtLogin: true, user: "vr", pid: 812)
private let redis = BrewService(name: "redis", status: "none", running: false, startsAtLogin: false)
private let backup = BrewService(name: "backup", status: "error", running: false, startsAtLogin: true, user: "vr", exitCode: 1)
private let nginx = BrewService(name: "nginx", status: "started", running: true, startsAtLogin: true, user: "root", asAdmin: true)

private func ask(_ question: String, _ state: BrewServicesState?) async -> String {
    var context = AskContext(report: nil)
    if let state { context.brewServices = { @Sendable in state } }
    return await AskEngine.preanswer(question, context: context)?.text ?? "(no answer)"
}

@Test func theAnswerNamesWhatRunsAndWhereToChangeIt() async {
    let text = await ask("homebrew services", .loaded([pg, redis, backup, nginx]))
    #expect(
        text
            == "2 of 4 Homebrew services are running: postgresql@16, nginx. 1 more is set to start at login: backup. "
            + "1 was started as admin (nginx); LightMac will not change it. To stop, start or restart one, open Status > About This Mac > Homebrew services."
    )
}

@Test func aNamedServiceComesFirst() async {
    let text = await ask("is postgres running", .loaded([pg, redis]))
    #expect(text.hasPrefix("postgresql@16: running, starts at login. 1 of 2 Homebrew services is running: postgresql@16."))
    let off = await ask("is redis running?", .loaded([pg, redis]))
    #expect(off.hasPrefix("redis: not running, does not start by itself."))
}

@Test func hyphenatedAndVersionedNamesAreFound() async {
    let php = BrewService(name: "php-fpm", status: "started", running: true, startsAtLogin: true, user: "vr")
    let mongo = BrewService(name: "mongodb-community@7.0", status: "none", running: false, startsAtLogin: false)
    #expect(await ask("is php-fpm running", .loaded([php, pg])).hasPrefix("php-fpm: running, starts at login."))
    #expect(await ask("is postgresql running", .loaded([php, pg])).hasPrefix("postgresql@16: running, starts at login."))
    #expect(await ask("is postgres up", .loaded([php, pg])).hasPrefix("postgresql@16: running, starts at login."))
    #expect(await ask("is mongodb running", .loaded([mongo])).hasPrefix("mongodb-community@7.0: not running, does not start by itself."))
}

/// The matcher alone: (a) "homebrew/brew service(s)", (b) a known service with a strict run-state shape.
@Test(arguments: [
    ("homebrew services", true), ("what does brew run in the background", false), ("are my homebrew services ok", true),
    ("brew services", true), ("why is brew downloading in the background", false), ("did brew finish in the background", false),
    ("is homebrew autoupdate running in the background", false), ("is the homebrew installer running in the background", false),
    ("is homebrew compiling in the background", false), ("is homebrew fetching bottles in the background", false),
    ("are homebrew services updating", false), ("brew service list", true),
    ("is postgres running", true), ("is the installed nginx running", true), ("is nginx up", true), ("is nginx down", true),
    ("is redis on", true), ("is mongodb started", true), ("was mysql stopped", true), ("how do I stop nginx", true),
    ("restart postgres", true), ("start redis", true), ("is php-fpm running", true), ("is my redis server running", false),
    ("what's running in the background from Homebrew", false), ("is ollama running", true), ("how do I stop the nginx", true),
    ("please stop nginx", true), ("is nginx on or off", true), ("is redis running right now", true), ("is ollama still running", true),
    ("can you restart my postgres", true), ("how can I stop redis", true), ("is caddy running or not", true),
    ("is mysql up or down", true), ("is redis started yet", true), ("homebrew service list", true),
    ("mysql stopped working", false), ("nginx stopped responding", false), ("has postgres stopped working", false),
    ("is redis running a query", false), ("is my postgres backup running", false), ("is nginx running out of connections", false),
    ("postgres started crashing", false), ("how do I stop nginx logs from growing", false), ("how do I stop apache access logs", false),
    ("stop mysql errors", false), ("was homebrew updated in the background", false), ("homebrew upgraded in the background", false),
    ("did homebrew get installed in the background", false), ("homebrew customer service", false), ("nginx getting started guide", false),
    ("are postgres and redis running", false), ("is postgres running slow", false), ("is nginx running on port 80", false),
    ("start nginx at login", false), ("stop postgres from starting at login", false), ("kafka running", false),
    ("is postgres up to date", false), ("is mysql up to date", false), ("what's up with nginx", false),
    ("how do I start a php project", false), ("how do I stop php from showing errors", false), ("is php running", false),
    ("how do I start a redis project", false), ("how do I stop mysql from logging", false), ("should I start using postgres", false),
    ("did my homebrew update start", false), ("how do I stop homebrew from updating", false),
    ("is homebrew installing in the background", false), ("is postgres down for maintenance", false),
    ("which databases does homebrew run at login", false), ("is docker running", false),
])
func theMatcherIsNarrow(question: String, matches: Bool) {
    #expect(BrewServicesAnswer.asked(AskRouter.padded(question)) == matches, "\(question)")
}

@Test func noHomebrewFailuresAndEmptyListsAreSaidPlainly() async {
    #expect(await ask("homebrew services", .noHomebrew) == "Homebrew is not installed on this Mac, so it runs no services.")
    #expect(await ask("homebrew services", .failed("Homebrew could not list its services.")) == "Homebrew could not list its services.")
    #expect(await ask("homebrew services", .loaded([])) == "Homebrew has no services on this Mac, so it runs nothing in the background.")
    #expect(await ask("homebrew services", .loaded([redis])).hasPrefix("Homebrew has 1 service and it is not running."))
    #expect(
        await ask("homebrew services", nil)
            == "Status > About This Mac > Homebrew services lists what Homebrew keeps running in the background.")
}
