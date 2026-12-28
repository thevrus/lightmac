// Apps > Store, and the new-Mac first run that opens on it, against a recording installer. Nothing here runs Homebrew.
import AppKit
import BrewKit
import Foundation
import SwiftUI
import Testing

@testable import CleanKit
@testable import ClmApp

// MARK: - Apps > Store

/// Two small collections. `shared` is in both; `tool` is a command-line tool, not an app.
private func shelves() -> Collections {
    let json = """
        {"version": 1, "collections": [
          {"id": "one", "title": "One", "audience": "Everyone.", "featured": "alpha", "apps": [
            {"token": "alpha", "label": "openSource", "why": "First"},
            {"token": "shared", "label": "freemium", "why": "In both"},
            {"token": "tool", "kind": "formula", "label": "openSource", "why": "A command-line tool"}]},
          {"id": "two", "title": "Two", "audience": "People who write code.", "featured": "gamma", "apps": [
            {"token": "shared", "label": "freemium", "why": "In both"},
            {"token": "gamma", "label": "paid", "why": "Third"},
            {"token": "have-it", "label": "free", "why": "Already here"}]}]}
        """
    return try! JSONDecoder().decode(Collections.self, from: Data(json.utf8))
}

/// Records what it was asked to install. Knows the collection apps and one app outside them.
private final class RecordingInstaller: AppInstaller, @unchecked Sendable {
    let lock = NSLock()
    var asked: [[String]] = []
    var fails = false
    var facts: [String: (homepage: String, version: String)] = [:]
    /// Casks made for one chip only.
    var onlyOn: [String: CaskFacts.Chip] = [:]
    /// Downloads that go on until stopped, as BrewQueue ends a stopped one.
    var endless: Set<String> = []
    var homebrewInstalled: Bool { true }
    func catalog() async throws -> [CatalogApp] {
        if fails { throw CocoaError(.fileReadUnknown) }
        return [("alpha", false), ("shared", false), ("gamma", false), ("have-it", true), ("outside", false)].map {
            var app = CatalogApp(
                token: $0.0, name: $0.0.uppercased(), summary: "s", homepage: facts[$0.0]?.homepage ?? "", pricing: .free, installs30d: 0,
                installed: $0.1, version: facts[$0.0]?.version)
            if let chip = onlyOn[$0.0] { app.facts = CaskFacts(onlyOn: chip) }
            return app
        }
    }
    func groups() -> [AppGroup] { [] }
    func install(_ tokens: [String], events: @escaping @Sendable (InstallEvent) -> Void) async throws {
        lock.withLock { asked.append(tokens) }
        for t in tokens {
            events(.started(token: t))
            if endless.contains(t) {
                events(.output(token: t, line: "==> Fetching downloads for: \(t)"))
                events(.progress(token: t, fraction: 0.42))
                while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
                events(.finished(token: t, ok: false, message: "Stopped."))
                throw CancellationError()
            }
            events(.output(token: t, line: "==> Installing Cask \(t)"))
            events(.finished(token: t, ok: t != "gamma", message: t == "gamma" ? "no" : nil))
        }
    }
}

@MainActor private func store(_ installer: RecordingInstaller = RecordingInstaller()) async -> StoreModel {
    let model = StoreModel(services: .fakes(installer: installer, collections: shelves()))
    await model.load()
    return model
}

@MainActor @Test func storeShowsCollectionsWithTheirLineAndPriceAndMarksInstalled() async {
    let model = await store()
    #expect(model.shelves.map(\.title) == ["One", "Two"])
    #expect(model.shelves[0].audience == "Everyone.")
    // The command-line tool cannot be installed from here, so it is not offered.
    #expect(model.shelves[0].rows.map(\.token) == ["alpha", "shared"])
    let alpha = model.shelves[0].rows[0]
    #expect(alpha.name == "ALPHA" && alpha.why == "First" && alpha.price == "Open source" && alpha.featured)
    #expect(model.shelves[0].rows[1].price == "Free, paid extras")
    let have = model.shelves[1].rows[2]
    #expect(have.installed && model.action("have-it") != .get && model.isTicked(have))
    #expect(model.ticked.isEmpty && model.pickedTokens.isEmpty && !model.canInstall)
    #expect(model.installTitle == "Install")
}

@MainActor @Test func storeInstallsTheTickedAppsInScreenOrderEachOnce() async {
    let installer = RecordingInstaller()
    let model = await store(installer)
    // Ticked out of order, across collections; an installed app cannot be ticked.
    model.set(model.shelves[1].rows[1], ticked: true)  // gamma
    model.set(model.shelves[1].rows[0], ticked: true)  // shared, also in "One"
    model.set(model.shelves[0].rows[0], ticked: true)  // alpha
    model.set(model.shelves[1].rows[2], ticked: true)  // have-it: installed
    #expect(model.pickedTokens == ["alpha", "shared", "gamma"])
    #expect(model.pickedCount(in: model.shelves[0]) == 2 && model.pickedCount(in: model.shelves[1]) == 2)
    #expect(model.installTitle == "Install 3 Apps" && model.canInstall)
    #expect(installer.asked.isEmpty)

    await model.install()
    #expect(installer.asked == [["alpha", "shared", "gamma"]])
    #expect(model.queue == ["alpha", "shared", "gamma"])
    #expect(model.status["alpha"] == .done && model.status["gamma"] == .failed("no"))
    #expect(model.progressTitle == "Installed 2 apps, 1 failed")
    // Installed ones are marked and unticked; the failed one stays ticked.
    #expect(model.shelves[0].rows[0].installed && model.pickedTokens == ["gamma"])
}

