// Build folders on the Developer page: what the complete read offers and what keeps a folder. Temp trees only.
import Darwin
import Foundation
import Synchronization
import Testing

@testable import CleanKit

/// A temp tree with one old Rust project. Everything in it is dated ten days back, like a project left alone.
private struct Rusty {
    let tree = Tree()
    var root: String { tree.root + "/dev/engine" }
    var target: String { root + "/target" }

    init() {
        tree.file("dev/engine/Cargo.toml")
        tree.file("dev/engine/src/main.rs")
        tree.file("dev/engine/target/.rustc_info.json")
        tree.file("dev/engine/target/CACHEDIR.TAG")
        tree.file("dev/engine/target/debug/.cargo-lock")
        tree.file("dev/engine/target/debug/engine", bytes: 2 << 20)
        tree.file("dev/engine/target/debug/deps/engine-1.rlib")
        age()
    }

    func age(days: Double = 10) { ageAll(tree.root, days: days) }

    func group(_ git: CommandRunner = .none, processes: [RunningProcess] = [], ignore: IgnoreList = IgnoreList()) -> BuildFolderGroup {
        var c = Catalog(rules: [cargoTarget])
        c.expansion = config([tree.root + "/dev"], runner: git)
        var g = BuildFolderGroup(catalog: c)
        g.home = tree.root
        g.isolated = false
        g.ignore = ignore
        g.processes = { processes }
        return g
    }

    func state(_ g: BuildFolderGroup? = nil, stop: StopFlag = StopFlag()) -> BuildFolder.State? {
        (g ?? group()).check([target], project: root, stop: stop).first?.state
    }
}

private func ageAll(_ root: String, days: Double) {
    let t = time(nil) - Int(days * 86400)
    var times = [timeval(tv_sec: t, tv_usec: 0), timeval(tv_sec: t, tv_usec: 0)]
    let all = FileManager.default.enumerator(atPath: root)?.compactMap { $0 as? String } ?? []
    for rel in all.reversed() { lutimes(root + "/" + rel, &times) }
    utimes(root, &times)
}

private func why(_ s: BuildFolder.State?) -> String {
    if case .held(let why)? = s { return why }
    return String(describing: s)
}

@Test func aBuildFolderIsListedUncheckedAndOfferedOnlyAfterTheCompleteRead() throws {
    let r = Rusty()
    let listed = try #require(r.group().list().first)
    #expect(listed.path == r.target && listed.state == .unchecked, "listing alone offers nothing")
    #expect(listed.projectName == "engine" && listed.bytes >= 2 << 20)
    #expect(r.state() == .offered)

    let stop = StopFlag()
    stop.stop()
    #expect(r.state(stop: stop) == .unchecked, "a check that was stopped offers nothing")
}

@Test func anEditDeepInTheProjectHoldsTheFolderAtTheCheck() throws {
    let r = Rusty()
    // Below the three levels the list looks at, and edited just now. The folders around it stay old.
    let deep = r.tree.file("dev/engine/src/a/b/c/d/lib.rs")
    r.age()
    utimes(deep, nil)
    #expect(r.group().list().first?.lastWorked ?? 0 < Int64(time(nil)) - 3600, "the list's bounded look misses it")
    #expect(why(r.state()).contains("you were working in engine"))
}

@Test func packagesInstalledBesideTheBuildFolderAreNoEditAndAreNotRead() throws {
    let r = Rusty()
    r.tree.file("dev/engine/web/package.json")
    let installed = r.tree.file("dev/engine/web/node_modules/left-pad/index.js")
    r.age()
    utimes(installed, nil)
    var c = Catalog(rules: [cargoTarget, nodeModules])
    c.expansion = config([r.tree.root + "/dev"])
    var g = BuildFolderGroup(catalog: c)
    g.home = r.tree.root
    g.isolated = false
    g.ignore = IgnoreList()
    g.processes = { [] }
    let state = g.check([r.target], project: r.root).first?.state
    #expect(state == .offered, "an install is not the user working: \(String(describing: state))")

    // Wherever the matcher knows a folder, nothing inside it is listed, even with nothing to skip by path.
    let reads = Mutex<[String]>([])
    let edits = Artifacts.lastEdit(
        r.root, skipping: [], budget: .max, matcher: ArtifactMatcher([cargoTarget, nodeModules]),
        read: { dir in
            reads.withLock { $0.append(dir) }
            return Dir.read(dir)
        })
    #expect(edits.complete && edits.newest < Int64(time(nil)) - 3600)
    let node = r.root + "/web/node_modules"
    #expect(!reads.withLock { $0 }.contains { $0.hasPrefix(node + "/") }, "\(reads.withLock { $0 })")
}

