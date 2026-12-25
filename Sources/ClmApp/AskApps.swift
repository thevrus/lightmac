import BrewKit
import CleanKit
import Foundation
import Observation
import Uninstall

/// Uninstalling apps from Ask: "delete Slack and Zoom", "delete all apps for designers", "which apps do I barely use?".
/// Every answer has a list and an `UninstallBatch` of its own, so what was ticked or included for one answer never reaches
/// another, nor the Uninstall page. Only apps named for certain start ticked. Nothing moves before the yes in the question
/// that lists every path.
@MainActor @Observable
final class AskApps {
    @MainActor @Observable
    final class Listing: Identifiable {
        let id: Int
        let apps: [InstalledApp]
        let batch: UninstallBatch
        /// Several can be ticked at once: a list the person asked for, not names they typed.
        let offersAll: Bool
        /// The sheet may open by itself: a clear request with every name certain.
        let isClear: Bool
        /// The button was pressed and its question is not there yet.
        fileprivate(set) var asking = false
        /// Why a press led to no question.
        fileprivate(set) var note: String?
        /// Moved from this answer and not put back, in the order they went.
        fileprivate(set) var removed: [InstalledApp.ID] = []
        /// The Trash was emptied since: nothing to put back.
        fileprivate(set) var emptied: Set<InstalledApp.ID> = []

        init(id: Int, apps: [InstalledApp], batch: UninstallBatch, offersAll: Bool, isClear: Bool) {
            self.id = id
            self.apps = apps
            self.batch = batch
            self.offersAll = offersAll
            self.isClear = isClear
        }

        func isGone(_ app: InstalledApp) -> Bool { batch.gone(app.id) != nil }
        /// An app that stays whatever is done here (another account's, a hidden one) has no working tick.
        func canTick(_ app: InstalledApp) -> Bool {
            guard !isGone(app), !batch.working, !asking else { return false }
            // Found out after the tick: it can still be unticked.
            return batch.isTicked(app) || refusal(app) == nil
        }
        func refusal(_ app: InstalledApp) -> Refusal? { batch.refusal(app) }
        func canGo(_ app: InstalledApp) -> Bool { !isGone(app) && refusal(app) == nil }
        var tickable: [InstalledApp] { apps.filter(canTick) }
        var allTicked: Bool { !tickable.isEmpty && tickable.allSatisfy(batch.isTicked) }
        func tickAll() {
            let on = !allTicked
            for app in tickable where batch.isTicked(app) != on { batch.toggle(app) }
        }
        func toggle(_ app: InstalledApp) {
            guard canTick(app) else { return }
            note = nil
            batch.toggle(app)
        }
        var undoable: [InstalledApp.ID] { removed.filter { !emptied.contains($0) } }
        /// How many files go with an app, once that is known.
        func leftovers(_ app: InstalledApp) -> Int? {
            guard let items = batch.sessions[app.id]?.removal?.items, !items.isEmpty else { return nil }
            return items.filter { $0.path != app.path }.count
        }
        func bytes(_ app: InstalledApp) -> UInt64 {
            if let record = batch.gone(app.id) { return record.bytes }
            let planned = batch.sessions[app.id]?.willRemoveBytes ?? 0
            return planned > 0 ? planned : app.bytes
        }
        var movedBytes: UInt64 { removed.reduce(0) { $0 + (batch.gone($1)?.bytes ?? 0) } }
    }

    private(set) var listings: [Int: Listing] = [:]
    var question: ListedQuestion?

    /// The Uninstall page's model: its list of apps is read once for both.
    @ObservationIgnored var uninstall: UninstallModel
    /// The names of deleted apps whose files the Leftovers page found, when it was read.
    @ObservationIgnored var leftBehind: @MainActor () -> [String] = { [] }
    /// Ask's other question is open or at work.
    @ObservationIgnored var isBlocked: @MainActor () -> Bool = { false }
    /// Ask is the page on screen. A question never waits behind another page.
    @ObservationIgnored var isOnScreen: @MainActor () -> Bool = { true }
    private let services: Services
    private let removals: Removals
    private let own: String?
    /// Settings' "Apps count as unused after". Nil in tests: the 90 days the facts answers count by.
    private let settings: AppSettings?

