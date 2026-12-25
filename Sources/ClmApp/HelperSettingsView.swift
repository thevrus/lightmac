import AppKit
import SwiftUI

/// General: LightMac itself, how it looks, and where it stands on the Mac.
struct GeneralSettingsPage: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow
    @AppStorage(AppLanguage.defaultsKey) private var language = AppLanguage.system
    @State private var opensAtLogin = false
    @State private var awake = KeepAwake.shared

    var body: some View {
        @Bindable var settings = app.keep.settings
        @Bindable var look = app.settings
        SettingsColumn {
            SettingsGroup {
                HStack(spacing: Space.item) {
                    AppIconPicture(icon: app.settings.appIcon)
                    LabeledContent {
                        EmptyView()
                    } label: {
                        Text(verbatim: "LightMac")
                        Text(LightMacVersion.line)
                    }
                }
                .settingsRow()
                SettingsLink(title: L10n.t("Full Disk Access"), symbol: "internaldrive.fill", value: app.accessWord) {
                    app.settingsPage = .privacy
                }
                SettingsLink(title: L10n.t("About"), symbol: "info.circle") { app.settingsPage = .about }
                SettingsLink(title: L10n.t("Report a Problem"), symbol: "exclamationmark.bubble", mark: SettingsLink.outside) {
                    app.reportedItem = nil
                    app.reportRequest += 1
                    openWindow(id: ProblemReportWindow.id)
                }
            }
            SettingsGroup(title: L10n.t("Appearance")) {
                LookPicker(
                    title: L10n.t("Theme"), selection: $look.appearance, values: Appearance.allCases, name: \.title, schemes: \.schemes
                )
                .settingsRow()
                .onChange(of: look.appearance) { _, chosen in chosen.apply() }
                WindowColorPicker(
                    title: L10n.t("Window color"), detail: L10n.t("Tints the window and the sidebar."), selection: $look.windowColor
                )
                .settingsRow()
                PicturePicker(
                    title: L10n.t("App icon"), detail: L10n.t("Shows in the Dock while LightMac is open."), selection: $look.appIcon,
                    values: AppIconChoice.allCases, name: \.title,
                    ring: RoundedRectangle(cornerRadius: Look.settingsIconRing, style: .continuous)
                ) { AppIconPicture(icon: $0, side: Look.settingsIconChoice) }
                .settingsRow()
                .onChange(of: look.appIcon) { _, chosen in chosen.apply() }
                Choice(L10n.t("Language"), selection: $language, of: AppLanguage.allCases) { $0.title }
                    .settingsRow()
            }
            SettingsGroup(title: L10n.t("Startup")) {
                Toggle(L10n.t("Open at login"), isOn: Binding(get: { opensAtLogin }, set: { setLogin($0) })).settingsRow()
                Toggle(L10n.t("Show in the menu bar"), isOn: $settings.menuBarShown).settingsRow()
                Toggle(isOn: $settings.globalKey) {
                    Text(L10n.t("Open from any app with %@", GlobalKey.title))
                    Text(L10n.t("Brings LightMac forward with its search open."))
                }
                .settingsRow()
                .onChange(of: settings.globalKey) { _, on in
                    // Another app holds the key: the switch says so by going back off.
                    if !GlobalKey.set(on) { settings.globalKey = false }
                }
                if let failure = app.keep.loginFailure { Caution(failure) }
            }
            SettingsGroup(title: L10n.t("Utilities")) {
                TiledRow(
                    symbol: "cup.and.saucer.fill", title: L10n.t("Keep Screen On"),
                    detail: L10n.t("Stops the Mac and display from sleeping. Also in the menu bar panel")
                ) {
                    Toggle(L10n.t("Keep Screen On"), isOn: awakeBinding).labelsHidden()
                }
                TiledLinkRow(
                    symbol: "terminal.fill", title: L10n.t("Command-line tool"),
                    detail: L10n.t("Scan and clean from Terminal or scripts with the \"clm\" command")
                ) {
                    Image(systemName: "chevron.right").font(Type.tile).foregroundStyle(Look.warmMuted)
                } action: {
                    app.settingsPage = .developers
                }
                .accessibilityLabel(
                    L10n.t("Command-line tool") + ". " + L10n.t("Scan and clean from Terminal or scripts with the \"clm\" command"))
            }
        }
        .onAppear {
            opensAtLogin = app.keep.opensAtLogin
            app.checkAccess()
        }
        // It is changed in System Settings; look again when the user comes back.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in app.checkAccess() }
    }

    private func setLogin(_ on: Bool) {
        app.keep.setLogin(on)
        opensAtLogin = app.keep.opensAtLogin
    }

    /// The menu bar panel's own switch, shown here too: one assertion, both doors.
    private var awakeBinding: Binding<Bool> {
        Binding(get: { awake.isOn }, set: { _ in awake.toggle() })
    }
}

