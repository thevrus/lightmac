// Review fixes for "Left behind by deleted apps": what an app that still exists or runs somewhere holds is
// never offered, and only an exact single bundle ID with nothing else known about it starts ticked.
// Fixture trees and fakes only: no real process list, Spotlight index, LaunchServices or `pkgutil`.
import CleanKit
import Darwin
import Foundation
import Testing

@testable import Uninstall

extension OrphanReport {
    fileprivate func item(_ path: String) -> Leftover? { items.first { $0.path == path } }
    fileprivate func stays(_ path: String) -> String? { groups.flatMap(\.kept).first { $0.path == path }?.reason }
}

@Test func aRunningAppWithItsInfoPlistAtTheBundleRootHoldsItsFiles() async throws {
    let f = try Fixture()
    // An iOS-layout bundle (a simulator build, an iPad app): `Info.plist` right inside, no `Contents`.
    try f.plist("~/Sims/Pet.app/Info.plist", ["CFBundleIdentifier": "com.pet.app.staging", "CFBundleName": "Pet"])
    f.running.append(try f.file("~/Sims/Pet.app/Pet"))
    let scripts = try f.dir("~/Library/Application Scripts/com.pet.app.staging")
    let container = try f.dir("~/Library/Containers/com.pet.app.staging")
    let state = try f.dir("~/Library/Saved Application State/com.pet.app.staging.savedState")
    let widget = try f.dir("~/Library/Application Scripts/com.pet.app.staging.widget")
    // The same maker's other files: the running app's maker rule holds them too.
    let sibling = try f.dir("~/Library/Application Support/com.pet.tools")

    let report = await f.uninstaller.orphanReport()
    #expect(report.items.isEmpty)
    for path in [scripts, container, state, widget, sibling] {
        #expect(report.stays(path)?.contains("running") == true, "\(path)")
    }
}

@Test func aRunningAppThatDeclaresAGroupHoldsTheGroupsFolders() async throws {
    let f = try Fixture()
    let app = try f.app("~/Downloads/Live.app", id: "com.live.viewer", groups: ["group.org.partner.shared"])
    f.running.append(app + "/Contents/MacOS/bin")
    let group = try f.dir("~/Library/Group Containers/group.org.partner.shared")

    let report = await f.uninstaller.orphanReport()
    #expect(report.item(group) == nil)
    #expect(report.stays(group)?.contains("running") == true)
}

@Test func anInstalledAppWrappedTheIOSWayIsInstalled() async throws {
    let f = try Fixture()
    // An iPhone or iPad app on Apple silicon: the real bundle sits in `Wrapper`, the outer one has no `Contents`.
    try f.plist("/Applications/Pad.app/Wrapper/Pad.app/Info.plist", ["CFBundleIdentifier": "com.pad.game", "CFBundleName": "Pad"])
    try f.plist(
        "/Applications/Pad.app/Wrapper/Pad.app/PlugIns/Widget.appex/Info.plist", ["CFBundleIdentifier": "com.pad.game.widget"])
    try f.plist("/Applications/Phone.app/Info.plist", ["CFBundleIdentifier": "com.phone.app"])
    try f.dir("~/Library/Containers/com.pad.game")
    try f.dir("~/Library/Application Scripts/com.pad.game.widget")
    try f.dir("~/Library/Containers/com.phone.app")

    let apps = await f.uninstaller.installedApps()
    #expect(Set(apps.map(\.bundleID)) == ["com.pad.game", "com.phone.app"])
    let report = await f.uninstaller.orphanReport()
    #expect(report.groups.isEmpty, "installed: nothing offered and nothing listed")
}

@Test func aGroupOrTeamNameIsOfferedButNeverTicked() async throws {
    let f = try Fixture()
    let exact = try f.dir("~/Library/Application Scripts/com.gone.suite")
    let group = try f.dir("~/Library/Application Scripts/group.com.gone.suite")
    let team = try f.dir("~/Library/Application Scripts/ABCDE12345.com.gone.suite")
    let teamContainer = try f.dir("~/Library/Containers/ABCDE12345.com.gone.suite")
    let groupContainer = try f.dir("~/Library/Group Containers/group.com.gone.suite")

    let report = await f.uninstaller.orphanReport()
    #expect(report.item(exact)?.preselected == true, "an exact single bundle ID, in a folder only an app makes")
    for path in [group, team, teamContainer, groupContainer] {
        let item = try #require(report.item(path), "\(path)")
        #expect(!item.preselected, "\(path)")
        #expect(item.reason.contains("shared group folder") && item.reason.contains("so not selected"), "\(item.reason)")
    }
    // The finder itself no longer calls them likely, so the Fresh Mac number does not count them as sure.
    let base = await f.uninstaller.orphans()
    for path in [group, team, teamContainer, groupContainer] {
        #expect(base.first { $0.path == path }?.preselected == false, "\(path)")
        #expect(base.first { $0.path == path }?.confidence == .possible, "\(path)")
    }
}

@Test func aGroupAnInstalledAppOfAnotherMakerDeclaresIsNotOffered() async throws {
    let f = try Fixture()
    try f.app("/Applications/Foo.app", id: "com.acme.foo", groups: ["group.org.partner.shared", "ABCDE12345.org.partner.vault"])
    try f.dir("~/Library/Group Containers/group.org.partner.shared")
    try f.dir("~/Library/Application Scripts/group.org.partner.shared")
    try f.dir("~/Library/Group Containers/ABCDE12345.org.partner.vault")

    let report = await f.uninstaller.orphanReport()
    #expect(report.groups.isEmpty)
}

