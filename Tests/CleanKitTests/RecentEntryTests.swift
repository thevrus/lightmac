// The entries of a Bun cache that cannot go whole because one of them must stay: which of the others may go, however new.
// Temp trees only; nothing is deleted but the trees.
import Darwin
import Foundation
import Testing

@testable import CleanKit

private let MB = 1 << 20
private let someone = ProcessCommand(pid: 1, name: "launchd", args: ["/sbin/launchd"])
private let bunRuns = ProcessCommand(pid: 9, name: "bun", args: ["bun", "install"])
private let bun = ".bun/install/cache"

/// `srv` is a server an AI tool starts with bunx and needs `dep`; `big` and `small` are nobody's.
private func tree(server: Bool = true) -> Tree {
    let t = Tree()
    for (n, mb) in [("srv", 12), ("dep", 12), ("big", 12), ("small", 2)] {
        let needs = n == "srv" ? #","dependencies":{"dep":"^1.0.0"}"# : ""
        t.file("\(bun)/\(n)@1.0.0@@@1/package.json", "{\"name\":\"\(n)\",\"version\":\"1.0.0\"\(needs)}")
        t.file("\(bun)/\(n)@1.0.0@@@1/index.js", bytes: mb * MB)
    }
    if server { t.file(".cursor/mcp.json", #"{"mcpServers":{"a":{"command":"bunx","args":["srv@latest"]}}}"#) }
    return t
}

private func scan(
    _ t: Tree, processes: [ProcessCommand]? = [someone], open: [(path: String, by: String)]? = [], daysAhead: Double = 0,
    index: IndexSettings = .off
) -> [Item] {
    var o = ScanOptions()
    o.now = Int64(time(nil)) + Int64(daysAhead * 86400)
    o.index = index
    o.home = t.root
    o.ignore = IgnoreList()
    o.minBytes = 0
    o.processCommands = { processes }
    o.openByProcesses = { open }
    let rule = Rule.make(
        "id = \"bun.cache\"\nkind = \"path\"\npaths = [\"\(t.root)/\(bun)\"]\ncost = \"redownload\"\nrebuild = \"bun install\"\n"
    )
    var catalog = Catalog(rules: [rule])
    catalog.expansion = ExpansionConfig(projectRoots: [])
    return Scanner(catalog: catalog, options: o).runAll(progress: nil).all.items
}

/// Entry names without `@1.0.0@@@1`; the whole cache is `cache`.
private func names(_ paths: [String]) -> Set<String> {
    Set(paths.map { String(($0 as NSString).lastPathComponent.split(separator: "@")[0]) })
}
private func entries(_ items: [Item]) -> Set<String> { names(items.map(\.path)).subtracting(["cache"]) }
private func offers(_ items: [Item], _ t: Tree) -> [DeepClean.Offer] { DeepClean.offers(items, home: t.root) }
private func ticked(_ items: [Item], _ t: Tree) -> Set<String> {
    names(DeepClean.ticked(offers(items, t), xcodeIsOpen: false).map(\.path))
}
private func link(_ path: String, to: String) throws {
    try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: to)
}

@Test func besideAServerThatStaysTheLargeRecentEntriesGoAndOnlyAsRecentlyUsed() throws {
    let t = tree()
    for days in [0.0, 2, 10] {
        let items = scan(t, daysAhead: days)
        let whole = try #require(items.first { $0.path == t.root + "/" + bun })
        #expect(whole.tier == .warm && whole.projectHold != nil, "the cache itself never goes")
        #expect(entries(items) == ["big"], "not the server, what it needs, or one too small for a row")
        #expect(ticked(items, t) == ["big"])
        #expect(items.allSatisfy { !$0.oneClick }, "a clean without recently used caches takes none of it")
        let big = try #require(items.first { $0.path.contains("big@") })
        #expect(big.tier == .warm && whole.bytes + big.bytes < UInt64(39 * MB), "each byte is counted once")
    }
    // Past the owner's 30 days they are cold as before, the small one too.
    let old = scan(t, daysAhead: 40)
    #expect(entries(old) == ["big", "small"] && old.filter { $0.path.contains("@") }.allSatisfy { $0.tier == .cold })
}

@Test func aCacheNothingHoldsStillGoesAsOneItem() {
    let t = tree(server: false)
    let items = scan(t)
    #expect(entries(items).isEmpty && ticked(items, t) == ["cache"])
}

@Test func noRecentEntryIsOfferedWhileBunRunsOrAFileIsOpenOrThatIsUnknown() {
    let t = tree()
    let open = t.root + "/" + bun + "/small@1.0.0@@@1/index.js"
    for items in [
        scan(t, processes: [someone, bunRuns]), scan(t, open: [(open, "node")]), scan(t, processes: nil), scan(t, processes: []),
        scan(t, open: nil),
    ] {
        #expect(entries(items).isEmpty && offers(items, t).isEmpty)
        #expect(items.count == 1 && items[0].tier == .hot)
    }
}

@Test func settingsThatCannotBeReadHoldEveryRecentEntry() {
    let t = tree()
    t.file(".cursor/mcp.json", "{not json")
    let items = scan(t)
    #expect(entries(items).isEmpty && offers(items, t).isEmpty)
}

@Test func aRecentEntryAProjectUsesStaysAlsoWhenTheLastScanSawItUnused() throws {
    let t = tree()
    let journal = ScriptedJournal()
    let index = tempIndex(journal)
    defer { try? FileManager.default.removeItem(at: index.url!.deletingLastPathComponent()) }
    #expect(entries(scan(t, index: index)) == ["big"])
    #expect(entries(scan(t, index: index)) == ["big"], "a saved read of a recent entry does not hide it")
    // bun clones it into a project, where the journal does not look: no event comes.
    t.dir("shop/node_modules")
    #expect(clonefile(t.root + "/\(bun)/big@1.0.0@@@1/index.js", t.root + "/shop/node_modules/index.js", 0) == 0)
    #expect(entries(scan(t, index: index)).isEmpty)
}

@Test func anEntryThatIsALinkIsNeverOfferedAndWhatALinkPointsAtStays() throws {
    let t = tree()
    let cache = t.root + "/" + bun
    // Outside the cache: the link is no entry, and what it points at is not reached.
    t.file("mine/index.js", bytes: 12 * MB)
    try link(cache + "/mine@1.0.0@@@1", to: t.root + "/mine")
    #expect(entries(scan(t)) == ["big"])
    // bun's own index link holds nothing; any other link to an entry does.
    t.dir("\(bun)/big")
    try link(cache + "/big/1.0.0@@@1", to: cache + "/big@1.0.0@@@1")
    #expect(entries(scan(t)) == ["big"])
    try link(cache + "/alias@1.0.0@@@1", to: cache + "/big@1.0.0@@@1")
    #expect(entries(scan(t)).isEmpty)
    try FileManager.default.removeItem(atPath: cache + "/alias@1.0.0@@@1")
    // An entry with a link into another one: both stay.
    t.file("\(bun)/uses@1.0.0@@@1/index.js", bytes: 12 * MB)
    #expect(entries(scan(t)) == ["big", "uses"])
    try link(cache + "/uses@1.0.0@@@1/lib", to: cache + "/big@1.0.0@@@1")
    #expect(entries(scan(t)).isEmpty)
}

@Test func whatChangedSinceTheScanStaysAtTheClean() throws {
    let t = tree()
    let asked = offers(scan(t), t)
    #expect(names(asked.map(\.path)) == ["big"])
    func going(_ now: [Item]) -> (paths: Set<String>, why: String?) {
        let g = DeepClean.going(asked, now: now, ignore: IgnoreList(), home: t.root)
        return (names(g.items.map(\.path)), g.refused.first?.reason)
    }
    #expect(going(scan(t)).paths == ["big"], "nothing changed")
    #expect(going(scan(t, processes: [someone, bunRuns])).paths.isEmpty, "bun started in between")
    let entry = t.root + "/\(bun)/big@1.0.0@@@1"
    #expect(going(scan(t, open: [(entry + "/index.js", "node")])).paths.isEmpty, "opened in between")
    // The same size, written later.
    let later = time(nil) + 60
    var times = [timeval(tv_sec: later, tv_usec: 0), timeval(tv_sec: later, tv_usec: 0)]
    #expect(utimes(entry + "/index.js", &times) == 0)
    let changed = going(scan(t))
    #expect(changed.paths.isEmpty && changed.why == "changed since you were asked")
    // A server that needs it now.
    t.file(".cursor/mcp.json", #"{"mcpServers":{"a":{"command":"bunx","args":["srv"]},"b":{"command":"bunx","args":["big"]}}}"#)
    #expect(going(scan(t)).paths.isEmpty)
}
