import Darwin
import Foundation
import Testing
@testable import CleanKit

// The System Data breakdown on fixture trees and captured tool output. Never the real home.

/// `diskutil apfs list -plist`, cut down from a real Mac: the boot container with this Mac's
/// System (disk3s1), Preboot, Recovery, Update, Data (disk3s5) and VM volumes, another macOS's
/// volumes, and a second container that is not this one.
let apfsPlist = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><dict><key>Containers</key><array>
    <dict><key>ContainerReference</key><string>disk1</string><key>Volumes</key><array>
      <dict><key>DeviceIdentifier</key><string>disk1s1</string><key>Name</key><string>iSCPreboot</string>
        <key>Roles</key><array><string>Preboot</string></array><key>CapacityInUse</key><integer>6230016</integer></dict>
    </array></dict>
    <dict><key>ContainerReference</key><string>disk3</string><key>Volumes</key><array>
      <dict><key>DeviceIdentifier</key><string>disk3s1</string><key>Name</key><string>Macintosh HD</string>
        <key>Roles</key><array><string>System</string></array><key>CapacityInUse</key><integer>13760000000</integer></dict>
      <dict><key>DeviceIdentifier</key><string>disk3s2</string><key>Name</key><string>Preboot</string>
        <key>Roles</key><array><string>Preboot</string></array><key>CapacityInUse</key><integer>10180000000</integer></dict>
      <dict><key>DeviceIdentifier</key><string>disk3s3</string><key>Name</key><string>Recovery</string>
        <key>Roles</key><array><string>Recovery</string></array><key>CapacityInUse</key><integer>1980000000</integer></dict>
      <dict><key>DeviceIdentifier</key><string>disk3s4</string><key>Name</key><string>Update</string>
        <key>Roles</key><array><string>Update</string></array><key>CapacityInUse</key><integer>30000000</integer></dict>
      <dict><key>DeviceIdentifier</key><string>disk3s5</string><key>Name</key><string>Data</string>
        <key>Roles</key><array><string>Data</string></array><key>CapacityInUse</key><integer>807290000000</integer></dict>
      <dict><key>DeviceIdentifier</key><string>disk3s6</string><key>Name</key><string>VM</string>
        <key>Roles</key><array><string>VM</string></array><key>CapacityInUse</key><integer>6440000000</integer></dict>
      <dict><key>DeviceIdentifier</key><string>disk3s7</string><key>Name</key><string>Old macOS</string>
        <key>Roles</key><array><string>System</string></array><key>CapacityInUse</key><integer>12000000000</integer></dict>
      <dict><key>DeviceIdentifier</key><string>disk3s8</string><key>Name</key><string>Old macOS - Data</string>
        <key>Roles</key><array><string>Data</string></array><key>CapacityInUse</key><integer>40000000000</integer></dict>
    </array></dict>
    </array></dict></plist>
    """

private struct FakeSpaceSystem: SpaceSystem {
    var volumeSpace: VolumeSpace? = VolumeSpace(capacity: 500_000_000_000, free: 50_000_000_000, availableWithPurgeable: 60_000_000_000)
    var tmutil: CommandResult? = CommandResult(status: 0, output: "Snapshots for disk /:\n")
    var diskutil: CommandResult? = CommandResult(status: 0, output: apfsPlist)
    var names: [String: String] = [:]
    var simctl: CommandResult?
    func volume(_ path: String) -> VolumeSpace? { volumeSpace }
    func device(of path: String) -> String? { path == "/" ? "disk3s1s1" : "disk3s5" }
    func command(_ argv: [String], timeout: TimeInterval) -> CommandResult? {
        // Only the two fixed, read-only listings are ever asked for. Never sudo, never admin.
        switch argv {
        case ["tmutil", "listlocalsnapshots", "/"]: return tmutil
        case ["diskutil", "apfs", "list", "-plist"]: return diskutil
        case ["xcrun", "simctl", "runtime", "list", "-j"]: return simctl
        default:
            Issue.record("unexpected command \(argv)")
            return nil
        }
    }
    func appName(bundleID: String) -> String? { names[bundleID] }
}

private func fixture() throws -> String {
    let root = NSTemporaryDirectory() + "clm-space-" + UUID().uuidString
    try FileManager.default.createDirectory(atPath: root + "/Users/home", withIntermediateDirectories: true)
    return root
}

private func write(_ path: String, bytes: Int) throws {
    try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try Data(repeating: 7, count: bytes).write(to: URL(fileURLWithPath: path))
}

private func breakdown(_ root: String, system: FakeSpaceSystem = FakeSpaceSystem(), topN: Int = 8, cap: Int = 25_000)
    -> SystemDataBreakdown
{
    let loc = SpaceLocations(
        home: root + "/Users/home", vm: root + "/vm", libraryCaches: root + "/SharedLibrary/Caches", userTemp: nil,
        simulatorImages: root + "/SharedLibrary/Developer/CoreSimulator/Images", homebrewPrefixes: [root + "/brew"],
        sharedLibrary: root + "/SharedLibrary", applications: root + "/Applications", users: root + "/Users")
    return SystemDataBreakdown(locations: loc, system: system, folderCap: cap, homeFolderCap: cap, topN: topN)
}

// MARK: Snapshot list parser

@Test func snapshotListWithNoneIsEmpty() {
    #expect(SnapshotList.parse("Snapshots for disk /:\n").isEmpty)
    #expect(SnapshotList.parse("").isEmpty)
}

@Test func snapshotListReadsSeveralWithTheirDates() throws {
    let out = """
        Snapshots for disk /:
        com.apple.TimeMachine.2026-12-09-101112.local
        com.apple.TimeMachine.2026-12-10-091500.local
        com.bombich.ccc.12345678-ABCD.2026-12-01
        """
    let list = SnapshotList.parse(out)
    #expect(list.map(\.name).count == 3)
    let first = try #require(list[0].date)
    let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: first)
    #expect([c.year, c.month, c.day, c.hour, c.minute, c.second] == [2026, 12, 9, 10, 11, 12])
    #expect(list[1].date != nil)
    #expect(list[2].date == nil)  // not a Time Machine name: counted, never dated by guess
}

@Test func snapshotListSkipsOddLines() {
    let out = """
        Snapshots for disk /:

        Error: something went wrong:
        com.apple.TimeMachine.2026-13-40-999999.local
           com.apple.TimeMachine.2026-12-09-101112.local
        some words with spaces.here
        NOTE: This snapshot limits the minimum size of APFS Container disk3
        """
    let list = SnapshotList.parse(out)
    #expect(list.map(\.name) == ["com.apple.TimeMachine.2026-13-40-999999.local", "com.apple.TimeMachine.2026-12-09-101112.local"])
    #expect(list[0].date == nil)  // month 13: no date rather than a wrong one
    #expect(list[1].date != nil)
}

@Test func snapshotsAreCountedAndTheirSizeIsNeverGuessed() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(atPath: root) }
    var system = FakeSpaceSystem()
    let listed = "Snapshots for disk /:\ncom.apple.TimeMachine.2026-12-09-101112.local\ncom.apple.TimeMachine.2026-12-10-101112.local\n"
    system.tmutil = CommandResult(status: 0, output: listed)
    let g = breakdown(root, system: system).group(.snapshots)
    #expect(g.title.hasSuffix("(2)"))
    #expect(g.size == .unreadable("size not readable without admin"))
    #expect(g.entries.count == 2 && g.entries.allSatisfy { $0.size.known == nil })
    // No snapshots: zero, said plainly. A tool that did not answer: unreadable, not zero.
    #expect(breakdown(root).group(.snapshots).size == .bytes(0, partial: false))
    system.tmutil = nil
    #expect(breakdown(root, system: system).group(.snapshots).size == .unreadable("tmutil did not answer"))
}

// MARK: Sizes

@Test func sparseDiskFileShowsLengthAndRealUse() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let raw = root + "/Users/home/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"
    try write(raw, bytes: 64 * 1024)
    // Make it 10 GB long without writing the blocks: a sparse file, like Docker.raw.
    let fd = open(raw, O_WRONLY)
    #expect(ftruncate(fd, 10_000_000_000) == 0)
    close(fd)
    let g = breakdown(root).group(.docker)
    let e = try #require(g.entries.first)
    #expect(e.logical == 10_000_000_000)
    let onDisk = try #require(e.size.known)
    #expect(onDisk >= 64 * 1024 && onDisk < 1_000_000)
    #expect(g.size.known == onDisk)  // the group counts what is really used, not the length
    #expect(!g.next.opensScreen)  // pruned inside Docker; the file itself is never offered
    // Docker's container is not counted again under app containers.
    let containers = breakdown(root).group(.containers)
    #expect(!containers.entries.contains { $0.path.contains("com.docker.docker") })
}

@Test func topChildrenShowsTheBiggestAndFoldsTheRest() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let caches = root + "/Users/home/Library/Caches"
    for (i, kb) in [400, 300, 200, 100, 50].enumerated() { try write(caches + "/app\(i)/data.bin", bytes: kb * 1024) }
    try write(caches + "/Homebrew/downloads/x.bottle", bytes: 500 * 1024)  // counted under Homebrew, not here
    let g = breakdown(root, topN: 2).group(.caches)
    #expect(g.entries.map(\.name) == ["app0", "app1", "3 more"])
    let total = try #require(g.size.known)
    #expect(total == g.entries.compactMap(\.size.known).reduce(0, +))
    #expect(total >= 1_050 * 1024 && total < 1_400 * 1024)
    #expect(g.next == .clean)
    #expect(breakdown(root).group(.homebrew).entries.contains { $0.name == "Homebrew downloads" })
}

@Test func containersAreNamedByTheirApp() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(atPath: root) }
    try write(root + "/Users/home/Library/Containers/com.example.notes/Data/a.bin", bytes: 8192)
    try write(root + "/Users/home/Library/Group Containers/ABCDE12345.com.example.office/b.bin", bytes: 8192)
    try write(root + "/Users/home/Library/Containers/com.unknown.thing/c.bin", bytes: 8192)
    var system = FakeSpaceSystem()
    system.names = ["com.example.notes": "Notes Pro", "com.example.office": "Office"]
    let names = Set(breakdown(root, system: system).group(.containers).entries.map(\.name))
    #expect(names == ["Notes Pro (com.example.notes)", "Office (ABCDE12345.com.example.office)", "com.unknown.thing"])
}

@Test func unreadableRootIsShownAsUnreadableNotZero() throws {
    let root = try fixture()
    defer {
        chmod(root + "/Users/home/Library/Containers", 0o755)
        chmod(root + "/Users/home/Library/Application Support/Locked", 0o755)
        try? FileManager.default.removeItem(atPath: root)
    }
    try write(root + "/Users/home/Library/Containers/com.example.app/a.bin", bytes: 8192)
    #expect(chmod(root + "/Users/home/Library/Containers", 0o000) == 0)
    let g = breakdown(root).group(.containers)
    #expect(g.size == .unreadable("needs Full Disk Access or admin"))
    #expect(g.entries.first?.size == .unreadable("needs Full Disk Access or admin"))

    // One locked folder among readable ones: listed as unreadable, the total marked partly read.
    try write(root + "/Users/home/Library/Application Support/Open/a.bin", bytes: 2 << 20)
    try write(root + "/Users/home/Library/Application Support/Locked/b.bin", bytes: 8192)
    #expect(chmod(root + "/Users/home/Library/Application Support/Locked", 0o000) == 0)
    let support = breakdown(root, topN: 0).group(.appSupport)
    // Its own line even when the readable ones are folded into "more".
    #expect(support.entries.first { $0.name == "Locked" }?.size == .unreadable("needs Full Disk Access or admin"))
    #expect(support.size.isPartial)
    #expect((support.size.known ?? 0) >= 2 << 20)
}

@Test func somethingReadAndSomethingBlockedIsPartlyReadableWithWhatWasRead() throws {
    let root = try fixture()
    let data = root + "/Users/home/Library/Caches/com.example.private/Data"
    let empty = root + "/Users/home/Library/Caches/com.example.empty/Data"
    defer {
        chmod(data, 0o755)
        chmod(empty, 0o755)
        try? FileManager.default.removeItem(atPath: root)
    }
    try write(data + "/a.bin", bytes: 8192)
    // A small real cache beside the blocked folder: never called unreadable because it is small.
    try write(root + "/Users/home/Library/Caches/com.example.private/small.cache", bytes: 600)
    try write(empty + "/b.bin", bytes: 8192)
    // macOS privacy on another app's container looks like this: the folder lists, its inside does not.
    #expect(chmod(data, 0o000) == 0)
    #expect(chmod(empty, 0o000) == 0)
    let g = breakdown(root).group(.caches)
    let partly = try #require(g.entries.first { $0.name == "com.example.private" }?.size)
    guard case .partlyReadable(let read) = partly else { Issue.record("expected partly readable, got \(partly)"); return }
    #expect(read >= 600 && read < 8192)
    // Nothing read at all: unreadable.
    #expect(g.entries.first { $0.name == "com.example.empty" }?.size == .unreadable("needs Full Disk Access or admin"))
    guard case .partlyReadable = g.size else { Issue.record("group should be partly readable, got \(g.size)"); return }
    #expect(g.unreadableFolders == 2)
}

@Test func aFolderOverTheLimitIsPartlyMeasured() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let deep = root + "/Users/home/Library/Developer/Xcode/DerivedData"
    for i in 0..<30 { try write(deep + "/p\(i)/Build/x.o", bytes: 4096) }
    let capped = breakdown(root, cap: 5).group(.developer)
    #expect(capped.size.isPartial)
    let full = breakdown(root).group(.developer)
    #expect(!full.size.isPartial)
    #expect((capped.size.known ?? 0) < (full.size.known ?? 0))
}

// MARK: Simulator runtimes

private let simctlRuntimes = """
    {"AAA": {"identifier": "AAA", "sizeBytes": 8494282293, "path": "/System/Library/AssetsV2/x/AssetData/a.dmg",
             "runtimeBundlePath": "/Library/Developer/CoreSimulator/Volumes/iOS_1/Profiles/Runtimes/iOS 26.5.simruntime"},
     "BBB": {"identifier": "BBB", "sizeBytes": 3000000000, "path": "/System/Library/AssetsV2/y/AssetData/b.dmg",
             "runtimeBundlePath": "/x/watchOS 12.0.simruntime"},
     "CCC": {"identifier": "CCC", "sizeBytes": 9000000000, "path": "@ROOT@/Applications/Xcode.app/Contents/Runtime.dmg"},
     "DDD": {"identifier": "DDD", "path": "/System/Library/AssetsV2/z.dmg"}}
    """

@Test func simulatorRuntimesAreListedWithTheirSizesAndNothingIsOfferedToRemove() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(atPath: root) }
    try FileManager.default.createDirectory(atPath: root + "/SharedLibrary/Developer/CoreSimulator", withIntermediateDirectories: true)
    let json = simctlRuntimes.replacingOccurrences(of: "@ROOT@", with: root)
    let b = breakdown(root, system: FakeSpaceSystem(simctl: CommandResult(status: 0, output: json)))
    let g = b.group(.developer)
    let rows = g.entries.filter { $0.name.hasSuffix("simulator runtime") }
    // Biggest first; the one bundled with Xcode and the one without a size are left out.
    #expect(rows.map(\.name) == ["iOS 26.5 simulator runtime", "watchOS 12.0 simulator runtime"])
    #expect(rows.map(\.size) == [.bytes(8_494_282_293, partial: false), .bytes(3_000_000_000, partial: false)])
    #expect(g.size.known == 11_494_282_293)
    // Not a path: nothing here can be moved to the Trash.
    #expect(rows.allSatisfy { $0.path.hasPrefix("simruntime:") })
}

@Test func noXcodeOrAnUnreadableAnswerShowsNoSimulatorRuntimes() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(atPath: root) }
    try FileManager.default.createDirectory(atPath: root + "/SharedLibrary/Developer/CoreSimulator", withIntermediateDirectories: true)
    for answer in [nil, CommandResult(status: 72, output: "xcrun: error"), CommandResult(status: 0, output: "not json")] {
        let g = breakdown(root, system: FakeSpaceSystem(simctl: answer)).group(.developer)
        #expect(!g.entries.contains { $0.name.hasSuffix("simulator runtime") })
        #expect(g.size == .absent)
    }
}

@Test func missingGroupsAreAbsentAndLeftOut() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let b = breakdown(root)
    #expect(b.group(.docker).size == .absent)
    #expect(b.group(.aiModels).size == .absent)
    let report = SystemDataBreakdown.report(volume: nil, groups: [b.group(.docker), b.group(.mail)], scanItems: [], seconds: 0)
    #expect(report.groups.isEmpty)
}

// MARK: Your data and the remainder

@Test func yourDataNeverCarriesACleanButton() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(atPath: root) }
    try write(root + "/Users/home/Library/Mail/V10/a.emlx", bytes: 8192)
    try write(root + "/Users/home/Library/Messages/Attachments/b.heic", bytes: 8192)
    try write(root + "/Users/home/Library/Application Support/MobileSync/Backup/x/Manifest.db", bytes: 8192)
    let b = breakdown(root)
    for kind in SpaceKind.allCases where kind.isYourData {
        let g = b.group(kind)
        #expect(!g.next.opensScreen, "\(kind)")
        guard case .yourData = g.next else { Issue.record("\(kind) is not marked as your data"); continue }
    }
    // Even when a caller asks for a button, your data does not get one.
    let forced = SpaceGroup(kind: .mail, title: "Mail", what: "", growsBack: "", next: .clean, size: .bytes(1, partial: false))
    #expect(!forced.next.opensScreen)
    // The backups are not counted twice under Application Support.
    #expect(!b.group(.appSupport).entries.contains { $0.name == "MobileSync" })
    // Local AI models are never offered for cleaning either.
    let manual: [SpaceKind] = [.aiModels, .docker, .snapshots, .vm, .systemCaches]
    #expect(!manual.map { b.group($0).next.opensScreen }.contains(true))
}

@Test func theRemainderIsNeverNegative() {
    let g = SpaceGroup(kind: .caches, title: "", what: "", growsBack: "", next: .clean, size: .bytes(900, partial: false))
    #expect(SpaceMath.notExplained(used: 1000, groups: [g], fromLastScan: 50) == 50)
    #expect(SpaceMath.notExplained(used: 1000, groups: [g], fromLastScan: 500) == 0)
    #expect(SpaceMath.notExplained(used: 0, groups: [g], fromLastScan: 0) == 0)
    // Unreadable parts explain nothing: they are not guessed.
    let u = SpaceGroup(kind: .snapshots, title: "", what: "", growsBack: "", next: .manual(""), size: .unreadable("x"))
    #expect(SpaceMath.notExplained(used: 1000, groups: [u], fromLastScan: 0) == 1000)
}

@Test func lastScanItemsInsideAGroupAreNotCountedTwice() {
    let items: [(path: String, bytes: UInt64)] = [
        ("/h/Library/Caches/com.app", 100),  // inside a group root
        ("/h/Projects/a/node_modules", 40),
        ("/h/Projects/a/node_modules/x", 5),  // nested in an item already counted
        ("/h", 9999),  // holds a group root: would count the group again
        ("brew://cleanup", 70),  // not a path
    ]
    #expect(SpaceMath.outside(items, roots: ["/h/Library/Caches"]) == 40)
}

@Test func theReportSortsBiggestFirstAndSumsTheRemainder() {
    let a = SpaceGroup(kind: .caches, title: "", what: "", growsBack: "", next: .clean, size: .bytes(100, partial: false), roots: ["/h/C"])
    let b = SpaceGroup(kind: .docker, title: "", what: "", growsBack: "", next: .manual(""), size: .bytes(300, partial: false))
    let v = VolumeSpace(capacity: 2000, free: 1000, availableWithPurgeable: 1200)
    let r = SystemDataBreakdown.report(volume: v, groups: [a, b], scanItems: [("/h/X", 50), ("/h/C/y", 10)], seconds: 1)
    #expect(r.groups.map(\.kind) == [.docker, .caches])
    #expect(r.fromLastScan == 50)
    #expect(r.notExplained == 1000 - 400 - 50)
    #expect(v.purgeable == 200 && v.used == 1000)
}

@Test func theWholeBreakdownRunsAndReportsEachGroupOnce() async throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(atPath: root) }
    try write(root + "/Users/home/Library/Caches/app/a.bin", bytes: 8192)
    try write(root + "/vm/sleepimage", bytes: 8192)
    try write(root + "/brew/Cellar/wget/1.0/bin/wget", bytes: 8192)
    final class Seen: @unchecked Sendable {
        let lock = NSLock()
        var kinds: [SpaceKind] = []
        var volumeFirst = false
        var doneAfter: Int?
    }
    let seen = Seen()
    let report = await breakdown(root).run { p in
        seen.lock.lock()
        defer { seen.lock.unlock() }
        switch p {
        case .volume: seen.volumeFirst = seen.kinds.isEmpty
        case .group(let g): seen.kinds.append(g.kind)
        case .systemDataDone: seen.doneAfter = seen.kinds.count
        }
    }
    #expect(seen.volumeFirst)
    // "System Data done" comes once every System Data group is told and before any of the rest of the disk.
    let done = try #require(seen.doneAfter)
    #expect(seen.kinds.prefix(done).allSatisfy(\.isSystemData) && seen.kinds.dropFirst(done).allSatisfy { !$0.isSystemData })
    #expect(done == report.systemData.count)
    #expect(Set(seen.kinds) == Set(report.groups.map(\.kind)))
    #expect(seen.kinds.count == report.groups.count)
    #expect(Set(report.groups.map(\.kind)).isSuperset(of: [.caches, .vm, .homebrew, .snapshots]))
    #expect(report.notExplained != nil)
}

// MARK: Ask

@Test func askAnswersSystemDataFromTheBreakdown() async {
    let gb: UInt64 = 1_000_000_000
    let groups = [
        SpaceGroup(
            kind: .docker, title: "Docker and Linux VMs", what: "", growsBack: "", next: .manual("prune"),
            size: .bytes(38 * gb, partial: false)),
        SpaceGroup(
            kind: .snapshots, title: "Local Time Machine snapshots (3)", what: "", growsBack: "", next: .manual(""),
            size: .unreadable("size not readable without admin")),
    ]
    let report = SystemDataBreakdown.report(
        volume: VolumeSpace(capacity: 100 * gb, free: 10 * gb, availableWithPurgeable: 15 * gb), groups: groups, scanItems: [], seconds: 1)
    var context = AskContext(report: nil)
    context.space = { report }
    let answer = await RuleAsker(context: context).ask("why is system data so big")
    #expect(answer.next == .systemData)
    #expect(answer.items.isEmpty)  // report only: nothing to tick
    #expect(answer.text.contains("Docker and Linux VMs 38"))
    #expect(answer.text.contains("size not readable without admin"))
    #expect(answer.text.contains("purgeable"))
    #expect(answer.text.contains("not explained yet"))
    // Without a breakdown it points to the screen instead of guessing.
    let none = await RuleAsker(context: AskContext(report: nil)).ask("where did my space go")
    #expect(none.text.contains("Analyze > System Data") && none.next == .systemData)
}

// MARK: Copies shared between folders

/// Documents and Downloads with a clone pair and a hard-link pair across them, and a clone whose
/// other half is outside both.
private func sharedTree(_ root: String) throws -> (docs: String, downloads: String, outside: String) {
    let h = root + "/Users/home"
    let docs = h + "/Documents", downloads = h + "/Downloads", outside = root + "/elsewhere"
    try write(docs + "/movie.mov", bytes: 3 << 20)
    try write(docs + "/linked.bin", bytes: 2 << 20)
    try write(outside + "/original.bin", bytes: 1 << 20)
    try write(downloads + "/own.bin", bytes: 64 * 1024)
    #expect(clonefile(docs + "/movie.mov", downloads + "/movie copy.mov", 0) == 0, "the temp folder must be on APFS")
    #expect(link(docs + "/linked.bin", downloads + "/linked.bin") == 0)
    #expect(clonefile(outside + "/original.bin", docs + "/clone-of-outside.bin", 0) == 0)
    return (docs, downloads, outside)
}

@Test func copiesSharedAcrossRootsAreCountedOnce() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let t = try sharedTree(root)
    let walk = Walker.measure([t.docs, t.downloads], folderCap: .max)
    let rows = walk.roots.reduce(UInt64(0)) { $0 + $1.measure.bytes }
    // The clone (3 MB) and the hard link (2 MB) are each counted once, in `shared`, not in either row.
    #expect(walk.shared >= (5 << 20) && walk.shared < (5 << 20) + 64 * 1024)
    // The clone whose other half is outside the walk is in neither the rows nor `shared`.
    #expect(rows + walk.shared < (5 << 20) + (1 << 20))
    // Together they are what one walk of both folders' parent finds for the same files.
    let parent = Walker.measure(root + "/Users/home")
    #expect(rows + walk.shared == parent.bytes)
}

@Test func theBreakdownShowsSharedCopiesOnOneRow() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(atPath: root) }
    _ = try sharedTree(root)
    let files = breakdown(root).group(.yourFiles)
    let shared = try #require(files.entries.first { $0.name == SystemDataBreakdown.sharedRow })
    #expect((shared.size.known ?? 0) >= 5 << 20)
    // The home's groups add up to one walk of the home, shared copies included once.
    #expect(files.size.known == Walker.measure(root + "/Users/home").bytes)
}

@Test func theOldMeasuresAreUnchanged() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let t = try sharedTree(root)
    // Figures from before the capped measure existed, for this exact tree: clones and links across
    // roots are freed only together, and `measure` of one folder counts what is whole inside it.
    let docs = Walker.measure(t.docs)
    let downloads = Walker.measure(t.downloads)
    let home = Walker.measure(root + "/Users/home")
    let joint = Walker.measureTogether([t.docs, t.downloads])
    let seen = [
        docs.bytes, docs.files, downloads.bytes, downloads.files, home.bytes, joint.freed, joint.onDisk, joint.duBytes,
        joint.each[0].bytes, joint.each[1].bytes, joint.onDiskEach[0], joint.onDiskEach[1],
    ]
    #expect(seen == oldMeasures, "\(seen)")
}

/// What `measure` and `measureTogether` returned for `sharedTree` before copies shared across roots were counted.
/// Recorded on 1ef060b, whose default-cap path is the walk of main (the cap check is skipped at `.max`).
private let oldMeasures: [UInt64] = [0, 3, 65536, 3, 5_308_416, 5_308_416, 6_356_992, 9_502_720, 0, 65536, 6_291_456, 5_308_416]

// MARK: The rest of the disk

@Test func apfsListSplitsThisMacsVolumes() throws {
    let list = try #require(ApfsList.parse(apfsPlist))
    #expect(list.count == 2)
    let split = try #require(ApfsList.split(list, dataDevice: "disk3s5", rootDevice: "disk3s1s1"))
    #expect(split.macOS.map(\.device) == ["disk3s1", "disk3s2", "disk3s3", "disk3s4"])
    #expect(split.vm?.used == 6_440_000_000)
    #expect(split.data?.used == 807_290_000_000)
    // Another macOS in the same container is another volume, never "macOS itself".
    #expect(split.others.map(\.name) == ["Old macOS", "Old macOS - Data"])
    // Garbage or a data volume that is not listed: nothing, never a guess.
    #expect(ApfsList.parse("not a plist") == nil)
    #expect(ApfsList.split(list, dataDevice: "disk9s9", rootDevice: nil) == nil)
}

@Test func macOSAndVMComeFromTheVolumesOrSayNotReadable() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let b = breakdown(root)
    let mac = b.group(.macOS)
    #expect(mac.size == .bytes(13_760_000_000 + 10_180_000_000 + 1_980_000_000 + 30_000_000, partial: false))
    #expect(mac.entries.first?.name == "System (sealed, read-only)")
    #expect(b.group(.vm).size == .bytes(6_440_000_000, partial: false))
    #expect(b.group(.otherVolumes).size == .bytes(52_000_000_000, partial: false))
    var system = FakeSpaceSystem()
    system.diskutil = nil
    let blind = breakdown(root, system: system)
    // No estimate: said not readable, so it stays in the remainder.
    #expect(blind.group(.macOS).size == .unreadable("not readable"))
    #expect(blind.group(.otherVolumes).size == .unreadable("not readable"))
}

@Test func yourFilesCoverTheHomeFolderOnceAndNeverOfferCleaning() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let h = root + "/Users/home"
    try write(h + "/Documents/report.pages", bytes: 300 * 1024)
    try write(h + "/Downloads/installer.dmg", bytes: 200 * 1024)
    try write(h + "/Pictures/Photos Library.photoslibrary/originals/a.heic", bytes: 400 * 1024)
    try write(h + "/Pictures/wallpaper.jpg", bytes: 10 * 1024)
    try write(h + "/.cache/huggingface/hub/model.bin", bytes: 500 * 1024)  // a local AI model: its own group
    try write(h + "/.cache/huggingface/token", bytes: 100)  // the rest of that folder: your files
    try write(h + "/.Trash/old.txt", bytes: 50 * 1024)
    try write(h + "/Library/Caches/app/x.bin", bytes: 70 * 1024)
    try write(h + "/Library/Preferences/com.example.plist", bytes: 8 * 1024)
    try write(h + "/Library/Mobile Documents/com~apple~CloudDocs/notes.txt", bytes: 60 * 1024)
    // A clone and a hard link across two home folders: counted once, not zero times.
    try write(h + "/Documents/video.mov", bytes: 1 << 20)
    #expect(clonefile(h + "/Documents/video.mov", h + "/Downloads/video copy.mov", 0) == 0)
    #expect(link(h + "/Documents/report.pages", h + "/Downloads/report.pages") == 0)
    let b = breakdown(root)
    let files = b.group(.yourFiles)
    let names = Set(files.entries.map(\.name))
    #expect(names == ["Documents", "Downloads", "Pictures", "Photos library", ".cache", SystemDataBreakdown.sharedRow])
    #expect((files.entries.first { $0.name == SystemDataBreakdown.sharedRow }?.size.known ?? 0) >= (1 << 20) + 300 * 1024)
    let pictures = try #require(files.entries.first { $0.name == "Pictures" }?.size.known)
    #expect(pictures >= 10 * 1024 && pictures < 400 * 1024)  // the Photos library is its own line, not in Pictures too
    #expect(!files.next.opensScreen)
    guard case .yourData = files.next else { Issue.record("your files must be your data"); return }
    #expect(b.group(.iCloud).size.known ?? 0 >= 60 * 1024 && !b.group(.iCloud).next.opensScreen)
    #expect((b.group(.trash).size.known ?? 0) >= 50 * 1024 && !b.group(.trash).next.opensScreen)
    #expect(b.group(.library).entries.map(\.name) == ["Preferences"])
    // Every byte of the home folder is in exactly one group: together they add up to the whole of it.
    let outsideHome: [SpaceKind] = [.macOS, .vm, .otherVolumes, .otherUsers, .sharedLibrary, .systemCaches, .snapshots]
    let inHome = SpaceKind.allCases.filter { !outsideHome.contains($0) }.reduce(UInt64(0)) { $0 + (b.group($1).size.known ?? 0) }
    #expect(inHome == Walker.measure(h).bytes)
}

@Test func othersListsWhatNoGroupCovers() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let h = root + "/Users/home"
    for p in ["/a/b/c/named/x", "/a/b/c/other/y", "/a/b/side/z", "/top/w"] { try write(h + p, bytes: 10) }
    let others = SystemDataBreakdown.others(under: h, named: [h + "/a/b/c/named"]).map { String($0.dropFirst(h.count)) }
    #expect(Set(others) == ["/a/b/c/other", "/a/b/side", "/top"])
}

@Test func theRemainderWithTheRestOfTheDiskIsSmallAndNeverNegative() {
    let gb: UInt64 = 1_000_000_000
    func g(_ k: SpaceKind, _ b: UInt64) -> SpaceGroup {
        SpaceGroup(kind: k, title: "", what: "", growsBack: "", next: .manual(""), size: .bytes(b * gb, partial: false))
    }
    let v = VolumeSpace(capacity: 1000 * gb, free: 200 * gb, availableWithPurgeable: 200 * gb)
    let r = SystemDataBreakdown.report(
        volume: v, groups: [g(.caches, 30), g(.macOS, 26), g(.apps, 40), g(.yourFiles, 650), g(.trash, 4)], scanItems: [], seconds: 1)
    #expect(r.notExplained == 50 * gb)
    #expect(r.systemData.map(\.kind) == [.caches])
    #expect(Set(r.rest.map(\.kind)) == [.macOS, .apps, .yourFiles, .trash])
    // Overlaps can add up to more than used: zero, never negative.
    let over = SystemDataBreakdown.report(volume: v, groups: [g(.yourFiles, 900)], scanItems: [("/x", 10 * gb)], seconds: 1)
    #expect(over.notExplained == 0)
}

@Test func theUnreadableCountAddsUpEveryBlockedFolder() {
    let blocked = SpaceGroup(
        kind: .containers, title: "", what: "", growsBack: "", next: .uninstall, size: .partlyReadable(10),
        entries: [SpaceEntry(name: "512 folders not readable", path: "x", size: .unreadable("needs Full Disk Access or admin"))],
        unreadableFolders: 512)
    let mail = SpaceGroup(
        kind: .mail, title: "", what: "", growsBack: "", next: .yourData(""), size: .unreadable("needs Full Disk Access or admin"),
        entries: [SpaceEntry(name: "Mail", path: "m", size: .unreadable("needs Full Disk Access or admin"))])
    let fine = SpaceGroup(kind: .caches, title: "", what: "", growsBack: "", next: .clean, size: .bytes(5, partial: true))
    let r = SystemDataBreakdown.report(volume: nil, groups: [blocked, mail, fine], scanItems: [], seconds: 0)
    #expect(r.unreadableFolders == 513)
    #expect(SystemDataBreakdown.report(volume: nil, groups: [fine], scanItems: [], seconds: 0).unreadableFolders == 0)
}

// MARK: Round 3 review

@Test func aVolumeWithoutASizeIsNotReadableNeverZero() throws {
    // diskutil left out CapacityInUse for the System and VM volumes.
    let plist = apfsPlist.replacingOccurrences(
        of: "<key>Roles</key><array><string>System</string></array><key>CapacityInUse</key><integer>13760000000</integer>",
        with: "<key>Roles</key><array><string>System</string></array>"
    ).replacingOccurrences(
        of: "<key>Roles</key><array><string>VM</string></array><key>CapacityInUse</key><integer>6440000000</integer>",
        with: "<key>Roles</key><array><string>VM</string></array>")
    #expect(plist != apfsPlist)
    let root = try fixture()
    defer { try? FileManager.default.removeItem(atPath: root) }
    var system = FakeSpaceSystem()
    system.diskutil = CommandResult(status: 0, output: plist)
    let b = breakdown(root, system: system)
    let mac = b.group(.macOS)
    let sealed = try #require(mac.entries.first { $0.name == "System (sealed, read-only)" })
    #expect(sealed.size.isBlocked && sealed.size.known == nil)
    // The other macOS volumes still count; the total says it is partly readable, never a plain sum.
    #expect(mac.size == .partlyReadable(10_180_000_000 + 1_980_000_000 + 30_000_000))
    #expect(b.group(.vm).size.isBlocked && b.group(.vm).size != .bytes(0, partial: false))
}

@Test func theICloudRowIsNamedForEverythingItMeasures() throws {
    let root = try fixture()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let h = root + "/Users/home"
    try write(h + "/Library/Mobile Documents/com~apple~CloudDocs/notes.txt", bytes: 60 * 1024)
    try write(h + "/Library/Mobile Documents/com~apple~Pages/Documents/draft.pages", bytes: 40 * 1024)
    let b = breakdown(root)
    let icloud = b.group(.iCloud)
    // It measures all of Mobile Documents (iCloud Drive and apps' iCloud folders), so it is named for all of it.
    #expect(icloud.title == "iCloud files kept on this Mac")
    #expect((icloud.size.known ?? 0) >= 100 * 1024)
    #expect(!b.group(.library).entries.contains { $0.name == "Mobile Documents" })
}

@Test func theRemainderSaysItsThreePartsWithNumbers() {
    let blocked = SpaceGroup(
        kind: .containers, title: "", what: "", growsBack: "", next: .uninstall, size: .partlyReadable(4), unreadableFolders: 571)
    let capped = SpaceGroup(
        kind: .developer, title: "", what: "", growsBack: "", next: .clean, size: .bytes(9, partial: true),
        entries: [
            SpaceEntry(name: "DerivedData", path: "/d", size: .bytes(5, partial: true)),
            SpaceEntry(name: "Simulators", path: "/s", size: .bytes(4, partial: true)),
        ])
    let snaps = SpaceGroup(
        kind: .snapshots, title: "", what: "", growsBack: "", next: .manual(""), size: .unreadable("size not readable without admin"),
        entries: [
            SpaceEntry(name: "a", path: "snapshot:a", size: .unreadable("x")),
            SpaceEntry(name: "b", path: "snapshot:b", size: .unreadable("x")),
        ], unreadableFolders: 0)
    let r = SystemDataBreakdown.report(volume: nil, groups: [blocked, capped, snaps], scanItems: [], seconds: 0)
    #expect(r.unreadableFolders == 571 && r.cappedFolders == 2 && r.snapshotCount == 2)
    let without = SpaceWords.remainder(r, fullDiskAccess: false)
    #expect(without.contains("571 folders that could not be read"))
    #expect(without.contains("with Full Disk Access, LightMac can measure these too"))
    #expect(without.contains("2 folders marked \"or more\""))
    #expect(without.contains("2 local snapshots"))
    #expect(without.contains("counted in neither"))
    let with = SpaceWords.remainder(r, fullDiskAccess: true)
    #expect(!with.contains("with Full Disk Access") && with.contains("571 folders"))
}

@Test func aSystemDataOnlyReportSaysTheRestIsStillBeingMeasured() {
    let caches = SpaceGroup(
        kind: .caches, title: "App caches", what: "", growsBack: "", next: .clean, size: .bytes(12_000_000_000, partial: false))
    let r = SystemDataBreakdown.report(
        volume: VolumeSpace(capacity: 100_000_000_000, free: 10_000_000_000, availableWithPurgeable: 10_000_000_000),
        groups: [caches], scanItems: [], seconds: 0, complete: false)
    #expect(!r.complete && r.notExplained == nil)  // no remainder from half the groups
    let text = SpaceAnswer.text(r)
    #expect(text.contains("App caches"))
    #expect(text.contains("still being measured"))
    #expect(!text.contains("not explained"))
}
