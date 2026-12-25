import CleanKit
import Foundation

public struct AppUpdate: Codable, Sendable, Equatable, Identifiable {
    public enum Source: String, Codable, Sendable {
        /// Homebrew installed this app and says it is behind.
        case homebrew
        /// Homebrew's catalog lists a newer version of an app it did not install.
        case catalog
        /// Homebrew installed it once, but the copy on disk now comes from the App Store.
        case appStore
    }

    public enum How: String, Codable, Sendable {
        /// We can update it, through Homebrew.
        case brew
        /// It updates itself, or its store does. We only open it.
        case openApp
    }

    public enum Keeper: String, Codable, Sendable {
        case appStore
        case itself
        case website
    }

    public var app: String
    public var bundleID: String
    public var path: String
    public var installed: String
    public var available: String
    public var source: Source
    public var how: How
    /// The cask that describes it.
    public var token: String
    public var note: String?
    /// Set when `how` is `.openApp`.
    public var keeper: Keeper?
    /// A command-line tool, not an app: a formula, or a cask with no app on this Mac. It has no path.
    public var tool: Tool?
    public var id: String { tool == nil ? path : "\(tool!.rawValue):\(token)" }
    /// What its state and events are kept under: a formula never shares a cask's, even with the same name.
    public var key: String { tool == .formula ? "formula:" + token : token }

    public enum Tool: String, Codable, Sendable {
        case formula, cask
    }

    public init(
        app: String, bundleID: String, path: String, installed: String, available: String, source: Source, how: How, token: String,
        note: String? = nil, keeper: Keeper? = nil, tool: Tool? = nil
    ) {
        self.app = app
        self.bundleID = bundleID
        self.path = path
        self.installed = installed
        self.available = available
        self.source = source
        self.how = how
        self.token = token
        self.note = note
        self.keeper = keeper
        self.tool = tool
    }

    /// A command-line tool Homebrew says is behind.
    public static func tool(_ package: OutdatedPackage, _ kind: Tool) -> AppUpdate {
        AppUpdate(
            app: package.name, bundleID: "", path: "", installed: package.installed, available: package.available, source: .homebrew,
            how: .brew, token: package.name, tool: kind)
    }
}

extension AppUpdate {
    /// Who updates it when LightMac cannot. Nil when Homebrew can (`how == .brew`). A report saved before keepers existed
    /// said who in its source and note.
    public var updatedBy: Keeper? {
        guard how != .brew else { return nil }
        return keeper ?? (source == .appStore ? .appStore : note == nil ? .itself : .website)
    }
}

extension AppUpdateReport {
    /// What Ask answers with: names and versions in each kind, problems in plain words.
    public var updatesSummary: UpdatesSummary {
        func line(_ update: AppUpdate) -> UpdateLine {
            UpdateLine(name: update.app, installed: update.installed, available: update.available)
        }
        var tools = updates.filter { $0.tool != nil }.map(line)
        var seen = Set(tools.map(\.name))
        for package in (formulae ?? []) + otherCasks where !seen.contains(package.name) {
            tools.append(UpdateLine(name: package.name, installed: package.installed, available: package.available))
            seen.insert(package.name)
        }
        return UpdatesSummary(
            brew: updates.filter { $0.how == .brew && $0.tool == nil }.map(line),
            elsewhere: elsewhere.map(line),
            tools: tools,
            problems: problems)
    }

    /// What LightMac can update: only these are counted as updates.
    public var brewUpdates: [AppUpdate] { updates.filter { $0.how == .brew } }
    /// Behind, but updated by the App Store, the app itself or its website.
    public var elsewhere: [AppUpdate] { updates.filter { $0.how != .brew } }
    /// Two copies of one app are one update: numbers count casks.
    public static func casks(_ list: [AppUpdate]) -> Int { Set(list.map(\.key)).count }
}

public struct AppUpdateReport: Codable, Sendable, Equatable {
    public struct Current: Codable, Sendable, Equatable, Identifiable {
        public var app: String
        public var bundleID: String
        public var path: String
        public var installed: String
        public var id: String { path }

        public init(app: String = "", bundleID: String = "", path: String = "", installed: String = "") {
            self.app = app
            self.bundleID = bundleID
            self.path = path
            self.installed = installed
        }
    }

