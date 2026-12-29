import CleanKit
import SwiftUI

/// A question whose answer depends on a list: what will move, what would be ticked, what stayed. The whole list
/// is shown and scrolls, never "and 12 more": a yes covers only what could be read. Rows of several apps fold by app, as on
/// the screen that asked, with one button that opens them all.
struct ListedQuestion: Identifiable {
    /// The app a row belongs to.
    struct Owner: Hashable {
        var id: String
        var name: String
        /// Where the app is, for its own icon. Nil when it is gone.
        var app: String?
        /// Tells two apps of one name apart: the identifier.
        var detail: String?
    }

    struct Group: Identifiable {
        var owner: Owner
        var rows: [Row]
        var id: String { owner.id }
        var bytes: UInt64 { rows.reduce(0) { $0 + $1.bytes } }
    }

    struct Row: Identifiable {
        /// Not the path: a list of reasons can name one path twice.
        let id = UUID()
        var path: String
        var note: String
        var size: String = ""
        var bytes: UInt64 = 0
        /// Whether its checkbox starts ticked. Nil: the row has none. Among rows that have one, it stays where it is.
        var ticked: Bool?
        var owner: Owner?
        /// Its note must be seen before a yes: its app starts open.
        var caution = false
        /// Shown instead of the path, for a row that is an app and not a file.
        var name: String?
    }

    /// The rows by app, in the order the apps are first named. Empty, so the list stays flat, for one app alone, for rows
    /// with checkboxes, and when any row has no app: nothing is ever left out of the list.
    var groups: [Group] {
        guard runTicked == nil, rows.allSatisfy({ $0.owner != nil && $0.ticked == nil }) else { return [] }
        var out: [Group] = []
        var at: [String: Int] = [:]
        for row in rows {
            guard let owner = row.owner else { return [] }
            if let i = at[owner.id] {
                out[i].rows.append(row)
            } else {
                at[owner.id] = out.count
                out.append(Group(owner: owner, rows: [row]))
            }
        }
        return out.count > 1 ? out : []
    }

    let id = UUID()
    var title: String
    var message: String
    var rows: [Row]
    /// Nil when there is nothing to agree to, only something to read.
    var button: String?
    var run: @MainActor () -> Void = {}
    /// Set when the rows have checkboxes: it gets the paths that are ticked, and nothing else.
    var runTicked: (@MainActor (Set<String>) -> Void)?

    init(title: String, message: String, rows: [Row], button: String? = nil, run: @escaping @MainActor () -> Void = {}) {
        self.title = title
        self.message = message
        self.rows = rows
        self.button = button
        self.run = run
    }

    init(title: String, message: String, rows: [Row], button: String, ticked: @escaping @MainActor (Set<String>) -> Void) {
        self.init(title: title, message: message, rows: rows, button: button)
        runTicked = ticked
    }

    var startsOpen: Set<String> { Set(groups.filter { $0.rows.contains(where: \.caution) }.map(\.id)) }

    /// "12 of 14 selected, 20.1 GB".
    func totalLine(_ ticked: Set<UUID>) -> String {
        let on = rows.filter { ticked.contains($0.id) }
        if on.isEmpty { return L10n.t("Nothing is selected") }
        return L10n.t(
            "%lld of %lld selected, %@", on.count, rows.filter { $0.ticked != nil }.count, on.reduce(UInt64(0)) { $0 + $1.bytes }.bytesText)
    }

    @MainActor func answer(_ ticked: Set<UUID>) {
        if let runTicked { runTicked(Set(rows.filter { ticked.contains($0.id) }.map(\.path))) } else { run() }
    }
}

struct ConfirmSheet: View {
    var question: ListedQuestion
    @Environment(\.dismiss) private var dismiss
    /// One answer per question: the second click of a double click must not act on what the first one left.
    @State private var answered = false
    @State private var ticked: Set<UUID>
    /// Apps whose files are shown.
    @State private var open: Set<String>

    init(question: ListedQuestion) {
        self.question = question
        _open = State(initialValue: question.startsOpen)
        _ticked = State(initialValue: Set(question.rows.filter { $0.ticked == true }.map(\.id)))
    }

