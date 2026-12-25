// A rescan reuses the content check of a build folder the journal saw no change in. Temp trees and a scripted journal
// only: nothing here reads the real home or its journal.
import Darwin
import Foundation
import Testing

@testable import CleanKit

/// Two projects, one inside the other, each with its own `node_modules`, and a scan of them that keeps an index.
private struct Projects {
    let tree = Tree()
    let journal = ScriptedJournal()
    let index: IndexSettings
    var app: String { tree.root + "/dev/app" }
    var modules: String { app + "/node_modules" }

    init() {
        index = tempIndex(journal)
        for f in [
            "dev/app/package.json", "dev/app/src/index.js", "dev/app/node_modules/left-pad/lib/index.js",
            "dev/app/node_modules/left-pad/package.json", "dev/app/web/package.json", "dev/app/web/node_modules/x/y.js",
            // A manifest at the top: someone's project, held.
            "dev/kept/package.json", "dev/kept/node_modules/Cargo.toml",
            // A tag deep down that no tool put there: held for review.
            "dev/tagged/package.json", "dev/tagged/node_modules/a/b/c/d/e/footage/CACHEDIR.TAG",
            "dev/tagged/node_modules/a/b/c/d/e/footage/take1.mov",
        ] {
            tree.file(f, bytes: 4096)
        }
    }

    func scan(index: IndexSettings? = nil, stages: (@Sendable (ScanProgress) -> Void)? = nil) -> [Item] {
        var o = ScanOptions()
        o.home = tree.root
        o.index = index ?? self.index
        o.minBytes = 0
        o.now += 300 * 86400
        o.ignore = IgnoreList()
        o.openByProcesses = { [] }
        o.processCommands = { [] }
        o.runningApps = { [] }
        var catalog = Catalog(rules: [nodeModules])
        catalog.expansion = config([tree.root + "/dev"], runner: FakeGit().runner)
        return Scanner(catalog: catalog, options: o).runAll(progress: stages).all.items.sorted { $0.path < $1.path }
    }

    func item(_ path: String, in items: [Item]) -> Item? { items.first { $0.path == path } }
}

private final class Stages: @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [ScanProgress.Stage] = []
    func add(_ p: ScanProgress) { lock.withLock { seen.append(p.stage) } }
    var judgedProjects: Bool { lock.withLock { seen.contains { if case .projects = $0 { true } else { false } } } }
}

private func same(_ a: [Item], _ b: [Item]) -> Bool {
    a.map { [$0.path, $0.tier.rawValue, $0.reasons.joined(separator: "|"), String($0.bytes)] }
        == b.map { [$0.path, $0.tier.rawValue, $0.reasons.joined(separator: "|"), String($0.bytes)] }
}

@Test func aRescanWithAChangeInAProjectFindsWhatAColdScanFinds() {
    let p = Projects()
    defer { try? FileManager.default.removeItem(at: p.index.url!.deletingLastPathComponent()) }
    let cold = p.scan(index: .off)
    #expect(p.item(p.tree.root + "/dev/kept/node_modules", in: cold)?.tier == .protected)
    #expect(p.item(p.tree.root + "/dev/tagged/node_modules", in: cold)?.tier == .review)
    #expect(p.item(p.modules, in: cold)?.tier.autoCleanable == true)

    let first = p.scan()
    #expect(same(first, cold))

    // Nothing changed: every project comes from the index, none is judged again.
    let stages = Stages()
    let unchanged = p.scan(stages: stages.add)
    #expect(!stages.judgedProjects, "an unchanged tree was judged again")
    #expect(same(unchanged, cold))

    // A change in each project: they are judged again, reusing the content checks of their build folders.
    for project in ["app", "kept", "tagged"] {
        p.tree.file("dev/\(project)/src/edit.js")
        p.journal.change(p.tree.root + "/dev/\(project)/src")
    }
    let again = Stages()
    let rescan = p.scan(stages: again.add)
    #expect(again.judgedProjects)
    #expect(same(rescan, cold))
}

