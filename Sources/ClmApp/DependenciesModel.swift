import CleanKit
import Foundation
import Observation

/// The Developer page: unused project dependencies (`node_modules`, `.venv`, `Pods`, `vendor`) and, in `builds`, build
/// folders. A group of its own with its own button, never part of the one-click Clean. Nothing is ticked for the user
/// and nothing moves without the press. What goes is decided by the remover (`Remover.plan`, picked items of tier
/// `review`), never by this list. What the page shows per project is in `DeveloperPage.swift`.
@MainActor @Observable
final class DependenciesModel: UndoableRemoval {
    enum Phase: Equatable { case idle, loading, loaded }

    /// Folders that are not offered, under one plain reason.
    struct LeftOut: Identifiable, Equatable {
        struct Folder: Identifiable, Equatable {
            var id: String { path }
            var path: String
            var reason: String
            /// Empty when it was not measured.
            var size = ""
        }
        var id: String { title }
        var title: String
        var folders: [Folder]
        var countTitle: String { folders.count == 1 ? "1 folder" : "\(folders.count) folders" }
    }

    private(set) var phase: Phase = .idle
    private(set) var report: DependencyReport?
    /// Project ids the user ticked. Empty after every load: nothing is ticked for them.
    private(set) var ticked: Set<String> = []
    private(set) var working = false
    /// The check at the press goes on, before the question.
    private(set) var asking = false
    var question: ListedQuestion?
    var opened: Set<String> = []
    /// What the project list is narrowed to, by a project's name or folder. The screen only; ticks stay.
    var search = ""
    /// The last removal this screen made, until the next one or until the user checks again.
    private(set) var removed: RemovalRecord?
    /// The projects something moved from, as they were at the press. The live read stops listing a folder once it is
    /// in the Trash, so the install commands come from here.
    private var projectsAtPress: [DependencyProject] = []
    /// The folders this page moved that did not come back: what "To get them back" is about.
    private var inTrash: Set<String> = []
    private(set) var undone: UndoResult?
    /// What Undo puts back: the last removal that moved something. A later one that moved nothing leaves it standing.
    private(set) var undoable: RemovalRecord?
    var failure: String?

    let builds: BuildFoldersModel
    /// The build folders this page moved, as they were: what brings each back, and whose size never was in Clean's number.
    private(set) var movedBuilds: [BuildFolder] = []

    private let services: Services
    private let removals: Removals
    init(services: Services, removals: Removals) {
        self.services = services
        self.removals = removals
        builds = BuildFoldersModel(control: services.buildFolders)
    }

    // MARK: What the screen shows

    var projects: [DependencyProject] { report?.projects ?? [] }

    /// The home folder as `~` anywhere in a command, not only at its start.
    nonisolated static func shown(_ command: String) -> String {
        command.replacingOccurrences(of: "cd \(Paths.home)/", with: "cd ~/")
    }

    /// The line on Clean that opens this screen. Nil until the report is read, or when nothing is offered.
    var entryLine: String? {
        guard let report, !report.projects.isEmpty else { return nil }
        if report.freed == 0 { return "Unused installed packages: little to gain, because their files are shared" }
        return "Unused installed packages: \(report.freed.bytesText) you can get back by reinstalling"
    }

    var allTicked: Bool { !projects.isEmpty && ticked.count == projects.count }

    /// What the ticked projects free. Exact only for the whole set, which was measured together; for a part of
    /// it, each project's own number added up (what they share with each other is not in it).
    var tickedBytes: UInt64 {
        guard let report else { return 0 }
        return allTicked ? report.freed : report.projects.filter { ticked.contains($0.id) }.reduce(0) { $0 + $1.freesAlone }
    }

    var selectedBytes: UInt64 { tickedBytes + builds.chosen.reduce(0) { $0 + $1.bytes } }
    var nothingSelected: Bool { ticked.isEmpty && builds.chosen.isEmpty }

    var totalLine: String {
        guard !nothingSelected else {
            guard builds.folders.isEmpty, let report, !report.projects.isEmpty else { return "Nothing is selected" }
            return "Nothing is selected. All of them together free \(report.freed.bytesText)."
        }
        // Packages share data between projects: only the whole set was measured together.
        let exact = ticked.isEmpty || allTicked
        return exact
            ? "Frees \(selectedBytes.bytesText) once the Trash is emptied"
            : "Frees about \(selectedBytes.bytesText) once the Trash is emptied"
    }

    var totalNote: String {
        nothingSelected || ticked.isEmpty || allTicked
            ? "" : "Each project is counted alone. Projects share package data, so the total can be less."
    }

