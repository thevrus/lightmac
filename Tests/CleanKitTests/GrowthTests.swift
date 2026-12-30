import Foundation
import Testing

@testable import CleanKit

private let gb: UInt64 = 1_000_000_000

private func item(_ path: String, _ rule: String, _ bytes: UInt64) -> Item {
    var m = Measure()
    m.bytes = bytes
    return Item(
        path: path, rule: rule, name: rule, group: "g", bucket: "caches", cost: .rebuild, tier: .cold, reasons: [], rebuild: nil,
        measure: m)
}

private func report(_ items: [Item], scope: String? = "s") -> Report {
    Fakes.comparable(Report(scannedAt: 1, seconds: 0, items: items), scope: scope)
}

@Test func theRuleThatGrewMostIsNamedWithItsBiggestItem() {
    let old = report([item("/h/x/a", "xcode", 2 * gb), item("/h/n/a", "npm", gb)])
    let new = report([item("/h/x/a", "xcode", 3 * gb), item("/h/x/b", "xcode", 5 * gb), item("/h/n/a", "npm", 3 * gb)])
    #expect(Growth.most(from: old, to: new) == Growth(rule: "xcode", grewBy: 6 * gb, item: "/h/x/b"))
}

@Test func littleGrowthAndShrinkingAreNotSaid() {
    let old = report([item("/h/a", "a", 5 * gb), item("/h/b", "b", 5 * gb)])
    #expect(Growth.most(from: old, to: report([item("/h/a", "a", 6 * gb - 1), item("/h/b", "b", gb)])) == nil)
    #expect(Growth.most(from: old, to: report([item("/h/a", "a", 6 * gb)]))?.grewBy == gb)
}

/// A rule an update added, or a folder macOS did not let us read before: found now is not grown since.
@Test func whatTheEarlierScanHadNoRuleForDidNotGrow() {
    let old = report([item("/h/a", "a", gb)])
    let new = report([item("/h/a", "a", gb), item("/h/m", "models", 40 * gb)])
    #expect(Growth.most(from: old, to: new) == nil)
}

/// The scanner takes an entry off its cache: while the cache's tool runs, the same bytes are listed whole again.
@Test func aCacheListedEntryByEntryIsStillTheSameCache() {
    let whole = report([item("/h/c", "bun", 9 * gb)])
    let entries = report([item("/h/c", "bun", 2 * gb), item("/h/c/1", "bun", 4 * gb), item("/h/c/2", "bun", 3 * gb)])
    #expect(Growth.most(from: whole, to: entries) == nil)
    #expect(Growth.most(from: entries, to: whole) == nil)
}

/// An item that got old enough or big enough to be listed was there before.
@Test func whatIsNewlyListedDidNotGrow() {
    var old = report([item("/h/a", "a", gb)])
    old.totals = ["a": 5 * gb]
    #expect(Growth.most(from: old, to: report([item("/h/a", "a", gb), item("/h/b", "a", 4 * gb)])) == nil)
}

/// The real scanner writes both: totals hold what the size floor leaves out of the list, and hidden things are in neither.
@Test func aScanSavesTotalsOfAllItMeasured() throws {
    let t = Tree()
    t.file(".npm/_cacache/a", String(repeating: "x", count: 200_000))
    var options = ScanOptions()
    options.index = .off
    options.home = t.root
    options.minBytes = 1 << 40
    options.ignore = IgnoreList()
    var npm = try #require(Catalog.load(from: rulesRoot).rules.first { $0.id == "npm.cache" })
    npm.paths = npm.paths?.map { $0.replacingOccurrences(of: "~", with: t.root) }
    npm.min_bytes = nil
    let catalog = Catalog(rules: [npm])
    let scan = Scanner(catalog: catalog, options: options).runAll(progress: nil)
    #expect(scan.report.items.isEmpty && scan.report.scope != nil)
    #expect((scan.report.totals?["npm.cache"] ?? 0) >= 200_000)
    let read = try JSONDecoder().decode(Report.self, from: JSONEncoder().encode(scan.report))
    #expect(read.totals == scan.report.totals && read.scope == scan.report.scope)
    options.ignore = IgnoreList(rules: ["npm.cache"])
    #expect(Scanner(catalog: catalog, options: options).runAll(progress: nil).report.totals?["npm.cache"] == nil)
}

/// A report saved before there was a scope still opens.
@Test func anOlderSavedReportOpensAndIsNotCompared() throws {
    let old = try JSONDecoder().decode(Report.self, from: Data(#"{"version":1,"scannedAt":1,"seconds":0,"items":[]}"#.utf8))
    #expect(old.scope == nil && Growth.most(from: old, to: report([item("/h/a", "a", 9 * gb)])) == nil)
}

@Test func scansThatLookedAtDifferentThingsAreNotCompared() {
    let old = [item("/h/a", "a", gb)], new = [item("/h/a", "a", 9 * gb)]
    #expect(Growth.most(from: report(old), to: report(new)) != nil)
    #expect(Growth.most(from: report(old, scope: "t"), to: report(new)) == nil)
    // Saved by a version that did not say.
    #expect(Growth.most(from: report(old, scope: nil), to: report(new, scope: nil)) == nil)
}

@Test func theScopeFollowsTheRulesTheFloorAndTheHiddenList() throws {
    let rules = Catalog(rules: Array(Catalog.load(from: rulesRoot).rules.prefix(20)))
    func scope(_ c: Catalog, _ floor: UInt64 = 1, _ hidden: IgnoreList = IgnoreList()) -> String? {
        Scanner.scope(c, minBytes: floor, ignore: hidden, home: "/nowhere")
    }
    let base = try #require(scope(rules))
    #expect(scope(rules) == base)
    #expect(scope(rules, 200 << 20) != base)
    #expect(scope(rules, 1, IgnoreList(paths: ["/h/a"])) != base)
    #expect(scope(rules, 1, IgnoreList(rules: ["a"])) != base)
    var changed = rules
    changed.rules[0].exclude = (changed.rules[0].exclude ?? []) + ["one-more"]
    #expect(scope(changed) != base)
}

/// Saved by one launch and read by the next: a dictionary built in another order is the same rule.
@Test func theScopeIsTheSameWhateverOrderARuleHoldsItsFieldsIn() {
    let keys = (0..<40).map { "k\($0)" }
    func scope(_ keys: [String]) -> String? {
        var c = Catalog(rules: Array(Catalog.load(from: rulesRoot).rules.prefix(1)))
        c.rules[0].contains = [:]
        for k in keys { c.rules[0].contains?[k] = "v" }
        return Scanner.scope(c, minBytes: 1, ignore: IgnoreList(), home: "/nowhere")
    }
    #expect(scope(keys) == scope(keys.reversed()))
    #expect(scope(keys) != scope(Array(keys.dropLast())))
}
