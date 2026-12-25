// Optimize: what Run Maintenance finds, that it moves only through the remover, and that Fix a Problem runs only its
// fixed commands. Finding runs in temp trees; the move runs the real remover into a temp Trash folder.
// No test runs dscacheutil, mdutil, tmutil, lsregister or anything as admin: `Maintenance` is a fake here.
import CleanKit
import Foundation
import Testing

@testable import CleanExec
@testable import ClmApp

private let day: TimeInterval = 86_400

/// A home in the system temp folder.
private final class Home: @unchecked Sendable {
    let root = NSTemporaryDirectory() + "clm-optimize-" + UUID().uuidString
    var path: String { root + "/home" }
    let fm = FileManager.default
    deinit { try? fm.removeItem(atPath: root) }

    func write(_ rel: String, _ data: Data = Data(repeating: 1, count: 4096), daysOld: Double = 60) {
        let file = path + "/" + rel
        try! fm.createDirectory(atPath: (file as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try! data.write(to: URL(fileURLWithPath: file))
        age(rel, daysOld)
        age((rel as NSString).deletingLastPathComponent, daysOld)
    }
    func age(_ rel: String, _ days: Double) {
        try? fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -days * day)], ofItemAtPath: path + "/" + rel)
    }
    func there(_ rel: String) -> Bool { fm.fileExists(atPath: path + "/" + rel) }
}

@Test func savedStatesOnlyOldAndOnlyOfOtherAppsNotRunning() {
    let h = Home()
    let root = "Library/Saved Application State"
    h.write("\(root)/com.a.Old.savedState/windows.plist")
    h.write("\(root)/com.a.Open.savedState/windows.plist")
    h.write("\(root)/com.a.New.savedState/windows.plist", daysOld: 2)
    h.write("\(root)/notastate/file")
    h.write("\(root)/com.apple.Preview.savedState/windows.plist")
    // Old folder, one new file inside: still in use.
    h.write("\(root)/com.a.Mixed.savedState/a")
    h.write("\(root)/com.a.Mixed.savedState/b", daysOld: 1)
    h.age("\(root)/com.a.Mixed.savedState", 60)
    let found = Maintenance.oldSavedStates(home: h.path, running: ["com.a.Open"], now: Date()) ?? []
    #expect(found.map { ($0.path as NSString).lastPathComponent } == ["com.a.Old.savedState"])
}

@Test func mailCopiesOnlyInTheTwoDownloadFoldersAndOnlyOld() {
    let h = Home()
    h.write("Library/Mail Downloads/A1/invoice.pdf")
    h.write("Library/Mail Downloads/B2/new.pdf", daysOld: 3)
    h.write("Library/Containers/com.apple.mail/Data/Library/Mail Downloads/C3/photo.jpg")
    h.write("Library/Mail/V10/MailData/Envelope Index")
    let without = Maintenance.oldMailCopies(home: h.path, container: false, now: Date())
    #expect(without?.map(\.path) == [h.path + "/Library/Mail Downloads/A1"])
    let with = Maintenance.oldMailCopies(home: h.path, container: true, now: Date()) ?? []
    #expect(with.count == 2 && with.allSatisfy { $0.path.contains("/Mail Downloads/") })
}

/// Sets a path's modification time `days` ago; earlier than its birth, it moves the birth back too.
private func date(_ path: String, days: Double) {
    let t = time(nil) - Int(days * day)
    var times = [timeval(tv_sec: t, tv_usec: 0), timeval(tv_sec: t, tv_usec: 0)]
    utimes(path, &times)
}

/// The scan's untouched-copy test, here too: an old copy someone saved over, or saved a file beside, is not moved.
@Test func mailCopiesSomeoneEditedOrSavedBesideStay() {
    let h = Home()
    let root = h.path + "/Library/Mail Downloads"
    func copy(_ id: String) -> String {
        h.write("Library/Mail Downloads/\(id)/Invoice.pdf")
        date(root + "/\(id)/Invoice.pdf", days: 60)
        date(root + "/\(id)", days: 60)
        return root + "/" + id
    }
    _ = copy("A1")
    let edited = copy("B2")
    date(edited + "/Invoice.pdf", days: 40)
    date(edited, days: 60)
    let beside = copy("C3")
    h.write("Library/Mail Downloads/C3/Invoice signed.pdf", daysOld: 40)
    date(beside, days: 60)
    h.write("Library/Mail Downloads/loose.pdf")
    let found = Maintenance.oldMailCopies(home: h.path, container: false, now: Date())
    #expect(found?.map(\.path) == [root + "/A1"])
}

