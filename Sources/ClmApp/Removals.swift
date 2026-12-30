import CleanExec
import CleanKit
import Foundation
import Uninstall

/// What pressing Empty Trash did.
enum TrashEmptyResult: Equatable, Sendable {
    case notConfirmed
    /// The Trash is already being emptied.
    case busy
    case freed(UInt64)
    /// Something stayed, most often a locked item or a file an app still has open.
    case partly(freed: UInt64, left: UInt64)
    case failed(String)

    /// The plain words for a result that did not empty everything, or nil.
    var problem: String? {
        switch self {
        case .notConfirmed, .busy, .freed: nil
        case .partly(let freed, let left):
            L10n.t(
                "Freed %@, but %@ stayed in the Trash. Something there may be locked or still open in an app. Quit the app and try again, or empty the Trash in Finder.",
                freed.bytesText, left.bytesText)
        case .failed(let why): why
        }
    }
}

/// The app's one door to the Trash: every screen's execute and undo runs here, behind the one removal gate.
/// Screens keep their own planning and their own choice of remover; this keeps them from planning over each
/// other, tells Clean once when the journal changed, and knows which screen is at work.
/// AppModel owns the only one. A model has no gate of its own: it is handed this.
@MainActor @Observable
final class Removals {
    @ObservationIgnored let gate = RemovalGate()
    /// Something moved or came back: Clean's Undo line reads the journal again.
    @ObservationIgnored var onJournalChanged: (@MainActor () async -> Void)?
    /// Told before every Undo, whether or not it works: what the person wanted back never leaves the Trash by itself.
    @ObservationIgnored var onUndo: ((String) -> Void)?
    /// How many Undos were asked for since launch.
    @ObservationIgnored private(set) var undos = 0

    @ObservationIgnored private var workers: [(name: String, busy: @MainActor () -> Bool)] = []
    /// Removals inside `exclusive`, the one at work and those waiting at the gate.
    @ObservationIgnored private(set) var running = 0
    /// The same, by the name of the screen that asked. A named screen is busy while it has one.
    @ObservationIgnored private var active: [String: Int] = [:]
    @ObservationIgnored private var waiters: [(name: String?, go: CheckedContinuation<Void, Never>)] = []

    init() {}

    // MARK: Moving and putting back

    /// Plans and executes as one step: no other screen may plan in between (see `RemovalGate`).
    /// With a name, that screen counts as busy until it ends, and Clean is told the journal may have changed.
    func exclusive<T>(name: String? = nil, _ work: () async throws -> T) async rethrows -> T {
        begin(name)
        do {
            let result = try await gate.exclusive(work)
            await finished(name)
            return result
        } catch {
            await finished(name)
            throw error
        }
    }

    /// Puts a removal back, behind the gate, with the remover the screen chose. `ended` runs before anyone waiting is woken.
    func undo(
        _ id: String, with remover: any Remover, name: String? = nil, ended: @MainActor () -> Void = {}
    ) async throws -> UndoResult {
        if let late = tooLate(id) {
            ended()
            return late
        }
        onUndo?(id)
        undos += 1
        return try await exclusive(name: name) {
            defer { ended() }
            return try await remover.undo(id)
        }
    }

    /// The same with the uninstall remover, which may reach a Homebrew Caskroom. It is not a `Remover`.
    func undo(_ id: String, with remover: UninstallRemover, name: String? = nil) async throws -> UndoResult {
        if let late = tooLate(id) { return late }
        onUndo?(id)
        undos += 1
        return try await exclusive(name: name) { try await remover.undo(id) }
    }

    func journalChanged() async { await onJournalChanged?() }

    // MARK: Emptying the Trash

    /// When the Trash was last emptied from LightMac. A removal from before it is never offered for Undo again:
    /// what it moved is gone for good, so Undo would only fail.
    @ObservationIgnored private(set) var trashEmptiedAt: Date?
    /// The Trash is being emptied right now: Undo and a second Empty Trash wait for nothing, they are refused.
    private(set) var emptying = false

    /// Whether Undo may still offer this removal.
    func mayUndo(_ record: RemovalRecord) -> Bool { !leaving.contains(record.id) && (trashEmptiedAt.map { record.date > $0 } ?? true) }

    /// The removals whose week is over and that are leaving the Trash right now (`HistoryModel.expireMoved`): no Undo
    /// starts on them, so none can fail halfway and then lose what it was asked for.
    var leaving: Set<String> = []
    private func tooLate(_ id: String) -> UndoResult? {
        leaving.contains(id)
            ? UndoResult(restored: [], failed: [Refusal(path: id, reason: "its week in the Trash is over and it is being deleted")]) : nil
    }

