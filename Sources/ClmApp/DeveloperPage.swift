import CleanKit
import Foundation

struct DeveloperProject: Identifiable, Equatable {
    var id: String { root }
    var root: String
    var name: String
    var folders: [DeveloperFolder]
    /// Newest edit or git activity, seconds since 1970; 0 when nothing dates it.
    var lastWorked: Int64

    var live: [DeveloperFolder] { folders.filter { $0.choice != .stays } }
    var bytes: UInt64 { live.reduce(0) { $0 + $1.bytes } }
    var checking: Bool { folders.contains { $0.choice == .unchecked } }
    var back: String {
        var seen = Set<String>()
        return live.map(\.back).filter { seen.insert($0).inserted }.joined(separator: ", ")
    }

    /// A warning every folder that can go carries: said once, on the project's row where its tick is, not on each.
    var sharedCautions: [String] {
        let picks = folders.filter { $0.choice == .pick }
        guard picks.count > 1, let first = picks.first else { return [] }
        return first.cautions.filter { c in picks.allSatisfy { $0.cautions.contains(c) } }
    }

    /// Folders that stay: shown one by one when there are few, folded into one line when there are more.
    var staying: [DeveloperFolder] { folders.filter { $0.choice == .stays } }
    var foldsStaying: Bool { staying.count > 1 }
    /// The one reason every staying folder gives, said once on the folded line.
    var stayingReason: String? {
        let reasons = Set(staying.flatMap(\.lines))
        return reasons.count == 1 ? reasons.first : nil
    }

    func worked(now: Date = Date()) -> String {
        guard lastWorked > 0 else { return "Its last edit has no date" }
        let days = Int(max(0, now.timeIntervalSince1970 - Double(lastWorked)) / 86400)
        return days == 0 ? "Last worked on today" : days == 1 ? "Last worked on yesterday" : "Last worked on \(days) days ago"
    }
}

struct DeveloperFolder: Identifiable, Equatable {
    enum Choice: Equatable { case pick, unchecked, stays }
    var id: String
    var isBuild: Bool
    var name: String
    var path: String
    var bytes: UInt64
    var choice: Choice
    var back = ""
    var command = ""
    /// Read before selecting it.
    var cautions: [String] = []
    var lines: [String] = []
    /// What was checked and found fine: the row's help, not a line of its own.
    var notes: [String] = []
}

extension DependenciesModel {
    var developerProjects: [DeveloperProject] { grouped.filter { !$0.live.isEmpty } }

    private var grouped: [DeveloperProject] {
        var roots = Set(builds.folders.map(\.project))
        // A project inside a repository ("shop/apps/admin") belongs to the repository's row.
        func home(of p: DependencyProject) -> String {
            if let r = Self.outermost(roots, around: p.root) { return r }
            let up = p.name.split(separator: "/").count - 1
            return (0..<up).reduce(p.root) { path, _ in (path as NSString).deletingLastPathComponent }
        }
        let packages = projects.map { (home: home(of: $0), project: $0) }
        roots.formUnion(packages.map(\.home))
        var rows: [String: DeveloperProject] = [:]
        func add(_ folder: DeveloperFolder, to root: String, worked: Int64) {
            var row = rows[root] ?? DeveloperProject(root: root, name: (root as NSString).lastPathComponent, folders: [], lastWorked: 0)
            row.folders.append(folder)
            row.lastWorked = max(row.lastWorked, worked)
            rows[root] = row
        }
        for f in builds.folders { add(Self.folder(f, checking: builds.checking != nil), to: f.project, worked: f.lastWorked) }
        for (root, p) in packages { add(Self.folder(p, in: root), to: root, worked: p.lastActivity) }
        // Packages that stay, shown with the project they are in. Those of other projects are under Left Out.
        for s in report?.skipped ?? [] {
            guard let root = Self.outermost(roots, around: s.path) else { continue }
            add(
                DeveloperFolder(
                    id: s.path, isBuild: false, name: Self.relative(s.path, root), path: s.path, bytes: 0, choice: .stays,
                    lines: [s.reason.sentence]), to: root, worked: 0)
        }
        return rows.values.map { row in
            var row = row
            row.folders.sort { ($0.choice == .stays ? 1 : 0, $1.bytes, $0.name) < ($1.choice == .stays ? 1 : 0, $0.bytes, $1.name) }
            return row
        }
        .sorted { ($0.bytes, $1.root) > ($1.bytes, $0.root) }
    }