    var body: some View {
        Sheet(title: question.title, message: question.message) {
            if question.runTicked != nil {
                // What is selected, over the list it counts. Only Deselect All: rows the app left off on purpose are never bulk-ticked.
                SectionHeader(title: question.totalLine(ticked)) {
                    SelectAllButton(allSelected: true) { ticked = [] }.disabled(ticked.isEmpty)
                }
            }
            let groups = question.groups
            if !groups.isEmpty {
                byApp(groups)
            } else if !question.rows.isEmpty {
                SheetList(count: question.rows.count, lines: question.runTicked == nil ? 2 : 4) {
                    ForEach(question.rows) { row in
                        if row.ticked == nil {
                            file(row)
                        } else {
                            HStack(spacing: Space.item) {
                                Tick(state: ticked.contains(row.id) ? .on : .off, label: Paths.tilde(row.path)) {
                                    ticked.formSymmetricDifference([row.id])
                                }
                                file(row)
                            }
                        }
                    }
                }
            }
        } buttons: {
            if let button = question.button {
                Button(L10n.t("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                RemoveButton(title: button) {
                    guard !answered else { return }
                    answered = true
                    question.answer(ticked)
                    dismiss()
                }
                .disabled(question.runTicked != nil && ticked.isEmpty)
            } else {
                PrimaryButton(title: L10n.t("Done")) { dismiss() }
            }
        }
    }

    @ViewBuilder private func byApp(_ groups: [ListedQuestion.Group]) -> some View {
        let all = open.count == groups.count
        SectionHeader(title: "\(L10n.apps(groups.count)) \u{00B7} \(itemCount(question.rows.count))") {
            Button(all ? L10n.t("Hide files") : L10n.t("Show all files")) { open = all ? [] : Set(groups.map(\.id)) }.quietButton()
        }
        SheetList(count: groups.count) {
            ForEach(groups) { group in
                Fold(isOpen: isOpen(group.id)) {
                    ForEach(group.rows) { row in
                        UnderFile(
                            name: Paths.tilde(row.path), note: row.note, size: row.size, path: row.path,
                            // Only the app itself is an app: a data folder can be named com.maker.app.
                            isFolder: row.path.hasSuffix(".app") && row.path != group.owner.app ? true : nil
                        ) { Color.clear }
                    }
                } label: {
                    LabeledContent {
                        Text(group.bytes.bytesText)
                    } label: {
                        Text(group.owner.name)
                        Text([group.owner.detail, itemCount(group.rows.count)].compactMap { $0 }.joined(separator: " \u{00B7} "))
                    }
                } icon: {
                    ItemIcon(path: group.owner.app, name: group.owner.name)
                }
            }
        }
    }

    private func isOpen(_ id: String) -> Binding<Bool> {
        Binding {
            open.contains(id)
        } set: { on in
            if on { open.insert(id) } else { open.remove(id) }
        }
    }

    private func file(_ row: ListedQuestion.Row) -> some View {
        FileRow(name: row.name ?? Paths.tilde(row.path), note: row.note, size: row.size, path: row.path)
    }
}

extension ListedQuestion {
    static func cleanAndEmpty(_ items: [Item], run: @escaping @MainActor () -> Void) -> ListedQuestion {
        ListedQuestion(
            title: L10n.t("Clean and Empty the Trash?"),
            message:
                L10n.t(
                    "These items move to the Trash, then everything in the Trash is deleted for good. You can’t undo it. You can change this in History."
                ),
            rows: items.map { Row(path: $0.path, note: $0.name, size: $0.bytes.bytesText) }, button: L10n.t("Clean and Empty Trash"),
            run: run)
    }

    /// Empty Trash, asked every time. Nothing to list: the Trash itself is what goes.
    /// `recent`: how many of LightMac's moves from the last 7 days are in the Trash. Their Undo ends too, and the
    /// sheet says so.
    static func emptyTrash(recent: Int = 0, run: @escaping @MainActor () -> Void) -> ListedQuestion {
        ListedQuestion(
            title: L10n.t("Empty the Trash?"),
            message: recent > 0
                ? L10n.t(
                    "This deletes everything in the Trash for good, including %@ LightMac moved in the last 7 days. Undo can’t bring them back after this.",
                    itemCount(recent))
                : L10n.t(
                    "This deletes everything in the Trash for good, including things you put there yourself. Undo won’t work after this."),
            rows: [], button: L10n.t("Empty Trash"), run: run)
    }

    static func alwaysEmpty(run: @escaping @MainActor () -> Void) -> ListedQuestion {
        ListedQuestion(
            title: L10n.t("Empty the Trash After Each Clean?"),
            message:
                L10n.t(
                    "After every clean, everything in the Trash is deleted for good, including items you put there. You will not be able to undo a clean."
                ),
            rows: [], button: L10n.t("Turn on"), run: run)
    }

    /// What an undo or a clean could not move, each with its reason.
    static func stayed(_ refusals: [Refusal], _ title: String) -> ListedQuestion {
        ListedQuestion(
            title: title, message: L10n.t("These stay where they are."),
            rows: refusals.map { Row(path: $0.path, note: $0.plainReason.sentence) })
    }
}

extension Refusal {
    /// The reason in words a person reads. A failed move carries macOS's raw error: 513 is "no permission".
    var plainReason: String {
        guard reason.hasPrefix("could not move to the Trash: Error Domain=") else { return reason }
        return reason.contains("NSCocoaErrorDomain Code=513")
            ? L10n.t("macOS did not allow it. Turning on Full Disk Access may help.")
            : L10n.t("macOS could not move it to the Trash.")
    }
}

extension [Refusal] {
    /// "notes.db, cache and 3 more were left alone."
    var stayedLine: String {
        let names = prefix(2).map { ($0.path as NSString).lastPathComponent }
        let all = count > 2 ? names + ["\(count - 2) more"] : names
        if count == 1 { return L10n.t("%@ was left alone.", names[0]) }
        return L10n.t("%@ were left alone.", all.formatted(.list(type: .and)))
    }
}