    /// Empties the whole Trash the way Finder does (`TrashControl.empty`, which asks Finder), behind the removal gate.
    /// `confirmed` is the user's yes to "Empty the Trash?": without it nothing is called.
    func emptyTrash(_ trash: TrashControl, confirmed: Bool) async -> TrashEmptyResult {
        guard confirmed else { return .notConfirmed }
        guard !emptying else { return .busy }
        emptying = true
        defer { emptying = false }
        let done = await exclusive(name: "trash") {
            await Background.run { () -> (before: UInt64?, after: UInt64?, error: String?, at: Date?) in
                let before = trash.usage().total
                do {
                    // The setting decides emptying after each clean. This button is its own yes, so the policy says on.
                    let why = try trash.empty(TrashPolicy(emptyWhenCleaning: true), true)
                    // Taken the moment Finder answers: a removal made after it is still in the Trash.
                    let at = Date()
                    if let why { return (before, nil, why, nil) }
                    return (before, trash.usage().total, nil, at)
                } catch {
                    // Finder can fail part way (a locked item): what it deleted is gone all the same.
                    let at = Date()
                    let after = trash.usage().total
                    let shrank = before.flatMap { b in after.map { $0 < b } } ?? false
                    return (before, after, error.plainText, shrank ? at : nil)
                }
            }
        }
        let freed = done.before.map { $0 - min($0, done.after ?? 0) } ?? 0
        guard let at = done.at else {
            return .failed(
                L10n.t(
                    "%@. If LightMac asks to control Finder, allow it in System Settings > Privacy & Security > Automation, or empty the Trash in Finder.",
                    done.error ?? L10n.t("Finder did not empty the Trash")))
        }
        trashEmptiedAt = at
        await journalChanged()
        if let left = done.after, left > 0 || done.error != nil {
            return .partly(freed: freed, left: left)
        }
        return .freed(freed)
    }

    /// Waits until no removal runs, or, with a name, until that screen has none running and is not
    /// registered busy (a look or scan it runs before its removal): two scans never run at once.
    func idle(_ name: String? = nil) async {
        while count(name) > 0 || isBusyNamed(name) {
            await withCheckedContinuation { waiters.append((name, $0)) }
        }
    }

    private func count(_ name: String?) -> Int { name.map { active[$0] ?? 0 } ?? running }

    private func isBusyNamed(_ name: String?) -> Bool {
        workers.contains { (name == nil || $0.name == name) && $0.busy() }
    }

    private func begin(_ name: String?) {
        running += 1
        if let name { active[name, default: 0] += 1 }
    }

    private func finished(_ name: String?) async {
        running -= 1
        if let name {
            active[name, default: 1] -= 1
            if active[name] == 0 { active[name] = nil }
        }
        let ready = waiters.filter { count($0.name) == 0 && !isBusyNamed($0.name) }
        waiters.removeAll { count($0.name) == 0 && !isBusyNamed($0.name) }
        for waiter in ready { waiter.go.resume() }
        // A named screen moved or put back: Clean's Undo line reads the journal again.
        if name != nil { await journalChanged() }
    }

    // MARK: Who is at work

    /// A screen whose busy state is more than its removals (a scan, a look first) says so here.
    func register(_ name: String, busy: @escaping @MainActor () -> Bool) {
        workers.removeAll { $0.name == name }
        workers.append((name, busy))
    }

    /// Files are moving to or back from the Trash, or the Trash is being emptied: quitting now stops it partway.
    var isMoving: Bool { running > 0 || emptying }

    func isBusy(except name: String? = nil) -> Bool {
        active.contains { $0.key != name && $0.value > 0 } || workers.contains { $0.name != name && $0.busy() }
    }

    // MARK: Words after Undo

    nonisolated static func undoneTitle(_ undone: UndoResult) -> String {
        undone.failed.isEmpty ? "Put back" : "Partly put back"
    }

    /// The line under it: how many came back, or that some did not.
    nonisolated static func undoneLine(
        _ undone: UndoResult, count: (Int) -> String = itemCount, things: String = "items"
    ) -> String {
        undone.failed.isEmpty ? "\(count(undone.restored.count)) back where they were." : "Some \(things) could not go back:"
    }
}

extension Error {
    /// What to show a person. ExecError is not LocalizedError, so its localizedDescription
    /// reads "The operation couldn't be completed. (CleanExec.ExecError error 1.)"; its description is the sentence.
    var plainText: String { (self as? ExecError)?.description ?? localizedDescription }
}
