// Where views put things, measured in real windows, and the app model the other screen tests start from.
// Nothing here touches the disk, the network or Homebrew.
import AppKit
import BrewKit
import Foundation
import SwiftUI
import Testing

@testable import CleanKit
@testable import ClmApp

@MainActor func layoutSettings() -> AppSettings {
    AppSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-layout"))!)
}

@MainActor func layoutApp(_ services: Services, battery: BatteryModel? = nil) -> AppModel {
    let app = AppModel(
        services: services, settings: layoutSettings(),
        helperSettings: HelperSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-layout-h"))!),
        helper: .fakes(services: services), battery: battery)
    app.watchesRealTrash = false
    return app
}

/// Where each part of a row lands, in the window.
@MainActor private final class Frames {
    var all: [String: CGRect] = [:]
}

private extension View {
    func measured(_ name: String, _ frames: Frames) -> some View {
        onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frames.all[name] = $0 }
    }
}

/// An app just put in the Trash keeps the grid of the rows around it: the picture in the same place at the same size,
/// the size at the same edge, the row as tall.
@MainActor @Test func aRemovedRowKeepsTheGridOfTheOthers() async throws {
    let frames = Frames()
    let view = VStack(spacing: 0) {
        Fold(isOpen: .constant(false)) {
            EmptyView()
        } label: {
            LabeledContent {
                Text("580 MB").measured("size", frames)
            } label: {
                Text("T3 Code")
                Text("Version 0.1.16 · Used 30 seconds ago")
            }
        } tick: {
            Tick(state: .off, label: "Remove T3 Code") {}
        } icon: {
            Color.gray.frame(width: 32, height: 32).measured("icon", frames)
        }
        .measured("row", frames)
        GoneRow("Obsidian", undo: {}) {
            Text("Obsidian")
            Text("In the Trash")
        } size: {
            Text("558 MB").measured("goneSize", frames)
        } icon: {
            Color.gray.frame(width: 32, height: 32).measured("goneIcon", frames)
        }
        .measured("goneRow", frames)
    }
    .frame(width: 700)
    .rows()
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 300), styleMask: .titled, backing: .buffered, defer: false)
    window.contentView = NSHostingView(rootView: view)
    window.contentView?.layoutSubtreeIfNeeded()
    for _ in 0..<20 where frames.all.count < 6 { try await Task.sleep(for: .milliseconds(20)) }
    let f = frames.all
    let (icon, goneIcon) = (try #require(f["icon"]), try #require(f["goneIcon"]))
    #expect(goneIcon.minX == icon.minX && goneIcon.size == icon.size, "picture: \(goneIcon) against \(icon)")
    let (size, goneSize) = (try #require(f["size"]), try #require(f["goneSize"]))
    #expect(abs(goneSize.maxX - size.maxX) < 0.5, "size edge: \(goneSize.maxX) against \(size.maxX)")
    let (row, goneRow) = (try #require(f["row"]), try #require(f["goneRow"]))
    #expect(abs(goneRow.height - row.height) < 0.5, "height: \(goneRow.height) against \(row.height)")
}

/// A file under an app starts where the app's words start: one step in, so the list reads as a tree.
@MainActor @Test func aFileUnderAnAppIsOneStepIn() async throws {
    let frames = Frames()
    let view = VStack(spacing: 0) {
        Fold(isOpen: .constant(true)) {
            NestedFile(name: "Settings", place: "x.plist in ~/Library/Preferences", size: "4 KB", path: "/tmp/x.plist") {
                Color.clear
            }
            .measured("child", frames)
        } label: {
            Text("Camdeck").measured("words", frames)
        } tick: {
            Tick(state: .off, label: "Remove Camdeck") {}
        } icon: {
            Color.gray.frame(width: 32, height: 32).measured("icon", frames)
        }
    }
    .frame(width: 700)
    .rows()
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 300), styleMask: .titled, backing: .buffered, defer: false)
    window.contentView = NSHostingView(rootView: view)
    window.contentView?.layoutSubtreeIfNeeded()
    for _ in 0..<20 where frames.all.count < 3 { try await Task.sleep(for: .milliseconds(20)) }
    let (words, icon) = (try #require(frames.all["words"]), try #require(frames.all["icon"]))
    let child = try #require(frames.all["child"])
    // The child row spans from the tick column; its picture is after the tick and icon columns.
    let picture = child.minX + FoldColumns(tick: true, icon: true).words
    #expect(abs(picture - words.minX) < 0.5 && picture > icon.maxX, "picture at \(picture), words at \(words.minX)")
}

/// A map tile never cuts its name: it goes on two lines between words at most, the size gives way first, and a tile
/// too small for the whole name shows no words at all.
@MainActor @Test func aMapTileShowsItsWholeNameOrNone() {
    #expect(MapTile.fit("Library", "131 GB", in: CGSize(width: 200, height: 80)) == .both)
    #expect(MapTile.fit("Application Support Files", "9 GB", in: CGSize(width: 130, height: 110)) == .both, "two lines")
    #expect(MapTile.fit("Movies", "26 GB", in: CGSize(width: 90, height: 48)) == .name, "no room for the size under it")
    #expect(MapTile.fit("Library", "131 GB", in: CGSize(width: 50, height: 60)) == .nothing)
    #expect(MapTile.fit("Supercalifragilistic", "1 GB", in: CGSize(width: 80, height: 200)) == .nothing, "one long word would be cut")
    #expect(MapTile.fit("Google Chrome Canary", "9 GB", in: CGSize(width: 114, height: 120)) == .nothing, "it needs three lines")
}

/// A cask with no icon anywhere shows the Terminal's picture, never the system's blank grid; one we ship an icon for
/// keeps it, and an app Homebrew does not know still looks like an app.
@MainActor @Test func aCaskWithNoIconNeverShowsTheBlankGrid() {
    guard case .terminal = AppIcons.store(path: nil, token: "no-such-cask-anywhere", name: "Nothing Like It") else {
        Issue.record("no icon: the Terminal’s picture")
        return
    }
    guard case .file = AppIcons.store(path: nil, token: "firefox", name: "Firefox") else {
        Issue.record("a shipped icon is kept")
        return
    }
    guard case .generic = AppIcons.of(path: nil, token: nil, name: "Nothing Like It") else {
        Issue.record("not a cask or a tool: the system’s app picture, never a letter")
        return
    }
}

/// A command-line tool has no bundle, so it shows the Terminal's picture; an installed bundle shows its
/// own icon; a bundle with no icon of its own shows the system's app picture. Never a letter tile.
@MainActor @Test func aToolShowsTheTerminalAndAnAppItsOwnIcon() async throws {
    guard case .terminal = AppIcons.of(path: nil, token: "cloudflared", name: "cloudflared", tool: true) else {
        Issue.record("a tool shows the Terminal’s picture")
        return
    }
    guard case .terminal = AppIcons.tool() else {
        Issue.record("tool() is the Terminal’s picture")
        return
    }
    let terminal = "/System/Applications/Utilities/Terminal.app"
    guard FileManager.default.fileExists(atPath: terminal) else { return }
    guard case .image = AppIcons.of(path: terminal, token: nil, name: "Terminal") else {
        Issue.record("an installed bundle shows its own icon")
        return
    }
    // The second resolve hits the cache: the same image instance comes back.
    let first = await AppIcons.resolve(path: terminal, token: nil, name: "Terminal")
    let second = await AppIcons.resolve(path: terminal, token: nil, name: "Terminal")
    guard case .image(let a) = first, case .image(let b) = second, a === b else {
        Issue.record("a second resolve hits the cache")
        return
    }
    // A bare bundle with no icon of its own: IconServices' system picture for the path, never a letter.
    let fixture = FileManager.default.temporaryDirectory.appendingPathComponent("NoIcon-\(UUID().uuidString).app")
    try FileManager.default.createDirectory(at: fixture, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: fixture) }
    switch AppIcons.of(path: fixture.path, token: nil, name: "NoIcon") {
    case .image, .generic: break
    default:
        Issue.record("an iconless bundle shows a system picture, never a letter")
        return
    }
}

