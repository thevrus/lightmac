import ArgumentParser
import CleanExec
import CleanKit
import Foundation
import Uninstall

struct Clean: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: ActionList.summary("clean"),
        discussion:
            "A script (piped output or --json) cleans in two steps: `clm clean --dry-run --json` prints the plan and its `planId`; `clm clean --yes --approved <planId>` moves only what that plan showed and what has not changed since. An id works once, for an hour."
    )
    @Option(
        help: """
            Which scan to clean from: quick (safest items only), stale (the saved scan) or deep (read everything, slower). \
            Default: stale, or the approved plan's own. Deep takes no more than stale here: only the safest \
            kinds of items move on their own; warmer ones go only with --recent or when picked by path.
            """) var plan: Plan?
    @Flag(help: "Only show what would move. Exits 0. Without it a terminal asks before moving, and a piped or --json run exits 2.")
    var dryRun = false
    @Flag(help: "Move the items to the Trash without asking.") var yes = false
    @Option(help: "With --yes: the id of the plan the user agreed to. Required when piped or with --json.") var approved: String?
    @Option(help: "Also take this item, whatever its safety level (repeatable). Protected items never go.") var pick: [String] = []
    @Flag(
        help:
            "Also take caches used in the last days that come back by themselves: what the app's Clean ticks. Never what is open, held or yours."
    )
    var recent = false
    @Option(help: "List only items of at least this many MB. Smaller ones still count and still move.") var minMB: UInt64 = 1
    @Flag(help: "Print JSON (default when piped).") var json = false

    struct PlanOutput: Encodable {
        /// The same two keys as every other plan: what made it, and the exact command to run once the user agreed.
        var kind = "clean"
        var apply: String?
        var planId: String?
        var approveBefore: Date?
        var plan: Plan
        var count: Int
        var totalBytes: UInt64
        /// What `--recent` would add. Absent when it was given.
        var recentBytes: UInt64?
        var pick: [String]
        var items: [Item]
        var refused: [Refusal]
        /// See `TerminalAccess.word`.
        var fullDiskAccess: Bool?
    }

    struct Output: Encodable {
        /// For `clm undo`. Absent when nothing moved.
        var id: String?
        var date: Date
        var plan: Plan
        var count: Int
        var totalBytes: UInt64
        var moved: [MovedItem]
        /// Meant to move, but did not. Any entry makes the command exit 1.
        var failed: [Refusal]
        /// In the plan made now, but not in the approved one.
        var skipped: [Refusal]
        /// Kept by the plan itself: its tier, or a place that is never cleaned.
        var refused: [Refusal]
        /// The open app whose quitting would free the most more (at least 100 MB). Absent otherwise.
        var quit: QuitHint?
    }

    func validate() throws {
        if approved != nil, !yes || dryRun { throw ValidationError("--approved goes with --yes, and not with --dry-run.") }
    }

    func run() throws {
        let remover = TrashRemover(scope: .clean)
        let picks = Set(pick.map(Self.pickPath)).sorted()
        if yes && !dryRun { return try clean(remover, picks) }
        let made = try Self.make(remover, chosen, picks, recent: recent)
        let more = recent ? nil : Self.recentBytes(made.report)
        guard !dryRun, !json, personAtTerminal() else { return try show(made.plan, picks, more: more) }
        try ask(remover, made.plan, picks, more: more)
    }

    private var chosen: Plan { plan ?? .stale }

    static func pickPath(_ raw: String) -> String {
        let rooted = raw.hasPrefix("/") || raw.hasPrefix("~") ? raw : FileManager.default.currentDirectoryPath + "/" + raw
        return IgnoreList.entry(rooted).path ?? raw
    }

    /// Planned from every item, however small: a small item that must stay keeps the folder around it.
    /// A pick the scan did not find is a mistake the caller must see, unless it was found when the plan was approved.
    static func make(
        _ remover: TrashRemover, _ plan: Plan, _ picks: [String], recent: Bool = false, approved: Bool = false
    ) throws -> (report: Report, plan: RemovalPlan) {
        let (report, planned) = try scanAndPlan(remover, plan, picks, recent: recent)
        let found = Set(report.items.map(\.path))
        let missing = picks.filter { !found.contains($0) }
        guard approved || missing.isEmpty else {
            throw CLIError.failed(
                "Not an item of the scan, so it cannot be picked: \(missing.joined(separator: ", ")). Nothing moved. "
                    + "Use a `path` from `clm scan --json --min-mb 0`.")
        }
        return (report, planned)
    }

    /// The scan, every item however small, and the plan a clean would make from it, ignore list applied. Moves nothing:
    /// `clm explain` and `clm free` read the same plan `clean` would carry out.
    static func scanAndPlan(_ remover: TrashRemover, _ plan: Plan, _ picks: [String] = [], recent: Bool = false) throws -> (
        report: Report, plan: RemovalPlan
    ) {
        // One read of the ignore list for the scan and the plan (CleanPlanner.plan(scanning:)). The app's rule for
        // dependency folders: only an old project's, unless picked (OldProjects). The ignore list keeps what it hides:
        // said here as kept, with its reason. What is in the Trash already, or where the remover cannot take it, is left
        // out as the app leaves it out.
        let ignore = IgnoreList.load()
        var (report, made) = CleanPlanner.plan(
            scanning: try loadRules(), with: remover, maxTier: plan.maxTier, picked: Set(picks), ignore: ignore)
        // The caches the app would tick go to the remover as picks.
        let ticked = recent ? DeepClean.tickedPicks(report.items, xcodeIsOpen: xcodeMayBeOpen(), ignore: ignore).paths : []
        // What goes only as part of a pick (a simulator's system data), as in the app: not what this plan takes anyway.
        let parts = Item.partsGoing(with: report.items.filter { picks.contains($0.path) }, in: report.items)
            .subtracting(ticked).subtracting(made.plan.items.map(\.path))
        if recent || !parts.isEmpty {
            // Planned again from the same scan.
            let picked = Set(picks).union(parts).union(ticked)
            made = CleanPlanner(ignore: ignore, trashFolders: remover.trashFolders)
                .plan(remover.plan(report.items, maxTier: plan.maxTier, picked: picked), picked: picked)
            // With its whole or not at all: when the whole stays, its parts were never asked for.
            made.plan.items.removeAll { parts.contains($0.path) }
        }
        return (report, RemovalPlan(items: made.plan.items, refused: made.plan.refused + made.ignored))
    }

    /// Unknown counts as open.
    private static func xcodeMayBeOpen() -> Bool { Processes.runningNamesOrNil()?.contains("Xcode") ?? true }

    /// What `--recent` would add to a plan made without it.
    static func recentBytes(_ report: Report) -> UInt64 {
        DeepClean.tickedPicks(report.items, xcodeIsOpen: xcodeMayBeOpen(), ignore: IgnoreList.load()).bytes
    }

    private func show(_ planned: RemovalPlan, _ picks: [String], more: UInt64?) throws {
        let name = chosen
        let saved = SavedPlan(plan: name, pick: picks, items: planned.items, recent: recent)
        if wantsJSON(json) {
            let id = try PlanStore().save(saved)
            try printJSON(
                PlanOutput(
                    apply: "clm clean --yes --approved \(id)", planId: id,
                    approveBefore: saved.created.addingTimeInterval(PlanStore.lifetime), plan: name,
                    count: planned.items.count, totalBytes: planned.bytes, recentBytes: more, pick: picks, items: planned.items,
                    refused: planned.refused, fullDiskAccess: TerminalAccess.word))
            // Exit 0 for an explicit --dry-run. Without it a script gets 2: the plan was shown, nothing moved, and it
            // needs the user's yes.
            if dryRun { return }
            throw CLIError.refused(
                "Nothing moved. Show the user this plan; only if they agree, run: clm clean --yes --approved \(id)")
        }
        let unlisted = list(planned, more: more)
        // A bare --yes is refused to a CI job or an agent, so they are not sent to it.
        print(personAtTerminal() ? "Nothing moved. Run again with --yes to clean." : "Nothing moved.")
        // A full disk must not hide the plan from a person: they can clean without the id.
        if let id = try? PlanStore().save(saved) {
            let what = unlisted.map { "these \(planned.items.count) items, with the \($0), not listed above" } ?? "only what is listed here"
            print("To move \(what): clm clean --yes --approved \(id)")
        }
    }

    /// The plan as a person reads it. Returns the words for what it did not list, nil when it listed everything.
    @discardableResult private func list(_ planned: RemovalPlan, more: UInt64?) -> String? {
        let shown = planned.items.filter { $0.bytes >= minMB << 20 }
        for i in shown {
            print("  \(human(i.bytes).padding(toLength: 10, withPad: " ", startingAt: 0)) \(Paths.tilde(i.path))")
        }
        let hidden = planned.items.count - shown.count
        let rest = "\(plural(hidden, "smaller item")), \(human(planned.bytes - shown.reduce(0) { $0 + $1.bytes }))"
        if hidden > 0 { print("  … and \(rest), not listed (--min-mb 0 lists all)") }
        printReasons("kept", planned.refused)
        print("\n\(chosen.rawValue) plan would move \(human(planned.bytes)) in \(planned.items.count) items to the Trash.")
        if let more, more > 0 { print("\(human(more)) more with --recent: caches used in the last days that come back by themselves.") }
        TerminalAccess.warn()
        return hidden > 0 ? rest : nil
    }

    /// A person at a terminal: the plan, then one question. A yes covers what was listed and nothing else, as an
    /// approved plan does: everything is checked again, and what is new or changed since stays.
    private func ask(_ remover: TrashRemover, _ planned: RemovalPlan, _ picks: [String], more: UInt64?) throws {
        list(planned, more: more)
        guard !planned.items.isEmpty else { return print("Nothing to clean right now.") }
        try CLIError.checkMayMove()
        let saved = SavedPlan(plan: chosen, pick: picks, items: planned.items, recent: recent)
        print("\nMove \(human(planned.bytes)) to the Trash? [y/N] ", terminator: "")
        fflush(stdout)
        // Keys pressed while the scan ran are not an answer to a question nobody had seen yet.
        tcflush(STDIN_FILENO, TCIFLUSH)
        let answer = readLine()?.trimmingCharacters(in: .whitespaces).lowercased()
        guard answer == "y" || answer == "yes" else { return print("Nothing moved.") }
        guard saved.isFresh else {
            throw CLIError.refused("The list is more than an hour old. Nothing moved. Run `clm clean` again.")
        }
        print("Checking each item again…")
        try carryOut(remover, chosen, saved)
    }

    private func clean(_ remover: TrashRemover, _ picks: [String]) throws {
        try CLIError.checkMayMove()
        if let approved {
            let store = PlanStore(), saved = try store.load(approved, kind: "clean")
            guard let savedName = saved.plan else {
                throw CLIError.refused("The saved plan does not say what to clean. Nothing moved. \(PlanStore.again("clean"))")
            }
            guard plan == nil || plan == savedName, picks.isEmpty || picks == saved.pick, !recent || saved.recent else {
                throw CLIError.refused(
                    "The approved plan is `--plan \(savedName.rawValue)`\(saved.pick.map { " --pick \($0)" }.joined())\(saved.recent ? " --recent" : ""), "
                        + "not what this command names. Nothing moved. \(PlanStore.again("clean"))")
            }
            try store.use(approved, kind: "clean")
            try carryOut(remover, savedName, saved)
        } else {
            // Planned and moved in one go: only for a person at a terminal, who asked for "whatever the plan covers now".
            guard !json, personAtTerminal() else {
                throw CLIError.refused(
                    "--yes needs the plan the user agreed to. Nothing moved. Run `clm clean --dry-run --json`, show the user the plan, "
                        + "then run `clm clean --yes --approved <planId>`.")
            }
            let (report, planned) = try Self.make(remover, chosen, picks, recent: recent)
            let failed = planned.refused.filter { picks.contains($0.path) }
            try move(remover, chosen, report, planned, go: planned.items, failed: failed, skipped: [])
        }
    }

    /// Moves what an agreed plan showed, and of that only what a scan made now still finds and has not changed.
    private func carryOut(_ remover: TrashRemover, _ name: Plan, _ saved: SavedPlan) throws {
        let (report, now) = try Self.make(remover, name, saved.pick, recent: saved.recent, approved: true)
        let (go, failed, skipped) = saved.compare(now)
        try move(remover, name, report, now, go: go, failed: failed, skipped: skipped)
    }

    private func move(
        _ remover: TrashRemover, _ name: Plan, _ report: Report, _ planned: RemovalPlan, go: [Item], failed: [Refusal],
        skipped: [Refusal]
    ) throws {
        var failed = failed
        // The executor checks each item again and adds what it would not or could not move to `refused`.
        let record = try remover.executeNow(RemovalPlan(items: go, refused: planned.refused))
        let tried = Set(go.map(\.path))
        failed += record.refused.filter { tried.contains($0.path) }
        let named = Set(failed.map(\.path))
        let refused = planned.refused.filter { !named.contains($0.path) }
        let quit = QuitHint.best(
            report.items, maxTier: name.maxTier, apps: QuitHint.regularApps(), taken: Set(record.moved.map(\.original)))
        if wantsJSON(json) {
            try printJSON(
                Output(
                    id: record.moved.isEmpty ? nil : record.id, date: record.date, plan: name, count: record.moved.count,
                    totalBytes: record.bytes, moved: record.moved, failed: failed, skipped: skipped, refused: refused,
                    quit: quit))
        } else {
            printReasons("kept", refused)
            printReasons("not in the approved plan, left alone", skipped)
            printReasons("did not move", failed)
            print("\nMoved \(human(record.bytes)) in \(record.moved.count) items to the Trash.")
            if !record.moved.isEmpty { print("Undo with: clm undo \(record.id)") }
            if let quit { print(quit.line) }
        }
        if !failed.isEmpty {
            throw CLIError.failed("Moved \(record.moved.count) items; \(failed.count) did not move. `failed` says why for each.")
        }
    }
}

