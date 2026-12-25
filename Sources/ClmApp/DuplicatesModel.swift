import CleanKit
import Darwin
import Foundation
import Observation

/// Duplicate files: a list of its own, one click from Clean, never part of the one-click Clean. Before the first look it
/// says why it reads Downloads, Desktop and Documents (macOS asks too), once. One copy of each file always stays and is never offered: the finder picks it, and
/// the person may pick another (`keep(_:)`). Only a copy-suffix name in Downloads whose twin stays in Downloads starts
/// selected. What moves goes through the remover as a hand pick of tier `review`, after both files are read again at the press.
@MainActor @Observable
final class DuplicatesModel: UndoableRemoval {
    enum Phase: Equatable { case asking, idle, looking, loaded }

    private(set) var phase: Phase
    /// The last look, less what this page has moved to the Trash since.
    private(set) var report: DuplicateReport?
    /// The last look as it came. A move only takes files off it: comparing every file again for that would take minutes.
    private var looked: DuplicateReport?
    private var gone: Set<String> = []
    /// Which copy stays where the person picked another one: the finder's kept path to theirs. Empty until they do.
    private var chosen: [String: String] = [:]
    private(set) var ticked: Set<String> = []
    private(set) var working = false
    /// The last removal this page made, until the next one or until the user looks again.
    private(set) var removed: RemovalRecord?
    private(set) var undone: UndoResult?
    /// What Undo puts back: the last removal that moved something. A later one that moved nothing leaves it standing.
    private(set) var undoable: RemovalRecord?
    var failure: String?
    var proposing = false

    private let services: Services
    private let settings: AppSettings
    private let removals: Removals
    /// As the disk names it, like the paths the finder returns.
    private let home: String
    private var stopFlag = StopFlag()
    /// The look in progress, so Ask waits for it instead of starting a second one.
    private var looking: Task<Void, Never>?

    init(services: Services, removals: Removals, settings: AppSettings, home: String = Paths.home) {
        self.services = services
        self.settings = settings
        self.removals = removals
        self.home = Paths.real(home) ?? home
        phase = settings.duplicatesAsked ? .idle : .asking
    }

    // MARK: What the page shows

    /// A file is worth a row when its extra copies take at least this much together. Smaller ones are hidden and
    /// counted in one quiet line: a wall of 4 KB copies is noise, not a decision.
    static let worthFloor: UInt64 = 1_000_000

    /// The files worth a row: only these can be selected, reviewed or moved from this page.
    var groups: [DuplicateGroup] { (report?.groups ?? []).filter(isWorthARow) }

    /// Picking another copy to stay never takes the row away: its copies may differ a little in size on disk.
    private func isWorthARow(_ group: DuplicateGroup) -> Bool {
        if group.extra >= Self.worthFloor { return true }
        guard chosen.values.contains(group.keep) else { return false }
        let sizes = group.files.map(\.onDisk)
        return sizes.reduce(0, +) - (sizes.min() ?? 0) >= Self.worthFloor
    }

    var hiddenCount: Int { (report?.groups.count ?? 0) - groups.count }
    var hiddenLine: String? {
        hiddenCount == 0 ? nil : "\(hiddenCount == 1 ? "1 small duplicate" : "\(hiddenCount) small duplicates") hidden"
    }
    var folders: [String] { settings.duplicateFolders }
    let askTitle = "Look for duplicate files"
    let askText =
        "LightMac reads the files in Downloads, Desktop and Documents and compares them, to find the same file saved "
        + "twice. macOS will ask you to allow this."
    let emptyTitle = L10n.t("No duplicates worth removing")

    /// The extra copies of the files shown.
    var extra: UInt64 { groups.reduce(0) { $0 + $1.extra } }

    var entryLine: String {
        guard !groups.isEmpty else { return L10n.t("Duplicate files") }
        return L10n.t("Duplicate files: %@, %@", L10n.groups(groups.count), extra.bytesText)
    }

