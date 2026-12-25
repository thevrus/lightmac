// The install guide on Store and Updates, against a pretend Homebrew. Nothing here looks at the
// real Homebrew, opens a page, touches the clipboard or starts Terminal.
import BrewKit
import Foundation
import Testing

@testable import CleanKit
@testable import ClmApp

private func guideShelves() -> Collections {
    let json = """
        {"version": 1, "collections": [
          {"id": "one", "title": "One", "audience": "Everyone.", "featured": "alpha", "apps": [
            {"token": "alpha", "label": "openSource", "why": "First"},
            {"token": "beta", "label": "free", "why": "Second"}]}]}
        """
    return try! JSONDecoder().decode(Collections.self, from: Data(json.utf8))
}

/// Knows alpha, beta and one app outside the collections; records every install it is asked for.
private final class GuideInstaller: AppInstaller, @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [[String]] = []
    var asked: [[String]] { lock.withLock { calls } }
    var homebrewInstalled: Bool { true }
    func catalog() async throws -> [CatalogApp] {
        ["alpha", "beta", "outside"].map {
            CatalogApp(token: $0, name: $0, summary: "s", homepage: "", pricing: .free, installs30d: 0, installed: false)
        }
    }
    func groups() -> [AppGroup] { [] }
    func install(_ tokens: [String], events: @escaping @Sendable (InstallEvent) -> Void) async throws {
        lock.withLock { calls.append(tokens) }
        for t in tokens { events(.finished(token: t, ok: true, message: nil)) }
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    var value: Int { lock.withLock { n } }
    func add() { lock.withLock { n += 1 } }
}

private struct Rig {
    var setup: FakeHomebrewSetup
    var handOff = RecordingHandOff()
    var installer = GuideInstaller()
    var checks = Counter()

    init(_ status: HomebrewState.Status, appleSilicon: Bool = true) {
        setup = FakeHomebrewSetup(status, appleSilicon: appleSilicon)
    }

    init(state: HomebrewState) { setup = FakeHomebrewSetup(state: state) }

    var services: Services {
        let checks = self.checks
        let updates = UpdateControl(
            check: {
                checks.add()
                return .sample
            }, update: { _, _ in })
        return .fakes(installer: installer, homebrew: setup, handOff: handOff, updates: updates, collections: guideShelves())
    }
}

@MainActor @Test func storeShowsTheGuideInsteadOfInstallWhenHomebrewIsMissing() async {
    let rig = Rig(.notInstalled)
    let store = StoreModel(services: rig.services)
    await store.load()
    #expect(store.showsHomebrewPanel && !store.homebrewInstalled)
    // Browsing and ticking still work; Install does not.
    store.set(store.shelves[0].rows[0], ticked: true)
    #expect(store.pickedTokens == ["alpha"] && !store.canInstall)
    #expect(store.footerLine == "Install needs Homebrew first. Your selection is kept.")
    await store.install()
    #expect(rig.installer.asked.isEmpty)
}

@MainActor @Test func storeLoadsNormallyWhenHomebrewIsReady() async {
    let rig = Rig(.ready)
    let store = StoreModel(services: rig.services)
    await store.load()
    #expect(!store.showsHomebrewPanel && store.homebrewInstalled)
    store.set(store.shelves[0].rows[0], ticked: true)
    #expect(store.canInstall)
}

@MainActor @Test func everyStateThatIsNotReadyShowsTheGuide() async {
    for status in HomebrewState.Status.allCases where status != .ready {
        let rig = Rig(status)
        let updates = UpdatesModel(services: rig.services)
        await updates.load()
        #expect(updates.showsHomebrewPanel, "\(status)")
        #expect(updates.report == nil && rig.checks.value == 0, "nothing is checked without Homebrew")
        #expect(updates.homebrew.problem != nil)
    }
}

@MainActor @Test func updatesLoadsNormallyWhenHomebrewIsReady() async {
    let rig = Rig(.ready)
    let updates = UpdatesModel(services: rig.services)
    await updates.load()
    #expect(!updates.showsHomebrewPanel && updates.report != nil && rig.checks.value == 1)
}

