// Four sections in the top bar, the logo's Tools menu for the rest, tabs inside the sections, and the developer screens
// only for developers. Fakes only.
import Foundation
import Testing

@testable import CleanKit
@testable import ClmApp

@Test func everyTabHasOneSectionAndNoSectionHasMoreThanFive() {
    for area in Area.allCases {
        #expect(!area.tabs.isEmpty && area.tabs.count <= 5, "\(area)")
        #expect(area.tabs.allSatisfy { $0.area == area })
    }
    // Every tab but a module's whose module is not registered.
    #expect(Set(Area.allCases.flatMap(\.tabs)) == Set(Tab.allCases.filter { $0.module != nil || !moduleTabs.contains($0) }))
}

/// Tabs that only a module fills, and those of them registered now. The tests below read the registry.
private let moduleTabs: Set<Tab> = [.duplicates, .tools]
private var duplicates: [Tab] { Tab.duplicates.module == nil ? [] : [.duplicates] }
private var tools: [Tab] { Tab.tools.module == nil ? [] : [.tools] }

@Test func cleanHasNoTabs() {
    #expect(Area.clean.tabs == [.clean], "Clean has no tabs: one number, one button")
    #expect(Area.apps.tabs == [.uninstall, .leftovers, .updates, .install] + tools)
    #expect(Area.storage.tabs == [.folders] + duplicates + [.systemData, .developer])
    #expect(Area.speedUp.tabs == [.speedUp])
    #expect(Area.activity.tabs == [.activity])
    #expect(Area.startup.tabs == [.startup])
    #expect(Area.toolkit.tabs == [.toolkit])
    #expect(Area.allCases.map(\.title) == ["Clean", "Apps", "Space", "Tidy Up", "Status", "Startup", "Tools"])
}

/// Five sections first so a newcomer is not overwhelmed; the rest one click away as tiles on the Tools page (the owner's
/// asks, 2026-12-17 and 2026-12-20). There is no More.
@Test func theTopBarHasCleanAppsSpaceStatusAndToolsHoldsTheRest() {
    #expect(Area.topBar.map(\.title) == ["Clean", "Apps", "Space", "Status", "Tools"])
    #expect(Area.onTools.map(\.title) == ["Tidy Up", "Startup"])
    // ⌘1 to ⌘8 follow the bar: its sections, then the Tools page's: Ask, then its pages.
    #expect(Area.topBar.map(\.key) == [1, 2, 3, 4, 5] && Area.askKey == 6 && Area.onTools.map(\.key) == [7, 8])
}

/// Nothing was removed by the shorter bar: every page is a top-bar section's tab or opened from a Tools tile, and the command bar
/// lists every section, Ask and History first, in the bar's order.
@MainActor @Test func everyPageIsReachableFromTheTopBarOrTheToolsMenu() {
    let app = layoutApp(.fakes)
    app.developerAtHome = true
    // Every page lights a row the sidebar actually has (Left Behind lights Uninstall's).
    let groups = sidebarGroupsData(
        cleanDetail: nil,
        storage: app.tabs(of: .storage),
        apps: app.tabs(of: .apps).filter { $0 != .leftovers },
        mac: [.activity, .startup, .speedUp, .toolkit])
    let rows = Set(groups.flatMap(\.items).map(\.id))
    for tab in Tab.allCases where tab.area != nil {
        let area = tab.area!
        #expect(
            rows.contains(sidebarLitRow(tab: tab, cameFrom: nil, pushedHistory: false)),
            "\(tab) lights a row in the sidebar")
        // Chosen from wherever it lives, the section reaches the tab.
        app.go(.clean)
        app.choose(area)
        #expect(app.tab?.area == area)
        if tab != .leftovers { #expect(app.tabs(of: area).contains(tab), "\(tab) has its pill") }
        app.go(tab)
        #expect(app.tab == tab && app.inTools == area.inTools, "\(tab)")
    }
    app.showHistory()
    #expect(app.inHistory && app.inTools, "History is opened from Tools")
    let entries = PaletteEntries.make(app) {}.prefix(9).map(\.title)
    #expect(entries == ["Clean", "Apps", "Space", "Status", "Tools", "Ask AI", "Tidy Up", "Startup", "History"])
    // Every Tools tile is in the command bar too, in the tile's words.
    let titles = Set(PaletteEntries.make(app) {}.map(\.title))
    for tool in ToolsView.groups(app).flatMap(\.tools) {
        #expect(titles.contains(tool.title), "\(tool.title) is in the command bar")
    }
}

