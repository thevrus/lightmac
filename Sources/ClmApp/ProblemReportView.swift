import AppKit
import CleanKit
import SwiftUI

enum ProblemReportWindow {
    static let id = "problem-report"
}

struct ProblemReportCommands: Commands {
    var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button(L10n.t("What LightMac May Clean")) { NSWorkspace.shared.open(SafetyNote.url) }
            Button("Report a Problem…") {
                model.reportedItem = nil
                model.reportRequest += 1
                openWindow(id: ProblemReportWindow.id)
            }
        }
    }
}

/// The report, then Copy or Open GitHub issue. Opening the window sends nothing.
struct ProblemReportView: View {
    @Environment(AppModel.self) private var app
    @State private var facts: ProblemReport.Facts?
    @State private var note = ""
    /// Off until the user selects it: the report names the item's path by its shape only.
    @State private var sharesPath = false

    private var filled: ProblemReport.Facts? {
        guard var facts else { return nil }
        facts.note = note
        facts.item = app.reportedItem
        facts.sharesPath = sharesPath
        return facts
    }

    private var text: String { filled.map(ProblemReport.text) ?? "Preparing the report…" }

    private var link: ProblemReport.IssueLink? {
        filled.map { ProblemReport.issueURL(title: ProblemReport.title($0), body: text) }
    }

    private var ready: Bool { facts != nil }

    var body: some View {
        Form {
            if let item = app.reportedItem {
                Section {
                    LabeledContent("Rule") { Text(item.rule) }
                    Toggle(isOn: $sharesPath) {
                        Text("Include the full path")
                        Text("Without it, folder and file names show as <name>.")
                    }
                } header: {
                    Text("This Should Not Be Here")
                }
            }
            Section {
                TextBox(text: $note, label: app.reportedItem == nil ? "What happened?" : "Why should it not be here?", room: .note)
            } header: {
                Text(app.reportedItem == nil ? "What Happened?" : "Why Should It Not Be Here?")
            }
            Section {
                Text(text).code()
            } header: {
                Text("The Report")
            } footer: {
                Footnote(
                    "Open GitHub Issue opens your browser with this text, and you choose whether to post it."
                        + (link?.truncated == true ? " The link is shortened to fit. Copy keeps the full report." : ""))
            }
        }
        .cards()
        .settingsForm()
        .bottomBar {
            Spacer()
            // Copy first: it always works. The issue link needs the public repo.
            Button("Open GitHub issue") { openIssue() }.disabled(link == nil)
            PrimaryButton(title: "Copy") { copy() }.disabled(!ready)
        }
        .panel()
        .plainSheet()
        .frame(minWidth: Look.report.width, minHeight: Look.report.height)
        .onAppear { Task { await reload() } }
        .onChange(of: app.reportRequest) {
            sharesPath = false
            note = ""
        }
    }

    private func reload() async {
        facts = await app.problemReportFacts()
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func openIssue() {
        guard let link, let url = URL(string: link.url) else { return }
        app.openURL(url)
    }
}
