import ArgumentParser
import BrewKit
import CleanKit
import Foundation

struct Store: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "The app store: our collections, and any app in Homebrew's catalog. Installs nothing.",
        subcommands: [List.self, Info.self])

    struct List: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: ActionList.summary("store", "list"))
        @Flag(help: "Print JSON (default when piped).") var json = false

        struct App: Encodable {
            var token: String, kind: PackageKind, label: AppLabel, why: String
            /// From Homebrew's catalog; absent for a command line tool, or when the catalog could not be read.
            var name, summary: String?
            /// Absent for a command line tool: only apps are checked.
            var installed: Bool?
        }
        struct Group: Encodable {
            var id, title, audience, featured: String
            var apps: [App]
        }
        struct Output: Encodable {
            var collections: [Group]
            var problems: [String] = []
        }

        func run() throws {
            guard let url = Collections.defaultURL() else { throw CLIError.failed("Catalog/collections.json was not found.") }
            let file = try Collections.load(url), installer = try Brew.installer()
            let have = installer.homebrew?.installedCasks() ?? []
            var problems: [String] = [], known: [String: CatalogApp] = [:]
            do {
                for a in try blocking({ await Result.of { try await installer.catalog() } }).get() { known[a.token] = a }
            } catch { problems.append("Homebrew's app catalog could not be read: \(error.localizedDescription)") }
            let out = Output(
                collections: file.collections.map { c in
                    Group(
                        id: c.id, title: c.title, audience: c.audience, featured: c.featured,
                        apps: c.apps.map { a in
                            let app = a.kind == .cask ? known[a.token] : nil
                            return App(
                                token: a.token, kind: a.kind, label: a.label, why: a.why, name: app?.name, summary: app?.summary,
                                installed: a.kind == .cask ? have.contains(a.token) : nil)
                        })
                }, problems: problems)
            if wantsJSON(json) { return try printJSON(out) }
            for c in out.collections {
                print("\n\(c.title)  (\(c.audience))")
                for a in c.apps { print("  \(a.token)  \(a.why)\(a.installed == true ? "  · installed" : "")") }
            }
            for p in problems { print("\n\(p)") }
        }
    }

    struct Info: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: ActionList.summary("store", "info"))
        @Argument(help: "The app's exact name in Homebrew, such as `firefox`.") var token: String
        @Flag(help: "Print JSON (default when piped).") var json = false

        struct Output: Encodable {
            var token, name, summary, homepage: String
            var version: String?
            var pricing: Pricing, installs30d: Int, installed: Bool
        }

        func run() throws {
            let store = try Install.read()
            guard let a = store.apps[token] else { throw CLIError.failed("Homebrew's catalog has no app called \(Shown.line(token)).") }
            let out = Output(
                token: a.token, name: a.name, summary: a.summary, homepage: a.homepage, version: store.targets[token]?.version,
                pricing: a.pricing, installs30d: a.installs30d, installed: a.installed)
            if wantsJSON(json) { return try printJSON(out) }
            print("\(a.name)  \(out.version ?? "")\(a.installed ? "  · installed" : "")\n\(a.summary)\n\(a.homepage)")
        }
    }
}

