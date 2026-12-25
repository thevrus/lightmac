import CleanKit
import Foundation
import Observation

/// Optimize: one button runs the few maintenance tasks that are real and safe on current macOS, one after another,
/// and says how each went. What moves goes to the Trash through the remover, with Undo. Repairs that need the
/// password, slow the Mac down for a while or cannot be undone are under Fix a Problem, one click each, never in
/// the button. Tasks that do nothing on current macOS are left out, with the reason.
@MainActor @Observable
final class OptimizeModel {
    enum Phase: Equatable { case idle, running, done }

    /// The button's tasks, in the order they run. None needs a password; each is safe to run any day.
    enum Job: String, CaseIterable, Identifiable, Sendable {
        case savedStates, mailCopies, sharedLists, openWith
        var id: Self { self }
        var title: String {
            switch self {
            case .savedStates: L10n.t("Clear old saved window positions")
            case .mailCopies: L10n.t("Remove old Mail attachment copies")
            case .sharedLists: L10n.t("Repair the Finder sidebar and recent lists")
            case .openWith: L10n.t("Clean the Open With menu")
            }
        }
        /// What it does, before it runs.
        var what: String {
            switch self {
            case .savedStates:
                L10n.t("Windows that apps you have not opened in 30 days remember. Apple’s apps and open apps are left alone.")
            case .mailCopies: L10n.t("Copies Mail made when you opened an attachment, 30 days ago or more. The mail keeps the original.")
            case .sharedLists: L10n.t("Moves a sidebar or recent-items list that cannot be read. macOS makes a new one.")
            case .openWith: L10n.t("Removes apps that are in the Trash or gone from the Open With menu.")
            }
        }
    }

    enum State: Equatable { case waiting, working, done, skipped, failed }

    struct Step: Equatable {
        var state = State.waiting
        var line: String?
    }

    private(set) var phase = Phase.idle
    private(set) var steps: [Job: Step] = [:]
    /// What the run moved to the Trash, one removal per task that moved something.
    private(set) var records: [RemovalRecord] = []
    private(set) var undone: [UndoResult]?
    private(set) var undoing = false
    var failure: String?
    /// A pause before each task, for the demo's screenshot. Zero everywhere else.
    @ObservationIgnored var pace: Duration = .zero

    private let services: Services
    private let removals: Removals
    private var tool: Maintenance { services.maintenance }
    init(services: Services, removals: Removals) {
        self.services = services
        self.removals = removals
    }

    // MARK: The button

    var current: Job? { Job.allCases.first { steps[$0]?.state == .working } }

    /// While the run goes, the page shows only the run: Fix a Problem and the rest come back when it is done.
    var isRunning: Bool { phase == .running }

    /// The buddy's mood for the phase: working while it runs, pleased when done.
    var mascotMood: MascotMood {
        switch phase {
        case .idle: .idle
        case .running: .working
        case .done: .happy
        }
    }

    /// "Tidy the Open With menu · 3 / 4", the progress line under the headline.
    var progressLine: String {
        guard let current, let n = Job.allCases.firstIndex(of: current) else { return "" }
        return "\(current.title) · \(n + 1) / \(Job.allCases.count)"
    }

    var movedBytes: UInt64 { records.reduce(0) { $0 + $1.bytes } }
    var canUndo: Bool { records.contains { !$0.moved.isEmpty } && undone == nil }

    /// "3 tasks finished, 1.2 GB moved to the Trash."
    var resultLine: String {
        if let undone {
            let back = undone.reduce(0) { $0 + $1.restored.count }
            let failed = undone.reduce(0) { $0 + $1.failed.count }
            let put = L10n.t("Put back: %@.", itemCount(back))
            if failed == 0 && failure == nil { return put }
            return put + " "
                + (failed == 0
                    ? L10n.t("Some could not be put back; they are still in the Trash.")
                    : L10n.t("%@ could not be put back; they are still in the Trash.", itemCount(failed)))
        }
        let finished = steps.values.filter { $0.state == .done }.count
        let skipped = steps.values.filter { $0.state == .skipped }.count
        let failed = steps.values.filter { $0.state == .failed }.count
        var parts = [L10n.tasks(finished)]
        if skipped > 0 { parts.append(L10n.t("%lld skipped", skipped)) }
        if failed > 0 { parts.append(L10n.t("%lld did not work", failed)) }
        let moved = movedBytes > 0 || records.contains { !$0.moved.isEmpty }
        return parts.joined(separator: ", ")
            + (moved ? L10n.t(", %@ moved to the Trash.", movedBytes.bytesText) : L10n.t(". Nothing needed to move."))
    }

