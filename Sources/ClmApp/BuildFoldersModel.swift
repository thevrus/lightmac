import CleanKit
import Foundation
import Observation

/// What the Developer page asks the engine about build folders. Both read and change nothing.
struct BuildFolderControl: Sendable {
    var list: @Sendable () async -> [BuildFolder]
    /// Judges these folders of one project again from the disk and reads each in full. One that is gone, or is no
    /// build folder any more, is not in the answer.
    var check: @Sendable (_ paths: Set<String>, _ project: String, _ stop: StopFlag) async -> [BuildFolder]

    static let none = BuildFolderControl(list: { [] }, check: { _, _, _ in [] })

    static func live(_ group: BuildFolderGroup) -> BuildFolderControl {
        BuildFolderControl(
            list: { await Background.run { group.list() } },
            check: { paths, project, stop in await Background.run { group.check(paths, project: project, stop: stop) } })
    }
}

/// Build folders on the Developer page. The list comes first; then each folder is read in full, away from the main
/// thread, and only what passed can be selected. Nothing is selected for the user.
@MainActor @Observable
final class BuildFoldersModel {
    private(set) var folders: [BuildFolder] = []
    private(set) var ticked: Set<String> = []
    private(set) var loaded = false
    private(set) var checking: (done: Int, total: Int)?

    @ObservationIgnored private var stop = StopFlag()
    private let control: BuildFolderControl
    /// Projects read at the same time: more would only make the disk seek.
    private static let atOnce = 3
    static let goneReason = "no longer a build folder of this project"

    init(control: BuildFolderControl) { self.control = control }

    var offered: [BuildFolder] { folders.filter { $0.state == .offered } }
    var chosen: [BuildFolder] { offered.filter { ticked.contains($0.path) } }

    func set(_ path: String, ticked on: Bool) {
        guard offered.contains(where: { $0.path == path }) else { return }
        if on { ticked.insert(path) } else { ticked.remove(path) }
    }

    func tickAll() { ticked = Set(offered.map(\.path)) }
    func untickAll() { ticked = [] }

    func load() async {
        stopChecking()
        let found = await control.list()
        folders = found
        ticked = []
        loaded = true
    }

    /// Reads every folder that was not read yet, the biggest projects first. Stops when the task is cancelled (the page
    /// was left) or at `stopChecking`; what was not read by then stays unoffered, and is read when the page opens again.
    func checkAll() async {
        guard checking == nil else { return }
        var waiting: [(project: String, paths: Set<String>)] = []
        for f in folders where f.state == .unchecked {
            if let i = waiting.firstIndex(where: { $0.project == f.project }) {
                waiting[i].paths.insert(f.path)
            } else {
                waiting.append((f.project, [f.path]))
            }
        }
        guard !waiting.isEmpty else { return }
        let flag = StopFlag()
        stop = flag
        checking = (0, waiting.reduce(0) { $0 + $1.paths.count })
        let check = control.check
        await withTaskCancellationHandler {
            await withTaskGroup(of: (Set<String>, [BuildFolder]).self) { group in
                var next = waiting.makeIterator()
                func start() {
                    guard !flag.stopped, let job = next.next() else { return }
                    group.addTask { (job.paths, await check(job.paths, job.project, flag)) }
                }
                for _ in 0..<Self.atOnce { start() }
                while let (asked, answer) = await group.next() {
                    // A new list may have replaced the one this answer is about.
                    if stop === flag {
                        take(answer, for: asked)
                        checking?.done += asked.count
                    }
                    start()
                }
            }
        } onCancel: {
            flag.stop()
        }
        if stop === flag { checking = nil }
    }

    func stopChecking() {
        stop.stop()
        stop = StopFlag()
        checking = nil
    }

    /// Looks at these folders again, now, in full. The answer replaces what the page shows. It stops with the page's
    /// own flag (Stop, or the page left): what was not read to the end by then is unchecked, so it cannot move.
    func checkAgain(_ paths: Set<String>) async {
        if stop.stopped { stop = StopFlag() }
        let flag = stop
        let asked = folders.filter { paths.contains($0.path) }
        let check = control.check
        await withTaskCancellationHandler {
            for (project, some) in Dictionary(grouping: asked, by: \.project).sorted(by: { $0.key < $1.key }) {
                let these = Set(some.map(\.path))
                if flag.stopped {
                    unchecked(these)
                } else {
                    take(await check(these, project, flag), for: these)
                }
            }
        } onCancel: {
            flag.stop()
        }
    }

    /// Not read to the end this time: whatever an earlier read said, they cannot be selected or moved.
    private func unchecked(_ paths: Set<String>) {
        for i in folders.indices where paths.contains(folders[i].path) { folders[i].state = .unchecked }
        ticked.subtract(paths)
    }

    /// Why a folder that was to go stays. nil when it is still offered.
    func whyNot(_ path: String) -> String? {
        guard let f = folders.first(where: { $0.path == path }) else { return Self.goneReason }
        switch f.state {
        case .offered: return nil
        case .held(let why): return why
        case .unchecked: return "not fully checked"
        }
    }

    func removed(_ paths: Set<String>) {
        folders.removeAll { paths.contains($0.path) }
        ticked.subtract(paths)
    }

    private func take(_ answer: [BuildFolder], for asked: Set<String>) {
        let new = Dictionary(answer.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        folders = folders.compactMap { f in
            guard asked.contains(f.path) else { return f }
            return new[f.path]
        }
        ticked.formIntersection(offered.map(\.path))
    }
}

extension BuildFolder {
    /// For the remover: picked by hand, tier `review`, so no other plan can hold it. It carries the measure taken before
    /// the folder was read in full, so anything written since makes the remover keep it.
    var item: Item {
        var item = Item.picked(
            path: path, bytes: bytes, name: projectName, reason: "build folder; to get it back: \(rebuild)")
        item.measure = measure
        return item
    }
}
