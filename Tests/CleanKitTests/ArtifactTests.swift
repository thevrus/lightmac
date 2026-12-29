import Darwin
import Foundation
import TOMLDecoder
import Testing

@testable import CleanKit

// MARK: - Helpers

typealias Candidate = CleanKit.Scanner.Candidate

extension Rule {
    /// A rule from TOML text, the way a rule file would say it.
    static func make(_ toml: String) -> Rule {
        struct F: Decodable { var rule: [Rule] }
        return try! TOMLDecoder().decode(F.self, from: "[[rule]]\nname = \"n\"\nbucket = \"build\"\n" + toml).rule[0]
    }

    static func artifact(
        _ id: String, names: [String], extra: String = "", cost: String = "rebuild"
    ) -> Rule {
        let list = names.map { "\"\($0)\"" }.joined(separator: ", ")
        return make("id = \"\(id)\"\nkind = \"artifact\"\nnames = [\(list)]\ncost = \"\(cost)\"\n" + extra)
    }
}

/// A temp folder tree that cleans itself up.
final class Tree {
    let root: String
    init() {
        root = NSTemporaryDirectory() + "clmfm-test-" + UUID().uuidString
        try! FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(atPath: root) }

    @discardableResult
    func dir(_ rel: String) -> String {
        let p = root + "/" + rel
        try! FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true)
        return p
    }
    @discardableResult
    func file(_ rel: String, _ text: String = "x", bytes: Int? = nil) -> String {
        let p = root + "/" + rel
        try! FileManager.default.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try! (bytes.map { String(repeating: "x", count: $0) } ?? text).write(toFile: p, atomically: true, encoding: .utf8)
        return p
    }
    func age(_ rel: String, days: Double) {
        let t = time(nil) - Int(days * 86400)
        var times = [timeval(tv_sec: t, tv_usec: 0), timeval(tv_sec: t, tv_usec: 0)]
        utimes(root + "/" + rel, &times)
    }
}

/// A fake `git`: answers status, ls-files and check-ignore from a script.
struct FakeGit: Sendable {
    var status: String = ""  // NUL-separated porcelain -z output
    var tracked: Set<String> = []  // repo-relative paths git tracks files in
    var inSubmodule: Set<String> = []  // repo-relative paths git refuses to answer for
    var ignored: Set<String> = []  // absolute paths git ignores
    var fail = false
    var remotes = "origin\n"  // `git remote`
    var unpushed = ""  // `git rev-list ... --not --remotes`: a commit id when something was never pushed

    var runner: CommandRunner {
        let me = self
        return CommandRunner { argv, _ in
            if me.fail { return nil }
            // The Developer page's reads add `--no-optional-locks`; the answers are the same.
            let argv = argv.filter { $0 != "--no-optional-locks" }
            guard argv.first == "git", argv.count > 5 else { return nil }
            let args = Array(argv.dropFirst(5))
            switch args[0] {
            case "status": return CommandResult(status: 0, output: me.status)
            // `GitTrust`: the folder is the repository's top, and it has no setting of its own.
            case "rev-parse", "config": return CommandResult(status: 0, output: "")
            case "ls-files":
                let specs = args.filter { $0.hasPrefix(":(") }.compactMap { s in
                    s.firstIndex(of: ")").map { String(s[s.index(after: $0)...]) }
                }
                // Real git refuses the whole call when one folder sits in a submodule.
                if specs.contains(where: me.inSubmodule.contains) { return CommandResult(status: 128, output: "") }
                return CommandResult(status: 0, output: specs.filter(me.tracked.contains).map { $0 + "/file\0" }.joined())
            case "check-ignore": return CommandResult(status: me.ignored.contains(args.last!) ? 0 : 1, output: "")
            case "remote": return CommandResult(status: 0, output: me.remotes)
            case "rev-list": return CommandResult(status: 0, output: me.unpushed)
            default: return nil
            }
        }
    }
}

func config(_ roots: [String], runner: CommandRunner = .none) -> ExpansionConfig {
    var c = ExpansionConfig(projectRoots: roots)
    c.runner = runner
    return c
}

func find(_ rules: [Rule], in tree: Tree, runner: CommandRunner = .none, options: ScanOptions = .init()) -> [Candidate] {
    Artifacts.find(rules: rules, config: config([tree.root], runner: runner), options: options, home: tree.root, isolated: false)
        .sorted { $0.path < $1.path }
}

