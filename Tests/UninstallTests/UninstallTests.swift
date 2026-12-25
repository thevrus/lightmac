import CleanKit
import Darwin
import Foundation
import Testing

@testable import Uninstall

/// A fake Mac under a temp folder: `/Applications`, `/Library`, a home and a Caskroom.
/// Nothing here reads or touches the real home folder or system.
final class Fixture {
    let root: String
    var home: String { root + "/home" }
    var signatures: [String: Signing] = [:]
    /// A real process list is never empty (it holds at least this process); empty means the call failed.
    var running: [String] = ["/sbin/launchd"]
    var registered: [String: [String]] = [:]
    var measure: (@Sendable (String) -> Measure)?
    /// The signing identifier each file's signature claims, by path. Nothing else is signed.
    var codeIDs: [String: String] = [:]
    /// Paths on read-only volumes (an installer disk image). Everything else is writable.
    var readOnly: Set<String> = []

    init() throws {
        root = (NSTemporaryDirectory() as NSString).appendingPathComponent("clm-uninstall-\(UUID().uuidString)")
        try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(atPath: root) }

    var env: UninstallEnvironment {
        var e = UninstallEnvironment.fixture(root: root)
        let sigs = signatures, run = running, reg = registered
        e.signing = { sigs[$0] ?? Signing() }
        e.runningPaths = { run }
        e.registered = { reg[$0] ?? [] }
        e.caskCache = root + "/cask.json"
        e.pkgutil = CapturedPkgutil(text: pkgutil)
        let spot = spotlight
        e.bundleSearch = { id in spot.map { $0[id] ?? [] } }
        if let measure { e.measure = measure }
        let ids = codeIDs
        e.codeIdentifier = { ids[$0] }
        let ro = readOnly
        e.readOnlyVolume = { path in ro.contains { path == $0 || path.hasPrefix($0 + "/") } }
        return e
    }

    /// What Spotlight lists per bundle ID. Nil: Spotlight cannot be asked.
    var spotlight: [String: [String]]? = [:]

    /// Captured `pkgutil` output, keyed by its arguments. No package is installed until a test adds one.
    var pkgutil: [String: String] = ["--pkgs": ""]

    /// A package receipt as `pkgutil` prints it: its id in `--pkgs`, its `--pkg-info` and its `--files`.
    func receipt(_ id: String, location: String = "", files: [String]) {
        pkgutil["--pkgs", default: ""] += id + "\n"
        pkgutil["--pkg-info " + id] = "package-id: \(id)\nversion: 1.0\nvolume: /\nlocation: \(location)\ninstall-time: 1700000000\n"
        pkgutil["--files " + id] = files.joined(separator: "\n") + "\n"
    }

    var uninstaller: LeftoverUninstaller { LeftoverUninstaller(env: env) }

    /// `~/x` is under the fixture home, `/x` under the fixture root.
    func path(_ p: String) -> String { p.hasPrefix("~/") ? home + p.dropFirst(1) : root + p }

    @discardableResult
    func file(_ p: String, bytes: Int = 10) throws -> String {
        let full = path(p)
        try FileManager.default.createDirectory(atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: full, contents: Data(repeating: 7, count: bytes))
        return full
    }

    /// A file whose length is `bytes` and whose allocated size is not: a hole, like `Docker.raw`.
    @discardableResult
    func sparse(_ p: String, bytes: Int64) throws -> String {
        let full = path(p)
        try FileManager.default.createDirectory(atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        let fd = open(full, O_CREAT | O_WRONLY | O_TRUNC | O_CLOEXEC, 0o644)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(fd) }
        guard ftruncate(fd, bytes) == 0 else { throw CocoaError(.fileWriteUnknown) }
        return full
    }

    @discardableResult
    func dir(_ p: String) throws -> String {
        try FileManager.default.createDirectory(atPath: path(p), withIntermediateDirectories: true)
        return path(p)
    }

    func plist(_ p: String, _ dict: [String: Any]) throws {
        try file(p)
        try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0).write(to: URL(fileURLWithPath: path(p)))
    }

    @discardableResult
    func app(_ p: String, id: String, name: String? = nil, version: String = "1.0", team: String? = nil, groups: [String] = []) throws
        -> String
    {
        var info: [String: Any] = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version]
        if let name { info["CFBundleName"] = name }
        try plist(p + "/Contents/Info.plist", info)
        try file(p + "/Contents/MacOS/bin", bytes: 4096)
        signatures[path(p)] = Signing(teamID: team, groups: groups)
        return path(p)
    }

    func json(_ p: String, _ v: Any) throws {
        try file(p)
        try JSONSerialization.data(withJSONObject: v).write(to: URL(fileURLWithPath: path(p)))
    }

    func plan(_ appPath: String) async -> UninstallPlan {
        let u = uninstaller
        let app = await u.installedApps().first { $0.path == appPath }!
        return await u.plan(for: app)
    }
}

extension UninstallPlan {
    func item(_ path: String) -> Leftover? { leftovers.first { $0.path == path } }
}

// MARK: - Installed apps

@Test func findsAppsInEveryApplicationsFolderAndSkipsLinks() async throws {
    let f = try Fixture()
    try f.app("/Applications/Foo.app", id: "com.acme.foo", version: "2.1")
    try f.app("/Applications/Utilities/Tool.app", id: "com.acme.tool")
    try f.app("~/Applications/Mine.app", id: "org.me.mine")
    try f.dir("/System/Applications")
    try f.app("/System/Applications/Notes.app", id: "com.apple.Notes")
    try FileManager.default.createSymbolicLink(
        atPath: f.path("/Applications/Linked.app"), withDestinationPath: f.path("/Applications/Foo.app"))

    let apps = await f.uninstaller.installedApps()
    #expect(Set(apps.map(\.bundleID)) == ["com.acme.foo", "com.acme.tool", "org.me.mine"])
    let foo = try #require(apps.first { $0.bundleID == "com.acme.foo" })
    #expect(foo.version == "2.1")
    #expect(foo.name == "Foo")
    #expect(foo.bytes >= 4096)
}

@Test func mapsCasksFromCaskroomWithoutBrew() async throws {
    let f = try Fixture()
    let linked = try f.app("/Applications/Linked.app", id: "com.acme.linked")
    try f.app("/Applications/Named.app", id: "com.acme.named")
    try f.app("/Applications/Plain.app", id: "com.acme.plain")
    try f.dir("/opt/homebrew/Caskroom/linked/1.0")
    try FileManager.default.createSymbolicLink(atPath: f.path("/opt/homebrew/Caskroom/linked/1.0/Linked.app"), withDestinationPath: linked)
    try f.json("/opt/homebrew/Caskroom/named/.metadata/INSTALL_RECEIPT.json", ["uninstall_artifacts": [["app": ["Named.app"]]]])

    let apps = await f.uninstaller.installedApps()
    #expect(apps.first { $0.bundleID == "com.acme.linked" }?.cask == "linked")
    #expect(apps.first { $0.bundleID == "com.acme.named" }?.cask == "named")
    #expect(apps.first { $0.bundleID == "com.acme.plain" }?.cask == nil)
}

// MARK: - Leftovers