    /// An app nothing can be said about. Never show it as up to date.
    public struct Unchecked: Codable, Sendable, Equatable {
        public enum Reason: String, Codable, Sendable {
            /// The App Store or Setapp updates it, and we do not ask them.
            case store
            /// No cask is about this app.
            case notInCatalog
            /// Several casks could be about it (`firefox`, `firefox@beta`), or one might be and nothing proves it.
            case ambiguous
            case versionsDiffer
            /// The user told Homebrew to keep the version it has.
            case pinned
            /// Homebrew or its catalog could not be read.
            case sourceFailed
        }
        public var app: String
        public var path: String
        public var reason: Reason

        public init(app: String = "", path: String = "", reason: Reason = .notInCatalog) {
            self.app = app
            self.path = path
            self.reason = reason
        }
    }

    public var updates: [AppUpdate] = []
    public var upToDate: [Current] = []
    public var unchecked: [Unchecked] = []
    /// Outdated casks with no app on this Mac: command line tools, fonts, Java, or an app that was deleted.
    public var otherCasks: [OutdatedPackage] = []
    /// Which of `otherCasks` put only command-line tools on the Mac, so updating one cannot touch an app.
    /// Nil in a report saved before they were told apart.
    public var toolCasks: Set<String>?
    /// Outdated formulae: command-line tools. Nil in a report saved before they were read.
    public var formulae: [OutdatedPackage]?
    /// What could not be read, in plain words. The rest of the report still holds.
    public var problems: [String] = []

    public init(
        updates: [AppUpdate] = [], upToDate: [Current] = [], unchecked: [Unchecked] = [], otherCasks: [OutdatedPackage] = [],
        toolCasks: Set<String>? = nil, formulae: [OutdatedPackage]? = nil, problems: [String] = []
    ) {
        self.toolCasks = toolCasks
        self.formulae = formulae
        self.updates = updates
        self.upToDate = upToDate
        self.unchecked = unchecked
        self.otherCasks = otherCasks
        self.problems = problems
    }
}

extension AppUpdateReport.Unchecked.Reason {
    public static let commandLineWords: [(reason: Self, words: String)] = [
        (.store, "updated by its store"), (.notInCatalog, "not in Homebrew's catalog"),
        (.ambiguous, "no one cask is surely about it"), (.versionsDiffer, "versions cannot be compared"),
        (.pinned, "pinned in Homebrew"), (.sourceFailed, "source not read"),
    ]

    public static let appTitles: [(reason: Self, title: String)] = [
        (.sourceFailed, "Couldn’t check"), (.store, "Updated by the App Store or Setapp"), (.notInCatalog, "Not available to update here"),
        (.pinned, "Held at this version"), (.ambiguous, "Couldn’t match these to an app in Homebrew"),
        (.versionsDiffer, "Couldn’t compare versions"),
    ]
}

/// Finds installed apps with a newer version. Reads only, and asks nobody but Homebrew.
public struct AppUpdates: Sendable {
    public var homebrew: Homebrew?
    public var cache: APICache
    public var baseEnvironment: [String: String]
    public var appFolders: [String]
    public var platform: MacPlatform

    public init(
        homebrew: Homebrew? = Homebrew.locate(),
        cache: APICache = APICache(dir: BrewKitPaths.apiCache, fetcher: URLSessionFetcher()),
        baseEnvironment: [String: String] = ProcessInfo.processInfo.environment,
        appFolders: [String]? = nil,
        platform: MacPlatform = .current
    ) {
        self.homebrew = homebrew
        self.cache = cache
        self.baseEnvironment = baseEnvironment
        self.appFolders = appFolders ?? AppBundle.defaultFolders
        self.platform = platform
    }