/// The report item for a candidate, measured like a scan would.
func item(_ c: Candidate, options: ScanOptions = .init()) -> Item {
    Scanner(catalog: Catalog(rules: [c.rule]), options: options).item(for: c, measure: Walker.measure(c.path), running: [])
}

let nodeModules = Rule.artifact("node.modules", names: ["node_modules"], extra: "parent_any = [\"package.json\"]\n")
let cargoTarget = Rule.artifact("rust.target", names: ["target"], extra: "parent_any = [\"Cargo.toml\"]\n")
let venv = Rule.artifact("py.venv", names: [".venv", "venv"], extra: "children_any = [\"pyvenv.cfg\"]\n")

// MARK: - Matching

@Test func matcherChecksNamesParentsAndChildren() {
    let r = Rule.artifact(
        "x", names: ["build", ".cache-*"],
        extra:
            "parent_any = [\"package.json\", \"app.config.*\"]\nparent_none = [\"Cargo.toml\"]\nchildren_any = [\"manifest-*.js\"]\nchildren_none = [\"src\"]\npath_excludes = [\"/vendor/\"]\n"
    )
    func ok(_ name: String, _ path: String = "/p/build", parent: [String], children: [String]) -> Bool {
        ArtifactMatcher.matches(r, name: name, path: path, parent: parent, children: children)
    }
    #expect(ok("build", parent: ["package.json"], children: ["manifest-1.js"]))
    #expect(ok(".cache-9", parent: ["app.config.ts"], children: ["manifest-2.js"]))
    #expect(!ok("dist", parent: ["package.json"], children: ["manifest-1.js"]), "name must match")
    #expect(!ok("build", parent: ["README"], children: ["manifest-1.js"]), "parent_any")
    #expect(!ok("build", parent: ["package.json", "Cargo.toml"], children: ["manifest-1.js"]), "parent_none")
    #expect(!ok("build", parent: ["package.json"], children: ["other.js"]), "children_any")
    #expect(!ok("build", parent: ["package.json"], children: ["manifest-1.js", "src"]), "children_none")
    #expect(!ok("build", "/p/vendor/build", parent: ["package.json"], children: ["manifest-1.js"]), "path_excludes")
}

@Test func matcherIndexesNamesAndGlobs() {
    let m = ArtifactMatcher([
        Rule.artifact("a", names: ["node_modules"]), Rule.artifact("b", names: ["*.egg-info", "dist"]),
        Rule.artifact("c", names: ["dist"]),
    ])
    #expect(m.candidates(for: "node_modules") == [0])
    #expect(m.candidates(for: "foo.egg-info") == [1])
    #expect(m.candidates(for: "dist") == [1, 2], "catalog order")
    #expect(m.candidates(for: "src").isEmpty)
}

@Test func contentsPrefixIsRead() {
    let t = Tree()
    t.file("cache/CACHEDIR.TAG", "Signature: 8a477f597d28d172789f06886806bc55\n# made by cargo")
    t.file("other/CACHEDIR.TAG", "something else")
    let r = Rule.artifact(
        "tag", names: ["cache", "other"], extra: "contains = { \"CACHEDIR.TAG\" = \"Signature: 8a477f597d28d172789f06886806bc55\" }\n")
    func hit(_ n: String) -> Bool {
        ArtifactMatcher.matches(r, name: n, path: t.root + "/" + n, parent: [], children: ["CACHEDIR.TAG"])
    }
    #expect(hit("cache") && !hit("other"))
}

// MARK: - Finding build folders

@Test func findsBuildFoldersAndStopsAtThem() {
    let t = Tree()
    t.file("a/package.json"); t.file("a/node_modules/dep/package.json"); t.file("a/node_modules/dep/node_modules/x/y.js")
    t.file("b/Cargo.toml"); t.file("b/target/debug/app")
    t.file("c/.venv/pyvenv.cfg")
    t.file("d/readme.md"); t.file("d/node_modules/z.js")  // no package.json: not a node project
    let found = find([nodeModules, cargoTarget, venv], in: t)
    #expect(found.map(\.path) == [t.root + "/a/node_modules", t.root + "/b/target", t.root + "/c/.venv"])
    #expect(found[0].rule.id == "node.modules", "a match ends the descent: nested node_modules is not a second hit")
}

