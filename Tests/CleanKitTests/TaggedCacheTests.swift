import Foundation
import Testing

@testable import CleanKit

// A hand-made CACHEDIR.TAG, Coursier's JDKs and
// PDM's install cache must never be in the one-click plan.

private let shipped = Catalog.load(from: rulesRoot)
private func rule(_ id: String) -> Rule {
    if let r = shipped.rules.first(where: { $0.id == id }) { return r }
    Issue.record("no shipped rule \(id)")
    return Rule.make("id = \"missing.\(id)\"\nkind = \"path\"\ncost = \"rebuild\"\n")
}
private let signature = "Signature: 8a477f597d28d172789f06886806bc55\n"

/// Tier as if untouched for 300 days, after KeepSafe, the way a scan judges it.
private func tiers(_ found: [Candidate], home: String) -> [String: (Tier, [String])] {
    var options = ScanOptions()
    options.now += 300 * 86400
    var out: [String: (Tier, [String])] = [:]
    for c in KeepSafe.check(found, home: home) {
        let i = item(c, options: options)
        out[String(c.path.dropFirst(home.count + 1))] = (i.tier, i.reasons)
    }
    return out
}

private func artifacts(in t: Tree) -> [Candidate] {
    var options = ScanOptions()
    options.now += 300 * 86400
    return find(shipped.rules.filter { $0.kind == .artifact }, in: t, options: options)
}

/// A path rule pointed at the fixture home instead of `~`.
private func here(_ r: Rule, _ t: Tree) -> Rule {
    var r = r
    r.paths = r.paths?.map { $0.replacingOccurrences(of: "~", with: t.root) }
    return r
}

private let oneClick: Set<Tier> = [.junk, .cold, .idle]

@Test func aFolderTaggedByHandIsNotOneClick() {
    let t = Tree()
    t.file("Projects/thesis-data/CACHEDIR.TAG", signature)
    t.file("Projects/thesis-data/interview.mov", bytes: 5000)
    t.file("Projects/thesis-data/notes.txt")
    for r in ["Projects/outer", "Developer", "code"] {
        t.file(r + "/datasets/CACHEDIR.TAG", signature)
        t.file(r + "/datasets/data.csv")
    }
    let got = tiers(artifacts(in: t), home: t.root)
    for p in ["Projects/thesis-data", "Projects/outer/datasets", "Developer/datasets", "code/datasets"] {
        #expect(got[p]?.0 == .review, "\(p): \(String(describing: got[p]))")
        #expect(got[p]?.1.first == "marked as a cache, but it may be your own files", "\(p)")
    }
}

/// A `.poo.json` is no better proof than a tag: the folder's other files may be the user's.
@Test func aFolderWithOnlyAHintIsNotOneClick() {
    let t = Tree()
    t.file("Projects/thesis/.poo.json", "{}")
    t.file("Projects/thesis/interview.mov", bytes: 5000)
    // A folder a rule knows by its own evidence stays build output with a hint in it.
    cargoProject(t, "Projects/rs")
    t.file("Projects/rs/target/.poo.json", "{}")
    var found = artifacts(in: t)
    #expect(found.first { $0.path.hasSuffix("/thesis") }?.rule.id == "hint.folder")
    // Where everything is a cache, so is this. A folder that would take the user's along waits.
    t.file(".cache/agent/out/.poo.json", "{}")
    found.append(Candidate(path: t.root + "/.cache/agent/out", rule: rule("hint.folder"), fromEach: false))
    found.append(Candidate(path: t.root + "/Projects", rule: rule("system.app-caches"), fromEach: false))
    let got = tiers(found, home: t.root)
    #expect(got["Projects/thesis"]?.0 == .review)
    #expect(got["Projects/thesis"]?.1.first == "marked as build output, but it may be your own files")
    #expect(got["Projects"]?.1.first == "holds thesis, marked as build output, but it may be your own files")
    #expect(got["Projects/rs/target"]?.0 == .cold)
    #expect(got[".cache/agent/out"]?.0 == .cold)
}

