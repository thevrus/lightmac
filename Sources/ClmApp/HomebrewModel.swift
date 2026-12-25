import AppKit
import BrewKit
import Foundation
import Observation

/// The three things the install guide's hand-off buttons may do. They never download or run anything.
protocol HandOff: Sendable {
    @MainActor func open(_ url: URL)
    @MainActor func copy(_ text: String)
    @MainActor func openTerminal()
}

struct SystemHandOff: HandOff {
    static let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")

    @MainActor func open(_ url: URL) { NSWorkspace.shared.open(url) }

    @MainActor func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @MainActor func openTerminal() {
        NSWorkspace.shared.openApplication(at: Self.terminal, configuration: NSWorkspace.OpenConfiguration())
    }
}

/// Records what it was asked to do, for tests and screenshots. Does nothing.
final class RecordingHandOff: HandOff, @unchecked Sendable {
    enum Action: Equatable {
        case open(URL)
        case copy(String)
        case openTerminal
    }

    private let lock = NSLock()
    private var recorded: [Action] = []
    var actions: [Action] { lock.withLock { recorded } }

    func open(_ url: URL) { lock.withLock { recorded.append(.open(url)) } }
    func copy(_ text: String) { lock.withLock { recorded.append(.copy(text)) } }
    func openTerminal() { lock.withLock { recorded.append(.openTerminal) } }
}

/// Apple's Installer, the one app a downloaded Homebrew package is handed to. It shows the
/// package's steps and asks for the admin password itself; this app never runs an installer.
struct ApplesInstaller: PkgOpener {
    static let app = URL(fileURLWithPath: "/System/Library/CoreServices/Installer.app")
    static let bundleID = "com.apple.installer"

    func open(_ pkg: URL) async -> Bool {
        await withCheckedContinuation { done in
            NSWorkspace.shared.open([pkg], withApplicationAt: Self.app, configuration: NSWorkspace.OpenConfiguration()) { app, error in
                done.resume(returning: app != nil && error == nil)
            }
        }
    }

    /// Any Installer process counts: we cannot tell whose package it has, and never look inside it.
    func installerIsRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty
    }
}

/// A Homebrew whose state a test sets. Counts every call, so a test can prove nothing was installed.
/// Its install downloads and opens nothing: it reports the steps a test gives it.
final class FakeHomebrewSetup: HomebrewSetup, @unchecked Sendable {
    private let lock = NSLock()
    private var current: HomebrewState
    private var checks = 0
    private var installs = 0
    private var tidies = 0
    private var offersInstall = true
    private var steps: [HomebrewPkgProgress] = [.finding, .checking, .opening]
    private var failure: HomebrewPkgError?
    private var hangs = false

    /// Whether "Install it for me" is offered, on Apple silicon.
    var installsForUser: Bool {
        get { lock.withLock { offersInstall && current.appleSilicon } }
        set { lock.withLock { offersInstall = newValue } }
    }
    var installSteps: [HomebrewPkgProgress] {
        get { lock.withLock { steps } }
        set { lock.withLock { steps = newValue } }
    }
    /// What the install ends with after its steps. Nil: Apple's Installer "opened".
    var installError: HomebrewPkgError? {
        get { lock.withLock { failure } }
        set { lock.withLock { failure = newValue } }
    }
    /// The install waits after its steps until it is cancelled.
    var installHangs: Bool {
        get { lock.withLock { hangs } }
        set { lock.withLock { hangs = newValue } }
    }
    var tidyCount: Int { lock.withLock { tidies } }

    init(_ status: HomebrewState.Status = .ready, appleSilicon: Bool = true) {
        current = Self.state(status, appleSilicon: appleSilicon)
    }

    init(state: HomebrewState) { current = state }

    static func state(_ status: HomebrewState.Status, appleSilicon: Bool = true) -> HomebrewState {
        let path = Homebrew.standardPaths[appleSilicon ? 0 : 1]
        let found = status == .ready || status == .notRunnable ? Homebrew(brew: URL(fileURLWithPath: path)) : nil
        return HomebrewState(status: status, found: found, appleSilicon: appleSilicon)
    }

    func set(_ status: HomebrewState.Status) {
        lock.withLock { current = Self.state(status, appleSilicon: current.appleSilicon) }
    }

    var checkCount: Int { lock.withLock { checks } }
    var installCount: Int { lock.withLock { installs } }

    func state() async -> HomebrewState {
        lock.withLock {
            checks += 1
            return current
        }
    }

