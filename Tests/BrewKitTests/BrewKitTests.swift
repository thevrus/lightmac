import CleanKit
import Foundation
import Testing

@testable import BrewKit

// Fixtures are read from the source tree (Package.swift declares no test resources).
let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures")
let repoRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../..").standardized

func fixture(_ name: String) throws -> Data { try Data(contentsOf: fixtures.appendingPathComponent(name)) }

func tempDir() throws -> URL {
    let d = FileManager.default.temporaryDirectory.appendingPathComponent("brewkit-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d
}

// MARK: - Groups

@Suite struct GroupsTests {
    let file: GroupsFile

    init() throws { file = try GroupsFile.load(repoRoot.appendingPathComponent("Catalog/groups.json")) }

    @Test func fileIsValid() {
        #expect(file.problems == [])
    }

    @Test func everyTokenIsALiveCaskInTheRecordedCatalog() throws {
        let casks = Dictionary(uniqueKeysWithValues: try CaskCatalog.parseCasks(fixture("cask.json")).map { ($0.token, $0) })
        for g in file.groups {
            for a in g.apps {
                let c = try #require(casks[a.token], "\(a.token) (\(g.id)) is not in cask.json")
                #expect(!c.deprecated && !c.disabled, "\(a.token) is deprecated or disabled")
            }
        }
    }

    @Test func theCatalogKeepsTheVersionHomebrewInstalls() throws {
        let casks = try CaskCatalog.parseCasks(fixture("cask.json"))
        let apps = CaskCatalog.build(casks: casks, installs: [:], pricing: [:], installed: [])
        #expect(apps.first { $0.token == "firefox" }?.version == "162.0")
    }

    @Test func mapsToContractGroupsInFileOrder() {
        let browsers = file.appGroups[0]
        #expect(browsers.id == "browsers")
        #expect(browsers.pick == "firefox")
        #expect(browsers.tokens.first == "firefox")
        #expect(file.pricing["sublime-text"] == .paid)
        #expect(file.pricing["firefox"] == .openSource)
    }

    @Test func problemsAreReported() {
        var bad = file
        bad.groups[0].pick = "netscape"
        bad.groups[1].apps = Array(bad.groups[1].apps.prefix(2))
        bad.groups[2].apps.append(.init(token: "firefox", pricing: .unknown))
        let p = bad.problems
        #expect(p.contains("group browsers picks netscape, which is not in the group"))
        #expect(p.contains("group terminals has 2 apps (want 4-8)"))
        #expect(p.contains("firefox is in more than one group"))
        #expect(p.contains("firefox has no pricing"))
    }

    @Test func tokenValidation() {
        for ok in ["firefox", "1password", "visual-studio-code", "claude-code@latest"] { #expect(CaskToken.isValid(ok)) }
        #expect(!CaskToken.isValid("user/tap/app"), "third-party taps are off by default")
        #expect(CaskToken.isValid("user/tap/app", allowTaps: true))
        #expect(!CaskToken.isValid("user/tap/-v", allowTaps: true))
        for bad in ["", "-v", "--force", "Firefox", "a b", "a;rm", "user/app", "/abs", "../x", "a/b/c/d", "x\n"] {
            #expect(!CaskToken.isValid(bad), "\(bad) should be refused")
        }
    }
}

// MARK: - Catalog

@Suite struct CatalogTests {
    @Test func buildsFromRecordedJSONAndDropsDeprecatedAndDisabled() throws {
        let casks = try CaskCatalog.parseCasks(fixture("cask.json"))
        let installs = try CaskCatalog.parseInstalls(fixture("cask-install-30d.json"))
        #expect(casks.contains { $0.token == "arc" && $0.deprecated })
        #expect(casks.contains { $0.token == "alacritty" && $0.disabled })

        let apps = CaskCatalog.build(casks: casks, installs: installs, pricing: ["firefox": .openSource], installed: ["firefox"])
        #expect(!apps.contains { $0.token == "arc" || $0.token == "alacritty" })
        #expect(apps.count == casks.count - 2)

        let firefox = try #require(apps.first { $0.token == "firefox" })
        #expect(firefox.name == "Mozilla Firefox")
        #expect(firefox.summary == "Web browser")
        #expect(firefox.homepage.hasPrefix("https://"))
        #expect(firefox.pricing == .openSource)
        #expect(firefox.installed)
        #expect(firefox.installs30d > 1000)
        #expect(apps.first { $0.token == "zoom" }?.pricing == .unknown)
        #expect(zip(apps, apps.dropFirst()).allSatisfy { $0.installs30d >= $1.installs30d })
    }

    @Test func parsesCountsWithCommas() throws {
        let json = #"{"items":[{"cask":"a","count":"89,162"},{"cask":"b","count":"7"}]}"#
        #expect(try CaskCatalog.parseInstalls(Data(json.utf8)) == ["a": 89162, "b": 7])
    }
}

// MARK: - ETag cache

final class FakeFetcher: HTTPFetcher, @unchecked Sendable {
    let lock = NSLock()
    var replies: [Result<FetchResult, any Error>]
    var byURL: [URL: FetchResult] = [:]
    var seenETags: [String?] = []
    init(_ replies: [Result<FetchResult, any Error>]) { self.replies = replies }
    /// Answers by URL, for requests that run concurrently.
    init(byURL: [URL: FetchResult]) {
        replies = []
        self.byURL = byURL
    }
    func fetch(_ url: URL, etag: String?) async throws -> FetchResult {
        try lock.withLock {
            seenETags.append(etag)
            if let r = byURL[url] { return r }
            return try replies.removeFirst().get()
        }
    }
}

final class Clock: @unchecked Sendable {
    var date = Date(timeIntervalSince1970: 1_800_000_000)
}

@Suite struct APICacheTests {
    let url = URL(string: "https://formulae.brew.sh/api/cask.json")!

    @Test func savesRevalidatesWithETagAndFallsBackOffline() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        struct Offline: Error {}
        let fetcher = FakeFetcher([.success(.fresh(Data("[1]".utf8), etag: "\"e1\"")), .success(.notModified), .failure(Offline())])
        let clock = Clock()
        let cache = APICache(dir: dir, fetcher: fetcher, maxAge: 600, now: { clock.date })

        #expect(try await cache.get(url, key: "cask", decode: { $0 }) == Data("[1]".utf8))
        clock.date += 60
        #expect(try await cache.get(url, key: "cask", decode: { $0 }) == Data("[1]".utf8), "fresh copy is used without asking")
        clock.date += 3600
        #expect(try await cache.get(url, key: "cask", decode: { $0 }) == Data("[1]".utf8), "304 keeps the saved body")
        clock.date += 3600
        #expect(try await cache.get(url, key: "cask", decode: { $0 }) == Data("[1]".utf8), "offline falls back to the saved body")
        #expect(fetcher.seenETags == [nil, "\"e1\"", "\"e1\""])
    }

    @Test func neverSavesABodyThatDoesNotDecode() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let portal = Data("<html>Sign in to Hotel Wi-Fi</html>".utf8)
        let decode: (Data) throws -> [Int] = { try JSONDecoder().decode([Int].self, from: $0) }
        let fetcher = FakeFetcher([.success(.fresh(Data("[1]".utf8), etag: "a")), .success(.fresh(portal, etag: "b"))])
        let clock = Clock()
        let cache = APICache(dir: dir, fetcher: fetcher, maxAge: 600, now: { clock.date })
        #expect(try await cache.get(url, key: "k", decode: decode) == [1])
        clock.date += 3600
        #expect(try await cache.get(url, key: "k", decode: decode) == [1], "portal page is refused, saved copy used")
        #expect(try Data(contentsOf: dir.appendingPathComponent("k.json")) == Data("[1]".utf8))
        #expect(try String(contentsOf: dir.appendingPathComponent("k.etag"), encoding: .utf8) == "a")

        let empty = try tempDir()
        defer { try? FileManager.default.removeItem(at: empty) }
        let cold = APICache(dir: empty, fetcher: FakeFetcher([.success(.fresh(portal, etag: "b"))]))
        await #expect(throws: (any Error).self) { try await cold.get(url, key: "k", decode: decode) }
        #expect(!FileManager.default.fileExists(atPath: empty.appendingPathComponent("k.json").path))
    }

    @Test func failsWithoutACopy() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fetcher = FakeFetcher([.failure(BrewError.badResponse(url: "x", status: 500))])
        await #expect(throws: BrewError.badResponse(url: "x", status: 500)) {
            try await APICache(dir: dir, fetcher: fetcher).get(url, key: "cask", decode: { $0 })
        }
    }

    @Test func installerCatalogUsesCacheAndCaskroom() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let prefix = dir.appendingPathComponent("brew")
        let casks = prefix.appendingPathComponent("Caskroom/iina/.metadata/1.0/20260101000000.000/Casks")
        try FileManager.default.createDirectory(at: casks, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: casks.appendingPathComponent("iina.json"))
        let fetcher = FakeFetcher(byURL: [
            CaskCatalog.casksURL: .fresh(try fixture("cask.json"), etag: "a"),
            CaskCatalog.installsURL: .fresh(try fixture("cask-install-30d.json"), etag: "b"),
        ])
        let installer = HomebrewInstaller(
            homebrew: Homebrew(brew: prefix.appendingPathComponent("bin/brew")),
            cache: APICache(dir: dir.appendingPathComponent("api"), fetcher: fetcher),
            groupsFile: try GroupsFile.load(repoRoot.appendingPathComponent("Catalog/groups.json")))
        let apps = try await installer.catalog()
        #expect(apps.first { $0.token == "iina" }?.installed == true)
        #expect(apps.first { $0.token == "vlc" }?.installed == false)
        #expect(apps.first { $0.token == "tableplus" }?.pricing == .paid)
    }
}

