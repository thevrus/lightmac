import CleanKit
import Foundation
import Testing

@testable import CleanExec
@testable import ClmApp

/// A home in the system temp folder with its own Trash folder, and the real remover: the welcome's file really moves.
private final class WelcomeHome: @unchecked Sendable {
    let root = NSTemporaryDirectory() + "clm-welcome-" + UUID().uuidString
    var home: String { root + "/home" }
    var trash: String { root + "/Trash" }
    let fm = FileManager.default
    init() { try! fm.createDirectory(atPath: home, withIntermediateDirectories: true) }
    deinit { try? fm.removeItem(atPath: root) }
    func services() -> Services {
        var services = Services.fakes(
            remover: TrashRemover(
                guardian: RemovalGuard(home: home, allowed: [], uid: getuid(), openFiles: { _ in OpenFiles(held: []) }),
                mover: FolderTrash(folder: trash)))
        let home = home
        services.testFile = { try WelcomeModel.makeTestFile(home: home) }
        return services
    }
    var file: String { home + "/Library/Caches/LightMac/" + WelcomeModel.testName }
    var trashed: [String] { (try? fm.contentsOfDirectory(atPath: trash)) ?? [] }
}

private func defaults() -> UserDefaults { UserDefaults(suiteName: testSuite("clmfm-welcome-" + UUID().uuidString))! }

@MainActor private func launch(_ services: Services, _ defaults: UserDefaults) async -> AppModel {
    let app = AppModel(
        services: services, settings: AppSettings(defaults: defaults),
        helperSettings: HelperSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-welcome-h"))!),
        helper: .fakes(services: services))
    app.watchesRealTrash = false
    app.welcomesNewPeople = true
    await app.start()
    return app
}

@MainActor @Test func onDiskTheTestFileGoesToTheTrashAndComesBackTheSame() async throws {
    let home = WelcomeHome()
    let model = WelcomeModel(
        services: home.services(), removals: Removals(), settings: AppSettings(defaults: defaults()), offersApps: false)
    #expect(!home.fm.fileExists(atPath: home.file), "nothing is made before the button")

    await model.moveToTrash()
    guard case .inTrash = model.trial else { throw Failed("\(model.trial)") }
    #expect(!home.fm.fileExists(atPath: home.file) && home.trashed == [WelcomeModel.testName])

    await model.putBack()
    #expect(model.trial == .back && model.stuck == nil && home.trashed.isEmpty)
    #expect(try String(contentsOfFile: home.file, encoding: .utf8).contains("so you could try Undo"))
}

@MainActor @Test func onDiskSkippingPutsTheTestFileBackFirst() async {
    let home = WelcomeHome()
    let model = WelcomeModel(
        services: home.services(), removals: Removals(), settings: AppSettings(defaults: defaults()), offersApps: false)
    model.next()
    await model.moveToTrash()
    #expect(home.trashed.count == 1)
    await model.leaveTrial()
    #expect(model.step == .access && home.trashed.isEmpty && home.fm.fileExists(atPath: home.file))
}

@MainActor @Test func onDiskATestFileGoneFromTheTrashIsSaidAndSkipStaysHonest() async {
    let home = WelcomeHome()
    let model = WelcomeModel(
        services: home.services(), removals: Removals(), settings: AppSettings(defaults: defaults()), offersApps: false)
    model.next()
    await model.moveToTrash()
    try? home.fm.removeItem(atPath: home.trash + "/" + WelcomeModel.testName)
    await model.putBack()
    #expect(model.trial != .back && model.stuck != nil)
    // Nothing is left to put back, so the person is not held on this screen.
    await model.leaveTrial()
    #expect(model.step == .access)
}

@MainActor @Test func onDiskQuittingWithTheTestFileInTheTrashForgetsNothing() async {
    let home = WelcomeHome()
    let services = home.services(), settings = AppSettings(defaults: defaults())
    let model = WelcomeModel(services: services, removals: Removals(), settings: settings, offersApps: false)
    model.next()
    await model.moveToTrash()
    // Quit here. The next launch still knows where the file is, and Skip puts it back.
    let again = WelcomeModel(services: services, removals: Removals(), settings: settings, offersApps: false)
    guard case .inTrash = again.trial else { Issue.record("forgot the test file: \(again.trial)"); return }
    await again.leaveTrial()
    #expect(again.step == .access && home.trashed.isEmpty && home.fm.fileExists(atPath: home.file))
    let history = services.remover.history(), allBack = history.allSatisfy { $0.undone }
    #expect(!history.isEmpty && allBack)
}

@MainActor @Test func aLaunchAtLoginDecidesTheWelcomeBeforeTheHelper() {
    let services = Services.fakes()
    let app = AppModel(
        services: services, settings: AppSettings(defaults: defaults()),
        helperSettings: HelperSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-welcome-h"))!), helper: .fakes(services: services)
    )
    app.watchesRealTrash = false
    app.welcomesNewPeople = true
    app.launched(.login)
    #expect(app.welcome != nil)
}