extension AppModel {
    /// Said only when a protected folder answered: macOS has no way to ask.
    var accessWord: String {
        switch diskAccess {
        case .granted: L10n.t("Allowed")
        case .denied: L10n.t("Not allowed")
        case .unknown, nil: ""
        }
    }
}

/// Privacy: what LightMac may read, and the one thing it may send.
struct PrivacySettingsPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        SettingsColumn {
            SettingsGroup {
                SettingsLink(
                    title: L10n.t("Full Disk Access"), symbol: "internaldrive.fill", value: app.accessWord, mark: SettingsLink.outside
                ) {
                    app.openAccessSettings()
                }
                .help(L10n.t("Opens System Settings > Privacy & Security > Full Disk Access."))
                SettingsFootnote(L10n.t("Lets LightMac read folders macOS protects, so it finds and measures everything."))
            }
            if app.analyticsAvailable {
                SettingsGroup {
                    Toggle(L10n.t("Share anonymous usage"), isOn: Binding(get: { app.settings.shareUsage }, set: { app.shareUsage($0) }))
                        .settingsRow()
                    SettingsFootnote(
                        L10n.t(
                            "Which screens you open and roughly how much you clean. Never file names, app names or anything you keep."
                        ))
                }
            }
        }
        .onAppear { app.checkAccess() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in app.checkAccess() }
    }
}

/// Trash: how long what Clean moved stays there.
struct TrashSettingsPage: View {
    @Environment(AppModel.self) private var app
    @State private var question: ListedQuestion?

    var body: some View {
        @Bindable var look = app.settings
        SettingsColumn {
            SettingsGroup {
                Toggle(
                    isOn: Binding(
                        get: { look.emptyTrashWhenCleaning },
                        set: { on in
                            // Turning it on asks first: after that, a clean can no longer be undone.
                            if on {
                                question = .alwaysEmpty { look.emptyTrashWhenCleaning = true }
                            } else {
                                look.emptyTrashWhenCleaning = false
                            }
                        })
                ) {
                    Text(L10n.t("Empty the Trash after each clean"))
                    Text(L10n.t("Off: what LightMac moves stays in the Trash, so Undo can put it back."))
                }
                .settingsRow()
                Toggle(isOn: $look.expireMoved) {
                    Text(L10n.t("Delete what Clean moved after 7 days"))
                    Text(L10n.t("Undo works for a week. Everything else in the Trash stays until you empty it."))
                }
                .settingsRow()
            }
        }
        .sheet(item: $question) { ConfirmSheet(question: $0) }
    }
}

/// Every reminder is off until it is turned on here. None of them cleans.
struct NotificationsSettingsPage: View {
    @Environment(AppModel.self) private var app

    private static let sizes: [UInt64] = [1, 2, 5, 10, 20].map { $0 * 1_000_000_000 }
    private static let trashSizes: [UInt64] = [5, 10, 20, 50].map { $0 * 1_000_000_000 }

