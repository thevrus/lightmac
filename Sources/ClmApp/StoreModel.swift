import AppKit
import BrewKit
import CleanKit
import Foundation
import Observation

/// Apps > Install: the curated collections, the categories and a search over Homebrew's whole list. Each app has its own
/// Get button; a new Mac can also tick several and install them together. Installs run one at a time, in the order they
/// were asked for. Nothing is ticked for the user, and nothing installs without a press.
@MainActor @Observable
final class StoreModel {
    enum Status: Equatable {
        case waiting
        case installing(String?)
        case done
        case failed(String?)
    }

    struct Row: Identifiable, Equatable {
        var id: String { token }
        var token: String
        var name: String
        var why: String
        var price: String
        /// On this Mac, through Homebrew or not.
        var installed: Bool
        /// Where it is, when Homebrew did not install it.
        var path: String?
        var featured: Bool
    }

    struct Shelf: Identifiable, Equatable {
        var id: String
        var title: String
        var audience: String
        var rows: [Row]
    }

    enum Action: Equatable {
        case get
        /// Its turn comes after the installs before it.
        case waiting
        case installing
        case open(String)
        /// Installed, with nothing to open: a font, a driver, or a copy Homebrew lost track of.
        case installed
    }

    struct About: Equatable {
        var row: Row
        var summary: String?
        var version: String?
        var website: URL?
        /// Through Homebrew, by everyone, in the last 30 days.
        var installs: Int?
        /// The oldest macOS it runs on, "14".
        var minimumMacOS: String?
        var category: Shelf?
        var shelves: [Shelf]
        /// "Updates itself" or "LightMac keeps it up to date"; nil for an app Homebrew did not install.
        var updates: String?
        var downloadsFrom: String?
        /// Only what is true for this Mac: "Needs Rosetta".
        var warnings: [String] = []
        /// Homebrew's note after installing, in one plain sentence when we know what it means.
        var afterInstalling: String?
        /// Homebrew's own note, when no plain sentence says it: under Details.
        var note: String?
        var puts: [String] = []

        /// The most installed apps of the same category, without this one.
        func similar(_ count: Int) -> [Row] { Array((category?.rows ?? []).lazy.filter { $0.token != row.token }.prefix(count)) }
    }

    static let mostResults = 60

    private(set) var shelves: [Shelf] = []
    private(set) var categories: [Shelf] = []
    /// Looks through Homebrew's whole list, not only the collections.
    var search = "" { didSet { if search != oldValue { results = find(search) } } }
    private(set) var results: [Row] = []
    private(set) var loaded = false
    /// Why installed apps are not marked, when Homebrew's list could not be read.
    private(set) var catalogNote: String?
    var ticked: Set<String> = []
    /// Choosing several apps to install together, instead of one Get at a time.
    var selecting = false
    var picking: Bool { selecting || !ticked.isEmpty }

    private(set) var queue: [String] = []
    private(set) var status: [String: Status] = [:]
    private(set) var installing = false
    private(set) var lines: [String: [String]] = [:]
    private(set) var progress: [String: Double] = [:]
    private var batch: Task<Void, any Error>?
    private var stoppedOne: String?
    @ObservationIgnored private var runs = 0
    /// Counts the shelves published, so one built away from the main thread is not put over a newer one.
    @ObservationIgnored private var builds = 0
    var showProgress = false

    @ObservationIgnored var onInstall: (() -> Void)?

    @ObservationIgnored var isUpdating: () -> Bool = { false }
    @ObservationIgnored var isCleaning: () -> Bool = { false }

    private var collections: Collections?
    private var catalog: [String: CatalogApp] = [:]
    private var ours: [String: Collections.App] = [:]
    @ObservationIgnored private var paths: [String: String?] = [:]
    private var findable: [StoreSearch.Entry] = []
    private var next: [String] = []
    private var sorting: Categories?
    private var categoryOf: [String: String] = [:]
    private var names: [String: String] = [:]
    /// Where the app a cask installed is. Nil: it has none, or it is gone.
    @ObservationIgnored var appPath: @MainActor (String) -> String?
    @ObservationIgnored var openApp: @MainActor (String) -> Void
    private let services: Services
    /// Whether Homebrew is usable; the install guide when it is not. Shared with Updates.
    let homebrew: HomebrewModel
    init(services: Services, homebrew: HomebrewModel? = nil) {
        self.services = services
        self.homebrew = homebrew ?? HomebrewModel(services: services)
        appPath = services.system.appPath
        let open = services.system.open
        openApp = { open(URL(fileURLWithPath: $0)) }
    }

