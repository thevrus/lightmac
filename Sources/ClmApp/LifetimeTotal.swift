import CleanKit
import Foundation

/// What LightMac has cleaned on this Mac since its first clean, from the remover's journal (cleans and uninstalls
/// alike, minus what Undo put back). The journal is never pruned, so it is the running total. Shown as one quiet row
/// at the end of This Mac, only from 5 GB on: a small early number discourages more than it tells.
struct LifetimeTotal: Equatable {
    var bytes: UInt64
    var since: Date?
    var undos: Int

    static let showFrom: UInt64 = 5_000_000_000

    init(_ records: [RemovalRecord]) {
        let kept = records.filter { !$0.undone && !$0.moved.isEmpty }
        bytes = kept.reduce(0) { $0 + $1.bytes }
        since = kept.map(\.date).min()
        undos = records.filter(\.undone).count
    }

    var shown: Bool { bytes >= Self.showFrom }

    /// "Since March 2026 · Undo used 3 times" ("once" for one); the Undo part only once it was used.
    var note: String? {
        var parts: [String] = []
        if let since { parts.append(L10n.t("Since %@", Self.month(since))) }
        if undos > 0 { parts.append(String(localized: "Undo used \(undos) times", bundle: L10n.bundle, locale: L10n.locale)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// What Share sends: numbers only, never a file, folder or app name.
    var shareText: String {
        if let since {
            return L10n.t("LightMac has cleaned %1$@ from my Mac since %2$@. https://lightmac.app", bytes.bytesText, Self.month(since))
        }
        return L10n.t("LightMac has cleaned %@ from my Mac. https://lightmac.app", bytes.bytesText)
    }

    static func month(_ date: Date) -> String {
        date.formatted(.dateTime.month(.wide).year().locale(L10n.locale))
    }
}