/// A formula finds its app offline: by name (ollama is Ollama.app), by its known alias (postgresql is
/// Postgres.app, version suffix aside), or not at all (go has no app).
@MainActor @Test func aFormulaFindsItsAppByNameAliasOrNotAtAll() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Apps-\(UUID().uuidString)")
    for app in ["Ollama.app", "Postgres.app"] {
        try FileManager.default.createDirectory(at: dir.appendingPathComponent(app), withIntermediateDirectories: true)
    }
    defer { try? FileManager.default.removeItem(at: dir) }
    #expect(AppIcons.appMatch(forFormula: "ollama", dirs: [dir.path]) == dir.appendingPathComponent("Ollama.app").path)
    #expect(AppIcons.appMatch(forFormula: "postgresql@16", dirs: [dir.path]) == dir.appendingPathComponent("Postgres.app").path)
    #expect(AppIcons.appMatch(forFormula: "go", dirs: [dir.path]) == nil)
}

/// Every screen sits in one of the three page containers (or the shared panel, for sheets and the menu bar
/// panel), and no screen positions its own page: the reading column's width and the page insets live only in
/// `Design/Shell.swift`'s `PageFrame` and `Design/Cards.swift`'s `panel()`.
@Test func pagesSitInTheContainers() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ClmApp").standardized
    let screens = try FileManager.default.contentsOfDirectory(at: app, includingPropertiesForKeys: nil).filter {
        $0.pathExtension == "swift" && $0.lastPathComponent.hasSuffix("View.swift")
    }
    #expect(screens.count > 20, "the screens were read")

    // The containers themselves are defined once, in Design.
    let shell = try String(contentsOf: app.appendingPathComponent("Design/Shell.swift"), encoding: .utf8)
    for container in ["struct HeroPage", "struct ListPage", "struct GridPage", "struct SplitPage", "class PageState"] {
        #expect(shell.contains(container), "the \(container) template is defined in Design/Shell.swift")
    }
    let cards = try String(contentsOf: app.appendingPathComponent("Design/Cards.swift"), encoding: .utf8)
    #expect(cards.contains("func panel()"), "the shared panel container is defined in Design/Cards.swift")
    let sheet = try String(contentsOf: app.appendingPathComponent("Design/Sheet.swift"), encoding: .utf8)
    #expect(sheet.contains(".padding(Look.sheetPadding)"), "sheets sit in the shared panel container (CONTAINERS.md section 2.9)")

    // No screen brings its own page width or page inset.
    for file in screens {
        let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
        for (n, line) in lines.enumerated() {
            if line.contains(".frame(maxWidth: Look.column") {
                Issue.record("\(file.lastPathComponent):\(n + 1) sets the page column’s width: use a page container")
            }
            if line.contains(".padding(Look.margin)") || line.contains(".padding(Look.inset)") {
                Issue.record("\(file.lastPathComponent):\(n + 1) insets its own page: the containers carry the inset")
            }
        }
    }

    // Each screen names its container. A pushed page or a section root carries the container for the views
    // inside it (Store's shelf pages ride in StoreView's ZStack); Settings' pages are rows in cards.
    let homes: [(String, [String])] = [
        ("CleanView.swift", [".heroPage(centred: true)"]),
        ("OptimizeView.swift", [".heroPage(centred: true)"]),
        ("FreshView.swift", [".listPage("]),
        ("ReviewView.swift", [".listPage("]),
        ("HistoryView.swift", [".listPage("]),
        ("UninstallView.swift", [".listPage("]),
        ("UpdatesView.swift", [".listPage("]),
        ("StoreView.swift", [".dashboardPage("]),
        ("StartupView.swift", [".listPage("]),
        ("SystemDataView.swift", [".listPage("]),
        ("AIToolsView.swift", [".listPage("]),
        ("DeveloperView.swift", [".listPage("]),
        ("DuplicatesView.swift", [".listPage("]),
        ("OrphansView.swift", [".listPage("]),
        ("AskView.swift", [".heroPage()"]),
        ("ActivityView.swift", [".dashboardPage"]),
        ("AnalyzeView.swift", [".splitPage"]),
        ("ReviewDeckView.swift", [".panel()"]),
        ("ProblemReportView.swift", [".panel()"]),
        ("MenuBarView.swift", [".panel()"]),
        ("HelperSettingsView.swift", ["settingsRow()"]),
        ("SettingsView.swift", ["SettingsShell("]),
    ]
    for (name, containers) in homes {
        let text = try String(contentsOf: app.appendingPathComponent(name), encoding: .utf8)
        for container in containers {
            #expect(text.contains(container), "\(name) sits in its container (\(container))")
        }
    }
}