func printReasons(_ title: String, _ list: [Refusal]) {
    guard !list.isEmpty else { return }
    print("\n\(title) (\(list.count)):")
    for r in list.prefix(15) { print("  \(Paths.tilde(r.path))  · \(r.reason)") }
    if list.count > 15 { print("  … \(list.count - 15) more (--json lists all)") }
}

struct Undo: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: ActionList.summary("undo"))
    @Argument(help: "The removal's id, from a clean's `--yes` result.") var id: String
    @Flag(help: "Print JSON (default when piped).") var json = false

    func run() throws {
        try CLIError.checkMayMove()
        // An uninstall made in the app can hold a cask's folder from a Homebrew Caskroom: Undo may put it back
        // there. With `CLM_HOME` set the remover's own rule stands: that home and its Trash folder only.
        let remover = TrashRemover(scope: .uninstall(roots: UninstallEnvironment.live().removalRoots))
        let result = try remover.undoNow(id)
        // An unknown id comes back as a failure that names the id. Nothing ran, so there is no result to print.
        if result.restored.isEmpty, result.failed.map(\.path) == [id] {
            throw CLIError.failed("No clean has the id \"\(id)\". The id is in the clean's `--yes` result.")
        }
        if wantsJSON(json) {
            try printJSON(result)
        } else {
            print("Put back \(result.restored.count) items.")
            for f in result.failed { print("  not put back: \(Paths.tilde(f.path))  · \(f.reason)") }
        }
        if !result.failed.isEmpty {
            throw CLIError.failed(
                "Put back \(result.restored.count) items; \(result.failed.count) did not go back. `failed` says why for each.")
        }
    }
}
