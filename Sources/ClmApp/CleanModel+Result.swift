import CleanKit
import Foundation

/// What Clean last came to. A press does not change it, only a result does.
enum CleanResult { case none, found, cleaned, undone }

extension CleanModel {
    var result: CleanResult {
        switch phase {
        case .idle, .scanning, .planning: .none
        case .found, .cleaning: .found
        case .cleaned, .undoing: .cleaned
        case .undone: .undone
        }
    }

    /// The scan is still adding up: nothing it shows is a result yet.
    var isScanning: Bool {
        switch phase {
        case .scanning, .planning: true
        default: false
        }
    }

    /// Whether the toolbar offers Scan Again: only while the main button is something else (Clean, Undo, Deep Clean),
    /// and never while work runs.
    func scanInToolbar() -> Bool {
        if isBusy { return false }
        switch phase {
        case .found: return !(plan?.items.isEmpty ?? true)
        case .cleaned: return !trashEmptied
        case .undone: return canRetryUndo
        default: return false
        }
    }

    func note(_ filter: DetailsFilter) -> String {
        let line =
            switch filter {
            case .clean, .review: Self.largest(items(filter), by: Self.kind)
            case .kept: Self.largest(items(.kept), by: Self.plainHold)
            }
        return line ?? filter.note
    }
}

extension CleanModel {
    /// The buddy's mood for the phase: sleepy before the first scan, working while it reads, scrubbing while it
    /// cleans, pleased once it cleaned.
    var mascotMood: MascotMood {
        switch phase {
        case .idle: previousBytes == nil ? .sleepy : .idle
        case .cleaning: .cleaning
        case .scanning, .planning, .undoing: .working
        case .found: .idle
        case .cleaned(let record): record.moved.isEmpty ? .sleepy : .happy
        case .undone: .idle
        }
    }

    /// The big number and its words. Only a finished scan or a removal gives a size: what a scan has measured so far
    /// is everything it read, not what can go.
    var headline: (bytes: UInt64?, words: String) {
        switch phase {
        case .idle: previousBytes.map { ($0, L10n.t("can go safely")) } ?? (nil, L10n.t("Find out what you can clean"))
        case .scanning, .planning: (nil, L10n.t("Scanning this Mac"))
        case .found, .cleaning: plan?.items.isEmpty ?? true ? (nil, L10n.t("Nothing to clean")) : (chosenBytes, L10n.t("can go safely"))
        case .cleaned(let record) where record.moved.isEmpty: (nil, L10n.t("Nothing moved"))
        case .cleaned(let record): (record.bytes, trashEmptied ? L10n.t("freed") : L10n.t("moved to the Trash"))
        case .undoing(let record): (record.bytes, L10n.t("going back"))
        case .undone(let record, let result):
            (record.moved.filter { Set(result.restored).contains($0.original) }.reduce(0) { $0 + $1.bytes }, L10n.t("put back"))
        }
    }
}