/// Every card in the Status grid, Storage's double width included, takes its height from the one token, and the token
/// holds the header, the chart and three rows. Below the width three cards can each keep their words, the grid
/// drops to two across, then one: the cards reflow instead of squeezing.
@Test func statusCardsShareOneHeightToken() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ClmApp").standardized
    let activity = try String(contentsOf: app.appendingPathComponent("ActivityView.swift"), encoding: .utf8)
    let start = try #require(activity.range(of: "private var cardGrid")?.lowerBound)
    let end = try #require(activity.range(of: "private func cardRows", range: start..<activity.endIndex)?.lowerBound)
    let grid = String(activity[start..<end])
    #expect(grid.contains("height: Look.statusCardHeight"), "every card in the grid takes the one height token")
    #expect(
        grid.components(separatedBy: "Look.statusCardHeight").count - 1 == 2,
        "the token once for the cards, once for the grid’s total height")
    #expect(
        Look.statusCardHeight >= Look.statusHeaderHeight + Look.statusCardChartHeight + Look.statusRowHeight * CGFloat(StatusCardRow.shown),
        "the token holds the header, the chart and every row")
    #expect(StatusColumns.columns(for: 912) == 3 && StatusColumns.columns(for: 724) == 2 && StatusColumns.columns(for: 480) == 1)
}

