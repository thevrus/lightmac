// Startup, on the fakes. Nothing here reads the real launchd folders, runs launchctl or moves a file:
// the fakes' launchctl records what it is asked and the fakes' remover keeps a record only.
import Foundation
import Testing

@testable import CleanKit
@testable import ClmApp

/// launchctl that records each call and answers with `status`.
private final class Calls: @unchecked Sendable {
    let lock = NSLock()
    var argv: [[String]] = []
    func runner(status: Int32 = 0) -> CommandRunner {
        CommandRunner { [self] a, _ in
            lock.lock()
            argv.append(a)
            lock.unlock()
            return CommandResult(status: status, output: "")
        }
    }
}

@MainActor @Test func oneRowPerAppWithItsNameLeftoversFirstAndMacOSNames() async {
    let app = AppModel(services: .fakes)
    let model = app.startup
    #expect(model.linkTitle == "Starts with your Mac")
    await model.load()
    #expect(model.sections.map(\.section) == [.leftBehind, .background])
    #expect(model.sections.map(\.section.title) == ["Left behind by deleted apps", "Starts with your Mac"])
    let names = model.sections.flatMap(\.rows).map(\.name)
    #expect(names == ["Old App", "Google", "Kestrel", "zoom.us"])
    // Raw labels never show as a name.
    #expect(!names.contains { $0.contains("com.") || $0.contains("dev.") })
    #expect(model.linkTitle == "Starts with your Mac: 4 apps")
    #expect(model.list?.managedLine == "2 items managed by your organization or macOS")
}

@MainActor @Test func aSwitchOnlyWhereItIsRealAndTrashOnlyForAGoneAppsOwnAgent() async {
    let app = AppModel(services: .fakes)
    await app.startup.load()
    let rows = Dictionary(uniqueKeysWithValues: app.startup.sections.flatMap(\.rows).map { ($0.name, $0) })
    #expect(app.startup.action(for: rows["Old App"]!) == .trash)
    #expect(app.startup.action(for: rows["Google"]!) == .toggle)
    #expect(app.startup.action(for: rows["Kestrel"]!) == .toggle)
    // A daemon runs as the system: only System Settings changes it.
    #expect(app.startup.action(for: rows["zoom.us"]!) == .settings)
}

@MainActor @Test func turningOffDisablesAndStopsInTheUsersOwnDomainAndTurningOnEnables() async {
    let calls = Calls()
    let control = LaunchAgentSwitch(runner: calls.runner(), uid: 501, home: FakeStartup.home)
    let app = AppModel(services: .fakes(startupSwitch: control))
    await app.startup.load()
    let row = app.startup.sections.flatMap(\.rows).first { $0.name == "Kestrel" }!
    await app.startup.set(row, on: false)
    #expect(
        calls.argv == [
            ["/bin/launchctl", "disable", "gui/501/dev.kestrel.spec-queue"],
            ["/bin/launchctl", "bootout", "gui/501/dev.kestrel.spec-queue"],
        ])
    let off = app.startup.sections.flatMap(\.rows).first { $0.name == "Kestrel" }!
    #expect(!app.startup.isOn(off))
    calls.argv = []
    await app.startup.set(off, on: true)
    #expect(calls.argv == [["/bin/launchctl", "enable", "gui/501/dev.kestrel.spec-queue"]])
    #expect(app.startup.isOn(app.startup.sections.flatMap(\.rows).first { $0.name == "Kestrel" }!))
}

@MainActor @Test func aFailedDisableLeavesTheSwitchOnAndSaysSo() async {
    let calls = Calls()
    let control = LaunchAgentSwitch(runner: calls.runner(status: 1), uid: 501, home: FakeStartup.home)
    let app = AppModel(services: .fakes(startupSwitch: control))
    await app.startup.load()
    let row = app.startup.sections.flatMap(\.rows).first { $0.name == "Kestrel" }!
    await app.startup.set(row, on: false)
    #expect(calls.argv.count == 1, "no bootout after a failed disable")
    #expect(app.startup.isOn(app.startup.sections.flatMap(\.rows).first { $0.name == "Kestrel" }!))
    #expect(app.startup.message?.contains("did not turn") == true)
}

@MainActor @Test func aSystemItemIsNeverSwitched() async {
    let calls = Calls()
    let control = LaunchAgentSwitch(runner: calls.runner(), uid: 501, home: FakeStartup.home)
    let app = AppModel(services: .fakes(startupSwitch: control))
    await app.startup.load()
    let zoom = app.startup.sections.flatMap(\.rows).first { $0.name == "zoom.us" }!
    await app.startup.set(zoom, on: false)
    #expect(calls.argv.isEmpty)
}