@Test func certainLikelyAndPossibleMatches() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo Studio.app", id: "com.acme.foo", team: "ABCDE12345", groups: ["ABCDE12345.com.acme.declared"])
    let cache = try f.dir("~/Library/Caches/com.acme.foo")
    let prefs = try f.file("~/Library/Preferences/com.acme.foo.plist")
    let declared = try f.dir("~/Library/Group Containers/ABCDE12345.com.acme.declared")
    let helper = try f.file("~/Library/Preferences/com.acme.foo.helper.plist")
    let team = try f.dir("~/Library/Group Containers/ABCDE12345.com.acme.extra")
    let named = try f.dir("~/Library/Application Support/Foo Studio")
    let versioned = try f.dir("~/Library/Application Support/FooStudio2026.2")
    let prefixed = try f.dir("~/Library/Application Support/Foo-Studio-Plugins")
    let maker = try f.file("~/Library/Preferences/com.acme.shared.plist")
    let system = try f.file("/Library/Caches/com.acme.foo")
    try f.dir("~/Library/Caches/com.other.thing")
    try f.dir("~/Library/Containers/com.apple.Safari")
    let word = try f.dir("~/Library/Application Support/Studio")

    let plan = await f.plan(app)
    #expect(plan.item(cache)?.confidence == .certain)
    #expect(plan.item(prefs)?.confidence == .certain)
    #expect(plan.item(system)?.confidence == .certain)
    #expect(plan.item(declared)?.confidence == .certain)
    // A longer identifier may be another app's (Chrome for Testing beside Chrome): shown, never selected.
    #expect(plan.item(helper)?.confidence == .possible)
    // The team's other files are a guess: a maker signs many apps with one team ID.
    #expect(plan.item(team)?.confidence == .possible)
    #expect(plan.item(named)?.confidence == .likely)
    #expect(plan.item(versioned)?.confidence == .likely)
    #expect(plan.item(prefixed)?.confidence == .possible)
    #expect(plan.item(maker)?.confidence == .possible)
    // Only a certain match starts ticked; a likely one (`named`) is listed for the user to tick.
    for p in [cache, prefs, declared] { #expect(plan.item(p)?.preselected == true, "\(p)") }
    #expect(plan.item(named)?.preselected == false)
    #expect(plan.item(team)?.preselected == false)
    #expect(plan.item(helper)?.preselected == false)
    #expect(plan.item(word)?.confidence == .possible)
    for p in [prefixed, maker, word] { #expect(plan.item(p)?.preselected == false, "\(p)") }
    #expect(plan.leftovers.count == 11, "\(plan.leftovers.map(\.path))")
    #expect(plan.leftovers.first?.confidence == .certain)
    #expect(plan.item(cache)?.reason == "named after the app's bundle ID")
}

@Test func caseAndSuffixesDoNotHideAMatch() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.Acme.Foo")
    let state = try f.dir("~/Library/Saved Application State/com.acme.foo.savedState")
    let cookies = try f.file("~/Library/Cookies/com.acme.foo.binarycookies")
    let webkit = try f.dir("~/Library/Caches/com.apple.WebKit.Networking+com.acme.foo")
    let hidden = try f.dir("~/Library/Application Support/.com.acme.foo.backups")
    let plan = await f.plan(app)
    for p in [state, cookies, webkit] { #expect(plan.item(p)?.confidence == .certain, "\(p)") }
    #expect(plan.item(hidden)?.confidence == .possible)
    #expect(plan.item(hidden)?.preselected == false)
}

@Test func aLeftoverAnotherAppClaimsIsNotPreselected() async throws {
    let f = try Fixture()
    let foo = try f.app("/Applications/Foo.app", id: "com.acme.foo", team: "ABCDE12345")
    try f.app("/Applications/Bar.app", id: "com.acme.bar", team: "ABCDE12345")
    try f.app("/Applications/Foo Pro.app", id: "com.acme.foo.pro")
    let shared = try f.dir("~/Library/Group Containers/ABCDE12345.com.acme.suite")
    let pro = try f.dir("~/Library/Caches/com.acme.foo.pro.cache")
    let own = try f.dir("~/Library/Caches/com.acme.foo")

    let plan = await f.plan(foo)
    let s = try #require(plan.item(shared))
    #expect(s.preselected == false)
    #expect(s.reason.contains("also matches Bar"))
    // The longer identifier is Foo Pro's own, not Foo's.
    #expect(plan.item(pro) == nil)
    #expect(plan.item(own)?.preselected == true)

    // Seen from Bar, the shared container is just as unselected.
    let bar = await f.plan(f.path("/Applications/Bar.app"))
    #expect(bar.item(shared)?.preselected == false)
}

@Test func anAppKnownOnlyToLaunchServicesStillClaimsItsIdentifier() async throws {
    let f = try Fixture()
    let chrome = try f.app("/Applications/Chrome.app", id: "com.vendor.chrome")
    let canary = try f.app("/Volumes/Other/Chrome Canary.app", id: "com.vendor.chrome.canary")
    f.registered["com.vendor.chrome.canary"] = [canary]
    let prefs = try f.file("~/Library/Preferences/com.vendor.chrome.canary.plist")
    let plan = await f.plan(chrome)
    #expect(plan.item(prefs)?.preselected == false)
    #expect(plan.item(prefs)?.reason.contains("com.vendor.chrome.canary") == true)
}

@Test func zapStanzaPathsAreCertainAndGuarded() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.app("/Applications/Other.app", id: "org.other.app")
    try f.json(
        "/opt/homebrew/Caskroom/foo/.metadata/INSTALL_RECEIPT.json",
        [
            "uninstall_artifacts": [
                ["app": ["Foo.app"]],
                [
                    "zap": [
                        [
                            "trash": [
                                "~/.foo", "~/Library/Application Support/FooData", "~/Library/Logs/FooLogs-*", "~/Library/Caches",
                                "~/Documents", "~/Library/Caches/../Preferences", "~/Library/Caches/org.other.app",
                                "~/Library/Application Support/Acme/com.acme.foo",
                            ],
                            "delete": "/Library/Foo/Daemon",
                            "rmdir": ["~/Library/Application Support/Acme", "~/Library/Application Support/AcmeShared"],
                        ]
                    ]
                ],
            ]
        ])
    let dot = try f.dir("~/.foo")
    let data = try f.dir("~/Library/Application Support/FooData")
    let log1 = try f.file("~/Library/Logs/FooLogs-1")
    let log2 = try f.file("~/Library/Logs/FooLogs-2")
    let daemon = try f.file("/Library/Foo/Daemon")
    let others = try f.dir("~/Library/Caches/org.other.app")
    let acme = try f.dir("~/Library/Application Support/Acme")
    let acmeInner = try f.file("~/Library/Application Support/Acme/com.acme.foo")
    let acmeShared = try f.dir("~/Library/Application Support/AcmeShared")
    try f.file("~/Library/Application Support/AcmeShared/someone-elses")
    try f.file("~/Documents/thesis.pdf")

    let plan = await f.plan(app)
    for p in [dot, data, log1, log2, daemon] {
        #expect(plan.item(p)?.confidence == .certain, "\(p)")
        #expect(plan.item(p)?.reason.hasPrefix("listed in the cask's zap stanza") == true)
    }
    for p in [data, log1, log2] { #expect(plan.item(p)?.preselected == true, "\(p)") }
    // Outside the Library folders we search, a zap path is shown but left for the user to tick.
    for p in [dot, daemon] { #expect(plan.item(p)?.preselected == false, "\(p)") }
    // Never a whole shared folder, never outside the allowed places, never `..`.
    #expect(plan.item(f.path("~/Library/Caches")) == nil)
    #expect(plan.item(f.path("~/Documents")) == nil)
    #expect(!plan.leftovers.contains { $0.path.contains("..") })
    // Another installed app's folder stays unselected even when the zap names it.
    #expect(plan.item(others)?.preselected == false)
    // `rmdir` takes a folder only when everything in it is this app's, listed once.
    #expect(plan.item(acme)?.confidence == .certain)
    #expect(plan.item(acmeInner) == nil)
    #expect(plan.item(acmeShared) == nil)
    #expect(plan.app.cask == "foo")
    // No advice to run `brew uninstall --zap`: it deletes for good, past the Trash and what is held back here.
    #expect(!plan.notes.contains { $0.contains("brew uninstall") || $0.contains("--zap") })
    #expect(plan.notes.contains { $0.contains("Installed by Homebrew cask foo") && $0.contains("`brew list --cask`") })
}

@Test func zapFallsBackToBrewKitsCachedCaskJSON() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.json("/opt/homebrew/Caskroom/foo/.metadata/INSTALL_RECEIPT.json", ["uninstall_artifacts": [["app": ["Foo.app"]]]])
    try f.json(
        "/cask.json",
        [
            ["token": "bar", "artifacts": [["zap": [["trash": "~/.bar"]]]]],
            ["token": "foo", "artifacts": [["app": ["Foo.app"]], ["zap": [["trash": ["~/.foorc"]]]]]],
        ])
    let rc = try f.file("~/.foorc")
    try f.file("~/.bar")
    let plan = await f.plan(app)
    #expect(plan.item(rc)?.confidence == .certain)
    #expect(plan.item(f.path("~/.bar")) == nil)
}

@Test func notesForRunningAppsBackgroundItemsAndCasks() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.app("/Applications/Bar.app", id: "org.bar.app")
    try f.plist("~/Library/LaunchAgents/com.acme.updater.plist", ["Label": "com.acme.updater", "Program": app + "/Contents/MacOS/bin"])
    try f.plist(
        "/Library/LaunchDaemons/helper.plist",
        ["Label": "helper", "BundleProgram": "Contents/MacOS/x", "AssociatedBundleIdentifiers": ["com.acme.foo"]])
    try f.plist(
        "~/Library/LaunchAgents/com.acme.foo.bar-job.plist",
        ["Label": "com.acme.foo.bar-job", "ProgramArguments": [f.path("/Applications/Bar.app/Contents/MacOS/bin")]])
    f.running = [app + "/Contents/MacOS/bin", "/usr/bin/other"]

    let plan = await f.plan(app)
    #expect(plan.item(f.path("~/Library/LaunchAgents/com.acme.updater.plist"))?.confidence == .certain)
    let helper = try #require(plan.item(f.path("/Library/LaunchDaemons/helper.plist")))
    #expect(helper.confidence == .certain)
    // Outside the home folder: the executor would refuse it, so it is listed, not selected.
    #expect(!helper.preselected)
    #expect(helper.reason.contains("needs an admin password (not supported yet)"))
    // A job that runs another app's program is that app's, whatever its name says.
    #expect(plan.item(f.path("~/Library/LaunchAgents/com.acme.foo.bar-job.plist")) == nil)
    #expect(plan.notes.contains("Quit Foo first."))
    #expect(plan.notes.contains("Stop background item com.acme.updater first."))
    #expect(!plan.notes.contains("Stop background item helper first."))
    #expect(!plan.notes.contains { $0.contains("brew") })
}

@Test func aJobTheAppCarriesInItsBundleIsTheAppsWhateverMakerItsLabelNames() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/VPN.app", id: "org.example.vpn")
    // The app registers this job itself; its label names another maker and its program is outside the app.
    try f.plist("/Applications/VPN.app/Contents/Library/LaunchAgents/net.vpnservice.agent.plist", ["Label": "net.vpnservice.agent"])
    try f.plist("/Applications/VPN.app/Contents/Library/LaunchAgents/com.apple.fake.plist", ["Label": "com.apple.fake"])
    try f.plist("~/Library/LaunchAgents/net.vpnservice.agent.plist", ["Label": "net.vpnservice.agent", "Program": "/usr/local/bin/vpnd"])
    try f.plist("~/Library/LaunchAgents/net.vpnservice.other.plist", ["Label": "net.vpnservice.other", "Program": "/usr/local/bin/vpnd"])
    try f.plist("~/Library/LaunchAgents/com.apple.fake.plist", ["Label": "com.apple.fake", "Program": "/usr/libexec/fake"])

    let plan = await f.plan(app)
    let job = try #require(plan.item(f.path("~/Library/LaunchAgents/net.vpnservice.agent.plist")))
    #expect(job.confidence == .certain)
    // A job of the same maker the app does not carry is not claimed by label.
    #expect(plan.item(f.path("~/Library/LaunchAgents/net.vpnservice.other.plist")) == nil)
    // A third-party app never claims an Apple job by carrying its label.
    #expect(plan.item(f.path("~/Library/LaunchAgents/com.apple.fake.plist")) == nil)
}

// MARK: - Review fixes: data safety