@MainActor @Test func aSectionOpensOnItsLastTabAndItsOwnRowGoesToTheFirst() {
    let app = layoutApp(.fakes)
    app.choose(.apps)
    #expect(app.tab == .uninstall)
    app.go(.updates)
    app.choose(.activity)
    #expect(!app.inTools, "Status is in the top bar")
    #expect(app.tab == .activity)
    app.choose(.apps)
    #expect(app.tab == .updates, "the tab used last in this launch")
    app.choose(.apps)
    #expect(app.tab == .uninstall, "the section you are in goes to its first tab")
}

@MainActor @Test func aHiddenLastTabFallsBackToTheFirst() {
    let settings = layoutSettings()
    let app = AppModel(services: .fakes, settings: settings, helper: .fakes(services: .fakes))
    settings.developerMode = .always
    app.go(.developer)
    app.choose(.clean)
    settings.developerMode = .never
    app.choose(.storage)
    #expect(app.tab == .folders, "Developer under Never is not opened again")
}

@MainActor @Test func theTabKeysStepThroughTheSectionAndStopAtItsEnds() {
    let app = layoutApp(.fakes)
    app.go(.uninstall)
    app.stepTab(-1)
    #expect(app.tab == .uninstall)
    app.stepTab(1)
    app.stepTab(1)
    #expect(app.tab == .install)
    app.stepTab(1)
    // Tools, where it shows (a developer's Mac with Homebrew), is the section's last tab.
    let last: Tab = app.offers(.tools) ? .tools : .install
    if last == .tools { #expect(app.tab == .tools) }
    app.stepTab(1)
    #expect(app.tab == last, "Startup is opened from Tools now, not past the section's last tab")
    app.go(.clean)
    app.stepTab(1)
    #expect(app.tab == .clean)
}

@MainActor @Test func tabsAndPushedPagesAreStepsOfBack() {
    let app = layoutApp(.fakes)
    app.go(.clean)
    let clean = app.spot
    app.open(.page(.history))
    let history = app.spot
    #expect(history.route == [.page(.history)] && history != clean)
    app.go(.updates)
    #expect(app.spot.route.isEmpty && app.cleanPath.isEmpty)
    app.spot = history
    #expect(app.cleanPath == [.history] && app.tab == .clean, "Back puts the pushed page back")
}

@MainActor @Test func everyAnswerLandsOnATabAndDeveloperOpensEvenWhenHidden() {
    let settings = layoutSettings()
    settings.developerMode = .never
    let services = Services.fakes
    let app = AppModel(services: services, settings: settings, helper: .fakes(services: services))
    let steps: [AskNextStep] = [
        .clean, .analyze, .projects, .leftovers, .updates, .history, .uninstall, .systemData, .startup, .duplicates, .activity,
    ]
    // A module's step has no button or page while its module is not registered.
    for step in steps {
        if step != .duplicates { #expect(AskModel.button(step) != nil, "\(step)") }
        app.place = .ask
        app.open(step)
        #expect(app.tab != nil, "\(step)")
    }
    app.open(.projects)
    #expect(app.tab == .developer)
    #expect(app.tabs.contains(.developer), "the open tab stays in the toolbar")
    app.go(.folders)
    #expect(!app.tabs.contains(.developer))
}

@MainActor @Test func openingAnyTabScansTicksAndMovesNothing() async {
    let app = layoutApp(.fakes)
    for tab in Tab.allCases { app.go(tab) }
    app.place = .ask
    guard case .idle = app.clean.phase else { Issue.record("a tab started a scan"); return }
    #expect(app.clean.report == nil)
    #expect(app.deps.ticked.isEmpty)
    #expect(app.clean.undoable == nil)
}

// MARK: Developer tools

@Test func developerFoldersInTheScanAreSigns() {
    let none: (String) -> Bool = { _ in false }
    #expect(!DeveloperSignals.found(in: ["/Users/a/Library/Caches/com.apple.Safari", "/Users/a/Downloads/x.dmg"], exists: none))
    for path in [
        "/Users/a/code/site/node_modules", "/Users/a/.npm/_cacache", "/Users/a/.pnpm-store/v3", "/Users/a/app/Pods",
        "/Users/a/Library/Developer/Xcode/DerivedData/App-x", "/Users/a/py/.venv", "/Users/a/py/venv", "/Users/a/droid/.gradle",
        "/Users/a/Library/Containers/com.docker.docker/Data",
    ] {
        #expect(DeveloperSignals.found(in: [path], exists: none), "\(path)")
    }
    // A folder named target counts only beside a Cargo.toml.
    #expect(!DeveloperSignals.found(in: ["/Users/a/shop/target"], exists: none))
    #expect(DeveloperSignals.found(in: ["/Users/a/rs/target"], exists: { $0 == "/Users/a/rs/Cargo.toml" }))
}

@Test func xcodeOrAToolchainFolderAtHomeIsASign() {
    #expect(!DeveloperSignals.atHome("/Users/a") { _ in false })
    #expect(DeveloperSignals.atHome("/Users/a") { $0 == "/Applications/Xcode.app" })
    for folder in [".cargo", ".rustup", ".npm", ".pnpm-store", ".gradle", "Library/Containers/com.docker.docker"] {
        #expect(DeveloperSignals.atHome("/Users/a") { $0 == "/Users/a/" + folder }, "\(folder)")
    }
}

@MainActor @Test func showDeveloperToolsIsAutomaticAlwaysOrNever() {
    let settings = layoutSettings()
    #expect(settings.developerMode == .automatic, "the default")
    let app = AppModel(services: .fakes, settings: settings, helper: .fakes(services: .fakes))
    app.developerAtHome = false
    #expect(!app.showsDeveloper)
    app.go(.folders)
    #expect(app.tabs == [.folders] + duplicates + [.systemData])
    app.developerAtHome = true
    #expect(app.showsDeveloper && app.tabs.last == .developer)
    settings.developerMode = .never
    #expect(!app.showsDeveloper && !app.tabs.contains(.developer))
    app.developerAtHome = false
    settings.developerMode = .always
    #expect(app.showsDeveloper && app.tabs.contains(.developer))
}

@MainActor @Test func showDeveloperToolsIsKeptBetweenLaunches() {
    let suite = testSuite("clmfm-devmode")
    AppSettings(defaults: UserDefaults(suiteName: suite)!).developerMode = .never
    #expect(AppSettings(defaults: UserDefaults(suiteName: suite)!).developerMode == .never)
    UserDefaults().removePersistentDomain(forName: suite)
}

@MainActor @Test func hidingDeveloperHidesItsRowsOnClean() {
    let settings = layoutSettings()
    settings.developerMode = .never
    let app = AppModel(services: .fakes, settings: settings, helper: .fakes(services: .fakes))
    #expect(!app.besideClean.contains { $0.spot.place == .tab(.developer) })
    settings.developerMode = .always
    #expect(app.besideClean.contains { $0.spot.place == .tab(.developer) })
}

@MainActor @Test func aiToolsStaysForEveryoneUnlessSettingsSaysNever() {
    let settings = layoutSettings()
    settings.developerMode = .automatic
    let app = AppModel(services: .fakes, settings: settings, helper: .fakes(services: .fakes))
    #expect(!app.hasDeveloperTools || app.showsDeveloper, "Automatic follows the signals")
    #expect(app.showsAITools, "a Mac with no developer tools still reaches AI Tools")
    settings.developerMode = .never
    #expect(!app.showsAITools)
}

// MARK: Quick tools

@MainActor @Test func hideDesktopIconsAsksFirstAndOneAnswerUndoesIt() throws {
    let tools = QuickTools(desktop: .inMemory())
    #expect(!tools.desktopHidden && tools.desktopTitle == "Hide Desktop Icons")
    tools.askDesktop()
    #expect(!tools.desktopHidden, "nothing changes before the answer")
    let question = try #require(tools.question)
    #expect(question.message.contains("Finder restarts"))
    question.run()
    #expect(tools.desktopHidden && tools.desktopTitle == "Show Desktop Icons")
    tools.askDesktop()
    tools.question?.run()
    #expect(!tools.desktopHidden)
}

@MainActor @Test func developerSignalsAreReadPerScanAndStay() async {
    let found = Report(
        scannedAt: 1, seconds: 0,
        items: [
            Item(
                path: "/Users/a/site/node_modules", rule: "r", name: "n", group: "g", bucket: "junk", cost: .redownload, tier: .cold,
                reasons: [], measure: Measure())
        ])
    let services = Services.fakes(scanner: FakeScanService(report: found))
    let settings = layoutSettings()
    let app = AppModel(services: services, settings: settings, helper: .fakes(services: services))
    app.developerAtHome = false
    #expect(!app.developerFilesFound)
    await app.clean.scan()
    #expect(app.developerFilesFound && app.showsDeveloper)
}

/// A button that opens another screen (System Data's "View simulators…") leaves a way back to where it was pressed.
@Test @MainActor func aScreenOpenedByAButtonHasAWayBack() {
    let app = AppModel(services: .fakes, settings: layoutSettings(), helper: .fakes(services: .fakes))
    app.go(.systemData)
    app.send(to: .developer)
    #expect(app.tab == .developer && app.cameFrom == .systemData)
    sidebarBackFallback(app)
    #expect(app.tab == .systemData && app.cameFrom == nil)
    // A page opened from Tools, sent to from a button, keeps its way back too.
    app.go(.clean)
    app.send(to: .startup)
    #expect(app.tab == .startup && app.cameFrom == .clean && app.inTools)
    sidebarBackFallback(app)
    #expect(app.tab == .clean && !app.inTools)
    // Going somewhere yourself forgets it.
    app.send(to: .developer)
    app.go(.clean)
    #expect(app.cameFrom == nil)
}