    init(services: Services, removals: Removals, own: String? = Bundle.main.bundleIdentifier, settings: AppSettings? = nil) {
        self.services = services
        self.removals = removals
        self.own = own
        self.settings = settings
        uninstall = UninstallModel(services: services, removals: removals)
    }

    var isWorking: Bool { listings.values.contains { $0.batch.working } }
    /// The conversation has to stay while something from it is asked about or moved.
    var isHeld: Bool { question != nil || isWorking || listings.values.contains(where: \.asking) }

    var failure: String? {
        get { listings.keys.sorted().compactMap { listings[$0]?.batch.failure }.first }
        set { if newValue == nil { listings.values.forEach { $0.batch.failure = nil } } }
    }

    // MARK: Answering

    /// Whether these words may be about removing apps, so that the list of apps is worth reading.
    func mayAnswer(_ question: String) -> Bool {
        AppAsk.mayAsk(question)
    }

    /// The answer to a message about removing apps, with its list ready. Nil: it is about something else.
    func answer(_ question: String, names: Bool = false, turn: Int) async -> AskAnswer? {
        await uninstall.load()
        let apps = uninstall.apps
        let ask =
            names
            ? AppRemovalAsk.read(question, apps: apps, names: true, own: own).map(AppAsk.named)
            : AppAsk.read(question, apps: apps, own: own)
        switch ask {
        case nil: return nil
        case .named(let request): return await named(request, turn: turn, all: apps)
        case .list(.usage(let most, let least)): return await usage(most: most, least: least, turn: turn, all: apps)
        case .list(.kind(let kind)): return await kinds([kind], turn: turn, all: apps)
        case .list(.like(let app)):
            let sort = await sorter()
            let place = await Background.run { sort(app) }
            return await kinds(AppKind.all.filter { $0.holds(app, category: place.category, type: place.type) }, turn: turn, all: apps)
        case .list(.unknownKind): return await kinds([], turn: turn, all: apps)
        }
    }

    private func said(_ text: String, next: AskNextStep? = nil) -> AskAnswer {
        AskAnswer(text: text, items: [], source: .rules, next: next)
    }

    private func list(_ apps: [InstalledApp], turn: Int, offersAll: Bool, isClear: Bool = false) -> Listing {
        let listing = Listing(
            id: turn, apps: apps, batch: UninstallBatch(services: services, removals: removals), offersAll: offersAll, isClear: isClear)
        listings[turn] = listing
        return listing
    }

    private func named(_ request: AppRemovalAsk.Request, turn: Int, all: [InstalledApp]) async -> AskAnswer {
        var next: AskNextStep?
        let named = request.apps
        if !request.offered.isEmpty {
            let some = request.matches.contains { if case .several = $0 { true } else { false } }
            let listing = list(request.offered, turn: turn, offersAll: some, isClear: request.isClear)
            await listing.batch.readDates(all)
            await listing.batch.plan(named)
            if request.isAsked { listing.batch.set(named.filter { listing.canGo($0) && listing.canTick($0) }, ticked: true) }
        }
        var lines: [String] = []
        if !named.isEmpty {
            let who = named.map(\.name).formatted(.list(type: .and))
            let going = named.filter { listings[turn]?.canGo($0) == true }
            lines.append(
                going.isEmpty
                    ? "\(who) can\u{2019}t be uninstalled from here."
                    : "\(going.map(\.name).formatted(.list(type: .and))) can go, with \(going.count == 1 ? "its" : "their") leftovers."
                        + (request.isAsked ? "" : " Select what to uninstall."))
        }
        for match in request.matches {
            switch match {
            case .app: break
            case .several(let word, let apps):
                lines.append("\(L10n.apps(apps.count)) match \u{201C}\(word)\u{201D}. Select the ones to uninstall.")
            case .maybe(let word, let app): lines.append("No app here is called \u{201C}\(word)\u{201D}. Did you mean \(app.name)?")
            case .macOS(let name): lines.append("\(name) is part of macOS and can\u{2019}t be removed.")
            case .own(let name): lines.append("\(name) can\u{2019}t uninstall itself. Quit it and drag it to the Trash.")
            case .missing(let name):
                let left = leftBehind().first { $0.lowercased() == name }
                if left != nil { next = .leftovers }
                lines.append(
                    left.map { "\($0) is no longer on this Mac, but some of its files are." }
                        ?? "No app called \u{201C}\(name)\u{201D} is on this Mac.")
            }
        }
        return said(lines.joined(separator: "\n\n"), next: next)
    }

