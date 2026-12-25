// "What did I delete last", "undo my last clean": what LightMac already moved to the Trash, from its journal.
// Written by code. Ask itself puts nothing back; the answer points to History, where undo lives.
import Foundation

enum HistoryAnswer {
    /// `q` is `AskRouter.padded`. Past tense only: "what can I delete" is the scan's, never this one's.
    static func asked(_ q: String) -> Bool {
        let phrases = [
            "what did i delete", "what did i clean", "what did i remove", "what was deleted", "what was removed",
            "did i delete", "last clean", "last delete", "undo my last", "undo last", "deleted last", "cleaned last",
        ]
        return phrases.contains { q.contains(" \($0) ") }
    }

    static func answer(_ records: [RemovalRecord]?, timeZone: TimeZone = .current) -> AskAnswer {
        guard let records else {
            return AskAnswer(
                text: "History shows what LightMac moved to the Trash and puts it back. I cannot read it here.", items: [],
                source: .rules, next: .history)
        }
        guard let last = records.max(by: { $0.date < $1.date }) else {
            return AskAnswer(
                text: "LightMac has not moved anything to the Trash yet, so there is no last clean to undo.", items: [],
                source: .rules, next: .history)
        }
        let items = last.moved.count
        let verdict = "Last clean (\(when(last.date, timeZone))): \(items) \(items == 1 ? "item" : "items"), \(AskTools.size(last.bytes))."
        let points = last.moved.sorted { $0.bytes > $1.bytes }.prefix(5)
            .map { "\(Paths.tilde($0.original)): \(AskTools.size($0.bytes))" }
        var notes: [String] = []
        notes.append(last.undone ? "That clean was already undone: everything is back." : "Still in the Trash: History can put it back.")
        if !last.refused.isEmpty {
            notes.append("\(last.refused.count) \(last.refused.count == 1 ? "item was" : "items were") left alone.")
        }
        let facts =
            "Last clean \(when(last.date, timeZone)): "
            + last.moved.sorted { $0.bytes > $1.bytes }.prefix(5).map { "\(Paths.tilde($0.original)) (\(AskTools.size($0.bytes)))" }
            .joined(separator: "; ")
        return AskAnswer(
            text: ActivityAnswer.compose(verdict, points, notes), items: [], source: .rules, facts: facts, next: .history)
    }

    static func when(_ date: Date, _ timeZone: TimeZone) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: date)
    }
}