    /// The page's one line: how many files and how much the extra copies take.
    var headline: String {
        guard report != nil else { return "" }
        if groups.isEmpty { return emptyTitle }
        let n = groups.count
        return L10n.t("%@ saved more than once: %@ in extra copies.", L10n.files(n), extra.bytesText)
    }

    /// The headline's help: what stays, what starts selected, what was left out.
    var summary: String {
        L10n.t(
            "One copy of each file always stays. Selected at first: only numbered copies in Downloads, such as \u{201C}report 1.pdf\u{201D}."
        )
    }

    var leftOutLines: [String] {
        guard let report else { return [] }
        var out = report.leftOut.sorted { $0.key < $1.key }.map { L10n.t("Left out: %@.", "\(itemCount($0.value)) \($0.key)") }
        if report.unreadable > 0 { out.append(L10n.t("%@ could not be read.", itemCount(Int(report.unreadable)))) }
        if !report.shared.isEmpty {
            out.append(L10n.t("%@ share their space on disk (clones): removing one frees nothing.", itemCount(report.shared.count)))
        }
        if report.stopped { out.append(L10n.t("Stopped before the end: there may be more.")) }
        return out
    }

    // MARK: One row per file

    /// The row's name: the file's, or the folder it is in when the name means nothing to a person (a number or a hash).
    nonisolated static func title(_ group: DuplicateGroup) -> String {
        let name = (group.keep as NSString).lastPathComponent
        guard isMachineName(name) else { return name }
        let folder = ((group.keep as NSString).deletingLastPathComponent as NSString).lastPathComponent
        return folder.isEmpty ? name : folder
    }

    /// Fewer than three letters (0000000179191387451 6.msg), or a long run of hex (a UUID or a hash).
    nonisolated static func isMachineName(_ name: String) -> Bool {
        let stem = (name as NSString).deletingPathExtension
        if stem.filter(\.isLetter).count < 3 { return true }
        let hex = stem.filter { !$0.isWhitespace && $0 != "-" && $0 != "_" }
        return hex.count >= 16 && hex.allSatisfy(\.isHexDigit)
    }

    /// Under the name: how many copies and what the extra ones take.
    nonisolated static func detail(_ group: DuplicateGroup) -> String {
        String(localized: "\(group.files.count) identical copies \u{00B7} \(group.extra.bytesText) extra", bundle: L10n.bundle)
    }

    /// Said once per file, when copies sit where LightMac never moves anything: which folder, and that it is the user's.
    nonisolated static func leftToYou(_ group: DuplicateGroup) -> String? {
        guard let path = group.files.first(where: { $0.stays != nil })?.path else { return nil }
        let inside = path.hasPrefix(Paths.home + "/") ? String(path.dropFirst(Paths.home.count + 1)) : path
        let folder = inside.split(separator: "/").first.map(String.init) ?? "this folder"
        return "In \(folder): LightMac leaves these to you"
    }

    /// A copy's place, short: the home as ~, and the middle of a deep path as an ellipsis.
    nonisolated static func short(_ path: String) -> String {
        let parts = Paths.tilde(path).split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count > 4 else { return parts.joined(separator: "/") }
        return (parts.prefix(2) + ["\u{2026}"] + parts.suffix(2)).joined(separator: "/")
    }

    /// The copies of a file that may move: not the one that stays, nor any LightMac leaves to the user.
    nonisolated static func movable(_ group: DuplicateGroup) -> [DuplicateFile] { group.files.filter { !$0.keep && $0.stays == nil } }

    /// How many of a file's movable copies are selected.
    func tickedCount(_ group: DuplicateGroup) -> Int { Self.movable(group).filter { ticked.contains($0.path) }.count }

    /// The row's checkbox: every movable copy of the file, on or off together.
    func set(group: DuplicateGroup, ticked on: Bool) {
        for file in Self.movable(group) { set(file.path, ticked: on) }
    }

