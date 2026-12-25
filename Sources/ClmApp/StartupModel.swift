import CleanKit
import Foundation
import Observation

/// Apps > Startup: what starts by itself, one row per app in plain words, leftovers first.
/// Three things can be done here, all with words on a button:
/// - Open Login Items: System Settings, for any row.
/// - Stop Starting / Let It Start: `launchctl disable` / `enable` for the user's own agents in ~/Library/LaunchAgents.
///   No file moves, and no admin password is asked for.
/// - Move to Trash…: only a user agent whose app is gone, after a `ConfirmSheet`, through the remover's Trash and
///   journal, with Undo. Never ticked for the user and never part of Clean.
@MainActor @Observable
final class StartupModel {
    private(set) var report: StartupReport?
    private(set) var loading = false
    private(set) var acting: String?
    /// The last move to the Trash made here, until the list is read again.
    private(set) var removed: RemovalRecord?
    private(set) var undone: UndoResult?
    /// What went wrong or was refused, in one sentence.
    private(set) var message: String?

    var working: Bool { acting != nil }

    /// Opens a URL. The app passes NSWorkspace; tests record it.
    @ObservationIgnored var onOpen: @MainActor (URL) -> Void = { _ in }

    static let loginItemsURL = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!

    /// The hidden list as last read: a protected startup file is not offered for the Trash, and the removal
    /// below checks it again before moving anything.
    private(set) var hidden = IgnoreList()

    private let services: Services
    private let removals: Removals
    init(services: Services, removals: Removals) {
        self.services = services
        self.removals = removals
        hidden = services.ignore.list()
    }

    func load() async {
        guard !loading else { return }
        loading = true
        hidden = services.ignore.list()
        report = await services.startup()
        loading = false
    }

    /// The hidden list changed in Settings: a protected file stops being offered for the Trash.
    func refreshHidden() { hidden = services.ignore.list() }

    func reload() async {
        guard !working else { return }
        removed = nil
        undone = nil
        message = nil
        await load()
    }

    func openLoginItems() { onOpen(Self.loginItemsURL) }

    // MARK: The list

    var list: StartupList? { report.map(StartupList.init) }
    /// What the header's search field holds: rows whose name or app has it show, the rest wait.
    var search = ""

