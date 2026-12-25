import BrewKit
import Foundation
import Observation

enum FakeBrewTools {
    static let day: TimeInterval = 86400
    static func list(now: Date = Date()) -> [BrewTool] {
        func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * day) }
        return [
            BrewTool(
                name: "ffmpeg", desc: "Play, record, convert, and stream audio and video", version: "8.0.1", installedAt: ago(400),
                onRequest: true, outdated: true, dependencies: ["x264", "lame"], bytes: 58_000_000, lastRun: ago(230)),
            BrewTool(name: "x264", desc: "H.264/AVC encoder", version: "r3222", installedAt: ago(400), onRequest: false, bytes: 4_300_000),
            BrewTool(
                name: "lame", desc: "High quality MPEG Audio Layer III (MP3) encoder", version: "3.100", installedAt: ago(400),
                onRequest: false, dependencies: [], bytes: 2_100_000),
            BrewTool(
                name: "ripgrep", desc: "Search tool like grep and The Silver Searcher", version: "15.1.0", installedAt: ago(90),
                onRequest: true, bytes: 6_400_000, lastRun: ago(0.1)),
            BrewTool(
                name: "imagemagick", desc: "Tools and libraries to manipulate images in many formats", version: "7.1.2",
                installedAt: ago(200), onRequest: true, dependencies: ["lame"], bytes: 31_000_000, lastRun: ago(200)),
            BrewTool(
                name: "postgresql@16", desc: "Object-relational database system", version: "16.11", installedAt: ago(120),
                onRequest: true, hasService: true, bytes: 72_000_000, lastRun: ago(2)),
            BrewTool(
                name: "openssl@3", desc: "Cryptography and SSL/TLS Toolkit", version: "3.6.0", installedAt: ago(30), onRequest: true,
                bytes: 38_000_000),
        ]
    }

    static func control(_ tools: [BrewTool] = list()) -> HomebrewTools {
        HomebrewTools(brew: ScriptedToolsBrew(tools: tools), prefix: "/opt/homebrew") { t, _ in
            let original = tools.first { $0.name == t.name }
            return (original?.bytes, original?.lastRun)
        }
    }
}

/// Apps > Tools: the formulae the user asked Homebrew for, what each does, when it last ran and its size, with Remove
/// and Reinstall. `brew uninstall` deletes for good, so it is never part of Clean: one tool at a time, after a question
/// that names everything that goes. The Reinstall in its toast is the way back.
@MainActor @Observable
final class BrewToolsModel {
    struct Section: Identifiable {
        var id: String { title }
        var title: String
        var note: String?
        var tools: [BrewTool]
    }

    private(set) var listing: HomebrewTools.Listing?
    private(set) var loading = false
    /// The names being removed or reinstalled. Only one action at a time.
    private(set) var acting: [String] = []
    var working: Bool { !acting.isEmpty }
    var search = ""
    var failure: String?
    var question: ListedQuestion?
    var success: SuccessNotice?

    @ObservationIgnored var isBrewBusy: () -> Bool = { false }
    /// Whether this formula's service runs or is set to start at login. Nil: Homebrew's services could not be read.
    /// Asked for every formula with a service before it is removed: `brew uninstall` never stops one.
    @ObservationIgnored var serviceRuns: (String) async -> Bool? = { _ in false }
    @ObservationIgnored var now: () -> Date = { Date() }

    private let tools: HomebrewTools
    init(tools: HomebrewTools) { self.tools = tools }

    /// Homebrew is on this Mac: the tab shows (on a developer's Mac).
    var present: Bool { tools.brew != nil }

    @ObservationIgnored private var reading: Task<Void, Never>?

    /// Reads the list. A read already running is waited for, not started twice.
    func load() async {
        if let reading { return await reading.value }
        let task = Task {
            loading = true
            listing = await tools.list()
            loading = false
        }
        reading = task
        await task.value
        reading = nil
    }

