import CleanKit
import Foundation
import Observation

/// Analyze: one folder at a time, biggest first, as a map and a list. Looking changes nothing; the one action
/// moves a picked item to the Trash through the same remover, with the same refusals, as every other screen.
@MainActor @Observable
final class AnalyzeModel {
    /// Where the map is. Nil before the user presses Analyze: measuring reads the whole folder.
    private(set) var folder: String?
    private(set) var entries: [FolderEntry] = []
    /// Items found in the folder, measured or not.
    private(set) var found = 0
    private(set) var measuring = false
    private(set) var unreadable = false
    var question: ListedQuestion?
    private(set) var moved: RemovalRecord?
    /// The row under the pointer (list or map): the bottom bar's Move to Trash… acts on it. Cleared when the
    /// folder changes or the row itself moves.
    var selected: FolderEntry?
    private(set) var moving = false
    var failure: String?

    private let services: Services
    private let removals: Removals
    private var cache: [String: [FolderEntry]] = [:]
    private var run: Task<Void, Never>?
    /// This launch's scan, with the items too small to show. Without one nothing can be moved from here.
    @ObservationIgnored var lastScan: () -> Report? = { nil }
    /// Opens Uninstall on the app at this path, ticked and one press from removing it with what it left. False when
    /// Uninstall does not list that app. Set by the app; a picked app never goes to the Trash from here.
    @ObservationIgnored var openUninstall: (String) async -> Bool = { _ in false }

    /// Told after a move, and after Undo with the paths that are back: Biggest Files keeps its own list.
    @ObservationIgnored var onMove: (RemovalRecord) -> Void = { _ in }
    @ObservationIgnored var onPutBack: ([String]) -> Void = { _ in }
    /// Which of the page's two lists shows.
    var pill = FoldersPill.folders

    init(services: Services, removals: Removals) {
        self.services = services
        self.removals = removals
    }

    var bytes: UInt64 { entries.reduce(0) { $0 + $1.bytes } }

    var crumbs: [(name: String, path: String)] { folder.map(Self.crumbs) ?? [] }

    nonisolated static func crumbs(_ folder: String) -> [(name: String, path: String)] {
        var out = [(name: "Whole disk", path: "/")]
        if folder == "/" { return out }
        var at = ""
        var parts = folder.split(separator: "/").map(String.init)
        if folder == Paths.home || folder.hasPrefix(Paths.home + "/") {
            at = Paths.home
            out.append((name: (Paths.home as NSString).lastPathComponent, path: at))
            parts = folder.dropFirst(Paths.home.count).split(separator: "/").map(String.init)
        }
        for p in parts {
            at += "/" + p
            out.append((name: p, path: at))
        }
        return out
    }

    func start() async {
        pill = .folders
        await open(Paths.home)
    }

    func open(_ path: String) async {
        run?.cancel()
        folder = path
        selected = nil
        unreadable = false
        if let known = cache[path] {
            entries = known
            found = known.count
            measuring = false
            return
        }
        entries = []
        found = 0
        measuring = true
        let task = Task { await measure(path) }
        run = task
        await task.value
    }

    func refresh() async {
        guard let folder else { return }
        // What is inside changed, so what holds it did too.
        cache = cache.filter { !folder.hasPrefix($0.key) && !$0.key.hasPrefix(folder) }
        await open(folder)
    }

    private func measure(_ path: String) async {
        let (updates, sink) = AsyncStream<[FolderEntry]>.makeStream()
        let measureFolder = services.folderMap
        let work = Task.detached(priority: .userInitiated) {
            defer { sink.finish() }
            return await measureFolder(path) { sink.yield($0) }
        }
        var seen: [FolderEntry] = []
        var drawn = ContinuousClock.now - .seconds(1)
        await withTaskCancellationHandler {
            for await batch in updates {
                guard !Task.isCancelled else { break }
                seen += batch
                // A folder can hold thousands of items: sort and draw a few times a second, not once for each.
                guard ContinuousClock.now - drawn > .milliseconds(120) else { continue }
                drawn = .now
                found = seen.count
                entries = seen.sorted { $0.bytes > $1.bytes }
            }
        } onCancel: {
            work.cancel()
        }
        let ok = await work.value
        guard !Task.isCancelled, folder == path else { return }
        found = seen.count
        entries = seen.sorted { $0.bytes > $1.bytes }
        unreadable = !ok
        measuring = false
        if ok { cache[path] = entries }
    }

    /// One folder can be spelled in several ways, as the remover's own checks know.
    nonisolated private static func plain(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased() }

