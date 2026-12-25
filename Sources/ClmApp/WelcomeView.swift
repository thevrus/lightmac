import CleanKit
import SwiftUI

/// The first run, over the whole window: see `WelcomeModel`. One button a screen, and a quiet way past the two that ask
/// for something.
struct WelcomeView: View {
    @Environment(AppModel.self) private var app
    var model: WelcomeModel

    var body: some View {
        WelcomePage {
            switch model.step {
            case .hello: hello
            case .undo: undo
            case .access: access
            }
        }
        .environment(\.inHero, true)
    }

    // MARK: What it does

    @ViewBuilder private var hello: some View {
        WelcomeWords(
            title: L10n.t("Welcome to LightMac"), line: L10n.t("More free space on your Mac, without losing anything you need."))
        VStack(alignment: .leading, spacing: Space.section) {
            WelcomePoint(
                symbol: "sparkles", tone: Hue.pink, title: L10n.t("Clean"),
                line: L10n.t("Removes files your apps can make again."))
            WelcomePoint(
                symbol: "square.grid.2x2", tone: Hue.blue, title: L10n.t("Apps"),
                line: L10n.t("Uninstalls an app together with the files it leaves behind."))
            WelcomePoint(
                symbol: "chart.pie", tone: Hue.teal, title: L10n.t("Space"),
                line: L10n.t("Shows what fills your disk."))
        }
        CleanPrimaryButton(title: L10n.t("Continue")) { model.next() }
        Text(SafetyNote.line).detail().multilineTextAlignment(.center).heroLine()
    }

    // MARK: Try Undo

    @ViewBuilder private var undo: some View {
        WelcomeWords(title: model.trial == .back ? L10n.t("It came back") : L10n.t("Try Undo first"), line: trialLine)
        TrashTrial(
            at: place, name: WelcomeModel.testName, home: L10n.t("On your Mac"), trash: L10n.t("Trash"))
        trialButton
        Button(L10n.t("Skip")) { Task { await model.leaveTrial() } }
            .keyboardShortcut(.cancelAction)
            .heroLinks()
            // Kept in place so nothing moves when it is not needed.
            .opacity(canSkip ? 1 : 0).disabled(!canSkip).accessibilityHidden(!canSkip)
    }

    private var place: TrashTrial.Place {
        switch model.trial {
        // Put back is shown once it is back, not when it is pressed.
        case .inTrash, .returning: .trash
        case .ready, .moving, .back, .failed: .home
        }
    }

    private var canSkip: Bool {
        switch model.trial {
        case .ready, .inTrash, .failed: true
        case .moving, .returning, .back: false
        }
    }

    private var trialLine: String {
        switch model.trial {
        case .ready, .moving: L10n.t("Clean moves files to the Trash. Try it with this test file.")
        case .inTrash, .returning:
            if let stuck = model.stuck { L10n.t("It could not go back: %@", stuck) } else { L10n.t("It is in the Trash. Now put it back.") }
        case .back: L10n.t("You get the same Undo after every clean.")
        case .failed(let why): L10n.t("The test file did not move: %@", why)
        }
    }

    @ViewBuilder private var trialButton: some View {
        switch model.trial {
        // Return never presses a move to the Trash, here either.
        case .ready, .failed: CleanRemoveButton(title: L10n.t("Move to Trash")) { await model.moveToTrash() }
        case .moving: CleanRemoveButton(title: L10n.t("Move to Trash"), busy: true) {}
        case .inTrash: CleanPrimaryButton(title: L10n.t("Put It Back")) { await model.putBack() }
        case .returning: CleanPrimaryButton(title: L10n.t("Put It Back"), busy: true) {}
        case .back: CleanPrimaryButton(title: L10n.t("Continue")) { await model.leaveTrial() }
        }
    }

    // MARK: Full Disk Access

    /// Also true when it cannot be told: then there is nothing to ask for.
    private var allowed: Bool { app.fullDiskAccess != false }

    @ViewBuilder private var access: some View {
        WelcomeWords(
            title: allowed ? L10n.t("Ready to scan") : L10n.t("Let LightMac see your whole disk"),
            line: allowed
                ? L10n.t("Scanning only looks. Nothing moves until you click Clean.")
                : L10n.t("macOS locks some folders. With Full Disk Access, LightMac can find more to clean. Your files stay on your Mac."))
        if allowed {
            CleanPrimaryButton(title: doneTitle) { model.finish() }
        } else {
            VStack(alignment: .leading, spacing: Space.section) {
                WelcomePoint(
                    symbol: "switch.2", tone: Hue.green, title: L10n.t("Turn on the switch beside LightMac"),
                    line: L10n.t("The button below opens the right page in System Settings."))
                WelcomePoint(
                    symbol: "arrow.clockwise", tone: Hue.blue, title: L10n.t("If macOS asks, choose Quit & Reopen"),
                    line: L10n.t("LightMac opens again on this screen."))
            }
            CleanPrimaryButton(title: L10n.t("Open System Settings")) { app.openAccessSettings() }
            Button(model.offersApps ? L10n.t("Continue without it") : L10n.t("Scan without it")) { model.finish() }.heroLinks()
                // The switch is in another window: the words here follow it without a click.
                .task {
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(2))
                        app.checkAccess()
                    }
                }
        }
    }

    private var doneTitle: String { model.offersApps ? L10n.t("Pick Your Apps") : L10n.t("Scan your Mac") }
}