@Test func aBuildFolderWithNoChangeInItIsNotReadAgain() {
    let p = Projects()
    defer { try? FileManager.default.removeItem(at: p.index.url!.deletingLastPathComponent()) }
    #expect(p.item(p.modules, in: p.scan())?.tier.autoCleanable == true)

    // A deploy key appears in node_modules, but the journal (scripted here) names only another folder of the project: the
    // project is judged again and the saved content check is used. That is what shows the folder was not read again.
    p.tree.file("dev/app/node_modules/left-pad/lib/deploy-keypair.json")
    p.journal.change(p.app + "/src")
    let reused = p.item(p.modules, in: p.scan())
    #expect(reused?.tier.autoCleanable == true, "\(String(describing: reused))")

    // The journal names a folder inside it: read again, and the key holds it.
    p.journal.change(p.modules + "/left-pad/lib")
    let read = p.item(p.modules, in: p.scan())
    #expect(read?.tier == .protected)
    #expect(read?.reasons.contains { $0.contains("deploy-keypair.json") } == true, "\(String(describing: read?.reasons))")
}

@Test func aBuildFolderReplacedInPlaceIsReadAgain() throws {
    let p = Projects()
    defer { try? FileManager.default.removeItem(at: p.index.url!.deletingLastPathComponent()) }
    _ = p.scan()
    // Another folder moved into its place, with a key in it. The journal (scripted) names only app/src; the new folder's
    // own inode tells it apart.
    let other = p.tree.root + "/elsewhere"
    p.tree.file("elsewhere/lib/deploy-keypair.json")
    try FileManager.default.removeItem(atPath: p.modules)
    try FileManager.default.moveItem(atPath: other, toPath: p.modules)
    p.journal.change(p.app + "/src")
    #expect(p.item(p.modules, in: p.scan())?.tier == .protected)
}

@Test func onlyBuildFoldersWithNoChangeAtOrBelowThemAreReused() {
    func record(_ path: String, unknown: String? = nil, stamp: String? = "s") -> Artifacts.HitRecord {
        Artifacts.HitRecord(
            path: path, rule: "r", repo: nil, nestedRepo: false, authored: nil, unknown: unknown, ignored: nil, tracked: "skip",
            stamp: stamp)
    }
    let hits = [
        record("/p/a/node_modules"), record("/p/b/node_modules"), record("/p/c/node_modules"), record("/p/d/target"),
        record("/p/e/target", unknown: "it could not be read"), record("/p/f/target", stamp: nil), record("/q/x/target"),
    ]
    var changes = JournalChanges()
    changes.folders = ["/p/a/node_modules/pkg", "/p/b/node_modules", "/p/c", "/p/d/src"]
    changes.rescan = ["/q"]
    let kept = Artifacts.untouched(hits, changes: changes).map(\.path)
    // A change inside (a) or at (b) the folder reads it again; one beside it (c, d) does not. A check that did not finish
    // (e) or has no stamp (f) is never reused, nor is a folder below one the journal could not itemize (x).
    #expect(kept == ["/p/c/node_modules", "/p/d/target"])

    // A change above a build folder's parent (a project moved away and back) reads it again; one at its parent does not.
    var above = JournalChanges()
    above.folders = ["/p", "/p/d"]
    #expect(Artifacts.untouched(hits, changes: above).map(\.path) == ["/q/x/target"])
}

@Test func aProjectMovedAwayAndBackIsReadAgain() throws {
    let p = Projects()
    defer { try? FileManager.default.removeItem(at: p.index.url!.deletingLastPathComponent()) }
    let work = p.tree.dir("dev/work")
    try FileManager.default.moveItem(atPath: p.app, toPath: work + "/app")
    let modules = work + "/app/node_modules"
    #expect(p.item(modules, in: p.scan())?.tier.autoCleanable == true)

    // Moved out, a key added, moved back: the journal names only dev/work, and the folder keeps its inode and change time.
    let away = p.tree.dir("away") + "/app"
    try FileManager.default.moveItem(atPath: work + "/app", toPath: away)
    p.tree.file("away/app/node_modules/left-pad/lib/deploy-keypair.json")
    try FileManager.default.moveItem(atPath: away, toPath: work + "/app")
    p.journal.change(work)
    #expect(p.item(modules, in: p.scan())?.tier == .protected)
}
