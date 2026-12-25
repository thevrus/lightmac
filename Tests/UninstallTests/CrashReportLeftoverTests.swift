import CleanKit
import Darwin
import Foundation
import Testing

@testable import Uninstall

// An app's crash reports, and a check of every picked leftover right
// before it moves. Every test is a fixture tree under a temp folder; nothing is moved here.

// MARK: - Crash reports

@Test func aCrashReportIsKnownByItsProcessName() {
    #expect(Candidate.crashedProcess("Foo-2026-12-15-101112.ips") == "Foo")
    #expect(Candidate.crashedProcess("Foo Studio-2026-12-15-101112.ips") == "Foo Studio")
    #expect(Candidate.crashedProcess("Foo-Bar-2026-12-15-101112.IPS") == "Foo-Bar")
    #expect(Candidate.crashedProcess("Foo_2019-01-02-030405_Some-Mac.crash") == "Foo")
    #expect(Candidate.crashedProcess("com.acme.foo-2026-12-15-101112.ips") == "com.acme.foo")
    // Not crash reports, or not in macOS's shape.
    #expect(Candidate.crashedProcess("Foo-2026-12-15-101112.diag") == nil)
    #expect(Candidate.crashedProcess("Foo.cpu_resource-2026-12-15-101112.spin") == nil)
    #expect(Candidate.crashedProcess("Foo.ips") == nil)
    #expect(Candidate.crashedProcess("-2026-12-15-101112.ips") == nil)
    #expect(Candidate.crashedProcess("Foo-2026-12-15-1011.ips") == nil)
    #expect(Candidate.crashedProcess("Foo-2026-12-15-101112-extra.ips") == nil)
}

@Test func anAppsCrashReportsAreOfferedButNotAnotherAppsOrAGuess() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.app("/Applications/Bar.app", id: "org.bar.app")
    let dir = "~/Library/Logs/DiagnosticReports/"
    let ips = try f.file(dir + "Foo-2026-12-15-101112.ips")
    let old = try f.file(dir + "Foo_2019-01-02-030405_Some-Mac.crash")
    let byID = try f.file(dir + "com.acme.foo-2026-12-15-101112.ips")
    let helper = try f.file(dir + "Foo Helper-2026-12-15-101112.ips")
    let bar = try f.file(dir + "Bar-2026-12-15-101112.ips")
    let spin = try f.file(dir + "Foo-2026-12-15-101112.diag")
    let note = try f.file(dir + "Foo notes.txt")
    let retired = try f.file(dir + "Retired/Foo-2025-01-01-101112.ips")
    let folder = try f.dir(dir + "Foo-2026-12-15-101113.ips")

    let plan = await f.plan(app)
    for path in [ips, old] {
        let item = try #require(plan.item(path), "\(path)")
        #expect(item.confidence == .likely)
        // Likely: offered, but only a certain match starts ticked.
        #expect(!item.preselected)
        #expect(item.reason.hasPrefix("a crash report of Foo"))
    }
    #expect(plan.item(byID)?.confidence == .certain)
    // A helper's name only starts with the app's: a guess, and a guess is not listed here.
    for path in [helper, bar, spin, note, retired, folder] { #expect(plan.item(path) == nil, "\(path)") }
    // The folder macOS writes into, and its Retired folder, are never offered.
    #expect(plan.item(f.path("~/Library/Logs/DiagnosticReports")) == nil)
    #expect(plan.item(f.path("~/Library/Logs/DiagnosticReports/Retired")) == nil)
}

@Test func aCrashReportTwoAppsAnswerToIsNotSelected() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.app("~/Applications/Foo.app", id: "org.other.foo", name: "Foo")
    let ips = try f.file("~/Library/Logs/DiagnosticReports/Foo-2026-12-15-101112.ips")
    let plan = await f.plan(app)
    let item = try #require(plan.item(ips))
    #expect(!item.preselected)
    #expect(item.reason.contains("also matches"))
}

@Test func crashReportsAreNeverOrphans() async throws {
    let f = try Fixture()
    try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let gone = try f.file("~/Library/Logs/DiagnosticReports/com.gone.app-2026-12-15-101112.ips")
    let orphans = await f.uninstaller.orphans()
    #expect(!orphans.contains { $0.path == gone })
}

// MARK: - Recheck right before the move

/// What the user ticks: the pre-ticked (certain) rows and the likely ones offered beside them. Only `certain` starts
/// ticked now, so these recheck tests tick the likely rows by hand, as a user would.
private func picked(_ plan: UninstallPlan) -> Set<String> {
    Set(plan.leftovers.filter { $0.preselected || $0.confidence == .likely }.map(\.path))
}

@Test func aLeftoverThatStillMatchesPassesTheRecheck() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let support = try f.dir("~/Library/Application Support/com.acme.foo")
    try f.file("~/Library/Application Support/com.acme.foo/data")
    try f.dir("~/Library/Containers/com.acme.foo")
    try f.file("~/Library/Logs/DiagnosticReports/Foo-2026-12-15-101112.ips")
    let plan = await f.plan(app)
    #expect(plan.item(support)?.disk != nil)
    #expect(picked(plan).count == 3)
    // New files inside are no reason to stay: the item is the same one, and it still matches.
    try f.file("~/Library/Application Support/com.acme.foo/more")
    #expect(await f.uninstaller.recheck(plan, picked: picked(plan)).isEmpty)
}