@MainActor @Test func installingHomebrewResumesBothScreensAndKeepsWhatWasPicked() async {
    let rig = Rig(.notInstalled)
    let app = layoutApp(rig.services)
    await app.store.load()
    await app.updates.load()
    #expect(app.store.showsHomebrewPanel && app.updates.showsHomebrewPanel)

    // The user ticks one app while the guide shows.
    app.store.set(app.store.shelves[0].rows[1], ticked: true)
    #expect(app.store.pickedTokens == ["beta"])

    // Coming back with nothing installed yet keeps the guide.
    await app.homebrew.becameActive()
    #expect(app.store.showsHomebrewPanel && app.homebrew.note != nil)

    // Installed outside the app; the app comes to the front again.
    rig.setup.set(.ready)
    await app.homebrew.becameActive()
    #expect(!app.store.showsHomebrewPanel && !app.updates.showsHomebrewPanel)
    #expect(app.store.pickedTokens == ["beta"], "the tick is kept")
    #expect(app.store.canInstall)
    #expect(app.updates.report != nil && rig.checks.value == 1, "Updates loads once Homebrew is there")
    #expect(rig.installer.asked.isEmpty, "nothing installs by itself")
}

@MainActor @Test func checkAgainFindsHomebrewToo() async {
    let rig = Rig(.notRunnable)
    let app = layoutApp(rig.services)
    await app.updates.load()
    rig.setup.set(.ready)
    await app.homebrew.check()
    #expect(!app.updates.showsHomebrewPanel && app.updates.report != nil)
}

@MainActor @Test func becomingActiveDoesNotCheckAgainWhenHomebrewIsReady() async {
    let rig = Rig(.ready)
    let model = HomebrewModel(services: rig.services)
    await model.checkOnce()
    await model.becameActive()
    await model.checkOnce()
    #expect(rig.setup.checkCount == 1)
}

@MainActor @Test func storeAndUpdatesShareOneCheck() async {
    let rig = Rig(.notInstalled)
    let app = layoutApp(rig.services)
    async let a: Void = app.store.load()
    async let b: Void = app.updates.load()
    _ = await (a, b)
    #expect(rig.setup.checkCount == 1)
}

@MainActor @Test func theGuideOnlyOpensAPageCopiesAndOpensTerminal() async {
    let rig = Rig(.notInstalled)
    let model = HomebrewModel(services: rig.services)
    await model.checkOnce()
    #expect(model.canDownload)
    model.download()
    model.copyCommand()
    model.openTerminal()
    #expect(
        rig.handOff.actions == [.open(HomebrewGuide.installerPage), .copy(HomebrewGuide.terminalCommand), .openTerminal])
    #expect(rig.handOff.actions.first == .open(URL(string: "https://github.com/Homebrew/brew/releases/latest")!))
    #expect(rig.setup.installCount == 0, "the install-for-me seam is never called")
    #expect(rig.installer.asked.isEmpty)
}

@MainActor @Test func theGuideSaysWhereThePasswordGoes() async {
    let rig = Rig(.notInstalled)
    let model = HomebrewModel(services: rig.services)
    await model.checkOnce()
    #expect(model.title == "One-time setup")
    #expect(
        model.what
            == "LightMac needs a free helper called Homebrew to install and update apps. Your Mac will ask for your password once.")
    #expect(model.problem == "Homebrew is not installed on this Mac.")
    #expect(!model.showsProblem, "the title already says it is not installed")
    #expect(model.password.contains("asks for your admin password."))
}

@MainActor @Test func noDownloadOnIntelOnly() async {
    let intel = Rig(.notInstalled, appleSilicon: false)
    let model = HomebrewModel(services: intel.services)
    await model.checkOnce()
    #expect(!model.canDownload)
    #expect(model.downloadNote == "Homebrew’s installer package is for Apple silicon Macs. On this Mac, use the Terminal command.")
    model.download()
    #expect(intel.handOff.actions.isEmpty)

    // No macOS version is promised: Homebrew's page decides.
    let arm = Rig(.notInstalled, appleSilicon: true)
    let armModel = HomebrewModel(services: arm.services)
    await armModel.checkOnce()
    #expect(armModel.canDownload)
    #expect(
        armModel.downloadNote
            == "If the installer does not work on this Mac, copy the Terminal command instead."
    )
}

@MainActor @Test func missingCommandLineToolsHandsOffApplesCommand() async {
    let rig = Rig(.needsCommandLineTools, appleSilicon: false)
    let model = HomebrewModel(services: rig.services)
    await model.checkOnce()
    #expect(model.title == "First, Install Apple’s Developer Tools")
    #expect(!model.canDownload && model.downloadNote == nil)
    model.copyCommand()
    #expect(rig.handOff.actions == [.copy("xcode-select --install")])
}