@Test func aMailFolderThatIsALinkIsNotFollowedAndOneThatCannotBeReadIsSaid() throws {
    let h = Home()
    h.write("elsewhere/A1/file.pdf")
    try h.fm.createDirectory(atPath: h.path + "/Library", withIntermediateDirectories: true)
    try h.fm.createSymbolicLink(atPath: h.path + "/Library/Mail Downloads", withDestinationPath: h.path + "/elsewhere")
    #expect(Maintenance.oldMailCopies(home: h.path, container: false, now: Date()) == [])
    try h.fm.removeItem(atPath: h.path + "/Library/Mail Downloads")
    h.write("Library/Mail Downloads/A1/file.pdf")
    chmod(h.path + "/Library/Mail Downloads", 0)
    defer { chmod(h.path + "/Library/Mail Downloads", 0o755) }
    #expect(Maintenance.oldMailCopies(home: h.path, container: false, now: Date()) == nil, "unread is not \"nothing found\"")
    #expect(Maintenance.oldSavedStates(home: h.path, running: [], now: Date()) == [], "a folder that is not there is fine")
}

@Test func onlyFinderListsThatCannotBeReadAreFound() throws {
    let h = Home()
    let base = "Library/Application Support/com.apple.sharedfilelist"
    let good = try PropertyListSerialization.data(fromPropertyList: ["items": []], format: .binary, options: 0)
    h.write("\(base)/com.apple.LSSharedFileList.FavoriteItems.sfl3", good)
    h.write("\(base)/com.apple.LSSharedFileList.RecentServers.sfl3", Data("not a list".utf8))
    h.write("\(base)/com.apple.LSSharedFileList.ApplicationRecentDocuments/com.a.app.sfl3", Data("broken, but history".utf8))
    h.write("\(base)/notes.txt", Data("not a list".utf8))
    let found = Maintenance.brokenSharedLists(home: h.path) ?? []
    #expect(found.map { ($0.path as NSString).lastPathComponent } == ["com.apple.LSSharedFileList.RecentServers.sfl3"])
}

@Test func openWithDuplicatesAreTrashedOrGoneAppsOnly() {
    let dump = """
        path:                       /Applications/Here.app (0x1a2b)
        path:   /Users/u/.Trash/Old.app (0x3c)
        path:   /Applications/Gone.app
        path:   /Volumes/Backup/Unplugged.app (0x9)
        path:   /System/Applications/Mail.app
        path:   /Applications/Gone.app (0x77)
        path:   /Users/u/Library/Something.bundle
        path:   /Library/Developer/CoreSimulator/Volumes/iOS_23A/Sim.app
        path:   /Users/u/Library/Developer/CoreSimulator/Devices/AB/data/Containers/Bundle/Application/CD/Sim.app
        path:   /private/var/folders/ab/T/AppTranslocation/X/d/Moved.app
        path:   /Applications/Locked.app
        """
    let stale = Maintenance.staleApps(dump: dump, home: "/Users/u") {
        $0 == "/Applications/Here.app" ? .there : $0 == "/Applications/Locked.app" ? .unknown : .gone
    }
    #expect(stale == ["/Users/u/.Trash/Old.app", "/Applications/Gone.app"], "simulator, translocated and unreadable stay")
}

@Test func anAppIsGoneOnlyWhenTheDiskSaysSo() throws {
    let h = Home()
    h.write("Apps/Here.app/Contents/Info.plist")
    h.write("Locked/x")
    #expect(Maintenance.presence(h.path + "/Apps/Here.app") == .there)
    #expect(Maintenance.presence(h.path + "/Apps/Gone.app") == .gone)
    chmod(h.path + "/Locked", 0)
    defer { chmod(h.path + "/Locked", 0o755) }
    #expect(Maintenance.presence(h.path + "/Locked/Hidden.app") == .unknown, "EPERM is not gone")
    #expect(Maintenance.presence(h.path + "/Nowhere/Deeper/App.app") == .unknown, "its folder is not there either")
}