@MainActor @Test func getInstallsOneAppAndThenOffersToOpenIt() async {
    let installer = RecordingInstaller()
    let model = await store(installer)
    model.appPath = { $0 == "alpha" ? "/Applications/Alpha.app" : nil }
    #expect(model.action("alpha") == .get && model.canGet("alpha"))
    await model.get("alpha")
    #expect(installer.asked == [["alpha"]])
    #expect(model.action("alpha") == .open("/Applications/Alpha.app"))
    // One Get shows its progress in place: no list over the window, and nothing else is chosen.
    #expect(!model.showProgress && model.ticked.isEmpty && !model.picking)
    // Installed, with no app to open.
    #expect(model.action("have-it") == .installed)
    // An installed app is never installed again.
    await model.get("alpha")
    #expect(installer.asked.count == 1)

    await model.get("gamma")
    #expect(model.problem("gamma") == "no" && model.action("gamma") == .get, "a failed app says why and can be tried again")
}

/// Holds its first install until it is let go, and says when two ever run at once.
private final class SlowInstaller: AppInstaller, @unchecked Sendable {
    private let lock = NSLock()
    private var running = 0
    private(set) var asked: [[String]] = []
    private(set) var overlapped = false
    private var held: CheckedContinuation<Void, Never>?
    var started: Bool { lock.withLock { held != nil } }
    var homebrewInstalled: Bool { true }
    func letGo() {
        lock.withLock {
            let h = held; held = nil; return h
        }?.resume()
    }
    func groups() -> [AppGroup] { [] }
    func catalog() async throws -> [CatalogApp] { [] }
    func install(_ tokens: [String], events: @escaping @Sendable (InstallEvent) -> Void) async throws {
        let first = lock.withLock {
            running += 1
            overlapped = overlapped || running > 1
            asked.append(tokens)
            return asked.count == 1
        }
        if first { await withCheckedContinuation { c in lock.withLock { held = c } } }
        for t in tokens { events(.finished(token: t, ok: true, message: nil)) }
        lock.withLock { running -= 1 }
    }
}

@MainActor @Test func aSecondGetWaitsForTheFirst() async {
    let installer = SlowInstaller()
    let model = StoreModel(services: .fakes(installer: installer, collections: shelves()))
    await model.load()
    let first = Task { await model.get("alpha") }
    while !installer.started { await Task.yield() }
    await model.get("gamma")
    #expect(model.action("gamma") == .waiting && installer.asked == [["alpha"]])
    await model.get("gamma")  // A second press on the same app asks for nothing more.
    installer.letGo()
    await first.value
    #expect(installer.asked == [["alpha"], ["gamma"]] && !installer.overlapped && !model.installing)
    #expect(model.action("gamma") != .get)
}

@MainActor @Test func searchLooksThroughTheWholeListAndPutsNamesFirst() async {
    let model = await store()
    model.search = "outside"
    #expect(model.results.map(\.token) == ["outside"], "an app no collection holds is found too")
    model.search = "  ALPHA "
    #expect(model.results.map(\.token) == ["alpha"] && model.results[0].why == "First", "our own line, not Homebrew’s")
    model.search = "a"
    #expect(model.results.first?.token == "alpha", "a name that starts with it comes before one that only has it")
    model.search = "alpha nothing-like-it"
    #expect(model.results.isEmpty)
    model.search = " "
    #expect(model.results.isEmpty)
    #expect(model.ticked.isEmpty && !model.installing)
}

@MainActor @Test func anAppsPageHoldsOnlyWhatIsKnown() async throws {
    let installer = RecordingInstaller()
    installer.facts = ["alpha": ("https://alpha.example", "1.2,345"), "gamma": ("file:///etc/passwd", "latest")]
    let model = await store(installer)
    let alpha = try #require(model.about("alpha"))
    #expect(alpha.version == "1.2" && alpha.website?.host() == "alpha.example" && alpha.shelves.map(\.title) == ["One"])
    let gamma = try #require(model.about("gamma"))
    #expect(gamma.version == nil && gamma.website == nil, "\"latest\" is no version, and only web pages open")
    #expect(model.about("never-heard-of-it") == nil)
}

