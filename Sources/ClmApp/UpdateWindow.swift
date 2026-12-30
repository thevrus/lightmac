import AppKit
import SwiftUI

/// Where an update of LightMac itself has got to. One window shows them all, so a check that finds something
/// changes in place.
enum UpdateStage: Equatable {
    case checking
    /// The check or the install is over and there is nothing to choose: up to date, or what went wrong.
    case ended(title: String, detail: String)
    case found(version: String?, notes: String, canInstall: Bool)
    /// `fraction` is nil while the length is not known. Work that cannot be cancelled can still be hidden: no stage
    /// holds the person.
    case working(title: String, fraction: Double?, canCancel: Bool)
    /// Everything waits for the app to quit, which it may refuse while Homebrew runs or files move.
    case quitting
}

@MainActor @Observable
final class UpdateWindowModel {
    var stage = UpdateStage.checking
    /// The version running now, said under the first words.
    var version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    @ObservationIgnored var install: () -> Void = {}
    /// Asks the app to quit again, after it refused.
    @ObservationIgnored var quit: () -> Void = {}
    /// Cancel, Hide, Later and OK all end here.
    @ObservationIgnored var close: () -> Void = {}
}

/// Laid out as a macOS alert: the icon, the words under it from the same edge, and the buttons across the foot. Every
/// stage is this one layout, so the icon and the words hold still from one to the next.
struct UpdateView: View {
    var model: UpdateWindowModel

