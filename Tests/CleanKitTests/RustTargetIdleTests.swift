// Owner ruling (2026-12-13): a Rust `target` goes `idle` when its project had no change of its own for 30 days, nothing
// has it open and it holds only build output; otherwise it keeps its tier. Temp trees only.
import Darwin
import Foundation
import Testing

@testable import CleanKit

/// One Rust project, every file dated `days` back.
private struct Crate {
    let tree = Tree()
    var root: String { tree.root + "/dev/engine" }
    var target: String { root + "/target" }

    init(repo: Bool = false, days: Double = 40) {
        tree.file("dev/engine/Cargo.toml")
        tree.file("dev/engine/src/main.rs")
        tree.file("dev/engine/target/.rustc_info.json")
        tree.file("dev/engine/target/CACHEDIR.TAG")
        tree.file("dev/engine/target/debug/.cargo-lock")
        tree.file("dev/engine/target/debug/engine", bytes: 2 << 20)
        tree.file("dev/engine/target/debug/deps/engine-1.rlib")
        if repo { tree.file("dev/engine/.git/HEAD", "ref: refs/heads/main\n") }
        date(days: days)
    }

    func date(_ rel: String? = nil, days: Double) {
        let t = time(nil) - Int(days * 86400)
        var times = [timeval(tv_sec: t, tv_usec: 0), timeval(tv_sec: t, tv_usec: 0)]
        if let rel { utimes(tree.root + "/" + rel, &times); return }
        let all = FileManager.default.enumerator(atPath: tree.root)?.compactMap { $0 as? String } ?? []
        for rel in all.reversed() { lutimes(tree.root + "/" + rel, &times) }
    }

    func item(_ tier: Tier = .warm) -> Item {
        Item(
            path: target, rule: "rust.target", name: "Rust target directories", group: "Rust", bucket: "build", cost: .rebuild,
            tier: tier, reasons: ["was \(tier)"], rebuild: "cargo build", measure: Walker.measure(target))
    }

    /// The tier after the pass, with `open` as what has projects open. `recheck` is what held a `review` target there;
    /// `guarded`, that a keep guard held it.
    func tier(
        _ tier: Tier = .warm, open: HeldOpen? = [], git: CommandRunner = FakeGit().runner,
        recheck: Verdict.Recheck? = nil, guarded: Bool = false, seconds: Double = Scanner.rustCheckSeconds
    ) -> (Tier, [String]) {
        var o = ScanOptions()
        o.home = tree.root
        var items = [item(tier)]
        Scanner(catalog: Catalog(rules: [cargoTarget]), options: o).idleRustTargets(
            &items, open: { open }, git: Git(runner: git), guarded: guarded ? [target] : [],
            rechecked: recheck.map { [target: $0] } ?? [:], seconds: seconds)
        return (items[0].tier, items[0].reasons)
    }
}

@Test func anUntouchedRustTargetGoesIdle() {
    let c = Crate()
    let (tier, why) = c.tier()
    #expect(tier == .idle)
    #expect(why.first?.hasPrefix("nothing in engine changed for 40 d") == true, "\(why)")
    #expect(c.tier(.review, recheck: .contents).0 == .idle, "a target held for review only because it could not be read in full goes too")
    #expect(Crate(repo: true).tier().0 == .idle, "in a clean repository, git tracking nothing in it")
}

@Test func aRustTargetKeepsItsTierWhenTheProjectWasWorkedIn() {
    let c = Crate()
    c.date("dev/engine/src/main.rs", days: 10)
    #expect(c.tier() == (.warm, ["was warm"]))
    // A commit is work too.
    let r = Crate(repo: true)
    r.date("dev/engine/.git/HEAD", days: 3)
    #expect(r.tier().0 == .warm)
    // A file added, renamed or removed at the project's top (the scorecard's trap `target-dirty-4-days`).
    let top = Crate(repo: true)
    top.date("dev/engine", days: 4)
    #expect(top.tier(git: FakeGit(status: " M src/main.rs\0").runner).0 == .warm)
    // A build into the folder within the month is use (`cargo run` builds first).
    let b = Crate()
    b.date("dev/engine/target/debug/engine", days: 1)
    #expect(b.tier() == (.warm, ["was warm"]))
    b.date("dev/engine/target/debug/engine", days: 29)
    #expect(b.tier().0 == .warm)
    b.date("dev/engine/target/debug/engine", days: 31)
    #expect(b.tier().0 == .idle)
}

