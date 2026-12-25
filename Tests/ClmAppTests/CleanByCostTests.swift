// Clean grouped by what each item costs, and the ignore list, against fakes.
import AppKit
import BrewKit
import Foundation
import SwiftUI
import Testing

@testable import CleanKit
@testable import ClmApp

// MARK: - Clean by cost, and the ignore list

private func costItem(
    _ name: String, _ cost: Cost, _ bytes: UInt64, tier: Tier = .cold, rebuild: String? = nil, reasons: [String] = ["unused for 40 days"],
    bucket: String = "caches"
) -> Item {
    var m = Measure()
    m.bytes = bytes
    return Item(
        path: "/Users/x/" + name, rule: "r." + name, name: name, group: "g", bucket: bucket, cost: cost, tier: tier, reasons: reasons,
        rebuild: rebuild, measure: m)
}

private func emptyDeps() -> DependencyReport {
    DependencyReport(
        scannedAt: 0, seconds: 0, unusedDays: 14, check: "", projects: [], skipped: [], freed: 0, sizeOnDisk: 0, duBytes: 0,
        heldElsewhere: 0, caches: [], freedWithCaches: nil, cacheNote: nil, everything: nil, errors: 0)
}

@MainActor @Test func cleanGroupsWhatGoesByWhatItCosts() async {
    let items = [
        costItem("deps", .redownload, 5_000_000_000), costItem("logs", .none, 1_000_000_000, tier: .junk),
        costItem("target", .rebuild, 30_000_000_000, rebuild: "cargo build"), costItem("small", .rebuild, 2_000_000_000),
        costItem("models", .data, 40_000_000_000, tier: .review), costItem("busy", .rebuild, 9_000_000_000, tier: .hot),
    ]
    let report = Report(scannedAt: 1, seconds: 0, items: items)
    let app = layoutApp(.fakes(scanner: FakeScanService(report: report)))
    await app.clean.scan()
    let groups = app.clean.costGroups
    // Cheapest to lose first; review and in-use items are in no group, because Clean never takes them.
    #expect(groups.map(\.title) == ["Made again by apps", "Rebuilds on the next build", "Downloads again when needed"])
    #expect(groups.map(\.size) == ["1.0 GB", "32.0 GB", "5.0 GB"])
    #expect(groups[1].rows.map(\.name) == ["target", "small"])
    #expect(groups[1].rows[0].why == "unused for 40 days. To get it back: cargo build")
    #expect(groups[1].countTitle == "Show 2 items" && groups[0].countTitle == "Show 1 item")
    #expect(groups.allSatisfy { !$0.about.isEmpty })
    #expect(groups.reduce(0) { $0 + $1.bytes } == app.clean.plan?.bytes)
    #expect(app.clean.freshLine(FreshScore(bytes: 2_500_000_000, items: 3)) == "Left by apps you deleted (2.5 GB)")
    #expect(app.clean.freshLine(nil) == nil && app.clean.freedLine == nil)
}

