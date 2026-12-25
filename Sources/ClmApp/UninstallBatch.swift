import CleanKit
import Foundation
import Observation

/// Several apps removed with one press. Each ticked app has an `UninstallModel` of its own, so every app goes
/// through the same plan, the same refusals and the same all-or-nothing rule as when it is removed alone.
@MainActor @Observable
final class UninstallBatch {
    enum Sort: String, CaseIterable, Identifiable {
        case name, size, lastUsed, installed
        var id: Self { self }
        var title: String {
            switch self {
            case .name: "Name"
            case .size: "App Size"
            case .lastUsed: "Last Used"
            case .installed: "Installed"
            }
        }
    }

    typealias Use = AppLastUse.Use

    enum Show: String, CaseIterable, Identifiable {
        case all, unused
        var id: Self { self }
        var title: String {
            switch self {
            case .all: "All Apps"
            case .unused: "Not Used Lately"
            }
        }
    }

    private(set) var sessions: [InstalledApp.ID: UninstallModel] = [:]
    private(set) var ticked: Set<InstalledApp.ID> = []
    private(set) var expanded: InstalledApp.ID?
    private(set) var dates: [InstalledApp.ID: AppDates] = [:]
    /// Apps with a process running now, the app or one of its helpers. Read in the background; a lookup only here.
    private(set) var running: Set<InstalledApp.ID> = []
    /// False until the dates were read once: until then nothing can be called unused.
    private(set) var datesRead = false
    /// How long without opening counts as unused here: Settings' span, set by the app (`synchronizeUnusedApps`).
    var unusedAfter: UnusedAfter = .months3
    /// Show is the unused list, and the dates are not read yet: the list waits instead of claiming none.
    var waitsForDates: Bool { show == .unused && !datesRead }
    private(set) var working = false
    private(set) var justRemoved: [InstalledApp.ID] = []
    var sort = Sort.size
    var show = Show.all
    var search = ""

    /// Asks an open app to quit, as its own Quit does, and waits for it. Never forced.
    @ObservationIgnored var quit: @MainActor (InstalledApp) async -> Void = { await UninstallBatch.askToQuit($0) }

    private let services: Services
    private let removals: Removals
    init(services: Services, removals: Removals) {
        self.services = services
        self.removals = removals
    }

    func list(_ apps: [InstalledApp], now: Date = Date()) -> [InstalledApp] {
        var found = search.isEmpty ? apps : apps.filter { $0.name.localizedStandardContains(search) }
        if show == .unused {
            let cutoff = now.addingTimeInterval(-Double(unusedAfter.rawValue) * 86_400)
            found = found.filter { use($0).unused(added: dates[$0.id]?.added, before: cutoff) }
        }
        let byName = found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let old = Date.distantPast
        switch sort {
        case .name: return byName
        case .size: return byName.sorted { $0.bytes > $1.bytes }
        // Longest unused first is what someone looking for something to remove wants; never opened counts as longest,
        // the longest installed of those first. In use now comes last.
        case .lastUsed: return byName.sorted { Self.unusedLonger(use($0), dates[$0.id]?.added, than: use($1), dates[$1.id]?.added) }
        case .installed: return byName.sorted { (dates[$0.id]?.added ?? old) > (dates[$1.id]?.added ?? old) }
        }
    }

    func use(_ app: InstalledApp) -> Use { Use(running: running.contains(app.id), dates[app.id]) }

    nonisolated static func unusedLonger(_ a: Use, _ addedA: Date?, than b: Use, _ addedB: Date?) -> Bool {
        func key(_ use: Use, _ added: Date?) -> (Int, Date) {
            switch use {
            case .never: (0, added ?? .distantPast)
            case .on(let date, _): (1, date)
            case .now: (2, .distantFuture)
            }
        }
        let (x, y) = (key(a, addedA), key(b, addedB))
        return x.0 != y.0 ? x.0 < y.0 : x.1 < y.1
    }

    func readDates(_ apps: [InstalledApp]) async {
        guard let lastUse = services.system.lastUse else {
            datesRead = true
            return
        }
        let missing = apps.filter { dates[$0.id] == nil }
        // Running changes every time the page comes back, so it is read every time; the dates only once.
        let (read, open) = await Background.run(qos: .utility) { lastUse(missing, apps) }
        note(read, running: open)
    }

    func note(_ read: [InstalledApp.ID: AppDates], running open: Set<InstalledApp.ID>) {
        running = open
        dates.merge(read) { _, new in new }
        datesRead = true
    }

    // MARK: Ticking

    func isTicked(_ app: InstalledApp) -> Bool { ticked.contains(app.id) }

