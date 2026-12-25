import Foundation
import Testing

@testable import CleanKit

// What starts with your Mac, on a fixture tree in a temp folder. Never the real home or /Library.

/// A fake Mac under a temp folder: `/Users/t` is its home, the rest mirrors the real paths.
private final class FakeMac {
    let root: URL
    let home = "/Users/t"

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("startup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    func url(_ path: String) -> URL { root.appendingPathComponent(String(path.dropFirst())) }

    func plist(_ path: String, _ dict: [String: Any], binary: Bool = false) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: binary ? .binary : .xml, options: 0)
        try write(path, data)
    }

    func write(_ path: String, _ data: Data) throws {
        let u = url(path)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: u)
    }

    /// An empty file standing in for a program.
    func program(_ path: String) throws { try write(path, Data()) }

    func find(dump: LoginItemsDump = .notRun("not run in tests")) -> StartupReport {
        StartupFinder(files: DiskStartupFiles(root: root.path, dump: { dump }), home: home, uid: 501).find()
    }

    /// One agent in /Library/LaunchAgents with these keys and a program that exists.
    func agent(_ keys: [String: Any]) throws -> StartupItem {
        try program("/opt/a")
        var dict: [String: Any] = ["Label": "org.example.a", "Program": "/opt/a"]
        dict.merge(keys) { _, new in new }
        try plist("/Library/LaunchAgents/org.example.a.plist", dict)
        return try #require(find().items.first)
    }
}

// MARK: - launchd's own on/off list

@Test func theOverrideListDecidesWhatIsTurnedOff() throws {
    let mac = try FakeMac()
    try mac.program("/opt/a")
    // Plist says off, launchd's list says on: on.
    try mac.plist("/Library/LaunchDaemons/org.a.on.plist", ["Label": "org.a.on", "Program": "/opt/a", "Disabled": true])
    // Plist says nothing, launchd's list says off: off.
    try mac.plist("/Library/LaunchDaemons/org.a.off.plist", ["Label": "org.a.off", "Program": "/opt/a", "RunAtLoad": true])
    // Not in the list: the plist stands.
    try mac.plist("/Library/LaunchDaemons/org.a.plain.plist", ["Label": "org.a.plain", "Program": "/opt/a", "Disabled": true])
    // A user agent is in the user's list (disabled.<uid>.plist), not the system's.
    try mac.plist("/Users/t/Library/LaunchAgents/org.a.mine.plist", ["Label": "org.a.mine", "Program": "/opt/a", "RunAtLoad": true])
    try mac.plist("/var/db/com.apple.xpc.launchd/disabled.plist", ["org.a.on": false, "org.a.off": true, "org.a.mine": false])
    try mac.plist("/var/db/com.apple.xpc.launchd/disabled.501.plist", ["org.a.mine": true])
    let r = mac.find()
    func item(_ label: String) -> StartupItem? { r.items.first { $0.label == label } }
    #expect(item("org.a.on")?.disabled == false)
    #expect(item("org.a.off")?.disabled == true && item("org.a.off")?.when == "Turned off")
    #expect(item("org.a.plain")?.disabled == true)
    #expect(item("org.a.mine")?.disabled == true)
    #expect(r.overridden == 3)
}

@Test func withoutTheOverrideListThePlistStands() throws {
    let mac = try FakeMac()
    try mac.program("/opt/a")
    try mac.plist("/Library/LaunchDaemons/org.a.plist", ["Label": "org.a", "Program": "/opt/a", "Disabled": true])
    // Not a dictionary: ignored, nothing claimed from it.
    try mac.write("/var/db/com.apple.xpc.launchd/disabled.plist", Data("not a plist".utf8))
    let r = mac.find()
    #expect(r.items.first?.disabled == true && r.overridden == 0)
}

// MARK: - KeepAlive forms

@Test func keepAliveTrueKeepsRunning() throws {
    let i = try FakeMac().agent(["KeepAlive": true])
    #expect(i.restart == .always && i.staysRunning && i.runsAtLogin)
    #expect(i.when == "Starts at login and keeps running")
}

@Test func keepAliveSuccessfulExitFalseRestartsOnlyAfterAnError() throws {
    // launchd.plist(5): restarted when it exits with a non-zero status; implies RunAtLoad.
    let i = try FakeMac().agent(["KeepAlive": ["SuccessfulExit": false]])
    #expect(i.restart == .afterFailure && !i.staysRunning && i.runsAtLogin)
    #expect(i.when == "Starts at login; restarts if it stops with an error")
}