@Test func aStoppedLookReadsTheProjectFolderOnlyAndARunOutBudgetIsIncomplete() {
    let r = Rusty()
    let stop = StopFlag()
    stop.stop()
    let reads = Mutex<[String]>([])
    let edits = Artifacts.lastEdit(
        r.root, skipping: [], budget: .max, stop: stop,
        read: { dir in
            reads.withLock { $0.append(dir) }
            return Dir.read(dir)
        })
    #expect(reads.withLock { $0 } == [r.root] && !edits.complete)
    #expect(!Artifacts.lastEdit(r.root, skipping: [], budget: 1).complete)
    #expect(Artifacts.lastEdit(r.root, skipping: [], budget: .max).complete)
}

@Test func gitIsAskedWithoutOptionalLocks() throws {
    let asked = Mutex<[[String]]>([])
    let probe = Git(
        runner: CommandRunner { argv, _ in
            asked.withLock { $0.append(argv) }
            return nil
        })
    // Every question Git asks carries the flag, whoever built it (Artifacts, Dependencies, old projects, Rust targets).
    _ = probe.dirtyFiles("/x", ignoringUntracked: [])
    _ = probe.head("/x")
    _ = probe.isPristine("/x")
    _ = Dependencies.changedTrackedFiles("/x", git: probe)
    _ = probe.runner.run(["du", "-s", "/x"], 1)
    let all = asked.withLock { $0 }
    #expect(all.filter { $0.first == "git" }.count == 4)
    #expect(all.filter { $0.first == "git" }.allSatisfy { $0.dropFirst().first == "--no-optional-locks" })
    #expect(all.last == ["du", "-s", "/x"], "other commands pass as given")

    // The check itself: every git call it makes carries the flag.
    let r = Rusty()
    r.tree.file("dev/engine/.git/HEAD")
    r.age()
    let calls = Mutex<[[String]]>([])
    var c = Catalog(rules: [cargoTarget])
    c.expansion = config(
        [r.tree.root + "/dev"],
        runner: CommandRunner { argv, _ in
            calls.withLock { $0.append(argv) }
            return nil
        })
    var g = BuildFolderGroup(catalog: c)
    g.home = r.tree.root
    g.isolated = false
    g.ignore = IgnoreList()
    g.processes = { [] }
    _ = g.check([r.target], project: r.root)
    let git = calls.withLock { $0 }.filter { $0.first == "git" }
    #expect(!git.isEmpty && git.allSatisfy { $0.dropFirst().first == "--no-optional-locks" })
}

/// One deep file each, below where the shared scan stops looking (4 levels).
@Test(arguments: [
    ("id_ed25519", "holds a key"), ("deploy-keypair.json", "holds a keypair file"), (".env.local", "holds settings with secrets"),
    ("main.rs", "may be your own work"), ("plan.docx", "may be your own work"), ("Cargo.toml", "may be your own work"),
    ("app.sqlite", "holds a database"), (".git/HEAD", "holds a repository"), ("mirror/refs/heads/x", "holds a git repository"),
])
func aDeepFileOfTheUsersKeepsTheFolder(_ file: String, _ reason: String) {
    let r = Rusty()
    let deep = "dev/engine/target/debug/a/b/c/d/e/f/"
    r.tree.file(deep + file)
    if file.hasPrefix("mirror") {
        r.tree.file(deep + "mirror/HEAD")
        r.tree.dir(deep + "mirror/objects")
    }
    r.age()
    #expect(why(r.state()).contains(reason), "\(why(r.state()))")
}