@Test func depthLimitSymlinksAndHiddenFolders() {
    let t = Tree()
    t.file("l1/l2/l3/l4/l5/package.json"); t.file("l1/l2/l3/l4/l5/node_modules/x")  // 6 levels below the root
    t.file("l1/l2/l3/l4/l5/l6/package.json"); t.file("l1/l2/l3/l4/l5/l6/node_modules/x")  // 7
    t.file(".hidden/p/package.json"); t.file(".hidden/p/node_modules/x")
    t.file("real/package.json"); t.file("real/node_modules/x")
    symlink(t.root + "/real/node_modules", t.dir("s") + "/node_modules")
    t.file("s/package.json")
    let found = find([nodeModules], in: t).map { Artifacts.relative($0.path, to: t.root) }
    #expect(found == ["l1/l2/l3/l4/l5/node_modules", "real/node_modules"])
}

@Test func rootsAreDedupedAndKeptInsideHome() {
    let t = Tree()
    let a = t.dir("code"), inner = t.dir("code/inner"), other = t.dir("other"), cloud = t.dir("Library/CloudStorage/x")
    let cfg = ExpansionConfig(projectRoots: [a, inner, other, other, t.root + "/missing", cloud])
    #expect(cfg.existingRoots(home: t.root, isolated: false).sorted() == [a, other])
    #expect(cfg.existingRoots(home: t.dir("elsewhere"), isolated: true).isEmpty, "isolated: nothing outside home")
    #expect(ExpansionConfig.isCloud(t.root + "/Library/Mobile Documents/x", home: t.root))
    #expect(ExpansionConfig.defaultRoots.prefix(5) == ["~/Developer", "~/Projects", "~/code", "~/src", "~/GitHub"])
}

// MARK: - How safe is each one

@Test func cleanRepoBuildFolderIsPlainAgeCall() {
    let t = Tree()
    t.file("app/.git/HEAD"); t.age("app/.git/HEAD", days: 40); t.age("app/.git", days: 40)
    t.file("app/package.json"); t.age("app/package.json", days: 40)
    t.file("app/node_modules/x/index.js", bytes: 2000); t.age("app/node_modules/x/index.js", days: 30)
    t.age("app/node_modules/x", days: 30); t.age("app/node_modules", days: 30)
    let found = find([nodeModules], in: t, runner: FakeGit(status: "?? node_modules/\0").runner)
    #expect(found.count == 1)
    let i = item(found[0])
    #expect(i.tier == .cold, "\(i.tier) \(i.reasons)")
    #expect(i.name == "app/node_modules (n)", "named after its project")
}

@Test func uncommittedRepoIsReview() {
    let t = Tree()
    t.file("app/.git/HEAD"); t.file("app/package.json"); t.file("app/node_modules/x.js")
    for p in ["app/node_modules/x.js", "app/node_modules", "app/package.json", "app/.git/HEAD", "app/.git"] { t.age(p, days: 40) }
    let dirty = find([nodeModules], in: t, runner: FakeGit(status: " M package.json\0?? node_modules/\0").runner)
    let i = item(dirty[0])
    #expect(i.tier == .review, "\(i.tier)")
    #expect(i.reasons.first?.contains("uncommitted changes") == true, "\(i.reasons)")
    // The build folder being untracked is not "work": a clean repo stays an age call.
    let clean = find([nodeModules], in: t, runner: FakeGit(status: "?? node_modules/\0").runner)
    #expect(item(clean[0]).tier == .cold)
    // git failing is not "clean": keep it for a human.
    let unknown = find([nodeModules], in: t, runner: FakeGit(fail: true).runner)
    #expect(item(unknown[0]).tier == .review)
}

@Test func recentFolderIsHot() {
    let t = Tree()
    t.file("app/package.json"); t.age("app/package.json", days: 60)
    t.file("app/node_modules/x.js")  // written just now, inside
    let i = item(find([nodeModules], in: t)[0])
    #expect(i.tier == .hot, "\(i.tier) \(i.reasons)")
}