    var homebrewInstalled: Bool { homebrew.isUsable }
    var showsHomebrewPanel: Bool { homebrew.showsPanel }

    func load() async {
        // Apps come and go while another page is open: each visit looks again at which are here.
        guard !loaded else { return await look() }
        await reading.run(until: { loaded }) { [self] in await readFirst() }
    }

    /// The warm-up and the page share the first read.
    private let reading = SharedRead()

    private func readFirst() async {
        await homebrew.checkOnce()
        let read = services.collections, readCategories = services.categories
        (collections, sorting) = await Background.run { (read(), readCategories()) }
        categoryOf = sorting?.byToken ?? [:]
        names = Dictionary(
            (collections?.collections ?? []).flatMap(\.apps).compactMap { app in app.name.map { (app.token, $0) } },
            uniquingKeysWith: { a, _ in a })
        ours = Dictionary(
            (collections?.collections ?? []).flatMap(\.apps).filter { $0.kind == .cask }.map { ($0.token, $0) },
            uniquingKeysWith: { a, _ in a })
        do {
            let fetched = try await services.installer.catalog()
            catalog = await Background.run { StoreShelving.byToken(fetched) }
        } catch {
            catalogNote = "Couldn’t read Homebrew’s app list, so installed apps aren’t marked."
        }
        await rebuildAway()
        await index()
        // Typed while the list loaded.
        results = find(search)
        loaded = true
    }

    func homebrewBecameUsable() async { await look() }

    private func look() async {
        let before = runs
        // An install that started meanwhile knows more than this list does.
        guard loaded, !installing else { return }
        let fresh: [CatalogApp]
        do {
            fresh = try await services.installer.catalog()
        } catch {
            // The same note the first read shows; the list stays as it was.
            if runs == before { catalogNote = "Couldn't read Homebrew's app list, so installed apps aren't marked." }
            return
        }
        guard runs == before else { return }
        // What the last run installed may be gone again; the list knows. Set only when it changes: each set redraws
        // the page, and most visits change nothing.
        let kept = status.filter { $0.value != .done }
        if kept.count != status.count { status = kept }
        if !showProgress, !queue.isEmpty { queue = [] }
        if catalogNote != nil { catalogNote = nil }
        // Thousands of apps: the list is keyed and compared away from the main thread, and only a change is published.
        let old = catalog
        let (now, same) = await Background.run {
            let now = StoreShelving.byToken(fresh)
            return (now, now == old)
        }
        guard !same, runs == before, !installing else { return }
        catalog = now
        await rebuildAway()
        await index()
        results = find(search)
    }

    /// What the shelves are made from, as one value that can be read away from the main thread.
    private var shelving: StoreShelving {
        StoreShelving(collections: collections, sorting: sorting, catalog: catalog, ours: ours, names: names)
    }

    /// The shelves, now: for a change the person just made (an install that finished).
    private func rebuild() { publish(shelving.shelves()) }

    /// The shelves, built away from the main thread: Homebrew's whole list is sorted into categories. Each build takes
    /// a ticket first, so only the newest one started (or a later set published now) wins; an older one is dropped.
    private func rebuildAway() async {
        builds += 1
        let mine = builds, input = shelving
        let built = await Background.run { input.shelves() }
        guard builds == mine else { return }
        publish(built)
    }

    private func publish(_ built: (shelves: [Shelf], categories: [Shelf])) {
        builds += 1
        shelves = built.shelves
        paths = [:]
        categories = built.categories
        results = find(search)
    }

    private func row(_ token: String, featured: Bool = false) -> Row { shelving.row(token, featured: featured) }

    // MARK: Finding

    private func index() async {
        let input = shelving
        findable = await Background.run { input.findable() }
    }

    /// Homebrew's apps that match, ranked as Install's own search ranks them: the command bar's Install an App.
    func matches(_ text: String) -> [Row] { find(text) }

    private func find(_ text: String) -> [Row] {
        let input = shelving
        return StoreSearch.find(text, in: findable, most: Self.mostResults).map { input.row($0) }
    }

    func shelf(id: String) -> Shelf? { shelves.first { $0.id == id } }
    /// Homebrew's download counts are known, so a category's first apps are its most downloaded. Without them it is A to Z.
    var ranked: Bool { catalog.values.contains { $0.installs30d > 0 } }
    func category(id: String) -> Shelf? { categories.first { $0.id == id } }