struct Install: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: ActionList.summary("install"),
        discussion: "Apps only, by their exact name in Homebrew. One that needs an administrator password fails: install it from the app.")
    @Argument(help: "The apps' exact names in Homebrew, as `clm store` gives them.") var token: [String]
    @Flag(help: "Print one line of JSON per app on stderr while it works.") var progress = false
    @OptionGroup var approval: ApprovalOptions

    /// Homebrew's catalog. `fresh`: as it is this moment, asked for again, or the command fails; for a plan and for
    /// looking, a copy saved in the last minutes will do.
    static func read(fresh: Bool = false) throws -> (
        installer: HomebrewInstaller, apps: [String: CatalogApp], targets: [String: CaskTarget]
    ) {
        let installer = try Brew.installer(fresh: fresh)
        do {
            let (apps, targets) = try blocking {
                await Result.of { (try await installer.catalog(), try await installer.targets()) }
            }.get()
            return (installer, Dictionary(apps.map { ($0.token, $0) }, uniquingKeysWith: { a, _ in a }), targets)
        } catch {
            throw CLIError.failed(
                "Homebrew's app catalog could not be read: \(error.localizedDescription)\(fresh ? " Nothing changed, and the plan still works." : "")"
            )
        }
    }

    /// What a cask needs, judged against this catalog and what is installed now.
    static func needs(_ store: (installer: HomebrewInstaller, apps: [String: CatalogApp], targets: [String: CaskTarget]))
        -> CaskNeedsCheck
    {
        CaskNeedsCheck(targets: store.targets, offered: Set(store.apps.keys), brew: store.installer.homebrew)
    }

    func run() throws {
        let names = Set(token.map { $0.lowercased() }).sorted()
        // Before anything reads them: a tap, an option or a path is never an app.
        if let bad = names.first(where: { !CaskToken.isValid($0) }) {
            throw CLIError.refused("\"\(Shown.line(bad))\" is not an app name in Homebrew's catalog. Nothing changed.")
        }
        guard approval.wantsApply else { return try plan(names) }
        // The catalog as it is now, before the plan is spent: when it cannot be had, nothing is installed by an old one.
        guard try Brew.find() != nil else { throw CLIError.failed(BrewError.homebrewMissing.description) }
        try Brew.checkLock()
        let store = try Self.read(fresh: true)
        let (plan, busy) = try Approval.take("install", names, approval)
        try withExtendedLifetime(busy) { try apply(plan, store) }
    }

    private func plan(_ names: [String]) throws {
        let store = try Self.read()
        guard store.installer.homebrewInstalled else { throw CLIError.failed(BrewError.homebrewMissing.description) }
        try Brew.checkLock()
        if let unknown = names.first(where: { store.apps[$0] == nil }) {
            throw CLIError.failed("Homebrew's catalog has no app called \(unknown). Nothing changed.")
        }
        // Each named app with the apps Homebrew would install for it, those first. One that needs a command line tool,
        // or an app that cannot be installed, is refused whole.
        let check = Self.needs(store)
        var order: [String] = [], neededBy: [String: [String]] = [:], refused: [Named] = []
        for name in names where !check.installed.contains(name) {
            let (more, why) = check.check(name)
            if let why {
                refused.append(Named(name, reason: why))
                continue
            }
            for t in more where t != name { neededBy[t, default: []].append(name) }
            order += more.filter { !order.contains($0) }
        }
        try Approval.show(
            "install", names,
            order.compactMap { store.apps[$0] }.map { a in
                var facts = ["kind": PackageKind.cask.rawValue, "name": a.name]
                facts["version"] = store.targets[a.token]?.version
                if !names.contains(a.token) { facts["neededBy"] = neededBy[a.token]?.joined(separator: ", ") }
                return SavedPlan.Subject(id: a.token, facts: facts)
            }, refused: refused,
            current: names.filter(check.installed.contains).map { Named($0, reason: "already installed") },
            notes: [
                "Homebrew installs the newest version there is. An app that needs an administrator password is not installed. "
                    + "An app another one needs is installed first, and is in the plan with `neededBy`. "
                    + "Only apps are installed, never a command line tool: an app whose download needs one to open is refused, "
                    + "also when that tool is already installed.",
                Brew.envNote,
            ],
            approval
        ) { "Install \($0.facts["name"] ?? $0.id) \($0.facts["version"] ?? "")\($0.facts["neededBy"].map { " (for \($0))" } ?? "")" }
    }

    private func apply(
        _ plan: SavedPlan, _ store: (installer: HomebrewInstaller, apps: [String: CatalogApp], targets: [String: CaskTarget])
    ) throws {
        guard let brew = store.installer.homebrew else { throw CLIError.failed(BrewError.homebrewMissing.description) }
        let check = Self.needs(store), planned = Set(plan.subjects.map(\.id))
        var result = Approval.Done(kind: "install"), todo: [String] = [], requires: [String: [String]] = [:]
        for s in plan.subjects {
            // Each one again, as the catalog is now: a newer version can need more than the plan showed.
            let (more, why) = check.check(s.id)
            if check.installed.contains(s.id) {
                result.skipped.append(Named(s.id, reason: "already installed"))
            } else if store.apps[s.id] == nil {
                result.failed.append(Named(s.id, reason: "no longer in Homebrew's catalog"))
            } else if let why {
                result.failed.append(Named(s.id, reason: why))
            } else if let extra = more.first(where: { !planned.contains($0) }) {
                result.failed.append(Named(s.id, reason: "now needs \(extra), which was not in the plan. Ask for a new plan."))
            } else {
                todo.append(s.id)
                requires[s.id] = store.targets[s.id]?.needs.casks
            }
        }
        if !todo.isEmpty {
            let steps = BrewSteps(total: todo.count, progress: progress, talk: !wantsJSON(approval.json)), tokens = todo, needs = requires
            let containers = store.targets.filter { tokens.contains($0.key) }.mapValues(\.containers)
            try steps.run { try await store.installer.install(tokens, requires: needs, containers: containers, events: $0) }
            let have = brew.installedCasks()
            for s in plan.subjects where todo.contains(s.id) {
                if let why = steps.failure(s.id) {
                    result.failed.append(Named(s.id, reason: why))
                } else if !have.contains(s.id) {
                    result.failed.append(Named(s.id, reason: "Homebrew finished, but it is not installed."))
                } else {
                    var facts = s.facts
                    if let now = store.targets[s.id]?.version, now != facts["version"] { facts["versionNow"] = now }
                    result.done.append(Named(s.id, facts))
                }
            }
        }
        try Approval.finish(result, approval) { "Installed \($0.facts["name"] ?? $0.id)." }
    }
}