@MainActor @Test func checkingAgainSaysWhatIsTrueForEachState() async {
    let lines: [HomebrewState.Status: String] = [
        .notInstalled: "Not installed yet. This screen moves on by itself once it is.",
        .notRunnable: "Homebrew is still there but does not run yet. Once it is installed again, this screen moves on by itself.",
        .needsCommandLineTools:
            "The Command Line Tools are not found yet. Once they are installed, this screen moves on by itself.",
    ]
    for (status, line) in lines {
        let rig = Rig(status, appleSilicon: false)
        let model = HomebrewModel(services: rig.services)
        await model.checkOnce()
        await model.check()
        #expect(model.note == line, "\(status)")
    }
}

@MainActor @Test func aWorkingBrewWithANoteIsUsedAndTheNoteShown() async {
    let note = "Some note"
    let state = HomebrewState(
        status: .ready, found: Homebrew(brew: URL(fileURLWithPath: "/usr/local/bin/brew")), appleSilicon: true, note: note)
    let rig = Rig(state: state)
    let app = layoutApp(rig.services)
    await app.store.load()
    await app.updates.load()
    #expect(!app.store.showsHomebrewPanel && !app.updates.showsHomebrewPanel)
    #expect(app.homebrew.readyNote == note && app.updates.report != nil)
    app.store.set(app.store.shelves[0].rows[0], ticked: true)
    #expect(app.store.canInstall)
}

// MARK: Install Homebrew for me

/// Clicks the button, as the panel does, and waits until the install is over. A refused click ends at once.
@MainActor private func install(_ model: HomebrewModel) async {
    model.startInstall()
    while model.installing { try? await Task.sleep(for: .milliseconds(2)) }
}

@MainActor @Test func installForMeShowsProgressThenWaitsForApplesInstaller() async {
    let rig = Rig(.notInstalled)
    rig.setup.installSteps = [.finding, .downloading(received: 79_000_000, total: 158_000_000), .checking, .opening]
    let model = HomebrewModel(services: rig.services)
    await model.checkOnce()
    #expect(model.canInstallForMe && model.installTitle == "Set Up")

    await install(model)
    #expect(rig.setup.installCount == 1)
    #expect(
        rig.setup.installSteps.map(HomebrewModel.line) == [
            "Finding Homebrew’s installer…", "Downloading Homebrew’s installer: 79 of 158 MB",
            "Checking that Homebrew signed it and Apple checked it…", "Opening Apple’s Installer…",
        ])
    #expect(!model.installing && model.installLine == nil && model.installFraction == nil)
    #expect(
        model.note
            == "Apple’s Installer is open. Follow its steps: it asks for your Mac password itself. This screen moves on when Homebrew is installed."
    )
    #expect(model.showsPanel && rig.handOff.actions.isEmpty, "the guide stays until Homebrew is really there")
}

@MainActor @Test func afterTheInstallerTheAppLooksAgainAndMovesOn() async {
    let rig = Rig(.notInstalled)
    let app = layoutApp(rig.services)
    await app.store.load()
    await app.updates.load()
    app.store.set(app.store.shelves[0].rows[1], ticked: true)
    await install(app.homebrew)
    #expect(app.store.showsHomebrewPanel)

    // The user finishes in Apple's Installer and comes back.
    rig.setup.set(.ready)
    let before = rig.setup.checkCount, tidied = rig.setup.tidyCount
    await app.homebrew.becameActive()
    #expect(rig.setup.checkCount == before + 1, "Homebrew is looked at again")
    #expect(rig.setup.tidyCount == tidied + 1, "the downloaded package is cleaned up")
    #expect(!app.store.showsHomebrewPanel && !app.updates.showsHomebrewPanel && app.updates.report != nil)
    #expect(app.store.pickedTokens == ["beta"] && app.store.canInstall)
    #expect(rig.installer.asked.isEmpty, "no app installs by itself")
}

@MainActor @Test func aFailedInstallSaysWhyInOneSentenceAndKeepsTheGuide() async {
    for error in [HomebrewPkgError.wrongSigner, .notNotarized, .lookupFailed, .tooLarge, .noInstaller] {
        let rig = Rig(.notInstalled)
        rig.setup.installError = error
        let model = HomebrewModel(services: rig.services)
        await model.checkOnce()
        await install(model)
        #expect(model.note == error.sentence, "\(error)")
        #expect(!model.installing && model.showsPanel && model.canDownload && model.canInstallForMe)
        // The step-1 guide still works.
        model.download()
        model.copyCommand()
        #expect(rig.handOff.actions == [.open(HomebrewGuide.installerPage), .copy(HomebrewGuide.terminalCommand)])
    }
}

