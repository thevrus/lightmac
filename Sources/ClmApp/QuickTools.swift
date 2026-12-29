import AppKit
import CleanKit
import SwiftUI

// Small tools that sit outside the main path: in the Tools menu and the menu bar panel. None removes a file.

/// Finder's desktop icons, on or off. Finder reads the setting when it starts, so changing it restarts Finder.
struct DesktopIcons {
    var read: @MainActor () -> Bool
    /// False when Finder could not be restarted: the setting is saved, the desktop shows it after the next login.
    var write: @MainActor (_ hidden: Bool) -> Bool

    static let live = DesktopIcons(
        read: {
            // Unset means shown, as Finder treats it.
            let value = CFPreferencesCopyAppValue("CreateDesktop" as CFString, "com.apple.finder" as CFString)
            return (value as? Bool) == false || (value as? String).map { ["0", "false", "no"].contains($0.lowercased()) } == true
        },
        write: { hidden in
            CFPreferencesSetAppValue(
                "CreateDesktop" as CFString, (hidden ? kCFBooleanFalse : kCFBooleanTrue), "com.apple.finder" as CFString)
            CFPreferencesAppSynchronize("com.apple.finder" as CFString)
            return Finder.restart()
        })
}

extension DesktopIcons {
    /// For tests and screenshot runs: Finder is never touched.
    @MainActor static func inMemory(hidden: Bool = false) -> DesktopIcons {
        @MainActor final class Box {
            var hidden: Bool
            init(_ hidden: Bool) { self.hidden = hidden }
        }
        let box = Box(hidden)
        return DesktopIcons(
            read: { box.hidden },
            write: {
                box.hidden = $0
                return true
            })
    }
}

@MainActor @Observable
final class QuickTools {
    /// What the desktop shows, read back from Finder's setting so the menu says what is true.
    private(set) var desktopHidden: Bool
    /// The question before Finder restarts. The main window shows it.
    var question: ListedQuestion?
    /// Said when Finder did not restart. The main window shows it with OK.
    var failure: String?
    /// True while Eject All Disks waits on the disks.
    private(set) var ejecting = false
    /// True while Internet Speed runs; the last result after it.
    private(set) var testingSpeed = false
    private(set) var speed: SpeedResult?
    /// What a tool just did, for the Tools page's toast: "Ejected 1 disk".
    var notice: SuccessNotice?
    private let desktop: DesktopIcons
    private let mac: MacTools
    private let quitter: AppQuitter
    /// How long an app gets to quit: it may be asking about unsaved work.
    private let patience: Duration

    init(desktop: DesktopIcons, mac: MacTools = .inMemory(), quitter: AppQuitter = .fake(), patience: Duration = .seconds(30)) {
        self.desktop = desktop
        self.mac = mac
        self.quitter = quitter
        self.patience = patience
        desktopHidden = desktop.read()
    }

    /// Reads the desktop setting again: another app may have changed it.
    func refresh() { desktopHidden = desktop.read() }

    func ejectDisks() {
        guard !ejecting else { return }
        ejecting = true
        Task {
            let result = await mac.ejectDisks()
            ejecting = false
            tell(result)
        }
    }

    /// A toast, or the question when it is known what holds the disk.
    private func tell(_ result: EjectResult) {
        if let busy = result.busy, !busy.holders.isEmpty {
            question = inUse(busy, ejected: result.ejected)
        } else {
            notice = SuccessNotice(text: Self.ejectWords(result))
        }
    }

    /// Names what holds the disk. Offers to quit it only when that can work: every holder is an app that may be asked.
    /// A tool in a Terminal window, or a copy Finder is making, is the person's to end.
    private func inUse(_ disk: BusyDisk, ejected: Int) -> ListedQuestion {
        let apps = disk.holders.compactMap(\.app).filter { quitter.canQuit($0) }
        let canQuitAll = apps.count == disk.holders.count
        return ListedQuestion(
            title: ejected > 0
                ? L10n.t("Ejected %lld. “%@” is in use.", ejected, disk.name) : L10n.t("“%@” is in use", disk.name),
            message: canQuitAll
                ? L10n.t("Quit what is using it, then eject. An app can ask you to save first.")
                : L10n.t("Close what is using it, then eject again."),
            rows: disk.holders.map { Self.row($0, on: disk) },
            button: canQuitAll ? L10n.t("Quit and Eject") : nil
        ) { [weak self] in self?.quitAndEject(apps, disk: disk) }
    }

    static func row(_ holder: DiskHolder, on disk: BusyDisk) -> ListedQuestion.Row {
        let first = holder.paths.first ?? disk.mount
        let rest = first.dropFirst(disk.mount.count).drop { $0 == "/" }
        let place = rest.isEmpty ? disk.name : String(rest)
        return ListedQuestion.Row(
            path: holder.app ?? first,
            note: holder.paths.count > 1
                ? L10n.t("Using %@ and %lld more", place, holder.paths.count - 1) : L10n.t("Using %@", place),
            name: holder.inside.map { L10n.t("%@ running in %@", holder.name, $0) } ?? holder.name)
    }