@Test func keepAliveSuccessfulExitTrueStartsAgainAfterEachCleanRun() throws {
    let i = try FakeMac().agent(["KeepAlive": ["SuccessfulExit": true]])
    #expect(i.restart == .afterSuccess && i.runsAtLogin)
    #expect(i.when == "Starts at login; starts again each time it finishes without an error")
}

// launchd.plist(5): "The use of this key implicitly implies RunAtLoad, causing launchd to speculatively launch the job."
@Test func keepAliveCrashedStartsAtLoginAndRestartsAfterACrash() throws {
    let i = try FakeMac().agent(["KeepAlive": ["Crashed": true]])
    #expect(i.restart == .afterCrash && !i.staysRunning && i.runsAtLogin)
    #expect(i.when == "Starts at login; restarts if it crashes")
}

@Test func keepAlivePathStateKeepsItRunningWhileAFileIsThereOrNot() throws {
    let there = try FakeMac().agent(["KeepAlive": ["PathState": ["/tmp/flag": true]]])
    #expect(there.restart == .whilePathExists && there.runsAtLogin && !there.staysRunning)
    #expect(there.when == "Starts at login; kept running while a file it watches is there")
    let gone = try FakeMac().agent(["KeepAlive": ["PathState": ["/tmp/flag": false]]])
    #expect(gone.restart == .whilePathMissing)
    #expect(gone.when == "Starts at login; kept running while a file it watches is not there")
    let mixed = try FakeMac().agent(["KeepAlive": ["PathState": ["/tmp/a": true, "/tmp/b": false]]])
    #expect(mixed.when == "Starts at login; macOS restarts it under conditions the item sets")
}

/// AfterInitialDemand, NetworkState (no longer implemented), OtherJobEnabled, Crashed false, an unknown key, and
/// two keys (launchd ORs them).
private var otherKeepAlive: [[String: Any]] {
    [
        ["AfterInitialDemand": true], ["NetworkState": true], ["OtherJobEnabled": ["org.x": true]], ["Crashed": false],
        ["SomethingNew": true], ["SuccessfulExit": false, "Crashed": true],
    ]
}

@Test(arguments: 0..<6)
func otherKeepAliveFormsGetOneNeutralLine(form: Int) throws {
    let i = try FakeMac().agent(["KeepAlive": otherKeepAlive[form]])
    #expect(i.restart == .conditional && i.runsAtLogin && !i.staysRunning)
    #expect(i.when == "Starts at login; macOS restarts it under conditions the item sets")
}

@Test func aDaemonKeptAliveStartsWithTheMacAndKeepsRunning() throws {
    // ExpressVPN's daemon on a real Mac: KeepAlive true, no RunAtLoad.
    let mac = try FakeMac()
    try mac.program("/Library/PrivilegedHelperTools/expressvpn-daemon")
    try mac.plist(
        "/Library/LaunchDaemons/com.express.vpn.daemon.plist",
        ["Label": "com.express.vpn.daemon", "Program": "/Library/PrivilegedHelperTools/expressvpn-daemon", "KeepAlive": true])
    let i = try #require(mac.find().items.first)
    #expect(i.when == "Starts with the Mac and keeps running")
}

// MARK: - When it runs

@Test func machServicesOrSocketsOnlyStartWhenAsked() throws {
    let a = try FakeMac().agent(["MachServices": ["org.example.a": true]])
    #expect(a.when == "Starts only when something asks for it")
    let b = try FakeMac().agent(["Sockets": ["Listeners": ["SockServiceName": "8080"]]])
    #expect(b.when == "Starts only when something asks for it")
}

@Test func watchPathsRunsWhenFilesChange() throws {
    let i = try FakeMac().agent(["WatchPaths": ["/tmp/x"]])
    #expect(i.trigger == .files && i.when == "Runs when certain files change")
    let t = try FakeMac().agent(["StartCalendarInterval": ["Hour": 3]])
    #expect(t.trigger == .timer && t.when == "Runs now and then")
    let m = try FakeMac().agent(["StartOnMount": true])
    #expect(m.trigger == .mount && m.when == "Runs when a disk is mounted")
}

// MARK: - Missing programs

@Test(arguments: ["bin/thing", "~/bin/thing", "node"])
func aProgramThatIsNotAFullPathIsNeverALeftover(program: String) throws {
    let mac = try FakeMac()
    try mac.plist("/Library/LaunchAgents/org.x.plist", ["Label": "org.x", "Program": program, "RunAtLoad": true])
    let i = try #require(mac.find().items.first)
    #expect(!i.leftover && !i.programMissing && i.note == nil)
}

