import ArgumentParser
import BrewKit
import CleanKit
import Foundation

/// Runs an async value from synchronous command code, waiting for it. (It lived in `Fresh.swift`
/// until that command was cut; the Homebrew commands still use it.)
func blocking<T: Sendable>(_ work: @escaping @Sendable () async -> T) -> T {
    let box = BlockingBox<T>(), done = DispatchSemaphore(value: 0)
    Task {
        box.value = await work()
        done.signal()
    }
    done.wait()
    return box.value!
}

private final class BlockingBox<T>: @unchecked Sendable { var value: T? }

/// The flags of every command that shows a plan first. `clm clean` came before this and keeps its own.
struct ApprovalOptions: ParsableArguments {
    @Flag(help: "Only show what would happen. Exits 0; without it, and without --yes, the plan is shown and the exit code is 2.")
    var dryRun = false
    @Flag(help: "Do it. Needs --approved.") var yes = false
    @Option(help: "With --yes: the id of the plan the user agreed to. It works once, for an hour.") var approved: String?
    @Flag(help: "Print JSON (default when piped).") var json = false

    func validate() throws {
        if approved != nil, !yes || dryRun { throw ValidationError("--approved goes with --yes, and not with --dry-run.") }
    }

    var wantsApply: Bool { yes && !dryRun }
}

struct Named: Encodable {
    var id: String
    var facts: [String: String] = [:]

    init(_ id: String, _ facts: [String: String] = [:]) { (self.id, self.facts) = (id, facts) }
    /// One that was not done, and why.
    init(_ id: String, reason: String) { self.init(id, ["reason": reason]) }

    var reason: String { facts["reason"] ?? "" }
    func encode(to encoder: Encoder) throws { try facts.merging(["id": id]) { $1 }.encode(to: encoder) }
}

/// The two steps of a command that changes something through Homebrew. No command writes the order itself.
enum Approval {
    struct Shown: Encodable {
        var kind: String
        /// Absent when there is nothing to do.
        var planId: String?
        var approveBefore: Date?
        var apply: String?
        var arguments: [String]
        var pick: [String] = []
        var subjects: [Named]
        var refused: [Named]
        /// What the user should know before saying yes.
        var notes: [String]
    }

    struct Done: Encodable {
        var kind: String
        var done: [Named] = []
        /// Meant to happen, but did not. Any entry makes the command exit 1.
        var failed: [Named] = []
        var skipped: [Named] = []
    }

    /// Saves the plan and prints it. Returns for --dry-run, else refuses (exit 2): the user has not said yes to it yet.
    /// When there is nothing to do it returns (exit 0): no subjects, and nothing refused but what is `current`, already as
    /// asked. Those are listed in `refused` with their reason, as before.
    static func show(
        _ kind: String, _ arguments: [String], _ subjects: [SavedPlan.Subject], refused: [Named] = [], current: [Named] = [],
        notes: [String] = [], _ options: ApprovalOptions, line: (SavedPlan.Subject) -> String
    ) throws {
        var shown = Shown(
            kind: kind, arguments: arguments, subjects: subjects.map { Named($0.id, $0.facts) },
            refused: (refused + current).sorted { $0.id < $1.id }, notes: notes)
        if !subjects.isEmpty {
            let saved = SavedPlan(kind: kind, arguments: arguments, subjects: subjects, notes: notes)
            let id = try PlanStore().save(saved)
            shown.planId = id
            shown.approveBefore = saved.created.addingTimeInterval(PlanStore.lifetime)
            shown.apply = applyLine(kind, arguments, id)
        }
        if wantsJSON(options.json) {
            try printJSON(shown)
        } else {
            for s in subjects { print("  \(line(s))") }
            for r in shown.refused { print("  not \(r.id): \(r.reason)") }
            for n in notes { print(n) }
            if options.dryRun || subjects.isEmpty { print("Nothing changed.") }
            if options.dryRun, let apply = shown.apply { print("To do it: \(apply)") }
        }
        if options.dryRun || (subjects.isEmpty && refused.isEmpty) { return }
        guard let apply = shown.apply else {
            throw CLIError.refused("Nothing changed. " + refused.map { "\($0.id): \($0.reason)" }.joined(separator: " "))
        }
        throw CLIError.refused("Nothing changed. Show the user this plan; only if they agree, run: \(apply)")
    }

    /// Takes the plan the user agreed to, once. Nothing has changed when this throws, and only its last step spends the id.
    /// Keep the lock until the work is done. `names` says whether the command names what the plan names, where that is
    /// not the same words.
    static func take(
        _ kind: String, _ arguments: [String], _ options: ApprovalOptions, names: ((SavedPlan) -> Bool)? = nil
    ) throws -> (plan: SavedPlan, busy: BrewBusy) {
        let (plan, id) = try agreed(kind, options, nothing: "Nothing changed.", names: names ?? { $0.arguments == arguments })
        guard let busy = try BrewBusy() else {
            throw CLIError.failed("Homebrew is busy in another LightMac run. Nothing changed, and the plan still works.")
        }
        try PlanStore().use(id, kind: kind)
        return (plan, busy)
    }

    /// The plan the user agreed to, checked against what this command names and not yet spent: `PlanStore.use` is the
    /// caller's last step. `nothing` says that nothing happened, in the command's own words.
    static func agreed(
        _ kind: String, _ options: ApprovalOptions, nothing: String, names: (SavedPlan) -> Bool
    ) throws -> (plan: SavedPlan, id: String) {
        try CLIError.checkMayMove()
        guard let id = options.approved else {
            throw CLIError.refused(
                "--yes needs the plan the user agreed to. \(nothing) Run `clm \(words(kind)) --dry-run --json` with the same arguments, "
                    + "show the user the plan, then add `--yes --approved <planId>`.")
        }
        let plan = try PlanStore().load(id, kind: kind)
        guard names(plan) else {
            let named = (plan.arguments + plan.pick.flatMap { ["--pick", $0] }).joined(separator: " ")
            throw CLIError.refused(
                "The approved plan is for `\(named.isEmpty ? "no arguments" : named)`, not what this command names. \(nothing) "
                    + PlanStore.again(kind))
        }
        return (plan, id)
    }

    private static func words(_ kind: String) -> String {
        (ActionList.all.first { $0.name == kind }?.command ?? [kind]).joined(separator: " ")
    }

    /// The exact command line that carries out the plan: the command, its arguments, each pick, then the id.
    static func applyLine(_ kind: String, _ arguments: [String], pick: [String] = [], _ id: String) -> String {
        (["clm", words(kind)] + arguments.map(quoted) + pick.flatMap { ["--pick", quoted($0)] } + ["--yes", "--approved", id])
            .joined(separator: " ")
    }

    /// Prints what came of it. Anything that failed makes it exit 1.
    static func finish(_ done: Done, _ options: ApprovalOptions, line: (Named) -> String) throws {
        if wantsJSON(options.json) {
            try printJSON(done)
        } else {
            for d in done.done { print(line(d)) }
            for s in done.skipped { print("\(s.id): \(s.reason)") }
            for f in done.failed { print("\(f.id) failed: \(f.reason)") }
        }
        guard done.failed.isEmpty else {
            throw CLIError.failed("\(done.done.count) done, \(done.failed.count) failed. `failed` says why for each.")
        }
    }

    private static func quoted(_ word: String) -> String {
        word.wholeMatch(of: /[A-Za-z0-9@%+=:,.\/_-]+/) != nil ? word : "'" + word.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
