import CleanKit
import SwiftUI

/// What clmfm moved, one folding row per day, newest first, each removal with Undo; and how much of the Trash came from it.
struct HistoryView: View {
    @Environment(AppModel.self) private var app
    /// What the last Empty Trash here freed.
    @State private var freed: UInt64?
    /// "Empty the Trash?", asked in a sheet.
    @State private var question: ListedQuestion?
    /// Why Empty Trash did not empty everything, in plain words.
    @State private var trashProblem: String?
    /// Days the user opened or closed; the others follow `HistoryModel.startsOpen`.
    @State private var chosen: [Date: Bool] = [:]

    var body: some View {
        let model = app.history
        // The same flat, uncarded list as Clean's: records newest first, then the Trash, nothing boxed.
        ScrollView {
            VStack(alignment: .leading, spacing: Space.section) {
                if model.records.isEmpty {
                    Text("Nothing moved yet.")
                        .foregroundStyle(Look.cleanMuted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(alignment: .leading, spacing: Space.item) {
                        // One day's own row already has the total.
                        SectionHeader(
                            title: "Moved",
                            bytes: model.days.count > 1 ? model.records.reduce(UInt64(0)) { $0 + $1.bytes } : nil)
                        ForEach(model.days) { day in dayRow(day, model) }
                    }
                }
                // One row: what the Trash holds, and the one way to empty it from here.
                LabeledContent {
                    if (model.trashUsage?.total ?? 0) > 0 {
                        Button(L10n.t("Empty Trash")) {
                            question = .emptyTrash(recent: model.trashRecent) {
                                Task {
                                    let result = await model.emptyTrash(confirmed: true)
                                    trashProblem = result.problem
                                    if case .freed(let bytes) = result { freed = bytes }
                                    if case .partly(let bytes, _) = result { freed = bytes }
                                }
                            }
                        }
                        .disabled(model.emptying)
                    }
                } label: {
                    // Whether it empties after each clean is a Settings choice, said on hover: the row keeps one line.
                    Text(usageLine(model.trashUsage))
                        .help(
                            app.settings.emptyTrashWhenCleaning
                                ? "The Trash is emptied after each clean. Change it in Settings > General."
                                : "The Trash is kept until you empty it. Settings > General can empty it after each clean.")
                }
            }
            .listPage()
        }
        .topFade()
        .rows()
        .rowActions()
        .page("History") { RefreshButton(busy: model.undoing != nil) { await model.refresh() } }
        .task { await model.refresh() }
        .sheet(item: $question) { ConfirmSheet(question: $0) }
        .alert(
            L10n.t("Couldn’t empty the Trash"),
            isPresented: Binding(get: { trashProblem != nil }, set: { if !$0 { trashProblem = nil } })
        ) {
            Button(L10n.t("OK")) {}
        } message: {
            Text(trashProblem ?? "")
        }
        .alert("Could not put back", isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } })) {
            Button("OK") {}
        } message: {
            Text(model.failure ?? "")
        }
    }

    private func dayRow(_ day: HistoryModel.Day, _ model: HistoryModel) -> some View {
        Fold(isOpen: Binding(get: { chosen[day.id] ?? model.startsOpen(day) }, set: { chosen[day.id] = $0 })) {
            ForEach(Array(day.records.enumerated()), id: \.offset) { _, record in
                UnderRow {
                    RecordRow(
                        record: record, result: model.results[record.id], inTrash: model.inTrash.contains(record.id),
                        busy: model.undoing != nil || model.emptying, saysState: model.state(day) == nil,
                        leaves: app.settings.leavesTrash(record)
                    ) {
                        // Clean's Undo line is told by Removals.
                        Task { await model.undo(record) }
                    }
                }
            }
        } label: {
            LabeledContent {
                Text(day.bytes.bytesText)
            } label: {
                Text(day.title)
                Text(model.note(day))
            }
        }
    }

    private func usageLine(_ usage: TrashShare?) -> String {
        guard let usage else { return "Measuring the Trash" }
        if usage.total == 0 { return freed.map { "Freed \($0.bytesText). The Trash is empty." } ?? "The Trash is empty." }
        guard let total = usage.total else { return "\(usage.fromClmfm.bytesText) in the Trash came from LightMac." }
        return "The Trash holds \(total.bytesText)."
    }
}

private struct RecordRow: View {
    var record: RemovalRecord
    var result: UndoResult?
    var inTrash: Bool
    var busy: Bool
    /// False when the day's own line already says it for every row.
    var saysState: Bool
    /// The day it leaves the Trash by itself.
    var leaves: Date?
    var undo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.line) {
            HStack(spacing: Space.item) {
                FileIcon(path: record.moved.first?.original ?? record.refused.first?.path ?? "", size: Look.fileIcon)
                words
            }
            if let result, !result.failed.isEmpty { RefusalList(refusals: result.failed, limit: 3) }
        }
    }

    private var words: some View {
        LabeledContent {
            HStack(spacing: Space.item) {
                if record.undone {
                    if saysState { Text(L10n.t("Put back")).settles() }
                } else if !inTrash {
                    if saysState {
                        Text(L10n.t("Trash emptied")).help("These items are no longer in the Trash, so there is nothing to put back.")
                    }
                } else {
                    Button("Undo", action: undo).disabled(busy)
                }
            }
        } label: {
            Text(L10n.t("Cleaned %@", record.bytes.bytesText))
            Text(subtitle)
        }
    }

    private var subtitle: String {
        var parts = [record.date.formatted(date: .omitted, time: .shortened)]
        if !record.refused.isEmpty { parts.append("\(record.refused.count) left alone") }
        if let leaves, leaves > Date(), inTrash, !record.undone {
            parts.append(L10n.t("leaves the Trash on %@", leaves.formatted(.dateTime.month(.abbreviated).day())))
        }
        return parts.joined(separator: " · ")
    }
}
