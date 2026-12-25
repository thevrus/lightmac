import BrewKit
import CleanKit
import Foundation
import Uninstall

/// What can be typed in Ask with a slash. This one table feeds the list over the field, /help and the tests. A command
/// shows something, with the answer a plain question gets and no AI in it; it never moves, installs or updates.
struct AskCommand: Equatable {
    enum Kind: Equatable {
        case topic(AskTopic)
        case scan, projects, leftovers, updates, history, checkup
        case uninstall
        case help, clear
    }

    var kind: Kind
    var name: String
    var detail: String
    var also: [String]
    var status = AskStatus.scan
    /// Words after it narrow the answer. The others ignore them.
    var filters = false

    static let all = [
        AskCommand(kind: .topic(.clean), name: "clean", detail: "What is safe to take now", also: ["safe", "delete", "junk"]),
        AskCommand(kind: .scan, name: "scan", detail: "Scan again, then what is safe", also: ["rescan", "refresh"], status: "Scanning"),
        AskCommand(kind: .topic(.space), name: "space", detail: "Where the space went", also: ["disk", "storage", "big"]),
        AskCommand(
            kind: .topic(.review), name: "review", detail: "Big things that need your decision", also: ["decide", "decision"], filters: true
        ),
        AskCommand(
            kind: .projects, name: "projects", detail: "Project files that can be rebuilt", also: ["node_modules", "dependencies"],
            status: "Looking at your projects", filters: true),
        AskCommand(
            kind: .leftovers, name: "leftovers", detail: "What deleted apps left behind", also: ["orphans"],
            status: "Looking for files of deleted apps", filters: true),
        AskCommand(
            kind: .topic(.apps), name: "apps", detail: "The biggest apps, and ones you don't open", also: ["unused"],
            status: AskStatus.apps, filters: true),
        AskCommand(
            kind: .uninstall, name: "uninstall", detail: "Remove apps by name, with what they leave behind", also: ["remove"],
            status: AskStatus.apps, filters: true),
        AskCommand(
            kind: .updates, name: "updates", detail: "Apps with a newer version", also: ["upgrade", "outdated"],
            status: "Checking for newer versions", filters: true),
        AskCommand(
            kind: .topic(.startup), name: "startup", detail: "What starts with your Mac", also: ["login"],
            status: AskStatus.startup),
        AskCommand(
            kind: .topic(.health), name: "health", detail: "Battery, disk and memory", also: ["battery", "memory", "status"],
            status: AskStatus.health),
        AskCommand(
            kind: .history, name: "history", detail: "What was moved, and Undo", also: ["undo", "trash"],
            status: "Reading the history"),
        AskCommand(
            kind: .checkup, name: "checkup", detail: "A full checkup: the scan, Trash, startup and battery",
            also: ["full", "overall", "next"], status: AskStatus.checkup),
        AskCommand(kind: .clear, name: "clear", detail: "Start a new chat", also: ["new", "reset"]),
        AskCommand(kind: .help, name: "help", detail: "Every command", also: ["commands", "?"]),
    ]

    /// Without a scan it has nothing to say, or only half of it. `/scan` makes its own.
    var needsScan: Bool {
        switch kind {
        case .topic(let topic): topic.needsScan
        case .checkup: true
        case .scan, .projects, .leftovers, .updates, .history, .uninstall, .help, .clear: false
        }
    }

    var row: SlashCommand { SlashCommand(name: name, detail: detail) }

    static func matching(_ typed: String) -> [AskCommand] {
        guard let word = typedWord(typed), word == typed.dropFirst().lowercased() else { return [] }
        let named = all.filter { $0.name.hasPrefix(word) }
        return named + all.filter { c in !named.contains(c) && c.also.contains { $0.hasPrefix(word) } }
    }

    /// A command typed in full, and the words after it. Anything else after a slash is a question.
    static func parse(_ typed: String) -> (command: AskCommand, filter: String)? {
        guard let word = typedWord(typed), let command = all.first(where: { $0.name == word || $0.also.contains(word) }) else { return nil }
        let rest = typed.dropFirst(word.count + 1).trimmingCharacters(in: .whitespacesAndNewlines)
        return (command, command.filters ? rest : "")
    }