    private static func outermost(_ roots: Set<String>, around path: String) -> String? {
        roots.filter { path == $0 || path.hasPrefix($0 + "/") }.min { $0.count < $1.count }
    }

    private static func relative(_ path: String, _ root: String) -> String {
        path.hasPrefix(root + "/") ? String(path.dropFirst(root.count + 1)) : (path as NSString).lastPathComponent
    }

    private static func folder(_ f: BuildFolder, checking: Bool) -> DeveloperFolder {
        var out = DeveloperFolder(
            id: f.path, isBuild: true, name: relative(f.path, f.project), path: f.path, bytes: f.bytes, choice: .pick, back: f.rebuild)
        switch f.state {
        case .offered:
            out.cautions = f.cautions.map(\.sentence)
            out.notes = ["Fully checked: only build output"]
        case .unchecked:
            out.choice = .unchecked
            out.lines = [checking ? "Being checked for keys and your own files" : "Not fully checked, so it can’t be selected"]
        case .held(let why):
            out.choice = .stays
            out.lines = [why.sentence]
        }
        return out
    }

    private static func folder(_ p: DependencyProject, in root: String) -> DeveloperFolder {
        let command = p.restore.range(of: " && ").map { String(p.restore[$0.upperBound...]) } ?? p.restore
        var out = DeveloperFolder(
            id: p.id, isBuild: false, name: p.folders.first.map { relative($0, root) } ?? p.name, path: p.folders.first ?? p.root,
            bytes: p.freesAlone, choice: .pick, back: command, command: p.restore)
        if p.folders.count > 1 {
            out.name = andMore(out.name, rest: p.folders.count - 1)
            out.lines.append("With " + p.folders.dropFirst().map { relative($0, root) }.joined(separator: ", "))
        }
        if p.sizeOnDisk > p.freesAlone {
            out.lines.append("\(p.sizeOnDisk.bytesText) on disk, partly shared with other projects or the package cache")
        }
        out.notes += p.checked.compactMap(short)
        if !DependencyGroup.seesChangesBeforeTheLastInstall(p.manager) {
            out.cautions.append("A file you changed by hand before the last install goes with it")
        }
        return out
    }

    nonisolated static func short(_ checked: String) -> String? {
        if checked.hasPrefix("no edit and no git") || checked.contains("recreates it") || checked.contains("changed by hand") { return nil }
        if checked.hasPrefix("no process") { return "Nothing is running in the project" }
        if checked.hasPrefix("git tracks nothing") {
            return checked.contains("uncommitted source")
                ? "Uncommitted changes in this project stay where they are" : "None of it is saved in a project’s history"
        }
        if checked.hasPrefix("no .git") { return "No key, repository or later change was found in it" }
        return checked.sentence
    }

    // MARK: What stays

    var leftOut: [LeftOut] {
        var groups: [String: [LeftOut.Folder]] = [:]
        var order: [String] = []
        func add(_ path: String, _ reason: String, _ size: String, _ title: String) {
            if groups[title] == nil { order.append(title) }
            groups[title, default: []].append(LeftOut.Folder(path: Paths.tilde(path), reason: reason, size: size))
        }
        let shown = Set(developerProjects.map(\.root))
        for s in report?.skipped ?? [] where Self.outermost(shown, around: s.path) == nil {
            add(s.path, s.reason, "", Self.leftOutTitle(s.reason))
        }
        for f in builds.folders where !shown.contains(f.project) {
            if case .held(let why) = f.state { add(f.path, why, f.bytes.bytesText, Self.buildTitle(why)) }
        }
        return order.map { LeftOut(title: $0, folders: groups[$0] ?? []) }.sorted { $0.folders.count > $1.folders.count }
    }

