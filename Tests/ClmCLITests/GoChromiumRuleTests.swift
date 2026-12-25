import Darwin
import Foundation
import Testing

@testable import CleanKit

/// `Rules/clmfm/go.toml` and `browsers.toml`. Every home is a fixture under the temp folder.
@Suite struct GoChromiumRuleTests {
    let files = FileManager.default
    let catalog = Catalog.load(from: CLIFixture.repo.appendingPathComponent("Rules"))

    private func put(_ fx: CLIFixture, _ rel: String, text: String? = nil) throws {
        let file = fx.home.appendingPathComponent(rel)
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (text.map { Data($0.utf8) } ?? Data(count: 1 << 20)).write(to: file)
    }

    private func scan(_ fx: CLIFixture) throws -> [(path: String, rule: String, tier: String)] {
        let r = try fx.run(["scan", "--json", "--min-mb", "0"])
        #expect(r.status == 0, "\(r.err)")
        let items = (r.json as? [String: Any])?["items"] as? [[String: Any]] ?? []
        return items.map { ($0["path"] as? String ?? "", $0["rule"] as? String ?? "", $0["tier"] as? String ?? "") }
    }

    private func rule(_ id: String) throws -> Rule { try #require(catalog.rules.first { $0.id == id }) }

    // MARK: Go

    @Test func aModuleCacheOutsideGoIsOneItem() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        try put(fx, ".go/pkg/mod/cache/download/x")
        let alone = try scan(fx).filter { $0.path.hasSuffix("/pkg/mod") }
        #expect(alone.map(\.rule) == ["clmfm.go.mod-cache"])
        #expect(alone.first?.path.hasSuffix("/.go/pkg/mod") == true)

        try put(fx, "go/pkg/mod/cache/download/x")
        let both = try scan(fx).filter { $0.path.contains("/pkg/mod") }
        #expect(both.count == 2 && Set(both.map(\.path)).count == 2, "\(both)")
        #expect(Set(both.map(\.rule)) == ["clmfm.go.mod-cache", "go.mod-cache"])
        #expect(Set(both.map(\.tier)).count == 1, "\(both)")
    }

    @Test func itIsTieredAsTheImportedRule() throws {
        let ours = try rule("clmfm.go.mod-cache")
        let theirs = try #require(catalog.rules.first { $0.paths?.contains("~/go/pkg/mod") == true })
        #expect(ours.cost == theirs.cost)
        #expect(ours.tier == theirs.tier)
        #expect(ours.warm_days == theirs.warm_days)
        #expect(ours.idle_days == theirs.idle_days)
        #expect(ours.min_age_days == theirs.min_age_days)
        #expect(ours.running_apps == theirs.running_apps)
    }