@Test func activeProjectMakesItsBuildFoldersHot() {
    let t = Tree()
    t.file("app/.git/HEAD"); t.file("app/package.json")
    t.file("app/node_modules/x.js")
    for p in ["app/node_modules/x.js", "app/node_modules"] { t.age(p, days: 30) }
    let i = item(find([nodeModules], in: t, runner: FakeGit().runner)[0])  // package.json and .git/HEAD are fresh
    #expect(i.tier == .hot, "\(i.tier) \(i.reasons)")
    #expect(i.reasons.first?.contains("working in app") == true)
}

@Test func nestedRepoIsProtected() {
    let t = Tree()
    t.file("app/package.json")
    t.file("app/node_modules/dep/.git/HEAD"); t.file("app/node_modules/dep/index.js")  // a checkout inside the build folder
    t.file("lib/package.json"); t.file("lib/vendor/clone/.git/HEAD")  // a checkout that is the folder itself
    t.file("lib/vendor/.git/HEAD")
    let vendor = Rule.artifact("php.vendor", names: ["vendor"], extra: "parent_any = [\"package.json\"]\n")
    let found = find([nodeModules, vendor], in: t)
    #expect(found.count == 2)
    for c in found {
        let i = item(c)
        #expect(i.tier == .protected, "\(c.path): \(i.tier) \(i.reasons)")
        #expect(i.reasons.first?.contains("git repository") == true || i.reasons.first?.contains(".git") == true, "\(i.reasons)")
    }
}

@Test func manifestsKeysAndTrackedFilesProtect() {
    let t = Tree()
    t.file("a/Cargo.toml"); t.file("a/target/Cargo.toml")  // a real crate named target
    t.file("b/Cargo.toml"); t.file("b/target/deploy/prog-keypair.json")  // a Solana deploy key
    t.file("c/Cargo.toml"); t.file("c/.git/HEAD"); t.file("c/target/keep.rs")  // git tracks files in it
    t.file("d/Cargo.toml"); t.file("d/target/debug/x")
    for d in ["a", "b", "c", "d"] {
        for p in [
            "\(d)/Cargo.toml", "\(d)/target", "\(d)/target/debug", "\(d)/target/debug/x", "\(d)/target/deploy", "\(d)/target/keep.rs",
            "\(d)/.git/HEAD", "\(d)/.git",
        ] { if Paths.exists(t.root + "/" + p) { t.age(p, days: 40) } }
    }
    let found = find([cargoTarget], in: t, runner: FakeGit(tracked: ["target"]).runner)
    let tiers = Dictionary(uniqueKeysWithValues: found.map { (Artifacts.relative($0.path, to: t.root), item($0)) })
    #expect(tiers["a/target"]?.tier == .protected && tiers["a/target"]?.reasons.first?.contains("Cargo.toml") == true)
    #expect(tiers["b/target"]?.tier == .protected && tiers["b/target"]?.reasons.first?.contains("keypair") == true)
    #expect(tiers["c/target"]?.tier == .protected && tiers["c/target"]?.reasons.first?.contains("tracks files") == true)
    #expect(
        tiers["d/target"]?.tier == .cold,
        "plain build output in a non-repo project is an age call: \(String(describing: tiers["d/target"]?.tier))")
}

@Test func swiftPackageCheckoutsAreNotTheUsersRepositories() {
    let t = Tree()
    t.file("pkg/Package.swift"); t.file("pkg/.build/checkouts/dep/.git/HEAD"); t.file("pkg/.build/checkouts/dep/Sources/a.swift")
    t.file("pkg/.build/repositories/dep-abc/HEAD"); t.file("pkg/.build/arm64-apple-macosx/debug/app")
    let swiftBuild = Rule.artifact("swift.build", names: [".build"], extra: "parent_any = [\"Package.swift\"]\n")
    let found = find([swiftBuild], in: t)
    #expect(found.count == 1)
    #expect(item(found[0]).tier != .protected, "\(item(found[0]).reasons)")
}

