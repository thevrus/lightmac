// "Left behind by deleted apps": the orphan finder's results grouped by app, with what is offered, what is
// ticked for the user, and what stays with its reason. Fixture trees only; `pkgutil` is captured text.
import CleanKit
import Darwin
import Foundation
import Testing

@testable import Uninstall

extension OrphanReport {
    fileprivate func group(_ id: String) -> OrphanGroup? { groups.first { $0.identifier == id } }
    fileprivate func item(_ path: String) -> Leftover? { items.first { $0.path == path } }
    fileprivate func stays(_ path: String) -> String? { groups.flatMap(\.kept).first { $0.path == path }?.reason }
}

@Test func anOrphanWithStrongProofIsOfferedTickedAndGroupedByItsApp() async throws {
    let f = try Fixture()
    try f.app("/Applications/Kept.app", id: "com.kept.app")
    let container = try f.dir("~/Library/Containers/com.gone.player")
    try f.file("~/Library/Containers/com.gone.player/Data/Library/cache.db", bytes: 5000)
    let state = try f.dir("~/Library/Saved Application State/com.gone.player.savedState")
    let support = try f.dir("~/Library/Application Support/com.gone.player")
    let helper = try f.file("~/Library/Preferences/com.gone.player.helper.plist")
    try f.file("~/Library/Preferences/com.kept.app.plist")

    let report = await f.uninstaller.orphanReport()
    #expect(report.groups.map(\.identifier) == ["com.gone.player"], "one group: the helper's file goes with its app")
    let group = try #require(report.group("com.gone.player"))
    #expect(group.name == "Player")
    #expect(Set(group.items.map(\.path)) == [container, state, support, helper])
    // Only an app makes a container or a saved state: that, with no such app installed or known, is strong proof.
    for path in [container, state] {
        let item = try #require(report.item(path))
        #expect(item.preselected, "\(path)")
        #expect(item.reason.contains("com.gone.player") && item.reason.contains("not installed"))
    }
    // A folder anyone can make: offered, never ticked for the user, and it says why.
    for path in [support, helper] {
        let item = try #require(report.item(path))
        #expect(!item.preselected, "\(path)")
        #expect(item.reason.contains("so not selected"))
    }
    #expect(report.bytes == group.items.reduce(0) { $0 + $1.bytes } && report.bytes >= 5000)
    #expect(group.kept.isEmpty)
}

@Test func anAppThatWasOnlyMovedHasNoOrphans() async throws {
    let f = try Fixture()
    // Same bundle ID, now outside the Applications folders: LaunchServices still knows it there.
    let moved = try f.app("~/Tools/Moved.app", id: "com.moved.app")
    f.registered["com.moved.app"] = [moved]
    try f.dir("~/Library/Containers/com.moved.app")
    try f.dir("~/Library/Application Support/com.moved.app")
    try f.dir("~/Library/Containers/com.moved.app.helper")

    let report = await f.uninstaller.orphanReport()
    #expect(report.groups.isEmpty, "nothing offered and nothing listed: the app is still here")
}

@Test func whatCannotBeReadStaysAndIsNotOffered() async throws {
    let f = try Fixture()
    // Its size could not be read: something inside is hidden.
    let hidden = try f.dir("~/Library/Application Support/com.hidden.app")
    f.measure = { path in
        var m = Measure()
        m.bytes = 10
        m.errors = path == hidden ? 1 : 0
        return m
    }
    // A container that cannot be opened: nobody can say it holds no documents.
    let locked = try f.dir("~/Library/Containers/com.locked.app")
    chmod(locked, 0)
    defer { chmod(locked, 0o755) }

    let report = await f.uninstaller.orphanReport()
    #expect(report.items.isEmpty)
    #expect(report.stays(hidden)?.contains("could not be read") == true)
    #expect(report.stays(locked)?.contains("could not be read") == true)
}

