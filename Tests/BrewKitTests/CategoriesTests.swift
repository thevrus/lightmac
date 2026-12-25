import CleanKit
import Foundation
import Testing

@testable import BrewKit

@Test func theShippedCategoriesAreValid() throws {
    let file = try Categories.load(#require(Categories.defaultURL()))
    #expect(file.categories.count > 10)
    #expect(Set(file.categories.map(\.id)).count == file.categories.count)
    for category in file.categories {
        #expect(!category.title.isEmpty && !category.all.isEmpty)
        #expect(Set(category.all).count == category.all.count, "\(category.id) names an app twice")
        #expect(category.all.allSatisfy { CaskToken.isValid($0) }, "\(category.id) has a name Homebrew cannot have")
    }
    // An app is one thing first.
    let first = file.categories.flatMap(\.tokens)
    #expect(Set(first).count == first.count)
    #expect(file.byToken["firefox"] == "browsers" && file.byToken["steam"] == "games")
}

@Test func theOldestMacOSIsReadAndAnythingElseIsLeftOut() throws {
    let rows = """
        [{"token": "a", "depends_on": {"macos": {">=": ["12"]}}},
         {"token": "b", "depends_on": {"macos": {}}},
         {"token": "c", "depends_on": {"macos": null}},
         {"token": "d", "depends_on": {"macos": {"==": ["13", "14"]}, "arch": [{"type": "arm", "bits": 64}]}},
         {"token": "e", "depends_on": {"macos": ">= 12"}},
         {"token": "f"}]
        """
    let casks = try CaskCatalog.parseCasks(Data(rows.utf8))
    #expect(casks.map(\.minimumMacOS) == ["12", nil, nil, nil, nil, nil])
}

@Test func marksAroundNamesAreDroppedFromDescriptions() {
    #expect(CaskCatalog.plain("Launcher for *Epic Games* games") == "Launcher for Epic Games games")
    #expect(CaskCatalog.plain("Tools for *nix") == "Tools for *nix")
}

// MARK: - Apps on this Mac that Homebrew did not install

/// A pretend Mac: an Applications folder and a Homebrew, both in a temporary folder.
private struct Mac {
    let root: URL
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("clm-outside-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("brew/Caskroom"), withIntermediateDirectories: true)
    }

    func app(_ name: String, id: String, in folder: String = "Applications") throws {
        let contents = root.appendingPathComponent("\(folder)/\(name)/Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id], format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
    }

    /// As Homebrew leaves it: the version's folder links to the app it moved.
    func brewed(_ token: String, _ name: String) throws {
        let version = root.appendingPathComponent("brew/Caskroom/\(token)/1.0")
        try FileManager.default.createDirectory(at: version, withIntermediateDirectories: true)
        let casks = root.appendingPathComponent("brew/Caskroom/\(token)/.metadata/1.0/20260101000000.000/Casks")
        try FileManager.default.createDirectory(at: casks, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: casks.appendingPathComponent("\(token).json"))
        try FileManager.default.createSymbolicLink(
            atPath: version.appendingPathComponent(name).path, withDestinationPath: path(name))
    }

    func path(_ name: String) -> String { root.appendingPathComponent("Applications/\(name)").path }

    func catalog() async throws -> [String: CatalogApp] {
        let casks = """
            [{"token": "t3-code", "version": "1", "artifacts": [{"app": ["T3 Code (Beta).app"], "target": "/Applications/T3 Code (Beta).app"},
              {"zap": [{"trash": ["~/Library/Caches/com.t3tools.t3code"]}]}]},
             {"token": "vessel", "version": "1", "artifacts": [{"app": ["Vessel.app"]}, {"uninstall": [{"quit": "com.vessel"}]}]},
             {"token": "vessel@canary", "version": "1",
              "artifacts": [{"app": ["Vessel Canary.app"]},
              {"zap": [{"trash": ["~/Library/Caches/com.vessel", "~/Library/Caches/com.vessel.canary"]}]}]},
             {"token": "vessel@beta", "version": "1",
              "artifacts": [{"app": ["Vessel Beta.app"]}, {"uninstall": [{"quit": "com.vessel.beta"}]}]},
             {"token": "t3-code@nightly", "version": "1",
              "artifacts": [{"app": ["T3 Code (Nightly).app"], "target": "/Applications/T3 Code (Nightly).app"},
              {"zap": [{"trash": ["~/Library/Caches/com.t3tools.t3code"]}]}]},
             {"token": "renamed", "version": "1", "artifacts": [{"app": ["Studio.app", {"target": "Studio Beta.app"}]}]},
             {"token": "zoom", "version": "1",
              "artifacts": [{"pkg": ["zoom.pkg"]}, {"uninstall": [{"delete": ["/Applications/zoom.us.app", "/Library/Zoom"]}]}]},
             {"token": "spaceman", "version": "1",
              "artifacts": [{"app": ["Spaceman.app"]}, {"uninstall": [{"quit": "dev.jaysce.Spaceman"}]}]},
             {"token": "anomaly-spaceman", "version": "1",
              "artifacts": [{"app": ["Spaceman.app"]}, {"uninstall": [{"quit": "org.anomaly.Spaceman"}]}]},
             {"token": "iina", "version": "1", "artifacts": [{"app": ["IINA.app"]}]},
             {"token": "slack", "version": "1", "artifacts": [{"app": ["Slack.app"]}, {"uninstall": [{"quit": "com.tinyspeck.slackmacgap"}]}]},
             {"token": "notion", "version": "1", "artifacts": [{"app": ["Notion.app"]}]},
             {"token": "linear", "version": "1", "artifacts": [{"app": ["Linear.app"]}]},
             {"token": "monitorcontrol", "version": "1",
              "artifacts": [{"app": ["MonitorControl.app"]}, {"uninstall": [{"quit": "me.guillaumeb.MonitorControl"}]}]},
             {"token": "figma", "version": "1", "artifacts": [{"app": ["Figma.app"]}]},
             {"token": "iina@beta", "version": "1", "artifacts": [{"app": ["IINA.app"]}]}]
            """
        struct Saved: HTTPFetcher {
            var body: Data
            func fetch(_ url: URL, etag: String?) async throws -> FetchResult {
                .fresh(url == CaskCatalog.casksURL ? body : Data(#"{"items": []}"#.utf8), etag: nil)
            }
        }
        var installer = HomebrewInstaller(
            homebrew: Homebrew(brew: root.appendingPathComponent("brew/bin/brew")),
            cache: APICache(dir: root.appendingPathComponent("api"), fetcher: Saved(body: Data(casks.utf8))), groupsFile: nil)
        installer.appFolders = ["Applications", "Home"].map { root.appendingPathComponent($0).path }
        return Dictionary(uniqueKeysWithValues: try await installer.catalog().map { ($0.token, $0) })
    }
}

@Test func anAppPutThereByHandIsFoundByTheExactNameItsCaskInstalls() async throws {
    let mac = try Mac()
    defer { try? FileManager.default.removeItem(at: mac.root) }
    try mac.app("T3 Code (Nightly).app", id: "com.t3.nightly")
    try mac.app("Studio Beta.app", id: "com.studio")
    try mac.app("zoom.us.app", id: "us.zoom.xos")
    try mac.app("Spaceman.app", id: "dev.jaysce.Spaceman")
    let apps = try await mac.catalog()
    #expect(apps["t3-code@nightly"]?.outsidePath == mac.path("T3 Code (Nightly).app"))
    #expect(apps["t3-code@nightly"]?.installed == false && apps["t3-code@nightly"]?.isHere == true)
    #expect(apps["t3-code"]?.isHere == false, "another edition is another app")
    #expect(apps["renamed"]?.outsidePath == mac.path("Studio Beta.app"), "the name it gets, not the one it comes with")
    #expect(apps["zoom"]?.outsidePath == mac.path("zoom.us.app"), "put there by an installer")
    #expect(apps["spaceman"]?.isHere == true && apps["anomaly-spaceman"]?.isHere == false, "two apps of one name")
}

@Test func aBrowserWebAppOrAnyBundleOfTheSameNameIsNotTheApp() async throws {
    let mac = try Mac()
    defer { try? FileManager.default.removeItem(at: mac.root) }
    // What Chrome makes for a website, and a stray bundle in ~/Applications.
    try mac.app("Chrome Apps.localized/Slack.app", id: "com.google.Chrome.app.slackwebapp", in: "Home")
    try mac.app("Notion.app", id: "com.google.Chrome.app.notion", in: "Home")
    try mac.app("Linear.app", id: "com.example.linear-wrapper", in: "Home")
    // Arc's web app, even at the top of /Applications.
    try mac.app("Figma.app", id: "company.thebrowser.Browser.app.figma", in: "Applications")
    let apps = try await mac.catalog()
    #expect(apps["slack"]?.isHere == false && apps["notion"]?.isHere == false && apps["linear"]?.isHere == false)
    #expect(apps["figma"]?.isHere == false)

    // The real ones: Slack proven by its id, Linear (no ids in its cask) at the top of /Applications.
    try mac.app("Slack.app", id: "com.tinyspeck.slackmacgap", in: "Home")
    try mac.app("Linear.app", id: "com.linear", in: "Applications")
    let real = try await mac.catalog()
    #expect(real["slack"]?.outsidePath == mac.root.appendingPathComponent("Home/Slack.app").path)
    #expect(real["linear"]?.outsidePath == mac.path("Linear.app"))
}

@Test func anAppAtTheTopOfApplicationsCountsEvenWhenItsCaskListsAnOldId() async throws {
    let mac = try Mac()
    defer { try? FileManager.default.removeItem(at: mac.root) }
    try mac.app("MonitorControl.app", id: "app.monitorcontrol.MonitorControl", in: "Home")
    #expect(try await mac.catalog()["monitorcontrol"]?.isHere == false, "elsewhere, it needs the id")
    try mac.app("MonitorControl.app", id: "app.monitorcontrol.MonitorControl")
    #expect(try await mac.catalog()["monitorcontrol"]?.outsidePath == mac.path("MonitorControl.app"))
}

@Test func anAppHomebrewInstalledBelongsToThatCaskAlone() async throws {
    let mac = try Mac()
    defer { try? FileManager.default.removeItem(at: mac.root) }
    try mac.app("IINA.app", id: "com.colliderli.iina")
    try mac.brewed("iina", "IINA.app")
    let apps = try await mac.catalog()
    #expect(apps["iina"]?.installed == true && apps["iina"]?.outsidePath == nil)
    #expect(apps["iina@beta"]?.isHere == false)

    // Homebrew's record without the link it usually keeps.
    let room = mac.root.appendingPathComponent("brew/Caskroom/iina")
    try FileManager.default.removeItem(at: room.appendingPathComponent("1.0/IINA.app"))
    try FileManager.default.createDirectory(at: room.appendingPathComponent(".metadata"), withIntermediateDirectories: true)
    try Data(#"{"uninstall_artifacts": [{"app": ["IINA.app"]}]}"#.utf8)
        .write(to: room.appendingPathComponent(".metadata/INSTALL_RECEIPT.json"))
    let unlinked = try await mac.catalog()
    #expect(unlinked["iina"]?.installed == true && unlinked["iina@beta"]?.isHere == false)
}

@Test func anotherEditionOnThisMacIsNamedOnTheOneThatIsNot() async throws {
    let mac = try Mac()
    defer { try? FileManager.default.removeItem(at: mac.root) }
    try mac.app("T3 Code (Nightly).app", id: "com.t3tools.T3Code")
    try mac.app("Vessel Beta.app", id: "com.vessel.beta")
    let apps = try await mac.catalog()
    // The regular cask names the nightly's bundle id as its own: one app to macOS.
    #expect(
        apps["t3-code"]?.edition
            == OtherEdition(name: "T3 Code (Nightly)", path: mac.path("T3 Code (Nightly).app"), sameApp: true, fitsBeside: true))
    #expect(apps["t3-code"]?.isHere == false, "it is still not here")
    #expect(apps["t3-code@nightly"]?.edition == nil, "this one is")
    #expect(apps["vessel"]?.edition?.sameApp == false, "a beta with an id of its own is a separate app")
    #expect(apps["figma"]?.edition == nil && apps["iina"]?.edition == nil, "nothing of theirs is here")
}

@Test func aBetaWhoseLeftoversNameTheRegularAppIsStillAnAppOfItsOwn() async throws {
    let mac = try Mac()
    defer { try? FileManager.default.removeItem(at: mac.root) }
    // As Chrome's and Firefox's channels do: the canary's zap lists the regular app's id beside its own.
    try mac.app("Vessel.app", id: "com.vessel")
    let canary = try await mac.catalog()["vessel@canary"]
    #expect(canary?.edition?.name == "Vessel" && canary?.edition?.sameApp == false)
}

@Test func anEditionHomebrewInstalledUnderTheSameFileNameCannotBeJoined() async throws {
    let mac = try Mac()
    defer { try? FileManager.default.removeItem(at: mac.root) }
    try mac.app("IINA.app", id: "com.colliderli.iina")
    try mac.brewed("iina@beta", "IINA.app")
    let apps = try await mac.catalog()
    #expect(apps["iina@beta"]?.installed == true && apps["iina@beta"]?.edition == nil)
    #expect(apps["iina"]?.edition?.path == mac.path("IINA.app") && apps["iina"]?.edition?.fitsBeside == false)
}