@Test func genericNamesNeedGitToIgnoreThem() {
    let t = Tree()
    t.file("site/.git/HEAD"); t.file("site/package.json"); t.file("site/dist/a.js"); t.file("site/build/b.js")
    t.file("plain/package.json"); t.file("plain/dist/a.js")  // no repo: cannot be told from source
    let dist = Rule.artifact("js.dist", names: ["dist", "build"], extra: "parent_any = [\"package.json\"]\nignored = true\n")
    let ignored = [t.root + "/site/dist"]
    let found = find([dist], in: t, runner: FakeGit(ignored: Set(ignored)).runner)
    #expect(found.map(\.path) == [t.root + "/site/dist"], "only the git-ignored one, and only inside a repo")
}

// MARK: - Real git

/// Real git, run on the calling thread with its output in a file inside the test's own folder. `LiveCommand`
/// reads through the shared dispatch pool, which other tests can hold for 30 s: the 30 s timeout then fired
/// on a git that was fine. No pool, no timeout, nothing shared, and no user git config to read.
private func syncGit(in scratch: String) -> CommandRunner {
    CommandRunner { argv, _ in
        guard let name = argv.first, let exe = LiveCommand.resolve(name) else { return nil }
        let outPath = scratch + "/out-" + UUID().uuidString
        guard FileManager.default.createFile(atPath: outPath, contents: nil), let out = FileHandle(forWritingAtPath: outPath)
        else { return nil }
        defer { try? out.close() }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = Array(argv.dropFirst())
        var env = LiveCommand.environment(for: argv, base: ProcessInfo.processInfo.environment)
        env["GIT_CONFIG_GLOBAL"] = "/dev/null"
        env["GIT_CONFIG_NOSYSTEM"] = "1"
        p.environment = env
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        p.waitUntilExit()
        let text = (try? String(contentsOfFile: outPath, encoding: .utf8)) ?? ""
        try? FileManager.default.removeItem(atPath: outPath)
        return CommandResult(status: p.terminationStatus, output: text)
    }
}

@Test(.enabled(if: LiveCommand.resolve("git") != nil), .timeLimit(.minutes(2)))
func realGitSeesUncommittedWork() throws {
    let t = Tree()
    let app = t.dir("app")
    let runner = syncGit(in: t.dir("scratch"))
    func git(_ args: String...) -> Int32 {
        runner.run(["git", "-C", app, "-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false"] + args, 30)?.status ?? -1
    }
    #expect(git("init", "-q") == 0)
    t.file("app/package.json", "{}"); t.file("app/.gitignore", "")
    #expect(git("add", "-A") == 0 && git("commit", "-q", "-m", "init") == 0)
    t.file("app/node_modules/x.js")
    for p in [
        "app/node_modules/x.js", "app/node_modules", "app/package.json", "app/.gitignore", "app/.git/index", "app/.git/HEAD",
        "app/.git/logs/HEAD", "app",
    ] { if Paths.exists(t.root + "/" + p) { t.age(p, days: 40) } }
    let clean = find([nodeModules], in: t, runner: runner)
    #expect(clean.count == 1 && item(clean[0]).tier == .cold, "\(item(clean[0]).tier) \(item(clean[0]).reasons)")
    t.file("app/package.json", "{\"changed\":1}")  // uncommitted edit
    t.age("app/package.json", days: 40)
    let dirty = find([nodeModules], in: t, runner: runner)
    #expect(item(dirty[0]).tier == .review, "\(item(dirty[0]).reasons)")
}

private func symlink(_ dest: String, _ link: String) {
    try! FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: dest)
}

// MARK: - Fail closed

extension Tree {
    /// Ages every file and folder below `rel` (and `rel` itself), deepest first.
    func ageAll(_ rel: String, days: Double) {
        let base = root + "/" + rel
        let all = (FileManager.default.subpaths(atPath: base) ?? []).sorted { $0.count > $1.count }
        for p in all { age(rel + "/" + p, days: days) }
        age(rel, days: days)
    }
}

