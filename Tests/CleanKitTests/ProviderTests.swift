import Foundation
import SQLite3
import Testing

@testable import CleanKit

private func provider(_ id: String, _ name: String, params: String) -> Rule {
    Rule.make("id = \"\(id)\"\nkind = \"provider\"\nprovider = \"\(name)\"\ncost = \"none\"\n" + params)
}

/// Returns a canned answer per command name; records nothing else.
private func fakeTool(_ answers: [String: CommandResult]) -> CommandRunner {
    CommandRunner { argv, _ in answers[argv.prefix(3).joined(separator: " ")] ?? answers[argv.first ?? ""] }
}

// MARK: - versions

@Test func versionKeysOrderByNumbers() {
    func k(_ s: String) -> Providers.VersionKey? { Providers.versionKey(s) }
    #expect(k("1.82.0-aarch64")!.numbers == [1, 82, 0])
    #expect(k("iPhone15,2 17.5.1 (21F90)")! == .init(numbers: [17, 5, 1], build: "21F90"))
    #expect(k("1.9")! < k("1.10")!, "numbers, not text")
    #expect(k("17.5")! < k("17.5.1")!)
    #expect(k("latest") == nil)
}

@Test func versionsKeepActiveAndNewest() throws {
    let t = Tree()
    for v in ["1.0.0", "1.1.0", "1.2.0", "2.0.0"] { t.file("v/\(v)/bin") }
    t.age("v/1.0.0", days: 90); t.age("v/1.1.0", days: 60); t.age("v/1.2.0", days: 30); t.age("v/2.0.0", days: 1)
    try FileManager.default.createSymbolicLink(atPath: t.root + "/current", withDestinationPath: t.root + "/v/1.1.0")
    func old(_ params: String, isolated: Bool = false) -> [String] {
        let r = provider("p", "versions", params: "params.path = \"\(t.root)/v\"\n" + params)
        return Providers.versions(r, config: config([]), home: t.root, isolated: isolated).map { ($0.path as NSString).lastPathComponent }
            .sorted()
    }
    #expect(old("params.keep = 1\n") == ["1.0.0", "1.1.0", "1.2.0"], "newest by mtime kept")
    #expect(old("params.keep = 1\nparams.active = [\"\(t.root)/current\"]\n") == ["1.0.0", "1.2.0"], "active and newest kept")
    #expect(old("params.keep = 0\nparams.active = [\"\(t.root)/current\"]\nparams.sort = \"version\"\n") == ["1.0.0", "1.2.0", "2.0.0"])
    #expect(old("params.keep = 2\nparams.sort = \"version\"\n") == ["1.0.0", "1.1.0"], "newest two by version")
    #expect(old("params.active = [\"\(t.root)/missing\"]\n").isEmpty, "cannot tell which is in use: keep all")
    #expect(old("params.pattern = \"1.1*\"\nparams.keep = 0\n") == ["1.1.0"], "pattern limits the entries considered")
    #expect(
        Providers.versions(
            provider("p", "versions", params: "params.path = \"\(t.root)/v\"\n"), config: config([]), home: t.dir("other"), isolated: true
        ).isEmpty)
}

@Test func versionsOutsideHomeAreSkippedWhenIsolated() {
    let r = provider("p", "versions", params: "params.path = \"/usr/local/versions\"\n")
    #expect(Providers.versions(r, config: config([]), home: "/tmp/fake-home", isolated: true).isEmpty)
}

@Test func versionsFolderWithAnUnorderableNameIsKeptWhole() {
    let t = Tree()
    t.file("v/1.0/x"); t.file("v/stable/x"); t.file("v/2.0/x")
    let r = provider("p", "versions", params: "params.path = \"\(t.root)/v\"\nparams.sort = \"version\"\nparams.keep = 0\n")
    #expect(Providers.versions(r, config: config([]), home: t.root, isolated: false).isEmpty)
}

@Test func activeCommandNamesTheVersionInUse() {
    let t = Tree()
    t.file("v/1.0/x"); t.file("v/2.0/x"); t.age("v/1.0", days: 5); t.age("v/2.0", days: 9)
    let r = provider("p", "versions", params: "params.path = \"\(t.root)/v\"\nparams.keep = 0\nparams.active_command = [\"which-one\"]\n")
    let answer = "\(t.root)/v/2.0/Contents\n"
    let runner = CommandRunner { argv, _ in argv == ["which-one"] ? CommandResult(status: 0, output: answer) : nil }
    t.dir("v/2.0/Contents")
    var c = config([]); c.runner = runner
    #expect(Providers.versions(r, config: c, home: t.root, isolated: false).map(\.path) == [t.root + "/v/1.0"])
    c.runner = .none  // the command cannot run: keep everything
    #expect(Providers.versions(r, config: c, home: t.root, isolated: false).isEmpty)
}

// MARK: - Xcode

