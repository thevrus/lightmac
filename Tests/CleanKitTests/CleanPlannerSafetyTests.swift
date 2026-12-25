import Darwin
import Foundation
import Testing

@testable import CleanKit

private func item(_ path: String) -> Item {
    Item(
        path: path, rule: "t.cache", name: "cache", group: "", bucket: "caches", cost: .rebuild, tier: .cold, reasons: [],
        measure: {
            var m = Measure(); m.bytes = 4096; return m
        }())
}

/// A remover stand-in that plans every item it is shown and says what ignore list the scan was given.
private final class PlanningStandIn: ScanningRemover, @unchecked Sendable {
    let items: [Item]
    let trashFolders: [String]
    var scanIgnore: IgnoreList?
    init(items: [Item], trashFolders: [String]) {
        self.items = items
        self.trashFolders = trashFolders
    }
    func plan(scanning catalog: Catalog, options: ScanOptions, maxTier: Tier, picked: Set<String>) -> (report: Report, plan: RemovalPlan) {
        scanIgnore = options.ignore
        return (Report(scannedAt: 0, seconds: 0, items: items), RemovalPlan(items: items, refused: []))
    }
}

/// A hidden list that cannot be read: what the user hid is unknown, so `clm clean --yes` and the app's Clean take nothing.
@Test func aDamagedIgnoreListLetsCleanPlannerTakeNothing() throws {
    let t = Tree()
    let url = IgnoreList.url(home: t.root)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("{ not json".utf8).write(to: url)
    let list = IgnoreList.load(home: t.root)
    #expect(list.damaged)
    let a = item(t.root + "/Library/Caches/A"), b = item(t.root + "/Library/Caches/B")
    let made = CleanPlanner(ignore: list, trashFolders: [t.root + "/.Trash"]).plan(
        RemovalPlan(items: [a, b], refused: []), picked: [a.path])
    #expect(made.plan.items.isEmpty)
    #expect(made.ignored.map(\.path) == [a.path, b.path])
    #expect(made.ignored.allSatisfy { $0.reason == list.damagedRefusal })

    // The one entry point: the same damaged list reaches the scan and the planner, and nothing goes.
    let remover = PlanningStandIn(items: [a, b], trashFolders: [t.root + "/.Trash"])
    let (_, result) = CleanPlanner.plan(scanning: Catalog(rules: []), with: remover, maxTier: .idle, ignore: list)
    #expect(remover.scanIgnore?.damaged == true)
    #expect(result.plan.items.isEmpty)
}

/// The entry point judges the Trash by the remover's own folders, not the default one.
@Test func theCleanEntryPointUsesTheRemoversTrashFolders() {
    // Paths outside the per-user temp folder, which is out of reach on its own: nothing here is read or moved.
    let trash = "/Users/clmfm-nobody/Elsewhere/.Trash"
    let home = "/Users/clmfm-nobody"
    let inTrash = item(trash + "/old"), kept = item(home + "/Library/Caches/A")
    let remover = PlanningStandIn(items: [inTrash, kept], trashFolders: [trash])
    let (_, result) = CleanPlanner.plan(scanning: Catalog(rules: []), with: remover, maxTier: .idle, ignore: IgnoreList())
    #expect(result.outOfReach.map(\.path) == [inTrash.path])
    #expect(result.plan.items.map(\.path) == [kept.path])
    #expect(remover.scanIgnore == IgnoreList(), "the list is read once and handed to the scan")
}

/// A flag that lets an item past a keep check survives a merge only when both verdicts set it.
@Test func strictestKeepsAnExemptionOnlyWhenEveryVerdictSetsIt() {
    var exempt = Verdict(floor: .review)
    exempt.olderThanInUse = true
    exempt.neverBooted = true
    let plain = Verdict(floor: .review)
    for merged in [Verdict.strictest(exempt, plain), Verdict.strictest(plain, exempt), Verdict.strictest(exempt, nil)] {
        #expect(merged?.olderThanInUse == false)
        #expect(merged?.neverBooted == false)
    }
    #expect(Verdict.strictest(nil, exempt)?.olderThanInUse == false)
    // With no first verdict, the second one's label and reasons survive the merge, but its
    // exemptions do not: a nil side never sets them.
    var labelled = Verdict(floor: .review, label: "Model", reasons: ["age counts from the last run"])
    labelled.olderThanInUse = true
    labelled.neverBooted = true
    let mergedNil = Verdict.strictest(nil, labelled)
    #expect(mergedNil?.label == "Model")
    #expect(mergedNil?.reasons == ["age counts from the last run"])
    #expect(mergedNil?.olderThanInUse == false && mergedNil?.neverBooted == false)
    let both = Verdict.strictest(exempt, exempt)
    #expect(both?.olderThanInUse == true)
    #expect(both?.neverBooted == true)
}

/// No lock, no edit: the hidden list is not changed when its folder cannot be locked.
@Test func theIgnoreStoreRefusesToEditWithoutTheLock() throws {
    let t = Tree()
    let dir = IgnoreList.url(home: t.root).deletingLastPathComponent().path
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    chmod(dir, 0o300)  // writable and searchable, but `open` for reading fails
    defer { chmod(dir, 0o700) }
    #expect(throws: IgnoreError.self) { try FileIgnoreStore(home: t.root).add("/tmp/x") }
    chmod(dir, 0o700)
    #expect(!FileManager.default.fileExists(atPath: IgnoreList.url(home: t.root).path))
}

/// The rule kept first made its own age call: a dropped duplicate's outright tier only floors it, and its words stay.
@Test func strictestWithANilFirstSideFloorsInsteadOfDeciding() {
    let merged = Verdict.strictest(nil, Verdict(tier: .junk, label: "X"))
    #expect(merged?.tier == nil)
    #expect(merged?.floor == .junk)
    #expect(merged?.label == "X")
    let words = Verdict.strictest(nil, Verdict(reasons: ["why"]))
    #expect(words?.reasons == ["why"])
}