@Test func keypairBehindAHugeBuildTreeIsStillFound() {
    let t = Tree()
    for i in 0..<120 { t.file("b/target/debug/deps/lib\(i).rlib") }
    t.file("b/target/deploy/prog-keypair.json")
    #expect(Artifacts.authoredContent(t.root + "/b/target", maxEntries: 50) == .authored("a keypair file (prog-keypair.json)"))

    // Not in a known spot, past the budget: unknown, never "nothing here".
    for i in 0..<120 { t.file("c/target/debug/deps/lib\(i).rlib") }
    t.file("c/target/release/build/x/other-keypair.json")
    guard case .unknown? = Artifacts.authoredContent(t.root + "/c/target", maxEntries: 50) else {
        Issue.record("budget ran out but the folder was called plain build output"); return
    }
    #expect(Artifacts.authoredContent(t.root + "/c/target", maxEntries: 10_000) == .authored("a keypair file (other-keypair.json)"))

    // An unreadable folder inside is unknown too.
    t.file("d/target/locked/x")
    chmod(t.root + "/d/target/locked", 0)
    defer { chmod(t.root + "/d/target/locked", 0o755) }
    guard case .unknown? = Artifacts.authoredContent(t.root + "/d/target") else {
        Issue.record("unreadable folder was called plain build output"); return
    }
    t.file("e/target/debug/x")
    #expect(Artifacts.authoredContent(t.root + "/e/target") == nil)
}

/// Footage tagged by hand five folders down in `target` (the scorecard's tagged-deep-in-target probe) holds the folder:
/// the walk goes on past the depth it checks for a `.git` or a keypair, looking for a tag alone.
@Test func handTaggedFolderDeepInTargetIsFound() {
    let t = Tree()
    t.file("r/target/a/b/c/d/footage/CACHEDIR.TAG", "Signature: 8a477f597d28d172789f06886806bc55\n")
    t.file("r/target/a/b/c/d/footage/take-1.mov")
    #expect(Artifacts.authoredContent(t.root + "/r/target") == .tagged("footage"))
    // Past the tag depth nothing is claimed. With the budget spent before the end it could not all be checked.
    #expect(Artifacts.authoredContent(t.root + "/r/target", tagDepth: 4) == nil)
    #expect(Artifacts.authoredContent(t.root + "/r/target", maxEntries: 4) == .unknown("more than 4 entries"))
    // A plain deep build tree is still plain build output.
    t.file("s/target/a/b/c/d/e/f/x.o")
    #expect(Artifacts.authoredContent(t.root + "/s/target") == nil)
}

/// A tagged folder holds `target` at any depth, not only down to some fixed level: the scan never offers it for an
/// automatic clean. Five, eight and fifteen folders down, each in its own project.
@Test func handTaggedFolderAtAnyDepthInTargetIsNotOffered() {
    let t = Tree()
    let deep = [5: "a/b/c/d", 8: "a/b/c/d/e/f/g", 15: "a/b/c/d/e/f/g/h/i/j/k/l/m/n"]
    for (n, path) in deep {
        t.file("p\(n)/Cargo.toml")
        t.file("p\(n)/target/debug/deps/x.o")
        t.file("p\(n)/target/\(path)/footage/CACHEDIR.TAG", "Signature: 8a477f597d28d172789f06886806bc55\n")
        t.file("p\(n)/target/\(path)/footage/take-1.mov")
        #expect(Artifacts.authoredContent(t.root + "/p\(n)/target") == .tagged("footage"), "depth \(n)")
    }
    t.file("plain/Cargo.toml")
    t.file("plain/target/a/b/c/d/e/f/g/h/i/j/k/l/m/n/x.o")
    for p in ["p5", "p8", "p15", "plain"] { t.ageAll(p, days: 40) }
    let found = find([cargoTarget], in: t)
    #expect(found.count == 4)
    for c in found where !c.path.contains("/plain/") {
        let i = item(c)
        #expect(!i.tier.autoCleanable, "\(c.path): \(i.tier)")
        #expect(i.reasons.contains(KeepSafe.holdsTagged("footage")), "\(c.path): \(i.reasons)")
    }
    let plain = found.first { $0.path.hasSuffix("/plain/target") }
    #expect(plain.map { item($0).tier.autoCleanable } == true, "a deep build tree with no tag is still build output")
}

/// The look for a tag at any depth stays bounded: a wide, deep `target` with no tag is read once to the end, and one too
/// big for the budget stops early and holds the folder rather than reading on.
@Test func deepTagLookOnAWideTargetFinishes() {
    let t = Tree()
    for i in 0..<40 {
        for j in 0..<10 { t.file("w/target/debug/build/crate\(i)/out/gen/\(j)/x.rs") }
    }
    let start = Date()
    #expect(Artifacts.authoredContent(t.root + "/w/target") == nil)
    #expect(Artifacts.authoredContent(t.root + "/w/target", maxEntries: 100) == .unknown("more than 100 entries"))
    #expect(Date().timeIntervalSince(start) < 10)
}