@MainActor @Test func anAppTickedInSearchIsInstalledWithTheRest() async throws {
    let installer = RecordingInstaller()
    let model = await store(installer)
    model.selecting = true
    model.search = "outside"
    model.set(try #require(model.results.first), ticked: true)
    #expect(model.pickedTokens == ["outside"] && model.installTitle == "Install 1 App")
    model.set(model.shelves[0].rows[0], ticked: true)
    await model.install()
    #expect(installer.asked == [["alpha", "outside"]])
}

@MainActor @Test func cancellingAChoiceInstallsNothing() async {
    let installer = RecordingInstaller()
    let model = await store(installer)
    model.selecting = true
    model.set(model.shelves[0].rows[0], ticked: true)
    model.stopPicking()
    #expect(!model.picking && model.pickedTokens.isEmpty && installer.asked.isEmpty)
}

@MainActor @Test func theSidebarRowOfThePlaceYouAreInGoesToItsFirstPage() {
    let app = AppModel(services: .fakes())
    app.go(.install)
    app.open(.store(.collection("one")))
    app.open(.store(.app("alpha")))
    app.store.search = "alpha"
    app.choose(.apps)
    #expect(app.spot == Spot(place: .tab(.uninstall)) && app.storePath.isEmpty && app.store.search.isEmpty)

    app.go(.clean)
    app.open(.page(.history))
    #expect(app.spot.route == [.page(.history)])
    app.choose(Spot(place: .tab(.uninstall)))
    #expect(app.spot == Spot(place: .tab(.uninstall)))
}

@MainActor @Test func anAppShowsItsOwnIconThenOursThenItsLetter() {
    func source(_ path: String?, _ token: String?, _ name: String) -> AppIcons.Source {
        AppIcons.source(
            path: path, token: token, name: name, hasIcon: { $0 == "/Applications/Zed.app" },
            ships: { ["zed", "visual-studio-code"].contains($0) })
    }
    #expect(source("/Applications/Zed.app", "zed", "Zed") == .own("/Applications/Zed.app"))
    #expect(source("/Applications/Gone/Zed.app", "zed", "Zed") == .shipped("zed"), "a path with no app there is not an icon")
    #expect(source(nil, nil, "Visual Studio Code") == .shipped("visual-studio-code"))
    #expect(source("/Applications/My Tool.app", "my-tool", "My Tool") == .letter, "never macOS’s blank placeholder")
}

/// The command line of an app or maker we ship an icon for wears that icon; one under its own name still comes first.
@Test func aCommandLineCaskWearsItsAppsIcon() {
    func source(_ token: String, _ name: String, ships: Set<String>) -> AppIcons.Source {
        AppIcons.source(path: nil, token: token, name: name, hasIcon: { _ in false }, ships: ships.contains)
    }
    #expect(source("codex", "Codex", ships: ["chatgpt"]) == .shipped("chatgpt"))
    #expect(source("claude-code", "Claude Code", ships: ["claude"]) == .shipped("claude"))
    #expect(source("claude-code@latest", "Claude Code", ships: ["claude"]) == .shipped("claude"), "another edition too")
    #expect(source("antigravity-cli", "Google Antigravity CLI", ships: ["antigravity"]) == .shipped("antigravity"))
    #expect(source("codex", "Codex", ships: ["chatgpt", "codex"]) == .shipped("codex"))
}

/// Over the catalog as shipped: every borrowed icon is really there, and no app in the Store is a blank grid.
@Test func noAppInTheCatalogShowsTheBlankGrid() throws {
    let categories = try Categories.load(#require(Categories.defaultURL()))
    let groups = try #require(GroupsFile.defaultURL())
    let icons = groups.deletingLastPathComponent().appendingPathComponent("icons")
    for (token, icon) in AppIcons.looksLike {
        #expect(FileManager.default.fileExists(atPath: icons.appendingPathComponent("\(icon).heic").path), "\(token) borrows \(icon)")
    }
    let tokens = Set(categories.categories.flatMap(\.all)).union(try GroupsFile.load(groups).groups.flatMap(\.apps).map(\.token))
    #expect(tokens.count > 4000)
    let blank = tokens.filter {
        if case .generic = AppIcons.resolveSync(path: nil, token: $0, name: StoreModel.name(from: $0), tool: false) { true } else { false }
    }
    #expect(blank.isEmpty, "blank: \(blank.sorted())")
}

/// A square to the edge gets a Mac icon's margin and corners; an icon with a shape of its own is not touched.
@Test func onlyAFullSquareIconIsReshaped() throws {
    func icon(_ token: String) throws -> CGImage {
        let url = try #require(GroupsFile.defaultURL()).deletingLastPathComponent().appendingPathComponent("icons/\(token).heic")
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }
    for token in ["android-platform-tools", "vagrant", "eobcanka"] {
        let before = try icon(token), after = SquareIcons.shaped(before)
        #expect(after !== before && after.width == before.width && !SquareIcons.isFullSquare(after), "\(token)")
    }
    // A Mac tile, a round one, a tile that fills its file, and a free shape.
    for token in ["visual-studio-code", "docker-desktop", "steam", "rekordbox", "openchrom", "snowflake-snowsql"] {
        let before = try icon(token)
        #expect(SquareIcons.shaped(before) === before, "\(token)")
    }
}

@MainActor @Test func storePagesAreStepsOfBack() {
    let app = AppModel(services: .fakes())
    app.spot = Spot(place: .tab(.install))
    app.open(.store(.collection("one")))
    app.open(.store(.app("alpha")))
    let deep = app.spot
    #expect(deep == Spot(place: .tab(.install), route: [.store(.collection("one")), .store(.app("alpha"))]))
    app.spot = Spot(place: .tab(.uninstall))
    #expect(app.spot.route.isEmpty && app.storePath.isEmpty)
    app.spot = deep
    #expect(app.storePath == [.collection("one"), .app("alpha")])
}

@MainActor @Test func storeWorksWhenHomebrewsListCannotBeRead() async {
    let installer = RecordingInstaller()
    installer.fails = true
    let model = await store(installer)
    #expect(model.shelves[0].rows[0].name == "Alpha")
    #expect(model.shelves.flatMap(\.rows).allSatisfy { !$0.installed })
    // No download counts: nothing is called most downloaded.
    #expect(!model.ranked)
    #expect(model.footerLine.contains("Couldn’t read"))
}

// MARK: - New Mac first run

@Test func firstRunIsOnlyForANewMacWithFewAppsAndOnlyOnce() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func facts(daysAgo: Double?, apps: Int) -> NewMacFacts {
        NewMacFacts(setupDate: daysAgo.map { now.addingTimeInterval(-$0 * 86_400) }, appCount: apps)
    }
    #expect(FirstRun.offersStore(facts(daysAgo: 0.1, apps: 0), now: now, decided: false))
    #expect(FirstRun.offersStore(facts(daysAgo: 7, apps: 5), now: now, decided: false))
    // Not new any more, or already full of apps.
    #expect(!FirstRun.offersStore(facts(daysAgo: 8, apps: 0), now: now, decided: false))
    #expect(!FirstRun.offersStore(facts(daysAgo: 1, apps: 6), now: now, decided: false))
    // The user chose once: never again.
    #expect(!FirstRun.offersStore(facts(daysAgo: 1, apps: 0), now: now, decided: true))
    // An unknown or impossible setup date is not a new Mac.
    #expect(!FirstRun.offersStore(facts(daysAgo: nil, apps: 0), now: now, decided: false))
    #expect(!FirstRun.offersStore(facts(daysAgo: -2, apps: 0), now: now, decided: false))
}

@MainActor @Test func aNewMacOpensOnPickYourAppsAndSkipEndsItForGood() async {
    let defaults = UserDefaults(suiteName: testSuite("clmfm-layout-first"))!
    let new = NewMacFacts(setupDate: Date().addingTimeInterval(-3600), appCount: 1)
    func launch() async -> AppModel {
        let services = Services.fakes(collections: shelves(), newMac: new)
        let app = AppModel(
            services: services, settings: AppSettings(defaults: defaults),
            helperSettings: HelperSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-layout-h"))!),
            helper: .fakes(services: services))
        app.watchesRealTrash = false
        await app.start()
        return app
    }
    let app = await launch()
    #expect(app.firstRun && app.tab == .install)
    // Nothing is ticked or installed for the user.
    await app.store.load()
    #expect(app.store.ticked.isEmpty && !app.store.installing)

    app.finishFirstRun(skipped: true)
    #expect(!app.firstRun && app.tab == .clean)
    // The next launch opens on Clean.
    let again = await launch()
    #expect(!again.firstRun && again.tab == .clean)
}

@MainActor @Test func installingEndsTheFirstRunAndAnOldMacIsNeverAsked() async {
    let installer = RecordingInstaller()
    let new = NewMacFacts(setupDate: Date().addingTimeInterval(-3600), appCount: 1)
    let app = layoutApp(.fakes(installer: installer, collections: shelves(), newMac: new))
    await app.start()
    #expect(app.firstRun)
    await app.store.load()
    app.store.set(app.store.shelves[0].rows[0], ticked: true)
    await app.store.install()
    #expect(installer.asked == [["alpha"]])
    // Installing is a choice: the title goes back and the user stays in Apps.
    #expect(!app.firstRun && app.settings.firstRunDecided && app.tab?.area == .apps)

    let old = layoutApp(.fakes(newMac: NewMacFacts(setupDate: Date().addingTimeInterval(-400 * 86_400), appCount: 1)))
    await old.start()
    #expect(!old.firstRun && old.tab == .clean && old.settings.firstRunDecided)
}

// MARK: - Apps > Store: categories and an app's page

/// `alpha` and `gamma` are apps of one category; `shared` is something else first and that too.
private let sorted = Categories(categories: [
    .init(id: "games", title: "Games", tokens: ["alpha", "gamma", "gone"], also: ["shared"]),
    .init(id: "office", title: "Office", tokens: ["shared"]),
    .init(id: "video", title: "Video", tokens: ["not-in-homebrew"]),
])

private struct Popular: AppInstaller {
    var homebrewInstalled: Bool { true }
    func catalog() async throws -> [CatalogApp] {
        [("alpha", 5), ("alpha@beta", 1), ("gamma", 90), ("shared", 40), ("plain", 0)].map {
            CatalogApp(
                token: $0.0, name: $0.0, summary: "", homepage: "", pricing: .unknown, installs30d: $0.1, installed: false,
                minimumMacOS: $0.0 == "alpha" ? "14" : nil)
        }
    }
    func groups() -> [AppGroup] { [] }
    func install(_ tokens: [String], events: @escaping @Sendable (InstallEvent) -> Void) async throws {}
}

@MainActor private func sortedStore() async -> StoreModel {
    var services = Services.fakes(installer: Popular())
    services.categories = { sorted }
    let model = StoreModel(services: services)
    await model.load()
    return model
}

@MainActor @Test func categoriesHoldOnlyAppsHomebrewHasMostInstalledFirst() async {
    let model = await sortedStore()
    #expect(model.categories.map(\.title) == ["Games", "Office"])
    #expect(model.category(id: "games")?.rows.map(\.token) == ["gamma", "shared", "alpha"])
    #expect(model.ranked)
}

@MainActor @Test func anAppsPageHasItsFactsItsOwnCategoryAndAppsLikeIt() async throws {
    let model = await sortedStore()
    let alpha = try #require(model.about("alpha"))
    #expect(alpha.installs == 5 && alpha.minimumMacOS == "14" && alpha.category?.id == "games")
    #expect(alpha.similar(1).map(\.token) == ["gamma"])
    #expect(!alpha.similar(9).map(\.token).contains("alpha"))
    // What it is first, not what it also is.
    #expect(model.about("shared")?.category?.id == "office")
    // Another edition belongs where the app does.
    #expect(model.about("alpha@beta")?.category?.id == "games")
    // Nothing known is nothing said.
    let plain = try #require(model.about("plain"))
    #expect(plain.installs == nil && plain.minimumMacOS == nil && plain.category == nil && plain.similar(3).isEmpty)
}

@Test func everyCategoryHasItsOwnSymbolThatExists() throws {
    let file = try Categories.load(#require(Categories.defaultURL()))
    for category in file.categories {
        let symbol = try #require(CategoryLook.known[category.id], "\(category.id) has no symbol")
        #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol) is not a symbol")
        // One style: outline, never a filled symbol beside outline ones.
        #expect(!symbol.hasSuffix(".fill"), "\(symbol) is filled")
    }
}

// MARK: - Apps > Store: search and apps that came without Homebrew

@Test func searchPutsNamesBeforeDescriptionsAndNeverFindsTwoLettersInsideAWord() {
    let apps = [
        ("thumbhost3mf", "ThumbHost3mf", "Finder thumbnail provider"), ("qt3dstudio", "Qt 3D Studio", "Compositing tool"),
        ("helper", "Helper", "Companion for T3 Code"), ("my-t3", "My T3", "Notes"), ("t3-code", "T3 Code", "Minimal GUI"),
        ("t3", "T3", "Chat"), ("libreoffice", "LibreOffice", "Office suite"), ("onlyoffice", "ONLYOFFICE", "Documents"),
        ("vscode", "Visual Studio Code", "Editor"),
    ].map { StoreSearch.Entry(token: $0.0, name: $0.1, about: $0.2) }
    func find(_ text: String) -> [String] { StoreSearch.find(text, in: apps, most: 60) }
    #expect(find("t3") == ["t3", "t3-code", "my-t3", "helper"])
    #expect(find("T3code") == ["t3-code"], "typed without its space")
    #expect(find("studio") == ["qt3dstudio", "vscode"])
    #expect(find("studio code") == ["vscode"], "every word has to be there")
    #expect(find("office") == ["libreoffice", "onlyoffice"], "the end of a name, after everything better")
    #expect(find("t3 gui") == ["t3-code"], "one word of the name, one of the description")
    #expect(find(" - ").isEmpty && find("zzz").isEmpty)
    #expect(StoreSearch.find("t3", in: apps, most: 1) == ["t3"])
}

private final class Outside: AppInstaller, @unchecked Sendable {
    let lock = NSLock()
    var asked: [String] = []
    var here = true
    var homebrewInstalled: Bool { true }
    func catalog() async throws -> [CatalogApp] {
        ["t3-code", "t3-code@nightly"].map {
            CatalogApp(
                token: $0, name: $0, summary: "", homepage: "", pricing: .unknown, installs30d: 1, installed: false,
                outsidePath: here && $0 == "t3-code@nightly" ? "/Applications/T3 Code (Nightly).app" : nil)
        }
    }
    func groups() -> [AppGroup] { [] }
    func install(_ tokens: [String], events: @escaping @Sendable (InstallEvent) -> Void) async throws {
        lock.withLock { asked += tokens }
    }
}

@MainActor @Test func anAppThatCameWithoutHomebrewOpensAndIsNeverInstalledAgain() async throws {
    let installer = Outside()
    let model = StoreModel(services: .fakes(installer: installer))
    await model.load()
    #expect(model.action("t3-code@nightly") == .open("/Applications/T3 Code (Nightly).app"))
    #expect(model.action("t3-code") == .get)
    await model.get("t3-code@nightly")
    model.ticked = ["t3-code@nightly"]
    #expect(model.pickedTokens.isEmpty && !model.canInstall)
    await model.install()
    #expect(installer.asked.isEmpty)
    model.ticked = []
    // It is here, with its own icon.
    model.search = "nightly"
    let row = try #require(model.results.first)
    #expect(row.installed && row.path == "/Applications/T3 Code (Nightly).app")
    // Moved to the Trash meanwhile: the next visit offers it.
    installer.here = false
    await model.load()
    #expect(model.action("t3-code@nightly") == .get)
}

/// Holds its answer to the second question until told, with what was true when it was asked.
private final class SlowList: AppInstaller, @unchecked Sendable {
    let lock = NSLock()
    var visits = 0
    var waiting: CheckedContinuation<Void, Never>?
    var homebrewInstalled: Bool { true }
    func catalog() async throws -> [CatalogApp] {
        let visit = lock.withLock {
            visits += 1
            return visits
        }
        if visit == 2 { await withCheckedContinuation { c in lock.withLock { waiting = c } } }
        return [
            CatalogApp(token: "alpha", name: "Alpha", summary: "", homepage: "", pricing: .free, installs30d: 0, installed: false)
        ]
    }
    func groups() -> [AppGroup] { [] }
    func install(_ tokens: [String], events: @escaping @Sendable (InstallEvent) -> Void) async throws {
        for t in tokens { events(.finished(token: t, ok: true, message: nil)) }
    }
}

@MainActor @Test func anInstallThatEndsWhileTheListIsReadAgainIsNotForgotten() async {
    let installer = SlowList()
    let model = StoreModel(services: .fakes(installer: installer))
    await model.load()
    let visit = Task { await model.load() }
    while installer.lock.withLock({ installer.waiting == nil }) { await Task.yield() }
    await model.get("alpha")
    #expect(model.action("alpha") != .get)
    installer.lock.withLock { installer.waiting }?.resume()
    await visit.value
    #expect(model.action("alpha") != .get)
}

@MainActor @Test func aStoreRowWhileDownloadingKeepsItsOwnLineAndItsRingStopsOnlyThat() async {
    let installer = RecordingInstaller()
    installer.endless = ["alpha"]
    let model = await store(installer)
    let alpha = model.shelves[0].rows[0]
    model.set(alpha, ticked: true)
    model.set(model.shelves[0].rows[1], ticked: true)
    let run = Task { await model.install() }
    for _ in 0..<500 where model.progress["alpha"] == nil { try? await Task.sleep(for: .milliseconds(5)) }
    // The ring shows how far the download is; the line under the name stays what the app is.
    #expect(model.line(alpha) == alpha.why && model.canStop("alpha"))
    model.stopDownload("alpha")
    await run.value
    // Stopped is not failed, and the app after it still got its turn.
    #expect(model.status["alpha"] == nil && model.action("alpha") == .get && model.problem("alpha") == nil)
    #expect(model.status["shared"] == .done && model.line(model.shelves[0].rows[1]) == "Done")
}

/// The price note beside a header's or a card's Get button stands on the line of the button's title, as the owner asked.
/// The real button in a window, so its own style counts: its title's baseline from layout (glass is not drawn off
/// screen), the note's from its pixels: the bottom of its first letter, "F", which has no descender.
@MainActor @Test func thePriceNoteStandsOnTheLineOfItsButtonsTitle() throws {
    final class Seen { var frame = CGRect.zero, baseline: CGFloat? }
    for place in [AppPlace.header, .card] {
        let seen = Seen()
        let get = AppButton("Get", app: "An App") {}
            .alignmentGuide(.firstTextBaseline) { d in
                seen.baseline = d[.firstTextBaseline]
                return d[.firstTextBaseline]
            }
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .global)
            } action: {
                seen.frame = $0
            }
        let pair = AppControls(price: "Free, paid extras") { get }
            .environment(\.appPlace, place)
            .padding(16)
            .background(Color.black)
            .environment(\.colorScheme, .dark)
        let host = NSHostingView(rootView: pair)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let scale = Double(rep.pixelsHigh) / host.bounds.height
        func ink(_ x: Int, _ y: Int) -> Bool { (rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)?.greenComponent ?? 0) > 0.3 }
        let from = Int(seen.frame.maxX * scale + 4)
        let first = try #require((from..<rep.pixelsWide).first { x in (0..<rep.pixelsHigh).contains { ink(x, $0) } }, "\(place): no note")
        // The stem of the F, two pixels wide.
        let stem = (0..<rep.pixelsHigh).filter { y in (first..<first + 2).contains { ink($0, y) } }
        let baseline = try #require(seen.baseline, "\(place): the pair is not aligned on text baselines")
        let noteBase = Double(stem.max()! + 1) / scale
        let buttonBase = seen.frame.minY + baseline
        #expect(abs(noteBase - buttonBase) <= 1, "\(place): note on \(noteBase), title on \(buttonBase)")
    }
}