@Test func zapNeverTakesCloudFoldersKeychainsOrLinksIntoThem() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.json(
        "/opt/homebrew/Caskroom/foo/.metadata/INSTALL_RECEIPT.json",
        [
            "uninstall_artifacts": [
                ["app": ["Foo.app"]],
                [
                    "zap": [
                        [
                            "trash": [
                                "~/Library/CloudStorage/Foo", "~/Library/CloudStorage/Foo/inner/deep",
                                "~/Library/Mobile Documents/iCloud~com~acme~foo", "~/Library/Keychains/foo.keychain-db", "~/FooSync",
                                "~/.foo", "~/.config/foo", "~/Library/Application Support/FooData",
                            ]
                        ]
                    ]
                ],
            ]
        ])
    let cloud = try f.dir("~/Library/CloudStorage/Foo")
    let deep = try f.file("~/Library/CloudStorage/Foo/inner/deep")
    let icloud = try f.dir("~/Library/Mobile Documents/iCloud~com~acme~foo")
    let keychain = try f.file("~/Library/Keychains/foo.keychain-db")
    try FileManager.default.createSymbolicLink(atPath: f.path("~/FooSync"), withDestinationPath: cloud)
    let dot = try f.dir("~/.foo")
    let config = try f.dir("~/.config/foo")
    let data = try f.dir("~/Library/Application Support/FooData")

    let plan = await f.plan(app)
    for p in [cloud, deep, icloud, keychain, f.path("~/FooSync")] { #expect(plan.item(p) == nil, "\(p)") }
    for p in [dot, config] {
        #expect(plan.item(p)?.confidence == .certain, "\(p)")
        #expect(plan.item(p)?.preselected == false, "\(p)")
        #expect(plan.item(p)?.reason.contains("not selected") == true, "\(p)")
    }
    #expect(plan.item(data)?.preselected == true)
}

@Test func aContainerHoldingDocumentsIsNeverPreselected() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let own = try f.dir("~/Library/Containers/com.acme.foo")
    try f.file("~/Library/Containers/com.acme.foo/Data/Documents/novel.txt")
    let goneDocs = try f.dir("~/Library/Containers/com.gone.writer")
    try f.file("~/Library/Containers/com.gone.writer/Data/Documents/draft.txt")
    let goneCloud = try f.dir("~/Library/Containers/com.gone.notes")
    try f.file("~/Library/Containers/com.gone.notes/Data/Library/Mobile Documents/x/note")
    let goneEmpty = try f.dir("~/Library/Containers/com.gone.empty")
    try f.dir("~/Library/Containers/com.gone.empty/Data/Documents")

    let plan = await f.plan(app)
    #expect(plan.item(own)?.confidence == .certain)
    #expect(plan.item(own)?.preselected == false)
    #expect(plan.item(own)?.reason.contains("documents") == true)

    let orphans = await f.uninstaller.orphans()
    func orphan(_ p: String) -> Leftover? { orphans.first { $0.path == p } }
    #expect(orphan(goneDocs)?.preselected == false)
    #expect(orphan(goneCloud)?.preselected == false)
    #expect(orphan(goneEmpty)?.preselected == true)
}

@Test func systemExtensionsCountAsInstalled() async throws {
    let f = try Fixture()
    let foo = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.plist(
        "/Library/SystemExtensions/1B2C/com.cam.link.camera-extension.systemextension/Contents/Info.plist",
        ["CFBundleIdentifier": "com.cam.link.camera-extension"])
    try f.plist(
        "/Library/SystemExtensions/3D4E/com.acme.foo.driver.systemextension/Contents/Info.plist",
        ["CFBundleIdentifier": "com.acme.foo.driver"])
    try f.dir("~/Library/Containers/com.cam.link.camera-extension")
    try f.dir("~/Library/Application Scripts/com.cam.link.camera-extension")
    // The extension's parent app is gone, but its group still serves the running extension.
    try f.dir("~/Library/Application Scripts/847R5ZLN8S.com.cam.link")
    try f.dir("~/Library/Group Containers/847R5ZLN8S.com.cam.link")
    let driver = try f.dir("~/Library/Containers/com.acme.foo.driver")

    #expect(await f.uninstaller.orphans().isEmpty)
    // An extension Foo does not ship is a rival for its own container.
    #expect(await f.plan(foo).item(driver) == nil)

    // Shipped inside Foo, the same extension is Foo's part.
    try f.plist(
        "/Applications/Foo.app/Contents/Library/SystemExtensions/com.acme.foo.driver.systemextension/Contents/Info.plist",
        ["CFBundleIdentifier": "com.acme.foo.driver"])
    #expect(await f.plan(foo).item(driver)?.confidence == .certain)
}

@Test func appleAndSystemNamesAreNeverOrphans() async throws {
    #expect(Candidate("243LU875E5.groups.com.apple.x").isApple)
    #expect(Candidate("group.com.apple.notes").isApple)
    #expect(Candidate("systemgroup.com.apple.x").isApple)
    #expect(Candidate("74J34U3R6X.com.apple.iWork").isApple)
    #expect(!Candidate("com.applesauce.app").isApple)

    let f = try Fixture()
    try f.dir("~/Library/Group Containers/243LU875E5.groups.com.apple.podcasts")
    try f.file("~/Library/Preferences/org.cups.PrintingPrefs.plist")
    try f.dir("~/Library/Caches/org.swift.swiftpm")
    let cli = try f.dir("~/Library/Saved Application State/com.vercel.cli.savedState")
    let playwright = try f.dir("~/Library/Containers/org.webkit.Playwright")
    let app = try f.dir("~/Library/Containers/com.gone.app")

    let orphans = await f.uninstaller.orphans()
    #expect(Set(orphans.map(\.path)) == [cli, playwright, app])
    for p in [cli, playwright] {
        #expect(orphans.first { $0.path == p }?.confidence == .possible, "\(p)")
        #expect(orphans.first { $0.path == p }?.preselected == false, "\(p)")
    }
    #expect(orphans.first { $0.path == app }?.preselected == true)
}

@Test func anAppLaunchServicesKnowsElsewhereIsARival() async throws {
    let f = try Fixture()
    let foo = try f.app("/Applications/Foo.app", id: "com.acme.foo", team: "ABCDE12345")
    let suite = try f.app("/Volumes/Ext/Suite.app", id: "com.acme.foo.suite")
    f.registered["com.acme.foo.suite"] = [suite]
    let group = try f.dir("~/Library/Group Containers/ABCDE12345.com.acme.foo.suite")
    let mine = try f.dir("~/Library/Group Containers/ABCDE12345.com.acme.foo.data")
    let plan = await f.plan(foo)
    #expect(plan.item(group)?.preselected == false)
    #expect(plan.item(group)?.reason.contains("com.acme.foo.suite") == true)
    // Offered at `likely`: listed for the user to tick, never pre-ticked (only `certain` is).
    #expect(plan.item(mine)?.confidence == .likely && plan.item(mine)?.preselected == false)
}

@Test func zapIsHeldWhileAnotherAppOfTheSameCaskIsInstalled() async throws {
    let f = try Fixture()
    let foo = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.app("/Applications/Foo Helper Tool.app", id: "org.other.tool")
    try f.json(
        "/opt/homebrew/Caskroom/suite/.metadata/INSTALL_RECEIPT.json",
        [
            "uninstall_artifacts": [
                ["app": ["Foo.app"]], ["app": ["Foo Helper Tool.app"]],
                ["zap": [["trash": ["~/Library/Application Support/SuiteData"]]]],
            ]
        ])
    let data = try f.dir("~/Library/Application Support/SuiteData")
    let own = try f.dir("~/Library/Caches/com.acme.foo")

    var plan = await f.plan(foo)
    #expect(plan.item(data)?.confidence == .certain)
    #expect(plan.item(data)?.preselected == false)
    #expect(plan.item(data)?.reason.contains("Foo Helper Tool") == true)
    #expect(plan.item(own)?.preselected == true)

    try FileManager.default.removeItem(atPath: f.path("/Applications/Foo Helper Tool.app"))
    plan = await f.plan(foo)
    #expect(plan.item(data)?.preselected == true)
}

@Test(.timeLimit(.minutes(1))) func manyPlansAtOnceDoNotDeadlockOnTheWalker() async throws {
    let f = try Fixture()
    for i in 0..<6 {
        try f.app("/Applications/App\(i).app", id: "com.acme.app\(i)")
        for d in 0..<150 { try f.file("/Applications/App\(i).app/Contents/Resources/d\(d)/e/f/file") }
    }
    let u = f.uninstaller
    let counts = await withTaskGroup(of: Int.self) { group in
        for _ in 0..<64 { group.addTask { await u.installedApps().count } }
        var out: [Int] = []
        for await n in group { out.append(n) }
        return out
    }
    #expect(counts == Array(repeating: 6, count: 64))
}

// MARK: - Review fixes, round 2

/// Makes a folder unreadable for the test, as a folder behind Full Disk Access is.
func locked(_ path: String, _ body: () async throws -> Void) async throws {
    chmod(path, 0)
    defer { chmod(path, 0o755) }
    try await body()
}

@Test(.enabled(if: getuid() != 0)) func whatCannotBeReadIsNeverPreselected() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.json(
        "/opt/homebrew/Caskroom/foo/.metadata/INSTALL_RECEIPT.json",
        ["uninstall_artifacts": [["app": ["Foo.app"]], ["zap": [["rmdir": ["~/Library/Application Support/Acme"]]]]]])
    let container = try f.dir("~/Library/Containers/com.acme.foo")
    let data = try f.dir("~/Library/Containers/com.acme.foo/Data")
    try f.file("~/Library/Containers/com.acme.foo/Data/Documents/novel.txt")
    let support = try f.dir("~/Library/Application Support/com.acme.foo")
    try f.file("~/Library/Application Support/com.acme.foo/profile/big", bytes: 50_000)
    let profile = f.path("~/Library/Application Support/com.acme.foo/profile")
    let rmdir = try f.dir("~/Library/Application Support/Acme")
    try f.file("~/Library/Application Support/Acme/someone-elses")
    let readable = try f.dir("~/Library/Caches/com.acme.foo")
    let gone = try f.dir("~/Library/Containers/com.gone.app")
    let goneData = try f.dir("~/Library/Containers/com.gone.app/Data")
    try f.file("~/Library/Containers/com.gone.app/Data/Documents/draft.txt")

    try await locked(data) {
        try await locked(profile) {
            try await locked(rmdir) {
                try await locked(goneData) {
                    let plan = await f.plan(app)
                    for p in [container, support] {
                        let item = try #require(plan.item(p))
                        #expect(item.confidence == .certain, "\(p)")
                        #expect(item.preselected == false, "\(p)")
                        #expect(item.reason.contains("could not be read (grant Full Disk Access to check)"), "\(item.reason)")
                        #expect(!item.sizeKnown)
                    }
                    #expect(plan.item(rmdir) == nil)
                    #expect(plan.item(readable)?.preselected == true)
                    #expect(plan.item(readable)?.sizeKnown == true)

                    let orphan = try #require(await f.uninstaller.orphans().first { $0.path == gone })
                    #expect(orphan.preselected == false)
                    #expect(orphan.reason.contains("could not be read (grant Full Disk Access to check)"))
                }
            }
        }
    }
}