    /// What a scan knows about `path`, or about anything in or around it, that must keep it where it is. A picked
    /// item carries no tier of its own, so without this the remover could not tell real data from a cache.
    nonisolated static func refusal(_ path: String, _ report: Report?, now: Date = Date()) -> String? {
        guard let report else { return "click Scan on Clean first, so LightMac knows what is in use" }
        // After that long, what the scan called unused may be in use.
        guard Int64(now.timeIntervalSince1970) - report.scannedAt < Int64(ScanOptions().hotMinutes) * 60 else {
            return "the last scan is over an hour old. Click Scan on Clean again first"
        }
        let at = plain(path)
        let held = report.items.filter {
            guard $0.tier == .protected || $0.tier == .hot else { return false }
            let other = plain($0.path)
            return other == at || other.hasPrefix(at + "/") || at.hasPrefix(other + "/")
        }
        guard let first = held.first(where: { $0.tier == .protected }) ?? held.first else { return nil }
        let why = first.reasons.first ?? first.tier.meaning
        return plain(first.path) == at ? why : "\(first.name) (\(why))"
    }

    /// What the scan says needs the user's eye at `path`, in it, or around it. They must hear of it before it goes.
    func toReview(_ path: String) -> [Item] {
        let at = Self.plain(path)
        return (lastScan()?.items ?? []).filter {
            guard $0.tier == .review else { return false }
            let other = Self.plain($0.path)
            return other == at || other.hasPrefix(at + "/") || at.hasPrefix(other + "/")
        }
    }

    /// The ignore list covers a folder picked here too, and what the last scan found in it that an ignored rule covers.
    var checking: Bool { check != nil }
    private var check: Task<Void, Never>?

    private func ignored(_ path: String, _ list: IgnoreList) -> String? {
        let at = Self.plain(path)
        let inside = (lastScan()?.items ?? []).filter { Self.plain($0.path) == at || Self.plain($0.path).hasPrefix(at + "/") }
        if let why = list.refusal(path: path, reasons: inside.flatMap(\.reasons)) { return why }
        // The rule was ignored after that scan.
        return inside.first { list.rules.contains($0.rule) }.map {
            "holds \(Paths.tilde($0.path)), which a rule you chose to hide covers"
        }
    }

    /// Asks, or says at once why the item stays. What an ignored rule covers takes a look at the disk first; a click
    /// on another item meanwhile takes its place, and leaving the folder drops it.
    func ask(_ entry: FolderEntry) {
        check?.cancel()
        check = nil
        let list = services.ignore.list()
        guard !list.rules.isEmpty else { return ask(entry, list) }
        let services = services, from = folder
        check = Task {
            let now = await Background.run { services.resolved(list, at: [entry.path]) }
            guard !Task.isCancelled else { return }
            check = nil
            guard folder == from else { return }
            ask(entry, now)
        }
    }

    private func ask(_ entry: FolderEntry, _ list: IgnoreList) {
        if Self.isApp(entry.path) { return uninstall(entry) }
        if Self.isInsideGit(entry.path) {
            failure = "\(entry.name) stays: it is part of a Git repository, and removing it would break the repository."
            return
        }
        if let why = ignored(entry.path, list) {
            failure = "\(entry.name) stays: \(why)."
            return
        }
        let review = toReview(entry.path)
        let kept = "\(entry.bytes.bytesText) at \(Paths.tilde(entry.path)). Nothing is deleted, and Undo puts it back."
        question = ListedQuestion(
            title: "Move \(entry.name) to the Trash?",
            message: review.isEmpty
                ? kept
                : kept + (review.count == 1 ? " Look at this first: it goes too." : " Look at these \(review.count) first: they go too."),
            rows: review.map { .init(path: $0.path, note: $0.reasons.first?.sentence ?? "", size: $0.bytes.bytesText) },
            button: "Move to Trash"
        ) { Task { await self.trash(entry, warned: Set(review.map(\.path))) } }
    }

    /// An app bundle or anything in one. Apps go through Uninstall, which takes what they left behind too.
    nonisolated static func isApp(_ path: String) -> Bool {
        path.split(separator: "/").contains { $0.lowercased().hasSuffix(".app") }
    }

    /// Uninstall on that app, or why it stays here.
    private func uninstall(_ entry: FolderEntry) {
        let open = openUninstall
        Task {
            if await open(entry.path) { return }
            failure = L10n.t("%@ is an app. To remove it with what it left behind, use Uninstall in Apps.", entry.name)
        }
    }

    /// A `.git` folder or anything in one: a repository's history and objects, never a thing to clear by size.
    /// The project folder holding it may still go, whole.
    static func isInsideGit(_ path: String) -> Bool {
        path.split(separator: "/").contains(".git")
    }