@MainActor @Test func moveToTrashAsksFirstNamesTheFileAndUndoes() async throws {
    let remover = FakeRemover()
    let app = AppModel(services: .fakes(remover: remover))
    await app.startup.load()
    let old = app.startup.sections.flatMap(\.rows).first { $0.name == "Old App" }!
    let q = try #require(app.startup.question(old))
    #expect(q.rows.map(\.path) == ["/h/Library/LaunchAgents/com.oldvendor.helper.plist"])
    #expect(q.rows.allSatisfy { $0.ticked == nil }, "nothing is pre-ticked")
    #expect(q.button == "Move to Trash")
    await app.startup.remove(Set(q.rows.map(\.path)))
    #expect(app.startup.removed?.moved.map(\.original) == ["/h/Library/LaunchAgents/com.oldvendor.helper.plist"])
    #expect(app.startup.canUndo)
    #expect(!app.startup.sections.flatMap(\.rows).contains { $0.name == "Old App" })
    await app.startup.undo()
    #expect(app.startup.undone != nil)
}

@MainActor @Test func aProtectedStartupFileIsNotOfferedOrMoved() async throws {
    let remover = FakeRemover()
    let app = AppModel(services: .fakes(remover: remover))
    await app.startup.load()
    let old = app.startup.sections.flatMap(\.rows).first { $0.name == "Old App" }!
    #expect(app.startup.question(old) != nil, "offered before it is protected")
    app.ignore.ignore(path: "/h/Library/LaunchAgents/com.oldvendor.helper.plist")
    #expect(app.startup.question(old) == nil, "a protected file is not offered for the Trash")
    // And the removal itself refuses it, whatever was asked before it was protected.
    await app.startup.remove(["/h/Library/LaunchAgents/com.oldvendor.helper.plist"])
    #expect(app.startup.removed?.moved.isEmpty == true)
    #expect(app.startup.removed?.refused.first?.reason == "hidden in Settings, so LightMac leaves it alone")
}

@MainActor @Test func aDamagedHiddenListStopsStartupRemovals() async {
    var damaged = IgnoreList()
    damaged.damaged = true
    let app = AppModel(services: .fakes(remover: FakeRemover(), ignore: MemoryIgnoreStore(damaged)))
    await app.startup.load()
    await app.startup.remove(["/h/Library/LaunchAgents/com.oldvendor.helper.plist"])
    #expect(app.startup.removed?.moved.isEmpty == true)
    #expect(app.startup.removed?.refused.first?.reason == "your hidden list can't be read, so nothing is offered")
}

@MainActor @Test func moveToTrashRefusesWhatIsNotAGoneAppsOwnAgent() async {
    let app = AppModel(services: .fakes(remover: FakeRemover()))
    await app.startup.load()
    // A daemon and an agent whose app is installed are named, but neither may go.
    await app.startup.remove(["/Library/LaunchDaemons/us.zoom.ZoomDaemon.plist", "/h/Library/LaunchAgents/dev.kestrel.spec-queue.plist"])
    #expect(app.startup.removed?.moved.isEmpty == true)
    #expect(app.startup.removed?.refused.count == 2)
}

@MainActor @Test func openLoginItemsGoesToSystemSettings() async {
    let app = AppModel(services: .fakes)
    var opened: [URL] = []
    app.startup.onOpen = { opened.append($0) }
    app.startup.openLoginItems()
    #expect(opened == [URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!])
}

@MainActor @Test func askingWhatStartsUsesTheScreensNamesAndOpensTheList() async {
    let app = AppModel(services: .fakes)
    await app.ask.ask("what starts with my Mac")
    let turn = app.ask.turns.last!
    #expect(turn.next == .startup)
    let text = turn.text ?? ""
    #expect(text.contains("4 apps start by themselves"))
    #expect(text.contains("Left behind by deleted apps: Old App."))
    #expect(text.contains("Starts with your Mac: Google, Kestrel, and zoom.us."))
    #expect(!text.contains("com.google"))
    app.ask.openNext(turn)
    #expect(app.tab == .startup)
}

@MainActor @Test func oneAppIsSaidInTheSingular() async {
    let one = StartupReport(items: [FakeStartup.report.items[0]], unreadable: [], notRead: [])
    let app = AppModel(services: .fakes(startup: one))
    await app.startup.load()
    #expect(app.startup.linkTitle == "Starts with your Mac: 1 app")
    #expect(app.startup.list?.managedLine == nil)
}

// MARK: - What Fable asked to be proved

private func gone(_ label: String, record: String? = nil) -> StartupItem {
    let path = record ?? "/h/Library/LaunchAgents/\(label).plist"
    return StartupItem(
        id: path, label: label, name: "helper", owner: "Old App", record: path, kind: .userAgent,
        program: "/Applications/Old App.app/Contents/MacOS/helper", runsAtLogin: true, programMissing: true, leftover: true)
}

/// A list read once for the screen and differently at the press.
private final class Reads: @unchecked Sendable {
    let lock = NSLock()
    var reports: [StartupReport]
    init(_ reports: [StartupReport]) { self.reports = reports }
    func next() -> StartupReport {
        lock.lock()
        defer { lock.unlock() }
        return reports.count > 1 ? reports.removeFirst() : reports[0]
    }
}