/// In a cell the price note centres under Get, as the App Store puts its price under the button: measured
/// from the note's pixels against the real button's frame.
@MainActor @Test func thePriceNoteCentresUnderTheButtonInACell() throws {
    final class Seen { var frame = CGRect.zero }
    let seen = Seen()
    let get = AppButton("Get", app: "An App") {}
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .global)
        } action: {
            seen.frame = $0
        }
    let pair = AppControls(price: "Paid") { get }
        .environment(\.appPlace, .cell)
        .environment(\.pricedShelves, true)
        .padding(16)
        .background(Color.black)
        .environment(\.colorScheme, .dark)
    let host = NSHostingView(rootView: pair)
    host.frame = NSRect(origin: .zero, size: host.fittingSize)
    let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: rep)
    let scale = Double(rep.pixelsHigh) / host.bounds.height
    func ink(_ x: Int, _ y: Int) -> Bool { (rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)?.greenComponent ?? 0) > 0.3 }
    // The note's ink: bright pixels under the button's underside.
    let underside = Int(seen.frame.maxY * scale)
    let noteColumns = (0..<rep.pixelsWide).filter { x in (underside..<rep.pixelsHigh).contains { ink(x, $0) } }
    let note = try #require(noteColumns.first, "no note under the button")
    let noteCentre = (Double(note) + Double(noteColumns.last!) + 1) / 2 / scale
    #expect(abs(noteCentre - seen.frame.midX) <= 1, "note centre \(noteCentre), button centre \(seen.frame.midX)")
}