@Test func onlyTimeMachineDatesOlderThanADayAreOffered() throws {
    let list = """
        Snapshots for disk /:
        com.apple.TimeMachine.2026-12-08-091500.local
        com.apple.os.update-ABCDEF0123
        com.apple.TimeMachine.2026-12-11-081500.local
        com.apple.TimeMachine.2026-12-09-091500.local
        """
    let dates = Maintenance.timeMachineDates(list)
    #expect(dates == ["2026-12-08-091500", "2026-12-11-081500", "2026-12-09-091500"], "never an OS-update snapshot")
    let now = try #require(Maintenance.date("2026-12-11-120000"))
    #expect(OptimizeModel.old(dates, now: now) == ["2026-12-08-091500", "2026-12-09-091500"])
    let later = try #require(Maintenance.date("2026-12-20-120000"))
    #expect(OptimizeModel.old(dates, now: later) == ["2026-12-08-091500", "2026-12-09-091500"], "the newest stays, however old")
    // Read as local time and as UTC: a stamp counts as old only if it is old either way.
    let stamp = "2026-12-10-120000"
    let both = try #require(Maintenance.latestReading(stamp))
    #expect(both == max(Maintenance.date(stamp)!, Maintenance.date(stamp, zone: TimeZone(identifier: "UTC")!)!))
}

@Test func aSnapshotDeleteTakesOnlyADate() {
    #expect(
        Maintenance.deleteCommand("2026-12-08-091500") == [
            "/usr/bin/osascript", "-e",
            "do shell script \"/usr/bin/tmutil deletelocalsnapshots 2026-12-08-091500\" with administrator privileges",
        ])
    for bad in ["2026-12-08-091500; rm -rf ~", "2026-12-08", "/", "\" & do shell script \"x", ""] {
        #expect(Maintenance.deleteCommand(bad) == nil, "\(bad)")
    }
}

@Test func fixAProblemRunsOnlyItsFixedCommands() {
    #expect(
        OptimizeModel.Fix.allCases.map(\.command) == [
            [
                "/usr/bin/osascript", "-e",
                "do shell script \"/usr/bin/dscacheutil -flushcache; /usr/bin/killall -HUP mDNSResponder\" with administrator privileges",
            ],
            ["/usr/bin/osascript", "-e", "do shell script \"/usr/bin/mdutil -E /\" with administrator privileges"],
            ["/usr/bin/killall", "Dock"], ["/usr/bin/killall", "Finder"], ["/usr/bin/qlmanage", "-r", "cache"],
        ])
    #expect(Maintenance.outcome(CommandResult(status: 1, output: "execution error: User canceled. (-128)")) == .cancelled)
    #expect(Maintenance.outcome(CommandResult(status: 1, output: "boom")) == .failed)
    #expect(Maintenance.outcome(nil) == .failed && Maintenance.outcome(CommandResult(status: 0, output: "")) == .done)
}

@MainActor @Test func maintenanceRunsEachTaskAndSaysWhatMoved() async throws {
    let remover = FakeRemover()
    let unregistered = Box<[String]>([])
    var tool = Maintenance.fake
    tool.unregister = { path in
        unregistered.update { $0.append(path) }; return true
    }
    var services = Services.fakes(remover: remover)
    services.maintenance = tool
    let model = OptimizeModel(services: services, removals: Removals())
    await model.run()
    #expect(model.phase == .done)
    #expect(OptimizeModel.Job.allCases.allSatisfy { model.steps[$0]?.state == .done })
    #expect(unregistered.value == [Paths.home + "/.Trash/Old Editor.app"])
    #expect(model.records.count == 2, "one removal per task that moved something")
    #expect(model.resultLine == "4 tasks finished, \(UInt64(1_220_500_000).bytesText) moved to the Trash.")
    #expect(model.canUndo)
    await model.undo()
    #expect(!model.canUndo && remover.history().allSatisfy(\.undone))
    #expect(model.resultLine == "Put back: \(itemCount(3)).")
}

@MainActor @Test func mailCopiesWaitWhileMailIsOpen() async {
    var tool = Maintenance.fake
    tool.running = { [Maintenance.mail] }
    let asked = Box(false)
    tool.mailCopies = { _ in
        asked.update { $0 = true }; return []
    }
    var services = Services.fakes()
    services.maintenance = tool
    let model = OptimizeModel(services: services, removals: Removals())
    await model.run()
    #expect(model.steps[.mailCopies]?.state == .skipped && !asked.value, "Mail’s folders are not even read")
    #expect(model.resultLine.hasPrefix("3 tasks finished, 1 skipped"))
}