@Test func derivedDataOrphansAreJunk() throws {
    let t = Tree()
    let project = t.dir("work/Live.xcodeproj")
    for (folder, ws) in [("Live-abc", project), ("Gone-def", t.root + "/work/Gone.xcodeproj")] {
        t.dir("dd/\(folder)/Build")
        let data = try PropertyListSerialization.data(fromPropertyList: ["WorkspacePath": ws], format: .xml, options: 0)
        try data.write(to: URL(fileURLWithPath: t.root + "/dd/\(folder)/info.plist"))
    }
    t.dir("dd/Stub-ghi"); t.dir("dd/ModuleCache.noindex"); t.file("dd/loose.txt")
    let r = provider("xcode", "xcode-derived-data", params: "params.path = \"\(t.root)/dd\"\nparams.skip = [\"ModuleCache.noindex\"]\n")
    let found = Providers.derivedData(r, home: t.root, isolated: false).sorted { $0.path < $1.path }
    #expect(found.map { ($0.path as NSString).lastPathComponent } == ["Gone-def", "Live-abc", "Stub-ghi"])
    #expect(found[0].verdict?.tier == .junk && found[0].verdict?.cost == Cost.none)
    #expect(found[0].verdict?.reasons.first?.contains("no longer exists") == true)
    #expect(found[1].verdict?.tier == nil, "a live project is an ordinary age call")
    #expect(found[1].verdict?.label?.hasPrefix("Live.xcodeproj") == true)
    #expect(found[2].verdict?.label == "Stub (n)", "no info.plist: still listed, never called an orphan")
}

/// What only looks gone keeps its build folder on an ordinary age call.
@Test func derivedDataOfAProjectThatOnlyLooksGoneIsNoOrphan() throws {
    let t = Tree()
    t.dir("work")
    try FileManager.default.createSymbolicLink(atPath: t.root + "/work/disk", withDestinationPath: "/Volumes/NotPluggedIn/code")
    for path in [
        "/work/disk/App.xcodeproj", "/Library/CloudStorage/Dropbox/App.xcodeproj", "/Library/Mobile Documents/x/App.xcodeproj",
    ] { #expect(!Providers.gone(t.root + path, home: t.root), "\(path)") }
    #expect(!Providers.gone("/Volumes/NotPluggedIn/App.xcodeproj", home: t.root))
    #expect(!Providers.gone("/net/server/App.xcodeproj", home: t.root))
    #expect(Providers.gone(t.root + "/work/App.xcodeproj", home: t.root))
}

private let simList = """
    {"devices": {
      "com.apple.CoreSimulator.SimRuntime.iOS-17-5": [
        {"udid": "AAA", "name": "iPhone 15", "isAvailable": true, "dataPath": "/Users/x/Library/Developer/CoreSimulator/Devices/AAA/data", "state": "Shutdown"}],
      "com.apple.CoreSimulator.SimRuntime.iOS-16-4": [
        {"udid": "BBB", "name": "iPhone 14", "isAvailable": false, "dataPath": "/Users/x/Library/Developer/CoreSimulator/Devices/BBB/data", "state": "Shutdown"},
        {"udid": "CCC", "name": "iPad", "isAvailable": false, "dataPath": "", "state": "Shutdown"}]
    }}
    """

@Test func onlyUnavailableSimulatorsAreListed() {
    let d = Providers.unavailableDevices(listJSON: simList)
    #expect(
        d == [
            .init(
                udid: "BBB", name: "iPhone 14", runtime: "iOS 16.4", dataPath: "/Users/x/Library/Developer/CoreSimulator/Devices/BBB/data",
                runtimeID: "com.apple.CoreSimulator.SimRuntime.iOS-16-4")
        ])
    #expect(Providers.unavailableDevices(listJSON: "not json").isEmpty)
    #expect(Providers.runtimeLabel("com.apple.CoreSimulator.SimRuntime.watchOS-10-2") == "watchOS 10.2")
}

// MARK: - Tools

@Test func brewCleanupDryRunIsSized() {
    let out = """
        ==> This operation would free approximately 1.5GB of disk space.
        Would remove: /opt/homebrew/Cellar/node/21.0.0 (2,300 files, 1.2GB)
        Would remove: /opt/homebrew/Cellar/git/2.40.0 (400 files, 300.5MB)
        Would remove: /Users/x/Library/Caches/Homebrew/downloads/abc--node.tar.gz (50.0MB)
        Warning: something else
        """
    let (bytes, n) = Providers.parseBrewCleanup(out, skipUnder: "/Users/x/Library/Caches/Homebrew")
    #expect(n == 2 && bytes == 1_200_000_000 + 300_500_000, "the cache folder is another rule's: \(bytes)")
    let r = provider("brew", "homebrew", params: "")
    let runner = fakeTool(["brew cleanup -n": CommandResult(status: 0, output: out)])
    let items = Providers.homebrew(r, runner: runner, home: "/Users/x", now: 0)
    #expect(items.count == 1 && items[0].tier == .review, "never auto-cleaned: brew removes these itself")
    #expect(items[0].rebuild == "brew cleanup --prune=all")
    #expect(Providers.homebrew(r, runner: .none, home: "/Users/x", now: 0).isEmpty)
}