/// The app page says the cask's facts plainly: how it stays current, where it comes from, what this Mac needs.
@Test func anAppPageSaysTheCasksFactsInPlainWords() {
    let row = StoreModel.Row(token: "t", name: "T", why: "", price: "Free", installed: false, path: nil, featured: false)
    let bare = StoreModel.About(row: row, shelves: [])
    var facts = CaskFacts(updatesItself: true, downloadHost: "github.com", installs: ["T.app", "t"])

    let about = bare.with(facts, outside: false, chip: .arm)
    #expect(about.updates == "Updates itself" && about.downloadsFrom == "github.com" && about.puts == ["T.app", "t"])
    #expect(about.warnings.isEmpty && about.afterInstalling == nil && about.note == nil)
    // Installed outside Homebrew: whoever installed it keeps it current, so no claim about updates.
    #expect(bare.with(facts, outside: true, chip: .arm).updates == nil)
    #expect(bare.with(nil, outside: false, chip: .arm) == bare)

    facts.updatesItself = false
    facts.onlyOn = .intel
    #expect(bare.with(facts, outside: false, chip: .arm).updates == "LightMac keeps it up to date")
    #expect(bare.with(facts, outside: false, chip: .arm).warnings == ["Only for Intel Macs: it can’t be installed on this Mac"])
    #expect(bare.with(facts, outside: false, chip: .intel).warnings.isEmpty)
    facts.onlyOn = .arm
    #expect(
        bare.with(facts, outside: false, chip: .intel).warnings == ["Only for Macs with Apple silicon: it can’t be installed on this Mac"])
    facts.onlyOn = nil
    facts.needsRosetta = true
    #expect(bare.with(facts, outside: false, chip: .arm).warnings == ["Needs Rosetta"])
    #expect(bare.with(facts, outside: false, chip: .intel).warnings.isEmpty)

    // Homebrew's notes, recorded from basictex and the HP drivers: plain when the pattern is known, else under Details.
    facts.caveats = "You must restart your terminal window for the installation of MacTeX CLI tools to take effect."
    #expect(bare.with(facts, outside: false, chip: .arm).afterInstalling == "Open a new Terminal window to use it.")
    facts.caveats =
        "apple-hewlett-packard-printer-drivers requires a kernel extension to work.\n\nYou must reboot for the installation to take effect."
    let hp = bare.with(facts, outside: false, chip: .arm)
    #expect(hp.afterInstalling == "Allow its system extension in System Settings when macOS asks. Restart your Mac after installing it.")
    #expect(hp.note == nil)
    // A paragraph we have no plain words for keeps Homebrew's whole note under Details, so no instruction is lost.
    facts.caveats = "You must reboot for the installation to take effect.\n\nAdd /opt/x/bin to your PATH."
    let mixed = bare.with(facts, outside: false, chip: .arm)
    #expect(mixed.afterInstalling == "Restart your Mac after installing it." && mixed.note == facts.caveats)
    facts.caveats = "Set FOO in your shell profile."
    let noted = bare.with(facts, outside: false, chip: .arm)
    #expect(noted.afterInstalling == nil && noted.note == "Set FOO in your shell profile.")
}