@Test func whatARunningProgramOrABackgroundJobUsesStays() async throws {
    let f = try Fixture()
    // A program inside the folder is running.
    let engine = try f.dir("~/Library/Application Support/com.live.engine")
    f.running.append(try f.file("~/Library/Application Support/com.live.engine/bin/engined"))
    // The app runs from a place no Applications folder and no LaunchServices record names.
    let app = try f.app("~/Downloads/Live.app", id: "com.live.viewer")
    f.running.append(app + "/Contents/MacOS/bin")
    let viewer = try f.dir("~/Library/Containers/com.live.viewer")
    // Another maker's background job runs a program kept inside the folder.
    let tools = try f.dir("~/Library/Application Support/com.gone.tools")
    let program = try f.file("~/Library/Application Support/com.gone.tools/agent")
    try f.plist("~/Library/LaunchAgents/org.else.runner.plist", ["Label": "org.else.runner", "Program": program])

    let report = await f.uninstaller.orphanReport()
    #expect(report.items.isEmpty)
    #expect(report.stays(engine)?.contains("running") == true)
    #expect(report.stays(viewer)?.contains("running") == true)
    #expect(report.stays(tools)?.contains("background job") == true)
}

@Test func withNoProcessListNothingIsOffered() async throws {
    let f = try Fixture()
    let container = try f.dir("~/Library/Containers/com.gone.player")
    f.running = []

    let report = await f.uninstaller.orphanReport()
    #expect(report.items.isEmpty)
    #expect(report.stays(container)?.contains("running") == true)
}

@Test func aPackageThatStillHasAProgramHereKeepsItsFiles() async throws {
    let f = try Fixture()
    let live = try f.dir("~/Library/Application Support/com.pkgd.suite")
    let dead = try f.dir("~/Library/Application Support/com.dead.suite")
    try f.file("/usr/local/bin/pkgd")
    // The package named after the folder's identifier still has its command on this Mac.
    f.receipt("com.pkgd.suite.core", files: ["usr", "usr/local", "usr/local/bin", "usr/local/bin/pkgd"])
    // This one's program is gone: its receipt alone keeps nothing.
    f.receipt("com.dead.suite.core", files: ["usr", "usr/local", "usr/local/bin", "usr/local/bin/deadtool"])

    let report = await f.uninstaller.orphanReport()
    #expect(report.item(live) == nil)
    #expect(report.stays(live)?.contains("com.pkgd.suite.core") == true)
    #expect(report.item(dead) != nil)
}

@Test func whenReceiptsCannotBeReadNothingIsOffered() async throws {
    let f = try Fixture()
    let container = try f.dir("~/Library/Containers/com.gone.player")
    f.pkgutil = [:]

    let report = await f.uninstaller.orphanReport()
    #expect(report.items.isEmpty)
    #expect(report.stays(container)?.contains("package receipts") == true)
}

@Test func whatNeedsAPasswordOrMayBeAToolsOrSitsOnAnAbsentDiskStays() async throws {
    let f = try Fixture()
    let system = try f.dir("/Library/Application Support/com.gone.player")
    let tool = try f.dir("~/Library/Application Support/com.acme.thing-cli")
    let away = try f.dir("~/Library/Containers/com.away.app")
    f.registered["com.away.app"] = ["/Volumes/Absent Disk \(UUID().uuidString)/Away.app"]

    let report = await f.uninstaller.orphanReport()
    #expect(report.items.isEmpty)
    #expect(report.stays(system)?.contains("admin password") == true)
    #expect(report.stays(tool)?.contains("command-line tool") == true)
    #expect(report.stays(away)?.contains("not connected") == true)
}

@Test func anAppStillInTheTrashIsOfferedButNotTicked() async throws {
    let f = try Fixture()
    let trashed = try f.app("~/.Trash/Binned.app", id: "com.binned.app")
    f.registered["com.binned.app"] = [trashed]
    let container = try f.dir("~/Library/Containers/com.binned.app")

    let report = await f.uninstaller.orphanReport()
    let item = try #require(report.item(container))
    #expect(!item.preselected)
    #expect(item.reason.contains("Trash"))
}

