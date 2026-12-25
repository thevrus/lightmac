import AppKit
import SwiftUI

enum SettingsPage: String, Hashable {
    case general, notifications, privacy, trash, ignored, updates, developers, about, scanning, help

    var title: String {
        switch self {
        case .general: L10n.t("General")
        case .notifications: L10n.t("Notifications")
        case .privacy: L10n.t("Privacy")
        case .trash: L10n.t("Trash")
        case .ignored: L10n.t("Hidden")
        case .updates: L10n.t("Updates")
        case .developers: L10n.t("Developers")
        case .about: L10n.t("About")
        case .scanning: L10n.t("Scanning & Safety")
        case .help: L10n.t("Get Help")
        }
    }
}

enum Appearance: String, CaseIterable {
    case system, light, dark

    var title: String {
        switch self {
        case .system: L10n.t("System")
        case .light: L10n.t("Light")
        case .dark: L10n.t("Dark")
        }
    }

    /// What its picture in Settings shows: System both, side by side.
    var schemes: [ColorScheme] {
        switch self {
        case .system: [.light, .dark]
        case .light: [.light]
        case .dark: [.dark]
        }
    }

    /// The person's choice, applied to the whole app at once. System follows the Mac (`nil`). A demo run's
    /// `CLM_APPEARANCE` is set later, in `Demo.run`, so it still wins over this.
    @MainActor func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

/// The person's language choice, General setting: System follows the Mac, the rest name a shipped
/// language by its bundle code. Names stay in their own language, as macOS shows them. `L10n` reads
/// the pick on every lookup, so views switch as they next redraw and the app fully switches on relaunch.
enum AppLanguage: String, CaseIterable {
    case system, en, de, es, fr, ja

    static let defaultsKey = "appLanguage"

    var title: String {
        switch self {
        case .system: L10n.t("System")
        case .en: L10n.t("English")
        case .de: L10n.t("Deutsch")
        case .es: L10n.t("Español")
        case .fr: L10n.t("Français")
        case .ja: L10n.t("日本語")
        }
    }

    /// The bundle code, or `nil` when following the Mac.
    var code: String? { self == .system ? nil : rawValue }
}

/// Settings, in a window of its own: a sidebar of pages with a search field, and the page beside it. It opens on the
/// page used last, or the one asked for by whoever opened it. The look is `SettingsShell`'s.
struct SettingsView: View {
    static let windowID = "settings"

    @Environment(AppModel.self) private var app
    @AppStorage("settingsPage") private var last = SettingsPage.general
    @State private var trail = SettingsTrail(SettingsPage.general)
    /// Read so the sidebar changes its words with the language picked on General.
    @AppStorage(AppLanguage.defaultsKey) private var language = AppLanguage.system

    static var pages: [SettingsPage] {
        #if canImport(Sparkle)
            [.general, .notifications, .privacy, .scanning, .updates, .developers, .help, .trash, .ignored, .about]
        #else
            [.general, .notifications, .privacy, .scanning, .developers, .help, .trash, .ignored, .about]
        #endif
    }

    var body: some View {
        let _ = language
        let page = trail.page
        SettingsShell(
            groups: [
                SettingsItemGroup(
                    items: [.general, .notifications, .privacy, .scanning, .updates, .developers, .help].filter(
                        Self.pages.contains
                    ).map(
                        Self.item)),
                SettingsItemGroup(title: L10n.t("Clean"), items: [.trash, .ignored].map(Self.item)),
            ],
            hidden: [Self.item(.about)], trail: $trail, lit: page == .about ? .general : page, title: page.title
        ) {
            switch page {
            case .general: GeneralSettingsPage()
            case .notifications: NotificationsSettingsPage()
            case .privacy: PrivacySettingsPage()
            case .trash: TrashSettingsPage()
            case .ignored: IgnoredSettingsPage()
            case .updates: UpdatesSettingsPage()
            case .developers: DevelopersSettingsPage()
            case .scanning: ScanningSafetySettingsPage()
            case .help: HelpSettingsPage()
            case .about: AboutSettingsPage()
            }
        }
        .onAppear {
            trail = SettingsTrail(Self.landing(asked: app.settingsPage, last: last))
            app.settingsPage = nil
            last = trail.page
        }
        // A link on a page, or someone opening Settings again on another one.
        .onChange(of: app.settingsPage) { _, asked in
            guard let asked else { return }
            app.settingsPage = nil
            if Self.pages.contains(asked) { trail.go(asked) }
        }
        .onChange(of: page) { last = page }
    }

    /// The page to open on: the one asked for, else the one used last. About is read once, not a place to come back to,
    /// and a build may not have the page another saved (Updates): General then.
    static func landing(asked: SettingsPage?, last: SettingsPage) -> SettingsPage {
        if let asked, pages.contains(asked) { return asked }
        return last == .about || !pages.contains(last) ? .general : last
    }

    /// A page's row, with the names of its settings for search to find.
    static func item(_ page: SettingsPage) -> SettingsItem<SettingsPage> {
        func item(_ symbol: String, _ tint: Tint, _ terms: [String]) -> SettingsItem<SettingsPage> {
            SettingsItem(id: page, title: page.title, symbol: symbol, tint: tint, terms: terms)
        }
        switch page {
        case .general:
            return item(
                "gearshape.fill", .gray,
                [
                    L10n.t("Appearance"), L10n.t("Theme"), L10n.t("Light"), L10n.t("Dark"), L10n.t("Window color"),
                    L10n.t("App icon"), L10n.t("Language"), L10n.t("Startup"),
                    L10n.t("Open at login"),
                    L10n.t("Show in the menu bar"), L10n.t("Report a Problem"), L10n.t("Keep Screen On"),
                    L10n.t("Command-line tool"),
                ])
        case .notifications:
            return item(
                "bell.fill", .red,
                [
                    L10n.t("Reminders"), L10n.t("Weekly reminder"), L10n.t("When the disk is almost full"),
                    L10n.t("When Clean finds more than"), L10n.t("When the Trash holds more than"),
                    L10n.t("Offer to clean up after an app"), L10n.t("Also send a notification"), L10n.t("Sounds"),
                    L10n.t("Play a sound when something finishes"),
                ])
        case .privacy: return item("hand.raised.fill", .blue, [L10n.t("Full Disk Access"), L10n.t("Share anonymous usage")])
        case .updates: return item("arrow.down", .green, [])
        case .developers:
            return item(
                "terminal.fill", .graphite,
                [
                    L10n.t("Command line tool"), "clm", "Terminal", L10n.t("AI agents"), "Claude Code", "Codex", "Skill",
                    L10n.t("Developer"), L10n.t("Show developer tools"),
                ])
        case .trash:
            return item(
                "trash.fill", .graphite, [L10n.t("Empty the Trash after each clean"), L10n.t("Delete what Clean moved after 7 days")])
        case .ignored: return item("eye.slash.fill", .purple, [L10n.t("Hidden items")])
        case .scanning:
            return item(
                "magnifyingglass", .graphite,
                [
                    L10n.t("Apps count as unused after"), L10n.t("AI sessions count as old after"),
                    L10n.t("Protected files and folders"), L10n.t("Move everything to the Trash first"),
                ])
        case .help:
            return item(
                "questionmark.circle.fill", .gray,
                [L10n.t("Report a Problem"), L10n.t("Copy diagnostics")])
        case .about: return item("info", .graphite, [L10n.t("Version")])
        }
    }
}