// MARK: - Environment, askpass, bootstrap

@Suite struct EnvironmentTests {
    @Test func environmentKeepsUserBrewSettingsAndForcesOurs() {
        let brew = Homebrew(brew: URL(fileURLWithPath: "/opt/homebrew/bin/brew"))
        let env = brew.environment(
            base: [
                "HOME": "/Users/x", "PATH": "/evil", "DYLD_INSERT_LIBRARIES": "x", "HOMEBREW_CASK_OPTS": "--appdir=~/Applications",
                "HOMEBREW_NO_ASK": "0", "https_proxy": "http://p", "SUDO_ASKPASS": "/tmp/other",
            ], askpass: nil)
        #expect(env["HOME"] == "/Users/x")
        #expect(env["PATH"] == "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin")
        #expect(env["DYLD_INSERT_LIBRARIES"] == nil)
        #expect(env["HOMEBREW_CASK_OPTS"] == "--appdir=~/Applications")
        #expect(env["https_proxy"] == "http://p")
        #expect(env["SUDO_ASKPASS"] == nil)
        for (k, v) in Homebrew.fixedEnvironment { #expect(env[k] == v) }
    }

    @Test func askpassHelperIsPrivateAndExecutable() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try Askpass.install(in: dir)
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        #expect((attrs[.posixPermissions] as? Int) == 0o700)
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.hasPrefix("#!/usr/bin/osascript -l JavaScript\n"))
        #expect(text.contains("hiddenAnswer: true"))
        #expect(text.contains("to install or update it"), "the same dialog serves installs and updates")
    }

    @Test func askpassFolderIsLockedDownAndMustBeARealFolder() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let open = dir.appendingPathComponent("open")
        try FileManager.default.createDirectory(at: open, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o777])
        _ = try Askpass.install(in: open)
        #expect((try FileManager.default.attributesOfItem(atPath: open.path)[.posixPermissions] as? Int) == 0o700)

        let link = dir.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: open)
        #expect(throws: AskpassError.unsafeFolder(link.path)) { try Askpass.install(in: link) }
    }

    @Test func bootstrapPlanIsOfficialAndNonInteractive() {
        let arm = BootstrapPlan.current(arm64: true)
        #expect(arm.prefix == "/opt/homebrew")
        #expect(arm.environment == ["NONINTERACTIVE": "1"])
        #expect(arm.scriptURL.absoluteString == "https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh")
        #expect(BootstrapPlan.current(arm64: false).prefix == "/usr/local")
    }

    @Test func locateFindsOnlyExecutables() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let plain = dir.appendingPathComponent("plain")
        try Data().write(to: plain)
        #expect(Homebrew.locate(candidates: [plain.path]) == nil)
        #expect(Homebrew.locate(candidates: ["/bin/ls"])?.brew.path == "/bin/ls")
    }
}