@Test func anAppOnlySpotlightKnowsHoldsItsFiles() async throws {
    let f = try Fixture()
    // Three folders deep in Applications: the app list does not look that far, and it was never opened.
    let deep = try f.app("/Applications/Suite/Tools/Extras/Deep.app", id: "com.deep.app")
    f.spotlight = ["com.deep.app": [deep]]
    let container = try f.dir("~/Library/Containers/com.deep.app")
    let helper = try f.dir("~/Library/Application Scripts/com.deep.app.helper")
    // Spotlight still lists a bundle that is gone: that is no app on this Mac.
    f.spotlight?["com.gone.player"] = [f.path("/Applications/Vanished.app")]
    let gone = try f.dir("~/Library/Containers/com.gone.player")
    // One it lists in the Trash can still be put back: offered, never ticked.
    f.spotlight?["com.binned.editor"] = [try f.app("~/.Trash/Editor.app", id: "com.binned.editor")]
    let binned = try f.dir("~/Library/Containers/com.binned.editor")
    // A bundle inside the leftover itself is not the app.
    let own = try f.dir("~/Library/Containers/com.self.kept")
    f.spotlight?["com.self.kept"] = [try f.app("~/Library/Containers/com.self.kept/Data/Helper.app", id: "com.self.kept")]

    let report = await f.uninstaller.orphanReport()
    for path in [container, helper] {
        #expect(report.item(path) == nil, "\(path)")
        #expect(report.stays(path)?.contains("still on this Mac") == true, "\(path)")
    }
    #expect(report.item(gone)?.preselected == true)
    #expect(report.item(own)?.preselected == true)
    #expect(report.item(binned)?.preselected == false)
    #expect(report.item(binned)?.reason.contains("in the Trash") == true)
}

@Test func whenSpotlightCannotBeAskedNothingIsTicked() async throws {
    let f = try Fixture()
    let container = try f.dir("~/Library/Containers/com.gone.player")
    try f.plist(
        "~/Library/LaunchAgents/com.gone.sync.agent.plist",
        ["Label": "com.gone.sync.agent", "Program": f.path("/Applications/Sync.app/Contents/MacOS/syncd")])
    f.spotlight = nil

    let report = await f.uninstaller.orphanReport()
    #expect(report.items.count == 2)
    #expect(report.items.allSatisfy { !$0.preselected })
    #expect(report.item(container)?.reason.contains("Spotlight") == true)
}

/// `--all` and `--app` take what a deleted app left. An app in the Trash, or one nobody could ask about, may not be deleted.
@Test(arguments: [true, false])
func filesOfAnAppThatMayStillBeHereGoOnlyByTheirOwnPath(inTrash: Bool) async throws {
    let f = try Fixture()
    let container = try f.dir("~/Library/Containers/com.binned.editor")
    f.spotlight = inTrash ? ["com.binned.editor": [try f.app("~/.Trash/Editor.app", id: "com.binned.editor")]] : nil

    let report = await f.uninstaller.orphanReport()
    for wide in [
        report.selection(picks: [], apps: [], all: true),
        report.selection(picks: [], apps: ["com.binned.editor"], all: false),
    ] {
        #expect(wide.chosen.isEmpty)
        #expect(wide.stays.map(\.path) == [container])
        #expect(wide.stays.first?.reason.contains("--pick") == true)
    }
    let picked = report.selection(picks: [container], apps: [], all: true)
    #expect(picked.chosen == [container] && picked.stays.isEmpty)
}

@Test func aLeftoverThatIsALinkStays() async throws {
    let f = try Fixture()
    let real = try f.dir("~/Documents/Real Work")
    let link = f.path("~/Library/Application Support/com.gone.linked")
    try f.dir("~/Library/Application Support")
    try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: real)

    let report = await f.uninstaller.orphanReport()
    #expect(report.item(link) == nil)
    #expect(report.stays(link)?.contains("link") == true)
}

/// The lines for a file under the fixture home, with every folder on the way.
private func homeFile(_ rel: String) -> [String] {
    let parts = ("home/" + rel).split(separator: "/")
    return parts.indices.map { parts[...$0].joined(separator: "/") }
}

@Test func aPackagePathThatIsOrPassesThroughALinkIsRefused() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let work = try f.file("~/Documents/Work/thesis.doc")
    let outside = try f.file("/Users/Shared/Elsewhere/data.bin")
    try f.dir("~/Library/Application Support")
    // The listed path is itself a link out of the home folder.
    let direct = f.path("~/Library/Application Support/LinkOut")
    try FileManager.default.createSymbolicLink(atPath: direct, withDestinationPath: (outside as NSString).deletingLastPathComponent)
    // A folder on the way is a link into Documents: the file it names is the user's own.
    let through = f.path("~/Library/Application Support/Via")
    try FileManager.default.createSymbolicLink(atPath: through, withDestinationPath: (work as NSString).deletingLastPathComponent)
    // The receipt names the file but not the linked folder on the way, so the file is a piece of its own.
    f.receipt(
        "com.acme.pkg.foo",
        files: ["Applications", "Applications/Foo.app", "Applications/Foo.app/Contents"]
            + homeFile("Library/Application Support/LinkOut")
            + homeFile("Library/Application Support/Via/thesis.doc").filter { !$0.hasSuffix("/Via") })

    let plan = await f.plan(app)
    let rows = Set(plan.leftovers.map(\.path))
    for path in [direct, through, through + "/thesis.doc", work, outside] { #expect(!rows.contains(path), "\(path)") }
    #expect(plan.kept.first { $0.path == direct }?.reason.contains("link") == true)
    #expect(plan.kept.first { $0.path == through + "/thesis.doc" }?.reason.contains("link") == true)
}
