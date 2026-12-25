import CleanKit
import SwiftUI

/// Scanning & Safety: what counts as unused and old, and what is never touched. How a clean treats the
/// Trash is set on the Trash page, where turning it on asks first; this page only leads there.
struct ScanningSafetySettingsPage: View {
    @Environment(AppModel.self) private var app
    @State private var warning: String?

    var body: some View {
        @Bindable var look = app.settings
        SettingsColumn {
            SettingsGroup(title: L10n.t("Scanning")) {
                TiledRow(
                    symbol: "square.grid.2x2.fill", title: L10n.t("Apps count as unused after"),
                    detail: L10n.t("Not opened for this long")
                ) {
                    Dropdown(L10n.t("Apps count as unused after"), selection: $look.unusedAppsAfter, of: UnusedAfter.allCases) {
                        $0.title
                    }
                }
                TiledRow(
                    symbol: "sparkles", title: L10n.t("AI sessions count as old after"),
                    detail: L10n.t("Claude Code, Claude, Codex and Cursor chats not opened for this long")
                ) {
                    Dropdown(
                        L10n.t("AI sessions count as old after"), selection: $look.aiSessionAge, of: ChatAge.allCases.filter { $0 != .none }
                    ) {
                        Self.ageTitle($0)
                    }
                }
            }
            SettingsGroup(title: L10n.t("Never touch")) {
                TiledRow(
                    symbol: "shield.fill", title: L10n.t("Protected files and folders"),
                    detail: L10n.t("LightMac never moves or deletes these. Choose Hide on an item in Clean to add it here.")
                ) {
                    Button(L10n.t("Add…")) { addProtected() }
                        .disabled(app.ignore.damaged)
                }
            }
            SettingsGroup(title: L10n.t("Safety")) {
                TiledLinkRow(
                    symbol: "trash.fill", title: L10n.t("Move everything to the Trash first"),
                    detail: L10n.t("Clean always moves things to the Trash first. Whether it then empties the Trash is set in Trash.")
                ) {
                    Image(systemName: "chevron.right").font(Type.tile).foregroundStyle(Look.warmMuted)
                } action: {
                    app.settingsPage = .trash
                }
                .accessibilityLabel(
                    L10n.t("Move everything to the Trash first") + ". "
                        + L10n.t("Clean always moves things to the Trash first. Whether it then empties the Trash is set in Trash."))
            }
        }
        .onAppear { app.ignore.refresh() }
        .onChange(of: look.unusedAppsAfter) { app.synchronizeUnusedApps() }
        .alert(
            L10n.t("Couldn’t update the hidden items"),
            isPresented: Binding(get: { app.ignore.failure != nil }, set: { if !$0 { app.ignore.failure = nil } })
        ) {
            Button(L10n.t("OK")) {}
        } message: {
            Text(app.ignore.failure ?? "")
        }
        .alert(L10n.t("Not protected"), isPresented: Binding(get: { warning != nil }, set: { if !$0 { warning = nil } })) {
            Button(L10n.t("OK")) {}
        } message: {
            Text(warning ?? "")
        }
    }

    /// The protected list is the hidden list (Settings > Hidden): scans skip whatever is on it, and the
    /// screens that move things by hand (AI Tools, Startup) check it again before moving. The home folder
    /// and the disk root are refused: protecting them would hide nearly everything.
    private func addProtected() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: Paths.home)
        panel.prompt = L10n.t("Add")
        panel.message = L10n.t("Protected files and folders")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where url.path != Paths.home && url.path != "/" {
            app.ignore.ignore(path: url.path)
        }
        if panel.urls.contains(where: { $0.path == Paths.home || $0.path == "/" }) {
            warning = L10n.t("Your home folder and the whole disk can’t be protected. Pick the folders inside them instead.")
        }
    }

    private static func ageTitle(_ age: ChatAge) -> String {
        switch age {
        case .days30: L10n.t("30 days")
        case .days90: L10n.t("90 days")
        case .months6: L10n.t("6 months")
        case .year: L10n.t("1 year")
        case .none: L10n.t("Don’t list")
        }
    }
}

/// Get Help: write a report, and copy the diagnostics that make a report useful. Nothing here sends
/// anything by itself. A contact row belongs here when there is a monitored mailbox or a public tracker.
struct HelpSettingsPage: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow
    @State private var copied = false

    var body: some View {
        SettingsColumn {
            SettingsGroup(title: L10n.t("Help")) {
                TiledRow(
                    symbol: "message.fill", title: L10n.t("Report a Problem"),
                    detail: L10n.t("Writes a report you can copy. Nothing is sent by itself.")
                ) {
                    Button(L10n.t("Write")) {
                        app.reportedItem = nil
                        app.reportRequest += 1
                        openWindow(id: ProblemReportWindow.id)
                    }
                }
                TiledRow(
                    symbol: "stethoscope", title: L10n.t("Copy diagnostics"),
                    detail: L10n.t("Version, macOS and permissions, and the last clean’s counts and sizes")
                ) {
                    Button(copied ? L10n.t("Copied") : L10n.t("Copy")) { copyDiagnostics() }
                        .disabled(copied)
                        .task(id: copied) {
                            guard copied, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
                            copied = false
                        }
                }
            }
        }
    }

    /// The report the Report a Problem window shows, without its "What happened" tail: version, macOS, Mac
    /// and permissions, and the last clean as counts and sizes.
    private func copyDiagnostics() {
        Task {
            Pasteboard.copy(ProblemReport.summary(await app.problemReportFacts()))
            copied = true
        }
    }
}