    @Test func goSettingsAreReadInOrder() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let home = fx.home.path
        func found(_ env: [String: String]) -> String? { Providers.configuredModCache(home: home, environment: env) }
        #expect(found([:]) == nil)
        #expect(found(["GOPATH": "/env/a:/env/b"]) == "/env/a/pkg/mod")
        #expect(found(["GOPATH": "/env/a", "GOMODCACHE": "/env/mod"]) == "/env/mod")
        #expect(found(["GOMODCACHE": "relative"]) == nil)
        try put(fx, "Library/Application Support/go/env", text: "# a comment\nGOFLAGS=-x\nGOPATH=/file/path\n")
        // As `go` does: the environment wins key by key, the file fills the rest.
        #expect(found(["GOMODCACHE": "/env/mod"]) == "/env/mod")
        #expect(found([:]) == "/file/path/pkg/mod")
        #expect(found(["GOPATH": "/env/a"]) == "/env/a/pkg/mod")
        try put(fx, "Library/Application Support/go/env", text: "GOMODCACHE=/file/mod\n")
        #expect(found(["GOPATH": "/env/a"]) == "/file/mod")
    }

    @Test func goenvNamesTheFileOnlyInsideHome() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let outside = try CLIFixture()
        defer { outside.remove() }
        let home = fx.home.path
        try put(fx, "Library/Application Support/go/env", text: "GOMODCACHE=/default/mod\n")
        try put(fx, "my/goenv", text: "GOMODCACHE=/mine/mod\n")
        try put(outside, "goenv", text: "GOMODCACHE=/outside/mod\n")
        try files.createSymbolicLink(atPath: home + "/linked-env", withDestinationPath: outside.home.path + "/goenv")
        func found(_ goenv: String) -> String? { Providers.configuredModCache(home: home, environment: ["GOENV": goenv]) }
        #expect(found("") == "/default/mod")
        #expect(found(home + "/my/goenv") == "/mine/mod")
        for bad in ["off", outside.home.path + "/goenv", home + "/linked-env", home + "/my", home + "/none"] {
            #expect(found(bad) == nil, "\(bad)")
        }
    }

    @Test func theDefaultCacheReachedThroughALinkIsOneItem() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        try put(fx, "go/pkg/mod/cache/download/x")
        try files.createSymbolicLink(atPath: fx.home.path + "/.go", withDestinationPath: fx.home.path + "/go")
        let found = try scan(fx).filter { $0.path.hasSuffix("/pkg/mod") }
        #expect(found.map(\.rule) == ["go.mod-cache"], "\(found)")
    }

    @Test func aHomeUnderPrivateFindsItsCacheAndModel() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let home = try #require(Paths.real(fx.home.path))
        try #require(home.hasPrefix("/private/"))
        try put(fx, ".go/pkg/mod/cache/download/x")
        try put(fx, support + "Foo/Local State", text: "{}")
        try put(fx, support + "Foo/OptGuideOnDeviceModel/weights.bin")
        let go = Providers.goModCache(try rule("clmfm.go.mod-cache"), home: home, environment: [:])
        #expect(go.map(\.path) == [home + "/.go/pkg/mod"])
        let model = Providers.chromiumModels(try rule("clmfm.chromium.ai-models"), home: home, isolated: true)
        #expect(model.map(\.path) == [home + "/" + support + "Foo/OptGuideOnDeviceModel"])
    }

    @Test func aConfiguredCacheMustBeARealModuleCacheInsideHome() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let outside = try CLIFixture()
        defer { outside.remove() }
        let home = fx.home.path
        try put(fx, "custom/mod/cache/download/x")
        try put(fx, "plain/file")
        try put(outside, "mod/cache/download/x")
        try files.createSymbolicLink(atPath: home + "/link", withDestinationPath: outside.home.path + "/mod")
        let go = try rule("clmfm.go.mod-cache")
        func found(_ modcache: String) -> [String] {
            Providers.goModCache(go, home: home, environment: ["GOMODCACHE": modcache]).map(\.path)
        }
        #expect(found(home + "/custom/mod") == [home + "/custom/mod"])
        for bad in [home + "/plain", home, outside.home.path + "/mod", home + "/link", home + "/custom/../../x"] {
            #expect(found(bad).isEmpty, "\(bad)")
        }
    }

    // MARK: Chromium

    private let support = "Library/Application Support/"

    @Test func aModelInAChromiumProfileRootIsOneItem() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        try put(fx, support + "Foo/OptGuideOnDeviceModel/weights.bin")
        #expect(try scan(fx).filter { $0.path.contains("OptGuide") }.isEmpty, "no Local State, no item")

        try put(fx, support + "Foo/Local State", text: "{}")
        try put(fx, support + "Arc/User Data/Local State", text: "{}")
        try put(fx, support + "Arc/User Data/OptGuideOnDeviceModel/weights.bin")
        try put(fx, support + "Google/Chrome/Local State", text: "{}")
        try put(fx, support + "Google/Chrome/OptGuideOnDeviceModel/weights.bin")
        let found = try scan(fx).filter { $0.path.contains("OptGuide") }
        let ours = found.filter { $0.rule == "clmfm.chromium.ai-models" }.map(\.path)
        #expect(ours.count == 2 && ours.allSatisfy { !$0.contains("Google") }, "\(found)")
        #expect(found.filter { $0.path.contains("Google/Chrome") }.count == 1, "\(found)")
        // Just written: never in one click.
        #expect(found.filter { $0.rule == "clmfm.chromium.ai-models" }.allSatisfy { $0.tier == "hot" }, "\(found)")
    }

    @Test func itIsColdAfterThirtyDaysAndHeldWhileTheBrowserRuns() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let home = fx.home.path
        try put(fx, support + "BraveSoftware/Brave-Browser/Local State", text: "{}")
        try put(fx, support + "BraveSoftware/Brave-Browser/OptGuideOnDeviceModel/weights.bin")
        let model = try rule("clmfm.chromium.ai-models")
        let found = try #require(Providers.chromiumModels(model, home: home, isolated: true).first)
        let scanner = Scanner(catalog: catalog)
        var m = Measure()
        m.bytes = 1 << 20
        func tier(_ days: Int64, _ running: Set<String> = []) -> Tier {
            m.newest = scanner.options.now - days * 86400
            return scanner.classify(found.rule, m, running: running).0
        }
        #expect(tier(29) == .warm)
        #expect(tier(31) == .cold)
        #expect(tier(31, ["Brave Browser"]) == .hot)
        #expect(Scanner.mustKeep(found, running: ["Brave Browser"]))
    }

    @Test func anOpenProfileIsHeldWhateverItsProcessIsCalled() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let home = fx.home.path
        try put(fx, support + "Foo/Local State", text: "{}")
        try put(fx, support + "Foo/OptGuideOnDeviceModel/weights.bin")
        let model = try rule("clmfm.chromium.ai-models")
        func floor() -> Tier? { Providers.chromiumModels(model, home: home, isolated: true).first?.verdict?.floor }
        #expect(floor() == nil)
        let lock = home + "/" + support + "Foo/SingletonLock"
        try files.createSymbolicLink(atPath: lock, withDestinationPath: "my-mac-\(getpid())")
        #expect(floor() == .hot)
        try files.removeItem(atPath: lock)
        try files.createSymbolicLink(atPath: lock, withDestinationPath: "my-mac-99999999")
        #expect(floor() == nil, "left by a crash")
    }

    @Test func theModelIsAgedFromTheLastTimeTheBrowserRan() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let state = support + "Foo/Local State"
        try put(fx, state, text: "{}")
        try put(fx, support + "Foo/OptGuideOnDeviceModel/weights.bin")
        let model = try rule("clmfm.chromium.ai-models")
        let scanner = Scanner(catalog: catalog)
        var m = Measure()
        m.bytes = 1 << 20
        m.newest = scanner.options.now - 90 * 86400
        func tier(stateDaysOld days: Int64) throws -> Tier {
            let date = Date(timeIntervalSince1970: TimeInterval(scanner.options.now - days * 86400))
            try files.setAttributes([.modificationDate: date], ofItemAtPath: fx.home.path + "/" + state)
            let c = try #require(Providers.chromiumModels(model, home: fx.home.path, isolated: true).first)
            return scanner.item(for: c, measure: m, running: []).tier
        }
        let inUse = try tier(stateDaysOld: 1)
        #expect(inUse == .warm && !inUse.autoCleanable)
        #expect(try tier(stateDaysOld: 45) == .cold)
    }

    @Test func linksOutOfHomeAreRefused() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let outside = try CLIFixture()
        defer { outside.remove() }
        let home = fx.home.path
        try put(outside, "Far/Local State", text: "{}")
        try put(outside, "Far/OptGuideOnDeviceModel/weights.bin")
        try put(fx, support + "Near/Local State", text: "{}")
        let model = try rule("clmfm.chromium.ai-models")
        func found() -> [String] { Providers.chromiumModels(model, home: home, isolated: true).map(\.path) }
        // A linked browser folder.
        try files.createSymbolicLink(atPath: home + "/" + support + "Far", withDestinationPath: outside.home.path + "/Far")
        #expect(found().isEmpty)
        // A linked model folder.
        try files.createSymbolicLink(
            atPath: home + "/" + support + "Near/OptGuideOnDeviceModel",
            withDestinationPath: outside.home.path + "/Far/OptGuideOnDeviceModel")
        #expect(found().isEmpty)
    }

    @Test func aLocalStateThatIsAFolderOrALinkIsRefused() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let home = fx.home.path
        try put(fx, support + "Folder/Local State/x")
        try put(fx, support + "Folder/OptGuideOnDeviceModel/weights.bin")
        try put(fx, support + "Link/OptGuideOnDeviceModel/weights.bin")
        try put(fx, "state", text: "{}")
        try files.createSymbolicLink(atPath: home + "/" + support + "Link/Local State", withDestinationPath: home + "/state")
        let model = try rule("clmfm.chromium.ai-models")
        #expect(Providers.chromiumModels(model, home: home, isolated: true).isEmpty)
    }

    @Test func aLockThatIsNotALinkHoldsTheModel() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        try put(fx, support + "Foo/Local State", text: "{}")
        try put(fx, support + "Foo/OptGuideOnDeviceModel/weights.bin")
        try put(fx, support + "Foo/SingletonLock", text: "")
        let model = try rule("clmfm.chromium.ai-models")
        #expect(Providers.chromiumModels(model, home: fx.home.path, isolated: true).first?.verdict?.floor == .hot)
    }

    @Test func aFolderNamedByBundleIDBelongsToItsApp() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        try put(fx, support + "com.operasoftware.Opera/Local State", text: "{}")
        try put(fx, support + "com.operasoftware.Opera/OptGuideOnDeviceModel/weights.bin")
        let plist = [
            "CFBundleIdentifier": "com.operasoftware.Opera", "CFBundleName": "Opera", "CFBundleExecutable": "OperaBinary",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try put(fx, "Applications/Opera.app/Contents/Info.plist", text: String(decoding: data, as: UTF8.self))
        let model = try rule("clmfm.chromium.ai-models")
        let found = try #require(Providers.chromiumModels(model, home: fx.home.path, isolated: true).first)
        #expect(found.verdict?.label == "Opera on-device AI model")
        #expect(Scanner.mustKeep(found, running: ["Opera"]))
        #expect(Scanner.mustKeep(found, running: ["OperaBinary"]))
        #expect(!Scanner.mustKeep(found, running: ["Safari"]))
    }
}
