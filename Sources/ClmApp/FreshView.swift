import CleanKit
import SwiftUI

/// Fresh Mac: one number (what nothing owns), then the findings behind it. A report: nothing here removes anything.
struct FreshView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let model = app.fresh
        List {
            Group {
                switch model.phase {
                case .unavailable: Section { Caution("The list of what a fresh Mac has is missing from this copy of LightMac.") }
                case .idle, .loading: EmptyView()
                case .loaded: Findings(model: model)
                }
            }
            // No rules: rows and sections are told apart by space.
            .noRules()
        }
        .table()
        .listPage()
        // A reading takes the place of its spinner in one fade, keyed on that alone: nothing moves while it arrives.
        .moves(with: model.phase == .loading)
        .pageWaits(waiting(model))
        .page("Beyond a Fresh Mac") { RefreshButton(busy: model.phase == .loading) { await model.reload() } }
        .task { await model.load() }
    }

    private func waiting(_ model: FreshModel) -> String? {
        switch model.phase {
        case .idle, .loading: "Matching every folder to an app, a tool or you"
        case .unavailable, .loaded: nil
        }
    }
}

private struct Findings: View {
    var model: FreshModel

    var body: some View {
        Group {
            Section {
                VStack(alignment: .leading, spacing: Space.line) {
                    SectionHeader(title: "No app uses these", bytes: model.score?.bytes ?? 0)
                    Text(summary).font(Type.small).foregroundStyle(Look.cleanMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(model.groups) { group in
                Section {
                    ForEach(group.findings) { FindingRow(finding: $0) }
                } header: {
                    SectionHead(title: group.kind.title, bytes: group.bytes)
                }
            }
            if !model.guesses.isEmpty {
                Section {
                    ForEach(model.guesses) { FindingRow(finding: $0) }
                } header: {
                    SectionHead(title: "You might check", bytes: nil, note: "A guess from the name; not in the number")
                }
            }
            if !model.aiModels.isEmpty {
                Section {
                    ForEach(model.aiModels) { FindingRow(finding: $0) }
                } header: {
                    SectionHead(title: "AI Models", bytes: nil, note: "Yours to decide")
                }
            }
        }
    }

    private var summary: String {
        let n = model.score?.items ?? 0
        if n == 0 { return "Nothing beyond a fresh install that we are sure about." }
        return
            "\(plural(n, "item")) a fresh install would not have, left by apps and tools that are gone."
    }
}

private struct SectionHead: View {
    var title: String
    var bytes: UInt64?
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.line) {
            SectionHeader(title: title, bytes: bytes)
            if let note { Text(note).font(Type.small).foregroundStyle(Look.cleanMuted) }
        }
    }
}

private struct FindingRow: View {
    @Environment(AppModel.self) private var app
    var finding: FreshFinding

    var body: some View {
        // The app or tool's name first, its place muted under it, then why it counts as left over, in plain words.
        FileRow(
            name: finding.displayName, place: Paths.tilde(finding.path), note: finding.plainReason, size: finding.bytes.bytesOrEmpty,
            path: finding.path
        )
        .help(finding.reason.sentence)
        .contextMenu {
            FileActions(path: finding.path)
            Divider()
            Button("Hide") { app.ignore.ignore(path: finding.path) }
        }
    }
}

extension FreshFinding {
    /// What a person calls it: the tool's name, the app a file belonged to, or the entry's own name.
    var displayName: String {
        if case .tool(let name) = owner { return name }
        let parts = path.split(separator: "/").map(String.init)
        let last = parts.last ?? path
        switch kind {
        case .launchItem, .loginItem:
            // "com.google.keystone.agent.plist" reads as "Google keystone".
            var words = (last as NSString).deletingPathExtension.split(separator: ".").map(String.init)
            if words.count > 2, ["com", "org", "net", "io", "app"].contains(words[0]) { words.removeFirst() }
            while words.count > 1, ["agent", "daemon", "helper", "plist", "loginitem"].contains(words.last!.lowercased()) {
                words.removeLast()
            }
            return words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        case .toolchain:
            let tool = parts.first { $0.hasPrefix(".") && $0.count > 1 }.map { String($0.dropFirst()) }
            return [tool, last].compactMap { $0 }.joined(separator: " ")
        case .aiModel:
            return parts.first { $0.hasPrefix(".") && $0.count > 1 }.map { String($0.dropFirst()) } ?? last
        default:
            let name = (last as NSString).deletingPathExtension
            return name.hasPrefix(".") ? String(name.dropFirst()) : name
        }
    }

    /// The reason without the engine's jargon; the engine's own sentence stays on hover.
    var plainReason: String {
        switch kind {
        case .launchItem where reason.contains("no longer exists") || reason.contains("no longer installed"):
            return "Starts a deleted app in the background"
        case .toolchain where reason.contains("no project pins") || reason.contains("not pinned by any project"):
            return "An older version no project uses"
        default: return reason.sentence
        }
    }
}

extension UInt64 {
    /// A folder with nothing in it says so instead of "0 bytes".
    fileprivate var bytesOrEmpty: String { self == 0 ? "Empty" : bytesText }
}