@Test func aMissingProgramInsideAnInstalledAppIsNotCalledALeftover() throws {
    let mac = try FakeMac()
    try mac.program("/Applications/Zoom.app/Contents/Info.plist")
    try mac.plist(
        "/Library/LaunchAgents/us.zoom.x.plist", ["Label": "us.zoom.x", "Program": "/Applications/Zoom.app/Contents/MacOS/gone"])
    let i = try #require(mac.find().items.first)
    #expect(i.programMissing && !i.leftover && i.ownerApp == "/Applications/Zoom.app")
    #expect(i.note == "The program it points at is missing inside Zoom.")
    #expect(mac.find().leftovers == 0)
}

// MARK: - What is read

@Test func anOversizedOrNonRegularRecordIsUnreadableAndNeverOpened() throws {
    let mac = try FakeMac()
    try mac.write("/Library/LaunchAgents/big.plist", Data(count: 1_048_577))
    // A FIFO would block a plain read forever.
    #expect(mkfifo(mac.url("/Library/LaunchAgents/pipe.plist").path, 0o644) == 0)
    try FileManager.default.createDirectory(at: mac.url("/Library/LaunchAgents/dir.plist"), withIntermediateDirectories: true)
    let r = mac.find()
    #expect(r.items.isEmpty)
    #expect(Set(r.unreadable) == Set(["big", "pipe", "dir"].map { "/Library/LaunchAgents/\($0).plist" }))
}

private final class Spawns: @unchecked Sendable {
    let lock = NSLock()
    var calls: [[String]] = []
    func run(_ argv: [String], _ timeout: TimeInterval) -> CommandResult? {
        lock.withLock { calls.append(argv) }
        return CommandResult(status: 0, output: btmDump)
    }
}

@Test func sfltoolIsNeverStartedUnlessAlreadyRoot() {
    let spawns = Spawns()
    let user = LoginItemsReader(uid: 501, run: spawns.run).dump()
    #expect(spawns.calls.isEmpty)
    guard case .notRun(let why) = user else { Issue.record("ran"); return }
    #expect(why.contains("admin password"))
    let root = LoginItemsReader(uid: 0, run: spawns.run).dump()
    #expect(spawns.calls == [["/usr/bin/sfltool", "dumpbtm"]])
    #expect(root == .text(btmDump))
}

@Test func xmlPlistWithProgramArgumentsRunsAtLogin() throws {
    let mac = try FakeMac()
    try mac.program("/Applications/Docker.app/Contents/MacOS/com.docker.backend")
    try mac.plist(
        "/Users/t/Library/LaunchAgents/com.docker.helper.plist",
        [
            "Label": "com.docker.helper", "ProgramArguments": ["/Applications/Docker.app/Contents/MacOS/com.docker.backend", "--x"],
            "RunAtLoad": true,
        ])
    let r = mac.find()
    #expect(r.items.count == 1)
    let i = try #require(r.items.first)
    #expect(i.label == "com.docker.helper")
    #expect(i.program == "/Applications/Docker.app/Contents/MacOS/com.docker.backend")
    #expect(i.runsAtLogin && !i.staysRunning && !i.disabled && !i.leftover)
    #expect(i.owner == "Docker" && i.ownerApp == "/Applications/Docker.app")
    #expect(i.kind == .userAgent)
    #expect(i.record == "/Users/t/Library/LaunchAgents/com.docker.helper.plist")
    #expect(r.unreadable.isEmpty)
}

@Test func binaryPlistWithProgramKeepAliveAndDisabled() throws {
    let mac = try FakeMac()
    try mac.program("/Library/PrivilegedHelperTools/com.google.keystone.daemon")
    try mac.plist(
        "/Library/LaunchDaemons/com.google.keystone.daemon.plist",
        [
            "Label": "com.google.keystone.daemon", "Program": "/Library/PrivilegedHelperTools/com.google.keystone.daemon",
            "ProgramArguments": ["/ignored"], "KeepAlive": ["SuccessfulExit": false], "Disabled": true,
        ],
        binary: true)
    let i = try #require(mac.find().items.first)
    // Program wins over ProgramArguments.
    #expect(i.program == "/Library/PrivilegedHelperTools/com.google.keystone.daemon")
    #expect(i.restart == .afterFailure && !i.staysRunning && i.runsAtLogin && i.disabled)
    #expect(i.kind == .daemon)
    // No app bundle: the label's vendor.
    #expect(i.owner == "com.google" && i.ownerApp == nil)
    #expect(!i.leftover)
}

@Test func keepAliveFalseAndNoRunAtLoadStartsOnlyWhenAsked() throws {
    let mac = try FakeMac()
    try mac.program("/usr/local/bin/thing")
    try mac.plist(
        "/Library/LaunchAgents/org.example.thing.plist",
        ["Label": "org.example.thing", "Program": "/usr/local/bin/thing", "KeepAlive": false, "StartInterval": 3600])
    let i = try #require(mac.find().items.first)
    #expect(!i.runsAtLogin && !i.staysRunning && i.trigger == .timer && i.restart == nil)
    #expect(i.kind == .agent)
}