@MainActor @Test func anAppReinstalledBeforeThePressMovesNothingAndSaysWhy() async throws {
    var back = gone("com.oldvendor.helper")
    back.leftover = false
    let reads = Reads([
        StartupReport(items: [gone("com.oldvendor.helper")], unreadable: [], notRead: []),
        StartupReport(items: [back], unreadable: [], notRead: []),
    ])
    var services = Services.fakes(remover: FakeRemover())
    services.startup = { reads.next() }
    let app = AppModel(services: services)
    await app.startup.load()
    let row = try #require(app.startup.sections.first?.rows.first)
    let q = try #require(app.startup.question(row))
    await app.startup.remove(Set(q.rows.map(\.path)))
    #expect(app.startup.removed?.moved.isEmpty == true)
    #expect(app.startup.resultLine?.contains("no longer the startup file of an app that is gone") == true)
}

@MainActor @Test func aSymlinkedPlistIsNeverOfferedOrMoved() async {
    let link = "/h/Library/LaunchAgents/com.oldvendor.helper.plist"
    let control = LaunchAgentSwitch(
        runner: CommandRunner { _, _ in CommandResult(status: 0, output: "") }, uid: 501, home: FakeStartup.home,
        isPlainFile: { $0 != link })
    let report = StartupReport(items: [gone("com.oldvendor.helper")], unreadable: [], notRead: [])
    let app = AppModel(services: .fakes(remover: FakeRemover(), startup: report, startupSwitch: control))
    await app.startup.load()
    let row = app.startup.sections.flatMap(\.rows)[0]
    #expect(app.startup.action(for: row) != .trash)
    await app.startup.remove([link])
    #expect(app.startup.removed?.moved.isEmpty == true)
}

@MainActor @Test func anAppleLabelNeverReachesTheTrash() async {
    let report = StartupReport(items: [gone("com.apple.fake")], unreadable: [], notRead: [])
    let app = AppModel(services: .fakes(remover: FakeRemover(), startup: report))
    await app.startup.load()
    #expect(app.startup.action(for: app.startup.sections.flatMap(\.rows)[0]) == .settings)
    await app.startup.remove(["/h/Library/LaunchAgents/com.apple.fake.plist"])
    #expect(app.startup.removed?.moved.isEmpty == true)
}

@MainActor @Test func aPartFailureAcrossARowTurnsOffOnlyWhatWorkedAndSaysSo() async throws {
    let a = StartupItem(
        id: "/h/Library/LaunchAgents/dev.kestrel.a.plist", label: "dev.kestrel.a", name: "a", owner: "dev.kestrel",
        record: "/h/Library/LaunchAgents/dev.kestrel.a.plist", kind: .userAgent, program: nil, runsAtLogin: true)
    var b = a
    b.id = "/h/Library/LaunchAgents/dev.kestrel.b.plist"
    b.record = b.id
    b.label = "dev.kestrel.b"
    let control = LaunchAgentSwitch(
        runner: CommandRunner { argv, _ in CommandResult(status: argv.last == "gui/501/dev.kestrel.b" ? 1 : 0, output: "") }, uid: 501,
        home: FakeStartup.home)
    let app = AppModel(services: .fakes(startup: StartupReport(items: [a, b], unreadable: [], notRead: []), startupSwitch: control))
    await app.startup.load()
    let row = try #require(app.startup.sections.flatMap(\.rows).first)
    #expect(row.items.count == 2)
    await app.startup.set(row, on: false)
    let after = try #require(app.startup.report?.items)
    #expect(after.first { $0.label == "dev.kestrel.a" }?.disabled == true)
    #expect(after.first { $0.label == "dev.kestrel.b" }?.disabled == false)
    #expect(app.startup.message?.contains("did not turn") == true)
    // One item still starts, so the switch still shows on.
    #expect(app.startup.isOn(try #require(app.startup.sections.flatMap(\.rows).first)))
}

@MainActor @Test func aLabelSharedWithADaemonGetsNoSwitch() async {
    let mine = StartupItem(
        id: "/h/Library/LaunchAgents/dev.kestrel.a.plist", label: "dev.kestrel.a", name: "a", owner: "dev.kestrel",
        record: "/h/Library/LaunchAgents/dev.kestrel.a.plist", kind: .userAgent, program: nil, runsAtLogin: true)
    let daemon = StartupItem(
        id: "/Library/LaunchDaemons/dev.kestrel.a.plist", label: "dev.kestrel.a", name: "a", owner: "dev.kestrel",
        record: "/Library/LaunchDaemons/dev.kestrel.a.plist", kind: .daemon, program: nil, runsAtLogin: true)
    let app = AppModel(services: .fakes(startup: StartupReport(items: [mine, daemon], unreadable: [], notRead: [])))
    await app.startup.load()
    for row in app.startup.sections.flatMap(\.rows) { #expect(app.startup.action(for: row) == .settings) }
}