@Test func anotherCopyOfTheAppHoldsEveryLeftover() async throws {
    let f = try Fixture()
    let main = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let mine = try f.app("~/Applications/Foo.app", id: "com.acme.foo")
    let cache = try f.dir("~/Library/Caches/com.acme.foo")
    let named = try f.dir("~/Library/Application Support/Foo")

    let plan = await f.plan(mine)
    #expect(plan.leftovers.count == 2)
    for p in [cache, named] {
        #expect(plan.item(p)?.preselected == false, "\(p)")
        #expect(plan.item(p)?.reason.contains("another copy is installed at \(main)") == true, "\(plan.item(p)?.reason ?? "")")
    }
    #expect(plan.notes.contains { $0.contains("Another copy") })

    // A copy only LaunchServices knows (elsewhere on this disk) counts the same.
    let g = try Fixture()
    let only = try g.app("/Applications/Foo.app", id: "com.acme.foo")
    let external = try g.app("/Volumes/Ext/Foo.app", id: "com.acme.foo")
    g.registered["com.acme.foo"] = [only, external]
    let gCache = try g.dir("~/Library/Caches/com.acme.foo")
    #expect(await g.plan(only).item(gCache)?.preselected == false)
    #expect(await g.plan(only).item(gCache)?.reason.contains(external) == true)

    // With the only copy, its leftovers are selected as before.
    g.registered["com.acme.foo"] = [only]
    #expect(await g.plan(only).item(gCache)?.preselected == true)

    // Build products below the home folder are not installs: they hold nothing back.
    var built: [String] = []
    for p in [
        "~/Library/Developer/Xcode/DerivedData/Foo-abc/Build/Products/Debug/Foo.app", "~/Developer/foo/.build/debug/Foo.app",
        "~/Developer/foo/build/Release/Foo.app",
    ] {
        built.append(try g.app(p, id: "com.acme.foo"))
    }
    g.registered["com.acme.foo"] = [only] + built
    let plan2 = await g.plan(only)
    #expect(plan2.item(gCache)?.preselected == true, "\(plan2.item(gCache)?.reason ?? "")")
    #expect(!plan2.notes.contains { $0.contains("Another copy") })

    // Everything else holds: a copy the user keeps in ~/build or ~/Tools, a copy on another
    // volume (devfs is always there and never the fixture's volume), a build outside the home.
    let outside = try g.app("/Volumes/Ext/proj/.build/debug/Foo.app", id: "com.acme.foo")
    for p in ["~/build/Foo.app", "~/builds/Foo.app", "~/Tools/Foo.app"].map(g.path) + ["/dev", outside] {
        if p.hasPrefix(g.home) { try g.app("~" + p.dropFirst(g.home.count), id: "com.acme.foo") }
        g.registered["com.acme.foo"] = [only, p]
        #expect(await g.plan(only).item(gCache)?.preselected == false, "\(p)")
    }

    // A running build is in use. The process list gives the resolved path, LaunchServices
    // may not: the temp folder is behind a symlink (/var -> /private/var).
    let real = Paths.resolved(built[2])
    #expect(real != built[2])
    g.registered["com.acme.foo"] = [only, built[2]]
    g.running = [real + "/Contents/MacOS/Foo"]
    let plan3 = await g.plan(only)
    #expect(plan3.item(gCache)?.preselected == false)
    #expect(plan3.item(gCache)?.reason.contains(built[2]) == true)
}

@Test func aSymlinkedHomeStillKnowsItsBuildProducts() async throws {
    let f = try Fixture()
    let link = f.root + "/home-link"
    try FileManager.default.createDirectory(atPath: f.home, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: f.home)
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let cache = try f.dir("~/Library/Caches/com.acme.foo")
    let built = try f.app("~/dev/foo/.build/debug/Foo.app", id: "com.acme.foo")
    let kept = try f.app("~/Tools/Foo.app", id: "com.acme.foo")
    var env = f.env
    env.home = link
    func plan(_ copies: [String]) async -> UninstallPlan {
        var e = env
        e.registered = { _ in [app] + copies }
        let u = LeftoverUninstaller(env: e)
        return await u.plan(for: await u.installedApps().first { $0.path == app }!)
    }
    let viaLink = link + built.dropFirst(f.home.count)
    let linkedCache = link + cache.dropFirst(f.home.count)
    // The build is ignored whether LaunchServices names it by the real path or through the link.
    #expect(await plan([built]).item(linkedCache)?.preselected == true)
    #expect(await plan([viaLink]).item(linkedCache)?.preselected == true)
    #expect(await plan([kept]).item(linkedCache)?.preselected == false)
}

@Test func aCopyThatCannotBeResolvedHolds() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let cache = try f.dir("~/Library/Caches/com.acme.foo")
    // A build-shaped link below home into a folder nobody may read: realpath fails.
    let locked = f.root + "/locked"
    _ = try f.app("/locked/Foo.app", id: "com.acme.foo")
    let link = f.path("~/proj/build/Release/Foo.app")
    try FileManager.default.createDirectory(atPath: (link as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: locked + "/Foo.app")
    chmod(locked, 0)
    defer { chmod(locked, 0o755) }
    #expect(Paths.real(link) == nil)
    f.registered["com.acme.foo"] = [app, link]
    #expect(await f.plan(app).item(cache)?.preselected == false)

    // An empty process list means the call failed: an idle-looking build then holds too.
    let g = try Fixture()
    let gApp = try g.app("/Applications/Foo.app", id: "com.acme.foo")
    let gCache = try g.dir("~/Library/Caches/com.acme.foo")
    let built = try g.app("~/dev/foo/.build/debug/Foo.app", id: "com.acme.foo")
    g.registered["com.acme.foo"] = [gApp, built]
    #expect(await g.plan(gApp).item(gCache)?.preselected == true)
    g.running = []
    #expect(await g.plan(gApp).item(gCache)?.preselected == false)
}

@Test func buildProductShapes() {
    func built(_ path: String, home: String = "/Users/me") -> Bool { LeftoverUninstaller.isBuildProduct(path, home: home) }
    #expect(built("/Users/me/Library/Developer/Xcode/DerivedData/Foo-x/Build/Products/Debug/Foo.app"))
    #expect(built("/Users/me/dev/foo/.build/debug/Foo.app"))
    #expect(built("/Users/me/dev/foo/build/Release/Foo.app"))
    #expect(built("/Users/me/dev/foo/Build/Products/Release/Foo.app"))
    #expect(!built("/Users/me/build/Foo.app"))
    #expect(!built("/Users/me/Tools/Foo.app"))
    // Another spelling is not a build folder: the copy counts.
    #expect(!built("/Users/me/dev/foo/BUILD/release/Foo.app"))
    #expect(!built("/Users/me/dev/foo/deriveddata/Foo.app"))
    // Only below this home folder: not another user's, not another volume's.
    #expect(!built("/Users/me2/dev/foo/.build/debug/Foo.app"))
    #expect(!built("/Volumes/Ext/proj/.build/debug/Foo.app"))
    #expect(!built("/users/ME/dev/foo/.build/debug/Foo.app"))
    // A home folder's own name is not a build folder.
    #expect(!built("/Users/build/Release/Foo.app", home: "/Users/build/Release"))
    #expect(!built("/Users/.build/Tools/Foo.app", home: "/Users/.build"))
}

@Test func leftoversOutsideTheHomeFolderAreListedNotSelected() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let mine = try f.dir("~/Library/Application Support/com.acme.foo")
    let system = try f.dir("/Library/Application Support/com.acme.foo")
    let plan = await f.plan(app)
    #expect(plan.item(mine)?.preselected == true)
    let item = try #require(plan.item(system))
    #expect(item.confidence == .certain)
    #expect(!item.preselected)
    #expect(item.reason.contains("needs an admin password (not supported yet), so not selected"), "\(item.reason)")

    // Orphans too.
    let job: [String: Any] = ["Label": "com.gone.app", "Program": "/nonexistent/com.gone.app/helper"]
    try f.plist("/Library/LaunchDaemons/com.gone.app.plist", job)
    try f.plist("~/Library/LaunchAgents/com.gone.app.plist", job)
    let gone = f.path("/Library/LaunchDaemons/com.gone.app.plist")
    let goneMine = f.path("~/Library/LaunchAgents/com.gone.app.plist")
    let orphans = await f.uninstaller.orphans()
    let o = try #require(orphans.first { $0.path == gone })
    #expect(!o.preselected)
    #expect(o.reason.contains("needs an admin password (not supported yet)"))
    #expect(orphans.first { $0.path == goneMine }?.preselected == true)
}

@Test func sizeKnownFollowsWhatCouldBeRead() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let cache = try f.dir("~/Library/Caches/com.acme.foo")
    let support = try f.dir("~/Library/Application Support/com.acme.foo")
    f.measure = { path in
        var m = Walker.measure(path)
        if path == support { m.errors = 1 }
        return m
    }
    let plan = await f.plan(app)
    #expect(plan.item(cache)?.sizeKnown == true)
    #expect(plan.item(support)?.sizeKnown == false)
    #expect(plan.item(support)?.preselected == false)
}