@Test func aScriptRunByTheShellIsNamedByItsLabel() throws {
    let mac = try FakeMac()
    try mac.program("/bin/zsh")
    try mac.plist(
        "/Users/t/Library/LaunchAgents/dev.kestrel.spec-queue.plist",
        ["Label": "dev.kestrel.spec-queue", "ProgramArguments": ["/bin/zsh", "-lc", "run"], "RunAtLoad": true])
    let i = try #require(mac.find().items.first)
    #expect(i.name == "dev.kestrel.spec-queue" && i.owner == "dev.kestrel" && !i.leftover)
}

@Test func anItemWhoseProgramIsGoneIsALeftover() throws {
    let mac = try FakeMac()
    try mac.plist(
        "/Users/t/Library/LaunchAgents/com.oldvendor.updater.plist",
        ["Label": "com.oldvendor.updater", "Program": "/Applications/Old App.app/Contents/MacOS/updater", "RunAtLoad": true])
    let i = try #require(mac.find().items.first)
    #expect(i.leftover && i.programMissing)
    #expect(i.note == "Left over from an app that is no longer installed: its program is gone.")
    // Named after the app it came from, even though the app is gone.
    #expect(i.owner == "Old App" && i.ownerApp == nil)
}

@Test func appleItemsAreSkipped() throws {
    let mac = try FakeMac()
    // /System/Library is Apple's and never read.
    try mac.plist(
        "/System/Library/LaunchAgents/com.apple.foo.plist", ["Label": "com.apple.foo", "Program": "/System/Library/foo"])
    // An Apple item placed in /Library that runs a program from the sealed system.
    try mac.plist(
        "/Library/LaunchAgents/com.apple.bar.plist",
        ["Label": "com.apple.bar", "ProgramArguments": ["/usr/libexec/bar"], "RunAtLoad": true])
    // A "com.apple." label running a program outside the system is shown: Apple does not put its own there.
    try mac.program("/Users/t/.local/fake")
    try mac.plist(
        "/Users/t/Library/LaunchAgents/com.apple.notreally.plist",
        ["Label": "com.apple.notreally", "Program": "/Users/t/.local/fake", "RunAtLoad": true])
    let r = mac.find()
    #expect(r.items.map(\.label) == ["com.apple.notreally"])
}

@Test func aMalformedPlistIsCountedAsUnreadableAndDoesNotStopTheRest() throws {
    let mac = try FakeMac()
    try mac.write("/Library/LaunchAgents/broken.plist", Data("<plist><dict><key>Label".utf8))
    try mac.plist("/Library/LaunchAgents/nolabel.plist", ["RunAtLoad": true])
    let array = try PropertyListSerialization.data(fromPropertyList: ["a"], format: .xml, options: 0)
    try mac.write("/Library/LaunchAgents/array.plist", array)
    try mac.program("/opt/ok")
    try mac.plist("/Library/LaunchAgents/ok.plist", ["Label": "ok", "Program": "/opt/ok"])
    // Not a plist file: ignored, not unreadable.
    try mac.write("/Library/LaunchAgents/.DS_Store", Data([0, 1, 2]))
    let r = mac.find()
    #expect(r.items.map(\.label) == ["ok"])
    let bad = ["broken", "nolabel", "array"].map { "/Library/LaunchAgents/\($0).plist" }
    #expect(Set(r.unreadable) == Set(bad))
}

@Test func anEmptyRecordStartsNothingAndAProtectedOneIsSaidApart() throws {
    let mac = try FakeMac()
    // `<dict/>`: launchd starts nothing from it. Seen on a real Mac (an old Dropbox updater).
    try mac.plist("/Users/t/Library/LaunchAgents/com.dropbox.old.plist", [:])
    // Readable only by root, as some vendors install them.
    try mac.plist("/Library/LaunchDaemons/com.jumpcloud.agent.plist", ["Label": "com.jumpcloud.agent", "Program": "/opt/jc"])
    let locked = mac.url("/Library/LaunchDaemons/com.jumpcloud.agent.plist").path
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: locked) }
    let r = mac.find()
    #expect(r.items.isEmpty && r.unreadable.isEmpty)
    if getuid() != 0 { #expect(r.protected == ["/Library/LaunchDaemons/com.jumpcloud.agent.plist"]) }
}

@Test func missingFoldersAreFineAndNothingIsFound() throws {
    let mac = try FakeMac()
    let r = mac.find()
    #expect(r.items.isEmpty && r.unreadable.isEmpty)
}