/// The demo's list stands in for Homebrew's whole one: a mainstream app pasted in is known, not "Not an app we know".
@MainActor @Test func theDemoKnowsSlackWhenAListIsPasted() async throws {
    let tokens = try await DemoInstaller().catalog().map(\.token)
    #expect(tokens.contains("slack") && tokens.contains("transmission"))
}

/// An app made for the other chip: Get is greyed with "Not for this Mac", and a ticked batch leaves it out, as Homebrew
/// would refuse it.
@MainActor @Test func anAppForTheOtherChipCannotBeGot() async {
    let installer = RecordingInstaller()
    let other: CaskFacts.Chip = StoreModel.chip == .arm ? .intel : .arm
    installer.onlyOn = ["gamma": other, "alpha": StoreModel.chip]
    let model = await store(installer)
    let gamma = model.shelves[1].rows[1], alpha = model.shelves[0].rows[0]
    #expect(gamma.token == "gamma" && model.notForThisMac("gamma") && !model.canGet("gamma"))
    #expect(model.priceNote(gamma) == "Not for this Mac")
    #expect(!model.notForThisMac("alpha") && model.canGet("alpha") && model.priceNote(alpha) != "Not for this Mac")
    model.set(gamma, ticked: true)
    model.set(alpha, ticked: true)
    #expect(model.pickedTokens == ["alpha"])
    await model.get("gamma")
    #expect(installer.asked.isEmpty)
}