    private func kinds(_ kinds: [AppKind], turn: Int, all: [InstalledApp]) async -> AskAnswer {
        guard !kinds.isEmpty else {
            let known = AppKind.all.map(\.title).formatted(.list(type: .or))
            return said("I can\u{2019}t tell which apps those are.\n\nI can find \(known) apps, or you can type the names.")
        }
        let sort = await sorter(), own = own
        let found = await Background.run {
            all.filter { app in
                guard AppRemovalAsk.isRemovable(app, own: own) else { return false }
                let place = sort(app)
                return kinds.contains { $0.holds(app, category: place.category, type: place.type) }
            }
        }.sorted { $0.bytes > $1.bytes }
        let what = kinds.map(\.title).formatted(.list(type: .and))
        guard !found.isEmpty else { return said("No \(what) apps are on this Mac.") }
        await list(found, turn: turn, offersAll: true).batch.readDates(all)
        return said(
            "\(found.count) \(what) \(found.count == 1 ? "app is" : "apps are") on this Mac.\n\nSelect what you no longer need. Nothing is selected yet."
        )
    }

    /// How an app is placed among the kinds: Homebrew's sorted list by the name it goes under there, and what it says itself.
    private func sorter() async -> @Sendable (InstalledApp) -> (category: String?, type: String?) {
        let read = services.categories, type = services.system.appType
        let byToken = await Background.run { read()?.byToken ?? [:] }
        return { app in
            let slug = app.name.lowercased().replacingOccurrences(of: " ", with: "-")
            return (app.cask.flatMap { byToken[$0] ?? byToken[Categories.base($0)] } ?? byToken[slug], type(app))
        }
    }

    private func usage(most: Bool, least: Bool, turn: Int, all: [InstalledApp]) async -> AskAnswer? {
        // Without the dates' reader (an older caller) the question gets the live facts' answer.
        guard services.system.lastUse != nil else { return nil }
        let batch = UninstallBatch(services: services, removals: removals)
        await batch.readDates(all)
        let days = settings?.unusedAppsDays ?? FactsAnswerer.unusedDays
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
        func isOld(_ app: InstalledApp) -> Bool { if case .on(let date, _) = batch.use(app) { date < cutoff } else { false } }
        var blocks: [String] = []
        if most {
            let opened = services.system.timesOpened
            // Opened often once and not since is not used the most.
            let current = all.filter { !isOld($0) }
            let counts = await Background.run { current.compactMap { app in opened(app).map { (app, $0) } } }.filter { $0.1 > 0 }
                .sorted { ($0.1, $1.0.name) > ($1.1, $0.0.name) }.prefix(5)
            if let first = counts.first {
                let rows = counts.map { app, n in
                    AnswerText.bullet + "\(app.name): opened \(n.formatted()) \(n == 1 ? "time" : "times")"
                        + (Self.lastUsed(batch.use(app)).map { ", \($0)" } ?? "")
                }
                blocks += ["You open \(first.0.name) the most.", rows.joined(separator: "\n")]
            } else {
                blocks.append("macOS has no record of how often your apps were opened.")
            }
        }
        if least {
            let mine = all.filter { AppRemovalAsk.isRemovable($0, own: own) }
            let old = mine.compactMap { app -> (InstalledApp, Date)? in
                if case .on(let date, _) = batch.use(app), date < cutoff { (app, date) } else { nil }
            }.sorted { $0.1 < $1.1 }.map(\.0)
            let unknown = mine.filter { batch.use($0) == .never }.count
            if unknown == mine.count, !mine.isEmpty {
                blocks.append(
                    "macOS has no record of when your apps were last used, so I can\u{2019}t tell which ones you don\u{2019}t need.")
            } else {
                if old.isEmpty {
                    blocks.append("You used every app\(unknown > 0 ? " with a last-used date" : "") in the last \(days) days.")
                } else {
                    await list(old, turn: turn, offersAll: true).batch.readDates(all)
                    blocks += [
                        "You haven\u{2019}t used \(L10n.apps(old.count)) in over \(days) days.",
                        "The longest unused comes first. Select what can go. Nothing is selected yet.",
                    ]
                }
                if unknown > 0 {
                    blocks.append(
                        "\(L10n.apps(unknown)) \(unknown == 1 ? "has" : "have") no last-used date, so \(unknown == 1 ? "it is" : "they are") not counted."
                    )
                }
            }
        }
        return said(blocks.joined(separator: "\n\n"))
    }

