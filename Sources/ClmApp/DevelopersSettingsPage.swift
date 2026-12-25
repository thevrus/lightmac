import CleanKit
import SwiftUI

/// Developers: `clm` for Terminal, LightMac's skill for coding agents, and whether the developer screens show.
struct DevelopersSettingsPage: View {
    @Environment(AppModel.self) private var app
    @State private var states: [AgentTools.Part: AgentTools.State] = [:]
    @State private var failure: (part: AgentTools.Part, words: String)?

    var body: some View {
        @Bindable var look = app.settings
        SettingsColumn {
            SettingsGroup {
                row(.command, L10n.t("Command line tool"), L10n.t("Use LightMac in Terminal as clm."), add: L10n.t("Install"))
                if app.agentTools.needsPath(states[.command]) {
                    PathLineRow()
                }
                caution(for: [.command])
            }
            SettingsGroup(title: L10n.t("AI agents")) {
                row(.claude, "Claude Code", goesIn(.claude), add: L10n.t("Add Skill"))
                row(.agents, L10n.t("Codex, Gemini and OpenCode"), goesIn(.agents), add: L10n.t("Add Skill"))
                caution(for: [.claude, .agents])
                SettingsFootnote(
                    L10n.t(
                        "The skill teaches your agent to find what fills this Mac. It tells the agent to show you the plan and wait for your yes before anything moves. Adding it installs the command line tool too."
                    ))
            }
            SettingsGroup {
                Choice(L10n.t("Show developer tools"), selection: $look.developerMode, of: DeveloperMode.allCases) { $0.title }
                    .settingsRow()
                SettingsFootnote(
                    L10n.t(
                        "Automatically shows Developer in Storage when this Mac has Xcode, projects or package caches. Clean still finds their leftovers either way."
                    ))
            }
        }
        .onAppear(perform: read)
        // Terminal or an agent may have changed them meanwhile.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in read() }
    }

    private func row(_ part: AgentTools.Part, _ title: String, _ about: String, add: String) -> some View {
        let state = states[part] ?? .missing
        return LabeledContent {
            if case .added = state {
                Button(L10n.t("Remove")) { change(part) { try app.agentTools.remove(part) } }
                    .accessibilityLabel(L10n.t("Remove %@", title))
            } else {
                Button(add) { change(part) { try app.agentTools.add(part) } }
                    .disabled(state != .missing)
                    .accessibilityLabel("\(add), \(title)")
            }
        } label: {
            Text(title)
            Text(line(state, about))
        }
        .settingsRow()
    }

    private func goesIn(_ part: AgentTools.Part) -> String { L10n.t("Goes in %@", app.agentTools.short(app.agentTools.folder(part))) }

    private func line(_ state: AgentTools.State, _ about: String) -> String {
        switch state {
        case .missing: about
        case .added(let path): L10n.t("Installed in %@", app.agentTools.short((path as NSString).deletingLastPathComponent))
        case .taken(let path): app.agentTools.taken(path)
        case .unavailable: L10n.t("This copy of LightMac does not include it.")
        }
    }

    @ViewBuilder private func caution(for parts: [AgentTools.Part]) -> some View {
        if let failure, parts.contains(failure.part) { Caution(failure.words) }
    }

    private func change(_ part: AgentTools.Part, _ work: () throws -> Void) {
        failure = nil
        do { try work() } catch {
            failure = (part, (error as? AgentTools.Problem)?.message ?? error.localizedDescription)
        }
        read()
    }

    private func read() {
        states = Dictionary(uniqueKeysWithValues: AgentTools.Part.allCases.map { ($0, app.agentTools.state($0)) })
    }
}

/// Terminal does not look in `~/.local/bin` by itself. The line that tells it to, shown as it will be pasted.
private struct PathLineRow: View {
    @State private var copied = false

    var body: some View {
        LabeledContent {
            Button(copied ? L10n.t("Copied") : L10n.t("Copy")) {
                Pasteboard.copy(AgentTools.pathLine)
                copied = true
            }
            .task(id: copied) {
                guard copied, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
                copied = false
            }
        } label: {
            Text(L10n.t("Help Terminal find it"))
            Text(L10n.t("Copy this line to the end of ~/.zshrc, then open a new Terminal window."))
            Text(verbatim: AgentTools.pathLine).code().foregroundStyle(Look.ink)
        }
        .settingsRow()
    }
}