@Test func aPrivateKeyIsToldFromACertificateByWhatItSays() {
    let r = Rusty()
    r.tree.file("dev/engine/target/debug/x/ca.pem", "-----BEGIN CERTIFICATE-----")
    r.age()
    #expect(r.state() == .offered)
    r.tree.file("dev/engine/target/debug/x/server.pem", "-----BEGIN EC PRIVATE KEY-----")
    r.age()
    #expect(why(r.state()).contains("a private key"))
}

@Test func aFolderTaggedByHandDeepInsideKeepsTheFolder() {
    let r = Rusty()
    r.tree.file("dev/engine/target/a/b/c/d/e/data/CACHEDIR.TAG")
    r.tree.file("dev/engine/target/a/b/c/d/e/data/take1.wav")
    r.age()
    #expect(why(r.state()).contains("holds data, marked as a cache"))
}

@Test func whatCannotBeReadKeepsTheFolderAndLinksAreNotFollowed() {
    let r = Rusty()
    r.tree.file("elsewhere/notes.rs")
    symlink(r.tree.root + "/elsewhere", r.target + "/debug/link")
    r.age()
    #expect(r.state() == .offered, "what a link points to is not in the folder")
    let locked = r.tree.dir("dev/engine/target/debug/locked")
    r.age()
    chmod(locked, 0)
    defer { chmod(locked, 0o755) }
    #expect(why(r.state()).contains("could not read everything inside it"))
    #expect(BuildOutput(root: r.target, git: Git(runner: .none), rule: "rust.target").read() != .onlyOutput, "nor by the read itself")
}

/// A folder in iCloud inside is never opened: what it holds may be new, so the build folder stays.
@Test func aFolderInICloudInsideKeepsTheFolder() {
    let r = Rusty()
    let deps = r.target + "/debug/deps"
    #expect(r.state() == .offered)
    var st = stat()
    lstat(deps, &st)
    #expect(chflags(deps, st.st_flags | UInt32(UF_NODUMP)) == 0)
    Dataless.$testFlag.withValue(UInt32(UF_NODUMP)) {
        #expect(why(r.state()).contains("part of it is in iCloud and was not read"))
    }
}

@Test func whatABuildScriptWroteIsNotTheUsers() {
    let r = Rusty()
    let script = "dev/engine/target/debug/build/zstd-0a1b/"
    for f in ["invoked.timestamp", "root-output", "output", "out/bindings.rs"] { r.tree.file(script + f) }
    r.age()
    #expect(r.state() == .offered)
    // The same folder name without cargo's records beside it proves nothing.
    r.tree.file("dev/engine/target/debug/mine/out/bindings.rs")
    r.age()
    #expect(why(r.state()).contains("debug/mine/out/bindings.rs"))
}

// MARK: - Git

@Test func uncommittedChangesNeedGitToIgnoreTheFolder() throws {
    let r = Rusty()
    r.tree.dir("dev/engine/.git")
    r.age()
    var git = FakeGit(status: " M src/main.rs\0", ignored: [r.target])
    let folder = try #require(r.group(git.runner).check([r.target], project: r.root).first)
    #expect(folder.state == .offered)
    #expect(folder.cautions == ["uncommitted changes in this project stay where they are"])

    git.ignored = []
    #expect(why(r.state(r.group(git.runner))).contains("git does not ignore this folder"))
    git.ignored = [r.target]
    git.tracked = ["target"]
    #expect(why(r.state(r.group(git.runner))) == "git tracks files in it")
    git.tracked = []
    git.inSubmodule = ["target"]
    #expect(why(r.state(r.group(git.runner))).contains("could not ask git"))
    git.inSubmodule = []
    git.fail = true
    if case .held? = r.state(r.group(git.runner)) {} else { Issue.record("offered although git could not answer") }
}

