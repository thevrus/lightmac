import CleanKit
import Foundation
import Testing

@testable import BrewKit

// MARK: - Versions

/// One app on disk against one cask version.
struct VersionCase: Sendable, CustomTestStringConvertible {
    var short: String?
    var build: String?
    var cask: String
    var want: AppVersion.Verdict
    init(_ short: String?, _ build: String?, _ cask: String, _ want: AppVersion.Verdict) {
        self.short = short
        self.build = build
        self.cask = cask
        self.want = want
    }
    var testDescription: String { "\(short ?? "-") (\(build ?? "-")) vs \(cask)" }
}

@Suite struct AppVersionTests {
    static let cases: [VersionCase] = [
        // Plain versions: numbers, not text.
        .init("126.11.11", "126.11.11", "126.12.8", .outdated),
        .init("126.12.8", "126.12.8", "126.12.8", .current),
        .init("1.9.0", "19", "1.10.0", .outdated),
        .init("1.10.0", "20", "1.9.0", .current),
        .init("2.0", "7", "2.0.0", .current),
        .init("9", "900", "10", .outdated),
        .init("v2.53.4", "3", "2.53.5", .outdated),
        .init("158.0.8127.89", "8127.89", "159.0.8154.59", .outdated),
        .init("283.3.6184", "283.3.6184", "282.4.9012", .current),
        // `latest` is never outdated.
        .init("1.0.3", "103", "latest", .unknown),
        // Version, then build.
        .init("1.2", "340", "1.2,345", .outdated),
        .init("1.2", "345", "1.2,345", .current),
        .init("1.2", "350", "1.2,345", .current),
        .init("1.1", "340", "1.2,345", .outdated),
        .init("1.3", "360", "1.2,345", .current),
        .init("13.3.0", "283611", "13.5.0,283726", .outdated),
        .init("5.7.5", "50705.0.2612010949", "5.7.5,50705.0.2612010949", .current),
        .init("2024.3.1", "IU-243.22562.145", "2024.3.1,243.22562.218", .outdated),
        .init("2024.3.1", "IU-243.22562.218", "2024.3.1,243.22562.218", .current),
        // A download id after the comma is not a build number.
        .init("1.2", "12", "1.2,345", .unknown),
        .init("1.2", "2990", "1.2,3010", .unknown),
        .init("1.2", "990", "1.2,1010", .unknown),
        .init("1.2", nil, "1.2,345", .unknown),
        .init("1.2", "3010", "1.2,3010", .current),
        // A commit is no build: same version.
        .init("18.57950.2", "18.57950.2", "18.57950.2,a2c398029e0bbd446dd069781ec3fae5d4c37b59", .current),
        .init("0.6.0", "0.6.0", "0.6.0,01M2JE5SBQ73J4PJ6TZW168VGT", .current),
        // Build inside the version, written three ways.
        .init("7.2.5 (90525)", "7.2.5.90525", "7.2.5.90525", .current),
        .init("7.2.5 (90525)", "7.2.5.90525", "7.2.5.91000", .outdated),
        .init("7.2.5", "90525", "7.2.5.90525", .current),
        .init("7.2.5", "90525", "7.2.5.91000", .outdated),
        .init("1.2", "340", "1.2.345", .outdated),
        // A build that is not the missing end of the version is not glued on.
        .init("2.0", "7", "2.0.1", .unknown),
        .init("15.0", "15000", "15.0.1", .unknown),
        .init("3.0", "3000", "3.0.1", .unknown),
        .init("4.1", "412", "4.1.2", .unknown),
        .init("2026.1", "1", "2026.1.1", .unknown),
        .init("2.4.1", "37", "2.4.1.1840", .unknown),
        .init("2.0", "2.1.7", "2.0.1", .unknown),
        .init("2.61", "2057", "2.61-2057", .current),
        .init("2.61", "2050", "2.61-2057", .outdated),
        // The cask is numbered by build only.
        .init("3.1", "5120", "5120", .current),
        .init("3.1", "5110", "5120", .outdated),
        .init("3.1", "12", "5120", .unknown),
        // The short version never changes, the build is the real one.
        .init("1.0", "3.4.1", "3.4.1", .current),
        .init("1.0", "3.4.1", "3.5.0", .outdated),
        // Test builds.
        .init("2.0-beta.3", "200", "1.9.4", .current),
        .init("2.0b3", "200", "1.9.4", .current),
        .init("2.0-beta.3", "200", "2.0", .outdated),
        .init("2.0", "210", "2.0-beta.3", .current),
        .init("163.0b1", nil, "163.0b2", .outdated),
        .init("163.0b2", nil, "163.0b1", .current),
        .init("0.1.16-nightly.20261210.5992", nil, "0.1.16-nightly.20261209.5980", .current),
        .init("0.1.16-nightly.20261209.5980", nil, "0.1.16-nightly.20261210.5992", .outdated),
        // Not provable, so never "outdated".
        .init("1.10.0", "154", "1.10.0b", .unknown),
        .init("1.10.0b", "155", "1.10.0", .unknown),
        .init("1.2.0-arm64", nil, "1.2.0", .unknown),
        .init("1.2", "1.2", "1.2.4", .unknown),
        .init("5.1", "510", "2026.1", .unknown),
        .init("1.0", "1", "1.4", .unknown),
        .init("0.0.0", "0", "1.4", .unknown),
        .init(nil, nil, "1.4", .unknown),
        .init("abc", "77", "80", .unknown),
        .init(nil, "77", "80", .unknown),
        .init("abc", "80", "80", .current),
        .init(nil, "1.4.2", "1.5.0", .outdated),
        .init("1.2", "12", "a1b2c3d4", .unknown),
        // Longer than any integer.
        .init("1.2", "20260823164899999999999", "1.2,20260823164899999999998", .current),
    ]

    @Test(arguments: cases) func verdict(_ c: VersionCase) {
        #expect(AppVersion.verdict(installed: BundleVersions(short: c.short, build: c.build), cask: c.cask) == c.want)
    }