@Test func brewIsAskedAgainOnlyWhenHomebrewChanged() {
    let t = Tree()
    final class Asked: @unchecked Sendable { var n = 0 }
    let asked = Asked()
    let runner = CommandRunner { _, _ in
        asked.n += 1
        return CommandResult(status: 0, output: "Would remove: /opt/homebrew/Cellar/node/21 (2 files, 1GB)")
    }
    t.dir("brew/Cellar/node")
    t.age("brew/Cellar/node", days: 3)
    func ask(day: Int64) -> Int {
        Providers.homebrew(
            provider("brew", "homebrew", params: ""), runner: runner, home: t.root, now: day * 86400,
            memory: URL(fileURLWithPath: t.root + "/index.json"), prefixes: [t.root + "/brew"]
        ).count
    }
    #expect(ask(day: 1) == 1 && ask(day: 1) == 1 && asked.n == 1)
    #expect(ask(day: 2) == 1 && asked.n == 2, "a new day asks again")
    t.dir("brew/Cellar/node/22")
    #expect(ask(day: 2) == 1 && asked.n == 3, "a new version asks again")
}

@Test func dockerReportsReclaimableSpaceFromALocalDaemon() {
    let df = """
        {"Type":"Images","Size":"4.2GB","Reclaimable":"3.1GB (73%)"}
        {"Type":"Build Cache","Size":"2GB","Reclaimable":"1.5GB"}
        {"Type":"Containers","Size":"0B","Reclaimable":"0B"}
        {"Type":"Local Volumes","Size":"900MB","Reclaimable":"400MB (44%)"}
        """
    let local = #"{"Name":"default","Endpoints":{"docker":{"Host":"unix:///var/run/docker.sock"}}}"#
    let remote = #"{"Name":"prod","Endpoints":{"docker":{"Host":"ssh://me@build.example"}}}"#
    #expect(Providers.isLocalSocket(contextJSON: local))
    #expect(!Providers.isLocalSocket(contextJSON: remote) && !Providers.isLocalSocket(contextJSON: "nope"))
    let r = provider("docker", "docker", params: "")
    func run(_ ctx: String) -> [Item] {
        Providers.docker(
            r,
            runner: fakeTool([
                "docker context inspect": CommandResult(status: 0, output: ctx),
                "docker system df": CommandResult(status: 0, output: df),
            ]), now: 0)
    }
    let items = run(local).sorted { $0.path < $1.path }
    #expect(items.map(\.path) == ["docker://build-cache", "docker://images", "docker://local-volumes"], "empty ones are left out")
    #expect(items.map(\.bytes) == [1_500_000_000, 3_100_000_000, 400_000_000])
    #expect(items.allSatisfy { $0.tier >= .review }, "none of these is removed by moving files")
    #expect(items[2].tier == .protected && items[2].rebuild == nil)
    #expect(run(remote).isEmpty, "a remote daemon would be a network call")
    #expect(Providers.docker(r, runner: .none, now: 0).isEmpty, "daemon not running: no items")
}

@Test func dockerIsSkippedForARemoteHost() {
    #expect(Providers.dockerHostIsLocal([:]))
    #expect(Providers.dockerHostIsLocal(["DOCKER_HOST": "unix:///var/run/docker.sock"]))
    #expect(!Providers.dockerHostIsLocal(["DOCKER_HOST": "tcp://10.0.0.5:2376"]))
    #expect(!Providers.dockerHostIsLocal(["DOCKER_HOST": "ssh://me@box"]))
}

@Test func sizesParseLikeTheToolsPrintThem() {
    #expect(Providers.parseSize("1.2GB") == 1_200_000_000)
    #expect(Providers.parseSize("13.5kB") == 13_500)
    #expect(Providers.parseSize("512MB (50%)") == 512_000_000)
    #expect(Providers.parseSize("2GiB") == 2 * 1024 * 1024 * 1024)
    #expect(Providers.parseSize("0B") == 0 && Providers.parseSize("") == 0)
}

@Test func toolProvidersNeverRunWhenIsolated() {
    let boom = CommandRunner { argv, _ in
        Issue.record("ran \(argv)"); return nil
    }
    var c = config([])
    c.runner = boom
    for name in ["simulator-devices", "homebrew", "docker"] {
        let r = provider("p", name, params: "")
        let out = Providers.run(r, config: c, options: ScanOptions(), home: "/tmp/h", isolated: true)
        #expect(out.candidates.isEmpty && out.items.isEmpty)
    }
}