    private var offered: [DuplicateFile] { groups.flatMap(Self.movable) }
    var tickedBytes: UInt64 { offered.filter { ticked.contains($0.path) }.reduce(0) { $0 + $1.onDisk } }
    var totalLine: String { "\(copies(ticked.count)) \u{00B7} \(tickedBytes.bytesText)" }
    var buttonTitle: String { "Move to Trash\u{2026}" }
    var confirmTitle: String { "Move \(copies(ticked.count)) to the Trash?" }
    let confirmMessage =
        "One copy of each file stays where it is. Nothing is deleted, and \(TrashWords.undoPromise("every item"))"

    private func copies(_ n: Int) -> String { L10n.copies(n) }

    var questionRows: [(path: String, note: String, size: String)] {
        groups.flatMap { g in
            g.files.filter { ticked.contains($0.path) }.map {
                ($0.path, L10n.t("Identical to %@, which stays", Paths.tilde(g.keep)), $0.onDisk.bytesText)
            }
        }
    }

    // MARK: Which copy stays

    /// Under a copy's place: why it stays, or what the button does with it. Every copy has a line, so picking another
    /// one moves no row.
    func note(_ file: DuplicateFile, in group: DuplicateGroup) -> String {
        if file.keep { return L10n.t("Stays: %@", group.why) }
        if file.stays != nil { return L10n.t("LightMac leaves this one to you") }
        return ticked.contains(file.path) ? L10n.t("Goes to the Trash") : L10n.t("Not selected")
    }

    /// Whether picking matters: at least one copy sits where LightMac may move it.
    func canChoose(_ group: DuplicateGroup) -> Bool { group.files.contains { $0.stays == nil && leftAlone($0.path) == nil } }

    /// Why the remover would refuse a file at this place, from its own list, in the finder's words. The finder gives no
    /// reason for the copy it keeps, so that one needs it once another copy stays instead.
    private func leftAlone(_ path: String) -> String? {
        let path = Paths.fold(path)
        guard
            let folder = SafetyPage.neverHome.map(\.place).first(where: { Paths.isAtOrInside(path, Paths.fold(home + "/" + $0)) })
        else { return nil }
        return "LightMac never moves files out of \(folder). Show it in Finder to remove it yourself"
    }

    /// The person picks the copy that stays; the others become its extra copies. Any listed copy may stay, also one
    /// LightMac never moves. Exactly one stays: this only ever hands the place on. A file whose extra copies were all
    /// selected keeps them all selected, less any LightMac never moves; otherwise nothing new is selected.
    func keep(_ path: String) {
        guard phase == .loaded, !working,
            let before = groups.first(where: { $0.files.contains { $0.path == path } }), before.keep != path, canChoose(before),
            let first = looked?.groups.first(where: { $0.files.contains { $0.path == path } })
        else { return }
        let offered = Self.movable(before).map(\.path)
        let all = !offered.isEmpty && ticked.isSuperset(of: offered)
        let selected = ticked
        chosen[first.keep] = path == first.keep ? nil : path
        showWhatIsLeft()
        ticked.subtract(before.files.map(\.path))
        guard let after = groups.first(where: { $0.keep == path }) else { return }
        let mayGo = Set(Self.movable(after).map(\.path))
        ticked.formUnion(all ? mayGo : mayGo.intersection(selected))
    }

    /// The finder's group with the person's copy as the one that stays. Its files keep their order.
    private func withChoice(_ group: DuplicateGroup) -> DuplicateGroup {
        guard let path = chosen[group.keep], group.files.contains(where: { $0.path == path }) else { return group }
        var group = group
        for i in group.files.indices {
            if group.files[i].keep { group.files[i].stays = leftAlone(group.files[i].path) }
            group.files[i].keep = group.files[i].path == path
            if group.files[i].keep {
                group.files[i].ticked = false
                group.files[i].stays = nil
            }
        }
        group.keep = path
        group.why = L10n.t("you chose it")
        return group
    }