    nonisolated static func leftOutTitle(_ reason: String) -> String {
        let r = reason.lowercased()
        if r.contains("ignore") { return "On your hidden list" }
        if r.hasPrefix("you worked in") { return "Used recently" }
        if r.contains(" is running in ") || r.hasPrefix("a terminal is open in ") { return "Open in a terminal or running" }
        if r.contains("no lockfile") { return "No lockfile to bring it back" }
        if r.contains("uncommitted changes") { return "Its lockfile has uncommitted changes" }
        if r.contains("git tracks") { return "Tracked by git" }
        if r.contains("could not") || r.contains("too many files") || r.contains("shows when it was last used") {
            return "Could not be checked"
        }
        return "Holds more than installed packages, so it stays"
    }

    nonisolated static func buildTitle(_ reason: String) -> String {
        if reason.contains("git does not ignore") { return "Not ignored by git, in a project with changes" }
        if reason.contains("ignore") { return "On your hidden list" }
        if reason.hasPrefix("you were working") || reason.hasPrefix("a build wrote") { return "Used recently" }
        if reason.contains(" is running in ") || reason.hasPrefix("a terminal is open in ") { return "Open in a terminal or running" }
        if reason.hasPrefix("git tracks") { return "Tracked by git" }
        if reason.hasPrefix("could not") { return "Could not be checked" }
        if reason.contains("repository") || reason.contains("package checkout") { return "Holds a git repository" }
        if reason.hasPrefix("holds a database") { return "Holds a database" }
        if reason.contains("key") || reason.contains("secrets") { return "Holds keys or secrets" }
        return "Holds files that may be yours"
    }

    // MARK: Selecting

    var allSelected: Bool { allTickedOrNone && builds.chosen.count == builds.offered.count && !nothingSelected }
    private var allTickedOrNone: Bool { projects.isEmpty || allTicked }

    func isSelected(_ f: DeveloperFolder) -> Bool { f.isBuild ? builds.ticked.contains(f.id) : ticked.contains(f.id) }

    func select(_ f: DeveloperFolder, _ on: Bool) { f.isBuild ? builds.set(f.id, ticked: on) : set(f.id, ticked: on) }

    func tick(of p: DeveloperProject) -> Tick.State {
        let can = p.folders.filter { $0.choice == .pick }
        let on = can.filter(isSelected).count
        return on == 0 ? .off : on == can.count ? .on : .some
    }

    func toggle(_ p: DeveloperProject) {
        let on = tick(of: p) != .on
        for f in p.folders where f.choice == .pick { select(f, on) }
    }

    // MARK: Asking

    /// Every folder that would go, by name. A yes covers these and nothing else.
    func makeQuestion(stays: [Refusal]) -> ListedQuestion {
        guard !nothingSelected else { return .stayed(stays, "Nothing you selected can go now") }
        var rows = builds.chosen.map { f in
            ListedQuestion.Row(
                path: f.path, note: (["To get it back: \(f.rebuild)"] + f.cautions.map(\.sentence)).joined(separator: ". "),
                size: f.bytes.bytesText)
        }
        for p in projects where ticked.contains(p.id) {
            for (i, folder) in p.folders.enumerated() {
                rows.append(
                    .init(
                        path: folder,
                        note: i == 0
                            ? (p.folders.count > 1 ? "\(p.name), \(p.folders.count) folders together" : p.name)
                                + ". To get it back: \(DependenciesModel.shown(p.restore))" : p.name,
                        size: i == 0 ? p.freesAlone.bytesText : ""))
            }
        }
        var message = confirmMessage
        if let first = stays.first {
            let more = stays.count > 1 ? ", and \(stays.count - 1) more" : ""
            message += " Not in this list anymore: \(Paths.tilde(first.path)) (\(first.reason))\(more)."
        }
        let named = Set(rows.map(\.path))
        return ListedQuestion(title: confirmTitle, message: message, rows: rows, button: "Move to Trash") {
            Task { await self.remove(named) }
        }
    }
}
