import BrewKit
import Foundation
import Observation

/// Updates > Remove Old Versions: Homebrew's own `brew cleanup --prune=30`, after its preview size and a question.
/// Permanent, so never part of Clean. Never while Homebrew installs or updates apps.
@MainActor @Observable
final class BrewCleanupModel {
    /// What the preview says it frees. Nil or zero: no row.
    private(set) var bytes: UInt64?
    private(set) var working = false
    private(set) var result: String?
    /// The "busy" answer is only true while Homebrew is busy; it goes away on its own.
    private var resultIsBusyNotice = false
    var question: ListedQuestion?
    @ObservationIgnored var isBrewBusy: () -> Bool = { false }

    private let cleanup: HomebrewCleanup
    init(cleanup: HomebrewCleanup) { self.cleanup = cleanup }

    private var visibleResult: String? { resultIsBusyNotice && !isBrewBusy() ? nil : result }
    var shows: Bool { (bytes ?? 0) > 0 || visibleResult != nil }
    var line: String { visibleResult ?? "Old versions and downloads Homebrew keeps take \((bytes ?? 0).bytesText)" }
    static let note = "Homebrew deletes them for good. It downloads a version again if you need it."

    func load() async {
        guard !working, !isBrewBusy() else { return }
        bytes = await cleanup.preview()
        if resultIsBusyNotice {
            result = nil
            resultIsBusyNotice = false
        }
    }

    func ask() {
        guard !working, let bytes, bytes > 0 else { return }
        question = ListedQuestion(
            title: "Remove Old Homebrew Versions?",
            message: "Homebrew deletes older versions of what it installed, and downloads older than 30 days, about "
                + "\(bytes.bytesText). This can’t be undone. The versions you use stay.",
            rows: [], button: "Remove"
        ) { [weak self] in Task { await self?.run() } }
    }

    /// Runs `HomebrewCleanup.runArguments` and nothing else, then previews again.
    func run() async {
        guard !working else { return }
        guard !isBrewBusy() else {
            result = "Homebrew is busy. Try again when it finishes."
            resultIsBusyNotice = true
            return
        }
        resultIsBusyNotice = false
        working = true
        let before = bytes ?? 0
        let done = await cleanup.run()
        bytes = await cleanup.preview()
        working = false
        let freed = before > (bytes ?? 0) ? before - (bytes ?? 0) : 0
        result = done ? "Homebrew freed \(freed.bytesText)" : "Homebrew did not finish. Nothing else was changed."
    }
}