@Test func aRustTargetKeepsItsTierWhileSomethingHasTheProjectOpen() {
    let c = Crate()
    #expect(c.tier(open: [(c.root + "/src", "zsh")]).0 == .warm, "a terminal in it")
    #expect(c.tier(open: [(c.target + "/debug/engine", "engine")]).0 == .warm, "a program running from it")
    #expect(c.tier(open: [(c.tree.root + "/dev", .editorWindow(app: "Code"))]).0 == .warm, "an editor on a folder above it")
    #expect(c.tier(open: [(c.tree.root + "/dev", "zsh")]).0 == .idle, "a shell above it is not in it")
    #expect(c.tier(open: nil).0 == .warm, "what has it open could not be read")
}

@Test func aRustTargetKeepsItsTierUnlessItHoldsOnlyBuildOutputAndGitAgrees() {
    let c = Crate()
    c.tree.file("dev/engine/target/notes.md", "mine")
    c.date(days: 40)
    #expect(c.tier().0 == .warm, "a file a build does not write")
    let k = Crate()
    k.tree.file("dev/engine/target/deploy/engine-keypair.json", "{}")
    k.date(days: 40)
    #expect(k.tier(.review, recheck: .contents).0 == .review, "a key")
    let r = Crate(repo: true)
    #expect(r.tier(git: FakeGit(tracked: ["target"]).runner).0 == .warm, "git tracks files in it")
    #expect(r.tier(git: FakeGit(fail: true).runner).0 == .warm, "git could not answer")
    #expect(r.tier(git: FakeGit(status: " M src/main.rs\0").runner).0 == .idle, "old uncommitted work, cargo's marker")
}