@Test func sfltoolNotRunIsSaidInNotRead() throws {
    let mac = try FakeMac()
    let r = mac.find(dump: .notRun("macOS asks for an admin password to list them"))
    #expect(r.notRead.count == 1)
    #expect(r.notRead.first?.contains("Login Items") == true)
    #expect(r.notRead.first?.contains("admin password") == true)
}

/// `sfltool dumpbtm`, cut down: a developer record, an app that opens at login, a daemon whose plist is also
/// in /Library/LaunchDaemons, an Apple item, and an app login item whose app is gone.
let btmDump = """
    ========================
     Records for UID 501 : 7A1B
    ========================

     ServiceManagement migrated: true
     SharedFileList migrated: true

     Items:

     #1:
                     UUID: 1
                     Name: Docker Inc
                     Type: developer (0x20)
              Disposition: [enabled, allowed, visible, notified] (0xb)
               Identifier: Docker Inc

     #2:
                     UUID: 2
                     Name: Docker
           Developer Name: Docker Inc
                     Type: app (0x2)
              Disposition: [enabled, allowed, visible, notified] (0xb)
               Identifier: 2.com.docker.docker
                      URL: file:///Applications/Docker.app/
        Bundle Identifier: com.docker.docker

     #3:
                     UUID: 3
                     Name: com.docker.vmnetd
           Developer Name: Docker Inc
                     Type: legacy daemon (0x10010)
              Disposition: [enabled, allowed, visible, notified] (0xb)
               Identifier: 16.com.docker.vmnetd
                      URL: file:///Library/LaunchDaemons/com.docker.vmnetd.plist
          Executable Path: /Library/PrivilegedHelperTools/com.docker.vmnetd

     #4:
                     UUID: 4
                     Name: Siri
                     Type: app (0x2)
              Disposition: [enabled, allowed, visible, notified] (0xb)
               Identifier: 2.com.apple.siri
                      URL: file:///System/Applications/Siri.app/

     #5:
                     UUID: 5
                     Name: Gone%20App
                     Type: app (0x2)
              Disposition: [disabled, allowed, visible, notified] (0xa)
               Identifier: 2.com.gone.app
                      URL: file:///Applications/Gone%20App.app/
    """

@Test func loginItemsFromSfltoolAreParsedAndNotCountedTwice() throws {
    let mac = try FakeMac()
    try mac.program("/Applications/Docker.app/Contents/Info.plist")
    try mac.program("/Library/PrivilegedHelperTools/com.docker.vmnetd")
    try mac.plist(
        "/Library/LaunchDaemons/com.docker.vmnetd.plist",
        ["Label": "com.docker.vmnetd", "Program": "/Library/PrivilegedHelperTools/com.docker.vmnetd", "RunAtLoad": true])
    let r = mac.find(dump: .text(btmDump))
    #expect(r.notRead.isEmpty)
    // The daemon once (from its plist), the Docker app, the gone app; not the developer record, not Siri.
    #expect(r.items.count == 3)
    let docker = try #require(r.items.first { $0.kind == .loginItem && $0.name == "Docker" })
    #expect(docker.runsAtLogin && !docker.leftover && docker.owner == "Docker" && docker.ownerApp == "/Applications/Docker.app")
    let gone = try #require(r.items.first { $0.name == "Gone App" })
    #expect(gone.leftover && gone.disabled && gone.kind == .loginItem)
    #expect(r.items.filter { $0.label == "com.docker.vmnetd" }.count == 1)
}

@Test func theParserIgnoresTextItDoesNotKnow() {
    #expect(LoginItemsParser.items("").isEmpty)
    #expect(LoginItemsParser.items("garbage\n #1:\n nothing useful").isEmpty)
}

@Test func groupsPutLeftoversFirstThenByApp() throws {
    let mac = try FakeMac()
    try mac.program("/Applications/Zoom.app/Contents/MacOS/zoom")
    try mac.program("/Applications/Zoom.app/Contents/MacOS/daemon")
    let zoom = "/Applications/Zoom.app/Contents/MacOS/"
    try mac.plist("/Library/LaunchAgents/us.zoom.a.plist", ["Label": "us.zoom.a", "Program": zoom + "zoom"])
    try mac.plist("/Library/LaunchDaemons/us.zoom.b.plist", ["Label": "us.zoom.b", "Program": zoom + "daemon"])
    // Only a program that sat inside an app is said to be left behind.
    try mac.plist("/Library/LaunchAgents/com.x.old.plist", ["Label": "com.x.old", "Program": "/Applications/X.app/Contents/MacOS/gone"])
    let groups = StartupGroup.groups(mac.find().items)
    #expect(groups.map(\.owner) == ["X", "Zoom"])
    #expect(groups.first?.leftovers == 1)
    #expect(groups.last?.items.count == 2)
}