@Test func aLeftoverGoneOrSwappedForALinkOrAnotherItemStays() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let gone = try f.file("~/Library/Preferences/com.acme.foo.plist")
    let linked = try f.dir("~/Library/Application Support/com.acme.foo")
    let swapped = try f.dir("~/Library/Caches/com.acme.foo")
    let kept = try f.file("~/Library/Logs/DiagnosticReports/Foo-2026-12-15-101112.ips")
    let elsewhere = try f.dir("~/Documents/precious")
    let plan = await f.plan(app)
    #expect(picked(plan) == [gone, linked, swapped, kept])

    try FileManager.default.removeItem(atPath: gone)
    try FileManager.default.removeItem(atPath: linked)
    try FileManager.default.createSymbolicLink(atPath: linked, withDestinationPath: elsewhere)
    let aside = swapped + "-aside"
    try FileManager.default.moveItem(atPath: swapped, toPath: aside)
    try f.dir("~/Library/Caches/com.acme.foo")

    let refused = Dictionary(uniqueKeysWithValues: await f.uninstaller.recheck(plan, picked: picked(plan)).map { ($0.path, $0.reason) })
    #expect(refused[gone] == "no longer there")
    #expect(refused[linked] == "it is a symbolic link now")
    #expect(refused[swapped] == "a different folder is there now than the one listed")
    #expect(refused[kept] == nil)
    #expect(refused.count == 3)
}

@Test func aLeftoverAnotherAppNowClaimsStays() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let report = try f.file("~/Library/Logs/DiagnosticReports/Foo-2026-12-15-101112.ips")
    let pref = try f.file("~/Library/Preferences/com.acme.foo.plist")
    let plan = await f.plan(app)
    #expect(picked(plan) == [report, pref])

    // Installed while the list was open: another app named Foo, so the crash report is no longer Foo's alone.
    try f.app("~/Applications/Foo.app", id: "org.other.foo", name: "Foo")
    let refused = await f.uninstaller.recheck(plan, picked: picked(plan))
    #expect(refused.map(\.path) == [report])
    #expect(refused.first?.reason.hasPrefix("changed since it was listed: ") == true)
    #expect(refused.first?.reason.contains("also matches") == true)
}

@Test func aLeftoverThatNoLongerMatchesTheAppStays() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let pref = try f.file("~/Library/Preferences/com.acme.foo.plist")
    var plan = await f.plan(app)
    // A row the list showed for this app that a fresh look does not find (as if it were listed for another app).
    var stray = try #require(plan.item(pref))
    let other = try f.file("~/Library/Preferences/org.unrelated.plist")
    stray.path = other
    stray.disk = LeftoverUninstaller.diskID(other)
    plan.leftovers.append(stray)
    let refused = await f.uninstaller.recheck(plan, picked: [pref, other])
    #expect(refused.map(\.path) == [other])
    #expect(refused.first?.reason == "it no longer matches Foo")
}

@Test func onlyPickedLeftoversAreRechecked() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let pref = try f.file("~/Library/Preferences/com.acme.foo.plist")
    let plan = await f.plan(app)
    try FileManager.default.removeItem(atPath: pref)
    #expect(await f.uninstaller.recheck(plan, picked: []).isEmpty)
}

@Test func aFileSavedInOneStepPassesButAFolderReplacedStays() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let pref = try f.file("~/Library/Preferences/com.acme.foo.plist")
    let cache = try f.dir("~/Library/Caches/com.acme.foo")
    let plan = await f.plan(app)
    #expect(picked(plan) == [pref, cache])
    // As `cfprefsd` saves: a new file written aside, then renamed over the old one (a new inode).
    try Data([1, 2, 3]).write(to: URL(fileURLWithPath: pref), options: .atomic)
    #expect(LeftoverUninstaller.diskID(pref) != plan.item(pref)?.disk)
    try FileManager.default.moveItem(atPath: cache, toPath: cache + "-aside")
    try f.dir("~/Library/Caches/com.acme.foo")
    let refused = await f.uninstaller.recheck(plan, picked: picked(plan))
    #expect(refused.map(\.path) == [cache])
    #expect(refused.first?.reason == "a different folder is there now than the one listed")
}

@Test func aLeftoverNotIdentifiedWhenListedOrAlreadyALinkStays() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let elsewhere = try f.dir("~/Documents/mine")
    let link = f.path("~/Library/Application Support/com.acme.foo")
    try FileManager.default.createDirectory(atPath: (link as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: elsewhere)
    let pref = try f.file("~/Library/Preferences/com.acme.foo.plist")
    var plan = await f.plan(app)
    let i = try #require(plan.leftovers.firstIndex { $0.path == pref })
    plan.leftovers[i].disk = nil
    let refused = Dictionary(uniqueKeysWithValues: await f.uninstaller.recheck(plan, picked: [link, pref]).map { ($0.path, $0.reason) })
    #expect(refused[pref] == "it could not be identified when it was listed")
    #expect(plan.item(link) != nil)
    #expect(refused[link] == "it is a symbolic link, and a link is never moved")
}