    var confirmTitle: String {
        let folders = builds.chosen.count
        guard folders == 0 else {
            let n = folders + projects.filter { ticked.contains($0.id) }.reduce(0) { $0 + $1.folders.count }
            return "Move \(n == 1 ? "1 folder" : "\(n) folders") to the Trash?"
        }
        let n = ticked.count
        return "Move the dependencies of \(n == 1 ? "1 project" : "\(n) projects") to the Trash?"
    }

    var confirmMessage: String {
        let back =
            builds.chosen.isEmpty
            ? "Undo puts the folders back, and each project’s command installs them again."
            : "Undo puts the folders back, and the next build or install makes them again."
        let text =
            "Frees \(ticked.isEmpty || allTicked ? "" : "about ")\(selectedBytes.bytesText) once the Trash is emptied. Nothing is deleted: \(back)"
        // pnpm and Yarn 1: a file changed by hand before the last install could not be seen by the check.
        let unseen = projects.contains { ticked.contains($0.id) && !DependencyGroup.seesChangesBeforeTheLastInstall($0.manager) }
        return unseen ? text + " " + Self.handChangesNote : text
    }

    static let handChangesNote =
        "If you edited files inside these folders, those edits go to the Trash too. A reinstall won’t bring them back. "
        + "Undo and the Trash do, until the Trash is emptied."

    // MARK: Reading

    func load() async {
        guard phase == .idle else { return }
        phase = .loading
        let read = services.dependencies
        report = await read()
        ticked = []
        phase = .loaded
    }

    func refresh() async {
        guard !working else { return }
        await reread()
    }

    /// The read behind `refresh()`. `remove()` and `undo()` call it directly: they still hold `working`, which
    /// keeps every user-triggered call out until the new read is in.
    private func reread() async {
        guard phase == .loaded else { return }
        let read = services.dependencies
        report = await read()
        ticked = ticked.intersection(Set(projects.map(\.id)))
    }

    func open() async {
        async let packages: Void = load()
        if !builds.loaded { await builds.load() }
        await packages
        await builds.checkAll()
    }

    /// Looks again and forgets the last removal shown here (the journal and History keep it).
    func reload() async {
        guard phase != .loading, !working else { return }
        removed = nil
        projectsAtPress = []
        inTrash = []
        undone = nil
        undoable = nil
        phase = .idle
        async let folders: Void = builds.load()
        await load()
        await folders
        // Not awaited: the page is ready, and its rows say what is still being read.
        Task { await builds.checkAll() }
    }

    // MARK: Ticking. Only the user does it.

    func set(_ id: String, ticked on: Bool) {
        guard projects.contains(where: { $0.id == id }) else { return }
        if on { ticked.insert(id) } else { ticked.remove(id) }
    }

    func tickAll() {
        ticked = Set(projects.map(\.id))
        builds.tickAll()
    }

    /// The projects the search leaves on screen, by name or folder; all of them when it is empty.
    var shownProjects: [DeveloperProject] {
        guard let needle = Search.needle(search) else { return developerProjects }
        return developerProjects.filter { Search.hit(needle, $0.name, $0.root) }
    }

    /// Command A and Select All: everything with no search, only the projects on screen with one.
    func tickShown() {
        guard Search.needle(search) != nil else { return tickAll() }
        for project in shownProjects {
            for folder in project.folders where folder.choice == .pick { select(folder, true) }
        }
    }
    func untickAll() {
        ticked = []
        builds.untickAll()
    }

    // MARK: Removing