@Test func virtualItemsAreNeverAboveReviewFloor() {
    let r = provider("p", "docker", params: "")
    let i = Providers.virtualItem(r, path: "x://y", name: "n", bytes: 5, tier: .junk, cost: .none, reasons: [], command: nil, now: 0)
    #expect(i.tier == .review, "a path that is not on disk must never reach the Trash executor as cleanable")
}

// MARK: - The shipped rules

@Test func everyRulePackLoadsWithoutProblems() {
    let cat = Catalog.load(from: rulesRoot)
    #expect(cat.problems.isEmpty, "\(cat.problems)")
    let packs = Dictionary(uniqueKeysWithValues: cat.counts { $0.pack }.map { ($0.key, $0.count) })
    #expect(packs["poo"] ?? 0 >= 600)
    let kinds = Dictionary(uniqueKeysWithValues: cat.counts { $0.kind.rawValue }.map { ($0.key, $0.count) })
    #expect(kinds["artifact"] ?? 0 >= 140 && kinds["provider"] ?? 0 >= 64, "\(kinds)")
    #expect(cat.rules.contains { $0.id == "rust.cargo-registry" && $0.cost == .redownload }, "poo's schema decodes unchanged")
}

@Test func everyProviderRuleNamesAKnownProvider() {
    let cat = Catalog.load(from: rulesRoot)
    for r in cat.rules where r.kind == .provider {
        let p = r.provider ?? ""
        #expect(Providers.implemented.contains(p) || Providers.notImplemented[p] != nil, "\(r.id): unknown provider \(p)")
    }
    #expect(Providers.implemented.isDisjoint(with: Providers.notImplemented.keys))
}

@Test func everyArtifactRuleCanMatchSomething() {
    let cat = Catalog.load(from: rulesRoot)
    let artifacts = cat.rules.filter { $0.kind == .artifact }
    let m = ArtifactMatcher(artifacts)
    for r in artifacts {
        for n in r.names ?? [] where !Paths.hasGlob(n) {
            #expect(m.candidates(for: n).contains { m.rules[$0].id == r.id }, "\(r.id) is not indexed under \(n)")
        }
    }
}

let rulesRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Rules").standardized

// MARK: - Ported paths