    var body: some View {
        @Bindable var settings = app.keep.settings
        @Bindable var look = app.settings
        SettingsColumn {
            SettingsGroup(title: L10n.t("Reminders")) {
                Toggle(L10n.t("Weekly reminder"), isOn: $settings.weeklyNudge).settingsRow()
                    .onChange(of: settings.weeklyNudge) { _, on in wanted(on) }
                if settings.weeklyNudge {
                    Choice(L10n.t("When Clean finds more than"), selection: $settings.weeklyThreshold, of: Self.sizes) { $0.bytesText }
                        .settingsRow()
                }
                Toggle(L10n.t("When the disk is almost full"), isOn: $settings.lowDiskNudge).settingsRow()
                    .onChange(of: settings.lowDiskNudge) { _, on in wanted(on) }
                Choice(
                    L10n.t("When the Trash holds more than"), selection: $settings.trashThreshold,
                    of: [nil] + Self.trashSizes.map { $0 }
                ) {
                    $0?.bytesText ?? L10n.t("Never")
                }
                .settingsRow()
                .onChange(of: settings.trashThreshold) { _, size in wanted(size != nil) }
                SettingsFootnote(L10n.t("A reminder you ignore twice turns itself off."))
            }
            SettingsGroup(title: L10n.t("When you move an app to the Trash")) {
                Toggle(isOn: $settings.offerLeftovers) {
                    Text(L10n.t("Offer to clean up after an app"))
                    if !settings.menuBarShown { Text(L10n.t("Turn on Show in the menu bar in General to see them.")) }
                }
                .settingsRow()
                .disabled(!settings.menuBarShown && !settings.offerLeftovers)
                .onChange(of: settings.offerLeftovers) { _, on in app.watchTrash(on) }
                Toggle(L10n.t("Also send a notification"), isOn: $settings.leftoversBanner).settingsRow()
                    .disabled(!settings.offerLeftovers)
                    .onChange(of: settings.leftoversBanner) { _, on in wanted(on) }
                SettingsFootnote(L10n.t("LightMac never cleans on its own. You always click the button."))
            }
            SettingsGroup(title: L10n.t("Sounds")) {
                LabeledContent {
                    HStack(spacing: Space.pair) {
                        PlayButton { app.previewSuccessSound() }
                        Dropdown(L10n.t("Sound"), selection: $look.finishSound, of: FinishSound.allCases, name: \.rawValue)
                            // Heard as it is picked, as in System Settings.
                            .onChange(of: look.finishSound) { app.previewSuccessSound() }
                            .padding(.trailing, Space.pair)
                    }
                    .disabled(!look.successSounds)
                    Toggle(L10n.t("Play a sound when something finishes"), isOn: $look.successSounds).labelsHidden()
                        // Turning it on plays it once, so the person hears what they chose.
                        .onChange(of: look.successSounds) { _, on in if on { app.previewSuccessSound() } }
                } label: {
                    Text(L10n.t("Play a sound when something finishes"))
                    Text(L10n.t("After Clean, Install, Update, Uninstall and Undo."))
                }
                .settingsRow()
            }
        }
    }

    /// macOS is first asked for permission here, when a notification is turned on. Never before.
    private func wanted(_ on: Bool) {
        if on { Task { await app.keep.notificationsWanted() } }
    }
}

/// Everything on the ignore list, each with a way back.
struct IgnoredSettingsPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let model = app.ignore
        SettingsColumn {
            SettingsGroup {
                if model.entries.isEmpty {
                    Text(model.emptyLine).foregroundStyle(Look.muted).settingsRow()
                }
                ForEach(model.entries) { entry in
                    LabeledContent {
                        Button(L10n.t("Show again")) { model.remove(entry) }
                            .disabled(model.damaged)
                            .accessibilityLabel(L10n.t("Show %@ again", entry.text))
                    } label: {
                        Text(entry.text).lineLimit(1).truncationMode(.middle).help(entry.text)
                    }
                    .settingsRow()
                }
                if !model.entries.isEmpty {
                    SettingsFootnote(L10n.t("Scans skip these. Choose Show Again and the next scan includes it."))
                }
            }
        }
        .onAppear { model.refresh() }
        .alert(
            L10n.t("Couldn’t update the hidden items"),
            isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } })
        ) {
            Button(L10n.t("OK")) {}
        } message: {
            Text(model.failure ?? "")
        }
    }
}