    var picks: [Row] {
        var seen = Set<String>()
        return shelves.compactMap { $0.rows.first(where: \.featured) }.filter { seen.insert($0.token).inserted }
    }

    func about(_ token: String) -> About? {
        guard catalog[token] != nil || ours[token] != nil else { return nil }
        let row = row(token), known = catalog[token]
        let summary = known?.summary ?? ""
        // Only a web page: the list is text from the internet.
        let site = known.flatMap { URL(string: $0.homepage) }.flatMap { ["https", "http"].contains($0.scheme?.lowercased()) ? $0 : nil }
        return About(
            row: row, summary: summary.isEmpty || summary == row.why ? nil : summary,
            version: known?.version.map { $0.components(separatedBy: ",")[0] }.flatMap { $0 == "latest" ? nil : $0 },
            website: site, installs: known.map(\.installs30d).flatMap { $0 > 0 ? $0 : nil }, minimumMacOS: known?.minimumMacOS,
            category: (categoryOf[token] ?? categoryOf[Categories.base(token)]).flatMap(category),
            shelves: shelves.filter { $0.rows.contains { $0.token == token } }
        )
        .with(known?.facts, outside: known?.outsidePath != nil, chip: Self.chip)
    }

    /// The kind of Mac this is, asked of the hardware: an Intel build under Rosetta still runs on Apple silicon.
    nonisolated static let chip: CaskFacts.Chip = {
        var arm: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("hw.optional.arm64", &arm, &size, nil, 0) == 0 && arm == 1 ? .arm : .intel
    }()

    /// One paragraph of a cask's note after installing, as one plain sentence, for the notes that come up again and
    /// again. Nil when it says something else: the note is then shown as Homebrew wrote it too.
    nonisolated static func plain(caveats: String) -> String? {
        let c = caveats.lowercased()
        if c.contains("restart your terminal") || c.contains("open a new terminal") { return "Open a new Terminal window to use it." }
        if c.contains("log out and log back in") { return "Log out and back in after installing it." }
        if c.contains("must reboot") || c.contains("restart your computer") || c.contains("restart your mac") {
            return "Restart your Mac after installing it."
        }
        // Not the sentence on uninstalling it, which names the extension too.
        if (c.contains("kernel extension") || c.contains("system extension")) && !c.contains("uninstall") {
            return "Allow its system extension in System Settings when macOS asks."
        }
        return nil
    }