/// CONTAINERS.md foundation (section 4): a screen brings no container of its own. Page widths and page
/// insets live only in the templates (`Design/Shell.swift`); the one card is `card()`; sheets are flat.
@Test func screensBringNoContainerOfTheirOwn() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ClmApp").standardized
    let screens = try FileManager.default.contentsOfDirectory(at: app, includingPropertiesForKeys: nil).filter {
        $0.pathExtension == "swift" && $0.lastPathComponent.hasSuffix("View.swift")
    }
    #expect(screens.count > 20, "the screens were read")
    // The problem report is its own window, a grouped form with a text box; moving it to card() changes how it
    // looks, so it stays until it is redesigned.
    let cardsAllowlist: Set<String> = ["ProblemReportView.swift"]

    for file in screens {
        let name = file.lastPathComponent
        let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
        for (n, line) in lines.enumerated() {
            for banned in [".frame(maxWidth: Look.pageWidth", ".frame(maxWidth: Look.column", ".padding(.horizontal, Look.inset"] {
                if line.contains(banned) {
                    Issue.record(
                        "\(name):\(n + 1) positions its own page ('\(banned.trimmingCharacters(in: .whitespaces))'): use a page template")
                }
            }
            if line.contains(".cards()"), !cardsAllowlist.contains(name) {
                Issue.record("\(name):\(n + 1) groups with .cards(): the one card is card()")
            }
            if line.contains(".shadow(") {
                Issue.record("\(name):\(n + 1) casts a shadow: hairlines carry the separation")
            }
            if line.contains("LinearGradient(") {
                Issue.record("\(name):\(n + 1) paints a gradient: the page is flat black")
            }
            if line.contains(".sheetBackground(.ultraThinMaterial)") {
                Issue.record("\(name):\(n + 1) puts glass behind a sheet: sheets are flat inkSurface")
            }
        }
    }

    // The templates define the widths once, in Design.
    let shell = try String(contentsOf: app.appendingPathComponent("Design/Shell.swift"), encoding: .utf8)
    #expect(shell.contains("Look.gutter(width)"), "the templates take the one page width through the gutter, not screens")
    let clmApp = try String(contentsOf: app.appendingPathComponent("ClmApp.swift"), encoding: .utf8)
    #expect(!clmApp.contains(".sheetBackground(.ultraThinMaterial)"), "sheets are flat (CONTAINERS.md section 2.9)")
}