    private static func typedWord(_ typed: String) -> String? {
        guard typed.hasPrefix("/") else { return nil }
        return typed.dropFirst().prefix { !$0.isWhitespace }.lowercased()
    }

    static var help: AskAnswer {
        AskAnswer(
            text: all.map { "\($0.row.typed): \($0.detail)" }.joined(separator: "\n")
                + "\n\nAdd a name to narrow \(all.filter(\.filters).map(\.row.typed).joined(separator: ", ")): /apps xcode.",
            items: [], source: .rules)
    }
}

// MARK: - Answers the app's own lists give

extension AskAnswer {
    private static func said(_ text: String, _ next: AskNextStep?) -> AskAnswer {
        AskAnswer(text: text, items: [], source: .rules, next: next)
    }

    private static func list(_ rows: [String], of total: Int) -> String {
        "\n" + rows.joined(separator: "\n") + (total > rows.count ? "\nand \(total - rows.count) more" : "")
    }

    private static func none(_ filter: String) -> AskAnswer { said("Nothing there matches \u{201C}\(filter)\u{201D}.", nil) }

    static func projects(_ report: DependencyReport?, filter: String) -> AskAnswer {
        guard let report else { return said("I could not read your projects.", nil) }
        guard !report.projects.isEmpty else { return said("No unused project has files that can be rebuilt.", nil) }
        let found = report.projects.filter { filter.isEmpty || AskEngine.matches(filter, [$0.name, Paths.tilde($0.root)]) }
            .sorted { $0.sizeOnDisk > $1.sizeOnDisk }
        guard !found.isEmpty else { return none(filter) }
        let head =
            filter.isEmpty
            ? "\(count(found.count, "project")) not touched for \(report.unusedDays) days. Removing the dependencies of all of them frees \(report.freed.bytesText), and a reinstall brings them back."
            : "\(count(found.count, "project")) \(found.count == 1 ? "matches" : "match"):"
        let rows = found.prefix(6).map {
            "\($0.name): \($0.sizeOnDisk.bytesText) on disk, untouched for \($0.ageDays == 1 ? "1 day" : "\($0.ageDays) days")"
        }
        return said(head + "\n" + list(Array(rows), of: found.count), .projects)
    }

    static func leftovers(_ report: OrphanReport?, filter: String) -> AskAnswer {
        guard let report else { return said("I could not look for files of deleted apps.", nil) }
        let groups = report.groups.filter { !$0.items.isEmpty }
        guard !groups.isEmpty else {
            let unseen = report.notes.isEmpty ? "" : " Some folders could not be read."
            return said("No deleted app left anything behind that LightMac can find.\(unseen)", nil)
        }
        let found = groups.filter { filter.isEmpty || AskEngine.matches(filter, [$0.name, $0.identifier]) }.sorted { $0.bytes > $1.bytes }
        guard !found.isEmpty else { return none(filter) }
        let items = found.reduce(0) { $0 + $1.items.count }, bytes = found.reduce(UInt64(0)) { $0 + $1.bytes }
        let rows = found.prefix(6).map { "\($0.name): \(itemCount($0.items.count)), \($0.bytes.bytesText)" }
        return said(
            "\(itemCount(items)) of \(count(found.count, "app")) no longer on this Mac, \(bytes.bytesText) together.\n"
                + list(Array(rows), of: found.count), .leftovers)
    }

    /// `usable` is false without Homebrew: LightMac then has nothing to compare versions with.
    static func updates(_ report: AppUpdateReport?, usable: Bool, filter: String) -> AskAnswer {
        guard usable else { return said("LightMac compares versions through Homebrew, which is not set up on this Mac.", .updates) }
        guard let report else { return said("I could not check for newer versions just now.", .updates) }
        // "Up to date" is only for a check that saw everything.
        let unseen = report.unchecked.isEmpty && report.problems.isEmpty ? "" : " Some apps could not be checked."
        guard !report.updates.isEmpty else {
            return said(unseen.isEmpty ? "Every app is up to date." : "No newer version found." + unseen, .updates)
        }
        let found = report.updates.filter { filter.isEmpty || AskEngine.matches(filter, [$0.app, $0.token]) }
        guard !found.isEmpty else { return none(filter) }
        let rows = found.prefix(8).map { "\($0.app): \($0.installed) to \($0.available)" }
        return said(
            "\(count(found.count, "app")) \(found.count == 1 ? "has" : "have") a newer version.\(unseen)\n"
                + list(Array(rows), of: found.count),
            .updates)
    }