@MainActor @Test func heldBackLineNamesTheLargestShareTheScanKept() async {
    let week = Report(
        scannedAt: 1, seconds: 0,
        items: [
            costItem("recent", .redownload, 20_000_000_000, tier: .warm, reasons: ["last changed 1 d ago"]),
            costItem("also", .redownload, 22_000_000_000, tier: .warm, reasons: ["last changed 2 d ago"]),
            costItem("models", .data, 10_000_000_000, tier: .review),
            costItem("logs", .none, 1_000_000_000, tier: .junk),
        ])
    let app = layoutApp(.fakes(scanner: FakeScanService(report: week)))
    await app.clean.scan()
    #expect(app.clean.heldBackLine == "Kept 42.0 GB because you used it this week", "what needs a decision is not Kept")
    #expect(app.clean.heldBack?.bytes == app.clean.items(.kept).reduce(0) { $0 + $1.bytes })
    #expect(app.clean.plan?.bytes == 1_000_000_000)

    let running = Report(
        scannedAt: 1, seconds: 0,
        items: [
            costItem("busy", .rebuild, 50_000_000_000, tier: .hot, reasons: ["bun is running"]),
            costItem("recent", .redownload, 42_000_000_000, tier: .warm),
            costItem("logs", .none, 1_000_000_000, tier: .junk, bucket: "junk"),
        ])
    let hot = layoutApp(.fakes(scanner: FakeScanService(report: running)))
    await hot.clean.scan()
    #expect(hot.clean.heldBackLine == "Kept 92.0 GB, most because an app is using it", "one number: all of Kept")

    let only = layoutApp(
        .fakes(
            scanner: FakeScanService(
                report: Report(
                    scannedAt: 1, seconds: 0,
                    items: [
                        costItem("logs", .none, 1_000_000_000, tier: .junk, bucket: "junk")
                    ]))))
    await only.clean.scan()
    #expect(only.clean.heldBackLine == nil)
}

@MainActor @Test func developerSectionFollowsToolsAlreadyDetected() async {
    let junk = Report(scannedAt: 1, seconds: 0, items: [costItem("logs", .none, 1_000_000_000, tier: .junk, bucket: "junk")])
    let quiet = layoutApp(
        .fakes(
            scanner: FakeScanService(report: junk), dependencies: { emptyDeps() }, homebrew: FakeHomebrewSetup()))
    quiet.developerAtHome = false
    await quiet.clean.scan()
    await quiet.homebrew.check()
    await quiet.deps.load()
    #expect(quiet.showsDeveloper == false, "Homebrew alone is not a developer’s Mac")

    let withXcode = layoutApp(
        .fakes(
            scanner: FakeScanService(report: junk), dependencies: { emptyDeps() }, homebrew: FakeHomebrewSetup(.notInstalled)))
    withXcode.developerAtHome = true
    #expect(withXcode.showsDeveloper)

    let files = layoutApp(
        .fakes(
            scanner: FakeScanService(
                report: Report(
                    scannedAt: 1, seconds: 0,
                    items: [
                        costItem("node_modules", .redownload, 8_000_000_000, tier: .cold, bucket: "junk")
                    ])), dependencies: { emptyDeps() }, homebrew: FakeHomebrewSetup(.notInstalled)))
    files.developerAtHome = false
    await files.clean.scan()
    #expect(files.clean.heldBackLine == "Kept 8.0 GB because a project still uses it")
    #expect(files.showsDeveloper)
}

/// Two sure findings at absolute paths, as the real finder returns them.
private struct TwoFindings: FreshFinder {
    func findings() async -> [FreshFinding] {
        ["/Users/x/Library/Old", "/Users/x/Library/Older"].map {
            FreshFinding(path: $0, bytes: 1_000, kind: .appLeftover, owner: .none, confidence: .certain, reason: "gone")
        }
    }
    func score(_ findings: [FreshFinding]) -> FreshScore {
        FreshScore(bytes: findings.reduce(0) { $0 + $1.bytes }, items: findings.count)
    }
}

