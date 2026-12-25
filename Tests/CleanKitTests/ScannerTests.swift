import Foundation
import Testing
@testable import CleanKit
import TOMLDecoder

@Test func nestedItemsAreNotCountedTwice() {
    func m(_ b: UInt64) -> Measure { var x = Measure(); x.bytes = b; return x }
    var ms = [m(100), m(30), m(10), m(5), m(7)]
    let paths = ["/x", "/x/a", "/x/a/b", "/x-y", "/x/c"]
    Scanner.subtractNested(paths, &ms)
    #expect(ms.map(\.bytes) == [63, 20, 10, 5, 7])
}

@Test func dedupePrefersExactRuleOverEach() {
    let each = Rule.stub(id: "each"), exact = Rule.stub(id: "exact")
    let out = Scanner.dedupe([.init(path: "/p", rule: each, fromEach: true), .init(path: "/p", rule: exact, fromEach: false)])
    #expect(out.count == 1 && out[0].rule.id == "exact")
}

/// What a scan calls an item of one rule: a running app it names beats everything, then the rule's own tier, data, nothing
/// to rebuild, and age last.
@Test func anItemsTierFollowsTheRuleBeforeItsAge() {
    var o = ScanOptions(); o.now = 1_000_000_000
    let s = Scanner(catalog: Catalog(rules: []), options: o)
    func tier(_ r: Rule, ageDays: Double, running: Set<String> = []) -> Tier {
        var m = Measure(); m.bytes = 1; m.newest = o.now - Int64(ageDays * 86400)
        return s.item(for: .init(path: "/p", rule: r, fromEach: false), measure: m, running: running).tier
    }
    var r = Rule.stub(id: "r"); r.cost = .rebuild; r.running_apps = ["Xcode"]
    #expect(tier(r, ageDays: 30, running: ["Xcode"]) == .hot)
    #expect(tier(r, ageDays: 30) == .cold)
    #expect(tier(r, ageDays: 4) == .idle)
    #expect(tier(r, ageDays: 1) == .warm)
    #expect(tier(r, ageDays: 0.01) == .hot)
    r.cost = .data
    #expect(tier(r, ageDays: 30) == .protected)
    r.cost = .none
    #expect(tier(r, ageDays: 0.5) == .junk)
    r.tier = .review
    #expect(tier(r, ageDays: 30) == .review)
    #expect(tier(r, ageDays: 30, running: ["Xcode"]) == .hot)
}

/// A process list that cannot be read must not let an app's cache go while the app may be open.
@Test func anUnreadableProcessListHoldsEveryRuleThatWaitsForAnApp() {
    let t = Tree()
    t.file("Library/Caches/Xcode/blob", bytes: 4096)
    t.age("Library/Caches/Xcode/blob", days: 60)
    t.age("Library/Caches/Xcode", days: 60)
    t.file("Library/Caches/Other/blob", bytes: 4096)
    t.age("Library/Caches/Other/blob", days: 60)
    t.age("Library/Caches/Other", days: 60)
    func rule(_ id: String, _ folder: String, apps: String) -> Rule {
        Rule.make(
            "id = \"\(id)\"\nkind = \"path\"\ncost = \"rebuild\"\npaths = [\"\(t.root)/Library/Caches/\(folder)\"]\n" + apps)
    }
    let xcode = rule("t.xcode", "Xcode", apps: "running_apps = [\"Xcode\"]\n"), other = rule("t.other", "Other", apps: "")
    var o = ScanOptions()
    o.home = t.root
    o.index = .off
    o.minBytes = 0
    o.ignore = IgnoreList()
    o.processCommands = { [] }
    o.openByProcesses = { [] }
    func scan(_ running: Set<String>?) -> [String: Item] {
        o.runningApps = { running }
        let items = Scanner(catalog: Catalog(rules: [xcode, other]), options: o).runAll(progress: nil).all.items
        return Dictionary(items.map { ($0.rule, $0) }, uniquingKeysWith: { a, _ in a })
    }
    let unknown = scan(nil)
    #expect(unknown["t.xcode"]?.tier == .review)
    #expect(unknown["t.xcode"]?.reasons.first == Scanner.appsUnknownReason)
    #expect(unknown["t.other"]?.tier == .cold, "a rule that names no app is judged by age")
    #expect(scan([])["t.xcode"]?.tier == .cold, "a list that was read and has no Xcode in it")
    #expect(scan(["Xcode"])["t.xcode"]?.tier == .hot)
}

/// The tiers judge the list of open apps as it is after the size walk: an app opened during the walk is open.
@Test func anAppOpenedDuringTheWalkIsTieredHot() {
    let t = Tree()
    t.file("Library/Caches/Xcode/blob", bytes: 4096)
    t.age("Library/Caches/Xcode/blob", days: 60)
    t.age("Library/Caches/Xcode", days: 60)
    let xcode = Rule.make(
        "id = \"t.xcode\"\nkind = \"path\"\ncost = \"rebuild\"\npaths = [\"\(t.root)/Library/Caches/Xcode\"]\n"
            + "running_apps = [\"Xcode\"]\n")
    var o = ScanOptions()
    o.home = t.root
    o.index = .off
    o.minBytes = 0
    o.ignore = IgnoreList()
    o.processCommands = { [] }
    o.openByProcesses = { [] }
    func scan(_ reads: [Set<String>?]) -> Item? {
        let left = Locked(reads)
        o.runningApps = { left.update { $0.count > 1 ? $0.removeFirst() : $0[0] } }
        return Scanner(catalog: Catalog(rules: [xcode]), options: o).runAll(progress: nil).all.items.first { $0.rule == "t.xcode" }
    }
    #expect(scan([[], ["Xcode"]])?.tier == .hot, "opened while the sizes were read")
    #expect(scan([["Xcode"], []])?.tier == .cold, "closed while the sizes were read")
    let lost = scan([[], nil])
    #expect(lost?.tier == .review, "a list that could not be read after the walk holds as one never read")
    #expect(lost?.reasons.first == Scanner.appsUnknownReason)
}

extension Rule {
    static func stub(id: String) -> Rule {
        let toml = "[[rule]]\nid = \"\(id)\"\nname = \"n\"\nbucket = \"caches\"\nkind = \"path\"\ncost = \"rebuild\"\n"
        struct F: Decodable { var rule: [Rule] }
        return try! TOMLDecoder().decode(F.self, from: toml).rule[0]
    }
}
