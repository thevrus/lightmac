// LightMac's own updates. Sparkle 2 (MIT) when that package is linked; nothing otherwise.
// One HTTPS feed. The EdDSA public key is the Info.plist key SUPublicEDKey.
// Release notes are plain text. A new version has one Install and relaunch button.
// Nothing is downloaded or installed until that button is pressed.
import Foundation

enum UpdateFeed {
    /// Said on the Updates page when Sparkle is not part of the build.
    static let notSetUpNote = "Updates are not set up in this build."
    /// GitHub serves this only when the release assets are public. The repo is private until the owner changes that.
    static let url = "https://github.com/thevrus/lightmac/releases/latest/download/appcast.xml"
    static let publicKeyName = "SUPublicEDKey"
    /// Written into the generated Info.plist until `generate_keys` output replaces it. Not a key.
    static let publicKeyPlaceholder = "REPLACE_WITH_EDDSA_PUBLIC_KEY"
    /// Sparkle's user-defaults key for the Settings toggle. The same key the framework reads.
    static let automaticChecksKey = "SUEnableAutomaticChecks"
    /// When the last check finished, written by `ReleaseUpdater` so Settings can say when it last looked.
    static let lastCheckKey = "lastUpdateCheckAt"
    /// Once a day. Sparkle's own default, also set in the generated Info.plist.
    static let checkInterval: TimeInterval = 86_400

    /// The one feed this app will ask for. Anything else, including a non-HTTPS URL, is refused.
    static func allowed(_ raw: String) -> String? {
        guard raw == url, let parsed = URL(string: raw), parsed.scheme == "https", parsed.host == "github.com" else { return nil }
        return raw
    }

    /// Sparkle reads the public key from the bundle. The placeholder must not be treated as a real key.
    static func keyIsReal(_ key: String?) -> Bool {
        guard let key, key != publicKeyPlaceholder, key.count >= 40 else { return false }
        return key.allSatisfy { $0.isLetter || $0.isNumber || $0 == "+" || $0 == "/" || $0 == "=" }
    }

    /// Release notes as plain text. Tags are dropped here. The HTML importer is not used: it would
    /// fetch images and style sheets from whatever host an unsigned appcast named.
    static func plainNotes(_ raw: String) -> String {
        var text = ""
        var index = raw.startIndex
        while index < raw.endIndex {
            if raw[index] == "<" {
                guard let end = raw[index...].firstIndex(of: ">") else {
                    text.append(contentsOf: raw[index...])
                    break
                }
                let inside = raw[raw.index(after: index)..<end]
                let name = inside.drop { $0 == "/" || $0 == "!" }.prefix { $0.isLetter }.lowercased()
                let heading = name.count == 2 && name.hasPrefix("h")
                if name == "br" || name == "p" || name == "div" || name == "li" || name == "tr" || heading {
                    text.append("\n")
                }
                index = raw.index(after: end)
                continue
            }
            if raw[index] == "&", let semi = raw[index...].firstIndex(of: ";"), raw.distance(from: index, to: semi) <= 8 {
                let token = String(raw[raw.index(after: index)..<semi])
                if let decoded = decodeEntity(token) {
                    text.append(decoded)
                    index = raw.index(after: semi)
                    continue
                }
            }
            text.append(raw[index])
            index = raw.index(after: index)
        }
        var lines: [String] = []
        var blank = 0
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let collapsed = line.split { $0 == " " || $0 == "\t" || $0 == "\r" }.joined(separator: " ")
            if collapsed.isEmpty {
                blank += 1
                if blank == 1, !lines.isEmpty { lines.append("") }
            } else {
                blank = 0
                lines.append(collapsed)
            }
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    private static func decodeEntity(_ token: String) -> String? {
        switch token {
        case "amp": return "&"
        case "lt": return "<"
        case "gt": return ">"
        case "quot": return "\""
        case "apos", "#39": return "'"
        case "nbsp": return " "
        default:
            if token.hasPrefix("#x"), let value = UInt32(token.dropFirst(2), radix: 16), let scalar = UnicodeScalar(value) {
                return String(scalar)
            }
            if token.hasPrefix("#"), let value = UInt32(token.dropFirst()), let scalar = UnicodeScalar(value) {
                return String(scalar)
            }
            return nil
        }
    }
}

#if canImport(Sparkle)
    import AppKit
    import Sparkle
    import SwiftUI