    /// Throws only when cancelled: a source that fails is named in `problems`.
    public func check() async throws -> AppUpdateReport {
        async let outdated = outdatedCasks()
        async let catalog = catalogRecords()
        async let tools = outdatedFormulae()
        let (brewAnswer, catalogAnswer, toolAnswer) = await (outdated, catalog, tools)
        try Task.checkCancellation()
        var report = Self.report(
            apps: AppBundle.discover(in: appFolders), casks: homebrew.map { InstalledCask.all(prefix: $0.prefix) } ?? [],
            outdated: brewAnswer, catalog: catalogAnswer.map(\.value))
        switch toolAnswer {
        // A pinned tool stays where the user put it.
        case .success(let list): report.formulae = list.filter { !$0.pinned }
        case .failure(let e): report.problems.append("Homebrew could not list its command-line tools: \(Self.describe(e))")
        }
        if let note = homebrew.flatMap({ Homebrew.selfUpdateNote(lastUpdate: $0.lastSelfUpdate()) }) { report.problems.append(note) }
        if let stale = (try? catalogAnswer.get())?.stale {
            let from = stale.savedAt.map { " from " + $0.formatted(.iso8601.year().month().day()) } ?? ""
            report.problems.append(
                "Homebrew's app catalog could not be refreshed, so newer versions may be missing. Used the saved copy\(from): \(Self.describe(stale.error))"
            )
        }
        return report
    }

    private func outdatedCasks() async -> Result<[OutdatedPackage], any Error> {
        guard let homebrew else { return .success([]) }
        do {
            return .success(try await HomebrewQuery(homebrew: homebrew, baseEnvironment: baseEnvironment).outdatedCasks())
        } catch { return .failure(error) }
    }

    private func outdatedFormulae() async -> Result<[OutdatedPackage], any Error> {
        guard let homebrew else { return .success([]) }
        do {
            return .success(try await HomebrewQuery(homebrew: homebrew, baseEnvironment: baseEnvironment).outdatedFormulae())
        } catch { return .failure(error) }
    }

    private func catalogRecords() async -> Result<(value: [CaskVersionRecord], stale: StaleCopy?), any Error> {
        do {
            return .success(
                try await cache.load(CaskCatalog.casksURL, key: "cask") { [platform] in
                    try CaskCatalog.parseVersions($0, platform: platform)
                })
        } catch { return .failure(error) }
    }

    // MARK: - Deciding

    private enum Answer {
        case update(AppUpdate)
        case current
        case unchecked(AppUpdateReport.Unchecked.Reason)
    }

    static func report(
        apps: [AppBundle], casks: [InstalledCask], outdated: Result<[OutdatedPackage], any Error>,
        catalog: Result<[CaskVersionRecord], any Error>
    ) -> AppUpdateReport {
        var report = AppUpdateReport()
        if case .failure(let e) = outdated { report.problems.append("Homebrew could not list its updates: \(describe(e))") }
        if case .failure(let e) = catalog { report.problems.append("Homebrew's app catalog could not be read: \(describe(e))") }
        let behind = (try? outdated.get()).map { Dictionary($0.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a }) }
        let records = try? catalog.get()
        let index = CatalogIndex(records ?? [])