    static func history(_ records: [RemovalRecord]) -> AskAnswer {
        let moved = records.filter { !$0.moved.isEmpty }.sorted { $0.date > $1.date }
        guard !moved.isEmpty else { return said("LightMac has moved nothing yet.", .history) }
        let rows = moved.prefix(6).map {
            "\($0.date.formatted(date: .abbreviated, time: .shortened)): \($0.title), \($0.bytes.bytesText)\($0.undone ? ", put back" : "")"
        }
        return said("The latest first. Undo is in History.\n" + list(Array(rows), of: moved.count), .history)
    }

    private static func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }
}

// MARK: - Where the app reads them

extension AppModel {
    /// The first scan, for a question that needs one: the saved one if the app has not read it yet, or Clean's own, so
    /// Clean shows it too. Never a second one beside a scan that runs.
    func scanForAsk(_ step: @MainActor (AskModel.ScanStep) -> Bool) async -> String? {
        await clean.showPrevious()
        while clean.report == nil, clean.previous == nil {
            guard step(clean.isBusy ? .waiting : .scanning) else { return nil }
            if clean.isBusy {
                await clean.idle()
                continue
            }
            if let why = await scanOrWhyNot() { return why }
        }
        return nil
    }

    /// Clean's scan, for an answer. Back: why it could not run, taken off Clean, whose alert would say it again.
    private func scanOrWhyNot() async -> String? {
        await clean.scan()
        defer { clean.failure = nil }
        return clean.failure
    }

    /// The commands whose lists belong to other pages. Reading them fills those pages too, so nothing is read twice.
    func answer(_ command: AskCommand, filter: String) async -> AskAnswer? {
        switch command.kind {
        case .scan:
            guard !clean.isBusy, !ask.removal.isHeld else {
                return AskAnswer(text: "LightMac is busy. Try again when it is done.", items: [], source: .rules)
            }
            return await scanOrWhyNot().map { AskAnswer(text: $0, items: [], source: .rules) }
        case .projects:
            await read(isLoading: { self.deps.phase == .loading }, isLoaded: deps.phase == .loaded, load: deps.load, again: deps.refresh)
            return .projects(deps.report, filter: filter)
        case .leftovers:
            await read(
                isLoading: { self.orphans.phase == .loading }, isLoaded: orphans.phase == .loaded, load: orphans.load,
                again: orphans.refresh)
            return .leftovers(orphans.report, filter: filter)
        case .updates:
            await read(isLoading: { self.updates.checking }, isLoaded: false, load: updates.load, again: {})
            // The page checks once and then marks what it updated.
            var report = updates.report
            report?.updates.removeAll(where: updates.settled)
            return .updates(report, usable: homebrew.isUsable, filter: filter)
        case .history:
            await history.refresh()
            return .history(history.records)
        case .topic, .help, .clear, .checkup, .uninstall: return nil
        }
    }

    /// Reads a list, or reads it again when its page has it. A page that is reading now is waited for, not doubled.
    private func read(isLoading: () -> Bool, isLoaded: Bool, load: () async -> Void, again: () async -> Void) async {
        if isLoading() {
            while isLoading(), (try? await Task.sleep(for: .milliseconds(50))) != nil {}
        } else if isLoaded {
            await again()
        } else {
            await load()
        }
    }

    /// The page an answer points at. Opening it starts, ticks and moves nothing. The two tools are the
    /// exception the button names: the wipe blacks the screens, and keep-awake switches on (never off).
    func open(_ step: AskNextStep) {
        if step == .screenWipe { ScreenWipe.shared.start(); return }
        if step == .keepAwake {
            if !KeepAwake.shared.isOn { KeepAwake.shared.toggle() }
            return
        }
        if let place = step.destination {
            go(place.tab, route: place.route)
        } else {
            Modules.module(for: step)?.open(in: self)
        }
    }
}