    /// Sparkle's driver, with our window in front of it. The framework still downloads, checks the EdDSA
    /// signature, and installs. This type only decides when the user has said yes.
    @MainActor
    final class ReleaseUpdater: NSObject, ObservableObject, SPUUpdaterDelegate, SPUUserDriver {
        @Published private(set) var canCheck = false
        /// When the last check finished (manual or automatic), and the version it found, if any. Settings'
        /// "up to date" line reads only these: no check, no claim.
        @Published private(set) var lastCheck: Date?
        @Published private(set) var readyVersion: String?
        /// The last finished check found nothing to install. Cleared when a check starts or finds one.
        @Published private(set) var foundNothing = false
        private var updater: SPUUpdater!
        @Published private(set) var started = false
        private var watch: NSKeyValueObservation?
        private let panel = UpdatePanel()
        private var pending: ((SPUUserUpdateChoice) -> Void)?
        private var afterInstall: ((SPUUserUpdateChoice) -> Void)?
        private var wantsInstall = false
        private var downloadCancel: (() -> Void)?
        private var checking: NSWindow?
        private var checkingCancel: (() -> Void)?
        private var expected: UInt64 = 0
        private var received: UInt64 = 0

        override init() {
            super.init()
            lastCheck = UserDefaults.standard.object(forKey: UpdateFeed.lastCheckKey) as? Date
            updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self)
            panel.onInstall = { [weak self] in self?.installClicked() }
            panel.onCancel = { [weak self] in self?.cancelDownload() }
            panel.onUserClose = { [weak self] in self?.userClosed() }
        }

        /// Sparkle keeps the delegate weakly. The app holds this object for the whole run.
        func feedURLString(for updater: SPUUpdater) -> String? {
            UpdateFeed.allowed(UpdateFeed.url)
        }

        /// Sparkle 2.10.1 (`SPUUIBasedUpdateDriver`) downloads `releaseNotesLink` unless this returns false.
        /// Inline `itemDescription` is already on the appcast item. A linked file would be a GET to whatever host the feed named.
        func updater(_ updater: SPUUpdater, shouldDownloadReleaseNotesForUpdate updateItem: SUAppcastItem) -> Bool {
            false
        }

