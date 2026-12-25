import CleanKit
import Foundation
import Testing

@testable import ClmApp

/// Back and Forward in Settings go where a browser's would.
@Test func settingsRemembersThePagesBeenTo() {
    var trail = SettingsTrail(SettingsPage.general)
    trail.go(.general)
    #expect(trail.back.isEmpty, "the page you are in is not a step")
    trail.go(.about)
    trail.go(.trash)
    trail.goBack()
    #expect(trail.page == .about && trail.ahead == [.trash])
    trail.goForward()
    #expect(trail.page == .trash && trail.back == [.general, .about] && trail.ahead.isEmpty)
    trail.goBack()
    trail.go(.privacy)
    #expect(trail.ahead.isEmpty, "a new page clears what was ahead")
}

@MainActor @Test func settingsOpensOnAPageThisBuildHas() {
    #expect(SettingsView.landing(asked: nil, last: .trash) == .trash)
    #expect(SettingsView.landing(asked: .privacy, last: .trash) == .privacy)
    #expect(SettingsView.landing(asked: nil, last: .about) == .general, "About is not a place to come back to")
    #expect(SettingsView.landing(asked: .about, last: .trash) == .about)
    #expect(SettingsView.pages.contains(.updates) || SettingsView.landing(asked: .updates, last: .updates) == .general)
}

/// The search field finds a page by the settings on it, not only by its name.
@MainActor @Test func settingsSearchFindsAPageByWhatIsOnIt() {
    func found(_ words: String) -> [SettingsPage] { SettingsView.pages.filter { SettingsView.item($0).matches(words) } }
    #expect(found(L10n.t("Language")) == [.general])
    #expect(found(L10n.t("Full Disk Access")) == [.privacy])
    #expect(found(L10n.t("Hidden items")) == [.ignored])
    #expect(found(L10n.t("Theme")) == [.general])
    #expect(found(L10n.t("When the Trash holds more than")) == [.notifications])
    #expect(found("clm") == [.developers])
    #expect(found(L10n.t("Show developer tools")) == [.developers])
    #expect(found(L10n.t("Apps count as unused after")) == [.scanning])
    #expect(found(L10n.t("AI sessions count as old after")) == [.scanning])
    #expect(found(L10n.t("Protected files and folders")) == [.scanning])
    #expect(found(L10n.t("Report a Problem")) == [.general, .help])
    #expect(found(L10n.t("Copy diagnostics")) == [.help])
    #expect(found(L10n.t("Keep Screen On")) == [.general])
    #expect(found("zzzz").isEmpty)
}

/// Scanning & Safety's spans start where the screenshots start: apps unused after 3 months (the 90 days Ask
/// already counted by), AI sessions old after 90 days. Both survive a relaunch.
@MainActor @Test func scanningSettingsStartAtNinetyDaysAndKeepThePick() {
    let defaults = UserDefaults(suiteName: testSuite("clmfm-t"))!
    let settings = AppSettings(defaults: defaults)
    #expect(settings.unusedAppsAfter == .months3)
    #expect(settings.unusedAppsDays == 90)
    #expect(settings.aiSessionAge == .days90)
    settings.unusedAppsAfter = .year1
    settings.aiSessionAge = .months6
    let again = AppSettings(defaults: defaults)
    #expect(again.unusedAppsAfter == .year1)
    #expect(again.unusedAppsDays == 365)
    #expect(again.aiSessionAge == .months6)
}

/// The unused span reaches the Uninstall filter when Settings moves it.
@MainActor @Test func changingTheUnusedSpanReachesTheUninstallFilter() {
    let defaults = UserDefaults(suiteName: testSuite("clmfm-t"))!
    let app = AppModel(
        services: .fakes(), settings: AppSettings(defaults: defaults), helperSettings: HelperSettings(defaults: defaults))
    #expect(app.batch.unusedAfter == .months3, "the span the app opens with")
    app.settings.unusedAppsAfter = .month1
    app.synchronizeUnusedApps()
    #expect(app.batch.unusedAfter == .month1)
    // The filter itself follows: an app unused for 100 days is in at 1 month and out at 1 year.
    let old = InstalledApp(bundleID: "x", name: "Old", path: "/Applications/Old.app", version: nil, bytes: 10, cask: nil)
    let now = Date()
    app.batch.note(
        [old.id: AppDates(lastUse: AppLastUse(date: now.addingTimeInterval(-100 * 86_400), source: .spotlight))], running: [])
    app.batch.show = .unused
    #expect(app.batch.list([old], now: now).map(\.id) == [old.id], "100 days unused counts at 1 month")
    app.settings.unusedAppsAfter = .year1
    app.synchronizeUnusedApps()
    #expect(app.batch.list([old], now: now).isEmpty, "and not at 1 year")
}

/// Every way into Settings comes through here: it asks for the page, then opens the window.
@MainActor @Test func openingSettingsAsksForThePageAndOpensTheWindow() {
    let defaults = UserDefaults(suiteName: testSuite("clmfm-t"))!
    let app = AppModel(
        services: .fakes(), settings: AppSettings(defaults: defaults), helperSettings: HelperSettings(defaults: defaults))
    var asked: [SettingsPage?] = []
    app.openSettingsWindow = { asked.append(app.settingsPage) }
    app.openSettings(.privacy)
    app.openSettings()
    #expect(asked == [.privacy, nil], "a page asked for once is not asked for again")
}

/// Moving "Apps count as unused after" recounts Status's tile and moves Uninstall's filter, with no new read.
@MainActor @Test func theUnusedSpanMovesStatusAndUninstallTogether() async {
    let app = AppModel(services: .fakes)
    app.settings.unusedAppsAfter = .months3
    app.synchronizeUnusedApps()
    await app.statusTiles.load()
    #expect(app.statusTiles.unused?.days == 90)
    app.settings.unusedAppsAfter = .year1
    #expect(app.statusTiles.unused?.days == 90, "not before it is told")
    app.synchronizeUnusedApps()
    #expect(app.statusTiles.unused?.days == 365)
    #expect(app.batch.unusedAfter == .year1)
}

/// Copy diagnostics holds the facts and nothing that names the person or a file.
@MainActor @Test func diagnosticsHoldNoPathNameOrEmptyQuestion() async {
    let app = AppModel(services: .fakes)
    let text = ProblemReport.summary(await app.problemReportFacts())
    #expect(text.contains("Full Disk Access: "))
    #expect(!text.contains("What happened"))
    #expect(!text.contains("/Users/") && !text.contains(NSUserName()) && !text.contains("~/"))
}

/// "in the last month", never "in the last 1 month".
@Test func theUnusedSpanReadsWellAfterInTheLast() {
    #expect(UnusedAfter.month1.phrase == "month" && UnusedAfter.year1.phrase == "year")
    #expect(UnusedAfter.months3.phrase == UnusedAfter.months3.title)
}