    func toggle(_ app: InstalledApp) {
        guard !working else { return }
        if ticked.contains(app.id) {
            ticked.remove(app.id)
        } else {
            ticked.insert(app.id)
            open(app)
        }
    }

    /// Plans what would go with this app, for its details popover. Ticks nothing, expands nothing.
    func prepare(_ app: InstalledApp) { open(app) }

    /// Shows what would go with this app. Opening ticks nothing.
    func expand(_ app: InstalledApp) {
        if expanded == app.id {
            expanded = nil
        } else {
            expanded = app.id
            open(app)
        }
    }

    /// From the menu bar's offer or Ask: this app open, and ticked only when the caller says so.
    func show(_ app: InstalledApp, tick: Bool) {
        // A Trash path can hold a different app than last time: start over.
        sessions[app.id] = nil
        expanded = app.id
        if tick { ticked.insert(app.id) }
        open(app)
    }

    func clear() { ticked = [] }

    /// Works out what goes with each of these apps and returns once it is known for all of them. Ticks nothing.
    func plan(_ apps: [InstalledApp]) async {
        let runs = apps.map { app in
            let session = sessions[app.id] ?? UninstallModel(services: services, removals: removals, only: app)
            sessions[app.id] = session
            return Task { session.plan == nil ? await session.planSelected() : await session.lookAgain() }
        }
        for run in runs { await run.value }
    }

    /// Ticks apps whose plan is known, or unticks them.
    func set(_ apps: [InstalledApp], ticked on: Bool) {
        guard !working else { return }
        for app in apps where sessions[app.id] != nil {
            if on { ticked.insert(app.id) } else { ticked.remove(app.id) }
        }
    }

    func ignoresChanged() { sessions.values.forEach { $0.ignoresChanged() } }

    private func open(_ app: InstalledApp) {
        if let known = sessions[app.id] {
            Task { await known.lookAgain() }
            return
        }
        let session = UninstallModel(services: services, removals: removals, only: app)
        sessions[app.id] = session
        Task { await session.planSelected() }
    }

    /// The user comes back, maybe from quitting an app that was refused for running.
    func becameActive() {
        guard !working else { return }
        for id in ticked.union(expanded.map { [$0] } ?? []) {
            if let session = sessions[id] { Task { await session.lookAgain() } }
        }
    }

    // MARK: Totals

    private var tickedSessions: [UninstallModel] { ticked.compactMap { sessions[$0] } }
    var ready: Bool { !ticked.isEmpty && tickedSessions.count == ticked.count && tickedSessions.allSatisfy { $0.removal != nil } }
    var bytes: UInt64 { going.reduce(0) { $0 + $1.bytes } }
    /// Files the apps saved elsewhere go too, so the total is more than the sizes the rows show.
    var filesNote: String {
        guard going.contains(where: { !ticked.contains($0.path) }) else { return "" }
        return ticked.count == 1 ? " with its files" : " with their files"
    }
    /// Ticked apps the remover will not take. They are named, and the others still go.
    var refused: [Refusal] { tickedSessions.compactMap(\.appRefusal) }
    var canRemove: Bool {
        ready && !working && tickedSessions.contains { $0.appRefusal == nil && !($0.removal?.items.isEmpty ?? true) }
    }
    var heldBack: [(session: UninstallModel, leftover: Leftover)] {
        tickedSessions.filter(\.offers).flatMap { s in
            (s.plan?.leftovers ?? []).filter { !$0.preselected && $0.confidence != .possible && !s.ticked.contains($0.id) }
                .map { (s, $0) }
        }
    }

    /// Ticks held-back data the user said yes to: only what their list named, however it changed since.
    func tickHeldBack(_ named: Set<String>) {
        for (session, leftover) in heldBack where named.contains(leftover.path) { session.tickConfirmed(leftover) }
    }

    var going: [Item] {
        var seen: Set<String> = []
        return tickedSessions.filter { $0.appRefusal == nil }.flatMap { $0.removal?.items ?? [] }
            .filter { seen.insert($0.path).inserted }
            .sorted { ($0.name, $1.bytes) < ($1.name, $0.bytes) }
    }

    /// The ticked app each path in `going` goes with. What two apps share is listed with the first, by path.
    var goingWith: [String: InstalledApp.ID] {
        var out: [String: InstalledApp.ID] = [:]
        for id in ticked.sorted() {
            guard let session = sessions[id], session.appRefusal == nil else { continue }
            for item in session.removal?.items ?? [] where out[item.path] == nil { out[item.path] = id }
        }
        return out
    }

    // MARK: Removing

