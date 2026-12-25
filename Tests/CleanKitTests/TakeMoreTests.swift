// What a clean may take of package caches in use lately and of simulators, and what holds them.
import Foundation
import Testing

@testable import CleanKit

private let MB = 1 << 20
private let bun = ".bun/install/cache"
private let brew = "Library/Caches/Homebrew/downloads"
private let someone = ProcessCommand(pid: 1, name: "launchd", args: ["/sbin/launchd"])
private func shipped(_ id: String) -> Rule { Catalog.load(from: rulesRoot).rules.first { $0.id == id }! }

private func cache(_ t: Tree, _ rel: String, rule: String, tier: Tier = .warm) -> Item {
    Item(
        path: t.root + "/" + rel, rule: rule, name: "cache", group: "g", bucket: "caches", cost: .redownload, tier: tier,
        reasons: [], rebuild: "again", measure: Walker.measure(t.root + "/" + rel))
}

private func hold(
    _ item: Item, processes: [ProcessCommand]? = [someone], open: [(path: String, by: String)]? = [], kept: [String] = [],
    agents: [(path: String, by: String)]? = [], configs: ConfigStarts? = ConfigStarts()
) -> Item {
    var items = [item]
    Scanner(catalog: Catalog(rules: [])).holdWholeCaches(
        &items, processes: processes, open: { open }, kept: kept, agents: { agents }, configs: { configs })
    return items[0]
}

private func bunTree() -> Tree {
    let t = Tree()
    for n in ["srv", "other"] {
        t.file("\(bun)/\(n)@1.0.0@@@1/package.json", "{\"name\":\"\(n)\",\"version\":\"1.0.0\"}")
        t.file("\(bun)/\(n)@1.0.0@@@1/index.js", bytes: 2 * MB)
    }
    return t
}

@Test func aCacheWithAnEntryThatMustStayNeverGoesWhole() {
    let t = bunTree()
    let entry = t.root + "/\(bun)/srv@1.0.0@@@1"
    for tier in [Tier.cold, .idle, .warm] {
        let whole = cache(t, bun, rule: "bun.cache", tier: tier)
        #expect(hold(whole).tier == tier && hold(whole).projectHold == nil, "nothing holds it")
        let held = [
            hold(whole, configs: ConfigStarts(bunx: ["srv"])), hold(whole, configs: ConfigStarts(bunx: nil)), hold(whole, configs: nil),
            hold(whole, agents: [(entry + "/index.js", "my.agent")]), hold(whole, agents: nil), hold(whole, kept: [entry + "/index.js"]),
        ]
        for h in held {
            #expect(h.tier == .warm && h.projectHold != nil && h.reasons.first?.hasPrefix("part of it stays") == true)
            #expect(!h.oneClick && DeepClean.offers([h], home: t.root).isEmpty)
        }
    }
}

@Test func aCacheWrittenJustNowIsInUseOnlyWhileItsToolRunsOrAFileInItIsOpen() {
    let t = bunTree()
    t.file("\(brew)/a.bottle.tar.gz", bytes: 2 * MB)
    for (rel, rule, tool) in [(bun, "bun.cache", "bun"), (brew, "system.homebrew-cache", "brew")] {
        let item = cache(t, rel, rule: rule)
        #expect(hold(item).tier == .warm)
        #expect(hold(item, processes: [someone, ProcessCommand(pid: 2, name: tool, args: [tool, "install"])]).tier == .hot)
        #expect(hold(item, open: [(item.path + "/a.bottle.tar.gz", "curl")]).tier == .hot)
        #expect(hold(item, processes: nil).tier == .hot && hold(item, processes: []).tier == .hot, "unread counts as in use")
        #expect(hold(item, open: nil).tier == .hot)
    }
    let s = Scanner(catalog: Catalog(rules: []))
    var m = Measure()
    m.newest = s.options.now - 60
    #expect(s.classify(shipped("bun.cache"), m, running: []).0 == .warm)
    #expect(s.classify(shipped("system.homebrew-cache"), m, running: []).0 == .warm)
    #expect(s.classify(shipped("pnpm.store"), m, running: []).0 == .hot, "every other cache still waits an hour")
}

@Test func aLargePackageCacheStartsTickedAndAnotherLargeDownloadDoesNot() {
    let t = Tree()
    func offer(_ rule: String) -> DeepClean.Offer? {
        var item = cache(t, "x", rule: rule)
        item.measure.bytes = 9_000_000_000
        return DeepClean.offers([item], home: t.root).first
    }
    #expect(offer("bun.cache") != nil && offer("bun.cache")?.hard == nil)
    #expect(offer("pnpm.store")?.hard != nil)
    let made = Scanner(catalog: Catalog(rules: [])).item(
        for: .init(path: t.root, rule: shipped("system.homebrew-cache"), fromEach: false), measure: Measure(), running: [])
    #expect(made.rebuild != nil, "Homebrew's downloads say how they come back")
}

