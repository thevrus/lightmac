import ArgumentParser
import BrewKit
import CleanKit
import Foundation

struct Updates: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Installed apps with a newer version, and updating the ones Homebrew installed.",
        subcommands: [UpdatesList.self, UpdatesInstall.self], defaultSubcommand: UpdatesList.self)
}

struct UpdatesList: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "list", abstract: ActionList.summary("updates", "list"))
    @Argument(help: "With --dry-run: the app to update (name, bundle ID, path or cask token).") var app: String?
    @Flag(help: "Print the exact commands that would update the app, without running it.") var dryRun = false
    @Flag(help: "Show the state of Homebrew itself instead: outdated formulae, retired packages, cleanup size.") var homebrew = false
    @Flag(help: "Print JSON (default when piped).") var json = false

    func validate() throws {
        if app == nil, dryRun { throw ValidationError("Name the app: clm updates --dry-run <app>.") }
        if homebrew, dryRun { throw ValidationError("--homebrew and --dry-run do not go together.") }
    }

    func run() throws {
        if app != nil, !dryRun {
            throw CLIError.refused(
                "`clm updates <app>` only works with --dry-run. To update it, run `clm updates install <app> --dry-run` and show the user the plan."
            )
        }
        var notes: [String] = []
        let state = try Brew.state()
        if let line = state.cliLine {
            // The Homebrew view needs it. The list and a dry run go on as before: an app that
            // updates itself needs no brew, and one that does says so as it always did.
            if homebrew { throw CLIError.failed(line) }
            notes.append(line)
        }
        if homebrew, let brew = state.homebrew { return try showHomebrew(brew) }
        let found = state.homebrew
        var report = try blocking { await Result.of { try await Brew.updates(found).check() } }.get()
        // With JSON they are in `problems`: stderr is only for the error object.
        report.problems = notes + report.problems
        if !wantsJSON(json) { for p in report.problems { warn(p) } }
        if let app { return try showCommand(for: app, in: report) }
        if wantsJSON(json) { return try printJSON(report) }

        // Only what Homebrew can update is an update here; the rest is updated by someone else and only named.
        let brew = report.brewUpdates, elsewhere = report.elsewhere
        for u in brew {
            print("\(u.app)  \(u.installed) → \(u.available)  · Homebrew can update it (\(u.token))")
            if let note = u.note { print("    \(note)") }
        }
        if !brew.isEmpty { print() }
        let others = elsewhere.isEmpty ? "" : " · \(AppUpdateReport.casks(elsewhere)) updated outside LightMac"
        print(
            "\(AppUpdateReport.casks(brew)) to update\(others) · \(report.upToDate.count) up to date · "
                + "\(report.unchecked.count) not checked")
        for (keeper, why) in [
            (AppUpdate.Keeper.appStore, "updated by the App Store"), (.itself, "update themselves"),
            (.website, "updated from their website"),
        ] {
            // Two copies of one app are one name.
            var seen = Set<String>()
            let names = elsewhere.filter { $0.updatedBy == keeper && seen.insert($0.token).inserted }.map(\.app)
            if !names.isEmpty { print("  \(why): \(names.joined(separator: ", "))") }
        }
        for (reason, why) in AppUpdateReport.Unchecked.Reason.commandLineWords {
            let names = report.unchecked.filter { $0.reason == reason }.map(\.app)
            if !names.isEmpty { print("  \(why): \(names.joined(separator: ", "))") }
        }
        if !report.otherCasks.isEmpty {
            print("\nOutdated casks with no app here:")
            for c in report.otherCasks { print("  \(c.name)  \(c.installed) → \(c.available)") }
        }
    }

    private func showCommand(for query: String, in report: AppUpdateReport) throws {
        let q = query.lowercased()
        let found = report.updates.first {
            [$0.app, $0.bundleID, $0.token, $0.path].contains { $0.lowercased() == q }
        }
        guard let u = found else {
            let problems = wantsJSON(json) ? report.problems.map { " \($0)" }.joined() : ""
            throw CLIError.failed("No update found for \"\(query)\". See `clm updates`.\(problems)")
        }
        let updater = try Brew.updater()
        let command: String
        do { command = try updater.command(for: u) } catch { throw CLIError.failed("\(error)") }
        if wantsJSON(json) {
            struct Output: Encodable {
                var app: String
                var available: String
                var command: String
                var installed: String
                var note: String?
            }
            try printJSON(Output(app: u.app, available: u.available, command: command, installed: u.installed, note: updater.whyNot(u)))
            return
        }
        print(command)
        warn("\(u.app) \(u.installed) → \(u.available) · nothing was run (dry run)")
        if let why = updater.whyNot(u) { warn(why) }
    }

    private func showHomebrew(_ brew: Homebrew) throws {
        let h = try blocking { await Result.of { try await Brew.upkeep(brew) } }.get()
        if wantsJSON(json) { return try printJSON(h) }
        print("Homebrew \(h.version) in \(h.prefix)")
        print("\(h.formulae) formulae (\(h.formulaeOnRequest) you asked for) · \(h.casks) casks")
        print("cleanup would free \(h.cleanupBytes.map(human) ?? "an unknown amount")")
        for r in h.retired {
            let until = r.state == .deprecated ? r.disabledOn.map { ", disabled on \($0)" } ?? "" : ""
            print("\(r.name) is \(r.state.rawValue) since \(r.date ?? "?")\(until) (\(r.reason ?? "no reason given"))")
        }
        print("\n\(h.outdatedFormulae.count) outdated formulae")
        for f in h.outdatedFormulae { print("  \(f.name)  \(f.installed) → \(f.available)\(f.pinned ? "  pinned" : "")") }
    }

    private func warn(_ text: String) { FileHandle.standardError.write(Data("\(text)\n".utf8)) }
}

extension Result where Failure == any Error {
    static func of(_ work: () async throws -> Success) async -> Self {
        do { return .success(try await work()) } catch { return .failure(error) }
    }
}