    func run() async {
        guard phase != .running, !undoing else { return }
        phase = .running
        records = []
        undone = nil
        failure = nil
        steps = Dictionary(uniqueKeysWithValues: Job.allCases.map { ($0, Step()) })
        // Held for the whole run: no other screen plans between a task's plan and its move.
        await removals.exclusive(name: "optimize") {
            for task in Job.allCases {
                steps[task] = Step(state: .working)
                if pace > .zero { try? await Task.sleep(for: pace) }
                steps[task] = await perform(task)
            }
        }
        phase = .done
    }

    private func perform(_ task: Job) async -> Step {
        switch task {
        case .savedStates:
            guard let found = await tool.savedStates(tool.running()) else { return Self.unreadable }
            return await move(found, name: L10n.t("Saved window state"), reason: L10n.t("saved windows of an app not opened in 30 days")) {
                L10n.t("%@ not opened in 30 days", L10n.apps($0))
            }
        case .mailCopies:
            // Read at the press: Mail may be opening one of these right now.
            if tool.running().contains(Maintenance.mail) {
                return Step(state: .skipped, line: L10n.t("Skipped: Mail is open. Quit Mail and run again."))
            }
            let container = services.diskAccess() == .granted
            guard let found = await tool.mailCopies(container) else { return Self.unreadable }
            var step = await move(
                found, name: L10n.t("Mail attachment copy"), reason: L10n.t("a copy Mail made of an attachment, 30 days old or more")
            ) {
                L10n.t("%@ from 30 days ago or more", L10n.copies($0))
            }
            if !container, step.state == .done {
                step.line = (step.line ?? "") + " " + L10n.t("Mail’s newer folder needs Full Disk Access, so it was not read.")
            }
            return step
        case .sharedLists:
            guard let found = await tool.brokenLists() else { return Self.unreadable }
            return await move(
                found, name: L10n.t("Finder list"), reason: L10n.t("a Finder sidebar or recent-items list that cannot be read")
            ) {
                L10n.t("%@ that could not be read", L10n.lists($0))
            }
        case .openWith:
            guard let stale = await tool.staleOpenWith() else {
                return Step(state: .failed, line: L10n.t("The Open With list could not be read."))
            }
            var dropped = 0
            for path in stale where await tool.unregister(path) { dropped += 1 }
            if stale.isEmpty { return Step(state: .done, line: L10n.t("Nothing to remove.")) }
            if dropped < stale.count { return Step(state: .failed, line: L10n.t("%lld of %lld removed.", dropped, stale.count)) }
            return Step(state: .done, line: L10n.t("%@ removed from the menu.", L10n.apps(dropped)))
        }
    }

    /// A folder was there and could not be read: nothing was judged, so nothing is "done".
    private static let unreadable = Step(state: .skipped, line: L10n.t("Skipped: its folder could not be read. It needs Full Disk Access."))

    /// Plans what a task found as hand picks and moves it to the Trash. The remover's guard decides; what it
    /// refuses stays. Runs inside the gate.
    private func move(
        _ found: [Maintenance.Found], name: String, reason: String, words: (Int) -> String
    ) async -> Step {
        guard !found.isEmpty else { return Step(state: .done, line: L10n.t("Nothing to remove.")) }
        let items = found.map { Item.picked(path: $0.path, bytes: $0.bytes, name: name, reason: reason) }
        let remover = services.remover
        let plan = await Background.run { remover.plan(items, maxTier: .idle, picked: Set(items.map(\.path))) }
        guard !plan.items.isEmpty else {
            return Step(state: .done, line: L10n.t("%@ found; each stays where it is.", itemCount(found.count)))
        }
        do {
            let record = try await remover.execute(plan)
            records.append(record)
            let stayed = record.refused.isEmpty ? "" : " " + L10n.t("%@ did not move.", itemCount(record.refused.count))
            return Step(state: .done, line: "\(words(record.moved.count)), \(record.bytes.bytesText).\(stayed)")
        } catch {
            return Step(state: .failed, line: error.localizedDescription)
        }
    }