@Test func uncheckableBuildFolderIsReview() {
    let t = Tree()
    t.file("d/Cargo.toml"); t.file("d/target/locked/x")
    t.ageAll("d", days: 40)
    chmod(t.root + "/d/target/locked", 0)
    defer { chmod(t.root + "/d/target/locked", 0o755) }
    let i = item(find([cargoTarget], in: t)[0])
    #expect(i.tier == .review, "\(i.tier) \(i.reasons)")
}

@Test func duplicatePathKeepsTheStrictestVerdict() {
    let path = Rule.stub(id: "path"), art = Rule.stub(id: "art")
    var v = Verdict(); v.floor = .protected; v.reasons = ["holds a keypair"]
    let out = Scanner.dedupe([.init(path: "/p", rule: path, fromEach: false), .init(path: "/p", rule: art, fromEach: false, verdict: v)])
    #expect(out.count == 1 && out[0].rule.id == "path")
    #expect(out[0].verdict?.floor == .protected && out[0].verdict?.reasons.first == "holds a keypair")
    // A looser duplicate never lowers a stricter one.
    var loose = Verdict(); loose.floor = .warm
    let kept = Scanner.dedupe([
        .init(path: "/p", rule: art, fromEach: false, verdict: v), .init(path: "/p", rule: path, fromEach: false, verdict: loose),
    ])
    #expect(kept[0].verdict?.floor == .protected)
}

@Test func folderHoldingAKeptItemIsReview() {
    var junk = Rule.stub(id: "junk"); junk.cost = Cost.none
    var v = Verdict(); v.floor = .protected
    let out = Scanner.guardParents(
        [
            .init(path: "/a", rule: junk, fromEach: false), .init(path: "/a/b/keep", rule: junk, fromEach: false, verdict: v),
            .init(path: "/a-b", rule: junk, fromEach: false), .init(path: "/c", rule: junk, fromEach: false),
        ], running: [])
    #expect(out[0].verdict?.floor == .review, "the parent of a protected item")
    #expect(out[1].verdict?.floor == .protected)
    #expect(out[2].verdict == nil && out[3].verdict == nil, "siblings are untouched")
    let i = Scanner(catalog: Catalog(rules: [junk])).item(for: out[0], measure: Measure(), running: [])
    #expect(i.tier == .review && !i.tier.autoCleanable, "\(i.tier)")
}

@Test func recentlyEditedProjectIsWarmWithOrWithoutGit() {
    let t = Tree()
    t.file("plain/package.json"); t.file("plain/src/a.js"); t.file("plain/node_modules/x/i.js", bytes: 2000)
    t.ageAll("plain", days: 40)
    t.age("plain/src/a.js", days: 2)  // edited two days ago; node_modules untouched for 40
    let recent = item(find([nodeModules], in: t)[0])
    #expect(recent.tier == .warm, "\(recent.tier) \(recent.reasons)")
    #expect(recent.reasons.first?.contains("you worked in plain") == true, "\(recent.reasons)")

    t.age("plain/src/a.js", days: 10)
    t.ageAll("plain/src", days: 10)
    #expect(item(find([nodeModules], in: t)[0]).tier == .cold, "a week without edits is an age call again")

    t.file("repo/.git/HEAD"); t.file("repo/package.json"); t.file("repo/lib/b.js"); t.file("repo/node_modules/y.js", bytes: 2000)
    t.ageAll("repo", days: 40)
    t.age("repo/lib/b.js", days: 3)
    let r = find([nodeModules], in: t, runner: FakeGit(status: "?? node_modules/\0").runner).first { $0.path.contains("/repo/") }!
    #expect(item(r).tier == .warm, "a committed change three days ago")
}

@Test func isolatedScanNeverRunsGit() {
    let t = Tree()
    t.file("app/.git/HEAD"); t.file("app/package.json"); t.file("app/node_modules/x.js", bytes: 2000)
    t.ageAll("app", days: 40)
    let boom = CommandRunner { argv, _ in
        Issue.record("ran \(argv)"); return nil
    }
    let found = Artifacts.find(rules: [nodeModules], config: config([t.root], runner: boom), options: .init(), home: t.root, isolated: true)
    #expect(found.count == 1)
    #expect(item(found[0]).tier == .review, "git could not be asked, so a human decides")
}