@Test func teamIDAloneIsOnlyAGuess() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Word.app", id: "com.acme.word", team: "UBF8T346G9")
    let office = try f.dir("~/Library/Group Containers/UBF8T346G9.Office")
    let other = try f.dir("~/Library/Group Containers/UBF8T346G9.com.acme.excel")
    let exact = try f.dir("~/Library/Group Containers/UBF8T346G9.com.acme.word")
    let extended = try f.dir("~/Library/Group Containers/UBF8T346G9.com.acme.word.shared")
    let plan = await f.plan(app)
    for p in [office, other] {
        #expect(plan.item(p)?.confidence == .possible, "\(p)")
        #expect(plan.item(p)?.preselected == false, "\(p)")
    }
    for p in [exact, extended] {
        #expect(plan.item(p)?.confidence == .likely, "\(p)")
        // Likely: listed, but only a certain match starts ticked.
        #expect(plan.item(p)?.preselected == false, "\(p)")
    }
}

@Test func documentsInAnyEnclosingContainerHoldTheItem() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo", team: "ABCDE12345")
    try f.json(
        "/opt/homebrew/Caskroom/foo/.metadata/INSTALL_RECEIPT.json",
        [
            "uninstall_artifacts": [
                ["app": ["Foo.app"]],
                [
                    "zap": [
                        [
                            "trash": [
                                "~/Library/Containers/org.other.box/Data/Library/Preferences/foo.plist",
                                "~/Library/Containers/org.empty.box/Data/Library/Preferences/foo.plist",
                            ]
                        ]
                    ]
                ],
            ]
        ])
    // A zap path inside a container the matcher did not claim.
    let inside = try f.file("~/Library/Containers/org.other.box/Data/Library/Preferences/foo.plist")
    try f.file("~/Library/Containers/org.other.box/Data/Documents/thesis.pdf")
    let insideEmpty = try f.file("~/Library/Containers/org.empty.box/Data/Library/Preferences/foo.plist")
    // Group containers keep documents without the `Data` folder.
    let groupDocs = try f.dir("~/Library/Group Containers/ABCDE12345.com.acme.foo")
    try f.file("~/Library/Group Containers/ABCDE12345.com.acme.foo/Documents/board.sketch")
    let groupCloud = try f.dir("~/Library/Group Containers/group.com.acme.foo")
    try f.file("~/Library/Group Containers/group.com.acme.foo/Library/Mobile Documents/x/note")
    let groupPlain = try f.dir("~/Library/Group Containers/ABCDE12345.com.acme.foo.cache")
    let goneGroup = try f.dir("~/Library/Application Scripts/com.gone.app")
    let goneGroupDocs = try f.dir("~/Library/Group Containers/group.com.gone.app")
    try f.file("~/Library/Group Containers/group.com.gone.app/Documents/x")

    let plan = await f.plan(app)
    for p in [inside, groupDocs, groupCloud] {
        #expect(plan.item(p)?.preselected == false, "\(p)")
        #expect(plan.item(p)?.reason.contains("holds documents") == true, "\(p)")
    }
    // Not held by documents: ticked when the match is certain; a likely one waits for the user's tick.
    for p in [insideEmpty, groupPlain] {
        #expect(plan.item(p)?.reason.contains("holds documents") == false, "\(p)")
        #expect(plan.item(p)?.preselected == (plan.item(p)?.confidence == .certain), "\(p)")
    }

    let orphans = await f.uninstaller.orphans()
    #expect(orphans.first { $0.path == goneGroup }?.preselected == true)
    #expect(orphans.first { $0.path == goneGroupDocs }?.reason.contains("holds documents") == true)
    #expect(orphans.first { $0.path == goneGroupDocs }?.preselected == false)
}

// MARK: - Orphans

@Test func orphansAreLeftoversOfAppsNoLongerInstalled() async throws {
    let f = try Fixture()
    try f.app("/Applications/Foo.app", id: "com.acme.foo", team: "ABCDE12345")
    let goneCache = try f.dir("~/Library/Caches/com.gone.app")
    let goneContainer = try f.dir("~/Library/Containers/com.gone.app")
    let goneGroup = try f.dir("~/Library/Group Containers/ZZZZZ99999.com.gone.shared")
    let deadJob = try f.file("~/Library/LaunchAgents/com.gone.agent.plist")
    try f.plist(
        "~/Library/LaunchAgents/com.gone.agent.plist",
        ["Label": "com.gone.agent", "Program": "/Applications/Gone.app/Contents/MacOS/agent"])
    let tool = try f.file("/usr/local/bin/tool")
    try f.plist("~/Library/LaunchAgents/com.tool.agent.plist", ["Label": "com.tool.agent", "Program": tool])
    try f.dir("~/Library/Caches/com.acme.foo")
    try f.dir("~/Library/Group Containers/ABCDE12345.com.acme.anything")
    // Named only for the maker of an installed app: listed, unticked, naming that app.
    let makers = try f.dir("~/Library/Caches/com.acme.updater")
    try f.dir("~/Library/Containers/com.apple.Notes")
    try f.dir("~/Library/Group Containers/74J34U3R6X.com.apple.iWork")
    try f.dir("~/Library/Application Support/Some Folder")
    let elsewhere = try f.app("/Volumes/Ext/Registered.app", id: "com.registered.app")
    f.registered["com.registered.app"] = [elsewhere]
    try f.dir("~/Library/Caches/com.registered.app.cache")

    let orphans = await f.uninstaller.orphans()
    let byPath = Dictionary(uniqueKeysWithValues: orphans.map { ($0.path, $0) })
    #expect(Set(byPath.keys) == [goneCache, goneContainer, goneGroup, deadJob, makers], "\(byPath.keys.sorted())")
    #expect(byPath[makers]?.preselected == false && byPath[makers]?.reason.contains("also matches Foo by its maker") == true)
    #expect(byPath[goneCache]?.confidence == .possible)
    #expect(byPath[goneCache]?.preselected == false)
    #expect(byPath[goneContainer]?.confidence == .likely)
    #expect(byPath[goneContainer]?.preselected == true)
    #expect(byPath[deadJob]?.confidence == .likely)
    #expect(byPath[deadJob]?.reason.contains("program is gone") == true)
}

@Test func aContainerHoldingAVirtualMachineDiskIsListedButNotPreselected() async throws {
    let f = try Fixture()
    let disk = try f.dir("~/Library/Containers/com.gone.disk")
    let raw = try f.sparse("~/Library/Containers/com.gone.disk/Data/disk.raw", bytes: 100 * 1024 * 1024 + 1)
    var st = stat()
    #expect(lstat(raw, &st) == 0)
    #expect(st.st_size > 100 * 1024 * 1024)
    #expect(Int64(st.st_blocks) * 512 < st.st_size)
    let docker = try f.dir("~/Library/Containers/com.docker.docker")
    try f.file("~/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw", bytes: 4096)
    let plain = try f.dir("~/Library/Containers/com.gone.plain")
    try f.file("~/Library/Containers/com.gone.plain/Data/Library/Caches/blob", bytes: 64)
    let small = try f.dir("~/Library/Containers/com.gone.small")
    try f.file("~/Library/Containers/com.gone.small/note.raw", bytes: 1024)

    let report = await f.uninstaller.orphanReport()
    func row(_ path: String) -> Leftover? { report.items.first { $0.path == path } }
    let diskRow = try #require(row(disk))
    #expect(!diskRow.preselected)
    #expect(diskRow.reason.contains("holds a virtual machine disk that may contain your data"))
    #expect(!diskRow.reason.contains("open Docker"))
    let dockerRow = try #require(row(docker))
    #expect(!dockerRow.preselected)
    #expect(dockerRow.reason.contains("holds a virtual machine disk that may contain your data; open Docker to remove it"))
    #expect(row(plain)?.preselected == true)
    #expect(row(small)?.preselected == true)

    let guest = try f.app("/Applications/Guest.app", id: "com.vmguest.mac", name: "Guest")
    let guestBox = try f.dir("~/Library/Containers/com.vmguest.mac")
    try f.sparse("~/Library/Containers/com.vmguest.mac/Data/guest.raw", bytes: 100 * 1024 * 1024 + 1)
    let kept = try f.app("/Applications/Kept.app", id: "com.plainkept.mac", name: "Kept")
    let keptBox = try f.dir("~/Library/Containers/com.plainkept.mac")
    try f.file("~/Library/Containers/com.plainkept.mac/Data/Library/Caches/blob", bytes: 32)
    let guestPlan = await f.plan(guest)
    #expect(guestPlan.item(guestBox)?.preselected == false)
    #expect(guestPlan.item(guestBox)?.reason.contains("holds a virtual machine disk that may contain your data") == true)
    #expect(await f.plan(kept).item(keptBox)?.preselected == true)
}

@Test func aVirtualMachineWalkStopsAtTheCapAndSkipsLinks() async throws {
    let f = try Fixture()
    let wide = try f.dir("~/Library/Containers/com.gone.wide")
    let pad = try f.file("~/pad-byte")
    // One more entry than the walk's cap (vmMaxEntries). Docker.raw sits past that, so a walk that
    // keeps reading would select it; stopping leaves the row unticked as too large to check.
    var linkedAll = true
    for i in 0..<20_000 where link(pad, wide + "/p\(i)") != 0 { linkedAll = false }
    #expect(linkedAll)
    // Past the cap, in a folder the walk must not open. Finding it would say "open Docker" instead.
    try f.file("~/Library/Containers/com.gone.wide/later/Docker.raw", bytes: 64)
    let linked = try f.dir("~/Library/Containers/com.gone.linked")
    let target = try f.sparse("~/disk-target.raw", bytes: 100 * 1024 * 1024 + 1)
    try #require(symlink(target, linked + "/Docker.raw") == 0)
    let bundle = try f.dir("~/Library/Containers/com.gone.bundle/Windows.utm")

    let report = await f.uninstaller.orphanReport()
    func row(_ path: String) -> Leftover? { report.items.first { $0.path == path } }
    let wideRow = try #require(row(wide))
    #expect(!wideRow.preselected)
    #expect(wideRow.reason.contains("too large to check; look before removing"))
    #expect(!wideRow.reason.contains("open Docker"))
    #expect(!wideRow.reason.contains("its name is the only proof"))
    let linkRow = try #require(row(linked))
    #expect(linkRow.preselected)
    #expect(!linkRow.reason.contains("virtual machine disk"))
    #expect(!linkRow.reason.contains("too large to check"))
    let bundleRow = try #require(row((bundle as NSString).deletingLastPathComponent))
    #expect(!bundleRow.preselected)
    #expect(bundleRow.reason.contains("holds a virtual machine disk that may contain your data"))
    #expect(!bundleRow.reason.contains("open Docker"))
}

