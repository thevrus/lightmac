// Containers macOS names with a UUID (iPhone and iPad apps), and the App Store's placeholder stubs. Fixture trees only.
import CleanKit
import Foundation
import Testing

@testable import Uninstall

private let metadata = ".com.apple.containermanagerd.metadata.plist"

extension Fixture {
    /// A container named with a new UUID, with `identifier` in its metadata.
    fileprivate func uuidContainer(_ identifier: Any) throws -> String {
        let rel = "~/Library/Containers/\(UUID().uuidString)"
        try plist(rel + "/" + metadata, ["MCMMetadataIdentifier": identifier])
        try file(rel + "/Data/Library/state.db", bytes: 5000)
        return path(rel)
    }

    fileprivate func placeholder(_ id: String, name: String) throws -> String {
        let rel = "~/Library/Daemon Containers/\(UUID().uuidString)/Data/Library/Caches/Placeholders.noindex/1/Stub.app"
        try plist(rel + "/Info.plist", ["CFBundleIdentifier": id, "CFBundleDisplayName": name])
        return path(rel)
    }
}

@Test func aUUIDContainerGoesByTheAppInItsMetadata() async throws {
    let f = try Fixture()
    try f.plist("/Applications/Pad.app/Wrapper/Pad.app/Info.plist", ["CFBundleIdentifier": "com.pad.game", "CFBundleName": "Pad"])
    let gone = try f.uuidContainer("com.gone.player")
    let kept = try f.uuidContainer("com.pad.game")
    _ = try f.uuidContainer("com.apple.news")

    let report = await f.uninstaller.orphanReport()
    #expect(report.groups.map(\.identifier) == ["com.gone.player"])
    #expect(report.groups.flatMap(\.kept).isEmpty, "an installed app's and Apple's containers are not even listed")
    let item = try #require(report.items.first { $0.path == gone })
    #expect(item.preselected && item.reason.contains("the container of com.gone.player"))

    // The same metadata lets a normal uninstall find its app's container, and only that one.
    let plan = await f.plan(f.path("/Applications/Pad.app"))
    #expect(plan.leftovers.map(\.path) == [kept])
}

@Test func aUUIDContainerWithoutAUsableIdentifierIsNeverOffered() async throws {
    let f = try Fixture()
    try f.dir("~/Library/Containers/\(UUID().uuidString)/Data")
    for bad: Any in ["", "Player", "../../com.gone.player", "com.gone.player/x", 7, ["com.gone.player"]] { _ = try f.uuidContainer(bad) }
    try f.file("~/Library/Containers/\(UUID().uuidString)/\(metadata)", bytes: 200)
    // Metadata that is a link to another container's, and metadata that may not be read.
    let real = try f.uuidContainer("com.pad.game")
    try f.plist("/Applications/Pad.app/Contents/Info.plist", ["CFBundleIdentifier": "com.pad.game"])
    try f.plist("~/elsewhere.plist", ["MCMMetadataIdentifier": "com.gone.player"])
    try f.link("~/Library/Containers/\(UUID().uuidString)/\(metadata)", to: f.path("~/elsewhere.plist"))
    let locked = try f.uuidContainer("com.gone.player") + "/" + metadata
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked)

    #expect(await f.uninstaller.orphanReport().groups.isEmpty)
    #expect(LeftoverUninstaller.containerIdentifier(real) == "com.pad.game")
}

@Test func aUUIDContainerWithDocumentsStays() async throws {
    let f = try Fixture()
    let container = try f.uuidContainer("com.gone.player")
    try f.file("~/Library/Containers/\((container as NSString).lastPathComponent)/Data/Documents/save.dat")
    let report = await f.uninstaller.orphanReport()
    #expect(report.items.isEmpty)
    #expect(report.groups.flatMap(\.kept).map(\.path) == [container])
}

@Test(arguments: [true, false], [true, false])
func aPlaceholderIsNoInstalledAppButLeavesItsFilesUnticked(spotlight: Bool, launchServices: Bool) async throws {
    let f = try Fixture()
    let stub = try f.placeholder("com.gone.player", name: "Gone Player HD")
    let container = try f.dir("~/Library/Containers/com.gone.player")
    if spotlight { f.spotlight = ["com.gone.player": [stub]] }
    if launchServices { f.registered["com.gone.player"] = [stub] }

    let report = await f.uninstaller.orphanReport()
    let item = try #require(report.items.first { $0.path == container })
    let known = spotlight || launchServices
    #expect(item.preselected == !known)
    #expect((item.unsure == true) == known, "`--all` leaves it: the App Store may be downloading the app")
    #expect(report.selection(picks: [], apps: [], all: true).chosen == (known ? [] : [container]))
    #expect(item.reason.components(separatedBy: "placeholder").count == (known ? 2 : 1), "said once")
    if launchServices {
        let found = await f.uninstaller.orphans()
        #expect(found.allSatisfy { !$0.preselected && $0.unsure == true }, "the plain list says the same")
    }
    #expect(report.groups.first?.name == (known ? "Gone Player HD" : "Player"))
}

@Test(arguments: [true, false])
func aPlaceholderNeverHidesARealApp(spotlight: Bool) async throws {
    let f = try Fixture()
    let stub = try f.placeholder("com.here.app", name: "Here")
    let app = try f.app("~/Tools/Here.app", id: "com.here.app")
    if spotlight { f.spotlight = ["com.here.app": [stub, app]] } else { f.registered["com.here.app"] = [stub, app] }
    try f.dir("~/Library/Containers/com.here.app")
    #expect(await f.uninstaller.orphanReport().items.isEmpty)
}

@Test func onlyTheAppStoresOwnFolderHoldsPlaceholders() throws {
    let f = try Fixture()
    let u = f.uninstaller
    let base = f.home + "/Library/Daemon Containers/X/Data/Library/Caches/"
    #expect(u.isPlaceholder(base + "Placeholders.noindex/1/A.app"))
    #expect(!u.isPlaceholder(base + "Other/1/A.app"))
    #expect(!u.isPlaceholder(f.home + "/Placeholders/A.app"))
    #expect(!u.isPlaceholder("/Applications/Placeholders.app"))
}

@Test func aJobOfAnAppThatHasOnlyAPlaceholderIsNotListed() async throws {
    let f = try Fixture()
    try f.plist(
        "~/Library/LaunchAgents/com.foo.helper.plist",
        [
            "Label": "com.foo.helper", "Program": f.path("/Applications/Bar.app/Contents/MacOS/helper"),
            "AssociatedBundleIdentifiers": ["com.bar.app"],
        ])
    #expect(await f.uninstaller.orphanReport().items.count == 1, "without the placeholder the job is a leftover")
    f.registered["com.bar.app"] = [try f.placeholder("com.bar.app", name: "Bar")]
    #expect(await f.uninstaller.orphanReport().items.isEmpty)
}

@Test func aLinkNamedWithAUUIDIsNotOffered() async throws {
    let f = try Fixture()
    try f.plist("~/elsewhere/\(metadata)", ["MCMMetadataIdentifier": "com.gone.player"])
    try f.link("~/Library/Containers/\(UUID().uuidString)", to: f.path("~/elsewhere"))
    #expect(await f.uninstaller.orphanReport().groups.isEmpty)
}

@Test func anUninstallLeavesTheUUIDContainersOfOtherAppsAndOfNobodyKnown() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Here.app", id: "com.here.app")
    try f.app("/Applications/Other.app", id: "org.other.tool")
    _ = try f.uuidContainer("org.other.tool")
    _ = try f.uuidContainer("not an id")
    #expect(await f.plan(app).leftovers.isEmpty)
}