    /// Puts back everything the run moved, through the remover's history like any other removal.
    func undo() async {
        guard canUndo, !undoing else { return }
        failure = nil
        undoing = true
        defer { undoing = false }
        var results: [UndoResult] = []
        for record in records where !record.moved.isEmpty {
            do {
                results.append(try await removals.undo(record.id, with: services.remover, name: "optimize"))
            } catch {
                failure = error.localizedDescription
            }
        }
        undone = results
    }

    // MARK: Fix a Problem

    enum FixState: Equatable { case running, done, cancelled, failed }

    /// Repairs for one symptom each, run only on a click. None is a speedup, and none is in the button.
    enum Fix: String, CaseIterable, Identifiable, Sendable {
        case dns, spotlight, dock, finder, previews
        var id: Self { self }
        var title: String {
            switch self {
            case .dns: L10n.t("Clear saved website addresses")
            case .spotlight: L10n.t("Rebuild the search index")
            case .dock: L10n.t("Restart the Dock")
            case .finder: L10n.t("Restart Finder")
            case .previews: L10n.t("Clear old file previews")
            }
        }
        var symptom: String {
            switch self {
            case .dns:
                L10n.t(
                    "A website will not load after a network change. This clears the saved addresses (the DNS cache). Asks for your password. Your VPN may reconnect."
                )
            case .spotlight:
                L10n.t(
                    "Search cannot find a file that is there. This rebuilds the index (Spotlight). Asks for your password. The Mac is slower for a few hours while it rebuilds."
                )
            case .dock: L10n.t("The Dock is stuck or shows a wrong icon, or the row of open windows is stuck.")
            case .finder: L10n.t("Finder windows freeze or do not show new files. Open windows come back.")
            case .previews: L10n.t("Files show a blank or old picture. Previews are drawn again when you look.")
            }
        }
        var button: String {
            switch self {
            case .dns: L10n.t("Clear")
            case .spotlight: L10n.t("Rebuild…")
            case .dock, .finder: L10n.t("Restart")
            case .previews: L10n.t("Clear")
            }
        }
        var doneLine: String {
            switch self {
            case .dns: L10n.t("Saved website addresses cleared")
            case .spotlight: L10n.t("Search index is rebuilding")
            case .dock: L10n.t("Dock restarted")
            case .finder: L10n.t("Finder restarted")
            case .previews: L10n.t("Previews cleared")
            }
        }
        /// The fixed command. The two that need the password ask through macOS, which never hands it to us.
        var command: [String] {
            switch self {
            case .dns: Maintenance.admin("/usr/bin/dscacheutil -flushcache; /usr/bin/killall -HUP mDNSResponder")
            case .spotlight: Maintenance.admin("/usr/bin/mdutil -E /")
            case .dock: ["/usr/bin/killall", "Dock"]
            case .finder: ["/usr/bin/killall", "Finder"]
            case .previews: ["/usr/bin/qlmanage", "-r", "cache"]
            }
        }
    }

    private(set) var fixes: [Fix: FixState] = [:]

    func run(_ fix: Fix) async {
        guard fixes[fix] != .running else { return }
        fixes[fix] = .running
        // Never while something moves to the Trash: Finder may be the one moving it.
        let outcome = await removals.exclusive { await tool.fix(fix) }
        fixes[fix] = FixState(outcome)
    }

    // MARK: .DS_Store on network disks

    /// Whether Finder is told not to write `.DS_Store` on network disks. Nil until read, or when unreadable.
    private(set) var networkStoresOff: Bool?
    private(set) var networkStoresFailed = false

    func readNetworkStores() async { networkStoresOff = await tool.networkStores() }