        func start() {
            guard !started else { return }
            guard UpdateFeed.allowed(UpdateFeed.url) != nil else { return }
            let key = Bundle.main.object(forInfoDictionaryKey: UpdateFeed.publicKeyName) as? String
            guard UpdateFeed.keyIsReal(key) else { return }
            do {
                try updater.start()
            } catch {
                return
            }
            started = true
            // No Settings control for this. A silent download is not offered, and a stored "yes" is turned back off.
            if updater.automaticallyDownloadsUpdates { updater.automaticallyDownloadsUpdates = false }
            watch = updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor in
                    guard let self, self.started else { return }
                    self.canCheck = self.updater.canCheckForUpdates
                }
            }
        }

        var checksAutomatically: Bool {
            if started { return updater.automaticallyChecksForUpdates }
            return storedChecks
        }

        /// Called only when the user moves the Settings toggle.
        func setChecksAutomatically(_ on: Bool) {
            if started {
                updater.automaticallyChecksForUpdates = on
            } else {
                UserDefaults.standard.set(on, forKey: UpdateFeed.automaticChecksKey)
            }
        }

        func check() {
            guard started else { return }
            readyVersion = nil
            foundNothing = false
            updater.checkForUpdates()
        }

        /// The check cycle finished. Stamp the time only when it truly finished: no error, or nothing to
        /// install (SUNoUpdateError, 1001 in SUSparkleErrorDomain). A failed check stamps nothing.
        func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
            if let error {
                let nsError = error as NSError
                guard nsError.domain == SUSparkleErrorDomain, nsError.code == 1001 else { return }
            }
            let now = Date()
            UserDefaults.standard.set(now, forKey: UpdateFeed.lastCheckKey)
            Task { @MainActor in self.lastCheck = now }
        }

        /// No valid update. Up to date only when on the latest version (or newer): too old or too new an OS
        /// is not up to date, it is stuck.
        func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
            let reason = ((error as NSError).userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber)?.intValue
            Task { @MainActor in
                self.readyVersion = nil
                self.foundNothing = reason == 1 || reason == 2
            }
        }

        func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
            let version = item.displayVersionString
            Task { @MainActor in
                self.readyVersion = version
                self.foundNothing = false
            }
        }

        private var storedChecks: Bool {
            let defaults = UserDefaults.standard
            if defaults.object(forKey: UpdateFeed.automaticChecksKey) == nil { return true }
            return defaults.bool(forKey: UpdateFeed.automaticChecksKey)
        }

        func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
            // The bundle's Info.plist already turns checks on. If Sparkle still asks, checks stay on and
            // downloading stays off. System profiling stays off.
            let downloading = NSNumber(value: false)
            reply(
                SUUpdatePermissionResponse(automaticUpdateChecks: true, automaticUpdateDownloading: downloading, sendSystemProfile: false))
        }

        func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
            checkingCancel = cancellation
            let window = checking ?? makeCheckingWindow()
            checking = window
            window.center()
            window.makeKeyAndOrderFront(nil)
        }

        func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
            closeChecking()
            wantsInstall = false
            downloadCancel = nil
            pending = reply
            afterInstall = nil
            expected = 0
            received = 0
            let notes = notes(from: appcastItem.itemDescription)
            panel.showChoice(version: appcastItem.displayVersionString, notes: notes, canInstall: !appcastItem.isInformationOnlyUpdate)
        }

        /// Required by `SPUUserDriver`. Sparkle 2.10.1 only calls these after it has already downloaded
        /// `releaseNotesLink`. `shouldDownloadReleaseNotesForUpdate` returns false, so that download does not start.
        /// Inline notes are the `itemDescription` shown above.
        func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}

        func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}

        func showUpdateNotFoundWithError(_ error: Error) async {
            closeChecking()
            tell(error.localizedDescription)
        }

        func showUpdaterError(_ error: Error) async {
            closeChecking()
            panel.closeQuietly()
            tell(error.localizedDescription)
        }

        func showDownloadInitiated(cancellation: @escaping () -> Void) {
            downloadCancel = cancellation
            expected = 0
            received = 0
            panel.showProgress(status: "Downloading the update…", cancellable: true)
        }

        func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
            expected = expectedContentLength
            received = 0
            panel.setFraction(0, indeterminate: expectedContentLength == 0)
        }

        func showDownloadDidReceiveData(ofLength length: UInt64) {
            received += length
            let fraction = expected > 0 ? min(1, Double(received) / Double(expected)) : 0
            panel.setFraction(fraction, indeterminate: expected == 0)
        }

        func showDownloadDidStartExtractingUpdate() {
            downloadCancel = nil
            panel.showProgress(status: "Preparing to relaunch…", cancellable: false)
        }

        func showExtractionReceivedProgress(_ progress: Double) {
            panel.setFraction(progress, indeterminate: false)
        }

        func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
            if wantsInstall {
                reply(.install)
            } else if pending == nil {
                pending = reply
                panel.showChoice(version: nil, notes: nil, canInstall: true)
            } else {
                afterInstall = reply
            }
        }

        func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void)
        {
            downloadCancel = nil
            let line = applicationTerminated ? "Installing and relaunching…" : "Quitting so the update can finish…"
            panel.showProgress(status: line, cancellable: false)
        }

        func showUpdateInstalledAndRelaunched(_ relaunched: Bool) async {
            panel.closeQuietly()
        }

        func dismissUpdateInstallation() {
            pending = nil
            afterInstall = nil
            wantsInstall = false
            downloadCancel = nil
            panel.closeQuietly()
            closeChecking()
        }

        func showUpdateInFocus() {
            panel.orderFront()
        }

        private func installClicked() {
            wantsInstall = true
            let reply = pending
            let next = afterInstall
            pending = nil
            afterInstall = nil
            reply?(.install)
            next?(.install)
        }

        private func cancelDownload() {
            let cancel = downloadCancel
            downloadCancel = nil
            cancel?()
        }

        private func userClosed() {
            let cancel = downloadCancel
            downloadCancel = nil
            cancel?()
            guard !wantsInstall else { return }
            let reply = pending
            let next = afterInstall
            pending = nil
            afterInstall = nil
            reply?(.dismiss)
            next?(.dismiss)
        }

        private func notes(from text: String?) -> NSAttributedString {
            let plain = UpdateFeed.plainNotes(text ?? "")
            if plain.isEmpty { return NSAttributedString(string: "No release notes for this version.") }
            return NSAttributedString(string: plain)
        }

        private func tell(_ text: String) {
            let alert = NSAlert()
            alert.messageText = text
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }

        private func closeChecking() {
            checkingCancel = nil
            checking?.orderOut(nil)
        }

        private func makeCheckingWindow() -> NSWindow {
            let window = NSWindow(
                contentRect: NSRect(origin: .zero, size: Look.updateCheck),
                styleMask: [.titled],
                backing: .buffered,
                defer: false
            )
            window.title = "Check for Updates"
            window.isReleasedWhenClosed = false
            let label = NSTextField(labelWithString: "Checking for updates…")
            let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelCheckClicked))
            cancel.bezelStyle = .rounded
            label.translatesAutoresizingMaskIntoConstraints = false
            cancel.translatesAutoresizingMaskIntoConstraints = false
            window.contentView?.addSubview(label)
            window.contentView?.addSubview(cancel)
            if let content = window.contentView {
                NSLayoutConstraint.activate([
                    label.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
                    label.centerYAnchor.constraint(equalTo: content.centerYAnchor),
                    cancel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
                    cancel.centerYAnchor.constraint(equalTo: content.centerYAnchor),
                ])
            }
            return window
        }

        @objc private func cancelCheckClicked() {
            let cancel = checkingCancel
            checkingCancel = nil
            checking?.orderOut(nil)
            cancel?()
        }
    }

    /// The update window: release notes, and one Install and relaunch button. Cancel replaces that button
    /// only while a download the user already accepted is still going.
    @MainActor
    private final class UpdatePanel: NSObject, NSWindowDelegate {
        var onInstall: (() -> Void)?
        var onCancel: (() -> Void)?
        var onUserClose: (() -> Void)?
        private let window: NSWindow
        private let status = NSTextField(labelWithString: "")
        private let notes = NSTextView()
        private let progress = NSProgressIndicator()
        private let button = NSButton()
        private var ignoreClose = false
        private var mode = Mode.choice

        private enum Mode { case choice, cancel }

        override init() {
            window = NSWindow(
                contentRect: NSRect(origin: .zero, size: Look.updatePrompt),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            super.init()
            window.delegate = self
            window.title = "Update available"
            window.isReleasedWhenClosed = false
            status.maximumNumberOfLines = 2
            status.lineBreakMode = .byWordWrapping
            notes.isEditable = false
            notes.isSelectable = true
            notes.isRichText = true
            notes.drawsBackground = false
            notes.textContainerInset = NSSize(width: 4, height: 4)
            notes.isVerticallyResizable = true
            notes.isHorizontallyResizable = false
            notes.autoresizingMask = [.width]
            notes.textContainer?.widthTracksTextView = true
            progress.minValue = 0
            progress.maxValue = 1
            progress.isIndeterminate = true
            progress.usesThreadedAnimation = false
            progress.isHidden = true
            button.bezelStyle = .rounded
            button.target = self
            button.action = #selector(buttonClicked)
            let scroll = NSScrollView()
            scroll.hasVerticalScroller = true
            scroll.drawsBackground = false
            scroll.borderType = .bezelBorder
            scroll.documentView = notes
            status.translatesAutoresizingMaskIntoConstraints = false
            scroll.translatesAutoresizingMaskIntoConstraints = false
            progress.translatesAutoresizingMaskIntoConstraints = false
            button.translatesAutoresizingMaskIntoConstraints = false
            guard let content = window.contentView else { return }
            content.addSubview(status)
            content.addSubview(scroll)
            content.addSubview(progress)
            content.addSubview(button)
            NSLayoutConstraint.activate([
                status.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
                status.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
                status.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
                scroll.topAnchor.constraint(equalTo: status.bottomAnchor, constant: 8),
                scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
                scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
                scroll.bottomAnchor.constraint(equalTo: progress.topAnchor, constant: -12),
                progress.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
                progress.trailingAnchor.constraint(equalTo: button.leadingAnchor, constant: -12),
                progress.centerYAnchor.constraint(equalTo: button.centerYAnchor),
                button.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
                button.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            ])
        }

        func showChoice(version: String?, notes replacement: NSAttributedString?, canInstall: Bool) {
            mode = .choice
            window.title = "Update available"
            if let version { status.stringValue = "Version \(version) is ready." }
            if let replacement { notes.textStorage?.setAttributedString(replacement) }
            progress.isHidden = true
            button.isHidden = !canInstall
            button.title = "Install and relaunch"
            button.keyEquivalent = "\r"
            orderFront()
        }

        func replaceNotes(_ replacement: NSAttributedString) {
            notes.textStorage?.setAttributedString(replacement)
        }

        func showProgress(status text: String, cancellable: Bool) {
            status.stringValue = text
            progress.isHidden = false
            progress.isIndeterminate = true
            progress.startAnimation(nil)
            button.isHidden = !cancellable
            if cancellable {
                mode = .cancel
                button.title = "Cancel"
                button.keyEquivalent = ""
            }
            orderFront()
        }

        func setFraction(_ fraction: Double, indeterminate: Bool) {
            progress.isIndeterminate = indeterminate
            if indeterminate { progress.startAnimation(nil) } else { progress.doubleValue = fraction }
        }

        func orderFront() {
            window.center()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
        }

        func closeQuietly() {
            ignoreClose = true
            window.orderOut(nil)
            ignoreClose = false
        }

        func windowWillClose(_ notification: Notification) {
            guard !ignoreClose else { return }
            onUserClose?()
        }

        @objc private func buttonClicked() {
            if mode == .cancel { onCancel?() } else { onInstall?() }
        }
    }

    @MainActor
    enum ReleaseUpdates {
        static let shared = ReleaseUpdater()
        static func start() { shared.start() }
    }

    struct CheckForUpdatesButton: View {
        @ObservedObject private var updates = ReleaseUpdates.shared

        var body: some View {
            Button("Check for Updates…") { updates.check() }
                .disabled(!updates.canCheck)
        }
    }

    /// The updates rows, shared by the Updates page and About's Updates group. "Up to date" is said only
    /// after a check finished finding nothing; the date alone never proves it.
    struct CheckForUpdatesSetting: View {
        var title: String? = nil
        @ObservedObject private var updates = ReleaseUpdates.shared
        @State private var automatic = true
        @State private var ready = false

        var body: some View {
            if updates.started {
                SettingsGroup(title: title) {
                    TiledRow(symbol: "arrow.clockwise", title: statusTitle, detail: statusDetail) {
                        Button(L10n.t("Check now")) { updates.check() }.disabled(!updates.canCheck)
                    }
                    TiledRow(
                        symbol: "arrow.clockwise", title: L10n.t("Check automatically"),
                        detail: L10n.t("Once a day, in the background. Nothing is installed until you click Install and relaunch.")
                    ) {
                        Toggle(L10n.t("Check automatically"), isOn: $automatic).labelsHidden()
                    }
                }
                .onAppear {
                    automatic = updates.checksAutomatically
                    ready = true
                }
                .onChange(of: automatic) { _, on in
                    guard ready, on != updates.checksAutomatically else { return }
                    updates.setChecksAutomatically(on)
                }
            } else {
                SettingsGroup(title: title) { Text(UpdateFeed.notSetUpNote).foregroundStyle(Look.muted).settingsRow() }
            }
        }

        private var statusTitle: String {
            if let version = updates.readyVersion { return L10n.t("Version %@ is available", version) }
            if updates.foundNothing { return L10n.t("LightMac is up to date") }
            return L10n.t("Check for updates")
        }

        private var statusDetail: String {
            guard let last = updates.lastCheck else {
                return automatic ? L10n.t("Once a day, in the background") : L10n.t("Not checked yet")
            }
            let words = RelativeDateTimeFormatter()
            words.dateTimeStyle = .named
            words.locale = L10n.locale
            return L10n.t("Last checked %@", words.localizedString(for: last, relativeTo: Date()))
        }
    }
#endif