@Test func toolCachesWithATagAreStillCleaned() {
    let t = Tree()
    t.file("Projects/rs/Cargo.toml")
    t.file("Projects/rs/target/CACHEDIR.TAG", signature)
    t.file("Projects/rs/target/debug/x")
    t.file("Projects/py/pyproject.toml")
    t.file("Projects/py/.pytest_cache/CACHEDIR.TAG", signature)
    t.file("Projects/py/.pytest_cache/v/cache/nodeids")
    var found = artifacts(in: t)
    // A tagged folder where everything is a cache stays a cache.
    t.file("Library/Caches/tool/c/CACHEDIR.TAG", signature)
    t.file(".cache/tool/c/CACHEDIR.TAG", signature)
    found += ["Library/Caches/tool/c", ".cache/tool/c"].map {
        Candidate(path: t.root + "/" + $0, rule: rule("cache.cachedir-tag"), fromEach: false)
    }
    t.file("Library/Caches/com.example.app/blob")
    found += Scanner.candidates(here(rule("system.app-caches"), t))
    let got = tiers(found, home: t.root)
    #expect(Set(got.keys).isSuperset(of: ["Projects/rs/target", "Projects/py/.pytest_cache", "Library/Caches/com.example.app"]))
    for (p, (tier, why)) in got { #expect(oneClick.contains(tier), "\(p): \(tier) \(why)") }
}

@Test func taggedFoldersInsideOtherFolders() {
    let t = Tree()
    // A tagged user folder holding another: the walk reports the outer one, which waits.
    t.file("Projects/a/archive/CACHEDIR.TAG", signature)
    t.file("Projects/a/archive/inner/CACHEDIR.TAG", signature)
    t.file("Projects/a/archive/inner/b.csv")
    let walked = artifacts(in: t)
    #expect(walked.map(\.path) == [t.root + "/Projects/a/archive"])
    // A folder some rule takes that holds a tagged user folder waits too: moving it would take the folder.
    let taker = Rule.make("id = \"x.whole\"\nkind = \"path\"\npaths = [\"~/Projects/a\"]\ncost = \"rebuild\"\nwarm_days = 1\n")
    let got = tiers(walked + [Candidate(path: t.root + "/Projects/a", rule: taker, fromEach: false)], home: t.root)
    #expect(got["Projects/a/archive"]?.0 == .review)
    #expect(got["Projects/a"]?.0 == .review)
    #expect(got["Projects/a"]?.1.first == "holds archive, marked as a cache, but it may be your own files")
    // Inside a folder that holds only caches, a tagged folder and the folder above it stay caches.
    t.file(".cache/tool/sub/CACHEDIR.TAG", signature)
    let cached = tiers(
        [
            Candidate(path: t.root + "/.cache/tool", rule: rule("system.xdg-cache"), fromEach: true),
            Candidate(path: t.root + "/.cache/tool/sub", rule: rule("cache.cachedir-tag"), fromEach: false),
        ], home: t.root)
    for (p, (tier, _)) in cached { #expect(oneClick.contains(tier), "\(p)") }
}

@Test func coursierJDKsAreNeverOneClick() {
    let t = Tree()
    for base in ["Library/Caches/Coursier", ".cache/coursier"] {
        t.file(base + "/v1/https/repo1.maven.org/a.jar")
        t.file(base + "/jvm/temurin@17/bin/java")
    }
    t.file("Library/Caches/Coursier/arc/https/x/jdk.tar.gz/bin/java")
    let found =
        Scanner.candidates(here(rule("jvm.other-caches"), t)) + Scanner.candidates(here(rule("clmfm.coursier.downloads"), t))
        // A broader rule taking the whole cache folder.
        + [Candidate(path: t.root + "/Library/Caches", rule: rule("system.app-caches"), fromEach: false)]
    let got = tiers(found, home: t.root)
    for p in ["Library/Caches/Coursier", ".cache/coursier", "Library/Caches"] { #expect(got[p]?.0 == .review, "\(p)") }
    #expect(got["Library/Caches/Coursier"]?.1.first == "holds ~/Library/Caches/Coursier/jvm, where tools you installed live")
    // Only the downloads are offered.
    for p in ["Library/Caches/Coursier/v1", ".cache/coursier/v1"] { #expect(got[p]?.0 == .cold, "\(p)") }
    #expect(!got.keys.contains { $0.hasSuffix("/jvm") || $0.hasSuffix("/arc") })
    // Arc alone is enough to wait.
    let u = Tree()
    u.file("Library/Caches/Coursier/arc/x")
    #expect(tiers(Scanner.candidates(here(rule("jvm.other-caches"), u)), home: u.root)["Library/Caches/Coursier"]?.0 == .review)
}

@Test func coursierWithoutInstalledJDKsIsStillCleaned() {
    let t = Tree()
    t.file("Library/Caches/Coursier/v1/https/repo1.maven.org/a.jar")
    #expect(tiers(Scanner.candidates(here(rule("jvm.other-caches"), t)), home: t.root)["Library/Caches/Coursier"]?.0 == .cold)
}

@Test func pdmInstallCacheIsNeverOneClick() {
    let t = Tree()
    for base in ["Library/Caches/pdm", ".cache/pdm"] {
        t.file(base + "/http/x")
        t.file(base + "/wheels/w.whl")
        t.file(base + "/packages/requests-2.0/lib/requests/__init__.py")
    }
    let found =
        Scanner.candidates(here(rule("hatch.cache"), t)) + Scanner.candidates(here(rule("clmfm.pdm.caches"), t))
        + [Candidate(path: t.root + "/.cache/pdm", rule: rule("system.xdg-cache"), fromEach: true)]
    let got = tiers(found, home: t.root)
    #expect(got["Library/Caches/pdm"]?.0 == .review)
    #expect(got[".cache/pdm"]?.0 == .review)
    for base in ["Library/Caches/pdm", ".cache/pdm"] {
        for sub in ["http", "wheels"] { #expect(got[base + "/" + sub]?.0 == .cold, "\(base)/\(sub)") }
    }
    #expect(!got.keys.contains { $0.hasSuffix("/packages") })
}

@Test func poetryEnvironmentsInDotCacheAreNeverOneClick() {
    let t = Tree()
    t.file(".cache/pypoetry/virtualenvs/app-x-py3.12/bin/python")
    t.file(".cache/pypoetry/cache/x")
    let got = tiers([Candidate(path: t.root + "/.cache/pypoetry", rule: rule("system.xdg-cache"), fromEach: true)], home: t.root)
    #expect(got[".cache/pypoetry"]?.0 == .review)
}

@Test func whatDenoProgramsSavedIsNeverOneClick() {
    let t = Tree()
    t.file("Library/Caches/deno/npm/registry.npmjs.org/a.tgz")
    t.file("Library/Caches/deno/location_data/abc/kv.sqlite3")
    t.file(".cache/deno/deps/a.js")
    t.file(".cache/deno/deno_history.txt")
    let rules = ["deno.cache", "clmfm.deno.caches"].map { here(rule($0), t) }
    let got = tiers(
        rules.flatMap { Scanner.candidates($0) }
            + [Candidate(path: t.root + "/Library/Caches/deno/location_data/abc", rule: rule("system.app-caches"), fromEach: true)],
        home: t.root)
    for p in ["Library/Caches/deno", ".cache/deno", "Library/Caches/deno/location_data/abc"] { #expect(got[p]?.0 == .review, "\(p)") }
    // The downloads beside them still go.
    for p in ["Library/Caches/deno/npm", ".cache/deno/deps"] { #expect(got[p]?.0 == .cold, "\(p)") }
    #expect(!got.keys.contains { $0.hasSuffix("/location_data") || $0.hasSuffix("/deno_history.txt") })
    // Nothing saved: the whole cache goes, as before.
    let u = Tree()
    u.file("Library/Caches/deno/npm/a.tgz")
    #expect(tiers(Scanner.candidates(here(rule("deno.cache"), u)), home: u.root)["Library/Caches/deno"]?.0 == .cold)
}

@Test func aPnpmStoreProjectsRunFromIsNeverOneClick() {
    func tier(_ files: [String], _ path: String) -> Tier? {
        let t = Tree()
        for f in files { t.file(f) }
        return tiers(Scanner.candidates(here(rule("pnpm.store"), t)), home: t.root)[path]?.0
    }
    let link = "links/@/react/19.0.0/abc/node_modules/react/index.js"
    #expect(tier(["Library/pnpm/store/v10/files/00/a"], "Library/pnpm/store") == .cold)
    #expect(tier(["Library/pnpm/store/v10/files/00/a", "Library/pnpm/store/v10/" + link], "Library/pnpm/store") == .review)
    // From v11 on, `links` or not: Python environments and crates that projects link to live there too.
    #expect(tier(["Library/pnpm/store/v11/files/00/a"], "Library/pnpm/store") == .review)
    #expect(tier([".local/share/pnpm/store/v12/files/00/a"], ".local/share/pnpm/store") == .review)
    #expect(tier(["Library/pnpm/store/v11-rc/files/00/a"], "Library/pnpm/store") == .review)
    // Listed version by version: the old one goes, the one in use stays.
    let both = [".pnpm-store/v3/files/00/a", ".pnpm-store/v11/files/00/a"]
    #expect(tier(both, ".pnpm-store/v3") == .cold)
    #expect(tier(both, ".pnpm-store/v11") == .review)
    // A broader or a narrower rule cannot take it either.
    let t = Tree()
    t.file("Library/pnpm/store/v11/" + link)
    let any = rule("system.app-caches")
    let got = tiers(
        ["Library/pnpm", "Library/pnpm/store/v11/links"].map { Candidate(path: t.root + "/" + $0, rule: any, fromEach: false) },
        home: t.root)
    for p in ["Library/pnpm", "Library/pnpm/store/v11/links"] { #expect(got[p]?.0 == .review, "\(p)") }
}

/// Only the real path counts: `..` or a link out of a cache folder is not in one.
@Test func aTaggedFolderReachedThroughACacheFolderIsStillTheUsers() throws {
    let t = Tree()
    t.dir(".cache")
    t.file("Projects/data/CACHEDIR.TAG", signature)
    t.file("work/data/CACHEDIR.TAG", signature)
    try FileManager.default.createSymbolicLink(atPath: t.root + "/.cache/work", withDestinationPath: t.root + "/work")
    let tag = rule("cache.cachedir-tag")
    let got = tiers(
        [".cache/../Projects/data", ".cache/work/data"].map { Candidate(path: t.root + "/" + $0, rule: tag, fromEach: false) },
        home: t.root)
    #expect(got[".cache/../Projects/data"]?.0 == .review)
    #expect(got[".cache/work/data"]?.0 == .review)
    #expect(!KeepSafe.inCacheFolder(t.root + "/.cache/gone/data", home: t.root))
}

// MARK: Installed tools, listed one by one

@Test func installedToolsListedOneByOneAreNeverOneClick() {
    let t = Tree()
    let tools = [
        ".gradle/jdks/temurin-17", ".gradle/jdks/jdk-21.tar.gz", "Library/Caches/Coursier/jvm/temurin@17", ".cache/coursier/arc/https",
        "Library/Caches/pdm/packages/requests-2.0", ".cache/pypoetry/virtualenvs/app-py3.12",
    ]
    for p in tools { t.file(p + "/bin/x") }
    let parents = [".gradle/jdks", ".gradle"]
    // Beside them, and named alike: plain caches.
    let caches = [".gradle/caches", ".gradle/wrapper/dists", ".gradle/jdks-old", ".cache/pypoetry/cache"]
    for p in caches { t.file(p + "/x") }
    let any = Rule.make("id = \"x.any\"\nkind = \"path\"\ncost = \"redownload\"\nwarm_days = 1\n")
    let got = tiers((tools + parents + caches).map { Candidate(path: t.root + "/" + $0, rule: any, fromEach: true) }, home: t.root)
    for p in tools + parents { #expect(got[p]?.0 == .review, "\(p): \(String(describing: got[p]))") }
    for p in caches { #expect(got[p]?.0 == .cold, "\(p): \(String(describing: got[p]))") }
    #expect(got[".gradle/jdks/temurin-17"]?.1.first == "inside ~/.gradle/jdks, where tools you installed live")
    // The shipped rules that list Gradle's folders.
    let shippedGradle = shipped.rules.filter { $0.kind == .path && ($0.paths ?? []).contains { $0.hasPrefix("~/.gradle/") } }
    let real = tiers(shippedGradle.flatMap { Scanner.candidates(here($0, t)) }, home: t.root)
    #expect(real[".gradle/caches"]?.0 == .cold)
    #expect(real.keys.contains(".gradle/jdks/temurin-17"))
    for (p, (tier, _)) in real where p.hasPrefix(".gradle/jdks") { #expect(tier == .review, "\(p)") }
}

// MARK: Tagged folders inside build folders

/// A cargo `target` with the files cargo writes, for the host and for one more platform.
private func cargoProject(_ t: Tree, _ p: String) {
    t.file(p + "/Cargo.toml")
    t.file(p + "/target/CACHEDIR.TAG", signature)
    t.file(p + "/target/.rustc_info.json", "{}")
    t.file(p + "/target/debug/.fingerprint/a/lib-a")
    t.file(p + "/target/aarch64-apple-darwin/CACHEDIR.TAG", signature)
    t.file(p + "/target/aarch64-apple-darwin/release/.cargo-lock", "")
    t.file(p + "/target/doc/index.html")
}

@Test func aFolderTaggedByHandInsideABuildFolderIsNotOneClick() {
    let t = Tree()
    // In `target`, deeper, beside the platform folder's builds, and with cargo's own tag copied.
    let mine = ["target/my-data", "target/aarch64-apple-darwin/my-data", "target/a/b/my-data"]
    for (i, p) in mine.enumerated() {
        cargoProject(t, "Projects/rs\(i)")
        t.file("Projects/rs\(i)/" + p + "/CACHEDIR.TAG", signature + "# This file is a cache directory tag created by cargo.\n")
        t.file("Projects/rs\(i)/" + p + "/interview.mov", bytes: 5000)
    }
    t.file("Projects/js/package.json")
    t.file("Projects/js/node_modules/dep/index.js")
    t.file("Projects/js/node_modules/my-data/cachedir.tag", signature)
    t.file("Projects/js/node_modules/my-data/photos/a.raw")
    let got = tiers(artifacts(in: t), home: t.root)
    for p in ["Projects/rs0/target", "Projects/rs1/target", "Projects/rs2/target", "Projects/js/node_modules"] {
        #expect(got[p]?.0 == .review, "\(p): \(String(describing: got[p]))")
        #expect(got[p]?.1.first == "holds my-data, marked as a cache, but it may be your own files", "\(p)")
    }
    // A key in it still makes the folder protected: the tag does not end the search.
    t.file("Projects/rs0/target/release/build/x/a-keypair.json")
    #expect(tiers(artifacts(in: t), home: t.root)["Projects/rs0/target"]?.0 == .protected)
}

@Test func buildFoldersWithToolMadeTagsInsideAreStillCleaned() {
    let t = Tree()
    let inner: [String: [String]] = [
        "rust-analyzer": [".rustc_info.json", "debug/x"],  // a whole cargo target in a target
        "venv": ["pyvenv.cfg", "bin/python"],
        "cp312": ["meson-private/x", "a.o"],
        "index-build": ["workspace-state.json", "x"],
        ".pytest_cache": ["v/x"], ".mypy_cache": ["3.12/x"], ".ruff_cache": ["0.8/x"], ".tox": ["py312/x"], ".nox": ["tests/x"],
        "only-the-tag": [],
    ]
    for (i, (name, files)) in inner.enumerated() {
        cargoProject(t, "Projects/rs\(i)")
        t.file("Projects/rs\(i)/target/\(name)/CACHEDIR.TAG", signature)
        for f in files { t.file("Projects/rs\(i)/target/\(name)/" + f) }
    }
    let got = tiers(artifacts(in: t), home: t.root)
    #expect(got.count == inner.count)
    for (i, (name, _)) in inner.enumerated() {
        let g = got["Projects/rs\(i)/target"]
        #expect(g?.0 == .cold, "\(name): \(String(describing: g))")
    }
}

/// A rescan answers from the saved facts, without reading the folder again.
@Test func aTaggedFolderInsideABuildFolderIsRememberedInTheIndex() throws {
    let t = Tree()
    cargoProject(t, "Projects/rs")
    t.file("Projects/rs/target/my-data/CACHEDIR.TAG", signature)
    t.file("Projects/rs/target/my-data/interview.mov")
    var options = ScanOptions()
    options.now += 300 * 86400
    let rules = shipped.rules.filter { $0.kind == .artifact }
    let cache = Artifacts.search(rules: rules, config: config([t.root]), options: options, home: t.root, isolated: false).cache
    let saved = try JSONDecoder().decode(Artifacts.Cache.self, from: JSONEncoder().encode(cache))
    let got = tiers(Artifacts.restore(saved.trees, rules: rules, options: options), home: t.root)
    #expect(got["Projects/rs/target"]?.0 == .review)
}

// MARK: Parts of a cache in use

@Test func anOldPartOfACacheUsedTodayIsNotOneClick() {
    let t = Tree()
    let parts = ["Library/Caches/pdm/http", "Library/Caches/Coursier/v1", "Library/Caches/deno/npm"]
    for p in parts + ["Library/Caches/pdm/wheels", "Library/Caches/Coursier/v2", "Library/Caches/deno/location_data/a"] { t.file(p + "/x") }
    var options = ScanOptions()
    options.minBytes = 0
    options.index = .off
    options.ignore = IgnoreList()
    options.home = t.root
    let rules = [
        "hatch.cache", "jvm.other-caches", "deno.cache", "clmfm.pdm.caches", "clmfm.coursier.downloads", "clmfm.deno.caches",
    ].map { here(rule($0), t) }
    func scan() -> [String: Tier] {
        let items = Scanner(catalog: Catalog(rules: rules), options: options).runAll(progress: nil).all.items
        return Dictionary(uniqueKeysWithValues: items.map { (String($0.path.dropFirst(t.root.count + 1)), $0.tier) })
    }
    t.ageAll("Library", days: 300)
    let unused = scan()
    for p in parts { #expect(unused[p] == .cold, "\(p)") }
    t.file("Library/Caches/pdm/wheels/new.whl")
    t.file("Library/Caches/Coursier/v2/new")
    t.file("Library/Caches/deno/location_data/a/new")
    let used = scan()
    for p in parts { #expect(used[p] == .hot, "\(p)") }
}