    /// "visual-studio-code" as "Visual Studio Code", for when Homebrew's own name is not at hand.
    nonisolated static func name(from token: String) -> String {
        token.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    nonisolated static func apps(_ n: Int) -> String { n == 1 ? "1 app" : "\(n) apps" }

    private var installedTokens: Set<String> { Set(catalog.values.filter(\.isHere).map(\.token)) }

    /// Ticked apps, each once: collection by collection as on screen, then those only search or a category has.
    var pickedTokens: [String] {
        var seen = Set<String>()
        let installed = installedTokens
        return (shelves.flatMap(\.rows).map(\.token) + ticked.sorted())
            .filter { ticked.contains($0) && !installed.contains($0) && !notForThisMac($0) && seen.insert($0).inserted }
    }

    func isTicked(_ row: Row) -> Bool { row.installed || ticked.contains(row.token) }

    func set(_ row: Row, ticked on: Bool) {
        guard !row.installed else { return }
        if on { ticked.insert(row.token) } else { ticked.remove(row.token) }
    }

    func pickedCount(in shelf: Shelf) -> Int { shelf.rows.filter { !$0.installed && ticked.contains($0.token) }.count }

    /// Back to one Get at a time. Nothing is installed.
    func stopPicking() {
        ticked = []
        selecting = false
    }

    // MARK: Words

    var installTitle: String {
        let n = pickedTokens.count
        return n == 0 ? "Install" : "Install \(Self.apps(n).capitalized)"
    }

    var canInstall: Bool { !pickedTokens.isEmpty && !installing && !isUpdating() && homebrewInstalled }

    var footerLine: String {
        if !homebrewInstalled {
            return homebrew.state == nil ? "Looking for Homebrew…" : "Install needs Homebrew first. Your selection is kept."
        }
        if isCleaning() { return BrewWork.waitLine(for: .cleanup) }
        if isUpdating() { return "Installs wait until the updates are done." }
        return catalogNote ?? "Installs one app at a time."
    }

    /// Under a Get button: only what an app that is not simply free will ask for.
    func priceNote(_ row: Row) -> String? {
        if !row.installed, notForThisMac(row.token) { return Self.notForThisMac }
        return [AppLabel.paid, .subscription, .freemium].map(\.words).contains(row.price) && !row.installed ? row.price : nil
    }

    var progressTitle: String {
        if installing { return "Installing" }
        let done = queue.filter { status[$0] == .done }.count
        let failed = queue.count - done
        return failed == 0 ? "Installed \(Self.apps(done))" : "Installed \(Self.apps(done)), \(failed) failed"
    }

    /// Our catalog's name first, so a name never changes while Homebrew's list loads.
    func name(_ token: String) -> String { StoreShelving.name(token, names: names, catalog: catalog) }

    func progressLine(_ token: String) -> String? {
        switch status[token] {
        case .installing: UpdatesModel.words(UpdatesModel.stage(lines[token] ?? []), progress[token])
        case .failed(let message): message ?? "Failed"
        default: nil
        }
    }

    /// Under the name: "Waiting" while queued, "Done" right after, else what the app is. While it
    /// installs, the ring on the row shows the download coming in: the line does not repeat it.
    func line(_ row: Row) -> String {
        switch status[row.token] {
        case .waiting: "Waiting"
        case .done: "Done"
        default: row.why
        }
    }

    /// The ring stops a download only: once Homebrew installs, it must finish.
    func canStop(_ token: String) -> Bool {
        isInstalling(token) && UpdatesModel.stage(lines[token] ?? []) == "Downloading"
    }

    func stopDownload(_ token: String) {
        guard canStop(token) else { return }
        stoppedOne = token
        batch?.cancel()
    }

    // MARK: Install

    func action(_ token: String) -> Action {
        if let path = catalog[token]?.outsidePath { return .open(path) }
        switch status[token] {
        case .waiting: return .waiting
        case .installing: return .installing
        case .done: break
        case .failed, nil:
            if catalog[token]?.installed != true {
                // The same app to macOS: opening it comes first, and getting this one too is the page's second choice.
                if let other = catalog[token]?.edition, other.sameApp { return .open(other.path) }
                return .get
            }
        }
        let path = paths[token] ?? appPath(token)
        paths[token] = .some(path)
        return path.map(Action.open) ?? .installed
    }

    /// Why the last Get of this app did not work. Gone with the next one.
    func problem(_ token: String) -> String? {
        if case .failed(let message) = status[token] { return message ?? "Could not install" }
        return nil
    }

    /// Another edition of this app on this Mac, while this one is not here or on its way.
    func edition(_ token: String) -> OtherEdition? {
        switch status[token] {
        case .failed, nil: catalog[token].flatMap { $0.isHere ? nil : $0.edition }
        default: nil
        }
    }

    /// The page's second choice beside Open: this edition as well. Nil when Get is the button, or its file would
    /// land on the one that is here.
    func getBeside(_ token: String) -> String? {
        guard let other = edition(token), other.sameApp, other.fitsBeside else { return nil }
        return "Get this version too"
    }

    func canGet(_ token: String) -> Bool {
        (action(token) == .get || getBeside(token) != nil) && !isUpdating() && homebrewInstalled && !notForThisMac(token)
    }

    static let notForThisMac = "Not for this Mac"

    /// Made for the other chip: Homebrew refuses it, and Rosetta does not help (cask/installer.rb, check_arch_requirements).
    func notForThisMac(_ token: String) -> Bool {
        guard let only = catalog[token]?.facts?.onlyOn else { return false }
        return only != Self.chip
    }

    func get(_ token: String) async {
        guard canGet(token) else { return }
        onInstall?()
        if installing {
            // An app that failed in this run is in the list already.
            if !queue.contains(token) { queue.append(token) }
            next.append(token)
            status[token] = .waiting
        } else {
            await run([token])
        }
    }

    func install() async {
        let tokens = pickedTokens
        guard !tokens.isEmpty, !installing, !isUpdating(), homebrewInstalled else { return }
        onInstall?()
        selecting = false
        showProgress = true
        await run(tokens)
    }

    private func run(_ tokens: [String]) async {
        runs += 1
        queue = tokens
        for t in tokens { status[t] = .waiting }
        installing = true
        defer { installing = false }
        var batch = tokens, ran = tokens
        while !batch.isEmpty {
            await runBatch(batch)
            batch = next
            ran += next
            next = []
        }
        // Every app this run finished, the one-app button and any queued while it ran included.
        let installed = Set(ran).filter { status[$0] == .done }.count
        if installed > 0 {
            services.sounds.play(.installed)
            services.analytics.track(.appsInstalled(count: installed))
        }
    }

    private func runBatch(_ tokens: [String]) async {
        // Events arrive off the main actor; the stream keeps their order.
        let (events, sink) = AsyncStream<InstallEvent>.makeStream()
        let installer = services.installer
        let run = Task.detached {
            defer { sink.finish() }
            try await installer.install(tokens) { sink.yield($0) }
        }
        batch = run
        defer { batch = nil }
        for await event in events { apply(event) }
        do {
            try await run.value
        } catch is CancellationError {
            // One download was stopped: it is as if never pressed, and the apps after it still get their turn.
            if let t = stoppedOne { status[t] = nil }
            next = tokens.filter { status[$0] == .waiting } + next
        } catch {
            for t in tokens where status[t] == .waiting || isInstalling(t) { status[t] = .failed(error.localizedDescription) }
        }
        if let t = stoppedOne, status[t] != .done { status[t] = nil }
        stoppedOne = nil
    }

    private func isInstalling(_ token: String) -> Bool {
        if case .installing = status[token] { return true }
        return false
    }

    private func apply(_ event: InstallEvent) {
        switch event {
        case .started(let t):
            status[t] = .installing(nil)
            lines[t] = []
            progress[t] = nil
        case .output(let t, let line):
            status[t] = .installing(line)
            lines[t, default: []].append(line)
        case .progress(let t, let fraction):
            progress[t] = fraction
        case .finished(let t, let ok, let message):
            progress[t] = nil
            status[t] = ok ? .done : .failed(message)
            if ok {
                catalog[t]?.installed = true
                ticked.remove(t)
                rebuild()
            }
        }
    }
}

extension AppLabel {
    var words: String {
        switch self {
        case .free: L10n.t("Free")
        case .openSource: L10n.t("Open source")
        case .paid: L10n.t("Paid")
        case .freemium: L10n.t("Free, paid extras")
        case .subscription: L10n.t("Subscription")
        }
    }
}

struct DemoInstaller: AppInstaller {
    var collections: Collections?
    var installed: Set<String> = ["firefox", "visual-studio-code", "raycast"]
    var fails = false
    var homebrewInstalled: Bool { true }