    /// Reads again after a change, even while an older read runs.
    func reload() async {
        if let reading { await reading.value }
        await load()
    }

    var all: [BrewTool] {
        if case .loaded(let t)? = listing { return t }
        return []
    }

    var failureLine: String? {
        switch listing {
        case .failed(let why)?: why
        case .noHomebrew?: "Homebrew isn’t on this Mac."
        default: nil
        }
    }

    var asked: [BrewTool] { all.filter(\.onRequest) }
    var parts: [BrewTool] { all.filter { !$0.onRequest } }

    static let staleDays: Double = 90

    /// Not run for three months, those with commands that never ran since installed included, oldest first; then the
    /// rest by name; then those with no command to run.
    var sections: [Section] {
        let found = asked.filter(matches)
        let cutoff = now().addingTimeInterval(-Self.staleDays * 86400)
        let stale = found.filter { ($0.lastRun.map { $0 < cutoff }) ?? false }.sorted {
            ($0.lastRun ?? .distantPast) < ($1.lastRun ?? .distantPast)
        }
        let staleNames = Set(stale.map(\.name))
        let used = found.filter { $0.lastRun != nil && !staleNames.contains($0.name) }.sorted(by: byName)
        let libs = found.filter { $0.lastRun == nil }.sorted(by: byName)
        return [
            Section(title: "Not used in 3 months", note: "None of their commands ran since then.", tools: stale),
            Section(title: "Used lately", tools: used),
            Section(
                title: "No command to run", note: "Libraries, shell plugins and the like. LightMac can’t tell when they’re used.",
                tools: libs),
        ].filter { !$0.tools.isEmpty }
    }

    private func byName(_ a: BrewTool, _ b: BrewTool) -> Bool { a.name.localizedStandardCompare(b.name) == .orderedAscending }

    private func matches(_ t: BrewTool) -> Bool {
        let q = search.trimmingCharacters(in: .whitespaces)
        return q.isEmpty || t.name.localizedCaseInsensitiveContains(q) || t.desc.localizedCaseInsensitiveContains(q)
    }

    var partsLine: String? {
        let n = parts.count
        guard n > 0, search.isEmpty else { return nil }
        return n == 1 ? "1 more came along as a part of these" : "\(n) more came along as parts of these"
    }

    var partsNames: String { parts.map(\.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending }.joined(separator: ", ") }

    var totalLine: String? {
        guard !asked.isEmpty else { return nil }
        let bytes = all.reduce(UInt64(0)) { $0 + ($1.bytes ?? 0) }
        return "\(asked.count) tools you installed · \(bytes.bytesText) with their parts"
    }

    // MARK: A row

    func usedBy(_ t: BrewTool) -> [String] { HomebrewTools.usedBy(t.name, in: all) }

    /// `offersUpdate`: the row has an Update button, which says by itself that there is one.
    func bits(_ t: BrewTool, offersUpdate: Bool = false) -> [LineBit] {
        var out: [LineBit] = []
        if !t.desc.isEmpty { out.append(LineBit(text: t.desc)) }
        if let run = runText(t) { out.append(LineBit(text: run)) }
        if t.retired == .disabled {
            out.append(LineBit(text: "No longer in Homebrew", tone: .accent))
        } else if t.retired == .deprecated {
            out.append(LineBit(text: "Homebrew is dropping it", tone: .accent))
        } else if t.outdated, !offersUpdate {
            out.append(LineBit(text: "Update available", tone: .accent))
        }
        return out
    }

    /// Empty when Homebrew's folder could not be measured: the row keeps its place in the column.
    func size(_ t: BrewTool) -> String { t.bytes.flatMap { $0 > 0 ? $0.bytesText : nil } ?? "" }

