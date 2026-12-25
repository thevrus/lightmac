import ArgumentParser
import CleanExec
import CleanKit
import Foundation

/// The two steps of a command that moves files to the Trash, except `clean`, which came first and keeps its own: without
/// `--yes` the plan and its `planId` (exit 2, 0 with `--dry-run`); with `--yes --approved <planId>` exactly that plan, once, within an hour, for the same command and the same arguments. Each approved item is checked
/// again right before it moves (`SavedPlan.compare`, then the executor itself): new since the plan is skipped, changed
/// is failed with its reason. Everything goes to the Trash through the existing removers and their journal, so
/// `clm undo` and the app's History put it back.
enum Removal {
    /// The plan, with the same keys for every kind.
    struct Shown: Encodable {
        var kind: String
        /// Absent when there is nothing to approve: nothing would move, or the plan cannot be approved as named.
        var planId: String?
        var approveBefore: Date?
        var apply: String?
        var arguments: [String]
        var pick: [String]
        var count: Int
        var totalBytes: UInt64
        var items: [Item]
        /// Kept back by the plan, each with the reason.
        var refused: [Refusal]
    }

    /// What came of it: `clean`'s result, with `kind` in place of `plan`.
    struct Done: Encodable {
        var kind: String
        /// For `clm undo`. Absent when nothing moved.
        var id: String?
        var date: Date
        var count: Int
        var totalBytes: UInt64
        var moved: [MovedItem]
        /// Approved, but did not move. Any entry makes the command exit 1.
        var failed: [Refusal]
        /// In the plan made now, but not in the approved one: left alone.
        var skipped: [Refusal]
        /// Kept by the plan itself.
        var refused: [Refusal]
    }

    /// Paths the way `clean --pick` takes them: absolute, tidied, each once, sorted.
    static func paths(_ raw: [String]) -> [String] { Set(raw.map(Clean.pickPath)).sorted() }

    /// Saves the plan and prints it. Returns for `--dry-run`, and when nothing would move or be kept (exit 0); else
    /// refuses (exit 2): the user has not said yes to it yet.
    static func show(
        _ kind: String, _ arguments: [String], pick: [String], _ planned: RemovalPlan, _ options: ApprovalOptions
    ) throws {
        var shown = Shown(
            kind: kind, arguments: arguments, pick: pick, count: planned.items.count, totalBytes: planned.bytes, items: planned.items,
            refused: planned.refused)
        if !planned.items.isEmpty {
            let saved = SavedPlan(plan: nil, pick: pick, items: planned.items, kind: kind, arguments: arguments)
            let id = try PlanStore().save(saved)
            shown.planId = id
            shown.approveBefore = saved.created.addingTimeInterval(PlanStore.lifetime)
            shown.apply = Approval.applyLine(kind, arguments, pick: pick, id)
        }
        if wantsJSON(options.json) {
            try printJSON(shown)
        } else {
            for i in planned.items {
                print(
                    "  \(human(i.bytes).padding(toLength: 10, withPad: " ", startingAt: 0)) \(Paths.tilde(i.path))  · \(i.reasons.joined(separator: "; "))"
                )
            }
            printReasons("kept", planned.refused)
            print("\nWould move \(human(planned.bytes)) in \(planned.items.count) items to the Trash. Nothing moved.")
            if options.dryRun, let apply = shown.apply { print("To do it: \(apply)") }
        }
        if options.dryRun || (planned.items.isEmpty && planned.refused.isEmpty) { return }
        guard let apply = shown.apply else {
            throw CLIError.refused(
                "Nothing would move. " + planned.refused.map { "\(Paths.tilde($0.path)): \($0.reason)" }.joined(separator: " "))
        }
        throw CLIError.refused("Nothing moved. Show the user this plan; only if they agree, run: \(apply)")
    }

    /// Takes the plan the user agreed to, once. Nothing has moved when this throws, and only its last step spends the id.
    static func take(_ kind: String, _ arguments: [String], pick: [String], _ options: ApprovalOptions) throws -> SavedPlan {
        let (plan, id) = try Approval.agreed(kind, options, nothing: "Nothing moved.") { $0.arguments == arguments && $0.pick == pick }
        try PlanStore().use(id, kind: kind)
        return plan
    }

    /// Moves what the approved plan holds and the plan made now still holds, unchanged. `now` must be the newest plan of
    /// the remover that `execute` moves with. Every approved item is moved or failed, with the reason.
    static func carryOut(
        _ saved: SavedPlan, _ now: RemovalPlan, execute: (RemovalPlan) throws -> RemovalRecord
    ) throws -> (record: RemovalRecord, failed: [Refusal], skipped: [Refusal], refused: [Refusal]) {
        let (go, failed, skipped) = saved.compare(now)
        let record = try execute(RemovalPlan(items: go, refused: now.refused))
        let tried = Set(go.map(\.path))
        let all = failed + record.refused.filter { tried.contains($0.path) }
        let named = Set(all.map(\.path))
        return (record, all, skipped, now.refused.filter { !named.contains($0.path) })
    }

    /// Prints what came of it. Anything that failed makes it exit 1.
    static func finish(
        _ kind: String, _ record: RemovalRecord, failed: [Refusal], skipped: [Refusal], refused: [Refusal], _ options: ApprovalOptions
    ) throws {
        let moved = record.moved.isEmpty ? nil : record.id
        if wantsJSON(options.json) {
            try printJSON(
                Done(
                    kind: kind, id: moved, date: record.date, count: record.moved.count, totalBytes: record.bytes, moved: record.moved,
                    failed: failed, skipped: skipped, refused: refused))
        } else {
            printReasons("kept", refused)
            printReasons("not in the approved plan, left alone", skipped)
            printReasons("did not move", failed)
            print("\nMoved \(human(record.bytes)) in \(record.moved.count) items to the Trash.")
            if let moved { print("Undo with: clm undo \(moved)") }
        }
        if !failed.isEmpty {
            throw CLIError.failed("Moved \(record.moved.count) items; \(failed.count) did not move. `failed` says why for each.")
        }
    }
}