    func catalog() async throws -> [CatalogApp] {
        var seen = Set<String>()
        let known = (collections?.collections ?? []).flatMap(\.apps).filter { $0.kind == .cask && seen.insert($0.token).inserted }.map {
            CatalogApp(
                token: $0.token, name: $0.name ?? StoreModel.name(from: $0.token), summary: $0.why, homepage: "https://example.com",
                pricing: $0.label.pricing,
                installs30d: 24_000, installed: installed.contains($0.token), version: "1.8.10", minimumMacOS: "14")
        }
        // Apps no collection holds, as Homebrew's whole list has them, so search can find them.
        return known + [
            CatalogApp(
                token: "transmission", name: "Transmission", summary: "Light BitTorrent client", homepage: "", pricing: .openSource,
                installs30d: 0, installed: false),
            CatalogApp(
                token: "slack", name: "Slack", summary: "Team communication and collaboration software", homepage: "",
                pricing: .free, installs30d: 0, installed: false),
        ]
    }

    func groups() -> [AppGroup] { (try? GroupsFile.defaultURL().map(GroupsFile.load))??.appGroups ?? [] }

    func install(_ tokens: [String], events: @escaping @Sendable (InstallEvent) -> Void) async throws {
        for t in tokens {
            events(.started(token: t))
            events(.output(token: t, line: "==> Fetching downloads for: \(t)"))
            for step in stride(from: 0.2, through: 1, by: 0.2) { events(.progress(token: t, fraction: step)) }
            events(.output(token: t, line: "==> Installing Cask \(t) (pretend)"))
            events(.finished(token: t, ok: !fails, message: fails ? "The download did not finish. Try again." : nil))
        }
    }
}

extension StoreModel.About {
    /// The cask's facts as plain rows: only what is known, warnings only when true on this Mac.
    func with(_ facts: CaskFacts?, outside: Bool, chip: CaskFacts.Chip) -> Self {
        guard let facts else { return self }
        var about = self
        if !outside { about.updates = facts.updatesItself ? "Updates itself" : "LightMac keeps it up to date" }
        about.downloadsFrom = facts.downloadHost
        // Homebrew refuses a cask made for the other chip; Rosetta does not help (cask/installer.rb, check_arch_requirements).
        switch (chip, facts.onlyOn) {
        case (.arm, .intel): about.warnings.append("Only for Intel Macs: it can’t be installed on this Mac")
        case (.intel, .arm): about.warnings.append("Only for Macs with Apple silicon: it can’t be installed on this Mac")
        case (.arm, _) where facts.needsRosetta: about.warnings.append("Needs Rosetta")
        default: break
        }
        if let caveats = facts.caveats?.trimmingCharacters(in: .whitespacesAndNewlines), !caveats.isEmpty {
            // Each paragraph on its own: a plain sentence for each one we know, and Homebrew's words too unless every
            // paragraph was said plainly, so no instruction is lost.
            let paragraphs = caveats.components(separatedBy: "\n\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            let plain = paragraphs.map(StoreModel.plain(caveats:))
            var said: [String] = []
            for case let p? in plain where !said.contains(p) { said.append(p) }
            if !said.isEmpty { about.afterInstalling = said.joined(separator: " ") }
            if plain.contains(nil) { about.note = caveats }
        }
        about.puts = facts.installs
        return about
    }
}

/// The parts of `StoreModel` the shelves and the search are made from. A value, so the work on Homebrew's whole list
/// (thousands of apps) runs away from the main thread and only its result is published.
private struct StoreShelving: Sendable {
    var collections: Collections?
    var sorting: Categories?
    var catalog: [String: CatalogApp]
    var ours: [String: Collections.App]
    var names: [String: String]