    // MARK: Looking

    /// The user read the reason and said go. Asked once for good.
    func agree() async {
        settings.duplicatesAsked = true
        phase = .idle
        await load()
    }

    func load() async {
        guard phase == .idle else { return }
        phase = .looking
        let task = Task { await look() }
        looking = task
        await task.value
        looking = nil
    }

    private func look() async {
        stopFlag = StopFlag()
        let added = settings.duplicateFolders, flag = stopFlag
        let next = await services.duplicates(added) { flag.stopped }
        looked = next
        gone = []
        chosen = [:]
        report = next
        // Only copies on rows start selected: a hidden small one is never moved unseen.
        let shown = Set(groups.flatMap(Self.movable).map(\.path))
        ticked = Set(next.ticked.map(\.path)).intersection(shown)
        phase = .loaded
    }

    private func showWhatIsLeft() {
        guard var left = looked else { return }
        left.groups = left.groups.compactMap { group in
            var group = withChoice(group)
            group.files.removeAll { gone.contains($0.path) }
            return group.files.contains { !$0.keep } ? group : nil
        }
        report = left
    }

    /// For Ask: the list, read now if it was not yet. Nil until the user agreed to the look on the page.
    func forAsk() async -> DuplicateReport? {
        if phase == .asking { return nil }
        if phase == .idle { await load() }
        if phase == .looking { await looking?.value }
        return report
    }

    func stop() { stopFlag.stop() }

    /// Looks again and forgets the last removal shown here (the journal and History keep it).
    func reload() async {
        guard phase == .loaded || phase == .idle, !working else { return }
        removed = nil
        undone = nil
        undoable = nil
        phase = .idle
        await load()
    }

    /// Why a folder cannot be added, or nil once it is added.
    func add(folder: String) -> String? {
        if let why = DuplicateFinder.refusal(folder: folder) { return why }
        guard let path = DuplicateFinder.resolved(folder: folder) else { return "it cannot be read" }
        // Kept as the disk names it, once, whatever spelling or link was picked.
        let known = settings.duplicateFolders.map { $0.precomposedStringWithCanonicalMapping.lowercased() }
        if !known.contains(path.precomposedStringWithCanonicalMapping.lowercased()) { settings.duplicateFolders.append(path) }
        return nil
    }

    func remove(folder: String) { settings.duplicateFolders.removeAll { $0 == folder } }

    // MARK: Ticking

    func set(_ path: String, ticked on: Bool) {
        guard !working, offered.contains(where: { $0.path == path }) else { return }
        if on { ticked.insert(path) } else { ticked.remove(path) }
    }

    /// Command A: every copy that may move, ticked.
    func tickAll() {
        guard !working else { return }
        ticked.formUnion(offered.map(\.path))
    }

    // MARK: Review one by one

    /// Every copy that may move, one card each: selected copies start as Trash, as they are selected on the page.
    var deckCards: [DeckCard] {
        groups.flatMap { group in
            Self.movable(group).map {
                DeckCard(
                    path: $0.path, name: ($0.path as NSString).lastPathComponent, bytes: $0.onDisk,
                    why: "Identical to \(Paths.tilde(group.keep)), which stays",
                    changed: $0.modified > 0 ? Date(timeIntervalSince1970: TimeInterval($0.modified)) : nil,
                    startsTrash: ticked.contains($0.path))
            }
        }
    }

    /// The deck's decisions become the page's selection: exactly the copies marked Trash. The page's own question
    /// and button move them. Returns the selection before, for `restore(selection:)` when the question is cancelled.
    @discardableResult func select(only trash: [String]) -> Set<String> {
        let before = ticked
        let marked = Set(trash)
        for file in offered { set(file.path, ticked: marked.contains(file.path)) }
        return before
    }