/// ftdi-vcp-driver's note names the system extension only to say how to uninstall it: that is no "allow it" step.
/// Recorded from Homebrew's API, 2026-12-13.
@Test func anUninstallSentenceIsNotAnAllowStep() {
    let caveats =
        "Once you've rebooted, you can (re)connect your FTDI\ndevice and it will show up in /dev, usually like this:\n\n  /dev/tty.usbserial-XXXXXXXX\n\nwhere XXXXXXXX is a random ID, based on the serial number.\n\nTo uninstall the driver, you must use the GUI to move the\napplication from /Applications/FTDIUSBSerialDextInstaller.app to Trash,\notherwise the system extension will not be removed.\n\nYou must reboot for the installation of ftdi-vcp-driver to take effect.\n"
    #expect(
        StoreModel.plain(
            caveats:
                "To uninstall the driver, you must use the GUI to move the\napplication from /Applications/FTDIUSBSerialDextInstaller.app to Trash,\notherwise the system extension will not be removed."
        ) == nil)
    let row = StoreModel.Row(token: "t", name: "T", why: "", price: "Free", installed: false, path: nil, featured: false)
    let about = StoreModel.About(row: row, shelves: []).with(CaskFacts(caveats: caveats), outside: false, chip: .arm)
    #expect(about.afterInstalling?.contains("Allow its system extension") != true)
    #expect(about.note == caveats.trimmingCharacters(in: .whitespacesAndNewlines), "Homebrew's whole note stays under Details")
}

