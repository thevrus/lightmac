// Priorities 11e: a project with a terminal or a dev server open in it is never offered, also not by the main scan.
// Temp trees only; what has projects open is injected, never read from this Mac.
import Darwin
import Foundation
import Testing

@testable import CleanKit

/// An old Rust project (40 days untouched) and the full scan of it, with `open` as what has projects open.
private struct OldCrate {
    let tree = Tree()
    var root: String { tree.root + "/dev/engine" }
    var target: String { root + "/target" }

    init() {
        tree.file("dev/engine/Cargo.toml")
        tree.file("dev/engine/src/main.rs")
        tree.file("dev/engine/target/.rustc_info.json")
        tree.file("dev/engine/target/CACHEDIR.TAG")
        tree.file("dev/engine/target/debug/engine", bytes: 2 << 20)
        let t = time(nil) - 40 * 86400
        var times = [timeval(tv_sec: t, tv_usec: 0), timeval(tv_sec: t, tv_usec: 0)]
        let all = FileManager.default.enumerator(atPath: tree.root)?.compactMap { $0 as? String } ?? []
        for rel in all.reversed() { lutimes(tree.root + "/" + rel, &times) }
    }

    func scan(open: [(path: String, by: String)]?) -> Item? {
        var o = ScanOptions()
        o.home = tree.root
        o.index = .off
        o.minBytes = 0
        o.ignore = IgnoreList()
        o.openByProcesses = { open }
        o.processCommands = { [] }
        var catalog = Catalog(rules: [cargoTarget])
        catalog.expansion = ExpansionConfig(projectRoots: [tree.root + "/dev"])
        catalog.expansion.runner = FakeGit().runner
        return Scanner(catalog: catalog, options: o).runAll(progress: nil).all.items.first { $0.path == target }
    }
}

@Test func theMainScanHoldsABuildFolderOfAProjectATerminalOrDevServerHasOpen() {
    let c = OldCrate()
    let free = c.scan(open: [])
    #expect(free?.tier.autoCleanable == true, "nothing open: the old project's folder goes in one click (\(String(describing: free)))")

    let terminal = c.scan(open: [(c.root + "/src", "zsh")])
    #expect(terminal?.tier == .hot)
    #expect(terminal?.reasons == ["a terminal is open in engine"])

    let server = c.scan(open: [(Paths.resolved(c.root), "node")])
    #expect(server?.tier == .hot && server?.reasons == ["node has engine open"], "\(String(describing: server?.reasons))")

    // Fail closed: what has projects open could not be read.
    let unknown = c.scan(open: nil)
    #expect(unknown?.tier == .warm && unknown?.reasons == ["could not check what has engine open"])

    // A terminal elsewhere, or in a folder above the project, does not hold it.
    #expect(c.scan(open: [(c.tree.root + "/dev", "zsh"), (c.tree.root + "/other", "node")])?.tier.autoCleanable == true)
}

/// The pass only ever raises a one-click tier, and leaves items that are not a project's alone.
@Test func holdingOpenProjectsRaisesOnlyOneClickTiersOfProjectFolders() {
    func item(_ path: String, _ tier: Tier) -> Item {
        Item(
            path: path, rule: "r", name: "n", group: "", bucket: "build", cost: .rebuild, tier: tier, reasons: ["was"],
            measure: Measure())
    }
    var items = [item("/p/a/target", .cold), item("/p/a/dist", .review), item("/caches/x", .junk)]
    let s = Scanner(catalog: Catalog(rules: []))
    s.holdOpenProjects(&items, projects: ["/p/a/target": "/p/a", "/p/a/dist": "/p/a"], open: { [("/p/a", "bash")] })
    #expect(items.map(\.tier) == [.hot, .review, .junk])
    #expect(items[0].reasons == ["a terminal is open in a"])
    // Used this week is no protection: the app ticks such caches, so an open project holds them too.
    var warm = [item("/p/a/target", .warm), item("/p/b/target", .warm)]
    s.holdOpenProjects(&warm, projects: ["/p/a/target": "/p/a", "/p/b/target": "/p/b"], open: { [("/p/a", "bash")] })
    #expect(warm.map(\.tier) == [.hot, .warm] && warm[1].projectHold == nil && warm[1].reasons == ["was"])
    s.holdOpenProjects(&warm, projects: ["/p/b/target": "/p/b"], open: { nil })
    #expect(warm[1].tier == .warm && warm[1].projectHold == .unchecked)
    var none = [item("/caches/x", .junk)]
    s.holdOpenProjects(
        &none, projects: [:],
        open: {
            Issue.record("read although no project folder is in the list"); return nil
        })
}