    /// Moves one item after the user's yes, or says why it stays: first what the scan knows about it, then the
    /// remover's own checks. `warned` is what their question named; a newer scan that knows of more stops the move.
    func trash(_ entry: FolderEntry, warned: Set<String>) async {
        guard !moving else { return }
        if Self.isApp(entry.path) {
            failure = L10n.t("%@ is an app. To remove it with what it left behind, use Uninstall in Apps.", entry.name)
            return
        }
        if let new = toReview(entry.path).first(where: { !warned.contains($0.path) }) {
            failure = "\(entry.name) stays: it holds \(new.name), which you should look at first."
            return
        }
        let from = folder
        let report = lastScan()
        if let why = ignored(entry.path, services.ignore.list()) ?? Self.refusal(entry.path, report) {
            failure = "\(entry.name) stays: \(why)."
            return
        }
        moving = true
        defer { moving = false }
        let remover = services.remover, services = services
        // The scan's own item when it has one, so its tier goes through the remover's check too.
        let item =
            report?.items.first { $0.path == entry.path }
            ?? Item.handPicked(path: entry.path, bytes: entry.bytes, name: entry.name, reason: "picked in Analyze")
        do {
            let record: RemovalRecord = try await removals.exclusive(name: "analyze") {
                // The list once more, with what its rules cover on the disk now: no scan can tell that.
                let (going, kept) = await Background.run { services.ignored(at: [item.path]).allowed([item]) }
                guard !going.isEmpty else { return RemovalRecord(id: UUID().uuidString, date: Date(), moved: [], refused: kept) }
                let plan = await Background.run { remover.plan(going, maxTier: .idle, picked: [item.path]) }
                return try await remover.execute(plan)
            }
            if record.moved.isEmpty {
                failure = "\(entry.name) stays: \(record.refused.first?.reason ?? "it could not be moved")."
                return
            }
            moved = record
            onMove(record)
            if selected?.path == entry.path { selected = nil }
            cache = cache.filter { !entry.path.hasPrefix($0.key) && !$0.key.hasPrefix(entry.path) }
            // The user may have opened another folder meanwhile; that one has its own list.
            if let from, folder == from, !measuring {
                entries.removeAll { $0.path == entry.path }
                found = entries.count
                cache[from] = entries
            } else if folder == from {
                // Opened again while it moved: that reading may still list it.
                await refresh()
            }
        } catch {
            failure = error.localizedDescription
        }
    }

    func undo() async {
        guard let record = moved, !moving else { return }
        moving = true
        do {
            let result = try await removals.undo(record.id, with: services.remover, name: "analyze")
            onPutBack(result.restored)
            // What is still in the Trash can be tried again.
            if result.failed.isEmpty { moved = nil }
            if let stuck = result.failed.first {
                failure =
                    "\((stuck.path as NSString).lastPathComponent) could not go back: \(stuck.reason). Undo is still here to try again."
            }
        } catch {
            failure = error.localizedDescription
        }
        moving = false
        await refresh()
    }
}

enum Treemap {
    struct Tile: Equatable {
        var index: Int
        var rect: CGRect
    }

    /// `weights` must be sorted, largest first. Zero weights get no tile.
    static func tiles(_ weights: [Double], in rect: CGRect) -> [Tile] {
        let total = weights.reduce(0, +)
        guard total > 0, rect.width > 0, rect.height > 0 else { return [] }
        let scale = rect.width * rect.height / total
        var left = weights.enumerated().filter { $0.element > 0 }.map { (index: $0.offset, area: $0.element * scale) }[...]
        var free = rect
        var out: [Tile] = []
        while !left.isEmpty {
            let side = min(free.width, free.height)
            var row = [left.removeFirst()]
            while let next = left.first, worst(row.map(\.area) + [next.area], side) <= worst(row.map(\.area), side) {
                row.append(next)
                left.removeFirst()
            }
            let area = row.reduce(0) { $0 + $1.area }
            // The last row takes what is left, so rounding never leaves a sliver.
            let depth = left.isEmpty ? max(free.width, free.height) : area / side
            var at = 0.0
            for r in row {
                let length = side * r.area / area
                out.append(
                    Tile(
                        index: r.index,
                        rect: free.width >= free.height
                            ? CGRect(x: free.minX, y: free.minY + at, width: depth, height: length)
                            : CGRect(x: free.minX + at, y: free.minY, width: length, height: depth)))
                at += length
            }
            if free.width >= free.height {
                free = CGRect(x: free.minX + depth, y: free.minY, width: max(0, free.width - depth), height: free.height)
            } else {
                free = CGRect(x: free.minX, y: free.minY + depth, width: free.width, height: max(0, free.height - depth))
            }
            if free.width <= 0 || free.height <= 0 { break }
        }
        return out
    }

    private static func worst(_ row: [Double], _ side: Double) -> Double {
        let sum = row.reduce(0, +)
        guard sum > 0, side > 0, let big = row.max(), let small = row.min(), small > 0 else { return .infinity }
        return max(side * side * big / (sum * sum), sum * sum / (side * side * small))
    }

    static func shown(_ entries: [FolderEntry], limit: Int = 11) -> (tiles: [FolderEntry], rest: (count: Int, bytes: UInt64)?) {
        let total = entries.reduce(UInt64(0)) { $0 + $1.bytes }
        // Under 1.5% a tile is too small to read its name.
        let big = entries.prefix(limit).filter { $0.bytes > 0 && Double($0.bytes) >= Double(total) * 0.015 }
        let rest = entries.dropFirst(big.count)
        let bytes = rest.reduce(UInt64(0)) { $0 + $1.bytes }
        return (Array(big), bytes > 0 ? (rest.count, bytes) : nil)
    }
}