    /// Answered yes: asks only the apps the question named to quit, as ⌘Q does, waits for them, then ejects. An app
    /// that stays open (its save question was cancelled) keeps its disk, and nothing is forced.
    private func quitAndEject(_ apps: [String], disk: BusyDisk) {
        guard !ejecting else { return }
        ejecting = true
        Task {
            defer { ejecting = false }
            for app in apps { _ = quitter.quit(app) }
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: patience)
            while apps.contains(where: { quitter.canQuit($0) }), clock.now < deadline { try? await Task.sleep(for: .milliseconds(200)) }
            if let open = apps.first(where: { quitter.canQuit($0) }) {
                let name = disk.holders.first { $0.app == open }?.name ?? ""
                notice = SuccessNotice(text: L10n.t("%@ is still open, so “%@” was not ejected.", name, disk.name))
                return
            }
            var result = await mac.ejectDisks()
            // macOS can take a moment to let go after an app quits.
            for _ in 0..<2 where result.busy?.mount == disk.mount {
                try? await Task.sleep(for: .seconds(1))
                let again = await mac.ejectDisks()
                result = EjectResult(ejected: result.ejected + again.ejected, busy: again.busy)
            }
            tell(result)
        }
    }

    static func ejectWords(_ result: EjectResult) -> String {
        if let busy = result.busy?.name {
            return result.ejected == 0
                ? L10n.t("macOS may still be using “%@”. Wait a moment, then try again.", busy)
                : L10n.t("Ejected %lld. “%@” is in use.", result.ejected, busy)
        }
        switch result.ejected {
        case 0: return L10n.t("No disks to eject")
        case 1: return L10n.t("Ejected 1 disk. It is safe to unplug.")
        default: return L10n.t("Ejected %lld disks. They are safe to unplug.", result.ejected)
        }
    }

    /// Runs macOS's own speed test, about 15 seconds. The figures stay on the tile; the toast says what they mean.
    func testSpeed() {
        guard !testingSpeed else { return }
        testingSpeed = true
        Task {
            let result = await mac.speedTest()
            testingSpeed = false
            if let result {
                speed = result
                notice = SuccessNotice(text: "\(result.figures). \(result.verdict)")
            } else {
                failure = L10n.t("The speed test didn’t finish. Check that this Mac is online, then try again.")
            }
        }
    }

    var desktopTitle: String { desktopHidden ? "Show Desktop Icons" : "Hide Desktop Icons" }

    /// Asks first: Finder restarts, which stops a copy that is running. Never at launch or from a banner.
    func askDesktop() {
        let hide = !desktopHidden
        question = ListedQuestion(
            title: hide ? "Hide Desktop Icons?" : "Show Desktop Icons?",
            message: (hide ? "Your files stay where they are. " : "")
                + "Finder restarts to do this, which stops any copy in progress.",
            rows: [], button: hide ? "Hide icons" : "Show Icons"
        ) { [weak self] in self?.setDesktop(hidden: hide) }
    }

    func setDesktop(hidden: Bool) {
        if !desktop.write(hidden) {
            failure = "Finder didn’t restart. The change takes effect after you log out and back in."
        }
        desktopHidden = desktop.read()
    }
}

extension Finder {
    /// Finder reads its settings when it starts, so a change restarts it. macOS starts Finder again by itself.
    @MainActor static func restart() -> Bool {
        let restart = Process()
        restart.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        restart.arguments = ["Finder"]
        do {
            try restart.run()
            restart.waitUntilExit()
        } catch {
            NSLog("LightMac: could not restart Finder: \(error)")
            return false
        }
        if restart.terminationStatus != 0 { NSLog("LightMac: killall Finder exited \(restart.terminationStatus)") }
        return restart.terminationStatus == 0
    }
}

struct ToolsCommands: Commands {
    var model: AppModel

    var body: some Commands {
        CommandMenu("Tools") {
            let awake = KeepAwake.shared
            Toggle("Keep screen on", isOn: Binding(get: { awake.isOn }, set: { _ in awake.toggle() }))
            Button("Clean screen") { ScreenWipe.shared.start() }
            Button(model.tools.desktopTitle + "…") {
                model.openMainWindow()
                model.tools.askDesktop()
            }
            // Its question would open over the first run.
            .disabled(model.welcome != nil)
            Divider()
            if model.showsAITools {
                Button("AI Tools") {
                    model.go(.clean, route: [.page(.ai)])
                    model.openMainWindow()
                }
                .disabled(model.welcome != nil)
            }
            Button("Open Speed Up") {
                model.go(.speedUp)
                model.openMainWindow()
            }
            // The first run covers the pages these two open.
            .disabled(model.welcome != nil)
        }
    }
}