    /// Puts back the page's selection from before the deck: its question was cancelled.
    func restore(selection: Set<String>) {
        for file in offered { set(file.path, ticked: selection.contains(file.path)) }
    }

    // MARK: Moving

    /// What to hand the remover, and what stays before it is asked: a copy moves only when it is selected, named by the
    /// question, and both it and the copy that stays read the same now.
    nonisolated static func items(
        _ report: DuplicateReport, ticked: Set<String>, named: Set<String>, recheck: (DuplicateFile, String) -> String?
    ) -> (items: [Item], refused: [Refusal]) {
        var items: [Item] = []
        var refused: [Refusal] = []
        for group in report.groups {
            for file in group.files where named.contains(file.path) {
                if file.keep {
                    refused.append(Refusal(path: file.path, reason: "it is the copy that stays"))
                } else if let why = file.stays {
                    refused.append(Refusal(path: file.path, reason: why))
                } else if !ticked.contains(file.path) {
                    refused.append(Refusal(path: file.path, reason: "no longer selected"))
                } else if let why = recheck(file, group.keep) {
                    refused.append(Refusal(path: file.path, reason: why))
                } else {
                    var item = Item.picked(
                        path: file.path, bytes: file.onDisk, name: (file.path as NSString).lastPathComponent,
                        reason: "a duplicate of \(Paths.tilde(group.keep)), which stays")
                    // A change after this check is caught by the remover: it compares with this time.
                    item.measure.newest = file.modified
                    items.append(item)
                }
            }
        }
        let known = Set(report.groups.flatMap(\.files).map(\.path))
        for path in named.subtracting(known).sorted() { refused.append(Refusal(path: path, reason: "no longer listed")) }
        return (items, refused)
    }

    /// A file as the disk has it now, without reading its bytes: any write, swap or removal changes it.
    nonisolated static func stamp(_ path: String) -> [Int64]? {
        var st = stat()
        guard lstat(path, &st) == 0 else { return nil }
        return [
            Int64(st.st_dev), Int64(bitPattern: st.st_ino), Int64(st.st_size), Int64(st.st_mtimespec.tv_sec),
            Int64(st.st_mtimespec.tv_nsec), Int64(st.st_ctimespec.tv_sec), Int64(st.st_ctimespec.tv_nsec),
        ]
    }

    /// The plan less every copy whose kept file is not as it was when the two were compared. Comparing big files and
    /// planning take time; this is the last look before the move.
    nonisolated static func stillKept(_ plan: RemovalPlan, keeps: [String: String], stamps: [String: [Int64]?]) -> (
        plan: RemovalPlan, refused: [Refusal]
    ) {
        var plan = plan
        var refused: [Refusal] = []
        plan.items.removeAll { item in
            // Both looks have to find it: a kept file that was missing both times is not "unchanged".
            guard let keep = keeps[item.path], let then = stamps[keep] ?? nil, stamp(keep) == then else {
                refused.append(Refusal(path: item.path, reason: "the copy that stays is gone or changed, so this one stays too"))
                return true
            }
            return false
        }
        return (plan, refused)
    }