enum LightMacVersion {
    static var current: (version: String, build: String) {
        let info = Bundle.main.infoDictionary ?? [:]
        func value(_ key: String) -> String {
            guard let s = info[key] as? String, !s.isEmpty else { return "dev" }
            return s
        }
        return (value("CFBundleShortVersionString"), value("CFBundleVersion"))
    }

    /// "Version 1.0", or what a build from source calls itself.
    static var line: String {
        let version = current.version
        return version == "dev" ? L10n.t("Development") : L10n.t("Version %@", version)
    }
}

struct AboutSettingsPage: View {
    @Environment(AppModel.self) private var app
    @State private var showsAcknowledgements = false

    /// The NOTICE the release copies into the app's resources. Absent in a `swift run` build: no row then.
    private static let noticeText: String? =
        Bundle.main.url(forResource: "NOTICE", withExtension: nil)
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }

    var body: some View {
        let versions = LightMacVersion.current
        SettingsColumn {
            SettingsGroup(title: L10n.t("This version")) {
                HStack(spacing: Space.item) {
                    AppIconPicture(icon: app.settings.appIcon)
                    VStack(alignment: .leading, spacing: Space.line) {
                        Text(verbatim: "LightMac")
                        Text(
                            versions.version == "dev"
                                ? L10n.t("Development") : L10n.t("Version %1$@ (%2$@)", versions.version, versions.build)
                        ).detail()
                    }
                }
                .settingsRow()
                SettingsFootnote(L10n.t("LightMac helps you free space on this Mac. It never cleans unless you click the button."))
            }
            #if canImport(Sparkle)
                CheckForUpdatesSetting(title: L10n.t("Updates"))
            #else
                SettingsGroup(title: L10n.t("Updates")) {
                    Text(L10n.t("Updates are not set up in this build.")).foregroundStyle(Look.muted).settingsRow()
                }
            #endif
            SettingsGroup(title: L10n.t("Legal")) {
                legalRow("globe", L10n.t("Website"), "lightmac.app") {
                    if let link = URL(string: "https://lightmac.app") { app.openURL(link) }
                }
                legalRow("doc.text.fill", L10n.t("Terms of Service"), "lightmac.app/terms") {
                    if let link = URL(string: "https://lightmac.app/terms/") { app.openURL(link) }
                }
                legalRow("hand.raised.fill", L10n.t("Privacy Policy"), "lightmac.app/privacy") {
                    if let link = URL(string: "https://lightmac.app/privacy/") { app.openURL(link) }
                }
                if Self.noticeText != nil {
                    legalRow("heart.fill", L10n.t("Acknowledgements"), L10n.t("Open-source code built into LightMac")) {
                        showsAcknowledgements = true
                    }
                }
            }
        }
        .sheet(isPresented: $showsAcknowledgements) {
            if let notice = Self.noticeText { AcknowledgementsSheet(text: notice) }
        }
    }

    private func legalRow(_ symbol: String, _ title: String, _ detail: String, action: @escaping () -> Void) -> some View {
        TiledLinkRow(symbol: symbol, title: title, detail: detail) {
            RoundedRectangle(cornerRadius: Look.tileRadius, style: .continuous).fill(Look.inkTrack)
                .frame(width: Look.settingsTile, height: Look.settingsTile)
                .overlay { Image(systemName: "arrow.up.right").font(Type.tile).foregroundStyle(Look.warmMuted) }
                .accessibilityHidden(true)
        } action: {
            action()
        }
    }
}

/// The bundled NOTICE, read in place: whose code LightMac carries, and under what license.
struct AcknowledgementsSheet: View {
    var text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: Space.item) {
            ScrollView {
                Text(text)
                    .code()
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Space.item)
            }
            HStack {
                Spacer()
                Button(L10n.t("Done")) { dismiss() }
            }
        }
        .padding(Space.section)
        .frame(minWidth: Look.report.width, minHeight: Look.report.height)
        .panel()
        .plainSheet()
    }
}

struct UpdatesSettingsPage: View {
    var body: some View {
        SettingsColumn {
            #if canImport(Sparkle)
                CheckForUpdatesSetting()
            #else
                Text(L10n.t("Updates are not set up in this build.")).foregroundStyle(Look.muted)
            #endif
        }
    }
}