/// Only the file LightMac made is ever moved: another file, a folder or a link under its name stays where it is.
@MainActor @Test func onDiskSomethingElseUnderTheTestFilesNameStays() async throws {
    let home = WelcomeHome(), fm = home.fm
    let made = try WelcomeModel.makeTestFile(home: home.home)
    #expect(try WelcomeModel.makeTestFile(home: home.home) == made, "our own file is used again")
    let ours = home.root + "/ours.txt"
    try fm.moveItem(atPath: made, toPath: ours)
    let others: [(String, () throws -> Void)] = [
        ("a file", { try "mine".write(toFile: made, atomically: true, encoding: .utf8) }),
        (
            "a folder",
            {
                try fm.createDirectory(atPath: made, withIntermediateDirectories: true)
                try "mine".write(toFile: made + "/f", atomically: true, encoding: .utf8)
            }
        ),
        ("a link to a file with our words", { try fm.createSymbolicLink(atPath: made, withDestinationPath: ours) }),
    ]
    for (what, put) in others {
        try put()
        let model = WelcomeModel(
            services: home.services(), removals: Removals(), settings: AppSettings(defaults: defaults()), offersApps: false)
        await model.moveToTrash()
        guard case .failed = model.trial else { Issue.record("\(what): \(model.trial)"); return }
        #expect(lstatOf(made) != nil && home.trashed.isEmpty, "\(what) stays")
        try fm.removeItem(atPath: made)
    }
}

/// A launch by the person with no window yet: the helper must not scan a new person's folders first.
@MainActor @Test func aLaunchWithoutAWindowDecidesTheWelcomeBeforeTheHelper() {
    let services = Services.fakes()
    let app = AppModel(
        services: services, settings: AppSettings(defaults: defaults()),
        helperSettings: HelperSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-welcome-h"))!), helper: .fakes(services: services)
    )
    app.watchesRealTrash = false
    app.welcomesNewPeople = true
    app.launched(.user)
    #expect(app.welcome != nil)
}

@MainActor @Test func historyLeavesOutATryThatCameBack() async {
    let home = WelcomeHome()
    let services = home.services(), removals = Removals(), settings = AppSettings(defaults: defaults())
    let model = WelcomeModel(services: services, removals: removals, settings: settings, offersApps: false)
    await model.moveToTrash()
    #expect(services.remover.history().filter(WelcomeModel.isTrial).count == 1)
    let app = AppModel(services: services, settings: settings)
    await app.history.refresh()
    #expect(app.history.records.count == 1, "still in the Trash, so it can be put back from here")
    await model.putBack()
    await app.history.refresh()
    #expect(app.history.records.isEmpty)
}

@MainActor @Test func aRefusedTestFileSaysWhyAndCanBeSkipped() async {
    let services = Services.fakes(remover: FakeRemover(stays: ["~/" + WelcomeModel.testName: "in use by an app"]))
    let model = WelcomeModel(services: services, removals: Removals(), settings: AppSettings(defaults: defaults()), offersApps: false)
    model.next()
    await model.moveToTrash()
    #expect(model.trial == .failed("in use by an app"))
    await model.leaveTrial()
    #expect(model.step == .access)
}

@MainActor @Test func aNewPersonSeesTheWelcomeOnceAndNothingScansBehindIt() async {
    let saved = defaults()
    let services = Services.fakes()
    let app = await launch(services, saved)
    #expect(app.welcome?.step == .hello)
    guard case .idle = app.clean.phase else { Issue.record("a scan started behind the welcome"); return }
    app.menuCleanNow()
    await Task.yield()
    guard case .idle = app.clean.phase else { Issue.record("the menu bar started a scan behind the welcome"); return }

    app.welcome?.finish()
    #expect(app.welcome == nil && app.settings.welcomed)
    #expect(await launch(services, saved).welcome == nil)
}

@MainActor @Test func theWelcomeComesBackWhereMacOSReopenedIt() async {
    let saved = defaults()
    let services = Services.fakes()
    let app = await launch(services, saved)
    app.welcome?.next()
    // The try leaves a record in the journal, which must not read as someone who used LightMac before.
    await app.welcome?.moveToTrash()
    await app.welcome?.leaveTrial()
    #expect(!services.remover.history().isEmpty)
    #expect(await launch(services, saved).welcome?.step == .access)
}

@MainActor @Test func someoneWhoUsedLightMacBeforeIsNotWelcomed() async {
    // Updated from a version without the welcome.
    let updated = defaults()
    updated.set(true, forKey: AppSettings.firstRunKey)
    #expect(await launch(.fakes(), updated).welcome == nil)
    // Cleaned from the command line, or a scan is saved.
    #expect(await launch(.fakes(lastReport: Fakes.report), defaults()).welcome == nil)
}

@MainActor @Test func aNewMacGoesFromTheWelcomeToPickYourApps() async {
    let new = NewMacFacts(setupDate: Date().addingTimeInterval(-3600), appCount: 1)
    let app = await launch(.fakes(newMac: new), defaults())
    #expect(app.welcome?.offersApps == true && !app.firstRun)
    app.welcome?.finish()
    for _ in 0..<200 where !app.firstRun { try? await Task.sleep(for: .milliseconds(5)) }
    #expect(app.firstRun && app.tab == .install)
}

private struct Failed: Error {
    var why: String
    init(_ why: String) { self.why = why }
}