    func installForUser(progress: @escaping @Sendable (HomebrewPkgProgress) -> Void) async throws {
        lock.withLock { installs += 1 }
        for step in installSteps { progress(step) }
        if installHangs {
            do { try await Task.sleep(for: .seconds(60)) } catch { throw HomebrewPkgError.cancelled }
        }
        if let installError { throw installError }
    }

    func tidyInstall() { lock.withLock { tidies += 1 } }
}

/// Whether Homebrew is usable, and the guide shown in its place when it is not. Shared by Store and
/// Updates. Looks again when the app comes to the front and on Check Again; when Homebrew turns
/// usable the screens load, and what the user picked meanwhile is kept.
@MainActor @Observable
final class HomebrewModel {
    /// Nil until the first check.
    private(set) var state: HomebrewState?
    private(set) var checking = false
    private(set) var note: String?
    /// Homebrew became usable after the guide was shown.
    @ObservationIgnored var onUsable: (@MainActor () async -> Void)?

    @ObservationIgnored private var inFlight: Task<HomebrewState, Never>?
    private let services: Services
    init(services: Services) { self.services = services }

    var isUsable: Bool { state?.isUsable ?? false }
    /// A brew that works but is worth a word (Intel copy on Apple silicon, no tools on Intel). Never blocks.
    var readyNote: String? { isUsable ? state?.note : nil }
    var showsPanel: Bool { state.map { !$0.isUsable } ?? false }

    func checkOnce() async {
        if state == nil { await check() }
    }

    @ObservationIgnored private(set) var launchTidy: Task<Void, Never>?

    /// Once per launch, whatever screen opens: deletes a package that a crash or a force quit left
    /// behind. Off the main thread; it looks at one folder of our own, never at the home folder.
    func tidyAtLaunch() {
        guard launchTidy == nil else { return }
        launchTidy = tidyInBackground()
    }

    /// Quitting: the package goes unless an Installer is still running. Quick enough to wait for.
    func tidyAtQuit() { services.homebrew.tidyInstall() }

    private func tidyInBackground() -> Task<Void, Never> {
        let setup = services.homebrew
        return Task.detached(priority: .utility) { setup.tidyInstall() }
    }

    /// Checks now. A check already running is waited for, not started twice.
    func check() async {
        let wasUsable = isUsable, known = state != nil
        let task: Task<HomebrewState, Never>
        if let inFlight {
            task = inFlight
        } else {
            let setup = services.homebrew
            task = Task.detached { await setup.state() }
            inFlight = task
            checking = true
        }
        let fresh = await task.value
        if inFlight == task {
            inFlight = nil
            checking = false
        }
        state = fresh
        if fresh.isUsable {
            note = nil
            if known && !wasUsable { await onUsable?() }
        } else if known {
            note = Self.stillLine(fresh.status)
        }
    }

    /// What a check that found no change says, true to what was found.
    static func stillLine(_ status: HomebrewState.Status) -> String? {
        switch status {
        case .ready: nil
        case .notInstalled: "Not installed yet. This screen moves on by itself once it is."
        case .notRunnable: "Homebrew is still there but does not run yet. Once it is installed again, this screen moves on by itself."
        case .needsCommandLineTools: "The Command Line Tools are not found yet. Once they are installed, this screen moves on by itself."
        }
    }

    /// The app came back to the front: perhaps the user just installed it. A downloaded package is
    /// deleted once Apple's Installer has quit.
    func becameActive() async {
        if !installing { await tidyInBackground().value }
        if showsPanel { await check() }
    }

    // MARK: Install it for me

    private(set) var installStep: HomebrewPkgProgress?
    var installing: Bool { installStep != nil }
    @ObservationIgnored private var installTask: Task<Void, Never>?

    /// Only where it can run: the app, on Apple silicon, while Homebrew is missing or broken.
    var canInstallForMe: Bool { showsPanel && canDownload && services.homebrew.installsForUser }

    let installTitle = "Set Up"
    let installHelp =
        "LightMac downloads the official installer, checks it is genuine and opens it. Your Mac then asks for your password."
    static let installerOpenLine =
        "Apple’s Installer is open. Follow its steps: it asks for your Mac password itself. This screen moves on when Homebrew is installed."

    var installLine: String? { installStep.map(Self.line) }

    /// How far the download is, 0 to 1. Nil while there is nothing to measure.
    var installFraction: Double? {
        guard case .downloading(let received, let total) = installStep, total > 0 else { return nil }
        return min(1, Double(received) / Double(total))
    }