@Test func theLineSaysWhatItDoesInPlainWords() {
    var i = StartupItem(
        id: "a", label: "com.x.a", name: "a", owner: "X", record: "/Library/LaunchAgents/com.x.a.plist", kind: .agent,
        program: "/opt/a", runsAtLogin: true, restart: .always)
    #expect(i.when == "Starts at login and keeps running")
    i.disabled = true
    #expect(i.when == "Turned off")
    i.disabled = false
    i.leftover = true
    #expect(i.note == "Left over from an app that is no longer installed: its program is gone.")
}

@Test func theAnswerAgreesInNumber() {
    func item(_ id: String, leftover: Bool) -> StartupItem {
        StartupItem(
            id: id, label: "com.\(id).a", name: id, owner: id, record: "/Library/LaunchAgents/\(id).plist", kind: .agent,
            program: "/opt/\(id)", runsAtLogin: true, programMissing: leftover, leftover: leftover)
    }
    let one = StartupAnswer.text(StartupReport(items: [item("a", leftover: true)], unreadable: [], notRead: []))
    #expect(one.hasPrefix("1 app starts by itself when your Mac starts or you log in."), "\(one)")
    #expect(one.contains("Left behind by deleted apps: a."), "\(one)")
    let two = StartupAnswer.text(
        StartupReport(items: [item("a", leftover: true), item("b", leftover: true)], unreadable: [], notRead: []))
    #expect(two.hasPrefix("2 apps start by themselves when your Mac starts or you log in."), "\(two)")
    #expect(two.contains("Left behind by deleted apps: a and b."), "\(two)")
}

@Test(arguments: [
    "what starts with my Mac", "What runs at login?", "login items", "what is running in the background at startup",
    "show me my startup items", "what launches when my mac starts",
])
func startupQuestionsAreAnsweredFromTheList(question: String) async {
    let report = StartupReport(
        items: [
            StartupItem(
                id: "a", label: "com.x.a", name: "a", owner: "X", record: "/Library/LaunchAgents/com.x.a.plist", kind: .agent,
                program: "/opt/a", runsAtLogin: true, leftover: true),
            StartupItem(
                id: "b", label: "us.zoom.b", name: "b", owner: "Zoom", record: "/Library/LaunchDaemons/us.zoom.b.plist", kind: .daemon,
                program: "/Applications/Zoom.app/b", runsAtLogin: true),
        ], unreadable: [], notRead: ["Login Items: macOS asks for an admin password to list them."])
    var context = AskContext(report: nil)
    context.startup = { @Sendable in report }
    let answer = await RuleAsker(context: context).ask(question)
    #expect(answer.next == .startup)
    #expect(answer.items.isEmpty)
    #expect(answer.text.hasPrefix("2 apps start by themselves"), "\(answer.text)")
    #expect(answer.text.contains("Left behind by deleted apps: X."))
    #expect(answer.text.contains("Starts with your Mac: Zoom."))
    // Ask itself moves nothing: it points to the screen.
    #expect(answer.items.isEmpty && answer.text.contains("Apps > Startup"))
}

@Test func withoutTheListTheAnswerPointsToMyMac() async {
    var context = AskContext(report: nil)
    context.startup = nil
    let answer = await RuleAsker(context: context).ask("login items")
    #expect(answer.next == .startup)
    #expect(answer.text.contains("Apps > Startup"))
}

// MARK: - Plain names, one row per app, and the switch

private func app(_ mac: FakeMac, _ path: String, id: String) throws {
    try mac.plist(path + "/Contents/Info.plist", ["CFBundleIdentifier": id])
}

@Test func anAgentTakesTheNameOfTheInstalledAppWhoseIdentifierStartsItsLabel() throws {
    let mac = try FakeMac()
    try app(mac, "/Applications/CleanMyMac.app", id: "com.macpaw.CleanMyMac5")
    try mac.program("/Library/PrivilegedHelperTools/com.macpaw.CleanMyMac5.Agent")
    try mac.plist(
        "/Library/LaunchDaemons/com.macpaw.CleanMyMac5.Agent.plist",
        ["Label": "com.macpaw.CleanMyMac5.Agent", "Program": "/Library/PrivilegedHelperTools/com.macpaw.CleanMyMac5.Agent"])
    let item = try #require(mac.find().items.first)
    #expect(item.shownName == "CleanMyMac")
    #expect(item.app == "/Applications/CleanMyMac.app")
}