@Test func aFolderInUseOrIgnoredByTheUserIsNeverOffered() {
    let r = Rusty()
    let cargo = RunningProcess(pid: 99_999, name: "cargo", cwd: Paths.resolved(r.root))
    #expect(why(r.state(r.group(processes: [cargo]))) == "cargo is running in engine (pid 99999)")
    // A terminal open in the project holds it too, held and listed with its reason (priorities 11e).
    let shell = RunningProcess(pid: 99_998, name: "zsh", cwd: Paths.resolved(r.root) + "/src")
    #expect(why(r.state(r.group(processes: [shell]))) == "a terminal is open in engine")

    #expect(r.group(ignore: IgnoreList(paths: [r.target])).list().isEmpty, "never shown")
    #expect(r.group(ignore: IgnoreList(rules: ["rust.target"])).list().isEmpty)
    #expect(why(r.state(r.group(ignore: IgnoreList(paths: [r.target + "/debug/deps"])))).contains("you chose to hide"))
    var damaged = IgnoreList()
    damaged.damaged = true
    #expect(why(r.state(r.group(ignore: damaged))).contains("can't be read"))

    r.tree.file("dev/engine/target/debug/new.rlib")
    #expect(why(r.state()).contains("a build wrote to it"))
    r.age()
    r.tree.file("dev/engine/src/main.rs", "edited")
    #expect(why(r.state()).contains("you were working in engine"))
}

@Test func aCheckoutNamedLikeABuildFolderIsNotOffered() {
    let r = Rusty()
    r.tree.file("dev/engine/target/.git", "gitdir: /elsewhere")  // a linked worktree
    r.age()
    #expect(why(r.state()).contains("its own git repository"))
}

// MARK: - Swift packages, with real git

@Test func packageCheckoutsAreTheToolsOwnOnlyWhileUnchanged() throws {
    let tree = Tree()
    @discardableResult func git(_ dir: String, _ args: [String]) -> String {
        let id = ["-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false", "-c", "init.defaultBranch=main"]
        return CommandRunner.live.run(["git", "-C", dir] + id + args, 20)?.output.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
    let dep = tree.dir("dev/pkg/.build/checkouts/dep")
    tree.file("dev/pkg/Package.swift")
    tree.file("dev/pkg/.build/checkouts/dep/Sources/dep.swift")
    tree.file("dev/pkg/.build/checkouts/dep/.gitignore", "*.log")
    for step in [["init"], ["add", "."], ["commit", "-m", "x"]] { git(dep, step) }
    let head = git(dep, ["rev-parse", "HEAD"])
    try #require(head.count == 40)
    tree.file("dev/pkg/.build/workspace-state.json", "{\"revision\":\"\(head)\"}")
    for f in ["HEAD", "objects/pack/p", "refs/heads/main"] { tree.file("dev/pkg/.build/repositories/dep-1/" + f) }
    tree.file("dev/pkg/.build/build.db")
    tree.file("dev/pkg/.build/out/Intermediates.noindex/XCBuildData/build.db")
    tree.file("dev/pkg/.build/out/Debug/index/db/v13/p1/data.mdb")
    tree.file("dev/pkg/.build/out/Debug/X.build/DerivedSources/resource_bundle_accessor.swift")
    let output = BuildOutput(root: tree.root + "/dev/pkg/.build", git: Git(runner: .live), rule: "swift.build")
    #expect(output.read() == .onlyOutput)

    let log = tree.file("dev/pkg/.build/checkouts/dep/mine.log")  // ignored there, so a plain status hides it
    #expect(output.read() == .holds("holds a package checkout that was changed (dep)"))
    unlink(log)
    tree.file("dev/pkg/.build/checkouts/dep/Sources/dep.swift", "patched")
    #expect(output.read() == .holds("holds a package checkout that was changed (dep)"))
    git(dep, ["commit", "-am", "mine"])
    #expect(output.read() == .holds("holds a package checkout that was changed (dep)"), "a commit SwiftPM did not record")
    let blind = BuildOutput(root: output.root, git: Git(runner: .none), rule: "swift.build")
    #expect(blind.read() == .holds("could not ask git about the package checkout dep"))
}

@Test func aBuildFolderOfAProjectALoginItemRunsFromIsHeld() {
    let r = Rusty()
    r.tree.launchAgent("com.me.engine.plist", ["Label": "engine", "Program": r.target + "/debug/engine"])
    #expect(why(r.state()) == "the login item com.me.engine.plist runs from engine")
}