    static func line(_ step: HomebrewPkgProgress) -> String {
        switch step {
        case .finding: "Finding Homebrew’s installer…"
        case .downloading(let received, let total):
            "Downloading Homebrew’s installer: \(received / 1_000_000) of \(total / 1_000_000) MB"
        case .checking: "Checking that Homebrew signed it and Apple checked it…"
        case .opening: "Opening Apple’s Installer…"
        }
    }

    /// The button: starts one install that Cancel can stop. A second click while it runs does nothing.
    func startInstall() {
        guard canInstallForMe, !installing else { return }
        installStep = .finding
        installTask = Task { await runInstall() }
    }

    /// Stops the download and deletes it. Once Apple's Installer is open there is nothing to cancel here.
    func cancelInstall() { installTask?.cancel() }

    /// Downloads, checks and opens Homebrew's installer, then says what happened in one sentence.
    /// Homebrew itself is installed by the user in Apple's Installer; `becameActive` looks again.
    private func runInstall() async {
        note = nil
        let (steps, feed) = AsyncStream.makeStream(of: HomebrewPkgProgress.self)
        let shown = Task {
            for await step in steps { installStep = step }
        }
        let setup = services.homebrew
        var failure: HomebrewPkgError?
        do {
            try await setup.installForUser { feed.yield($0) }
        } catch {
            failure = (error as? HomebrewPkgError) ?? .downloadFailed
        }
        feed.finish()
        await shown.value
        installStep = nil
        installTask = nil
        note = failure?.sentence ?? Self.installerOpenLine
        // Someone installed it meanwhile: move on.
        if failure == .alreadyInstalled { await check() }
    }

    // MARK: Words

    var needsTools: Bool { state?.status == .needsCommandLineTools }

    var title: String { needsTools ? "First, Install Apple’s Developer Tools" : "One-time setup" }

    var what: String {
        needsTools
            ? "Homebrew needs them. They are free, from Apple (Command Line Tools)."
            : "LightMac needs a free helper called Homebrew to install and update apps. Your Mac will ask for your password once."
    }

    var problem: String? { state?.problem }

    /// The warning says something new only when Homebrew is there but broken; "not installed" is what the title says.
    var showsProblem: Bool { state?.status != .notInstalled }

    /// Said after `what` only where `what` does not already say it.
    var password: String {
        needsTools
            ? "Apple’s installer asks for your admin password."
            : "Installing it is a standard Mac install: Apple’s Installer, or Terminal, asks for your admin password."
    }

    let after = "When it has finished, come back here: this screen checks again by itself."

    /// The fine print at the guide's foot. After a check that found nothing new, that check's own words take the place
    /// of `after`: they say the same and also what was found, so the two never stand one over the other.
    var footnote: String {
        if let note, let status = state?.status, note == Self.stillLine(status) { return note }
        return after
    }

    /// What the last button said (copied, the page is open, the Installer is open), when it is not the footnote.
    var feedback: String? { note == footnote ? nil : note }

    /// Homebrew's .pkg is for Apple silicon only. No macOS version is promised here: it changes.
    var canDownload: Bool {
        guard let state, !needsTools else { return false }
        return HomebrewGuide.installerFits(appleSilicon: state.appleSilicon)
    }

    var downloadNote: String? {
        guard state != nil, !needsTools else { return nil }
        return canDownload
            ? "If the installer does not work on this Mac, copy the Terminal command instead."
            : "Homebrew’s installer package is for Apple silicon Macs. On this Mac, use the Terminal command."
    }

    let downloadTitle = "Download Installer"
    let downloadHelp = "Opens Homebrew’s official download page in your browser."
    let copyTitle = "Copy Terminal Command"
    var copyHelp: String { "Copies \(command) to paste into Terminal." }

    var command: String { needsTools ? HomebrewGuide.commandLineToolsCommand : HomebrewGuide.terminalCommand }

    // MARK: Hand-offs. These three only open a page, copy, or open Terminal.

    func download() {
        guard canDownload else { return }
        services.handOff.open(HomebrewGuide.installerPage)
        note = "The download page is open in your browser. Open the .pkg file it gives you."
    }

    func copyCommand() {
        services.handOff.copy(command)
        note = "Copied. Paste it into Terminal, press Return, and follow what it asks."
    }

    func openTerminal() { services.handOff.openTerminal() }
}