/// CONTAINERS.md section 3's screen-to-template table. Screens not yet migrated sit in the TODO set with
/// the container they carry today; the delegate passes move them to their target and shrink the set.
/// Owner decisions (2026-12-16) are baked in for every screen, not per-screen choices: sub-tab pills at
/// the column's left edge, a back pill on every pushed page, Settings as its own window with a sidebar
/// (owner, 2026-12-21), and page width 1280 (`Look.pageWidth`).
@Test func everyScreenUsesItsOneTemplate() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ClmApp").standardized

    // MyMac is embedded in Status and carries no template of its own; the Status session owns it. BrewServices is a
    // group inside Startup's page, not a page: it is in no table.
    let todoMigrations: Set<String> = ["MyMacView.swift", "CleanView.swift", "OptimizeView.swift"]

    let targets: [(String, String, String)] = [
        // (file, carries today, spec target)
        ("CleanView.swift", ".heroPage(centred: true)", ".heroPage()"),
        ("OptimizeView.swift", ".heroPage(centred: true)", ".heroPage()"),
        ("AskView.swift", ".heroPage()", ".heroPage()"),
        ("FreshView.swift", ".listPage(", ".listPage("),
        ("ReviewView.swift", ".listPage(", ".listPage("),
        ("HistoryView.swift", ".listPage(", ".listPage("),
        ("UninstallView.swift", ".listPage(", ".listPage("),
        ("UpdatesView.swift", ".listPage(", ".listPage("),
        ("StoreView.swift", ".dashboardPage(", ".dashboardPage("),
        ("StartupView.swift", ".listPage(", ".listPage("),
        ("SystemDataView.swift", ".listPage(", ".listPage("),
        ("AIToolsView.swift", ".listPage(", ".listPage("),
        ("DeveloperView.swift", ".listPage(", ".listPage("),
        ("DuplicatesView.swift", ".listPage(", ".listPage("),
        ("OrphansView.swift", ".listPage(", ".listPage("),
        ("ActivityView.swift", ".dashboardPage", ".dashboardPage"),
        ("AnalyzeView.swift", ".splitPage", ".splitPage"),
        ("ReviewDeckView.swift", ".panel()", ".panel()"),
        ("ProblemReportView.swift", ".panel()", ".panel()"),
        ("MenuBarView.swift", ".panel()", ".panel()"),
        ("HelperSettingsView.swift", "settingsRow()", "settingsRow()"),
        ("SettingsView.swift", "SettingsShell(", "SettingsShell("),
    ]
    for (name, carries, target) in targets {
        let text = try String(contentsOf: app.appendingPathComponent(name), encoding: .utf8)
        #expect(text.contains(carries), "\(name) carries \(carries) (its spec template is \(target))")
        if carries != target {
            #expect(todoMigrations.contains(name), "\(name) differs from its spec template \(target) but is not in the TODO migration set")
        }
    }
    for name in todoMigrations {
        let listed = targets.contains { $0.0 == name }
        #expect(
            listed || name == "MyMacView.swift",
            "\(name) is in the TODO migration set with a target listed")
    }
}

/// The layout tokens are CONTAINERS.md section 2.1's numbers, once, in `Design/Tokens.swift`.
@Test func theLayoutTokensAreTheSpecs() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ClmApp").standardized
    let tokens = try String(contentsOf: app.appendingPathComponent("Design/Tokens.swift"), encoding: .utf8)
    // The spaces among them are tiers of `Space` (SpacingTests); every number here is on the 4 pt grid.
    let specs: [(String, CGFloat, CGFloat)] = [
        ("pageWidth", Look.pageWidth, 1280),
        ("navTop", Look.navTop, 40), ("headerHeight", Look.headerHeight, 28),
        ("contentTop", Look.contentTop, 24), ("pageBottom", Look.pageBottom, 24), ("heroTop", Look.heroTop, 40),
        ("inset", Look.inset, 16), ("rowInset", Look.rowInset, 16), ("cardRadius", Look.cardRadius, 16),
        ("rowHeight", Look.rowHeight, 56), ("rowHeightCompact", Look.rowHeightCompact, 32), ("rowGap", Look.rowGap, 4),
        ("sectionHeader", Look.sectionHeader, 32), ("gridGap", Look.gridGap, 12), ("tileMin", Look.tileMin, 220),
        ("tileMinHeight", Look.tileMinHeight, 148), ("barHeight", Look.barHeight, 48), ("barBottom", Look.barBottom, 16),
        ("sheetPadding", Look.sheetPadding, 24), ("subNavHeight", Look.subNavHeight, 24),
        // More room between rows and groups (owner, 2026-12-17): 4 → 8 round a row, 0 → 4 round a row under it.
        ("rowPad", Look.rowPad, 8), ("underRowPad", Look.underRowPad, 4), ("sectionGap", Look.sectionGap, 16),
    ]
    for (name, value, spec) in specs {
        #expect(value == spec, "\(name) is \(spec) in Design/Tokens.swift")
    }
    // Owner decisions (2026-12-16) are baked in, not switches: pills at the column's left edge, a back
    // pill on every pushed page, page width 1280 above.
    #expect(!tokens.contains("subTabsCentered"), "sub-tab pills at the left edge: decided, no switch")
    #expect(!tokens.contains("backPillOnPushedPages"), "the back pill on pushed pages: decided, no switch")
}