// MARK: Simulators

private let devices = "Library/Developer/CoreSimulator/Devices"

private func device(_ t: Tree, _ id: String, _ more: [String: Any] = ["state": 1]) {
    let base: [String: Any] = ["UDID": id, "name": id, "runtime": "com.apple.CoreSimulator.SimRuntime.iOS-27-0"]
    plist(t, "\(devices)/\(id)/device.plist", base.merging(more) { $1 })
    for leaf in Providers.simulatorLeaves { t.file("\(devices)/\(id)/data/\(leaf.place)/x/blob", bytes: 4096) }
    for own in ["Media/DCIM/a.heic", "Containers/Data/Application/A/Library/Caches/a", "Library/Preferences/a.plist"] {
        t.file("\(devices)/\(id)/data/\(own)")
    }
}

@Test func onlyTheSystemDataOfASimulatorThatIsShutDownIsFound() {
    let t = Tree()
    device(t, "OFF")
    device(t, "KEPT", ["state": 1, "isDeleted": false])
    device(t, "BOOTED", ["state": 3])
    device(t, "DELETED", ["state": 1, "isDeleted": true])
    device(t, "NOSTATE", [:])
    device(t, "ODD", ["state": "1"])
    device(t, "NEVER", ["state": 1, "lastBootedAt": Date(timeIntervalSince1970: -62_135_596_800)])
    device(t, "MISMATCH", ["state": 1, "UDID": "SOMEONE-ELSE"])
    let rule = shipped("clmfm.simulator.system-data")
    let found = Providers.simulatorSystemData(rule, home: t.root)
    let want = ["OFF", "KEPT"].flatMap { d in Providers.simulatorLeaves.map { "\(t.root)/\(devices)/\(d)/data/\($0.place)" } }
    #expect(Set(found.map(\.path)) == Set(want))
    // While a simulator, Xcode or a test runs, all of it waits; so does all of it when the open apps are unknown.
    let s = Scanner(catalog: Catalog(rules: []))
    for app in ["launchd_sim", "Simulator", "Xcode", "xcodebuild"] {
        #expect(found.allSatisfy { s.item(for: $0, measure: Measure(), running: [app]).tier == .hot })
    }
    #expect(
        Scanner.heldWhileAppsUnknown(found, running: nil).allSatisfy { s.item(for: $0, measure: Measure(), running: []).tier == .review })
}

@Test func aLinkOnTheWayToASimulatorsDataIsNotFollowed() throws {
    let t = Tree()
    device(t, "OFF")
    let fm = FileManager.default
    let base = "\(t.root)/\(devices)/OFF/data"
    t.file("Elsewhere/diagnostics/mine.txt")
    try fm.removeItem(atPath: base + "/var/db")
    try fm.createSymbolicLink(atPath: base + "/var/db", withDestinationPath: t.root + "/Elsewhere")
    try fm.removeItem(atPath: base + "/Library/Caches")
    t.dir("\(devices)/OFF/data/Library/Caches")
    let found = Providers.simulatorSystemData(shipped("clmfm.simulator.system-data"), home: t.root).map(\.path)
    #expect(found == [base + "/private/var/MobileAsset/AssetsV2"], "an empty folder is not listed either")
}

@Test func hidingSimulatorsHidesTheSystemDataInThem() {
    func item(_ path: String, _ rule: String) -> Item {
        Item(
            path: path, rule: rule, name: "n", group: "", bucket: "xcode", cost: .redownload, tier: .idle, reasons: [], rebuild: nil,
            measure: Measure())
    }
    let items = [
        item("/h/Devices/A/data/Library/Caches", "clmfm.simulator.system-data"), item("/h/Devices/A", "simulator.devices"),
        item("/h/Devices/AB/data/Library/Caches", "clmfm.simulator.system-data"),
    ]
    #expect(IgnoreList(rules: ["simulator.devices"]).apply(items).isEmpty)
    #expect(IgnoreList(rules: ["other"]).apply(items).count == 3)
    // A plan on screen holds no whole simulator, only the data in it.
    #expect(IgnoreList(rules: ["simulator.devices"]).apply([items[0]]).isEmpty)
    #expect(Item.partsGoing(with: [items[1]], in: items) == [items[0].path])
    #expect(Item.partsGoing(with: [items[0]], in: items).isEmpty)
}