// MARK: - Output parsing

@Suite struct OutputTests {
    @Test func untrustedTap() {
        let line = "Error: Refusing to load cask acme/tools/widget from untrusted tap acme/tools."
        #expect(BrewOutput.untrustedTap(in: line) == "acme/tools")
        #expect(BrewOutput.untrustedTap(in: "==> Installing Cask firefox") == nil)
    }

    @Test func stripsColour() {
        #expect(BrewOutput.clean("\u{1B}[34m==>\u{1B}[0m \u{1B}[1mInstalling\u{1B}[0m  ") == "==> Installing")
    }

    @Test func passwordFailures() {
        #expect(BrewOutput.passwordFailed("sudo: a password is required"))
        #expect(BrewOutput.passwordFailed("sudo: no askpass program specified, try setting SUDO_ASKPASS"))
        #expect(!BrewOutput.passwordFailed("==> Running installer for zoom with sudo; the password may be necessary."))
    }
}

/// The app page's facts come from Homebrew's own cask JSON, recorded from the API for five casks.
@Test func casksSayHowTheyUpdateWhereTheyDownloadAndWhatTheyInstall() throws {
    let casks = Dictionary(uniqueKeysWithValues: try CaskCatalog.parseCasks(fixture("cask-facts.json")).map { ($0.token, $0.facts) })
    let obsidian = try #require(casks["obsidian"])
    #expect(obsidian.updatesItself && obsidian.downloadHost == "github.com" && obsidian.onlyOn == nil && !obsidian.needsRosetta)
    #expect(obsidian.installs == ["Obsidian.app", "obsidian"] && obsidian.caveats == nil)

    let amd = try #require(casks["amd-power-gadget"])
    #expect(amd.onlyOn == .intel && !amd.updatesItself && amd.installs == ["AMD Power Gadget.app"])

    let hp = try #require(casks["apple-hewlett-packard-printer-drivers"])
    #expect(hp.downloadHost == "updates.cdn-apple.com" && hp.installs == ["HewlettPackardPrinterDrivers.pkg"])
    #expect(hp.caveats?.lowercased().contains("reboot") == true)

    let tex = try #require(casks["basictex"])
    #expect(tex.downloadHost == "mirror.ctan.org" && tex.caveats?.contains("restart your terminal") == true)

    #expect(casks["4k-slideshow-maker"]?.needsRosetta == true)
    // The page reads them from the catalog.
    let apps = CaskCatalog.build(casks: try CaskCatalog.parseCasks(fixture("cask-facts.json")), installs: [:], pricing: [:], installed: [])
    #expect(apps.first { $0.token == "obsidian" }?.facts == obsidian)
}