/// One page width. No screen file sets a width of its own or insets itself from the window: only `pageColumn` and the
/// page templates in `Design/` place a page, at `Look.pageWidth`. Row-internal sizes go through named `Look` tokens.
@Test func noScreenHasItsOwnWidth() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ClmApp").standardized
    let files = try FileManager.default.contentsOfDirectory(at: app, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
    #expect(files.count > 20, "the screens were read")
    let banned = try [
        #"\.frame\((min|max)?[wW]idth: *[0-9]"#,  // a literal width
        #"\.frame\(maxWidth: *Look\.(column|pageWidth)"#,  // the page column, by hand
        #"\.padding\((\.horizontal, *)?Look\.margin\)"#,  // the window margin, by hand
        #"\.(safeAreaPadding|contentMargins)\(\.horizontal"#,  // a page inset of its own
    ].map { try Regex($0) }
    for file in files {
        let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
        for (n, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
            for rule in banned where line.firstMatch(of: rule) != nil {
                Issue.record("\(file.lastPathComponent):\(n + 1) sets its own page width or inset: use pageColumn or a page template")
            }
        }
    }
    let tokens = try String(contentsOf: app.appendingPathComponent("Design/Tokens.swift"), encoding: .utf8)
    #expect(!tokens.contains("pageWidthWide") && !tokens.contains("static let column"), "one page width, no second or third")
}

/// The templates are explicit types with builder slots (owner, 2026-12-16): no kind flag, no mode
/// booleans on the page types, the bar's selection in the one `PageState` model, and card/button
/// variants as named styles rather than `isChosen`-style booleans.
@Test func templatesAreExplicitTypes() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ClmApp").standardized
    let shell = try String(contentsOf: app.appendingPathComponent("Design/Shell.swift"), encoding: .utf8)
    for type in ["struct HeroPage", "struct ListPage", "struct GridPage", "struct SplitPage"] {
        #expect(shell.contains(type), "\(type) is an explicit template type")
    }
    #expect(!shell.contains("struct PageFrame"), "the kind-flagged PageFrame is gone")
    #expect(!shell.contains("enum Kind"), "no kind enum modes the templates")
    #expect(!shell.contains("var isChosen"), "pill variants are named styles, not booleans")
    #expect(shell.contains("func selectionBar("), "a screen registers its bar selection in PageState")
    #expect(!shell.contains("@ViewBuilder header:"), "no header slot: the header carries what the page registered")
    #expect(shell.contains("@ViewBuilder bar:"), "the bar is a builder slot")

    let glass = try String(contentsOf: app.appendingPathComponent("Design/Glass.swift"), encoding: .utf8)
    #expect(glass.contains("struct BottomBar: View"), "BottomBar is the bar that reads PageState")
    #expect(glass.contains("struct BarSelection"), "the bar’s selection is one model value")

    let cards = try String(contentsOf: app.appendingPathComponent("Design/Cards.swift"), encoding: .utf8)
    #expect(cards.contains("struct Panel<"), "Panel is an explicit type")
    #expect(cards.contains("struct PlainSheet<"), "PlainSheet is an explicit type")

    let controls = try String(contentsOf: app.appendingPathComponent("Design/Controls.swift"), encoding: .utf8)
    #expect(controls.contains("static var ghost"), "the quiet capsule is the named .ghost style")
    #expect(controls.contains("static var primaryCapsule"), "the filled capsule is the named .primaryCapsule style")
}