/// A project whose name starts another's is not inside it; a project reached through a link is matched by its real path.
@Test func anOpenProjectIsMatchedByWholeFoldersAndThroughLinks() throws {
    let t = Tree()
    t.dir("dev/engine")
    t.dir("dev/engine2/src")
    #expect(OldProjects.openBy(t.root + "/dev/engine", in: [(t.root + "/dev/engine2/src", "zsh")]) == nil)
    #expect(OldProjects.openBy(t.root + "/dev/engine", in: [(t.root + "/dev/engine/", "zsh")]) == "zsh")
    try FileManager.default.createSymbolicLink(atPath: t.root + "/link", withDestinationPath: t.root + "/dev/engine")
    // A process reports its real working folder; the scan may know the project by the link.
    let real = Paths.resolved(t.root + "/dev/engine")
    #expect(OldProjects.openBy(t.root + "/link", in: [(real + "/src", "node")]) == "node")
    // The one-pass form the scan uses answers the same.
    let both: Set = [t.root + "/dev/engine", t.root + "/link"]
    #expect(OldProjects.openBy(both, in: [(t.root + "/dev/engine2/src", "zsh")]).isEmpty)
    #expect(OldProjects.openBy(both, in: [(real + "/src", "node")]) == [t.root + "/dev/engine": "node", t.root + "/link": "node"])
    let window: HeldOpen = [(t.root + "/dev", .editorWindow(app: "Code"))]
    #expect(OldProjects.openBy(both, in: window).keys.sorted() == [t.root + "/dev/engine"], "an editor window on a folder above")
    #expect(OldProjects.openBy(t.root + "/dev/engine", in: window) != nil && OldProjects.openBy(t.root + "/link", in: window) == nil)
}

/// Two rules finding the same folder keep its project, so the hold still sees it.
@Test func dedupeKeepsTheProjectOfEitherCandidate() {
    let each = Scanner.Candidate(path: "/p/a/target", rule: cargoTarget, fromEach: true, project: "/p/a")
    let exact = Scanner.Candidate(path: "/p/a/target", rule: cargoTarget, fromEach: false)
    #expect(Scanner.dedupe([each, exact]).map(\.project) == ["/p/a"])
}

/// A scan asks this of every project folder against every open file: 500 folders and 30 000 open files stay quick.
@Test func holdingOpenProjectsStaysFastWithManyOpenFiles() {
    let held: HeldOpen = (0..<30_000).map { (path: "/Users/me/Library/Caches/app\($0)/file\($0)", by: .process("app")) }
    var items = (0..<500).map { i in
        Item(
            path: "/Users/me/dev/p\(i % 50)/build\(i)", rule: "r", name: "n", group: "", bucket: "build", cost: .rebuild, tier: .cold,
            reasons: [], measure: Measure())
    }
    let projects = Dictionary(uniqueKeysWithValues: items.map { ($0.path, ($0.path as NSString).deletingLastPathComponent) })
    let start = Date()
    Scanner(catalog: Catalog(rules: [])).holdOpenProjects(&items, projects: projects, open: { held })
    // A generous budget: a shared CI machine is slow, a pass per project times per open file is minutes.
    #expect(Date().timeIntervalSince(start) < 10, "took \(Date().timeIntervalSince(start)) s")
    #expect(items.allSatisfy { $0.tier == .cold })
}