    /// The button, after the question. Rechecks, plans and moves as one step behind the gate. Everything goes to the Trash.
    func remove(_ named: Set<String>) async {
        guard let report, !working, !named.isEmpty else { return }
        working = true
        defer { working = false }
        let picked = ticked, remover = services.remover, services = services
        do {
            let record: RemovalRecord = try await removals.exclusive(name: "duplicates") {
                var keeps: [String: String] = [:]
                for group in report.groups { for file in group.files where named.contains(file.path) { keeps[file.path] = group.keep } }
                let keepOf = keeps
                // Taken before the bytes are read, so a change while they are read shows too.
                let (stamps, items, gone) = await Background.run {
                    let stamps = Dictionary(uniqueKeysWithValues: Set(keepOf.values).map { ($0, Self.stamp($0)) })
                    let (items, gone) = Self.items(report, ticked: picked, named: named, recheck: services.duplicateRecheck)
                    return (stamps, items, gone)
                }
                let (going, kept) = await Background.run { services.ignored(at: items.map(\.path)).allowed(items) }
                guard !going.isEmpty else { return RemovalRecord(id: UUID().uuidString, date: Date(), moved: [], refused: gone + kept) }
                let plan = await Background.run { remover.plan(going, maxTier: .idle, picked: Set(going.map(\.path))) }
                let (safe, late) = await Background.run { Self.stillKept(plan, keeps: keepOf, stamps: stamps) }
                if safe.items.isEmpty, !late.isEmpty {
                    return RemovalRecord(id: UUID().uuidString, date: Date(), moved: [], refused: gone + kept + late + safe.refused)
                }
                var record = try await remover.execute(safe)
                record.refused = gone + kept + late + record.refused
                return record
            }
            removed = record
            undone = nil
            if !record.moved.isEmpty { undoable = record }
            ticked = []
            gone.formUnion(record.moved.map(\.original))
            showWhatIsLeft()
        } catch {
            failure = error.localizedDescription
        }
    }

    func undo() async {
        guard let record = undoable, !working else { return }
        working = true
        defer { working = false }
        do {
            let back = try await removals.undo(record.id, with: services.remover, name: "duplicates")
            undone = back
            undoable = nil
            gone.subtract(back.restored)
            showWhatIsLeft()
        } catch {
            failure = error.localizedDescription
        }
    }
}

/// The demo's duplicates: made-up paths in the fake home. Nothing is read.
enum FakeDuplicates {
    static var report: DuplicateReport {
        let home = Paths.home
        let day: Int64 = 86400, now = Int64(Date().timeIntervalSince1970)
        func file(_ rel: String, _ bytes: UInt64, _ days: Int64, keep: Bool = false, ticked: Bool = false, stays: String? = nil)
            -> DuplicateFile
        {
            DuplicateFile(
                path: home + "/" + rel, bytes: bytes, onDisk: bytes, modified: now - days * day, keep: keep, ticked: ticked, stays: stays)
        }
        let docs = "LightMac never moves files out of Documents. Show it in Finder to remove it yourself"
        var r = DuplicateReport()
        r.roots = DuplicateFinder.standardFolders.map { home + "/" + $0 }
        r.groups = [
            DuplicateGroup(
                keep: home + "/Downloads/Xcode_26.xip", why: "its name has no copy number",
                files: [
                    file("Downloads/Xcode_26.xip", 3_100_000_000, 40, keep: true),
                    file("Downloads/Xcode_26 1.xip", 3_100_000_000, 12, ticked: true),
                ]),
            DuplicateGroup(
                keep: home + "/Documents/Tax return 2025.pdf", why: "it is the oldest copy",
                files: [
                    file("Documents/Tax return 2025.pdf", 2_400_000, 200, keep: true),
                    file("Downloads/Tax return 2025.pdf", 2_400_000, 30),
                    file("Documents/Taxes/Tax return 2025 copy.pdf", 2_400_000, 20, stays: docs),
                ]),
            DuplicateGroup(
                keep: home + "/Downloads/document.pdf", why: "its name has no copy number",
                files: [
                    file("Downloads/document.pdf", 860_000, 90, keep: true),
                    file("Downloads/document 1.pdf", 860_000, 60, ticked: true),
                    file("Downloads/document (2).pdf", 860_000, 5, ticked: true),
                ]),
        ]
        r.shared = [
            SharedCopies(
                paths: [home + "/Desktop/Holiday.mov", home + "/Downloads/Holiday.mov"],
                reason: "APFS clones: they share their space on disk. Removing one frees nothing.")
        ]
        r.leftOut = ["changed in the last hour": 2]
        return r
    }
}