@Test func onlyWarmAndReviewRustTargetsAreRaised() {
    let c = Crate()
    for t in [Tier.hot, .protected, .cold, .junk] { #expect(c.tier(t).0 == t, "\(t)") }
    // Other build folders are not this ruling's.
    var o = ScanOptions()
    o.home = c.tree.root
    var other = c.item()
    other.rule = "rust.target-custom"
    var items = [other]
    Scanner(catalog: Catalog(rules: [cargoTarget]), options: o).idleRustTargets(&items, open: { [] }, git: Git(runner: FakeGit().runner))
    #expect(items[0].tier == .warm)
}

/// A nested repository's files are left out of the project's look (`Artifacts.lastEdit` skips them as a checkout of
/// their own), so its last edit is unknown: the target keeps its tier. Reading only the nested `HEAD`, `index` and
/// `logs/HEAD` would see commits and staging but not an edit still in its working files.
@Test func aRustTargetKeepsItsTierWhenTheProjectHoldsARepositoryOfItsOwn() {
    let c = Crate()
    c.tree.file("dev/engine/vendor/lib/.git/HEAD", "ref: refs/heads/main\n")
    c.tree.file("dev/engine/vendor/lib/src/lib.rs")
    c.date(days: 40)
    #expect(c.tier().0 == .warm)
    // As a submodule (`.git` is a file) too.
    let s = Crate()
    s.tree.file("dev/engine/vendor/lib/.git", "gitdir: ../../.git/modules/lib\n")
    s.date(days: 40)
    #expect(s.tier().0 == .warm)
}

@Test func aRustTargetKeepsItsTierWhenItsProjectCannotBeReadInFullOrInTime() {
    let c = Crate()
    c.tree.file("dev/engine/secret/a.rs")
    c.date(days: 40)
    #expect(c.tier().0 == .idle)
    chmod(c.root + "/secret", 0)
    defer { chmod(c.root + "/secret", 0o755) }
    #expect(c.tier().0 == .warm, "a folder that cannot be read is not proven idle")
    chmod(c.root + "/secret", 0o755)
    #expect(c.tier().0 == .idle)
    #expect(c.tier(seconds: 0).0 == .warm, "out of time")
}

/// review -> idle only for a hold this pass asks again; never for one a keep guard set.
@Test func aRustTargetHeldForReviewIsRaisedOnlyWhenThisPassRechecksWhy() {
    let c = Crate()
    #expect(c.tier(.review).0 == .review, "a hold this pass does not ask again (a hand-made tag, a rule's own tier)")
    #expect(c.tier(.review, recheck: .contents).0 == .idle)
    #expect(c.tier(.review, recheck: .git).0 == .review, "git's answers outside a repository cannot be asked again")
    let r = Crate(repo: true)
    #expect(r.tier(.review, recheck: .git).0 == .idle, "git asked again, and it tracks nothing there")
    #expect(r.tier(.review, git: FakeGit(fail: true).runner, recheck: .git).0 == .review, "git still cannot answer")
    for t in [Tier.warm, .review] {
        #expect(c.tier(t, recheck: .contents, guarded: true).0 == t, "a keep guard held it: \(t)")
    }
}

/// The marks the walk sets: which `review` holds the pass may lift.
@Test func theArtifactWalkMarksOnlyHoldsTheRustPassAsksAgain() {
    let t = Tree()
    t.file("rusty/.git/HEAD", "ref: refs/heads/main\n")
    t.file("rusty/Cargo.toml")
    t.file("rusty/target/CACHEDIR.TAG", "Signature: 8a477f597d28d172789f06886806bc55\n")
    t.file("rusty/target/debug/rusty", bytes: 4096)
    t.ageAll("rusty", days: 40)
    // No cargo marker beside uncommitted work: held for review, and git is asked again.
    let dirty = find([cargoTarget], in: t, runner: FakeGit(status: " M src/main.rs\0").runner)[0]
    #expect(dirty.verdict?.floor == .review && dirty.verdict?.rechecked == .git)
    #expect(find([cargoTarget], in: t, runner: FakeGit(fail: true).runner)[0].verdict?.rechecked == .git)
    // A hand-made tag inside is not asked again.
    t.file("rusty/target/mine/CACHEDIR.TAG", "Signature: 8a477f597d28d172789f06886806bc55\n")
    t.file("rusty/target/mine/notes.mov")
    let tagged = find([cargoTarget], in: t, runner: FakeGit().runner)[0]
    #expect(tagged.verdict?.floor == .review && tagged.verdict?.rechecked == nil)
}

/// Every keep guard marks what it holds, even when it was held for review already, and a merge keeps the mark.
@Test func keepGuardsMarkWhatTheyHold() {
    let t = Tree()
    let parent = Candidate(
        path: t.root + "/dev/engine/target", rule: cargoTarget, fromEach: false, verdict: Verdict(floor: .review, rechecked: .contents))
    var inner = Candidate(path: t.root + "/dev/engine/target/run", rule: cargoTarget, fromEach: false)
    inner.verdict = Verdict(floor: .hot)
    let out = Scanner.guardParents([parent, inner], running: [])
    #expect(out[0].verdict?.guarded == true, "\(out.map { ($0.path, $0.verdict?.guarded, $0.verdict?.floor) })")
    #expect(out[0].verdict?.floor == .review)
    let merged = Verdict.strictest(Verdict(floor: .review, rechecked: .contents), Verdict(floor: .review, guarded: true))
    #expect(merged?.guarded == true)
    #expect(Verdict.strictest(Verdict(floor: .review, rechecked: .contents), Verdict(floor: .review))?.rechecked == nil)
}

/// The full scan reads what has a project open through `ScanOptions`, so a test is never judged by other tests' processes.
@Test func aFullScanAsksTheInjectedProcessListWhatHasAProjectOpen() {
    let c = Crate()
    // Worked in yesterday: the walk holds the target `warm`, and the pass looks at it.
    c.date("dev/engine/src/main.rs", days: 1)
    var o = ScanOptions()
    o.home = c.tree.root
    o.index = .off
    o.minBytes = 0
    o.ignore = IgnoreList()
    let asked = StopFlag()
    let src = c.root + "/src"
    o.openByProcesses = {
        asked.stop()
        return [(src, "zsh")]
    }
    o.processCommands = { [] }
    var catalog = Catalog(rules: [cargoTarget])
    catalog.expansion = ExpansionConfig(projectRoots: [c.tree.root + "/dev"])
    catalog.expansion.runner = FakeGit().runner
    let got = Scanner(catalog: catalog, options: o).runAll(progress: nil).all.items.first { $0.path == c.target }
    // Its age alone would leave it `warm`, which the app ticks: the open terminal holds it.
    #expect(got?.tier == .hot && got?.projectHold == .open("zsh"), "\(String(describing: got?.reasons))")
    #expect(asked.stopped, "the injected list was read")
}

/// Running a binary writes nothing to the folder: a link to one from a `bin` folder programs run from holds it.
@Test func aRustTargetALinkRunsABinaryFromKeepsItsTier() throws {
    let c = Crate()
    c.tree.dir("bin")
    try FileManager.default.createSymbolicLink(atPath: c.tree.root + "/bin/engine", withDestinationPath: c.target + "/debug/engine")
    #expect(c.tier().0 == .warm)
    #expect(
        CleanKit.Scanner.binLinks(home: c.tree.root, dirs: [c.tree.root + "/bin"]) == [Paths.resolved(c.target + "/debug/engine")])
    // A link elsewhere leaves it to the other checks; a folder that cannot be read raises nothing.
    try FileManager.default.removeItem(atPath: c.tree.root + "/bin/engine")
    try FileManager.default.createSymbolicLink(atPath: c.tree.root + "/bin/other", withDestinationPath: "/usr/bin/true")
    #expect(c.tier().0 == .idle)
    chmod(c.tree.root + "/bin", 0)
    defer { chmod(c.tree.root + "/bin", 0o755) }
    #expect(CleanKit.Scanner.binLinks(home: c.tree.root, dirs: [c.tree.root + "/bin"]) == nil)
    #expect(c.tier().0 == .warm)
}