    /// One app after another, each with its own journal entry, so one can be put back without the others.
    /// `named` is what the question listed: an app ticked since, or one whose list grew since, stays.
    func remove(_ named: Set<String>) async { await remove(named, apps: ticked.sorted()) }

    /// One app from its own page, whether or not it is ticked: its button names it alone.
    func remove(_ id: InstalledApp.ID, named: Set<String>) async { await remove(named, apps: [id]) }

    private func remove(_ named: Set<String>, apps: [InstalledApp.ID]) async {
        guard !working else { return }
        working = true
        defer { working = false }
        // One sound for the whole remove, at the end: the sessions stay silent while the batch runs.
        for session in sessions.values { session.soundSuppressed = true }
        defer { for session in sessions.values { session.soundSuppressed = false } }
        justRemoved = []
        for id in apps {
            guard let session = sessions[id], session.appRefusal == nil else { continue }
            guard let going = session.removal?.items, going.allSatisfy({ named.contains($0.path) }) else {
                // Named by the question: the app, or for an app in the Trash already, one of its leftovers.
                let asked = named.contains(id) || !named.isDisjoint(with: (session.removal?.items ?? []).map(\.path))
                if asked { session.failure = "\(name(id)) stays: what goes with it changed. Look at the list and try again." }
                continue
            }
            await session.uninstall()
            if let record = session.removed[id], !record.moved.isEmpty, session.stranded[id] == nil { justRemoved.append(id) }
        }
        ticked.subtract(justRemoved)
        if let open = expanded, justRemoved.contains(open) { expanded = nil }
        if !justRemoved.isEmpty { services.sounds.play(.uninstalled) }
    }

    private func name(_ path: String) -> String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }

    /// The record of an app that is in the Trash now because of us. Nil again once it was put back.
    /// Whether the list still shows this app: not once it went to the Trash because of us, and is really gone
    /// from where it was. One that is still there despite the record stays listed as installed, which it is.
    /// Undo stays in the bottom bar and in History.
    func listed(_ app: InstalledApp) -> Bool { gone(app.id) == nil || FileManager.default.fileExists(atPath: app.path) }

    func gone(_ id: InstalledApp.ID) -> RemovalRecord? {
        guard let s = sessions[id], s.undone[id] == nil, s.stranded[id] == nil, let record = s.removed[id], !record.moved.isEmpty
        else { return nil }
        return record
    }

    func undo(_ id: InstalledApp.ID) async {
        guard let session = sessions[id] else { return }
        await session.undo(id)
        guard let back = session.undone[id] else { return }
        if !back.restored.isEmpty { services.sounds.play(.undone) }
        justRemoved.removeAll { $0 == id }
        // Back where it was: the next look plans it afresh. What could not go back stays listed.
        if back.failed.isEmpty { sessions[id] = nil }
    }

    /// Put back from another page: the next look plans it afresh.
    func forget(_ id: InstalledApp.ID) {
        guard !working else { return }
        sessions[id] = nil
        justRemoved.removeAll { $0 == id }
    }

    func barUndoes(_ id: InstalledApp.ID) -> Bool { ticked.isEmpty && justRemoved.contains(id) }

    func undoAll() async {
        guard !working else { return }
        working = true
        defer { working = false }
        for id in justRemoved { await undo(id) }
    }

    var removedBytes: UInt64 { justRemoved.reduce(0) { $0 + (sessions[$1]?.removed[$1]?.bytes ?? 0) } }
    /// The first failure, then every session's permissions note after it, by app name: one app's outcome
    /// must not hide another's. With no failure the notes stand alone.
    var failure: String? {
        get {
            let notes = sessions.values
                .compactMap { session -> (String, String)? in
                    guard let note = session.permissionNote else { return nil }
                    let name = session.plan?.app.name ?? session.apps.first?.name ?? ""
                    return (name, note)
                }
                .sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
                .map(\.1)
            let parts = [sessions.values.compactMap(\.failure).first].compactMap { $0 } + notes
            return parts.isEmpty ? nil : parts.joined(separator: " ")
        }
        set {
            if newValue == nil {
                sessions.values.forEach {
                    $0.failure = nil
                    $0.forgetPermissionNote()
                }
            }
        }
    }
}

extension AppLastUse.Use {
    var help: String {
        switch self {
        case .now: "Open now, or one of its helpers is running."
        case .on(_, .spotlight): "Last opened, as Spotlight recorded it."
        case .on(_, .ownFiles): "Last active: when it last saved its settings or data."
        case .on(_, .screenTime): "Last active, as Screen Time recorded it."
        case .never: "No record of it being opened."
        }
    }
}
