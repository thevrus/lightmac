import Foundation
import Testing

@testable import CleanKit

// R2: build output of agent worktrees is idle after 6 hours, unless open or one of the two newest checkouts.
// R3: uncommitted work delays build output its own tool marked (7 days), and still pins anything else.

private let swiftBuild = Rule.artifact("swift.build", names: [".build"], extra: "parent_any = [\"Package.swift\"]\n")
private let distFolder = Rule.artifact("web.dist", names: ["dist"], extra: "parent_any = [\"package.json\"]\n")

private func worktree(_ t: Tree, _ name: String, hours: Double) {
    let base = ".t3/worktrees/shop/" + name
    t.file(base + "/.git/HEAD", "ref: refs/heads/x\n")
    t.file(base + "/Package.swift", "// swift-tools-version:5.9\n")
    t.file(base + "/.build/build.db", bytes: 4096)
    t.file(base + "/.build/debug/Shop.o", bytes: 4096)
    t.file(base + "/Sources/main.swift", "print(1)\n")
    t.ageAll(base, days: hours / 24)
}

private let someone = RunningProcess(pid: 1, name: "launchd", cwd: "/")

private func judged(_ t: Tree, processes: [RunningProcess]?, write: Int64? = nil) -> [String: Item] {
    let cfg = config([t.root + "/.t3/worktrees"], runner: FakeGit(status: "?? .build/\0").runner)
    let found = Artifacts.find(rules: [swiftBuild], config: cfg, options: ScanOptions(), home: t.root, isolated: false)
    var items = found.map { item($0) }
    if let write { for i in items.indices { items[i].measure.newest = write } }
    let uses = Dictionary(found.compactMap { c in c.verdict?.worktree.map { (c.path, $0) } }, uniquingKeysWith: { a, _ in a })
    CleanKit.Scanner.holdAgentWorktrees(&items, uses: uses, now: ScanOptions().now, processes: { processes })
    return Dictionary(items.map { (String($0.path.dropFirst(t.root.count + 1)), $0) }, uniquingKeysWith: { a, _ in a })
}

@Test func agentWorktreeOutputIsIdleAfterSixHoursUnlessOpenOrNewest() {
    let t = Tree()
    worktree(t, "wt-a", hours: 12)
    worktree(t, "wt-b", hours: 14)
    worktree(t, "wt-c", hours: 24)
    worktree(t, "wt-now", hours: 2)
    var got = judged(t, processes: [someone])
    let c = ".t3/worktrees/shop/wt-c/.build"
    #expect(got[c]?.tier == .idle, "\(String(describing: got[c]?.reasons))")
    // The two newest checkouts (wt-now and wt-a) stay; so does one worked in 2 hours ago.
    #expect(got[".t3/worktrees/shop/wt-now/.build"]?.tier == .warm)
    #expect(got[".t3/worktrees/shop/wt-a/.build"]?.tier == .warm)
    #expect(got[".t3/worktrees/shop/wt-b/.build"]?.tier == .idle)
    // A shell open anywhere inside keeps it.
    let shell = RunningProcess(pid: 1, name: "zsh", cwd: Paths.resolved(t.root + "/.t3/worktrees/shop/wt-c/Sources"))
    got = judged(t, processes: [someone, shell])
    #expect(got[c]?.tier == .warm)
    #expect(got[c]?.reasons.first?.contains("zsh has it open") == true, "\(String(describing: got[c]?.reasons))")
}

@Test func aWorktreeOutsideTheAgentFoldersWaitsSevenDays() {
    let t = Tree()
    t.file("Developer/shop/.git/HEAD", "ref: refs/heads/x\n")
    t.file("Developer/shop/Package.swift", "// swift-tools-version:5.9\n")
    t.file("Developer/shop/.build/build.db", bytes: 4096)
    t.ageAll("Developer/shop", days: 1)
    let found = find([swiftBuild], in: t, runner: FakeGit(status: "?? .build/\0").runner)
    #expect(item(found[0]).tier == .warm)
    #expect(found[0].verdict?.worktree == nil)
}

private func rustProject(_ t: Tree, days: Double, marked: Bool = true) {
    t.file("rusty/.git/HEAD", "ref: refs/heads/main\n")
    t.file("rusty/Cargo.toml", "[package]\nname = \"rusty\"\n")
    t.file("rusty/src/main.rs", "fn main() {}\n")
    t.file("rusty/target/CACHEDIR.TAG", "Signature: 8a477f597d28d172789f06886806bc55\n")
    if marked { t.file("rusty/target/.rustc_info.json", "{}") }
    t.file("rusty/target/debug/rusty", bytes: 4096)
    t.ageAll("rusty", days: days)
}