@MainActor @Test func aFolderThatCannotBeReadIsSkippedNotDone() async {
    var tool = Maintenance.fake
    tool.savedStates = { _ in nil }
    var services = Services.fakes()
    services.maintenance = tool
    let model = OptimizeModel(services: services, removals: Removals())
    await model.run()
    #expect(model.steps[.savedStates]?.state == .skipped)
    #expect(model.steps[.savedStates]?.line?.contains("Full Disk Access") == true)
}

@MainActor @Test func theNetworkDiskSwitchGoesBothWays() async {
    let off = Box(false)
    var tool = Maintenance.fake
    tool.networkStores = { off.value }
    tool.setNetworkStores = { v in
        off.update { $0 = v }; return true
    }
    var services = Services.fakes()
    services.maintenance = tool
    let model = OptimizeModel(services: services, removals: Removals())
    await model.readNetworkStores()
    #expect(model.networkStoresOff == false)
    await model.setNetworkStores(off: true)
    #expect(model.networkStoresOff == true)
    await model.setNetworkStores(off: false)
    #expect(model.networkStoresOff == false && !model.networkStoresFailed)
}

@MainActor @Test func nothingFoundMovesNothing() async {
    var tool = Maintenance.fake
    tool.savedStates = { _ in [] }
    tool.mailCopies = { _ in [] }
    tool.staleOpenWith = { [] }
    var services = Services.fakes()
    services.maintenance = tool
    let model = OptimizeModel(services: services, removals: Removals())
    await model.run()
    #expect(model.records.isEmpty && !model.canUndo)
    #expect(model.resultLine == "4 tasks finished. Nothing needed to move.")
}

/// The real remover, in a temp home with its own Trash folder: what moves is what was found, and Undo puts it back.
@MainActor @Test func onDiskOldWindowStatesGoToTheTrashAndComeBack() async throws {
    let h = Home()
    h.write("Library/Saved Application State/com.a.Old.savedState/windows.plist")
    h.write("Library/Saved Application State/com.a.New.savedState/windows.plist", daysOld: 1)
    let home = h.path
    let remover = TrashRemover(
        guardian: RemovalGuard(home: home, allowed: [], uid: getuid(), openFiles: { _ in OpenFiles(held: []) }),
        mover: FolderTrash(folder: h.root + "/Trash"))
    var tool = Maintenance.fake
    tool.savedStates = { running in Maintenance.oldSavedStates(home: home, running: running, now: Date()) }
    tool.mailCopies = { _ in [] }
    tool.staleOpenWith = { [] }
    var services = Services.fakes(remover: remover)
    services.maintenance = tool
    let model = OptimizeModel(services: services, removals: Removals())
    await model.run()
    #expect(!h.there("Library/Saved Application State/com.a.Old.savedState"))
    #expect(h.there("Library/Saved Application State/com.a.New.savedState/windows.plist"))
    await model.undo()
    #expect(h.there("Library/Saved Application State/com.a.Old.savedState/windows.plist"))
}

@MainActor @Test func aSnapshotIsDeletedOnlyWhenOffered() async {
    let deleted = Box<[String]>([])
    var tool = Maintenance.fake
    tool.deleteSnapshot = { d in
        deleted.update { $0.append(d) }; return .done
    }
    var services = Services.fakes()
    services.maintenance = tool
    let model = OptimizeModel(services: services, removals: Removals())
    await model.delete(snapshot: "2026-12-08-091500")
    #expect(deleted.value.isEmpty, "nothing before the list is read")
    await model.readSnapshots()
    #expect(model.snapshots == ["2026-12-08-091500", "2026-12-09-091500"])
    await model.delete(snapshot: "2026-12-11-081500")
    await model.delete(snapshot: "2026-12-08-091500")
    #expect(deleted.value == ["2026-12-08-091500"] && model.snapshots == ["2026-12-09-091500"])
}

private final class Box<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var v: T
    init(_ v: T) { self.v = v }
    var value: T { lock.withLock { v } }
    func update(_ change: (inout T) -> Void) { lock.withLock { change(&v) } }
}