@MainActor @Test func neverShowMeThisHidesTheItemAndSettingsBringsItBack() async {
    let items = [costItem("deps", .redownload, 5_000_000_000), costItem("logs", .none, 1_000_000_000, tier: .junk)]
    let store = MemoryIgnoreStore()
    let remover = RecordingPlanRemover()
    let app = layoutApp(
        .fakes(
            scanner: FakeScanService(report: Report(scannedAt: 1, seconds: 0, items: items)), remover: remover, fresh: TwoFindings(),
            ignore: store))
    await app.clean.scan()
    await app.fresh.load()
    app.clean.shown = items.map(AskItem.init)
    app.ignore.refresh()
    #expect(app.ignore.entries.isEmpty)
    #expect(app.ignore.emptyLine.hasPrefix("Nothing is hidden"))

    app.ignore.ignore(path: "/Users/x/deps")
    // Written to the list, and gone from everything on screen at once.
    #expect(store.list().paths == ["/Users/x/deps"])
    #expect(app.ignore.entries.map(\.text) == ["/Users/x/deps"])
    #expect(app.clean.plan?.items.map(\.name) == ["logs"])
    #expect(app.clean.report?.items.map(\.name) == ["logs"])
    #expect(app.clean.costGroups.map(\.title) == ["Made again by apps"])
    #expect(app.clean.shown.map(\.name) == ["logs"])
    #expect(remover.executes == 0)

    let finding = try! #require(app.fresh.findings.first)
    let before = app.fresh.findings.count
    app.ignore.ignore(path: finding.path)
    #expect(app.fresh.findings.count == before - 1)
    #expect(app.fresh.score == FreshScore(bytes: 1_000, items: 1))

    // Un-ignore from Settings: off the list; the next scan finds it again.
    app.ignore.remove(app.ignore.entries[0])
    #expect(!store.list().paths.contains("/Users/x/deps"))
    #expect(app.ignore.entries.count == 1)
    await app.clean.scan()
    #expect(Set(app.clean.plan?.items.map(\.name) ?? []) == ["deps", "logs"])
}

@MainActor @Test func aDamagedIgnoreListIsSaidAndNothingIsWritten() {
    final class Broken: IgnoreStore, @unchecked Sendable {
        func list() -> IgnoreList {
            var l = IgnoreList()
            l.damaged = true
            return l
        }
        func add(_ entry: String) throws { throw IgnoreError.damaged("/x/ignore.json") }
        func remove(_ entry: String) throws { throw IgnoreError.damaged("/x/ignore.json") }
    }
    let app = layoutApp(.fakes(ignore: Broken()))
    app.ignore.ignore(path: "/Users/x/deps")
    #expect(app.ignore.failure?.contains("can't be read") == true)
    #expect(app.ignore.damaged && app.ignore.entries.isEmpty)
    #expect(app.ignore.emptyLine.hasPrefix("The hidden list can’t be read"))
}

@MainActor @Test func ignoredRulesAreListedToo() {
    let app = layoutApp(.fakes(ignore: MemoryIgnoreStore(IgnoreList(paths: [], rules: ["npm.cache"]))))
    app.ignore.refresh()
    #expect(app.ignore.entries == [IgnoreModel.Entry(id: "npm.cache", text: "Everything from the rule npm.cache", isRule: true)])
    app.ignore.remove(app.ignore.entries[0])
    #expect(app.ignore.entries.isEmpty)
}

/// A project held open (priorities 11e) says so; one held because the open list could not be read says that, not "used".
@Test func heldOpenProjectsSayWhyTheyAreKept() {
    var open = costItem("t", .rebuild, 1, tier: .hot, reasons: [ProjectHold.open("zsh").reason("shop")])
    open.projectHold = .open("zsh")
    var server = costItem("s", .rebuild, 1, tier: .hot, reasons: [ProjectHold.open("node").reason("shop")])
    server.projectHold = .open("node")
    var unknown = costItem("u", .rebuild, 1, tier: .warm, reasons: [ProjectHold.unchecked.reason("shop")])
    unknown.projectHold = .unchecked
    let log = costItem("l", .rebuild, 1, tier: .hot, reasons: ["Mail has it open"])
    #expect(open.reasons == ["a terminal is open in shop"] && server.reasons == ["node has shop open"])
    #expect(unknown.reasons == ["could not check what has shop open"])
    #expect(CleanModel.hold(open) == "it is open in a terminal or app")
    #expect(CleanModel.hold(server) == "it is open in a terminal or app")
    #expect(CleanModel.hold(unknown) == "LightMac could not check what has it open")
    #expect(CleanModel.hold(log) != "it is open in a terminal or app", "a file held open is not a project held open")
}