@Test func uncommittedWorkDelaysMarkedBuildOutputToSevenDays() {
    let dirty = FakeGit(status: " M src/main.rs\0?? target/\0").runner
    let t = Tree()
    rustProject(t, days: 4)
    let four = item(find([cargoTarget], in: t, runner: dirty)[0])
    #expect(four.tier == .warm, "\(four.reasons)")
    #expect(four.reasons.first?.contains("uncommitted changes") == true)
    // A change at the project's top 4 days ago (a file renamed) is work too.
    rustProject(t, days: 30)
    t.age("rusty", days: 4)
    #expect(item(find([cargoTarget], in: t, runner: dirty)[0]).tier == .warm)
    rustProject(t, days: 8)
    let eight = item(find([cargoTarget], in: t, runner: dirty)[0])
    #expect(eight.tier <= .idle, "\(eight.tier) \(eight.reasons)")
    // Without cargo's own file, the folder may be anyone's: it waits for a person.
    let u = Tree()
    rustProject(u, days: 30, marked: false)
    #expect(item(find([cargoTarget], in: u, runner: dirty)[0]).tier == .review)
}

@Test func aDirtyProjectsDistStaysForReview() {
    let t = Tree()
    t.file("web/.git/HEAD", "ref: refs/heads/main\n")
    t.file("web/package.json", "{}")
    t.file("web/dist/launch-notes.md", bytes: 4096)
    t.ageAll("web", days: 30)
    let git = FakeGit(status: " M src/a.js\0", ignored: [t.root + "/web/dist"]).runner
    let found = find([distFolder], in: t, runner: git)
    #expect(found.count == 1 && item(found[0]).tier == .review, "\(found.map { item($0).reasons })")
}

// R4: a big build folder is checked to the end; one that cannot be read in time stays held.
@Test func aBigBuildFolderIsCheckedToTheEndAndATimedOutOneIsHeld() {
    let t = Tree()
    for i in 0..<120 { t.dir("big/target/debug/deps/d\(i)") }
    #expect(Artifacts.authoredContent(t.root + "/big/target", maxEntries: 100) == .unknown("more than 100 entries"))
    #expect(Artifacts.authoredContent(t.root + "/big/target") == nil)
    #expect(Artifacts.authoredContent(t.root + "/big/target", seconds: 0) == .unknown("it took longer than 0 s to read"))
}

// R5: Vitest tags its own cache folder; that tag is no sign of the user's files.
@Test func vitestsOwnTagIsNotTaggedByHand() {
    let t = Tree()
    let sig = "Signature: 8a477f597d28d172789f06886806bc55\n"
    for rel in ["app/node_modules/.vite/vitest", "app/node_modules/.vitest", "app/node_modules/.vitest-cache", "app/data/vitest"] {
        t.file(rel + "/CACHEDIR.TAG", sig)
        t.file(rel + "/results.json", "{}")
    }
    func tagged(_ rel: String) -> Bool { KeepSafe.taggedByHand(t.root + "/" + rel, Dir.read(t.root + "/" + rel) ?? []) }
    #expect(!tagged("app/node_modules/.vite/vitest"))
    #expect(!tagged("app/node_modules/.vitest"))
    #expect(!tagged("app/node_modules/.vitest-cache"))
    #expect(tagged("app/data/vitest"))
}

@Test func agentWorktreeOutputWrittenInTheLastSixHoursOrWithNoProcessListStays() {
    let t = Tree()
    worktree(t, "wt-a", hours: 2)
    worktree(t, "wt-b", hours: 3)
    worktree(t, "wt-c", hours: 24)
    let c = ".t3/worktrees/shop/wt-c/.build"
    #expect(judged(t, processes: [someone])[c]?.tier == .idle)
    let written = judged(t, processes: [someone], write: ScanOptions().now - 2 * 3600)[c]
    #expect(written?.tier == .warm && written?.reasons.first?.contains("written 2 h ago") == true, "\(String(describing: written))")
    for list in [nil, [RunningProcess]()] {
        let got = judged(t, processes: list)[c]
        #expect(got?.tier == .warm && got?.reasons.first?.contains("could not list the programs running") == true)
    }
}