    /// The items to hand to the remover, and what is refused before it is asked. A ticked project moves only
    /// when a check made now still offers it, and only the folders in `named`: what the question listed. A folder
    /// the project gained since stays, and says so; a listed one that cannot go is skipped, never swapped.
    nonisolated static func items(
        shown: DependencyReport, fresh: DependencyReport, ticked: Set<String>, named: Set<String>, shareSpread: Bool = true
    ) -> (items: [Item], refused: [Refusal]) {
        let now = Dictionary(fresh.projects.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let whyNot = Dictionary(fresh.skipped.map { ($0.path, $0.reason) }, uniquingKeysWith: { a, _ in a })
        let still = Set(now.keys).intersection(ticked)
        let bytes = projectBytes(fresh, ticked: still, shareSpread: shareSpread)
        var items: [Item] = []
        var refused: [Refusal] = []
        for p in shown.projects where ticked.contains(p.id) {
            guard let current = now[p.id] else { continue }
            let going = p.folders.filter { named.contains($0) && current.folders.contains($0) }
            guard !going.isEmpty else { continue }
            let added = current.folders.filter { !named.contains($0) }
            refused += added.map { Refusal(path: $0, reason: "it was not in the list you said yes to") }
            // The engine measures a project, not each folder: its bytes are spread over all its folders.
            let each = (bytes[p.id] ?? 0) / UInt64(current.folders.count)
            let rest = added.isEmpty ? (bytes[p.id] ?? 0) - each * UInt64(going.count) : 0
            for (i, folder) in going.enumerated() {
                items.append(
                    Item.picked(
                        path: folder, bytes: each + (i == 0 ? rest : 0), name: p.name,
                        reason: "unused project dependencies; to get them back: \(current.restore)"))
            }
        }
        // Everything listed that does not go is named, with the reason.
        let moving = Set(items.map(\.path))
        let offered = Set(fresh.projects.flatMap(\.folders))
        for folder in named.subtracting(moving).sorted() {
            let gone = whyNot[folder] ?? "no longer offered: the project changed since it was listed"
            refused.append(Refusal(path: folder, reason: offered.contains(folder) ? "no longer selected" : gone))
        }
        return (items, refused)
    }

    /// What each selected project counts for in the journal. Alone, its own number. When every offered project
    /// goes, they also free what they share with each other: that part is spread by size, so the removal
    /// adds up to the number the report measured for the whole set.
    nonisolated static func projectBytes(
        _ report: DependencyReport, ticked: Set<String>, shareSpread: Bool = true
    ) -> [String: UInt64] {
        let chosen = report.projects.filter { ticked.contains($0.id) }
        var out = Dictionary(chosen.map { ($0.id, $0.freesAlone) }, uniquingKeysWith: { a, _ in a })
        let alone = chosen.reduce(0) { $0 + $1.freesAlone }
        guard shareSpread, chosen.count == report.projects.count, report.freed > alone, let first = chosen.first else { return out }
        let shared = report.freed - alone
        let size = chosen.reduce(0) { $0 + $1.sizeOnDisk }
        var left = shared
        for p in chosen where size > 0 {
            let part = min(left, UInt64(Double(shared) * Double(p.sizeOnDisk) / Double(size)))
            out[p.id, default: 0] += part
            left -= part
        }
        out[first.id, default: 0] += left
        return out
    }

    /// Stop under the page while the button looks again: a build folder not read to the end stays, "not checked to
    /// the end", and nothing unchecked moves.
    func stopChecking() { builds.stopChecking() }

    /// The button: looks again at everything selected, then asks about what can still go. What cannot is named with
    /// its reason, and is no longer selected.
    func ask() async {
        guard !working, !nothingSelected else { return }
        working = true
        asking = true
        defer {
            working = false
            asking = false
        }
        let packages = projects.filter { ticked.contains($0.id) }
        let folders = Set(builds.chosen.map(\.path))
        if !packages.isEmpty { await reread() }
        await builds.checkAgain(folders)
        let whyNot = Dictionary((report?.skipped ?? []).map { ($0.path, $0.reason) }, uniquingKeysWith: { a, _ in a })
        var stays = packages.filter { !ticked.contains($0.id) }.flatMap(\.folders).map {
            Refusal(path: $0, reason: whyNot[$0] ?? "the project changed since it was listed")
        }
        stays += folders.sorted().compactMap { p in builds.whyNot(p).map { Refusal(path: p, reason: $0) } }
        question = makeQuestion(stays: stays)
    }

    /// The button's yes. Checks the projects again, then plans and moves as one step behind the gate: the remover
    /// runs only its newest plan, so no other screen may plan in between. Everything goes to the Trash.
    /// `named` is what the question listed: nothing else moves, however the report changed while it was open.
    func remove(_ named: Set<String>) async {
        guard let shown = report, !working, !named.isEmpty else { return }
        working = true
        defer { working = false }
        let picked = ticked
        let pickedBuilds = Set(builds.chosen.map(\.path)).intersection(named)
        let remover = services.remover
        let read = services.dependencies
        var going: [BuildFolder] = []
        var done: RemovalRecord?
        do {
            let record: RemovalRecord = try await removals.exclusive(name: "deps") {
                let fresh = picked.isEmpty ? shown : await read()
                let packages = Self.items(shown: shown, fresh: fresh, ticked: picked, named: named.subtracting(pickedBuilds))
                // Last before the move: every build folder is judged and read in full once more. One that changed stays.
                await builds.checkAgain(pickedBuilds)
                going = builds.folders.filter { pickedBuilds.contains($0.path) && $0.state == .offered }
                let items = packages.items + going.map(\.item)
                let gone =
                    packages.refused + pickedBuilds.sorted().compactMap { p in builds.whyNot(p).map { Refusal(path: p, reason: $0) } }
                // Nothing left to move: nothing is planned, so no other screen's plan is replaced.
                guard !items.isEmpty else { return RemovalRecord(id: UUID().uuidString, date: Date(), moved: [], refused: gone) }
                // Tier `review`: only a hand pick moves these, never a plan made for Clean.
                var plan = await Background.run { remover.plan(items, maxTier: .idle, picked: Set(items.map(\.path))) }
                // What they share is freed only when all of them go. If any stays, each counts alone.
                let alone = Dictionary(
                    Self.items(shown: shown, fresh: fresh, ticked: picked, named: named, shareSpread: false).items.map {
                        ($0.path, $0.bytes)
                    },
                    uniquingKeysWith: { a, _ in a })
                func lowered(_ path: String, _ bytes: UInt64) -> UInt64 { min(bytes, alone[path] ?? bytes) }
                // A refusal known now, at the press: the remover writes its history from the items it is handed,
                // so they carry the lower number before the move. The paths stay as planned; only bytes change.
                if !gone.isEmpty || !plan.refused.isEmpty {
                    for i in plan.items.indices { plan.items[i].measure.bytes = lowered(plan.items[i].path, plan.items[i].bytes) }
                }
                var record = try await remover.execute(plan)
                record.refused = gone + record.refused
                // A refusal at the move itself comes too late for the history; the record shown here is still lowered.
                if !record.refused.isEmpty {
                    for i in record.moved.indices { record.moved[i].bytes = lowered(record.moved[i].original, record.moved[i].bytes) }
                }
                return record
            }
            done = record
            ticked = []
            let moved = Set(record.moved.map(\.original))
            inTrash.formUnion(moved)
            remember(shown.projects.filter { !moved.isDisjoint(with: $0.folders) })
            // Moved, made again and moved again: once in the list.
            movedBuilds.removeAll { moved.contains($0.path) }
            movedBuilds += going.filter { moved.contains($0.path) }
            builds.removed(moved)
            builds.untickAll()
        } catch {
            failure = error.localizedDescription
        }
        // The list is read before the result is told, so the toast's Undo never lands while this still works.
        await reread()
        guard let done else { return }
        removed = done
        undone = nil
        if !done.moved.isEmpty { undoable = done }
    }

    /// One entry per project, with every folder it had at any press.
    private func remember(_ projects: [DependencyProject]) {
        for p in projects {
            if let i = projectsAtPress.firstIndex(where: { $0.id == p.id }) {
                let known = projectsAtPress[i].folders
                projectsAtPress[i] = p
                projectsAtPress[i].folders = known + p.folders.filter { !known.contains($0) }
            } else {
                projectsAtPress.append(p)
            }
        }
    }

    /// Puts back what this screen moved, through the remover's history like any other removal.
    func undo() async {
        guard let record = undoable, !working else { return }
        working = true
        defer { working = false }
        var back: UndoResult?
        do {
            let result = try await removals.undo(record.id, with: services.remover, name: "deps")
            back = result
            forgetMoved(Set(result.restored))
        } catch {
            failure = error.localizedDescription
        }
        await reread()
        // What went back is a build folder again, and is read again before it is offered.
        await builds.load()
        // Not awaited, as after a refresh: its rows say what is still being read.
        Task { await builds.checkAll() }
        guard let back else { return }
        undone = back
        undoable = nil
    }

    /// What came back is not this page's move any more: a later Clean of the same path counts like any other.
    /// What could not go back stays, for what makes it again.
    func forgetMoved(_ restored: Set<String>) {
        movedBuilds.removeAll { restored.contains($0.path) }
        inTrash.subtract(restored)
    }

    /// What a putting back adds to the reclaimable number: project dependencies were never in it, and what this page
    /// moved was never taken off it.
    func countedOnUndo(_ record: RemovalRecord) -> UInt64 {
        let apart = Set(movedBuilds.map(\.path))
        return record.moved.filter { !DependencyGroup.isDependencyFolder($0.original) && !apart.contains($0.original) }
            .reduce(0) { $0 + $1.bytes }
    }

    func putBackCount(_ count: Int) -> String { plural(count, "folder") }

    var restoreCommands: [String] { reinstalls.map(\.project.restore) }

    /// The projects whose packages moved, each with the folders of it that are still in the Trash.
    var reinstalls: [(project: DependencyProject, folders: [String])] {
        projectsAtPress.compactMap { p in
            let gone = p.folders.filter(inTrash.contains)
            return gone.isEmpty ? nil : (p, gone)
        }
    }

    var rebuilds: [BuildFolder] { movedBuilds.filter { inTrash.contains($0.path) } }
}