    var sections: [(section: StartupSection, rows: [StartupRow])] {
        let all = list?.sections ?? []
        let words = search.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return all }
        return all.compactMap { part in
            let rows = part.rows.filter {
                $0.name.localizedCaseInsensitiveContains(words) || ($0.app ?? "").localizedCaseInsensitiveContains(words)
            }
            return rows.isEmpty ? nil : (part.section, rows)
        }
    }

    /// The row on About this Mac: "Starts with your Mac: 5 apps", without a number until read.
    var linkTitle: String {
        guard let n = list?.rows.count else { return "Starts with your Mac" }
        return "Starts with your Mac: \(n == 1 ? "1 app" : "\(n) apps")"
    }

    let intro = StartupList.intro

    var hint: String {
        let rows = list?.rows ?? []
        if rows.contains(where: { action(for: $0) != .settings }) {
            return "Turn off the ones you don’t need. The rest change in System Settings."
        }
        return "To turn one off, open Login Items in System Settings."
    }

    var emptyLine: String? {
        guard let r = report, r.items.isEmpty else { return nil }
        return "Nothing outside Apple’s own starts by itself, as far as LightMac can read."
    }

    /// Quiet lines under the list: what was not read, said plainly.
    var footLines: [String] {
        guard let r = report else { return [] }
        var out: [String] = []
        if !r.notRead.isEmpty { out.append("Apps you set to open at login are listed in Login Items in System Settings.") }
        if !r.unreadable.isEmpty {
            out.append(r.unreadable.count == 1 ? "1 item could not be read." : "\(r.unreadable.count) items could not be read.")
        }
        return out
    }

    // MARK: What a row can do

    /// What the end of a row holds. Never a switch that cannot really be flipped.
    enum Action: Equatable {
        case toggle
        /// Move to Trash…: every item is the user's own agent of an app that is gone.
        case trash
        /// Change in Settings: system and admin items, and macOS's own list, which only System Settings changes.
        case settings
    }

    /// Items of the row this Mac's user may switch here: their own launch agents.
    func switchable(_ row: StartupRow) -> [StartupItem] { row.items.filter { canSwitch($0, in: report?.items ?? []) } }

    nonisolated static func canSwitch(_ item: StartupItem, with control: LaunchAgentSwitch, in all: [StartupItem]) -> Bool {
        control.refusal(item) == nil && !LaunchAgentSwitch.collides(item, in: all)
    }

    private func canSwitch(_ item: StartupItem, in all: [StartupItem]) -> Bool {
        Self.canSwitch(item, with: services.startupSwitch, in: all)
    }

    /// Items of the row that may go to the Trash: the user's own agents whose app is gone, each a plain file,
    /// and none of them protected.
    func trashable(_ row: StartupRow) -> [StartupItem] {
        switchable(row).filter { $0.leftover && services.startupSwitch.isPlainFile($0.record) && !hidden.hides(path: $0.record) }
    }

    /// A row acts only when every item in it can: a switch that leaves part of the app running would pretend.
    func action(for row: StartupRow) -> Action {
        if trashable(row).count == row.items.count { return .trash }
        if switchable(row).count == row.items.count { return .toggle }
        return .settings
    }

    func isOn(_ row: StartupRow) -> Bool { !row.isOff }

    func set(_ row: StartupRow, on: Bool) async { await flip(row, off: !on) }

    func settingsLine(_ row: StartupRow) -> String {
        switch action(for: row) {
        case .toggle: "Turning it off keeps it from starting until you turn it on again. No file is moved."
        case .trash: "Its app is no longer installed, so it has nothing left to start."
        case .settings: "Set up for every user or by macOS, so only System Settings can turn it off."
        }
    }

    // MARK: Stop Starting and Let It Start

    private func flip(_ row: StartupRow, off: Bool) async {
        guard !working else { return }
        let items = switchable(row).filter { $0.disabled != off }
        guard !items.isEmpty else { return }
        acting = row.id
        defer { acting = nil }
        message = nil
        let control = services.startupSwitch
        let outcomes = await Background.run { items.map { off ? control.stop($0) : control.allow($0) } }
        var changed: Set<String> = []
        for (item, outcome) in zip(items, outcomes) {
            switch outcome {
            case .done: changed.insert(item.id)
            case .partly(let why):
                changed.insert(item.id)
                message = why
            case .refused(let why), .failed(let why): message = why
            }
        }
        // launchd's own list now says so; the record on screen follows without reading every folder again.
        guard var r = report else { return }
        for i in r.items.indices where changed.contains(r.items[i].id) { r.items[i].disabled = off }
        report = r
    }

    // MARK: Move to Trash

    /// The question before a move: every file that would go, by name.
    func question(_ row: StartupRow) -> ListedQuestion? {
        let items = trashable(row)
        guard !items.isEmpty else { return nil }
        let rows = items.map { ListedQuestion.Row(path: $0.record, note: "Starts a program that is no longer on this Mac.") }
        return ListedQuestion(
            title: items.count == 1
                ? "Move \(row.name)'s startup file to the Trash?" : "Move \(row.name)'s \(items.count) startup files to the Trash?",
            message: "\(row.name) is no longer installed. Nothing is deleted: \(TrashWords.undoPromise("it"))",
            rows: rows, button: "Move to Trash"
        ) { [weak self] in
            Task { await self?.remove(Set(items.map(\.record))) }
        }
    }

    /// The answer to the question. Reads the list again behind the removal gate, and moves only what it named that is
    /// still the user's own agent of a gone app. Everything goes through the remover: the Trash and its journal.
    func remove(_ named: Set<String>) async {
        guard !working, !named.isEmpty else { return }
        acting = "remove"
        defer { acting = nil }
        message = nil
        let services = services
        let remover = services.uninstallRemover
        do {
            let record: RemovalRecord = try await removals.exclusive(name: "startup") {
                let fresh = await services.startup()
                // Protected means protected here too, whatever was offered before it was protected: read after the
                // look above. An unreadable hidden list stops everything: what it covers is unknown.
                let hiddenNow = services.ignore.list()
                if let why = hiddenNow.damagedRefusal {
                    return RemovalRecord(
                        id: UUID().uuidString, date: Date(), moved: [],
                        refused: named.sorted().map { Refusal(path: $0, reason: why) })
                }
                let control = services.startupSwitch
                var items: [Item] = [], gone: [Refusal] = []
                for path in named.sorted() {
                    if hiddenNow.hides(path: path) {
                        gone.append(Refusal(path: path, reason: Refusal.hidden))
                    } else if let item = fresh.items.first(where: { $0.record == path }), item.leftover,
                        Self.canSwitch(item, with: control, in: fresh.items), control.isPlainFile(path)
                    {
                        items.append(
                            Item.picked(path: path, bytes: Self.size(path), name: item.shownName, reason: "starts a program that is gone"))
                    } else {
                        gone.append(Refusal(path: path, reason: "no longer the startup file of an app that is gone"))
                    }
                }
                guard !items.isEmpty else { return RemovalRecord(id: UUID().uuidString, date: Date(), moved: [], refused: gone) }
                let picked = items
                let plan = await Background.run { remover.plan(leftovers: picked) }
                var record = try await remover.execute(plan)
                record.refused = gone + record.refused
                return record
            }
            removed = record
            undone = nil
            if var r = report {
                let moved = Set(record.moved.map(\.original))
                r.items.removeAll { moved.contains($0.record) }
                report = r
            }
        } catch {
            message = error.localizedDescription
        }
    }

    /// Puts back what this screen moved, through the remover like any other removal, then reads the list again.
    func undo() async {
        guard let record = removed, undone == nil, !working, !record.moved.isEmpty else { return }
        acting = "undo"
        let remover = services.uninstallRemover
        do {
            undone = try await removals.undo(record.id, with: remover, name: "startup")
        } catch {
            message = error.localizedDescription
        }
        acting = nil
        await load()
    }

    var resultLine: String? {
        guard let record = removed else { return nil }
        if let undone { return undone.failed.isEmpty ? "Put back where it was." : "Some files could not go back." }
        if record.moved.isEmpty {
            let why = record.refused.first?.reason ?? "the list changed since it was shown"
            return "Nothing was moved: \(why)."
        }
        return record.moved.count == 1
            ? "Moved to the Trash."
            : "\(record.moved.count) files moved to the Trash."
    }

    var canUndo: Bool { removed?.moved.isEmpty == false && undone == nil }

    nonisolated static func size(_ path: String) -> UInt64 {
        var st = stat()
        return lstat(path, &st) == 0 ? UInt64(max(st.st_size, 0)) : 0
    }
}