private final class Editions: AppInstaller, @unchecked Sendable {
    let lock = NSLock()
    var asked: [String] = []
    var works = true
    let other: OtherEdition
    init(_ other: OtherEdition) { self.other = other }
    var homebrewInstalled: Bool { true }
    func catalog() async throws -> [CatalogApp] {
        [
            CatalogApp(
                token: "kite", name: "Kite", summary: "", homepage: "", pricing: .unknown, installs30d: 1, installed: false,
                edition: other)
        ]
    }
    func groups() -> [AppGroup] { [] }
    func install(_ tokens: [String], events: @escaping @Sendable (InstallEvent) -> Void) async throws {
        lock.withLock { asked += tokens }
        for t in tokens { events(.finished(token: t, ok: works, message: works ? nil : "no")) }
    }
}

@MainActor @Test func theSameAppInAnotherEditionOpensAndThisOneIsTheSecondChoice() async {
    let path = "/Applications/Kite (Nightly).app"
    let installer = Editions(OtherEdition(name: "Kite (Nightly)", path: path, sameApp: true, fitsBeside: true))
    let model = StoreModel(services: .fakes(installer: installer))
    await model.load()
    #expect(model.action("kite") == .open(path) && model.edition("kite")?.name == "Kite (Nightly)")
    #expect(model.getBeside("kite") == "Get this version too" && model.canGet("kite"))
    await model.get("kite")
    #expect(installer.asked == ["kite"])
    #expect(model.edition("kite") == nil && model.getBeside("kite") == nil, "now this one is here")
}

@MainActor @Test func anEditionOfTheSameFileNameIsOnlyOpened() async {
    let path = "/Applications/Kite.app"
    let installer = Editions(OtherEdition(name: "Kite", path: path, sameApp: true, fitsBeside: false))
    let model = StoreModel(services: .fakes(installer: installer))
    await model.load()
    #expect(model.action("kite") == .open(path) && model.getBeside("kite") == nil && !model.canGet("kite"))
    await model.get("kite")
    #expect(installer.asked.isEmpty)
}

@MainActor @Test func aSeparateEditionIsNamedAndGetStays() async {
    let installer = Editions(OtherEdition(name: "Kite Beta", path: "/Applications/Kite Beta.app", sameApp: false, fitsBeside: true))
    let model = StoreModel(services: .fakes(installer: installer))
    await model.load()
    #expect(model.action("kite") == .get && model.canGet("kite") && model.getBeside("kite") == nil)
    #expect(model.edition("kite")?.name == "Kite Beta")
}

@MainActor @Test func aFailedGetBesideAnEditionSaysWhyAndCanBeTriedAgain() async {
    let path = "/Applications/Kite (Nightly).app"
    let installer = Editions(OtherEdition(name: "Kite (Nightly)", path: path, sameApp: true, fitsBeside: true))
    installer.works = false
    let model = StoreModel(services: .fakes(installer: installer))
    await model.load()
    await model.get("kite")
    #expect(model.problem("kite") == "no" && model.action("kite") == .open(path) && model.canGet("kite"))
}

/// Cards wider than their columns ran over the gaps between them and off the page's edges.
@MainActor @Test(arguments: [500.0, 760, 1150]) func cardsKeepTheirGapAndStayInsideThePage(width: Double) {
    final class Seen { var frames: [Int: CGRect] = [:] }
    let seen = Seen()
    let row = CardRow {
        ForEach(0..<8, id: \.self) { i in
            AppCard(icon: .generic, name: "An App", line: "Fast browser that blocks trackers out of the box") {
            } control: {
                AppControls(price: nil) { AppButton("Get", app: "An App") {} }
            }
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named("page"))
            } action: {
                seen.frames[i] = $0
            }
        }
    }
    .frame(width: width)
    .coordinateSpace(.named("page"))
    let host = NSHostingView(rootView: row)
    host.frame = NSRect(x: 0, y: 0, width: width, height: 1200)
    let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    let lines = Dictionary(grouping: seen.frames.values) { $0.minY.rounded() }
    #expect(seen.frames.count == 8 && lines.values.contains { $0.count > 1 })
    for line in lines.values {
        let cards = line.sorted { $0.minX < $1.minX }
        #expect(cards.allSatisfy { $0.minX >= -0.5 && $0.maxX <= width + 0.5 })
        for (left, right) in zip(cards, cards.dropFirst()) { #expect(abs(right.minX - left.maxX - Space.item) < 1) }
    }
}