@MainActor @Test func theDownloadCanBeCancelled() async {
    let rig = Rig(.notInstalled)
    rig.setup.installSteps = [.finding, .downloading(received: 1_000_000, total: 158_000_000)]
    rig.setup.installHangs = true
    let model = HomebrewModel(services: rig.services)
    await model.checkOnce()
    model.startInstall()
    while model.installFraction == nil { try? await Task.sleep(for: .milliseconds(2)) }
    #expect(model.installing && model.installLine == "Downloading Homebrew’s installer: 1 of 158 MB")
    model.startInstall()
    #expect(rig.setup.installCount == 1, "a second click does not start a second download")
    model.cancelInstall()
    while model.installing { try? await Task.sleep(for: .milliseconds(2)) }
    #expect(model.note == HomebrewPkgError.cancelled.sentence && model.installLine == nil)
    #expect(model.showsPanel && model.canInstallForMe)
}

@MainActor @Test func installForMeIsOnlyOfferedWhereItCanRun() async {
    // Intel: Homebrew's package does not fit.
    let intel = Rig(.notInstalled, appleSilicon: false)
    let intelModel = HomebrewModel(services: intel.services)
    await intelModel.checkOnce()
    #expect(!intelModel.canInstallForMe)
    await install(intelModel)
    #expect(intel.setup.installCount == 0)

    // A setup that cannot download (the debug override, `clm`).
    let none = Rig(.notInstalled)
    none.setup.installsForUser = false
    let noneModel = HomebrewModel(services: none.services)
    await noneModel.checkOnce()
    #expect(!noneModel.canInstallForMe && noneModel.canDownload)

    // Homebrew works: there is nothing to install.
    let ready = Rig(.ready)
    let readyModel = HomebrewModel(services: ready.services)
    await readyModel.checkOnce()
    #expect(!readyModel.canInstallForMe)
    await install(readyModel)
    #expect(ready.setup.installCount == 0)
}

/// An Installer that is not running and never opens anything.
private struct NoInstaller: PkgOpener {
    func open(_ pkg: URL) async -> Bool { false }
    func installerIsRunning() -> Bool { false }
}

private struct NoNetwork: PkgNetwork {
    func release(from url: URL) async throws -> Data { throw URLError(.notConnectedToInternet) }
    func download(_ url: URL, maxBytes: Int64, receive: @escaping @Sendable (Data) throws -> Void) async throws {
        throw URLError(.notConnectedToInternet)
    }
}

private struct NoTools: PkgTools {
    func run(_ tool: String, _ arguments: [String]) async -> ToolResult { ToolResult(status: -1, output: "") }
}

@MainActor @Test func launchDeletesAPackageACrashLeftBehindWhateverScreenOpens() async throws {
    // A fixture folder with a half-finished download in it, as a force quit would leave it.
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("clm-pkg-launch-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    try Data(repeating: 7, count: 1000).write(to: folder.appendingPathComponent("Homebrew.pkg"))
    let pkg = HomebrewPkgInstaller(network: NoNetwork(), tools: NoTools(), opener: NoInstaller(), folder: folder)
    let app = layoutApp(.fakes(homebrew: SystemHomebrewSetup(appleSilicon: true, pkg: pkg)))

    // Launch only: neither Store nor Updates is opened.
    app.launched(.user)
    await app.homebrew.launchTidy?.value
    #expect(!FileManager.default.fileExists(atPath: folder.path))
    #expect(app.homebrew.state == nil, "Homebrew itself was not looked at")
}

@MainActor @Test func theLaunchTidyRunsOnceAndQuittingTidiesAgain() async {
    let rig = Rig(.notInstalled)
    let app = layoutApp(rig.services)
    app.launched(.user)
    app.launched(.user)
    app.homebrew.tidyAtLaunch()
    await app.homebrew.launchTidy?.value
    #expect(rig.setup.tidyCount == 1 && rig.setup.checkCount == 0)
    app.homebrew.tidyAtQuit()
    #expect(rig.setup.tidyCount == 2)
    // Opening a screen later does not tidy again by itself.
    await app.homebrew.checkOnce()
    #expect(rig.setup.tidyCount == 2)
}

@MainActor @Test func theGuideSaysWhatInstallForMeDoes() async {
    let rig = Rig(.notInstalled)
    let model = HomebrewModel(services: rig.services)
    await model.checkOnce()
    #expect(
        model.installHelp
            == "LightMac downloads the official installer, checks it is genuine and opens it. Your Mac then asks for your password."
    )
}