@Test func aVirtualMachineCheckStopsWhenItCannotSeeEverything() async throws {
    let f = try Fixture()
    var deep = "~/Library/Containers/com.gone.deep"
    for i in 1...13 { deep += "/d\(i)" }
    try f.sparse(deep + "/disk.raw", bytes: 100 * 1024 * 1024 + 1)
    let sealed = try f.dir("~/Library/Containers/com.gone.sealed/hidden")
    #expect(chmod(sealed, 0) == 0)
    defer { _ = chmod(sealed, 0o755) }

    let found = await f.uninstaller.orphans()
    func row(_ id: String) -> Leftover? { found.first { $0.path == f.path("~/Library/Containers/" + id) } }
    let deepRow = try #require(row("com.gone.deep"))
    #expect(!deepRow.preselected)
    #expect(deepRow.reason.contains("could not check everything inside; look before removing"))
    // The sealed folder cannot be measured either, so the report keeps it out of the list. The
    // walk's own row is what says the check stopped.
    let sealedRow = try #require(row("com.gone.sealed"))
    #expect(!sealedRow.preselected)
    #expect(sealedRow.reason.contains("could not check everything inside; look before removing"))
}

@Test(.enabled(if: getuid() != 0)) func anAppsLeftoverTheDiskCheckCannotFinishIsListedButNotPreselected() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let support = try f.dir("~/Library/Application Support/com.acme.foo")
    let sealed = try f.dir("~/Library/Application Support/com.acme.foo/hidden")
    let cache = try f.dir("~/Library/Caches/com.acme.foo")

    try await locked(sealed) {
        let plan = await f.plan(app)
        let row = try #require(plan.item(support))
        #expect(!row.preselected)
        #expect(row.reason.contains("could not check everything inside; look before removing"), "\(row.reason)")
        #expect(plan.item(cache)?.preselected == true)
    }
}

/// `Versions/B/Resources/Info.plist`, with `Versions/Current` a symlink to `B`.
func sparkleFramework(_ f: Fixture, _ app: String) throws {
    let versions = app + "/Contents/Frameworks/Sparkle.framework/Versions"
    try f.plist(versions + "/B/Resources/Info.plist", ["CFBundleIdentifier": "org.sparkle-project.Sparkle"])
    try FileManager.default.createSymbolicLink(atPath: f.path(versions + "/Current"), withDestinationPath: "B")
}

@Test func aShippedFrameworkIsNotAnOrphanAndUninstallDoesNotOfferIt() async throws {
    let f = try Fixture()
    let host = try f.app("/Applications/Host.app", id: "com.example.host", name: "Host")
    let other = try f.app("/Applications/Other.app", id: "org.other.app", name: "Other")
    try sparkleFramework(f, "/Applications/Host.app")
    try sparkleFramework(f, "/Applications/Other.app")
    try f.plist(
        "/Applications/Host.app/Contents/Frameworks/Flat.framework/Resources/Info.plist",
        ["CFBundleIdentifier": "dev.flat.kit"])
    let sparkle = try f.dir("~/Library/Caches/org.sparkle-project.Sparkle")
    let flat = try f.dir("~/Library/Caches/dev.flat.kit")
    let extended = [
        try f.dir("~/Library/Caches/org.sparkle-project.Sparkle.Autoupdate"),
        try f.dir("~/Library/Caches/org.sparkle-project.Sparkle-extra"),
        try f.dir("~/Library/Caches/org.sparkle-project.Sparkle_extra"),
    ]
    let otherProduct = try f.dir("~/Library/Caches/org.sparkle-project.Downloader")
    let gone = try f.dir("~/Library/Caches/com.gone.app")

    func orphanPaths() async -> Set<String> { Set((await f.uninstaller.orphans()).map(\.path)) }

    let installed = await orphanPaths()
    #expect(!installed.contains(sparkle))
    #expect(!installed.contains(flat))
    #expect(installed.contains(otherProduct))
    #expect(installed.contains(gone))
    let planHost = await f.plan(host)
    let planOther = await f.plan(other)
    for path in [sparkle, flat] + extended {
        #expect(planHost.item(path) == nil, "\(path)")
        #expect(planOther.item(path) == nil, "\(path)")
    }

    try FileManager.default.removeItem(atPath: host)
    let oneLeft = await orphanPaths()
    #expect(!oneLeft.contains(sparkle))
    #expect(oneLeft.contains(flat))
    let planRemaining = await f.plan(other)
    #expect(planRemaining.item(sparkle) == nil)
    for path in extended { #expect(planRemaining.item(path) == nil, "\(path)") }

    try FileManager.default.removeItem(atPath: other)
    let removed = await orphanPaths()
    #expect(removed.contains(sparkle))
    #expect(removed.contains(flat))
}

// MARK: - Naming

@Test func namingRules() {
    #expect(Naming.hasNamePrefix("tide-pool-sdk", name: "tide pool"))
    #expect(!Naming.hasNamePrefix("tide-pooling", name: "tide pool"))
    #expect(Naming.withoutAttachedVersion("IntelliJIdea2026.2") == "IntelliJIdea")
    #expect(Naming.withoutTrailingVersion("MuseScore 4") == "MuseScore")
    #expect(Naming.withoutChannel("Zed Nightly") == "Zed")
    #expect(!Naming.isSignificant("Helper"))
    #expect(Identifier.vendor(of: "io.github.someone.app") == "io.github.someone")
    #expect(LeftoverUninstaller.carriedIdentifier("ABCDE12345.com.acme.app") == "com.acme.app")
    #expect(LeftoverUninstaller.carriedIdentifier("group.com.acme.app") == "com.acme.app")
    #expect(LeftoverUninstaller.carriedIdentifier("Some Folder") == nil)
}

// MARK: - Homebrew's record of a cask

extension Fixture {
    func link(_ p: String, to dest: String) throws {
        try FileManager.default.createDirectory(atPath: (path(p) as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: path(p), withDestinationPath: dest)
    }

    /// A cask as `brew install --cask` leaves it: the receipt, Homebrew's link to the app, and the
    /// install file that makes Homebrew list it.
    func cask(_ token: String, app: String, artifacts: [[String: Any]] = [], caskfile: String? = nil, version: String = "1.0") throws {
        let room = "/opt/homebrew/Caskroom/\(token)"
        let named: [[String: Any]] = [["app": [(app as NSString).lastPathComponent]]]
        try json(room + "/.metadata/INSTALL_RECEIPT.json", ["uninstall_artifacts": named + artifacts])
        try json(room + "/.metadata/\(version)/20260101000000.000/Casks/\(caskfile ?? token).json", ["token": token])
        try link(room + "/\(version)/" + (app as NSString).lastPathComponent, to: app)
    }
}

@Test func theCasksOwnFolderGoesWithTheAppAndOnlyItsOwnLinksAreNamed() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let other = try f.app("/Applications/Other.app", id: "org.other.app")
    let room = f.path("/opt/homebrew/Caskroom/foo")
    let tool = try f.file("/opt/homebrew/Caskroom/foo/1.0/tool", bytes: 2048)
    let outside = f.path("/elsewhere/bin/foo")
    try f.cask(
        "foo", app: app,
        artifacts: [
            ["binary": [app + "/Contents/MacOS/bin", ["target": "foo"]]],
            ["binary": [tool]],
            ["binary": [app + "/Contents/MacOS/bin", ["target": "other"]]],
            ["binary": [app + "/Contents/MacOS/bin", ["target": "plain"]]],
            ["binary": [app + "/Contents/MacOS/bin", ["target": outside]]],
            ["binary": [app + "/Contents/MacOS/bin", ["target": "../../../elsewhere/bin/foo"]]],
            ["binary": [app + "/Contents/MacOS/bin", ["target": "gone"]]],
        ])
    try f.link("/opt/homebrew/bin/foo", to: app + "/Contents/MacOS/bin")
    try f.link("/opt/homebrew/bin/tool", to: tool)
    // Same names as the receipt gives, but not this cask's: another app's link, a real file, a place
    // outside the prefix, a link that already points at nothing.
    try f.link("/opt/homebrew/bin/other", to: other + "/Contents/MacOS/bin")
    try f.file("/opt/homebrew/bin/plain")
    try f.link("/elsewhere/bin/foo", to: app + "/Contents/MacOS/bin")
    try f.link("/opt/homebrew/bin/gone", to: f.path("/nowhere"))

    let plan = await f.plan(app)
    let record = try #require(plan.item(room))
    #expect(record.preselected)
    #expect(record.confidence == .certain)
    #expect(record.bytes >= 2048)
    #expect(record.reason == "Homebrew's record of this install (cask foo): in the Trash, Homebrew stops listing the app")
    // Links are never in the plan: the Trash step refuses every symbolic link. They are named instead.
    #expect(!plan.leftovers.contains { $0.path.hasPrefix(f.path("/opt/homebrew/bin")) || $0.path.hasPrefix(f.path("/elsewhere")) })
    let own = Casks.links(Casks.installed(f.env).first { $0.token == "foo" }!, app: app)
    #expect(own.app == [f.path("/opt/homebrew/bin/foo")])
    #expect(own.folder == [f.path("/opt/homebrew/bin/tool")])
    // Each link is said to break only for what it points into: the app always goes, the folder only while ticked.
    #expect(
        plan.notes.contains(
            "Homebrew links into this app stay where they are and will point at nothing once the app is in the Trash: "
                + f.path("/opt/homebrew/bin/foo") + ". LightMac never moves links; "
                + "Undo makes them work again, unless the Trash was emptied."))
    #expect(
        plan.notes.contains(
            "Homebrew links into its Homebrew folder stay where they are and will point at nothing if that folder goes to the "
                + "Trash too: " + f.path("/opt/homebrew/bin/tool") + ". Deselect the folder to keep them working."))
    for name in ["bin/other", "bin/plain", "bin/gone", "elsewhere"] { #expect(!plan.notes.contains { $0.contains(name) }) }
    #expect(
        plan.notes.contains(
            "Installed by Homebrew cask foo. Its Homebrew record (\(room)) is in the list, selected at first: if it stays "
                + "selected it goes to the Trash with the app and Homebrew stops listing foo, and Undo puts it back unless the "
                + "Trash was emptied or Homebrew made the folder again; if you deselect it, it stays and Homebrew still lists foo. "
                + "To check: `brew list --cask`."))
    // Never advice that deletes without the Trash.
    #expect(!plan.notes.contains { $0.contains("brew uninstall") || $0.contains("--zap") || $0.contains("--force") || $0.contains("rm ") })
}