    func runText(_ t: BrewTool) -> String? {
        guard let last = t.lastRun else { return nil }
        // An update unpacks a fresh copy, so this is "since this version", never "ever".
        if t.neverRun, let at = t.installedAt { return "Not run since \(at.formatted(.dateTime.month(.abbreviated).day()))" }
        let days = Int(max(0, now().timeIntervalSince(last)) / 86400)
        switch days {
        case 0: return "Ran today"
        case 1: return "Ran yesterday"
        case ..<365: return "Ran \(days) days ago"
        default: return "Ran over a year ago"
        }
    }

    /// The hover text: the full version, when installed, what needs it.
    func help(_ t: BrewTool) -> String {
        var s = "\(t.name) \(t.version)"
        if let at = t.installedAt { s += ", installed \(at.formatted(date: .abbreviated, time: .omitted))" }
        let needers = usedBy(t)
        if !needers.isEmpty { s += ". Needed by \(needers.joined(separator: ", "))" }
        if t.lastRun != nil { s += ". “Ran” is when one of its commands was last opened." }
        return s
    }

    /// Why it can't be removed now, in one sentence. Nil: it can. Reads only the list on screen.
    func refusal(_ t: BrewTool) -> String? {
        if working { return "Wait until LightMac is done with \(acting.joined(separator: ", "))." }
        if isBrewBusy() { return "Wait until Homebrew finishes installing or updating." }
        return Self.refusal(t, in: all)
    }

    nonisolated static func refusal(_ t: BrewTool, in tools: [BrewTool]) -> String? {
        guard tools.contains(where: { $0.name == t.name }) else { return "\(t.name) is no longer installed." }
        let needers = HomebrewTools.usedBy(t.name, in: tools)
        if !needers.isEmpty {
            let one = needers.count == 1
            return "\(t.name) stays: \(list(needers)) \(one ? "needs" : "need") it. Remove \(one ? "that" : "those") first."
        }
        if t.pinned { return "\(t.name) is pinned in Homebrew, so it stays. To remove it, unpin it first (brew unpin \(t.name))." }
        return nil
    }

    nonisolated static func list(_ names: [String]) -> String {
        names.count <= 3
            ? ListFormatter.localizedString(byJoining: names) : "\(names.prefix(2).joined(separator: ", ")) and \(names.count - 2) more"
    }

    // MARK: Remove