    var body: some View {
        VStack(alignment: .leading, spacing: Space.group) {
            Image(nsImage: Plush.icon).resizable().scaledToFit()
                .frame(width: Look.updateIcon, height: Look.updateIcon)
                .padding(-Look.updateIconMargin)
                .accessibilityHidden(true)
            // The words name the stage: a new one fades in where it stays, and a bar that fills starts nothing.
            stage.id(title).settles()
        }
        .padding(Look.sheetPadding)
        .frame(width: Look.updateWidth)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var stage: some View {
        VStack(alignment: .leading, spacing: Space.group) {
            VStack(alignment: .leading, spacing: Space.line) {
                Text(title).font(Type.heading).foregroundStyle(Look.warmInk).accessibilityAddTraits(.isHeader)
                if let detail, !detail.isEmpty {
                    Text(detail).font(Type.detail).foregroundStyle(Look.warmMuted).monospacedDigit()
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            switch model.stage {
            case .checking, .quitting: ProgressView().progressViewStyle(.linear).accessibilityLabel(title)
            case .working(_, let fraction, _): ProgressView(value: fraction).progressViewStyle(.linear).accessibilityLabel(title)
            case .found(_, let notes, _) where !notes.isEmpty: UpdateNotes(text: notes)
            case .found, .ended: EmptyView()
            }
            AlertButtons(main: main, other: other)
        }
    }

    var title: String {
        switch model.stage {
        case .checking: L10n.t("Checking for updates…")
        case .ended(let title, _), .working(let title, _, _): title
        case .quitting: L10n.t("Quitting so the update can finish…")
        case .found(let version, _, _):
            version.map { L10n.t("Version %@ is available", $0) } ?? L10n.t("The update is ready")
        }
    }

    var detail: String? {
        switch model.stage {
        case .checking, .found: model.version.map { L10n.t("You have version %@", $0) }
        case .ended(_, let detail): detail
        // What Later means here: the update is ready, and goes in at the next quit, whoever asks for it.
        case .quitting: L10n.t("The update installs when LightMac quits.")
        case .working: nil
        }
    }

    private var main: AlertButtons.Choice? {
        switch model.stage {
        case .found(_, _, true): .init(title: L10n.t("Install and relaunch")) { model.install() }
        case .quitting: .init(title: L10n.t("Quit and install")) { model.quit() }
        case .ended, .found: .init(title: L10n.t("OK")) { model.close() }
        case .checking, .working: nil
        }
    }

    private var other: AlertButtons.Choice? {
        switch model.stage {
        case .checking, .working(_, _, true): .init(title: L10n.t("Cancel")) { model.close() }
        case .working: .init(title: L10n.t("Hide")) { model.close() }
        case .found(_, _, true), .quitting: .init(title: L10n.t("Later")) { model.close() }
        case .ended, .found: nil
        }
    }
}

/// What is new, to read and copy: as tall as its words, and past a point it scrolls.
private struct UpdateNotes: View {
    var text: String

    var body: some View {
        ScrollView {
            Text(text).font(Type.detail).foregroundStyle(Look.warmInk).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.item)
        }
        .scrollBounceBehavior(.basedOnSize)
        .fadesWhereMoreHides()
        .frame(maxHeight: Look.updateNotes)
        .fixedSize(horizontal: false, vertical: true)
        .background(Look.warmTrack, in: RoundedRectangle(cornerRadius: Look.cardRadius, style: .continuous))
    }
}

/// The window the update stages are drawn in. It only shows and reports presses; `ReleaseUpdater` decides.
@MainActor
final class UpdateWindow: NSObject, NSWindowDelegate {
    let model = UpdateWindowModel()
    var onInstall: (() -> Void)?
    var onQuit: (() -> Void)?
    /// The person closed or cancelled whatever was showing.
    var onClose: (() -> Void)?
    private(set) var window: NSWindow?
    /// Waiting for the person to have read an `ended` stage.
    private var reading: CheckedContinuation<Void, Never>?

    override init() {
        super.init()
        model.install = { [weak self] in self?.onInstall?() }
        model.quit = { [weak self] in self?.onQuit?() }
        model.close = { [weak self] in self?.window?.close() }
    }

    /// `asked` is false for what a check in the background found: it is seen, over the other windows, but takes neither
    /// the focus nor the keys from what the person is doing.
    func show(_ stage: UpdateStage, asked: Bool = true) {
        finishReading()
        model.stage = stage
        orderFront(asked: asked)
    }

    /// Shows how it ended and returns once the person has closed it: Sparkle takes the window down right after.
    func showEnd(title: String, detail: String) async {
        show(.ended(title: title, detail: detail))
        await withCheckedContinuation { reading = $0 }
    }

    /// Moves the bar of the work on screen; never brings a window back that the person closed.
    func setFraction(_ fraction: Double?) {
        guard case .working(let title, _, let canCancel) = model.stage else { return }
        model.stage = .working(title: title, fraction: fraction, canCancel: canCancel)
    }

    func orderFront(asked: Bool = true) {
        let window = window ?? makeWindow()
        fit(window, isNew: self.window == nil)
        self.window = window
        guard asked else { return window.orderFrontRegardless() }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    /// The stage's own height, the top edge staying where the person left it, unless the buttons would then stand below
    /// the screen. A window on screen grows with what fades in, unless the Mac asks for less motion.
    private func fit(_ window: NSWindow, isNew: Bool) {
        let view = UpdateView(model: model)
        let size = NSHostingController(rootView: view).sizeThatFits(in: CGSize(width: Look.updateWidth, height: 0))
        guard !isNew else {
            window.setContentSize(size)
            window.center()
            return
        }
        var frame = window.frame
        frame.origin.y += frame.height - size.height
        frame.size = size
        if let screen = window.screen { frame.origin.y = max(frame.origin.y, screen.visibleFrame.minY) }
        guard window.isVisible else { return window.setFrame(frame, display: false) }
        // The window was read out when it opened; what it says now is not, by itself.
        AccessibilityNotification.Announcement([view.title, view.detail].compactMap(\.self).joined(separator: "\n")).post()
        // macOS runs no animation for a window nobody can see, as behind a locked screen: it would keep its old size.
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, window.occlusionState.contains(.visible) else {
            return window.setFrame(frame, display: true)
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.window
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().setFrame(frame, display: true)
        }
    }

    /// Takes the window down without telling `onClose`: nobody pressed anything.
    func closeQuietly() {
        window?.orderOut(nil)
        finishReading()
    }

    func windowWillClose(_ notification: Notification) {
        if reading != nil { finishReading() } else { onClose?() }
    }

    private func finishReading() {
        let waiting = reading
        reading = nil
        waiting?.resume()
    }

    private func makeWindow() -> NSWindow {
        // Held to the top while the window grows or shrinks around it.
        let host = NSHostingController(
            rootView: UpdateView(model: model).frame(minHeight: .zero, maxHeight: .infinity, alignment: .top).background { GlassBackdrop() }
        )
        // `fit` sizes the window, so a change of stage can move.
        host.sizingOptions = []
        // The content runs under the clear title bar; counted as well, its height would be left empty at the foot.
        host.safeAreaRegions = []
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        // The words are in the window; the title stays for the Window menu and VoiceOver.
        window.title = L10n.t("Check for updates")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // As an alert: every way out is a button with its words.
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = true
        }
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        return window
    }
}