@Test func aCaskFolderThatIsNotClearlyThisAppsStays() async throws {
    func kept(_ why: String, _ build: (Fixture, String) throws -> Void) async throws {
        let f = try Fixture()
        let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
        try build(f, app)
        let plan = await f.plan(app)
        #expect(!plan.leftovers.contains { $0.path.contains("/Caskroom/") }, "\(why)")
        let note = plan.notes.first { $0.contains("cask foo") }
        #expect(note?.contains("stays, because \(why)") == true, "\(why): \(note ?? "no note")")
        #expect(note?.contains("`brew list --cask`") == true)
        #expect(!plan.notes.contains { $0.contains("brew uninstall") || $0.contains("--zap") })
    }
    // The install file is named for another token.
    try await kept("Homebrew's own install file for foo is not in it") { f, app in try f.cask("foo", app: app, caskfile: "bar") }
    // No install file at all: only a receipt, as an interrupted install leaves.
    try await kept("Homebrew's own install file for foo is not in it") { f, _ in
        try f.json("/opt/homebrew/Caskroom/foo/.metadata/INSTALL_RECEIPT.json", ["uninstall_artifacts": [["app": ["Foo.app"]]]])
    }
    // Homebrew's link points at another copy of the app.
    try await kept("Homebrew's link in it does not point at this copy of the app") { f, _ in
        try f.cask("foo", app: f.path("~/Applications/Foo.app"))
    }
    // The receipt names another app; only the link says it is this one.
    try await kept("its receipt does not name Foo.app") { f, app in
        try f.cask("foo", app: app)
        try f.json("/opt/homebrew/Caskroom/foo/.metadata/INSTALL_RECEIPT.json", ["uninstall_artifacts": [["app": ["Bar.app"]]]])
    }
    // The cask installed a second app that is still there: the record is not this app's alone.
    try await kept("the cask's other app Bar is still installed") { f, app in
        try f.app("/Applications/Bar.app", id: "com.acme.bar", name: "Bar")
        try f.cask("foo", app: app, artifacts: [["app": ["Bar.app"]]])
    }
}

@Test func aCaskFolderThatIsALinkOrUnderUsrStays() async throws {
    // A linked Caskroom entry is not a cask to Homebrew, and moving the link would not move the record.
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.cask("real", app: app)
    try f.link("/opt/homebrew/Caskroom/foo", to: f.path("/opt/homebrew/Caskroom/real"))
    let casks = Casks.installed(f.env)
    let linked = try #require(casks.first { $0.token == "foo" })
    #expect(Casks.record(linked, app: app, siblings: [], env: f.env)?.kept == "it is not a plain folder")

    // An Intel Mac's prefix is /usr/local: nothing under /usr ever moves.
    let g = try Fixture()
    let gApp = try g.app("/Applications/Foo.app", id: "com.acme.foo")
    var env = g.env
    env.brewPrefixes = [g.path("/usr/local")]
    let room = "/usr/local/Caskroom/foo"
    try g.json(room + "/.metadata/INSTALL_RECEIPT.json", ["uninstall_artifacts": [["app": ["Foo.app"]]]])
    try g.json(room + "/.metadata/1.0/20260101000000.000/Casks/foo.json", ["token": "foo"])
    try g.link(room + "/1.0/Foo.app", to: gApp)
    let u = LeftoverUninstaller(env: env)
    let installed = await u.installedApps()
    let plan = await u.plan(for: try #require(installed.first))
    #expect(plan.app.cask == "foo")
    #expect(!plan.leftovers.contains { $0.path.contains("/Caskroom/") })
    #expect(plan.notes.contains { $0.contains("stays, because it is under /usr, where LightMac moves nothing") })
}

@Test func homebrewsNewestInstallFileDecidesWhetherTheCaskIsInstalled() throws {
    let f = try Fixture()
    let dir = f.path("/opt/homebrew/Caskroom/foo")
    #expect(!Casks.hasCaskfile(token: "foo", dir: dir))
    try f.json("/opt/homebrew/Caskroom/foo/.metadata/1.0/20250101000000.000/Casks/foo.json", [:])
    #expect(Casks.hasCaskfile(token: "foo", dir: dir))
    // Homebrew looks only in the newest timestamp folder.
    try f.dir("/opt/homebrew/Caskroom/foo/.metadata/2.0/20260101000000.000")
    #expect(!Casks.hasCaskfile(token: "foo", dir: dir))
    try f.file("/opt/homebrew/Caskroom/foo/.metadata/2.0/20260101000000.000/Casks/foo.rb")
    #expect(Casks.hasCaskfile(token: "foo", dir: dir))
}

// MARK: - Review fixes: other apps of the cask, truthful link notes, installers

@Test func aCasksFolderStaysWhileAnotherAppOfTheCaskCanStillBeOnTheMac() async throws {
    /// Uninstalls Foo from a cask that also installed Bar. Returns the note about the cask.
    func stays(_ why: String, _ build: (Fixture, String) throws -> Void) async throws {
        let f = try Fixture()
        let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
        try f.cask("foo", app: app, artifacts: [["app": ["Bar.app"]], ["zap": [["trash": ["~/Library/Application Support/FooSuite"]]]]])
        try f.dir("~/Library/Application Support/FooSuite")
        try build(f, app)
        let plan = await f.plan(app)
        #expect(!plan.leftovers.contains { $0.path.contains("/Caskroom/") }, "\(why)")
        let note = plan.notes.first { $0.contains("cask foo") }
        #expect(note?.contains("stays, because \(why)") == true, "\(why): \(note ?? "no note")")
    }
    // Homebrew's link to Bar is stale: Bar was moved into a folder inside Applications.
    try await stays("the cask's other app Bar is still installed") { f, _ in
        try f.link("/opt/homebrew/Caskroom/foo/1.0/Bar.app", to: f.path("/Applications/Bar.app"))
        try f.app("/Applications/Utilities/Bar.app", id: "com.acme.bar", name: "Bar")
    }
    // Renamed in another letter case: the same name to the disk and to us.
    try await stays("the cask's other app bar is still installed") { f, _ in try f.app("/Applications/Extras/bar.app", id: "com.acme.bar") }
    // Homebrew's link still finds it somewhere no Applications folder is searched.
    try await stays("Homebrew's link in it still points at Bar.app") { f, _ in
        let bar = try f.app("/Volumes/Tools/Bar.app", id: "com.acme.bar")
        try f.link("/opt/homebrew/Caskroom/foo/1.0/Bar.app", to: bar)
    }
    // Renamed to something else: no name or link finds it, so nobody can say it is gone.
    try await stays("the cask also installed Bar.app, which may still be on this Mac under another name or in another place") { f, _ in
        try f.app("/Applications/Bars.app", id: "com.acme.bar")
    }
    // The second app was never moved out: it is a real bundle inside the cask's folder.
    try await stays("it holds the app Bar.app itself, not a link to it") { f, _ in
        try f.app("/opt/homebrew/Caskroom/foo/1.0/Bar.app", id: "com.acme.bar")
    }

    // The zap list is shared too: a sibling outside the top of Applications holds it back.
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.cask("foo", app: app, artifacts: [["app": ["Bar.app"]], ["zap": [["trash": ["~/Library/Application Support/FooSuite"]]]]])
    let shared = try f.dir("~/Library/Application Support/FooSuite")
    try f.app("/Applications/Utilities/Bar.app", id: "com.acme.bar", name: "Bar")
    let plan = await f.plan(app)
    #expect(plan.item(shared)?.preselected == false)
    #expect(plan.item(shared)?.reason.contains("the cask's other app Bar is still installed") == true)
}

@Test func homebrewsLinkToTheAppIsFollowedAndComparedAsTheDiskNamesIt() async throws {
    // The link spells the app in another letter case and goes through a second link: still this app.
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.link("/opt/homebrew/via", to: f.path("/Applications"))
    try f.cask("foo", app: f.path("/opt/homebrew/via/FOO.APP"))
    let plan = await f.plan(app)
    #expect(plan.app.cask == "foo")
    #expect(plan.item(f.path("/opt/homebrew/Caskroom/foo"))?.preselected == true)
}

@Test func aLinkIntoACaskFolderThatStaysIsNotSaidToBreak() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.app("/Applications/Bar.app", id: "com.acme.bar", name: "Bar")
    let tool = try f.file("/opt/homebrew/Caskroom/foo/1.0/tool")
    let command: [String: Any] = ["binary": [app + "/Contents/MacOS/bin", ["target": "foo"]]]
    try f.cask("foo", app: app, artifacts: [["app": ["Bar.app"]], ["binary": [tool]], command])
    try f.link("/opt/homebrew/bin/tool", to: tool)
    try f.link("/opt/homebrew/bin/foo", to: app + "/Contents/MacOS/bin")
    let plan = await f.plan(app)
    #expect(plan.item(f.path("/opt/homebrew/Caskroom/foo")) == nil)
    #expect(plan.notes.contains { $0.contains("stays, because the cask's other app Bar is still installed") })
    // The tool is still there after the uninstall: nothing may say its link breaks.
    #expect(!plan.notes.contains { $0.contains(f.path("/opt/homebrew/bin/tool")) })
    #expect(plan.notes.contains { $0.hasPrefix("Homebrew links into this app") && $0.contains(f.path("/opt/homebrew/bin/foo")) })
    #expect(!plan.notes.contains { $0.contains("into its Homebrew folder") })
}