        var withApp: Set<String> = []
        for app in apps {
            let answer: Answer
            if let cask = casks.first(where: { $0.installed(app) }) {
                withApp.insert(cask.token)
                if let behind {
                    answer = fromHomebrew(app, cask, outdated: behind[cask.token], record: index.record(for: cask))
                } else {
                    answer = .unchecked(.sourceFailed)
                }
            } else if app.fromAppStore || app.path.contains("/Setapp/") {
                answer = .unchecked(.store)
            } else {
                answer = records == nil ? .unchecked(.sourceFailed) : fromCatalog(app, index, hinted: casks.contains { $0.mentions(app) })
            }
            switch answer {
            case .update(let u): report.updates.append(u)
            case .current:
                report.upToDate.append(
                    .init(
                        app: app.name, bundleID: app.bundleID, path: app.path, installed: app.versions.short ?? app.versions.build ?? ""))
            case .unchecked(let why): report.unchecked.append(.init(app: app.name, path: app.path, reason: why))
            }
        }
        report.updates.sort { $0.app.localizedStandardCompare($1.app) == .orderedAscending }
        report.upToDate.sort { $0.app.localizedStandardCompare($1.app) == .orderedAscending }
        report.otherCasks = ((try? outdated.get()) ?? []).filter { !withApp.contains($0.name) && $0.available != "latest" }
        let commandLine = Set(casks.filter(\.identity.commandLineOnly).map(\.token))
        report.toolCasks = Set(report.otherCasks.map(\.name)).intersection(commandLine)
        return report
    }

    /// Homebrew knows what it installed, but an app that updates itself moves past that. So the
    /// copy on disk decides. When its version cannot be compared, Homebrew is believed, unless the
    /// copy is past the version Homebrew recorded.
    private static func fromHomebrew(
        _ app: AppBundle, _ cask: InstalledCask, outdated: OutdatedPackage?, record: CaskVersionRecord?
    ) -> Answer {
        if outdated?.pinned == true { return .unchecked(.pinned) }
        guard cask.version != "latest", outdated?.available != "latest" else { return .unchecked(.versionsDiffer) }
        guard let outdated else { return .current }
        var shown = AppVersion.display(installed: app.versions, cask: outdated.available)
        switch AppVersion.verdict(installed: app.versions, cask: outdated.available) {
        case .current: return .current
        case .unknown:
            let updatesItself = record?.autoUpdates ?? true
            guard !app.fromAppStore, !(updatesItself && AppVersion.isPast(app.versions, recorded: outdated.installed)) else {
                return .unchecked(.versionsDiffer)
            }
            shown = AppVersion.display(recorded: outdated.installed, cask: outdated.available)
        case .outdated: break
        }
        return .update(
            AppUpdate(
                app: app.name, bundleID: app.bundleID, path: app.path, installed: shown.installed, available: shown.available,
                source: app.fromAppStore ? .appStore : .homebrew, how: app.fromAppStore ? .openApp : .brew, token: cask.token,
                note: app.fromAppStore
                    ? "This copy comes from the App Store. Update it there; the store may get this version later." : nil,
                keeper: app.fromAppStore ? .appStore : nil))
    }

    /// `hinted`: an installed cask mentions this app, without proof that it is about it.
    private static func fromCatalog(_ app: AppBundle, _ index: CatalogIndex, hinted: Bool) -> Answer {
        switch index.match(app) {
        case .none: return .unchecked(hinted ? .ambiguous : .notInCatalog)
        case .ambiguous: return .unchecked(.ambiguous)
        case .cask(let record):
            switch AppVersion.verdict(installed: app.versions, cask: record.version) {
            case .current: return .current
            case .unknown: return .unchecked(.versionsDiffer)
            case .outdated:
                let shown = AppVersion.display(installed: app.versions, cask: record.version)
                return .update(
                    AppUpdate(
                        app: app.name, bundleID: app.bundleID, path: app.path, installed: shown.installed, available: shown.available,
                        source: .catalog, how: .openApp, token: record.token,
                        note: record.autoUpdates
                            ? nil : "Homebrew did not install it, so get the new version from the app or its website.",
                        keeper: record.autoUpdates ? .itself : .website))
            }
        }
    }

    private static func describe(_ error: any Error) -> String {
        (error as? BrewError)?.description ?? error.localizedDescription
    }
}

/// The catalog by app file name, for apps Homebrew did not install.
struct CatalogIndex {
    enum Match: Equatable {
        case none, ambiguous
        case cask(CaskVersionRecord)
    }

    private var byFile: [String: [CaskVersionRecord]] = [:]
    private var byToken: [String: CaskVersionRecord] = [:]

    init(_ records: [CaskVersionRecord]) {
        for r in records {
            byToken[r.token] = r
            for file in r.identity.apps { byFile[file, default: []].append(r) }
        }
    }

    /// The catalog holds only Homebrew's own casks; a tap can use the same name for another app.
    func record(for cask: InstalledCask) -> CaskVersionRecord? { cask.tap == "homebrew/cask" ? byToken[cask.token] : nil }

    /// The one cask about this app, by file name and bundle id. A cask that names no bundle id may
    /// be about another app of the same name, so it never counts as a match.
    func match(_ app: AppBundle) -> Match {
        let named = byFile[app.fileName.lowercased()] ?? []
        let id = app.bundleID.lowercased()
        let proven = named.filter { $0.identity.ids.contains(id) }
        let silent = named.filter { $0.identity.ids.isEmpty }
        if proven.isEmpty, silent.isEmpty { return .none }
        guard proven.count == 1, silent.isEmpty else { return .ambiguous }
        return proven[0].usable ? .cask(proven[0]) : .none
    }
}
