import ArgumentParser
import CleanKit
import Foundation
import Uninstall

struct UninstallCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "uninstall",
        abstract: ActionList.summary("uninstall"))
    @Argument(help: "App name, bundle ID, cask token or path. Omit with --list or --orphans.") var app: String?
    @Flag(help: "List what would be removed (required for now).") var dryRun = false
    @Flag(help: "List installed apps.") var list = false
    @Flag(help: "List leftovers of apps that are no longer installed.") var orphans = false
    @Flag(help: "Print JSON (default when piped).") var json = false

    func run() throws {
        let u = LeftoverUninstaller()
        if list {
            let apps = blocking { await u.installedApps() }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            if wantsJSON(json) { return try printJSON(apps) }
            for a in apps {
                print(
                    "\(human(a.bytes).padding(toLength: 10, withPad: " ", startingAt: 0)) \(a.name)  \(a.bundleID)\(a.cask.map { "  cask \($0)" } ?? "")"
                )
            }
            return print("\n\(apps.count) apps")
        }
        if orphans {
            let found = blocking { await u.orphans() }
            if wantsJSON(json) { return try printJSON(found) }
            show(found)
            return print("\n\(found.count) leftovers of removed apps · \(human(found.reduce(0) { $0 + $1.bytes }))")
        }
        guard let query = app else { throw ValidationError("Name an app, or use --list or --orphans.") }
        guard dryRun else {
            throw CLIError.refused("Only --dry-run is supported from the command line; removal goes through the app with Undo.")
        }
        let apps = blocking { await u.installedApps() }
        let q = query.lowercased()
        guard
            let target = apps.first(where: {
                $0.path == Paths.expand(query) || $0.bundleID.lowercased() == q || $0.cask == q || $0.name.lowercased() == q
            }) ?? apps.first(where: { $0.name.lowercased().hasPrefix(q) })
        else { throw CLIError.failed("No installed app matches \"\(query)\". See `clm uninstall --list`.") }
        // The app's own rule: what the hidden list covers stays, and a trashed app's bundle is not part of it.
        let ignore = IgnoreList.load()
        let found = blocking { await u.plan(for: target) }
        let plan = found.offered(ignore)
        if wantsJSON(json) { return try printJSON(plan) }
        print("\(plan.app.name) \(plan.app.version ?? "")  \(Paths.tilde(plan.app.path))  \(human(plan.app.bytes))")
        for n in plan.notes { print("  note: \(n)") }
        if let why = plan.appRefusal(ignore) {
            print("\nNothing would go: \(why).")
            return print("Nothing was moved: this only shows what would go.")
        }
        show(plan.leftovers)
        if !plan.kept.isEmpty { print("\nstays (LightMac will not move these)") }
        for kept in plan.kept { print("      \(Paths.tilde(kept.path))  · \(kept.reason)") }
        let picked = plan.leftovers.filter(\.preselected)
        let appGoes = !plan.app.isTrashed(in: [Paths.home + "/.Trash"])
        let size = human((appGoes ? plan.app.bytes : 0) + picked.reduce(0) { $0 + $1.bytes })
        print("\n" + UninstallWords.summary(app: plan.app.name, appGoes: appGoes, leftovers: picked.count, size: size))
        print("Nothing was moved: this only shows what would go.")
    }

    private func show(_ leftovers: [Leftover]) {
        for c in Confidence.allCases {
            let items = leftovers.filter { $0.confidence == c }
            guard !items.isEmpty else { continue }
            print("\n\(c.rawValue)")
            for l in items {
                let shown = l.sizeKnown ? human(l.bytes) : "unknown"
                let size = shown.padding(toLength: 10, withPad: " ", startingAt: 0)
                let kind = UninstallWords.kind(of: l.path).padding(toLength: 18, withPad: " ", startingAt: 0)
                print("  \(l.preselected ? "[x]" : "[ ]") \(size) \(kind) \(Paths.tilde(l.path))  · \(l.reason)")
            }
        }
    }
}