@Test func aHelperInApplicationSupportTakesTheNameOfTheAppItBelongsTo() throws {
    let mac = try FakeMac()
    try app(mac, "/Applications/Aside.app", id: "app.aside.mac")
    try mac.program("/Users/t/Library/Application Support/Aside/AsideUpdater")
    try mac.plist(
        "/Users/t/Library/LaunchAgents/AsideUpdater.plist",
        ["Label": "AsideUpdater", "Program": "/Users/t/Library/Application Support/Aside/AsideUpdater", "StartInterval": 3600])
    #expect(try #require(mac.find().items.first).shownName == "Aside")
}

@Test func withoutAnAppTheVendorIsNamedNeverTheLabel() throws {
    let mac = try FakeMac()
    try app(mac, "/Applications/Google Chrome.app", id: "com.google.Chrome")
    try mac.program("/opt/keystone")
    try mac.plist("/Users/t/Library/LaunchAgents/k.plist", ["Label": "com.google.keystone.agent", "Program": "/opt/keystone"])
    let item = try #require(mac.find().items.first)
    // Another app of the same vendor is not guessed.
    #expect(item.app == nil)
    #expect(item.shownName == "Google")
    #expect(StartupItem.plain("CleanMyMac_5_Updater") == "CleanMyMac 5 Updater")
}

@Test func anAppFoundByIdentifierIsNotLeftOver() throws {
    let mac = try FakeMac()
    try app(mac, "/Applications/Zed.app", id: "dev.zed.Zed")
    try mac.plist("/Users/t/Library/LaunchAgents/z.plist", ["Label": "dev.zed.Zed.helper", "Program": "/gone/helper"])
    let item = try #require(mac.find().items.first)
    #expect(item.programMissing && !item.leftover)
}

@Test func itemsOfOneAppAreOneRowAndLeftoversComeFirst() {
    func item(_ id: String, app: String? = nil, kind: StartupItem.Kind = .userAgent, leftover: Bool = false) -> StartupItem {
        StartupItem(
            id: id, label: id, name: id, owner: "x", app: app, appName: app.map { ($0 as NSString).lastPathComponent }, record: id,
            kind: kind, program: nil, leftover: leftover)
    }
    let list = StartupList(
        StartupReport(
            items: [
                item("a", app: "/Applications/Zoom.app", kind: .daemon), item("b", app: "/Applications/Zoom.app"),
                StartupItem(
                    id: "c", label: "com.old.x", name: "x", owner: "Old", record: "c", kind: .userAgent, program: nil, leftover: true),
                item("d", app: "/Applications/Rectangle.app", kind: .loginItem),
            ], unreadable: [], notRead: [], protected: ["/Library/LaunchDaemons/com.jumpcloud.agent.plist"]))
    #expect(list.sections.map(\.section) == [.leftBehind, .loginItems, .background])
    #expect(list.rows.map(\.name) == ["Old", "Rectangle.app", "Zoom.app"])
    #expect(list.rows.last?.items.count == 2)
    #expect(list.rows[1].line == "Opens when you log in")
    #expect(list.rows[2].line == nil, "nothing is known of what it is for")
    #expect(list.managedLine == "1 item managed by your organization or macOS")
}

@Test func onlyTheUsersOwnPlainAgentCanBeSwitched() {
    func agent(_ record: String, label: String = "org.x.y", kind: StartupItem.Kind = .userAgent) -> StartupItem {
        StartupItem(id: record, label: label, name: "y", owner: "x", record: record, kind: kind, program: nil)
    }
    let home = "/Users/t"
    #expect(LaunchAgentSwitch.refusal(agent("/Users/t/Library/LaunchAgents/org.x.y.plist"), home: home) == nil)
    #expect(LaunchAgentSwitch.refusal(agent("/Library/LaunchAgents/org.x.y.plist", kind: .agent), home: home) != nil)
    #expect(LaunchAgentSwitch.refusal(agent("/Library/LaunchDaemons/org.x.y.plist", kind: .daemon), home: home) != nil)
    #expect(LaunchAgentSwitch.refusal(agent("/Users/t/Library/LaunchAgents/sub/org.x.y.plist"), home: home) != nil)
    #expect(LaunchAgentSwitch.refusal(agent("/Users/t/Library/LaunchAgents/../x.plist"), home: home) != nil)
    #expect(LaunchAgentSwitch.refusal(agent("/Users/t/Library/LaunchAgents/a.plist", label: "x y; rm"), home: home) != nil)
    #expect(LaunchAgentSwitch.refusal(agent("/Users/t/Library/LaunchAgents/a.plist", label: "com.apple.x"), home: home) != nil)
    #expect(LaunchAgentSwitch.refusal(agent("/Users/t/Library/LaunchAgents/a.plist", label: "-flag"), home: home) != nil)
    // A refused item runs nothing.
    let ran = LaunchAgentSwitch(
        runner: CommandRunner { _, _ in
            Issue.record("ran"); return nil
        }, uid: 501, home: home)
    #expect(ran.stop(agent("/Library/LaunchAgents/org.x.y.plist", kind: .agent)) != .done)
}