@Test func aCaskThatInstalledMoreThanAnAppKeepsItsFolder() async throws {
    for artifact: [String: Any] in [
        ["pkg": ["Foo.pkg"]], ["installer": [["manual": "Install Foo.app"]]], ["suite": ["Foo Suite"]],
        ["uninstall": [["pkgutil": "com.acme.foo.pkg"]]],
    ] {
        let f = try Fixture()
        let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
        try f.cask("foo", app: app, artifacts: [artifact])
        let plan = await f.plan(app)
        #expect(plan.item(f.path("/opt/homebrew/Caskroom/foo")) == nil, "\(artifact.keys)")
        #expect(
            plan.notes.contains {
                $0.contains(
                    "stays, because the cask installed more than this app (an installer package or a suite), "
                        + "which only Homebrew can remove")
            }, "\(artifact.keys)")
    }
}

@Test func manPageAndCompletionLinksAreNamedLikeCommandLinks() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let other = try f.app("/Applications/Other.app", id: "org.other.app")
    let man = try f.file("/opt/homebrew/Caskroom/foo/1.0/foo.1")
    let zsh = try f.file("/Applications/Foo.app/Contents/Resources/_foo")
    try f.cask("foo", app: app, artifacts: [["manpage": [man]], ["zsh_completion": [zsh]]])
    try f.link("/opt/homebrew/share/man/man1/foo.1", to: man)
    try f.link("/opt/homebrew/share/zsh/site-functions/_foo", to: zsh)
    // Another app's man page and a real file in the same folders are not this cask's.
    try f.link("/opt/homebrew/share/man/man1/other.1", to: other + "/Contents/MacOS/bin")
    try f.file("/opt/homebrew/share/zsh/site-functions/_git")
    // The receipt names no fish completion: that folder is not looked at.
    try f.link("/opt/homebrew/share/fish/vendor_completions.d/foo.fish", to: zsh)

    let links = Casks.links(Casks.installed(f.env).first { $0.token == "foo" }!, app: app)
    #expect(links.folder == [f.path("/opt/homebrew/share/man/man1/foo.1")])
    #expect(links.app == [f.path("/opt/homebrew/share/zsh/site-functions/_foo")])
    let plan = await f.plan(app)
    #expect(plan.notes.contains { $0.contains("into its Homebrew folder") && $0.contains("/share/man/man1/foo.1") })
    #expect(plan.notes.contains { $0.contains("into this app") && $0.contains("/site-functions/_foo") })
    #expect(!plan.notes.contains { $0.contains("other.1") || $0.contains("_git") || $0.contains("foo.fish") })
}

@Test func aCaskFolderHeldBackIsListedUntickedAndTheNoteSaysSo() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let copy = try f.app("~/Applications/Foo.app", id: "com.acme.foo")
    let tool = try f.file("/opt/homebrew/Caskroom/foo/1.0/tool")
    try f.cask("foo", app: app, artifacts: [["binary": [tool]]])
    try f.link("/opt/homebrew/bin/tool", to: tool)
    let plan = await f.plan(app)
    let room = f.path("/opt/homebrew/Caskroom/foo")
    #expect(plan.item(room)?.preselected == false)
    #expect(
        plan.notes.contains(
            "Installed by Homebrew cask foo. Its Homebrew record (\(room)) is in the list, not selected at first, because "
                + "another copy is installed at \(copy): while it is not selected Homebrew still lists foo; if you select it, "
                + "it goes to the Trash with the app. To check: `brew list --cask`."))
    // The same app twice (one bundle ID) is a copy, not another app: listed and held, never dropped from the list.
    #expect(!plan.notes.contains { $0.contains("a different app") })
    // It can still be ticked by hand, so the link into it is spoken of with an "if".
    let link = f.path("/opt/homebrew/bin/tool")
    #expect(plan.notes.contains { $0.contains("will point at nothing if that folder goes to the Trash too: " + link) })
}

@Test func aDifferentAppWithTheSameFileNameHoldsTheCaskFolderAndItsZapList() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let other = try f.app("~/Applications/Foo.app", id: "com.other.foo")
    let support = try f.dir("~/Library/Application Support/Foo")
    try f.cask("foo", app: app, artifacts: [["zap": [["trash": ["~/Library/Application Support/Foo"]]]]])
    let why = "a different app named Foo.app is installed at \(other)"

    let plan = await f.plan(app)
    #expect(plan.item(f.path("/opt/homebrew/Caskroom/foo")) == nil)
    #expect(plan.notes.contains { $0.contains("stays, because \(why)") })
    // The support folder may be the other Foo's: listed, never ticked, and the reason names that app.
    #expect(plan.item(support)?.preselected == false)
    #expect(plan.item(support)?.reason.contains(why) == true)

    // An app whose bundle ID cannot be read is not known to be the same one either.
    let g = try Fixture()
    let gApp = try g.app("/Applications/Foo.app", id: "com.acme.foo")
    try g.plist("~/Applications/Foo.app/Contents/Info.plist", ["CFBundleName": "Foo"])
    let gSupport = try g.dir("~/Library/Application Support/Foo")
    try g.cask("foo", app: gApp, artifacts: [["zap": [["trash": ["~/Library/Application Support/Foo"]]]]])
    let gPlan = await g.plan(gApp)
    #expect(gPlan.item(g.path("/opt/homebrew/Caskroom/foo")) == nil)
    #expect(gPlan.item(gSupport)?.preselected == false)
}

@Test func aCaskFolderTheUserDoesNotOwnOrThatCannotBeReadIsNotListed() async throws {
    // Nothing may promise a move the Trash step will refuse: such a folder is not a row at all.
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.cask("foo", app: app)
    let room = f.path("/opt/homebrew/Caskroom/foo")
    var env = f.env
    env.ownedByUser = { $0 != room }
    let u = LeftoverUninstaller(env: env)
    let installed = await u.installedApps()
    let plan = await u.plan(for: try #require(installed.first { $0.path == app }))
    #expect(plan.item(room) == nil)
    #expect(
        plan.notes.contains(
            "Installed by Homebrew cask foo. Its Homebrew record (\(room)) stays, because it needs an admin password, which LightMac "
                + "does not ask for: Homebrew will still list foo. To check: `brew list --cask`."))
    #expect(!plan.notes.contains { $0.contains("if you select it") })

    let g = try Fixture()
    let gApp = try g.app("/Applications/Foo.app", id: "com.acme.foo")
    try g.cask("foo", app: gApp)
    let gRoom = g.path("/opt/homebrew/Caskroom/foo")
    g.measure = { path in
        var m = Walker.measure(path)
        if path == gRoom { m.errors = 1 }
        return m
    }
    let gPlan = await g.plan(gApp)
    #expect(gPlan.item(gRoom) == nil)
    #expect(gPlan.notes.contains { $0.contains("stays, because it could not be read (grant Full Disk Access to check)") })
}

@Test func anAppOfTheSameNameWhoseInfoCannotBeReadCountsOneFolderDeepToo() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    // Not a property list at all: no bundle ID can be read, so it is not known to be this app.
    let broken = f.path("/Applications/Utilities/Foo.app")
    try f.file("/Applications/Utilities/Foo.app/Contents/Info.plist")
    try Data("not a property list".utf8).write(to: URL(fileURLWithPath: broken + "/Contents/Info.plist"))
    let support = try f.dir("~/Library/Application Support/FooData")
    try f.cask("foo", app: app, artifacts: [["zap": [["trash": ["~/Library/Application Support/FooData"]]]]])
    let plan = await f.plan(app)
    let why = "a different app named Foo.app is installed at \(broken)"
    #expect(plan.item(f.path("/opt/homebrew/Caskroom/foo")) == nil)
    #expect(plan.notes.contains { $0.contains("stays, because \(why)") })
    #expect(plan.item(support)?.preselected == false)
    #expect(plan.item(support)?.reason.contains(why) == true)
}

/// The installer disk image left open after the app was copied out is not an install: its copy holds
/// the leftovers back only while it runs. A writable disk's copy still holds them.
@Test func anInstallerImageLeftOpenHoldsNothingBack() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let image = try f.app("/Volumes/Foo/Foo.app", id: "com.acme.foo")
    f.registered["com.acme.foo"] = [app, image]
    let cache = try f.dir("~/Library/Caches/com.acme.foo")
    let support = try f.dir("~/Library/Application Support/com.acme.foo")

    // Read-only and not running: every leftover goes with the app.
    f.readOnly = [f.root + "/Volumes/Foo"]
    let plan = await f.plan(app)
    for p in [cache, support] { #expect(plan.item(p)?.preselected == true, "\(plan.item(p)?.reason ?? "missing")") }
    #expect(!plan.notes.contains { $0.contains("Another copy") })

    // Run from the image: it uses the same files, so they wait.
    f.running = ["/sbin/launchd", try f.file("/Volumes/Foo/Foo.app/Contents/MacOS/Foo")]
    #expect(await f.plan(app).item(cache)?.preselected == false)

    // A writable disk's copy is an install: held as before.
    f.running = ["/sbin/launchd"]
    f.readOnly = []
    #expect(await f.plan(app).item(cache)?.preselected == false)
}

@Test func aFinderAliasToTheAppGoesWithIt() async throws {
    let f = try Fixture()
    let foo = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let other = try f.app("/Applications/Bar.app", id: "com.acme.bar")
    try f.dir("~/Applications")
    func alias(_ target: String, at p: String) throws {
        let data = try URL(fileURLWithPath: target).bookmarkData(options: .suitableForBookmarkFile)
        try URL.writeBookmarkData(data, to: URL(fileURLWithPath: f.path(p)))
    }
    try alias(foo, at: "~/Applications/Foo alias")
    try alias(other, at: "/Applications/Bar alias")
    try FileManager.default.createSymbolicLink(atPath: f.path("~/Applications/Foo link"), withDestinationPath: foo)

    let plan = await f.plan(foo)
    let item = try #require(plan.item(f.path("~/Applications/Foo alias")))
    #expect(item.kind == .alias)
    #expect(item.preselected)
    #expect(plan.item(f.path("/Applications/Bar alias")) == nil)
    #expect(plan.item(f.path("~/Applications/Foo link")) == nil, "a symbolic link is not an alias; the executor refuses links")
}