    @Test func showsTheBuildOnlyWhenTheVersionIsTheSame() {
        let a = AppVersion.display(installed: BundleVersions(short: "13.3.0", build: "283611"), cask: "13.5.0,283726")
        #expect(a == ("13.3.0", "13.5.0"))
        let b = AppVersion.display(installed: BundleVersions(short: "1.2", build: "340"), cask: "1.2,345")
        #expect(b == ("1.2 (340)", "1.2 (345)"))
    }
}

// MARK: - A fake Mac

/// Answers brew's read-only commands from recorded output. `upgrade` acts out the outcomes and any
/// other command fails. A file `hold-fetch` or `hold-upgrade` keeps that step open until it is removed.
private let recordedBrewScript = #"""
    #!/bin/sh
    root="$(cd "$(dirname "$0")/.." && pwd)"
    printf '%s\n' "$*" >> "$root/argv.log"
    echo "Warning: something on stderr" >&2
    case "$*" in
      "outdated --cask --greedy --json=v2")
        [ -f "$root/broken" ] && exit 1
        echo "==> Downloading the JSON API"
        cat "$root/outdated-cask.json" ;;
      "outdated --formula --json=v2") cat "$root/outdated-formula.json" ;;
      "info --json=v2 --installed") cat "$root/info.json" ;;
      "cleanup -n") cat "$root/cleanup.txt" ;;
      "--version") echo "Homebrew 7.0.20-18-g747e68a" ;;
      "fetch --cask slack") echo "Error: Download failed" >&2; exit 1 ;;
      "fetch --cask "*)
        echo "==> Downloading $3"
        env > "$root/fetch-env.txt"
        while [ -f "$root/hold-fetch" ]; do sleep 0.05; done ;;
      "upgrade --cask figma")
        env > "$root/upgrade-env.txt"
        echo "==> Upgrading figma"
        mv "$root/Applications/Figma.app" "$root/moved-out"
        while [ -f "$root/hold-upgrade" ]; do sleep 0.05; done
        mv "$root/moved-out" "$root/Applications/Figma.app"
        cp "$root/figma-new.plist" "$root/Applications/Figma.app/Contents/Info.plist" ;;
      "upgrade --cask google-chrome") echo "Warning: Not upgrading google-chrome" ;;
      "upgrade --cask lost")
        mv "$root/Applications/Lost.app" "$root/lost-backup"
        echo "🍺  lost was successfully upgraded!" ;;
      "upgrade --cask zoom") echo "🍺  zoom was successfully upgraded!" ;;
      "upgrade --cask aerial") echo "Error: aerial: It seems there is already an App" >&2; exit 1 ;;
      "fetch --formula "*) echo "==> Fetching $3" ;;
      "upgrade --formula bat") echo "==> Upgrading bat"; echo "  0.25.0 -> 0.26.0" ;;
      "upgrade --cask claude-code") echo "🍺  claude-code was successfully upgraded!" ;;
      *) exit 64 ;;
    esac
    """#

private struct FakeMac {
    let root: URL
    var apps: String { root.path + "/Applications" }
    var homebrew: Homebrew { Homebrew(brew: root.appendingPathComponent("bin/brew")) }

    init() throws {
        // The real path, as the system reports it for running programs.
        root = URL(fileURLWithPath: try #require(try tempDir().resourceValues(forKeys: [.canonicalPathKey]).canonicalPath))
        let fm = FileManager.default
        for d in ["bin", "Applications", "Caskroom"] {
            try fm.createDirectory(at: root.appendingPathComponent(d), withIntermediateDirectories: true)
        }
        try Data(recordedBrewScript.utf8).write(to: homebrew.brew)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: homebrew.brew.path)
        for (name, file) in [
            ("outdated-cask.json", "updates-outdated-cask.json"), ("outdated-formula.json", "updates-outdated-formula.json"),
            ("info.json", "updates-info-installed.json"), ("cleanup.txt", "updates-cleanup.txt"),
        ] { try fixture(file).write(to: root.appendingPathComponent(name)) }
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }

    func plist(_ id: String, _ short: String?, _ build: String?) throws -> Data {
        var info = ["CFBundleIdentifier": id]
        info["CFBundleShortVersionString"] = short
        info["CFBundleVersion"] = build
        return try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
    }

    @discardableResult
    func app(_ name: String, _ id: String, _ short: String?, _ build: String? = nil, store: Bool = false) throws -> String {
        let contents = URL(fileURLWithPath: apps + "/\(name).app/Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try plist(id, short, build).write(to: contents.appendingPathComponent("Info.plist"))
        if store {
            try FileManager.default.createDirectory(at: contents.appendingPathComponent("_MASReceipt"), withIntermediateDirectories: true)
        }
        return apps + "/\(name).app"
    }

    /// What Homebrew leaves in the Caskroom: the caskfile it counts the cask installed by, a receipt with the cask's
    /// artifacts, and a link to the app.
    func cask(_ token: String, _ version: String, app: String? = nil, tap: String = "homebrew/cask") throws {
        let dir = root.appendingPathComponent("Caskroom/\(token)")
        let fm = FileManager.default
        let casks = dir.appendingPathComponent(".metadata/\(version)/20260101000000.000/Casks")
        try fm.createDirectory(at: casks, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: casks.appendingPathComponent("\(token).json"))
        try fm.createDirectory(at: dir.appendingPathComponent(version), withIntermediateDirectories: true)
        let all = try #require(try JSONSerialization.jsonObject(with: fixture("updates-cask.json")) as? [[String: Any]])
        let artifacts = all.first { $0["token"] as? String == token }?["artifacts"] ?? []
        let receipt: [String: Any] = ["source": ["tap": tap, "version": version], "uninstall_artifacts": artifacts]
        try JSONSerialization.data(withJSONObject: receipt).write(to: dir.appendingPathComponent(".metadata/INSTALL_RECEIPT.json"))
        if let app {
            try fm.createSymbolicLink(
                atPath: dir.path + "/\(version)/" + (app as NSString).lastPathComponent, withDestinationPath: app)
        }
    }

    func updates(catalog: Data? = nil, macOS: Int = 27) throws -> AppUpdates {
        let body = try catalog ?? fixture("updates-cask.json")
        return AppUpdates(
            homebrew: homebrew,
            cache: APICache(
                dir: root.appendingPathComponent("api"), fetcher: FakeFetcher(byURL: [CaskCatalog.casksURL: .fresh(body, etag: nil)])),
            baseEnvironment: ["HOME": root.path], appFolders: [apps], platform: MacPlatform(major: macOS, appleSilicon: true))
    }

    func updater(isRunning: @escaping @Sendable (String) -> Bool = { _ in false }) -> AppUpdater {
        AppUpdater(
            homebrew: homebrew, baseEnvironment: ["HOME": root.path], askpassDir: root.appendingPathComponent("support"),
            isRunning: isRunning)
    }

    func calls() -> [String] {
        ((try? String(contentsOf: root.appendingPathComponent("argv.log"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    func hold(_ step: String) throws { try Data().write(to: root.appendingPathComponent("hold-" + step)) }
    func release(_ step: String) throws { try FileManager.default.removeItem(at: root.appendingPathComponent("hold-" + step)) }

    func update(_ name: String, token: String, how: AppUpdate.How = .brew) -> AppUpdate {
        AppUpdate(
            app: name, bundleID: "", path: apps + "/\(name).app", installed: "1.0", available: "2.0",
            source: how == .brew ? .homebrew : .catalog, how: how, token: token)
    }
}

// MARK: - The list

@Suite struct AppUpdatesTests {
    /// The apps and casks of a real Mac, with brew's recorded answer for it.
    @Test func listsWhatIsBehindOnDiskAndNothingElse() async throws {
        let mac = try FakeMac()
        defer { mac.cleanUp() }
        // Installed by Homebrew, then updated by themselves: the disk decides, not Homebrew's record.
        try mac.cask("figma", "126.9.13", app: mac.app("Figma", "com.figma.Desktop", "126.11.11", "126.11.11"))
        try mac.cask("google-chrome", "155.0.8059.40", app: mac.app("Google Chrome", "com.google.Chrome", "158.0.8127.89", "8127.89"))
        // brew lists zoom because its record says 6.6.6; the app is already at the newest version.
        try mac.app("zoom.us", "us.zoom.xos", "7.2.5 (90525)", "7.2.5.90525")
        try mac.cask("zoom", "6.6.6.67409")
        // Replaced by its App Store version.
        try mac.cask("telegram", "12.1,276137", app: mac.app("Telegram", "ru.keepcoder.Telegram", "13.3.0", "283611", store: true))
        // Not from Homebrew.
        try mac.app("Slack", "com.tinyspeck.slackmacgap", "4.52.171", "452000171")
        try mac.app("Aside", "at.studio.AsideBrowser", "2.0.2649.138", "2649.138")
        try mac.app("T3 Code (Nightly)", "com.t3tools.t3code", "0.1.16-nightly.20261210.5992")
        try mac.app("Notes of Mine", "org.example.notes", "0.1")

        let report = try await mac.updates().check()
        #expect(
            report.updates == [
                AppUpdate(
                    app: "Figma", bundleID: "com.figma.Desktop", path: mac.apps + "/Figma.app", installed: "126.11.11",
                    available: "126.12.8", source: .homebrew, how: .brew, token: "figma"),
                AppUpdate(
                    app: "Google Chrome", bundleID: "com.google.Chrome", path: mac.apps + "/Google Chrome.app",
                    installed: "158.0.8127.89", available: "159.0.8154.59", source: .homebrew, how: .brew, token: "google-chrome"),
                AppUpdate(
                    app: "Slack", bundleID: "com.tinyspeck.slackmacgap", path: mac.apps + "/Slack.app", installed: "4.52.171",
                    available: "4.53.304", source: .catalog, how: .openApp, token: "slack", keeper: .itself),
                AppUpdate(
                    app: "Telegram", bundleID: "ru.keepcoder.Telegram", path: mac.apps + "/Telegram.app", installed: "13.3.0",
                    available: "13.5.0", source: .appStore, how: .openApp, token: "telegram",
                    note: "This copy comes from the App Store. Update it there; the store may get this version later.", keeper: .appStore),
            ])
        #expect(
            report.upToDate == [
                .init(app: "Aside", bundleID: "at.studio.AsideBrowser", path: mac.apps + "/Aside.app", installed: "2.0.2649.138"),
                .init(
                    app: "T3 Code (Nightly)", bundleID: "com.t3tools.t3code", path: mac.apps + "/T3 Code (Nightly).app",
                    installed: "0.1.16-nightly.20261210.5992"),
                .init(app: "zoom.us", bundleID: "us.zoom.xos", path: mac.apps + "/zoom.us.app", installed: "7.2.5 (90525)"),
            ])
        #expect(report.unchecked == [.init(app: "Notes of Mine", path: mac.apps + "/Notes of Mine.app", reason: .notInCatalog)])
        #expect(report.otherCasks.map(\.name) == ["temurin@17"], "Java has no app")
        #expect(report.toolCasks == [], "Java comes with an installer: it is never updated as a command-line tool")
        #expect(report.formulae?.isEmpty == false, "command-line tools are read too")
        #expect(report.problems == [])
        #expect(
            Set(mac.calls()) == ["outdated --cask --greedy --json=v2", "outdated --formula --json=v2"], "two read-only commands")
    }

    @Test func leavesOutWhatItCannotProve() async throws {
        let mac = try FakeMac()
        defer { mac.cleanUp() }
        // Same file name and bundle id in three casks.
        try mac.app("Firefox", "org.mozilla.firefox", "150.0", "15026.1.1")
        // Same file name as a cask, another maker's app.
        try mac.app("Figma", "org.example.figma", "1.0.1", "5")
        // The store updates it, whatever the catalog says.
        try mac.app("Slack", "com.tinyspeck.slackmacgap", "4.1.0", "41", store: true)
        // The cask says only "latest".
        try mac.app("1Password", "com.1password.1password", "8.1.0", "80100")
        // `1.10.0b` proves nothing about 1.10.0.
        try mac.app("Shottr", "cc.ffitch.shottr", "1.10.0", "154")

        let report = try await mac.updates().check()
        #expect(report.updates == [])
        let reasons = Dictionary(uniqueKeysWithValues: report.unchecked.map { ($0.app, $0.reason) })
        #expect(
            reasons == [
                "Firefox": .ambiguous, "Figma": .notInCatalog, "Slack": .store, "1Password": .versionsDiffer, "Shottr": .versionsDiffer,
            ])
    }

    /// Two makers can use one name: without a bundle id in the cask, the file name proves nothing.
    @Test func fileNameAloneIsNeverAMatch() {
        func record(_ token: String, app: String, quit: String? = nil) -> CaskVersionRecord {
            var artifacts: [Any] = [["app": [app], "target": "/Applications/" + app]]
            if let quit { artifacts.append(["uninstall": [["quit": quit]]]) }
            return CaskVersionRecord(
                token: token, version: "2.0", identity: CaskIdentity(artifacts: artifacts), autoUpdates: true, usable: true)
        }
        let app = AppBundle(
            path: "/Applications/Runway.app", name: "Runway", bundleID: "com.example.runway",
            versions: BundleVersions(short: "1.0.1", build: nil), fromAppStore: false)
        let silent = record("runway", app: "Runway.app")
        #expect(CatalogIndex([silent]).match(app) == .ambiguous)
        let report = AppUpdates.report(apps: [app], casks: [], outdated: .success([]), catalog: .success([silent]))
        #expect(report == AppUpdateReport(unchecked: [.init(app: "Runway", path: app.path, reason: .ambiguous)], toolCasks: []))
        let proven = record("runway", app: "Runway.app", quit: "com.example.runway")
        #expect(CatalogIndex([proven, record("other-runway", app: "Runway.app", quit: "org.other.runway")]).match(app) == .cask(proven))
        #expect(CatalogIndex([silent, record("other-runway", app: "Runway.app", quit: "org.other.runway")]).match(app) == .ambiguous)
        #expect(CatalogIndex([silent, record("second-runway", app: "Runway.app")]).match(app) == .ambiguous)
    }

    /// A cask's main entry is for the newest macOS; an older one may never get that version.
    @Test func usesTheVersionForThisMacOS() async throws {
        let mac = try FakeMac()
        defer { mac.cleanUp() }
        try mac.app("Aerial", "com.glouel.aerial", "4.0.16", "4016")
        try mac.app("Adrafinil", "dev.example.adrafinil", "1.0.1", "101")
        let records = { (major: Int) in
            try CaskCatalog.parseVersions(fixture("updates-cask.json"), platform: MacPlatform(major: major, appleSilicon: true))
        }
        #expect(try records(27).first { $0.token == "aerial" }?.version == "4.2.0")
        #expect(try records(15).first { $0.token == "aerial" }?.version == "4.0.16")
        #expect(try records(27).first { $0.token == "adrafinil" }?.usable == true)
        #expect(try records(15).first { $0.token == "adrafinil" }?.usable == false, "needs macOS 26")
        #expect(try records(99).first { $0.token == "aerial" }?.version == "4.2.0", "a macOS newer than our list gets the main entry")
        let report = try await mac.updates(macOS: 15).check()
        #expect(report.updates == [])
    }

    @Test func pinnedAndLatestCasksAreNotUpdates() async throws {
        let mac = try FakeMac()
        defer { mac.cleanUp() }
        try mac.cask("figma", "126.9.13", app: mac.app("Figma", "com.figma.Desktop", "126.9.13"))
        try mac.cask("slack", "latest", app: mac.app("Slack", "com.tinyspeck.slackmacgap", "4.1.0"))
        try Data(
            #"""
            {"formulae":[],"casks":[
              {"name":"figma","installed_versions":["126.9.13"],"current_version":"126.12.8","pinned":true,"pinned_version":"126.9.13"},
              {"name":"slack","installed_versions":["latest"],"current_version":"latest","pinned":false,"pinned_version":null}]}
            """#.utf8
        ).write(to: mac.root.appendingPathComponent("outdated-cask.json"))
        let report = try await mac.updates().check()
        #expect(report.updates == [])
        #expect(report.unchecked.map(\.reason) == [.pinned, .versionsDiffer], "latest has no version to compare")
        #expect(report.upToDate == [])
        #expect(report.otherCasks == [])
    }

    /// When the disk cannot say, Homebrew is believed, unless the app has moved past what Homebrew recorded.
    @Test func homebrewIsBelievedWhenTheDiskCannotContradictIt() {
        func report(_ short: String, _ build: String, recorded: String, available: String, autoUpdates: Bool, store: Bool = false)
            -> AppUpdateReport
        {
            let app = AppBundle(
                path: "/Applications/Tool.app", name: "Tool", bundleID: "com.example.tool",
                versions: BundleVersions(short: short, build: build), fromAppStore: store)
            let cask = InstalledCask(
                token: "tool", tap: "homebrew/cask", version: recorded, identity: CaskIdentity(artifacts: []), linkedApps: [app.path])
            let record = CaskVersionRecord(
                token: "tool", version: available, identity: CaskIdentity(artifacts: []), autoUpdates: autoUpdates, usable: true)
            let outdated = [OutdatedPackage(name: "tool", installed: recorded, available: available, pinned: false)]
            return AppUpdates.report(apps: [app], casks: [cask], outdated: .success(outdated), catalog: .success([record]))
        }
        let glued = report("2.0", "7", recorded: "2.0", available: "2.0.1", autoUpdates: true)
        #expect(glued.updates.map(\.installed) == ["2.0"])
        #expect(glued.updates.map(\.available) == ["2.0.1"])
        #expect(glued.updates.map(\.how) == [.brew])
        let template = report("1.0", "1", recorded: "3.1", available: "3.2", autoUpdates: false)
        #expect(template.updates.map(\.installed) == ["3.1"], "the version Homebrew installed, not the app's placeholder")
        let rebuilt = report("1.2", "12", recorded: "1.2,340", available: "1.2,345", autoUpdates: false)
        #expect(rebuilt.updates.map(\.installed) == ["1.2,340"])
        #expect(rebuilt.updates.map(\.available) == ["1.2,345"])

        let moved = report("2.0", "7", recorded: "1.9", available: "2.0.1", autoUpdates: true)
        #expect(moved.updates == [], "it updated itself, so Homebrew's record is about another copy")
        #expect(moved.unchecked.map(\.reason) == [.versionsDiffer])
        #expect(report("2.0", "7", recorded: "2.0", available: "2.0.1", autoUpdates: true, store: true).updates == [])
        #expect(report("2.0.1", "8", recorded: "2.0", available: "2.0.1", autoUpdates: true).upToDate.count == 1)
    }

    /// A driver's cleanup list can name an app Homebrew never installed.
    @Test func aLeftoverMentionNeverOffersAHomebrewUpdate() {
        let app = AppBundle(
            path: "/Applications/Mixer.app", name: "Mixer", bundleID: "com.example.mixer",
            versions: BundleVersions(short: "3.1", build: "31"), fromAppStore: false)
        let artifacts: [Any] = [["zap": [["trash": "~/Library/Preferences/com.example.mixer.plist"]]]]
        let cask = InstalledCask(
            token: "mixer-driver", tap: "homebrew/cask", version: "3.1", identity: CaskIdentity(artifacts: artifacts), linkedApps: [])
        let outdated = OutdatedPackage(name: "mixer-driver", installed: "3.1", available: "3.9", pinned: false)
        let report = AppUpdates.report(apps: [app], casks: [cask], outdated: .success([outdated]), catalog: .success([]))
        #expect(
            report
                == AppUpdateReport(
                    unchecked: [.init(app: "Mixer", path: app.path, reason: .ambiguous)], otherCasks: [outdated], toolCasks: []))
    }

    @Test func anOldCatalogIsSaid() async throws {
        let mac = try FakeMac()
        defer { mac.cleanUp() }
        try mac.app("Slack", "com.tinyspeck.slackmacgap", "4.52.171")
        struct Offline: Error {}
        let clock = Clock()
        var updates = try mac.updates()
        updates.cache = APICache(
            dir: mac.root.appendingPathComponent("api"),
            fetcher: FakeFetcher([.success(.fresh(try fixture("updates-cask.json"), etag: nil)), .failure(Offline())]),
            now: { clock.date })
        #expect(try await updates.check().problems == [])
        clock.date += 60
        #expect(try await updates.check().problems == [], "a fresh copy is not a problem")
        clock.date += 7 * 86400
        let old = try await updates.check()
        #expect(old.updates.map(\.app) == ["Slack"], "the saved copy still answers")
        #expect(old.problems.count == 1)
        #expect(old.problems.first?.contains("saved copy from 2027-01-15") == true, "\(old.problems)")
    }

    @Test func aFailedSourceIsSaidAndNeverReadsAsUpToDate() async throws {
        let mac = try FakeMac()
        defer { mac.cleanUp() }
        try mac.cask("figma", "126.9.13", app: mac.app("Figma", "com.figma.Desktop", "126.11.11"))
        try mac.app("Slack", "com.tinyspeck.slackmacgap", "4.52.171")
        try Data().write(to: mac.root.appendingPathComponent("broken"))

        let noBrew = try await mac.updates().check()
        #expect(noBrew.updates.map(\.app) == ["Slack"], "the catalog still answers")
        #expect(noBrew.unchecked.map(\.app) == ["Figma"])
        #expect(noBrew.unchecked.map(\.reason) == [.sourceFailed])
        #expect(noBrew.problems.count == 1)

        try FileManager.default.removeItem(at: mac.root.appendingPathComponent("broken"))
        try FileManager.default.removeItem(at: mac.root.appendingPathComponent("api"))
        let noCatalog = try await mac.updates(catalog: Data("<html>Sign in to Wi-Fi</html>".utf8)).check()
        #expect(noCatalog.updates.map(\.app) == ["Figma"], "Homebrew still answers")
        #expect(noCatalog.unchecked.map(\.app) == ["Slack"])
        #expect(noCatalog.upToDate == [])
        #expect(noCatalog.problems.count == 1)
    }
}

// MARK: - Running updates

@Suite struct AppUpdaterTests {
    @Test func updatesThroughTheSharedQueueAndSaysWhatDidNotWork() async throws {
        let mac = try FakeMac()
        defer { mac.cleanUp() }
        for (name, token) in [
            ("Figma", "figma"), ("Google Chrome", "google-chrome"), ("Slack", "slack"), ("Zoom", "zoom"), ("Aerial", "aerial"),
            ("Lost", "lost"),
        ] {
            try mac.cask(token, "1.0", app: mac.app(name, "com.example." + token, "1.0"))
        }
        try mac.plist("com.figma.Desktop", "126.12.8", nil).write(to: mac.root.appendingPathComponent("figma-new.plist"))
        let log = EventLog()
        try await mac.updater().update([
            mac.update("Figma", token: "figma"), mac.update("Google Chrome", token: "google-chrome"), mac.update("Slack", token: "slack"),
            mac.update("Zoom", token: "zoom"), mac.update("Aerial", token: "aerial"), mac.update("Lost", token: "lost"),
        ]) { log.add($0) }

        #expect(
            mac.calls() == [
                "fetch --cask figma", "upgrade --cask figma", "fetch --cask google-chrome", "upgrade --cask google-chrome",
                "fetch --cask slack", "fetch --cask zoom", "upgrade --cask zoom", "fetch --cask aerial", "upgrade --cask aerial",
                "fetch --cask lost", "upgrade --cask lost",
            ], "downloaded first, and never upgraded after a failed download")
        #expect(log.output("figma").filter { $0.hasPrefix("==>") } == ["==> Downloading figma", "==> Upgrading figma"])
        #expect(log.finished("figma")! == (true, nil))
        #expect(log.finished("google-chrome")! == (false, "Homebrew finished, but Google Chrome is still version 1.0."))
        #expect(log.finished("slack")! == (false, "Download failed"))
        #expect(log.finished("zoom")! == (true, "Updated. Zoom still calls itself version 1.0."), "brew said it upgraded")
        #expect(log.finished("aerial")! == (false, "aerial: It seems there is already an App"))
        #expect(
            log.finished("lost")! == (false, "Lost is no longer at \(mac.apps)/Lost.app. Look in Homebrew's Caskroom backup."),
            "an app that is gone is never reported as updated")

        let read = { try String(contentsOf: mac.root.appendingPathComponent($0), encoding: .utf8) }
        let (fetch, upgrade) = (try read("fetch-env.txt"), try read("upgrade-env.txt"))
        for line in ["HOMEBREW_NO_UPGRADE_QUIT_CASKS=1", "HOMEBREW_NO_INSTALL_CLEANUP=1", "HOMEBREW_NO_ASK=1"] {
            #expect(upgrade.contains(line + "\n"))
        }
        #expect(upgrade.contains("SUDO_ASKPASS="), "asks for the password like an install")
        #expect(fetch.contains("HOMEBREW_FORCE_API_AUTO_UPDATE=1\n"))
        #expect(!upgrade.contains("HOMEBREW_FORCE_API_AUTO_UPDATE"), "upgrades to the version it downloaded")
    }

    @Test func onlyInstalledCasksOfHomebrewsOwnAreUpdated() async throws {
        let mac = try FakeMac()
        defer { mac.cleanUp() }
        try mac.cask("aside", "1.0")
        let log = EventLog()
        let tokens = ["aside", "slack", "--force", "acme/tools/widget", ".metadata"]
        try await mac.updater().update(tokens.map { mac.update($0, token: $0, how: $0 == "aside" ? .openApp : .brew) }) { log.add($0) }
        #expect(mac.calls() == [])
        for t in tokens { #expect(log.finished(t)?.ok == false, "\(t)") }
        #expect(log.finished("aside")?.message == "Homebrew does not manage this copy of aside. Open it to update it.")
        #expect(log.finished("slack")?.message == "Homebrew has no installed app called slack.")
        #expect(throws: UpdateRefused.self) { try mac.updater().command(for: mac.update("Slack", token: "slack")) }
    }

    /// A command-line tool is updated as a formula, and only one Homebrew has in its Cellar; a cask tool as a cask.
    @Test func toolsAreUpdatedAsFormulaeOrCasksAndOnlyWhenInstalled() async throws {
        let mac = try FakeMac()
        defer { mac.cleanUp() }
        try FileManager.default.createDirectory(at: mac.root.appendingPathComponent("Cellar/bat/0.25.0"), withIntermediateDirectories: true)
        try mac.cask("claude-code", "2.0.14")
        func tool(_ name: String, _ kind: AppUpdate.Tool) -> AppUpdate {
            .tool(OutdatedPackage(name: name, installed: "1", available: "2", pinned: false), kind)
        }
        let log = EventLog()
        try await mac.updater().update([
            tool("bat", .formula), tool("atuin", .formula), tool("--force", .formula), tool("claude-code", .cask),
        ]) {
            log.add($0)
        }
        let calls = mac.calls()
        #expect(calls.contains("fetch --formula bat") && calls.contains("upgrade --formula bat"))
        #expect(calls.contains("fetch --cask claude-code") && calls.contains("upgrade --cask claude-code"))
        #expect(!calls.contains { $0.contains("atuin") || $0.contains("--force") }, "never installs a tool that is not there")
        #expect(log.finished("formula:atuin")?.message == "Homebrew has no installed tool called atuin.")
        #expect(log.finished("formula:--force")?.ok == false)
        #expect(log.finished("formula:bat")?.ok == true && log.finished("claude-code")?.ok == true)
        #expect(try mac.updater().command(for: tool("bat", .formula)).contains("upgrade --formula bat"))
    }

    /// Held to casks only, as `clm` holds it, a command-line tool is refused whole: an installed one too, and before
    /// brew is asked anything.
    @Test func heldToCasksAToolIsNeverUpdated() async throws {
        let mac = try FakeMac()
        defer { mac.cleanUp() }
        try FileManager.default.createDirectory(at: mac.root.appendingPathComponent("Cellar/bat/0.25.0"), withIntermediateDirectories: true)
        let bat = AppUpdate.tool(OutdatedPackage(name: "bat", installed: "1", available: "2", pinned: false), .formula)
        var updater = mac.updater()
        #expect(updater.whyNot(bat) == nil, "the app may update a tool the user picked")
        updater.caskOnly = true
        #expect(updater.whyNot(bat) == CaskOnly.toolLine)
        #expect(throws: UpdateRefused(reason: CaskOnly.toolLine)) { try updater.command(for: bat) }
        let log = EventLog()
        try await updater.update([bat]) { log.add($0) }
        #expect(log.finished("formula:bat")! == (false, CaskOnly.toolLine))
        #expect(mac.calls() == [])
        // The queue refuses one on its own too, whatever the job says of itself.
        let queue = BrewQueue(
            runner: BrewRunner(brew: mac.homebrew.brew, environment: ["HOME": mac.root.path]), caskOnly: CaskOnly(homebrew: mac.homebrew))
        try await queue.run([BrewJob(token: "bat", action: .update, formula: true, refusal: { nil })]) { log.add($0) }
        #expect(log.finished("formula:bat")! == (false, CaskOnly.toolLine))
        #expect(mac.calls() == [])
    }

    @Test func anOpenAppIsReportedAndLeftAlone() async throws {
        let mac = try FakeMac()
        defer { mac.cleanUp() }
        let path = try mac.app("Figma", "com.figma.Desktop", "126.11.11")
        try mac.cask("figma", "126.9.13", app: path)
        let log = EventLog()
        try await mac.updater(isRunning: { $0 == path }).update([mac.update("Figma", token: "figma")]) { log.add($0) }
        #expect(mac.calls() == [])
        #expect(log.finished("figma")! == (false, "Figma is open. Quit it first, then update it."))
    }

    @Test func anAppOpenedDuringTheDownloadIsNotReplaced() async throws {
        let mac = try FakeMac()
        defer { mac.cleanUp() }
        try mac.cask("figma", "126.9.13", app: mac.app("Figma", "com.figma.Desktop", "126.11.11"))
        try mac.hold("fetch")
        let log = EventLog()
        let opened = mac.root.appendingPathComponent("opened").path
        let updater = mac.updater(isRunning: { _ in FileManager.default.fileExists(atPath: opened) })
        let task = Task { try await updater.update([mac.update("Figma", token: "figma")]) { log.add($0) } }
        try await eventually { log.output("figma").contains("==> Downloading figma") }
        try Data().write(to: URL(fileURLWithPath: opened))
        try mac.release("fetch")
        try await task.value
        #expect(mac.calls() == ["fetch --cask figma"])
        #expect(log.finished("figma")! == (false, "Figma is open. Quit it first, then update it."))
    }

    @Test func onlyTheAppsOwnProgramCountsAsOpen() throws {
        let app = "/Applications/Dropbox.app"
        #expect(RunningApps.isRunning(app, executables: [app + "/Contents/MacOS/Dropbox"]))
        #expect(!RunningApps.isRunning(app, executables: [app + "/Contents/PlugIns/garcon.appex/Contents/MacOS/garcon"]))
        #expect(!RunningApps.isRunning(app, executables: ["/Applications/Dropbox.app.old/Contents/MacOS/Dropbox"]))
        // The process list is real: this test's own program is in it.
        var buffer = [UInt8](repeating: 0, count: 4096)
        let length = proc_pidpath(getpid(), &buffer, UInt32(buffer.count))
        try #require(length > 0)
        #expect(RunningApps.executables().contains(String(decoding: buffer.prefix(Int(length)), as: UTF8.self)))
    }

    @Test func stoppingADownloadStopsAtOnce() async throws {
        let mac = try FakeMac()
        defer { mac.cleanUp() }
        for t in ["figma", "zoom"] { try mac.cask(t, "1.0") }
        try mac.hold("fetch")
        let log = EventLog()
        var updater = mac.updater()
        updater.stopGrace = .milliseconds(200)
        let updates = [mac.update("Figma", token: "figma"), mac.update("Zoom", token: "zoom")]
        let task = Task { [updater] in try await updater.update(updates) { log.add($0) } }
        try await eventually { log.output("figma").contains("==> Downloading figma") }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(log.finished("figma")! == (false, "Stopped."))
        #expect(mac.calls() == ["fetch --cask figma"])
    }

    /// brew has moved the old app away at this point and does not put it back when interrupted.
    @Test func stoppingWhileAnAppIsReplacedFinishesItFirst() async throws {
        let mac = try FakeMac()
        defer { mac.cleanUp() }
        let path = try mac.app("Figma", "com.figma.Desktop", "126.11.11")
        try mac.cask("figma", "126.9.13", app: path)
        try mac.cask("zoom", "1.0")
        try mac.plist("com.figma.Desktop", "126.12.8", nil).write(to: mac.root.appendingPathComponent("figma-new.plist"))
        try mac.hold("upgrade")
        let log = EventLog()
        var updater = mac.updater()
        updater.stopGrace = .milliseconds(50)
        let updates = [mac.update("Figma", token: "figma"), mac.update("Zoom", token: "zoom")]
        let task = Task { [updater] in try await updater.update(updates) { log.add($0) } }
        let movedOut = mac.root.appendingPathComponent("moved-out").path
        try await eventually { FileManager.default.fileExists(atPath: movedOut) }
        task.cancel()
        // The cancel reached the queue, and it chose to finish. No event says "brew was not signalled", so the window
        // below is longer than every stop signal together (3 x stopGrace), and starts only once the cancel was seen.
        try await eventually { log.output("figma").last == AppUpdater.finishingLine(for: "Figma") }
        try await Task.sleep(for: .milliseconds(400))
        #expect(log.finished("figma") == nil)
        #expect(log.output("figma").last == AppUpdater.finishingLine(for: "Figma"), "brew said nothing more: still held")
        try mac.release("upgrade")
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(AppBundle.read(path)?.versions.short == "126.12.8", "the app is back, and new")
        #expect(log.finished("figma")! == (true, nil))
        #expect(mac.calls() == ["fetch --cask figma", "upgrade --cask figma"], "nothing after it")
    }

    @Test func dryRunPrintsTheExactCommandsAndRunsNothing() throws {
        let mac = try FakeMac()
        defer { mac.cleanUp() }
        try mac.cask("figma", "1.0")
        try mac.cask("slack", "1.0")
        let lines = try mac.updater().command(for: mac.update("Figma", token: "figma")).components(separatedBy: " && ")
        #expect(lines.count == 2)
        #expect(lines.first?.hasSuffix(" \(mac.homebrew.brew.path) fetch --cask figma") == true)
        #expect(lines.last?.hasSuffix(" \(mac.homebrew.brew.path) upgrade --cask figma") == true)
        #expect(lines.last?.contains("HOMEBREW_NO_UPGRADE_QUIT_CASKS=1 ") == true)
        #expect(throws: UpdateRefused.self) { try mac.updater().command(for: mac.update("Slack", token: "slack", how: .openApp)) }
        #expect(mac.calls() == [])
    }
}

// MARK: - Homebrew itself

@Suite struct HomebrewUpkeepTests {
    @Test func readsTheRecordedState() async throws {
        let mac = try FakeMac()
        defer { mac.cleanUp() }
        let h = try await HomebrewUpkeep.read(mac.homebrew, baseEnvironment: ["HOME": mac.root.path])
        #expect(h.version == "7.0.20-18-g747e68a")
        #expect(h.prefix == mac.root.path)
        #expect(h.formulae == 4)
        #expect(h.casks == 3)
        #expect(h.outdatedFormulae.map(\.name) == ["git", "node", "openssl@4"])
        #expect(h.outdatedFormulae.first == OutdatedPackage(name: "git", installed: "2.56.0_2", available: "2.56.1", pinned: false))
        #expect(h.cleanupBytes == 1_900_000_000)
        #expect(
            h.retired == [
                .init(
                    name: "icu4c@78", isCask: false, state: .deprecated, date: "2026-10-30", disabledOn: "2027-10-30",
                    reason: "versioned_formula"),
                .init(
                    name: "pine", isCask: true, state: .disabled, date: "2026-09-01", disabledOn: "2026-09-01",
                    reason: "fails_gatekeeper_check"),
            ])
        // Nothing but reads, and `cleanup` only with its dry-run flag.
        #expect(
            Set(mac.calls()) == ["--version", "info --json=v2 --installed", "outdated --formula --json=v2", "cleanup -n"])
    }

    @Test func cleanupSizes() {
        func parse(_ s: String) -> UInt64? { HomebrewUpkeep.parseCleanup(Data(s.utf8)) }
        #expect(parse("==> This operation would free approximately 66.4MB of disk space.\n") == 66_400_000)
        #expect(parse("==> This operation would free approximately 512B of disk space.\n") == 512)
        #expect(parse("") == 0, "nothing to clean")
        #expect(parse("Would remove: /opt/homebrew/Cellar/x/1\n") == nil, "something to clean, size unknown")
    }
}

@Test func aCaskIsCommandLineOnlyWhenItPutsNoAppOrInstallerOnTheMac() {
    let binaries: [Any] = [["binary": ["adb"]], ["binary": ["fastboot"]], ["manpage": ["adb.1"]]]
    #expect(CaskIdentity(artifacts: binaries).commandLineOnly)
    #expect(
        CaskIdentity(artifacts: [["binary": ["claude"]], ["zap": [["trash": "~/.claude.json"]]]]).commandLineOnly,
        "zap runs only on uninstall")
    #expect(!CaskIdentity(artifacts: binaries + [["app": ["Tool.app"]]]).commandLineOnly)
    #expect(!CaskIdentity(artifacts: [["pkg": ["java.pkg"]], ["binary": ["java"]]]).commandLineOnly)
    #expect(!CaskIdentity(artifacts: [["uninstall": [["quit": "com.x.app"]]], ["binary": ["x"]]]).commandLineOnly)
    #expect(!CaskIdentity(artifacts: [["manpage": ["x.1"]]]).commandLineOnly, "no binary, nothing to run")
    #expect(!CaskIdentity(artifacts: []).commandLineOnly)
}

// MARK: - Counting

@Test func onlyWhatHomebrewUpdatesIsCountedAndTheRestNamesItsKeeper() {
    func update(
        _ token: String, _ path: String, how: AppUpdate.How, source: AppUpdate.Source = .homebrew, note: String? = nil,
        keeper: AppUpdate.Keeper? = nil
    ) -> AppUpdate {
        AppUpdate(
            app: token, bundleID: "", path: path, installed: "1", available: "2", source: source, how: how, token: token,
            note: note, keeper: keeper)
    }
    let report = AppUpdateReport(updates: [
        update("zed", "/Applications/Zed.app", how: .brew), update("zed", "/Users/x/Applications/Zed.app", how: .brew),
        update("figma", "/Applications/Figma.app", how: .openApp, keeper: .itself),
        update("pages", "/Applications/Pages.app", how: .openApp, source: .appStore),
        update("tool", "/Applications/Tool.app", how: .openApp, source: .catalog, note: "download it"),
    ])
    #expect(report.brewUpdates.count == 2 && AppUpdateReport.casks(report.brewUpdates) == 1, "two copies are one update")
    #expect(report.elsewhere.map(\.updatedBy) == [.itself, .appStore, .website])
    var twice = report
    twice.updates.append(update("figma", "/Users/x/Applications/Figma.app", how: .openApp, keeper: .itself))
    #expect(twice.elsewhere.count == 4 && AppUpdateReport.casks(twice.elsewhere) == 3, "apps elsewhere count once too")
    #expect(report.brewUpdates.allSatisfy { $0.updatedBy == nil })
}

@Test func theAskSummarySplitsAppsToolsAndProblems() {
    let report = AppUpdateReport(
        updates: [
            AppUpdate(
                app: "Slack", bundleID: "", path: "/Applications/Slack.app", installed: "4.40", available: "4.41",
                source: .homebrew, how: .brew, token: "slack"),
            AppUpdate(
                app: "Zoom", bundleID: "", path: "/Applications/zoom.us.app", installed: "6.0", available: "6.1",
                source: .homebrew, how: .openApp, token: "zoom", keeper: .itself),
            AppUpdate.tool(OutdatedPackage(name: "ripgrep", installed: "14", available: "15", pinned: false), .formula),
        ],
        otherCasks: [OutdatedPackage(name: "java", installed: "21", available: "22", pinned: false)],
        formulae: [
            OutdatedPackage(name: "ripgrep", installed: "14", available: "15", pinned: false),
            OutdatedPackage(name: "fd", installed: "9", available: "10", pinned: false),
        ],
        problems: ["catalog stale"])
    let summary = report.updatesSummary
    #expect(summary.brew == [UpdateLine(name: "Slack", installed: "4.40", available: "4.41")])
    #expect(summary.elsewhere.map(\.name) == ["Zoom"])
    #expect(summary.tools.map(\.name) == ["ripgrep", "fd", "java"], "each tool once: the update entries, then formulae, then other casks")
    #expect(summary.problems == ["catalog stale"])
}

@Test func homebrewNotUpdatedForAMonthIsNamed() throws {
    let now = Date()
    #expect(Homebrew.selfUpdateNote(lastUpdate: nil, now: now) == nil)
    #expect(Homebrew.selfUpdateNote(lastUpdate: now.addingTimeInterval(-29 * 86400), now: now) == nil)
    let note = try #require(Homebrew.selfUpdateNote(lastUpdate: now.addingTimeInterval(-45 * 86400), now: now))
    #expect(note.contains("45 days") && note.contains("brew update"))

    // Intel keeps the repository in `<prefix>/Homebrew`; Apple silicon in the prefix itself.
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let git = root.appendingPathComponent("Homebrew/.git")
    try FileManager.default.createDirectory(at: git, withIntermediateDirectories: true)
    let head = git.appendingPathComponent("FETCH_HEAD").path
    FileManager.default.createFile(atPath: head, contents: Data())
    let then = now.addingTimeInterval(-40 * 86400)
    try FileManager.default.setAttributes([.modificationDate: then], ofItemAtPath: head)
    let brew = Homebrew(brew: root.appendingPathComponent("bin/brew"))
    #expect(abs((brew.lastSelfUpdate()?.timeIntervalSince(then)) ?? 99) < 1)
}