// MARK: - When an app is really gone

/// One user agent whose program sat at `program`, which is not on disk.
private func goneAgent(_ mac: FakeMac, label: String, program: String, known: Set<String> = []) throws -> StartupItem {
    try mac.plist("/Users/t/Library/LaunchAgents/\(label).plist", ["Label": label, "Program": program, "RunAtLoad": true])
    let finder = StartupFinder(
        files: DiskStartupFiles(root: mac.root.path, dump: { .notRun("not run in tests") }), home: mac.home, uid: 501,
        appIsKnown: { known.contains($0) })
    return try #require(finder.find().items.first)
}

@Test func anAppOnAnotherVolumeIsNeverGoneItMayOnlyBeUnplugged() throws {
    let mac = try FakeMac()
    let item = try goneAgent(mac, label: "com.vendor.tool.helper", program: "/Volumes/Apps/Tool.app/Contents/MacOS/helper")
    #expect(item.programMissing && !item.leftover)
}

@Test func anAppMovedElsewhereThatLaunchServicesKnowsIsNotGone() throws {
    let mac = try FakeMac()
    let item = try goneAgent(
        mac, label: "com.vendor.tool.helper", program: "/Applications/Tool.app/Contents/MacOS/helper", known: ["com.vendor.tool"])
    #expect(!item.leftover)
}

@Test func aRenamedAppOfTheSameVendorWithAnotherIdentifierIsNotGone() throws {
    let mac = try FakeMac()
    try app(mac, "/Applications/Tool Pro.app", id: "com.vendor.ToolPro")
    let item = try goneAgent(mac, label: "com.vendor.tool.helper", program: "/Applications/Tool.app/Contents/MacOS/helper")
    #expect(!item.leftover)
}

@Test func anAppInASubfolderLikeSetappIsNotGone() throws {
    let mac = try FakeMac()
    try app(mac, "/Applications/Setapp/Tool.app", id: "net.setapp.x")
    let item = try goneAgent(mac, label: "toolhelper", program: "/Applications/Tool.app/Contents/MacOS/helper")
    #expect(!item.leftover)
}

@Test(arguments: ["/Users/t/bin/script.sh", "/opt/homebrew/opt/redis/bin/redis-server"])
func aProgramOutsideAnAppIsNeverGone(program: String) throws {
    let mac = try FakeMac()
    let item = try goneAgent(mac, label: "homebrew.mxcl.redis", program: program)
    #expect(item.programMissing && !item.leftover)
}

@Test func aGoneAppWithNothingLeftOfItIsGone() throws {
    let mac = try FakeMac()
    let item = try goneAgent(mac, label: "com.vendor.tool.helper", program: "/Applications/Tool.app/Contents/MacOS/helper")
    #expect(item.leftover)
}

@Test func aBootoutThatFailsForAnotherReasonSaysItStillRuns() {
    let item = StartupItem(
        id: "a", label: "org.x.y", name: "y", owner: "org.x", record: "/Users/t/Library/LaunchAgents/org.x.y.plist", kind: .userAgent,
        program: nil)
    func control(_ bootout: Int32) -> LaunchAgentSwitch {
        LaunchAgentSwitch(
            runner: CommandRunner { argv, _ in CommandResult(status: argv[1] == "bootout" ? bootout : 0, output: "") }, uid: 501,
            home: "/Users/t")
    }
    #expect(control(0).stop(item) == .done)
    #expect(control(3).stop(item) == .done)
    #expect(control(113).stop(item) == .done)
    guard case .partly = control(5).stop(item) else {
        Issue.record("a bootout that fails for another reason must say it still runs")
        return
    }
}

@Test func aLabelSharedWithASystemItemIsNotSwitched() {
    let mine = StartupItem(
        id: "m", label: "org.x.y", name: "y", owner: "x", record: "/Users/t/Library/LaunchAgents/org.x.y.plist", kind: .userAgent,
        program: nil)
    let theirs = StartupItem(
        id: "t", label: "org.x.y", name: "y", owner: "x", record: "/Library/LaunchDaemons/org.x.y.plist", kind: .daemon, program: nil)
    #expect(LaunchAgentSwitch.collides(mine, in: [mine, theirs]))
    #expect(!LaunchAgentSwitch.collides(mine, in: [mine]))
}