    /// The switch. macOS's default comes back when it is turned on again.
    func setNetworkStores(off: Bool) async {
        networkStoresFailed = !(await tool.setNetworkStores(off))
        networkStoresOff = await tool.networkStores()
    }

    // MARK: Touch ID for sudo

    /// Nil until read.
    private(set) var touchID: TouchIDSudo.State?
    private(set) var touchIDOutcome: Maintenance.Outcome?

    /// Once per screen: `setTouchID` reads it again after a change.
    func readTouchID() async {
        guard touchID == nil else { return }
        touchID = await tool.touchID()
    }

    /// Only from `off` to on and from `on` to off: a line another tool put in `/etc/pam.d/sudo` is never touched.
    private var touchIDBusy = false

    func setTouchID(on: Bool) async {
        guard !touchIDBusy, touchID == (on ? .off : .on) else { return }
        touchIDBusy = true
        defer { touchIDBusy = false }
        touchIDOutcome = await tool.setTouchID(on)
        touchID = await tool.touchID()
    }

    // MARK: Old local Time Machine backups

    /// Dates of local Time Machine snapshots older than a day, oldest first. Nil until read, or when unreadable.
    private(set) var snapshots: [String]?
    private(set) var snapshotsRead = false
    private(set) var deleting: [String: FixState] = [:]

    /// Time Machine backups that never finished. Shown only, never removed.
    private(set) var failedBackups: [FailedBackup] = []

    func readFailedBackups() async { failedBackups = await tool.failedBackups() }

    func readSnapshots() async {
        let now = tool.now()
        let dates = await tool.snapshots()
        snapshots = dates.map { Self.old($0, now: now) }
        snapshotsRead = true
    }

    /// Only Time Machine dates more than 24 hours old, read as local time and as UTC, since `tmutil` does not say
    /// which. The newest local backup always stays, however old.
    nonisolated static func old(_ dates: [String], now: Date) -> [String] {
        let known = dates.filter { Maintenance.latestReading($0) != nil }.sorted()
        return known.dropLast().filter { d in Maintenance.latestReading(d).map { now.timeIntervalSince($0) > 86_400 } ?? false }
    }

    /// Deletes one date's local snapshots, after the user's yes. Cannot be undone.
    func delete(snapshot date: String) async {
        guard snapshots?.contains(date) == true, deleting[date] != .running else { return }
        deleting[date] = .running
        let outcome = await tool.deleteSnapshot(date)
        deleting[date] = FixState(outcome)
        if outcome == .done { snapshots?.removeAll { $0 == date } }
    }

    /// "Backup from Dec 9, 2026 at 09:15".
    nonisolated static func snapshotTitle(_ date: String) -> String {
        guard let d = Maintenance.date(date) else { return date }
        return "Backup from " + d.formatted(date: .abbreviated, time: .shortened)
    }

    // MARK: Left out

    /// What other apps sell, and why it is not here.
    static let leftOut: [(task: String, why: String)] = [
        ("Free up RAM", "Your Mac already gives memory back. Forcing it only makes the next app slower to open."),
        ("Repair permissions", "macOS stopped repairing permissions in 2015. There is nothing left to fix."),
        ("Maintenance scripts", "This Mac no longer has those scripts. macOS does this itself."),
        ("Rebuild Launch Services", "The old rebuild was removed because it caused more problems than it fixed."),
        ("Check the startup disk", "That check does not apply to this Mac, and it can freeze it."),
        ("Free purgeable space", "That space is already available when an app needs it. Forcing it deletes local backups."),
        ("Flush the route and ARP cache", "This drops your current connections. It is not a speedup."),
        ("Vacuum Mail, Safari or Messages", "It rarely frees much, and doing it while the app is open can damage the database."),
        ("Clear quarantine history, notifications or usage data", "That deletes history. It does not make the Mac faster."),
        ("Quit a hung app from here", "Quitting an app that is stuck can lose unsaved work. That belongs on Activity."),
    ]
}

extension OptimizeModel.FixState {
    init(_ outcome: Maintenance.Outcome) {
        switch outcome {
        case .done: self = .done
        case .cancelled: self = .cancelled
        case .failed: self = .failed
        }
    }
}