@Test func aJobWhoseProgramIsStillHereStaysAndOneWhoseProgramIsGoneIsOffered() async throws {
    let f = try Fixture()
    let helper = try f.file("/Library/PrivilegedHelperTools/com.gone.vpn.helper")
    try f.plist("~/Library/LaunchAgents/com.gone.vpn.agent.plist", ["Label": "com.gone.vpn.agent", "Program": helper])
    try f.plist(
        "~/Library/LaunchAgents/com.gone.sync.agent.plist",
        ["Label": "com.gone.sync.agent", "Program": f.path("/Applications/Sync.app/Contents/MacOS/syncd")])

    let report = await f.uninstaller.orphanReport()
    #expect(report.item(f.path("~/Library/LaunchAgents/com.gone.vpn.agent.plist")) == nil)
    #expect(report.stays(f.path("~/Library/LaunchAgents/com.gone.vpn.agent.plist"))?.contains("still on this Mac") == true)
    #expect(report.item(f.path("~/Library/LaunchAgents/com.gone.sync.agent.plist"))?.preselected == true)
}

@Test func groupsAreNamedAfterTheDeletedApp() {
    #expect(LeftoverUninstaller.appName("com.spotify.client") == "Spotify")
    #expect(LeftoverUninstaller.appName("com.tinyspeck.slackmacgap") == "Slackmacgap")
    #expect(LeftoverUninstaller.appName("org.videolan.vlc") == "Vlc")
    #expect(LeftoverUninstaller.appName("us.zoom.xos") == "Xos")
    #expect(LeftoverUninstaller.appName("com.Acme.FooBar") == "FooBar")
    #expect(LeftoverUninstaller.appName("com.acme.app") == "Acme")
}

/// Only the installer disk image still holds the app: what the deleted app left is listed, as for any deleted app.
@Test func anInstallerImageLeftOpenDoesNotHideALeftover() async throws {
    let f = try Fixture()
    let image = try f.app("/Volumes/Gone/Gone.app", id: "com.gone.app")
    f.registered["com.gone.app"] = [image]
    let support = try f.dir("~/Library/Application Support/com.gone.app")
    try f.file("~/Library/Application Support/com.gone.app/data", bytes: 6000)

    #expect(await f.uninstaller.orphanReport().groups.isEmpty, "a writable copy is an install: nothing listed")
    f.readOnly = [f.root + "/Volumes/Gone"]
    let listed = await f.uninstaller.orphanReport().groups.flatMap(\.items).map(\.path)
    #expect(listed.contains(support), "\(listed)")

    // Run from the image, the files are its own; with no process list nobody can say it is not running.
    f.running = ["/sbin/launchd", try f.file("/Volumes/Gone/Gone.app/Contents/MacOS/Gone")]
    #expect(await f.uninstaller.orphanReport().groups.isEmpty, "running from the image: nothing listed")
    f.running = []
    #expect(await f.uninstaller.orphanReport().groups.isEmpty, "no process list: nothing listed")
}

/// The live check: the sealed system, a writable folder and a missing path are never a read-only volume.
@Test func onlyAMountedReadOnlyVolumeCountsAsOne() throws {
    #expect(!Live.readOnlyVolume("/System/Applications/Calculator.app"))
    #expect(!Live.readOnlyVolume(NSTemporaryDirectory()))
    #expect(!Live.readOnlyVolume("/Volumes/No Such Disk \(UUID().uuidString)/X.app"))
}

/// The maker's other app is still installed: a deleted app's files are listed, unticked, naming that app.
/// Its own files stay its own.
@Test func aMakersOtherAppDoesNotHideADeletedAppsLeftovers() async throws {
    let f = try Fixture()
    try f.app("/Applications/Raycast.app", id: "com.raycast.macos")
    let gone = try f.dir("~/Library/Application Support/com.raycast.agents")
    try f.file("~/Library/Application Support/com.raycast.agents/agents.db", bytes: 6000)
    let own = try f.dir("~/Library/Application Support/com.raycast.macos")
    try f.file("~/Library/Application Support/com.raycast.macos/data", bytes: 6000)

    let report = await f.uninstaller.orphanReport()
    let items = report.groups.flatMap(\.items)
    let item = try #require(items.first { $0.path == gone }, "\(items.map(\.path))")
    #expect(!item.preselected)
    #expect(item.reason.contains("also matches Raycast"), "\(item.reason)")
    #expect(!items.contains { $0.path == own } && !report.groups.flatMap(\.kept).contains { $0.path == own })
}