// MARK: - Progress

@Test func projectsAreCountedOnceEachAndInOrder() {
    let t = Tree()
    t.file("a/package.json")
    t.file("a/node_modules/x/index.js")
    t.file("b/package.json")
    t.file("b/node_modules/x/index.js")
    // Two build folders in one project count as one project.
    t.file("b/Cargo.toml")
    t.file("b/target/out")
    final class Seen: @unchecked Sendable {
        let lock = NSLock()
        var stages: [ScanProgress.Stage] = []
    }
    let seen = Seen()
    let found = Artifacts.find(
        rules: [nodeModules, cargoTarget], config: config([t.root]), options: .init(), home: t.root, isolated: false,
        progress: { p in seen.lock.withLock { seen.stages.append(p.stage) } })
    #expect(found.count == 3)
    #expect(seen.stages == [.projects(done: 0, total: 2), .projects(done: 1, total: 2), .projects(done: 2, total: 2)])
}

// MARK: - Tracked folders in one call

@Test func trackedFoldersAreToldApartInOneCall() {
    let git = Git(runner: FakeGit(tracked: ["a/dist", "node_modules"]).runner)
    #expect(git.trackedFolders("/r", ["a/dist", "b/dist", "node_modules"]) == ["a/dist": true, "b/dist": false, "node_modules": true])
    // One folder git refuses leaves all of its batch unanswered, never "not tracked".
    let refused = Git(runner: FakeGit(tracked: ["a/dist"], inSubmodule: ["sub/dist"]).runner)
    #expect(refused.trackedFolders("/r", ["a/dist", "sub/dist"]).isEmpty)
    // Output that fits none of the folders is no answer either.
    let odd = Git(runner: CommandRunner { _, _ in CommandResult(status: 0, output: "elsewhere/x\0") })
    #expect(odd.trackedFolders("/r", ["a/dist"]).isEmpty)
}

@Test func aFolderGitTracksStaysProtectedWhenItsNeighbourIsRefused() {
    let t = Tree()
    t.dir("app/.git")
    for p in ["a", "sub"] {
        t.file("app/\(p)/package.json")
        t.file("app/\(p)/node_modules/x/index.js")
    }
    let found = find([nodeModules], in: t, runner: FakeGit(tracked: ["a/node_modules"], inSubmodule: ["sub/node_modules"]).runner)
    #expect(found.map { $0.verdict?.floor } == [.protected, .review])
}

/// A real git index that says `Build/keep.c` while the folder on disk is now `build`, on a repository
/// that ignores case (macOS's default). A case-sensitive pathspec finds nothing there.
@Test func trackedFilesAreFoundWhateverTheCaseOfTheFolder() {
    let t = Tree()
    let live = CommandRunner.live
    let git = { (args: [String]) in live.run(["git", "-C", t.root] + args, 15) }
    guard git(["init", "-q"])?.status == 0 else { return }  // no git on this machine: nothing to check
    #expect(git(["config", "core.ignorecase", "true"])?.status == 0)
    t.file("Build/keep.c", "int main;")
    #expect(git(["add", "Build/keep.c"])?.status == 0)
    #expect(rename(t.root + "/Build", t.root + "/tmp-rename") == 0)
    #expect(rename(t.root + "/tmp-rename", t.root + "/build") == 0)
    let g = Git(runner: live)
    #expect(g.hasTrackedFiles(t.root, "build") == true)
    #expect(g.trackedFolders(t.root, ["build", "other"]) == ["build": true, "other": false])
}

@Test func aToolThatIgnoresTerminateIsKilledAtTheTimeout() throws {
    let t = Tree()
    let pidFile = t.root + "/pid"
    let r = LiveCommand.run(
        ["/bin/sh", "-c", "echo $$ > '\(pidFile)'; trap '' TERM; while :; do sleep 0.1 >/dev/null 2>&1; done"], timeout: 0.5)
    #expect(r == nil)
    let text = try String(contentsOfFile: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    let pid = try #require(Int32(text))
    #expect(kill(pid, 0) != 0, "the tool is gone, not left running")
}