enum FakeStartup {
    static let home = "/h"

    static let report = StartupReport(
        items: [
            StartupItem(
                id: "/h/Library/LaunchAgents/com.oldvendor.helper.plist", label: "com.oldvendor.helper", name: "helper",
                owner: "Old App", record: "/h/Library/LaunchAgents/com.oldvendor.helper.plist", kind: .userAgent,
                program: "/Applications/Old App.app/Contents/MacOS/helper", runsAtLogin: true, programMissing: true, leftover: true),
            StartupItem(
                id: "/Library/LaunchDaemons/us.zoom.ZoomDaemon.plist", label: "us.zoom.ZoomDaemon", name: "ZoomDaemon", owner: "zoom.us",
                ownerApp: "/Applications/zoom.us.app", app: "/Applications/zoom.us.app", appName: "zoom.us",
                record: "/Library/LaunchDaemons/us.zoom.ZoomDaemon.plist", kind: .daemon,
                program: "/Applications/zoom.us.app/Contents/Library/LaunchServices/ZoomDaemon", runsAtLogin: true, restart: .always),
            StartupItem(
                id: "/h/Library/LaunchAgents/com.google.keystone.agent.plist", label: "com.google.keystone.agent",
                name: "GoogleSoftwareUpdateAgent", owner: "com.google", record: "/h/Library/LaunchAgents/com.google.keystone.agent.plist",
                kind: .userAgent, program: "/h/Library/Google/GoogleSoftwareUpdate/GoogleSoftwareUpdateAgent", trigger: .timer),
            StartupItem(
                id: "/h/Library/LaunchAgents/dev.kestrel.spec-queue.plist", label: "dev.kestrel.spec-queue", name: "spec-queue",
                owner: "dev.kestrel", record: "/h/Library/LaunchAgents/dev.kestrel.spec-queue.plist", kind: .userAgent,
                program: "/h/.kestrel/bin/spec-queue", runsAtLogin: true),
        ],
        unreadable: [],
        notRead: [
            "Login Items and background items macOS lists: macOS asks for an admin password to list them."
        ],
        protected: [
            "/Library/LaunchDaemons/com.jumpcloud.darwin-agent.plist", "/Library/LaunchAgents/com.jumpcloud.jcagent-tray.plist",
        ])

    static let launchctl = LaunchAgentSwitch(
        runner: CommandRunner { _, _ in CommandResult(status: 0, output: "") }, uid: 501, home: home, isPlainFile: { _ in true })
}
