import ArgumentParser
import CleanKit
import Foundation
import Uninstall

struct Leftovers: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "leftovers",
        abstract: "What deleted apps left behind: list it, or move it to the Trash.",
        subcommands: [List.self, Clean.self], defaultSubcommand: List.self)

    /// The report as the app's screen reads it: what the ignore list covers stays, with its reason.
    static func report(_ u: LeftoverUninstaller) throws -> OrphanReport {
        let found = blocking { await u.orphanReport() }
        return found.offered(try loadRules().resolve(IgnoreList.load(), at: found.items.map(\.path)))
    }

    struct List: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: ActionList.summary("leftovers", "list"))
        @Flag(help: "Print JSON (default when piped).") var json = false

        func run() throws {
            let report = try Leftovers.report(LeftoverUninstaller(env: Removers.environment()))
            if wantsJSON(json) { return try printJSON(report) }
            for group in report.groups {
                print("\n\(group.name)  \(group.identifier)  \(human(group.bytes))")
                for item in group.items {
                    let size = (item.sizeKnown ? human(item.bytes) : "unknown").padding(toLength: 10, withPad: " ", startingAt: 0)
                    print("  \(item.preselected ? "[x]" : "[ ]") \(size) \(Paths.tilde(item.path))  · \(item.reason)")
                }
                for kept in group.kept { print("  stays          \(Paths.tilde(kept.path))  · \(kept.reason)") }
            }
            for note in report.notes { print("\nnote: \(note)") }
            let items = report.items
            let ticked = items.filter(\.preselected)
            let kept = report.groups.reduce(0) { $0 + $1.kept.count }
            print(
                "\nLeft behind by deleted apps: \(items.count) items, \(human(report.bytes)) · "
                    + "\(ticked.count) ticked (\(human(ticked.reduce(0) { $0 + $1.bytes }))) · \(kept) stay · nothing moved")
        }
    }

    struct Clean: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: ActionList.summary("leftovers", "clean"),
            discussion:
                "The plan holds what the app's screen selects by itself: items with strong proof that nothing holds. `--app`, `--all` and `--pick` add more of what `clm leftovers` lists, for apps you know are gone. What is held (documents inside, claimed by another app) always stays; what a deleted app left goes only with `--pick` while it is still in the Trash, or when Spotlight cannot be asked whether it is gone. Undo with `clm undo <id>`."
        )
        @Option(help: "Also take this listed item (repeatable): a `path` from `clm leftovers list --json`.") var pick: [String] = []
        @Option(help: "Also take all that this deleted app left (repeatable): its name or identifier in the list.") var app: [String] = []
        @Flag(help: "Also take every listed item that nothing holds, of apps surely gone.") var all = false
        @OptionGroup var options: ApprovalOptions

        func run() throws {
            let u = LeftoverUninstaller(env: Removers.environment())
            let remover = Removers.uninstall(u.env), picks = Removal.paths(pick)
            let words = (all ? ["--all"] : []) + Set(app).sorted().flatMap { ["--app", $0] }
            if options.wantsApply {
                let saved = try Removal.take("leftovers.clean", words, pick: picks, options)
                let now = try plan(u, remover, picks, strict: false)
                let done = try Removal.carryOut(saved, now) { plan in
                    try blocking { await Result.of { try await remover.execute(plan) } }.get()
                }
                return try Removal.finish(
                    "leftovers.clean", done.record, failed: done.failed, skipped: done.skipped, refused: done.refused, options)
            }
            try Removal.show("leftovers.clean", words, pick: picks, try plan(u, remover, picks, strict: true), options)
        }

        /// Leftovers alone, as hand picks: never a plan made for Clean, never anything in a Caskroom.
        private func plan(_ u: LeftoverUninstaller, _ remover: UninstallRemover, _ picks: [String], strict: Bool) throws -> RemovalPlan {
            let report = try Leftovers.report(u)
            let rows = Dictionary(report.items.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
            if strict {
                let kept = Dictionary(report.groups.flatMap(\.kept).map { ($0.path, $0.reason) }, uniquingKeysWith: { a, _ in a })
                for p in picks {
                    if let why = kept[p] { throw CLIError.refused("\(Paths.tilde(p)) stays: \(why). Nothing moved.") }
                    guard let row = rows[p] else {
                        throw CLIError.failed(
                            "\(Paths.tilde(p)) is not listed as left behind by a deleted app. Nothing moved. See `clm leftovers list --json`."
                        )
                    }
                    if row.held == true { throw CLIError.refused("\(Paths.tilde(p)) stays: \(row.reason). Nothing moved.") }
                }
            }
            if strict, let name = app.first(where: { report.groups(named: $0).isEmpty }) {
                throw CLIError.failed("\(name) is not in the list of deleted apps. Nothing moved. See `clm leftovers list --json`.")
            }
            let (chosen, stays) = report.selection(picks: picks, apps: app, all: all)
            let (items, refused) = report.removalItems(ticked: chosen, named: chosen)
            var plan = remover.plan(leftovers: items)
            plan.refused = refused + stays + plan.refused
            return plan
        }
    }
}