    static func lastUsed(_ use: AppLastUse.Use) -> String? {
        switch use {
        case .now: "open now"
        case .on(let date, _): "last used \(date.formatted(.relative(presentation: .named)))"
        case .never: nil
        }
    }

    // MARK: The question

    /// A clear request goes straight to its question. Not while an app of it is open: typing never quits anything.
    func openIfClear(_ turn: Int) async {
        guard let listing = listings[turn], listing.isClear, question == nil, !listing.batch.quitFirst(listing.apps) else { return }
        await ask(listing, quits: false)
    }

    /// The button: quits what is open, the way the Uninstall page does, then asks.
    func press(_ listing: Listing) async { await ask(listing, quits: true) }

    private func ask(_ listing: Listing, quits: Bool) async {
        let batch = listing.batch
        guard !listing.asking, !batch.working, question == nil, !batch.ticked.isEmpty else { return }
        listing.asking = true
        listing.note = nil
        defer { listing.asking = false }
        // Pressed before the check is done: it finishes first.
        for _ in 0..<600 where !batch.ready { try? await Task.sleep(for: .milliseconds(50)) }
        if quits {
            await batch.readDates(uninstall.apps)
            await batch.quitTicked(listing.apps)
            await batch.readDates(uninstall.apps)
        }
        guard batch.ready, !batch.going.isEmpty else {
            listing.note = batch.stillOpen(listing.apps) ?? "Nothing can be moved right now."
            return
        }
        let asked = await batch.removeQuestion(listing.apps, model: uninstall) { [weak self] in
            listing.removed += batch.justRemoved
            Task { await self?.uninstall.reload() }
        }
        // Another question came up, or the person went to another page meanwhile: the button is still there.
        guard question == nil, !isBlocked(), isOnScreen() else { return }
        question = asked
    }

    func includeData(_ listing: Listing) {
        guard question == nil, !listing.batch.working, !listing.asking else { return }
        question = listing.batch.dataQuestion()
    }

    // MARK: After it

    func canUndo(_ listing: Listing) -> Bool {
        !listing.batch.working && !removals.emptying
            && listing.undoable.contains { id in listing.batch.gone(id).map(removals.mayUndo) ?? false }
    }

    /// Puts back what went from this answer, the last one first, and nothing from any other.
    func undo(_ listing: Listing) async {
        guard canUndo(listing) else { return }
        for id in listing.undoable.reversed() {
            guard let record = listing.batch.gone(id), removals.mayUndo(record) else { continue }
            await listing.batch.undo(id)
            if listing.batch.gone(id) == nil { listing.removed.removeAll { $0 == id } }
        }
        await uninstall.reload()
    }

    /// History can put an app back too, and the Trash can be emptied in Finder: the answers say what is true now.
    func refresh() async {
        let remover = services.remover, stillInTrash = services.stillInTrash
        for listing in listings.values where !listing.batch.working && !listing.removed.isEmpty {
            let records = listing.removed.compactMap { id in listing.batch.gone(id).map { (id, $0) } }
            let (undone, gone) = await Background.run {
                (Set(remover.history().filter(\.undone).map(\.id)), Set(records.filter { !stillInTrash($0.1) }.map(\.0)))
            }
            for (id, record) in records where undone.contains(record.id) {
                listing.batch.forget(id)
                listing.removed.removeAll { $0 == id }
            }
            listing.emptied = gone.intersection(listing.removed)
        }
    }

    func becameActive() { listings.values.forEach { $0.batch.becameActive() } }
    func ignoresChanged() { listings.values.forEach { $0.batch.ignoresChanged() } }
}
