import ArgumentParser
import BrewKit
import CleanKit
import Foundation

struct UpdatesInstall: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "install", abstract: ActionList.summary("updates", "install"),
        discussion: "An app that is open is left alone. One that needs an administrator password fails: update it from the app.")
    @Argument(help: "The apps to update: name, bundle ID, path or Homebrew name, as `clm updates` gives them.") var app: [String] = []
    @Flag(help: "Every app Homebrew can update now. The plan names them; a later one is not in it.") var all = false
    @Flag(help: "Print one line of JSON per app on stderr while it works.") var progress = false
    @OptionGroup var approval: ApprovalOptions

    func validate() throws {
        if app.isEmpty != all { throw ValidationError("Name the apps, or pass --all.") }
    }

    func run() throws {
        guard approval.wantsApply else { return try plan() }
        // The catalog as it is now, before the plan is spent: when it cannot be had, nothing is updated by an old one.
        guard let brew = try Brew.find() else { throw CLIError.failed(BrewError.homebrewMissing.description) }
        try Brew.checkLock()
        let check = try Self.needsCheck(brew, fresh: true)
        let (plan, busy) = try Approval.take("updates.install", app, approval, names: covers)
        try withExtendedLifetime(busy) { try apply(plan, check) }
    }

    private func report() throws -> AppUpdateReport {
        guard let brew = try Brew.find() else { throw CLIError.failed(BrewError.homebrewMissing.description) }
        return try blocking { await Result.of { try await Brew.updates(brew).check() } }.get()
    }

    private static func words(_ s: SavedPlan.Subject) -> [String] {
        ([s.id] + ["app", "bundleID", "path"].compactMap { s.facts[$0] }).map { $0.lowercased() }
    }
    private static func subject(_ u: AppUpdate) -> SavedPlan.Subject {
        .init(
            id: u.token,
            facts: ["app": u.app, "bundleID": u.bundleID, "path": u.path, "installed": u.installed, "available": u.available])
    }

    private var typed: [String] { Set(app.map { $0.lowercased() }).sorted() }

    /// Why Homebrew must not update this cask now because of what its newest version needs, or nil. `brew upgrade` would
    /// install a missing cask or any command line tool it needs, unasked: those are refused, and an app it needs is
    /// installed first with `clm install`. A command line tool is never updated here, and neither is a cask from another
    /// tap than Homebrew's own: the catalog says nothing of what that one needs, though it may have one of the same name.
    private static func needs(_ u: AppUpdate, _ check: CaskNeedsCheck?, _ brew: Homebrew?) -> String? {
        if u.tool == .formula { return CaskOnly.toolLine }
        let tap = brew?.caskTap(u.token)
        guard tap == "homebrew/cask" else {
            let from = tap.map { "the tap \(Shown.line($0))" } ?? "a place its receipt does not name"
            return "\(u.token) was installed from \(from), not from Homebrew's own catalog, so what its update needs is not known. "
                + "Update it in Terminal with brew."
        }
        guard let check else { return "Homebrew's app catalog could not be read, so what the update needs is not known." }
        let (more, why) = check.check(u.token)
        if let why { return why }
        guard let missing = more.first else { return nil }
        return "\(u.token) now needs \(missing), which is not installed. Install it first with `clm install \(missing)`."
    }

    /// The catalog's word on what each cask needs, against what is installed now. Nil when it cannot be read. `fresh`:
    /// as the catalog is this moment, or the command fails.
    private static func needsCheck(_ brew: Homebrew?, fresh: Bool = false) throws -> CaskNeedsCheck? {
        do {
            let installer = try Brew.installer(fresh: fresh)
            let targets = try blocking { await Result.of { try await installer.targets() } }.get()
            return CaskNeedsCheck(targets: targets, offered: Set(targets.keys), brew: brew)
        } catch let error as CLIError {
            throw error
        } catch {
            guard fresh else { return nil }
            throw CLIError.failed(
                "Homebrew's app catalog could not be read: \(error.localizedDescription) Nothing changed, and the plan still works.")
        }
    }

    /// Whether the command has the words the plan was made with, or names every app of it and no other. With --all the plan
    /// itself is the list.
    private func covers(_ plan: SavedPlan) -> Bool {
        if all || typed == plan.arguments { return true }
        let named = app.map { name in plan.subjects.filter { Self.words($0).contains(name.lowercased()) }.map(\.id) }
        return !named.contains([]) && Set(named.joined()) == Set(plan.subjects.map(\.id))
    }

    private func plan() throws {
        let report = try report(), updates = report.updates
        try Brew.checkLock()
        var tokens = Set(updates.map(\.token)), current: [Named] = []
        if !all {
            tokens = []
            for name in app {
                let found = Set(updates.filter { Self.words(Self.subject($0)).contains(name.lowercased()) }.map(\.token))
                // Already at the newest version: nothing to do, which is not an error.
                let upToDate = report.upToDate.first { c in [c.app, c.bundleID, c.path].contains { $0.lowercased() == name.lowercased() } }
                if found.isEmpty, let now = upToDate {
                    current.append(Named(now.app, reason: "already up to date"))
                    continue
                }
                guard let token = found.first else {
                    throw CLIError.failed(
                        "No update found for \"\(Shown.line(name))\". See `clm updates`.\(report.problems.map { " \($0)" }.joined())")
                }
                guard found.count == 1 else {
                    throw CLIError.refused(
                        "\"\(Shown.line(name))\" is more than one app: \(found.sorted().joined(separator: ", ")). Nothing changed.")
                }
                tokens.insert(token)
            }
        }
        // Homebrew updates a whole cask at once: one app of it that cannot be updated keeps the others back.
        let updater = try Brew.updater(), brew = updater.homebrew, check = try Self.needsCheck(brew)
        var subjects: [SavedPlan.Subject] = [], refused: [Named] = []
        for token in tokens.sorted() {
            let apps = updates.filter { $0.token == token }
            if let why = apps.lazy.compactMap({ updater.whyNot($0) ?? Self.needs($0, check, brew) }).first {
                refused.append(Named(token, reason: why))
            } else {
                subjects += apps.map(Self.subject)
            }
        }
        // --all is kept as the names it stands for now.
        try Approval.show(
            "updates.install", all ? Set(subjects.map(\.id)).sorted() : typed, subjects, refused: refused, current: current,
            notes: report.problems + [
                "An app that is open when its turn comes is not updated. Only apps are updated, never a command line tool: "
                    + "an update whose download needs one to open is refused, also when that tool is already installed.", Brew.envNote,
            ], approval
        ) { "Update \($0.facts["app"] ?? $0.id) \($0.facts["installed"] ?? "") → \($0.facts["available"] ?? "")" }
    }

    private func apply(_ plan: SavedPlan, _ check: CaskNeedsCheck?) throws {
        let now = try report(), updater = try Brew.updater(), brew = updater.homebrew
        var result = Approval.Done(kind: "updates.install"), todo: [AppUpdate] = []
        for token in Set(plan.subjects.map(\.id)).sorted() {
            var go: [AppUpdate] = [], why: String?
            for s in plan.subjects where s.id == token {
                let path = s.facts["path"]
                if now.upToDate.contains(where: { $0.path == path }) { continue }
                if let u = now.updates.first(where: { $0.path == path }), u.token == token, u.installed == s.facts["installed"],
                    u.bundleID == s.facts["bundleID"]
                {
                    why = why ?? updater.whyNot(u) ?? Self.needs(u, check, brew)
                    go.append(u)
                } else {
                    why = "changed since the plan was shown"
                }
            }
            if let why {
                result.failed.append(Named(token, reason: why))
            } else if go.isEmpty {
                result.skipped.append(Named(token, reason: "already up to date"))
            } else {
                todo += go
            }
        }
        if !todo.isEmpty {
            let tokens = Set(todo.map(\.token)).sorted(), updates = todo
            let steps = BrewSteps(total: tokens.count, progress: progress, talk: !wantsJSON(approval.json))
            let containers = (check?.targets ?? [:]).filter { tokens.contains($0.key) }.mapValues(\.containers)
            try steps.run { try await updater.update(updates, containers: containers, events: $0) }
            for token in tokens {
                if let why = steps.failure(token) {
                    result.failed.append(Named(token, reason: why))
                    continue
                }
                guard let u = updates.first(where: { $0.token == token }) else { continue }
                var facts = Self.subject(u).facts
                // Newer than the plan said: the user agreed to the app, and Homebrew has only its newest version.
                if let shown = plan.subjects.first(where: { $0.facts["path"] == u.path })?.facts["available"], shown != u.available {
                    facts["available"] = shown
                    facts["availableNow"] = u.available
                }
                facts["note"] = steps.note(token)
                result.done.append(Named(token, facts))
            }
        }
        try Approval.finish(result, approval) { "Updated \($0.facts["app"] ?? $0.id)." }
    }
}