    /// What goes with `t`: itself first, then the parts only it needs. Or why nothing may, in one sentence.
    private func plan(_ t: BrewTool, in list: [BrewTool]) async -> Result<[BrewTool], Refused> {
        if let why = Self.refusal(t, in: list) { return .failure(Refused(why)) }
        let byName = Dictionary(list.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        let going = [t] + HomebrewTools.freedWith(t.name, in: list).compactMap { byName[$0] }
        // `brew uninstall` deletes a formula whose service is loaded and leaves the service pointing at nothing.
        for g in going where g.hasService {
            switch await serviceRuns(g.short) {
            case nil: return .failure(Refused("Homebrew’s services could not be read, so \(t.name) stays for now."))
            case true?: return .failure(Refused("\(g.name) runs in the background. Stop it in Startup > Homebrew services first."))
            case false?: continue
            }
        }
        return .success(going)
    }

    struct Refused: Error { var why: String; init(_ why: String) { self.why = why } }

    /// How to get it back, said in the question: honest about the formulae that can't come back the same way.
    nonisolated static func wayBack(_ t: BrewTool) -> String? {
        if t.retired == .disabled { return "It can’t be installed again: Homebrew no longer offers it." }
        if t.name.contains("/") { return "Getting it back may ask you to trust its tap again." }
        return "Reinstall brings back its newest version."
    }

    /// Shows the question, or says why not. Removes nothing.
    func ask(_ t: BrewTool) async {
        if let why = refusal(t) {
            failure = why
            return
        }
        let going: [BrewTool]
        switch await plan(t, in: all) {
        case .failure(let r):
            failure = r.why
            return
        case .success(let g): going = g
        }
        let rows = going.enumerated().map { i, g in
            ListedQuestion.Row(
                path: g.name, note: i == 0 ? Self.versionsNote(g, g.desc) : "A part only \(t.name) needs",
                size: g.bytes.map(\.bytesText) ?? "", bytes: g.bytes ?? 0)
        }
        let total = rows.reduce(UInt64(0)) { $0 + $1.bytes }
        var message =
            "Homebrew deletes \(going.count == 1 ? "it" : "these") for good, about \(total.bytesText). Nothing else is removed."
        if let back = Self.wayBack(t) { message += " " + back }
        if going.contains(where: \.hasService) { message += " Its data and settings stay." }
        let names = going.map(\.name)
        question = ListedQuestion(title: "Remove \(t.name)?", message: message, rows: rows, button: "Remove") { [weak self] in
            Task { await self?.remove(names) }
        }
    }

    private static func versionsNote(_ t: BrewTool, _ desc: String) -> String {
        t.versions > 1 ? "\(desc.isEmpty ? "" : desc + ". ")All \(t.versions) installed versions" : desc
    }

    /// Runs `brew uninstall` on exactly the confirmed `names` (the asked one first), after reading the list again: if
    /// what would go is no longer exactly that, nothing runs. Then says what really went.
    func remove(_ names: [String]) async {
        guard let asked = names.first else { return }
        guard !working, !isBrewBusy() else {
            failure = "Homebrew is busy. Try again when it finishes."
            return
        }
        acting = names
        defer { acting = [] }
        await reload()
        let before = all
        guard let tool = before.first(where: { $0.name == asked }) else {
            failure = "\(asked) is no longer installed."
            return
        }
        switch await plan(tool, in: before) {
        case .failure(let r):
            failure = r.why
            return
        case .success(let going) where going.map(\.name) != names:
            failure = "What \(asked) would take with it changed since you were asked. Nothing was removed; look again."
            return
        case .success: break
        }
        let outcome = await tools.uninstall(names)
        await reload()
        let said: String? = if case .failed(let s) = outcome { s } else { nil }
        // Without a fresh list, what went is not known: never guessed from an empty one.
        guard case .loaded? = listing else {
            failure = "Homebrew’s list could not be read again to check what went." + (said.map { " Homebrew said:\n\($0)" } ?? "")
            return
        }
        let left = Set(all.map(\.name))
        let gone = names.filter { !left.contains($0) }
        let stayed = names.filter { left.contains($0) }
        let freed = before.filter { gone.contains($0.name) }.reduce(UInt64(0)) { $0 + ($1.bytes ?? 0) }
        if stayed.isEmpty {
            let more = gone.count - 1
            let what = more == 0 ? asked : "\(asked) and \(more) \(more == 1 ? "part" : "parts")"
            var undo: (@MainActor () -> Void)?
            if tool.retired != .disabled { undo = { [weak self] in Task { await self?.reinstall(asked) } } }
            success = SuccessNotice(text: "Removed \(what), \(freed.bytesText)", undo: undo)
        } else if gone.isEmpty {
            failure = "Nothing was removed." + (said.map { " Homebrew said:\n\($0)" } ?? "")
        } else {
            failure =
                "Removed \(Self.list(gone)). \(Self.list(stayed)) stayed." + (said.map { " Homebrew said:\n\($0)" } ?? "")
        }
    }

    /// `brew install --formula`: the newest version, with what it needs.
    func reinstall(_ name: String) async {
        guard !working, !isBrewBusy() else {
            failure = "Homebrew is busy. Try again when it finishes."
            return
        }
        acting = [name]
        let outcome = await tools.reinstall([name])
        acting = []
        await reload()
        switch outcome {
        case .done: success = SuccessNotice(text: "Reinstalled \(name)")
        case .failed(let said): failure = "\(name) could not be installed again. Homebrew said:\n\(said)"
        }
    }
}
