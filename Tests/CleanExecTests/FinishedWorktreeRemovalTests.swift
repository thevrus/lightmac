import Foundation
import Testing

@testable import CleanExec
@testable import CleanKit

// A finished agent worktree from the shipped rules to the Trash and back, with the real git on a fixture tree.

private struct FinishedWorktree {
    let f = Fixture()
    let shop: String, tree: String
    let catalog: Catalog
    let options: ScanOptions
    let remover: TrashRemover

    init(_ rel: String) throws {
        shop = f.home + "/Developer/shop"
        tree = f.home + "/" + rel
        f.file("Developer/shop/.gitignore", "node_modules/\n.build/\n.claude/\n")
        f.file("Developer/shop/Package.swift", "// swift-tools-version:5.9\n")
        f.file("Developer/shop/package.json", "{}")
        try #require(HandPickSafetyTests.git(shop, "init", "-q", "-b", "main") == 0)
        try #require(HandPickSafetyTests.git(shop, "add", ".") == 0)
        try #require(HandPickSafetyTests.git(shop, "commit", "-q", "-m", "one") == 0)
        try #require(HandPickSafetyTests.git(shop, "worktree", "add", "-q", "-b", "done", tree) == 0)
        f.file(rel + "/node_modules/x/index.js", "x")
        f.file(rel + "/.build/debug/Shop.o", "o")

        let ids = ["clmfm.agent-worktrees", "node.modules", "swift.build"]
        var catalog = Catalog(rules: Catalog.load(from: SafetyNeverTests.rulesFolder).rules.filter { ids.contains($0.id) })
        try #require(catalog.rules.count == ids.count)
        catalog.expansion = ExpansionConfig(projectRoots: [f.home + "/Developer", f.home + "/.t3/worktrees"])
        self.catalog = catalog
        var o = ScanOptions()
        o.now = Int64(time(nil)) + 8 * 86_400
        o.home = f.home
        o.index.url = nil
        o.ignore = IgnoreList()
        options = o
        remover = f.remover()
        let now = o.now
        remover.worktreeRefusal = {
            AgentWorktrees.refusal($0, runner: .live, now: now, processes: { [RunningProcess(pid: 1, name: "launchd", cwd: "/")] })
        }
    }

    func plan(picked: Set<String>) -> (report: Report, plan: RemovalPlan) {
        remover.plan(scanning: catalog, options: options, maxTier: .idle, picked: picked)
    }
}

/// In `~/.t3/worktrees` the scan lists the build folders inside a worktree too; below a project's `.claude` it does not.
@Test(arguments: ["Developer/shop/.claude/worktrees/done", ".t3/worktrees/shop/done"])
func aPickedWorktreeMovesToTheTrashAndComesBackWorking(_ rel: String) throws {
    let w = try FinishedWorktree(rel)
    let (report, unpicked) = w.plan(picked: [])
    let found = try #require(report.items.first { $0.path == w.tree }, "\(report.items.map(\.path))")
    #expect(found.tier == .review && found.projectHold == nil && !unpicked.items.contains { $0.path == w.tree })

    let plan = w.plan(picked: [w.tree]).plan
    #expect(plan.items.map(\.path) == [w.tree], "what is in it goes with it, counted once: \(plan.refused)")
    let record = try w.remover.executeNow(plan)
    #expect(record.moved.count == 1 && lstatOf(w.tree) == nil, "\(record.refused)")
    try #require(HandPickSafetyTests.git(w.shop, "rev-parse", "-q", "--verify", "refs/heads/done") == 0)

    #expect(try w.remover.undoNow(record.id).failed.isEmpty)
    try #require(HandPickSafetyTests.git(w.tree, "diff", "--quiet", "HEAD") == 0)
    #expect(w.plan(picked: []).report.items.contains { $0.path == w.tree })
}

/// Git's index is not in the folder: nothing the remover compares with its plan changes here, only what git says.
@Test func aWorktreeThatGainedWorkAfterThePlanIsNotMoved() throws {
    let w = try FinishedWorktree("Developer/shop/.claude/worktrees/done")
    let plan = w.plan(picked: [w.tree]).plan
    try #require(plan.items.map(\.path) == [w.tree])
    let before = w.remover.guardian.snapshot(w.tree)
    try #require(HandPickSafetyTests.git(w.tree, "rm", "-q", "--cached", "package.json") == 0)
    try #require(before != nil && w.remover.guardian.snapshot(w.tree) == before, "the folder itself is as it was planned")

    let record = try w.remover.executeNow(plan)
    #expect(record.moved.isEmpty && lstatOf(w.tree) != nil)
    #expect(record.refused.contains { $0.path == w.tree && $0.reason.hasPrefix("it was used since the scan") }, "\(record.refused)")
}