@Test func portedPathsAreTaggedAndNotAlreadyInPoo() {
    let cat = Catalog.load(from: rulesRoot)
    let ported = cat.rules.filter { $0.pack == "ported" }
    func key(_ p: String) -> String { p.replacingOccurrences(of: "$HOME", with: "~").trimmingSuffix("/") }
    let poo = Set(cat.rules.filter { $0.pack == "poo" }.flatMap { $0.paths ?? [] }.map(key))
    #expect(ported.count >= 60, "\(ported.count)")
    let source = try! Regex(#"^upstream:[a-z_]+\.sh:\d+$"#)
    for r in ported {
        #expect(r.kind == .path)
        #expect(r.provenance?.wholeMatch(of: source) != nil, "\(r.id): source \(r.provenance ?? "none")")
        #expect(!(r.description ?? "").isEmpty && r.cost != .data, "\(r.id)")
        for p in r.paths ?? [] {
            #expect(p.hasPrefix("~/") || p.hasPrefix("/"), "\(r.id): \(p)")
            #expect(!p.hasSuffix("/*") && !p.contains("$"), "\(r.id): \(p)")
            #expect(!poo.contains(key(p)), "\(r.id): \(p) is already a poo rule")
        }
        if r.system == true { #expect(r.enabled == false, "\(r.id): system paths stay off until asked for") }
    }
}

@Test func portedAppCachesNameTheProcessThatOwnsThem() {
    let cat = Catalog.load(from: rulesRoot)
    func running(_ id: String) -> [String] { cat.rules.first { $0.id == id }?.running_apps ?? [] }
    #expect(running("ported.app-caches.cursor-cache") == ["Cursor"])
    #expect(running("ported.app-caches.vs-code-cache").contains("Code"))
    #expect(running("ported.user.arc-code-cache") == ["Arc"])
    #expect(running("ported.user.utm-sandbox-cache") == ["UTM"])
    #expect(running("ported.dev.simulator-runtime-cache").contains("Xcode"))
    let ported = cat.rules.filter { $0.pack == "ported" }
    let unguarded = ported.filter { ($0.running_apps ?? []).isEmpty }.count
    #expect(unguarded * 4 <= ported.count, "most ported rules name their owner: \(unguarded) of \(ported.count) do not")
}

// MARK: - Providers and the user's data

private func shippedRule(_ id: String) -> Rule { Catalog.load(from: rulesRoot).rules.first { $0.id == id }! }

/// What a scan says of a provider's finds once `KeepSafe` has seen them, untouched for 300 days.
private func judged(_ found: [Candidate], _ t: Tree) -> [String: Item] {
    var options = ScanOptions()
    options.now += 300 * 86400
    let items = KeepSafe.check(found, home: t.root).map { item($0, options: options) }
    return Dictionary(uniqueKeysWithValues: items.map { (($0.path as NSString).lastPathComponent, $0) })
}

/// Simulators whose runtime is gone, judged as a scan does. `boot` is what each `device.plist` says beside its name.
private func goneSimulators(_ t: Tree, _ boot: [String: [String: Any]]) throws -> [String: Item] {
    let runtime = "com.apple.CoreSimulator.SimRuntime.iOS-16-4"
    var listed: [String] = []
    for (id, dates) in boot {
        let device: [String: Any] = ["UDID": id, "name": id, "runtime": runtime, "state": 1].merging(dates) { $1 }
        let plist = try PropertyListSerialization.data(fromPropertyList: device, format: .xml, options: 0)
        t.file("\(devices)/\(id)/device.plist", String(decoding: plist, as: UTF8.self))
        t.dir("\(devices)/\(id)/data/Library")
        listed.append("{\"udid\": \"\(id)\", \"isAvailable\": false, \"dataPath\": \"\(t.root)/\(devices)/\(id)/data\"}")
    }
    let answers = [
        "devices": "{\"devices\": {\"\(runtime)\": [\(listed.joined(separator: ", "))]}}",
        "list": "{\"A\": {\"runtimeIdentifier\": \"com.apple.CoreSimulator.SimRuntime.iOS-18-0\"}}",
    ]
    let runner = CommandRunner { argv, _ in answers[argv[3]].map { CommandResult(status: 0, output: $0) } }
    return judged(Providers.simulatorDevices(shippedRule("simulator.devices"), runner: runner, home: t.root, now: 0), t)
}
private let devices = "Library/Developer/CoreSimulator/Devices"
private let never = Date(timeIntervalSince1970: -62_135_596_800)  // year 1: the placeholder for "not yet"

@Test func onlyASimulatorThatWasNeverUsedIsOneClickWhenItsRuntimeIsGone() throws {
    let t = Tree()
    let app = "data/Containers/Data/Application"
    t.file("\(devices)/APPS/\(app)/A/Documents/only-copy.sqlite")
    t.dir("\(devices)/EMPTY-CONTAINERS/\(app)")
    t.file("\(devices)/PHOTO/data/Media/DCIM/100APPLE/IMG_0001.HEIC")
    let used = Date(timeIntervalSince1970: 1_700_000_000)
    let got = try goneSimulators(
        t,
        [
            "NEW": ["lastBootedAt": never], "EMPTY-CONTAINERS": ["lastBootedAt": never, "lastUsedAt": never],
            "APPS": ["lastBootedAt": never], "PHOTO": ["lastBootedAt": used], "NO-DATE": [:], "BAD-DATE": ["lastBootedAt": "yes"],
            "USED": ["lastBootedAt": never, "lastUsedAt": used], "RUNNING": ["lastBootedAt": used, "state": 3],
        ])
    #expect(got["NEW"]?.tier == .cold && got["EMPTY-CONTAINERS"]?.tier == .cold)
    for id in ["APPS", "PHOTO", "NO-DATE", "BAD-DATE", "USED"] {
        #expect(got[id]?.tier == .review, "\(id)")
        #expect(got[id]?.reasons.first?.hasPrefix("may hold apps, photos or files you put in it") == true, "\(id)")
    }
    #expect(got["RUNNING"]?.tier == .hot)
}

@Test func aSimulatorThatCannotBeReadIsNotOneClick() throws {
    let t = Tree()
    let locked = ["DATA": "data", "CONTAINERS": "data/Containers"].map { t.dir("\(devices)/\($0.key)/\($0.value)") }
    let readable = try goneSimulators(t, ["DATA": ["lastBootedAt": never], "CONTAINERS": ["lastBootedAt": never]])
    #expect(readable.count == 2 && readable.values.allSatisfy { $0.tier == .cold })
    for p in locked { chmod(p, 0) }
    defer { for p in locked { chmod(p, 0o755) } }
    for id in ["DATA", "CONTAINERS"] {
        let c = Candidate(
            path: "\(t.root)/\(devices)/\(id)", rule: shippedRule("simulator.devices"), fromEach: false,
            verdict: Verdict(tier: .cold, reasons: ["runtime removed"]))
        #expect(judged([c], t)[id]?.tier == .review, "\(id)")
    }
}

/// The whole scan, not `KeepSafe` alone: what a provider finds is checked too.
@Test func aScanChecksWhatProvidersFind() {
    let t = Tree()
    var r = shippedRule("browser.chrome-snapshots")
    r.params?["path"] = .string(t.root + "/Snapshots")
    r.running_apps = nil
    for v in ["120.0.1.1", "121.0.1.1"] { t.file("Snapshots/\(v)/Default/Bookmarks") }
    var catalog = Catalog(rules: [r])
    catalog.expansion = config([t.root])
    var options = ScanOptions()
    options.index = .off
    options.ignore = IgnoreList()
    let items = Scanner(catalog: catalog, options: options).runAll(progress: nil).all.items
    #expect(items.map(\.path) == [t.root + "/Snapshots/120.0.1.1"])
    #expect(items.first?.tier == .review)
}

/// The remover refuses browser profile data, so a scan must not promise its space.
@Test func chromesCopiesOfTheProfileAreNotOneClick() {
    let t = Tree()
    var r = shippedRule("browser.chrome-snapshots")
    let snapshots = "Library/Application Support/Google/Chrome/Snapshots"
    r.params?["path"] = .string(t.root + "/" + snapshots)
    for v in ["120.0.1.1", "121.0.1.1", "122.0.1.1"] { t.file("\(snapshots)/\(v)/Default/Bookmarks") }
    let got = judged(Providers.versions(r, config: config([t.root]), home: t.root, isolated: true), t)
    #expect(Set(got.keys) == ["120.0.1.1", "121.0.1.1"])
    for (v, i) in got { #expect(i.tier == .review, "\(v)") }
}

/// Old versions of a program and builds are not user data: nothing here may hold them back.
@Test func oldProgramVersionsAndBuildsFromProvidersAreStillCleaned() {
    let t = Tree()
    var r = shippedRule("raycast.node-runtimes")
    let node = "Library/Application Support/com.raycast.macos/node/runtime"
    r.params?["path"] = .string(t.root + "/" + node)
    // Deeper than the database check reads.
    for v in ["node-v20", "node-v22"] { t.file("\(node)/\(v)/lib/node_modules/npm/node_modules/a/node_modules/b/lib/c/d/x.js") }
    t.age("\(node)/node-v20", days: 9)
    t.file("DerivedData/App-abc/Index.noindex/DataStore/v5/units/db.sqlite")
    var d = shippedRule("xcode.derived-data")
    d.params?["path"] = .string(t.root + "/DerivedData")
    let got = judged(
        Providers.versions(r, config: config([t.root]), home: t.root, isolated: true)
            + Providers.derivedData(d, home: t.root, isolated: true), t)
    #expect(got["node-v20"]?.tier == .cold)
    #expect(got["App-abc"]?.tier == .cold)
}

// MARK: - VS Code-family editors

/// A `workspaceStorage/<hash>` folder under `root` with `json` as its `workspace.json` and the state database the editor
/// writes, holding `rows`.
private func workspace(_ t: Tree, _ hash: String, _ json: String?, root: String = "ws", rows: [String: String] = [:]) {
    stateDatabase(t.dir("\(root)/\(hash)") + "/state.vscdb", rows)
    if let json { t.file("\(root)/\(hash)/workspace.json", json) }
}

/// A VS Code state database: one `ItemTable` of keys and values.
private func stateDatabase(_ path: String, _ rows: [String: String]) {
    var db: OpaquePointer?
    sqlite3_open(path, &db)
    defer { sqlite3_close(db) }
    sqlite3_exec(db, "CREATE TABLE ItemTable (key TEXT UNIQUE ON CONFLICT REPLACE, value BLOB)", nil, nil, nil)
    for (k, v) in rows {
        let quoted = { (s: String) in "'" + s.replacingOccurrences(of: "'", with: "''") + "'" }
        sqlite3_exec(db, "INSERT INTO ItemTable VALUES (\(quoted(k)), \(quoted(v)))", nil, nil, nil)
    }
}

/// Scans `rules` over the fixture the way the app does, with `running` as the open apps; items by folder name.
private func scanned(_ rules: [Rule], _ t: Tree, running: Set<String> = []) -> [String: Item] {
    var catalog = Catalog(rules: rules)
    catalog.expansion = config([t.root])
    var options = ScanOptions()
    options.index = .off
    options.ignore = IgnoreList()
    options.home = t.root
    options.runningApps = { running }
    let items = Scanner(catalog: catalog, options: options).runAll(progress: nil).all.items
    return Dictionary(items.map { (($0.path as NSString).lastPathComponent, $0) }, uniquingKeysWith: { a, _ in a })
}

private func workspaceRule(_ t: Tree, roots: [String] = ["ws"], chatsInDatabase: [String] = []) -> Rule {
    var r = shippedRule("clmfm.editor.workspaces-of-deleted-projects")
    r.params?["path"] = .list(roots.map { t.root + "/" + $0 })
    r.params?["chats_in_database"] = .list(chatsInDatabase.map { t.root + "/" + $0 })
    return r
}

@Test func onlyTheStateOfADeletedProjectIsOffered() throws {
    let t = Tree()
    t.dir("code/live app")
    workspace(t, "live", #"{"folder": "file://\#(t.root)/code/live%20app"}"#)
    workspace(t, "gone", #"{"folder": "file://\#(t.root)/code/gone%20app"}"#)
    workspace(t, "gonews", #"{"workspace": "file://\#(t.root)/code/team.code-workspace"}"#)
    workspace(t, "remote", #"{"folder": "vscode-remote://ssh-remote%2Bbox/home/me/app"}"#)
    workspace(t, "unmounted", #"{"folder": "file:///Volumes/NoSuchDisk-\#(UUID().uuidString)/app"}"#)
    workspace(t, "outside", #"{"folder": "file:///private/no-such-place-\#(UUID().uuidString)/app"}"#)
    // A link to a disk that is not plugged in: the project may be there.
    try FileManager.default.createSymbolicLink(
        atPath: t.root + "/ext-disk", withDestinationPath: "/Volumes/NoSuchDisk-\(UUID().uuidString)")
    workspace(t, "linked", #"{"folder": "file://\#(t.root)/ext-disk/app"}"#)
    workspace(t, "dots", #"{"folder": "file://\#(t.root)/code/live%20app/../gone"}"#)
    // A signed-out cloud drive looks deleted.
    workspace(t, "cloud", #"{"folder": "file://\#(t.root)/Library/CloudStorage/Dropbox/app"}"#)
    workspace(t, "empty", nil)
    workspace(t, "broken", "not json")
    let found = Providers.editorWorkspaces(workspaceRule(t, roots: ["ws", "missing"]), home: t.root, isolated: true)
    #expect(Set(found.map { ($0.path as NSString).lastPathComponent }) == ["gone", "gonews"])
    let gone = found.first { $0.path.hasSuffix("/gone") }
    #expect(gone?.verdict?.label?.hasPrefix("gone app · ") == true)
    #expect(gone?.verdict?.tier == nil, "the rule's tier decides, so an open editor still holds it")
    #expect(gone?.verdict?.reasons.first?.contains("no longer exists") == true)
}

@Test func theStateOfADeletedProjectIsOneClickOnlyWithoutChatsAndWithTheEditorClosed() {
    let t = Tree()
    t.dir("code/live")
    workspace(t, "live", #"{"folder": "file://\#(t.root)/code/live"}"#)
    workspace(t, "gone", #"{"folder": "file://\#(t.root)/code/gone"}"#)
    workspace(t, "chatted", #"{"folder": "file://\#(t.root)/code/chatted"}"#)
    t.file("ws/chatted/chatSessions/one.json", "{}")
    // A chat VS Code opened but nobody typed in: the index says it is empty.
    let index = #"{"version":1,"entries":{"e1":{"sessionId":"e1","isEmpty":true},"e2":{"sessionId":"e2","isEmpty":true}}}"#
    workspace(t, "unused", #"{"folder": "file://\#(t.root)/code/unused"}"#, rows: ["chat.ChatSessionStore.index": index])
    t.file("ws/unused/chatSessions/e1.jsonl", "{}")
    t.file("ws/unused/chatEditingSessions/e2/state.json", "{}")
    // Older VS Code kept chats in the workspace database only; the view's own key is not a chat.
    let history = #"{"history":{"copilot":[{"inputText":"make it round"}]}}"#
    workspace(
        t, "olddb", #"{"folder": "file://\#(t.root)/code/olddb"}"#,
        rows: ["memento/interactive-session": history, "memento/interactive-session-view-copilot": "{}"])
    workspace(
        t, "viewonly", #"{"folder": "file://\#(t.root)/code/viewonly"}"#,
        rows: ["memento/interactive-session-view-copilot": #"{"x":1}"#, "memento/interactive-session": #"{"history":{"copilot":[]}}"#])
    workspace(t, "pending", #"{"folder": "file://\#(t.root)/code/pending"}"#)
    t.file("ws/pending/state.vscdb-wal", "unwritten")
    workspace(t, "baddb", #"{"folder": "file://\#(t.root)/code/baddb"}"#)
    t.file("ws/baddb/state.vscdb", "not a database")
    workspace(t, "cursor", #"{"folder": "file://\#(t.root)/code/gone2"}"#, root: "cursorws")
    var every = shippedRule("editor.workspace-storage")
    every.paths = [t.root + "/ws", t.root + "/cursorws"]
    let mine = workspaceRule(t, roots: ["ws", "cursorws"], chatsInDatabase: ["cursorws"])
    let closed = scanned([every, mine], t)
    #expect(closed.count == 9, "one item per folder")
    #expect(closed["pending"]?.tier == .review, "writes still in the log may be chats")
    #expect(closed["unused"]?.tier == .cold, "only empty chats")
    #expect(closed["viewonly"]?.tier == .cold)
    #expect(closed["olddb"]?.tier == .review)
    #expect(closed["baddb"]?.tier == .review, "a database it cannot read may hold chats")
    #expect(closed["gone"]?.rule == mine.id && closed["gone"]?.tier == .cold)
    #expect(closed["live"]?.rule == every.id && closed["live"]?.tier == .review)
    #expect(closed["chatted"]?.tier == .review)
    #expect(closed["chatted"]?.reasons.first == "holds 1 AI chat, which cannot be made again")
    #expect(closed["cursor"]?.tier == .review, "this editor keeps chats in its database")
    let open = scanned([every, mine], t, running: ["Code"])
    #expect(open["gone"]?.tier == .hot)
}

/// An `extensions.json` listing `(id, version, folder)`.
private func extensionList(_ entries: [(String, String, String)]) -> String {
    "["
        + entries.map { #"{"identifier": {"id": "\#($0.0)"}, "version": "\#($0.1)", "relativeLocation": "\#($0.2)"}"# }
        .joined(separator: ",") + "]"
}

private func extensionRule(_ t: Tree, profiles: [String]? = nil) -> Rule {
    var r = shippedRule("clmfm.editor.old-extension-versions")
    r.params?["path"] = .list([t.root + "/ext"])
    r.params?["profiles"] = .list(profiles ?? [t.root + "/profiles"])
    return r
}

@Test func onlyExtensionVersionsNoProfileLoadsAreOffered() {
    let t = Tree()
    for f in [
        "acme.tool-1.2.0", "acme.tool-1.1.0", "acme.tool-1.3.0", "acme.tool-2-0.9.0", "acme.tool-pro-0.9.0",
        "anthropic.claude-code-2.1.90-darwin-arm64", "anthropic.claude-code-2.1.73-darwin-arm64", "loner.thing-1.0.0",
        "kept.thing-1.0.0", "Acme.Case-2.0.0", "acme.case-1.0.0", "pinned.old-1.0.0", "pinned.old-0.5.0",
    ] {
        t.file("ext/\(f)/package.json", "{}")
    }
    t.file(
        "ext/extensions.json",
        """
        [{"identifier": {"id": "acme.tool"}, "version": "1.2.0", "relativeLocation": "acme.tool-1.2.0"},
         {"identifier": {"id": "anthropic.claude-code"}, "version": "2.1.90",
          "location": {"path": "\(t.root)/ext/anthropic.claude-code-2.1.90-darwin-arm64"}},
         {"identifier": {"id": "acme.case"}, "version": "2.0.0", "relativeLocation": "Acme.Case-2.0.0"},
         {"identifier": {"id": "pinned.old"}, "version": "1.0.0", "relativeLocation": "pinned.old-1.0.0"}]
        """)
    // Another profile still loads an older version.
    t.file("profiles/2f9daeda/extensions.json", extensionList([("pinned.old", "0.5.0", "pinned.old-0.5.0")]))
    t.file("ext/.obsolete", #"{"loner.thing-1.0.0": true, "kept.thing-1.0.0": false}"#)
    let found = Providers.editorExtensions(extensionRule(t), home: t.root, isolated: true)
    let names = Set(found.map { ($0.path as NSString).lastPathComponent })
    // acme.tool-1.3.0 is newer than the one in use (an update waiting for a restart); acme.tool-2-0.9.0 is another extension.
    #expect(names == ["acme.tool-1.1.0", "anthropic.claude-code-2.1.73-darwin-arm64", "loner.thing-1.0.0", "acme.case-1.0.0"])
    #expect(found.allSatisfy { $0.verdict?.tier == nil })
    let old = found.first { $0.path.hasSuffix("acme.tool-1.1.0") }
    #expect(old?.verdict?.reasons == ["an older copy of acme.tool; the editor loads 1.2.0"])
    // A profile list that cannot be read: what it may list is never called unused.
    t.file("profiles/broken/extensions.json", "[{\"identifier\": ")
    let corrupt = Providers.editorExtensions(extensionRule(t), home: t.root, isolated: true)
    #expect(corrupt.map { ($0.path as NSString).lastPathComponent } == ["loner.thing-1.0.0"])
    try? FileManager.default.removeItem(atPath: t.root + "/profiles/broken")
    // Profiles that cannot be paired with the folder: only what .obsolete names.
    let unpaired = Providers.editorExtensions(extensionRule(t, profiles: []), home: t.root, isolated: true)
    #expect(unpaired.map { ($0.path as NSString).lastPathComponent } == ["loner.thing-1.0.0"])
    // No list at all: only what .obsolete names.
    try? FileManager.default.removeItem(atPath: t.root + "/ext/extensions.json")
    let bare = Providers.editorExtensions(extensionRule(t), home: t.root, isolated: true)
    #expect(Set(bare.map { ($0.path as NSString).lastPathComponent }) == ["loner.thing-1.0.0"])
}

@Test func oldExtensionVersionsAreOneClickOnlyWithTheEditorClosed() {
    let t = Tree()
    for f in ["acme.tool-1.2.0", "acme.tool-1.1.0"] { t.file("ext/\(f)/package.json", "{}") }
    t.file("ext/extensions.json", extensionList([("acme.tool", "1.2.0", "acme.tool-1.2.0")]))
    #expect(scanned([extensionRule(t)], t)["acme.tool-1.1.0"]?.tier == .junk)
    #expect(scanned([extensionRule(t)], t, running: ["Code"])["acme.tool-1.1.0"]?.tier == .hot)
}