    static func byToken(_ apps: [CatalogApp]) -> [String: CatalogApp] {
        Dictionary(apps.map { ($0.token, $0) }, uniquingKeysWith: { a, _ in a })
    }

    static func name(_ token: String, names: [String: String], catalog: [String: CatalogApp]) -> String {
        names[token] ?? catalog[token]?.name ?? StoreModel.name(from: token)
    }

    func shelves() -> (shelves: [StoreModel.Shelf], categories: [StoreModel.Shelf]) {
        var out: [StoreModel.Shelf] = []
        for c in collections?.collections ?? [] {
            // Only apps (casks) can be installed from here; command-line tools are left out.
            let rows = c.apps.filter { $0.kind == .cask }.map {
                row($0.token, why: $0.why, price: $0.label.words, featured: $0.token == c.featured)
            }
            if !rows.isEmpty { out.append(StoreModel.Shelf(id: c.id, title: c.title, audience: c.audience, rows: rows)) }
        }
        let categories: [StoreModel.Shelf] = (sorting?.categories ?? []).compactMap { category in
            let rows = category.all.filter { catalog[$0] != nil || ours[$0] != nil }
                .sorted { (installs($0), $1) > (installs($1), $0) }.map { row($0) }
            return rows.isEmpty ? nil : StoreModel.Shelf(id: category.id, title: category.title, audience: "", rows: rows)
        }
        return (out, categories)
    }

    /// What Install's search looks through, most installed first.
    func findable() -> [StoreSearch.Entry] {
        // Fonts are in Homebrew's list too. They are not apps.
        catalog.values.filter { !$0.token.hasPrefix("font-") }
            .sorted { ($0.installs30d, $1.token) > ($1.installs30d, $0.token) }
            .map { StoreSearch.Entry(token: $0.token, name: name($0.token), about: "\($0.summary) \(ours[$0.token]?.why ?? "")") }
    }

    func row(_ token: String, featured: Bool = false) -> StoreModel.Row {
        let mine = ours[token]
        return row(
            token, why: mine?.why ?? catalog[token]?.summary ?? "", price: mine?.label.words ?? catalog[token]?.pricing.title ?? "",
            featured: featured)
    }

    func row(_ token: String, why: String, price: String, featured: Bool) -> StoreModel.Row {
        StoreModel.Row(
            token: token, name: name(token), why: why, price: price,
            installed: catalog[token]?.isHere ?? false, path: catalog[token]?.outsidePath, featured: featured)
    }

    private func name(_ token: String) -> String { Self.name(token, names: names, catalog: catalog) }

    private func installs(_ token: String) -> Int { catalog[token]?.installs30d ?? 0 }
}
