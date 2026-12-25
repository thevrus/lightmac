// The Developer page's build folders against the real engine, real git and the real remover, on a temp tree with
// its own Trash folder. Nothing here reaches the real home or the real Trash.
import Darwin
import Foundation
import Synchronization
import Testing

@testable import CleanExec
@testable import CleanKit
@testable import ClmApp

/// A temp home with one Rust project whose `target` holds more entries than the shared scan reads. Old, like a
/// project left alone for ten days. Removed when the test ends.
private final class Project: @unchecked Sendable {
    let base = NSTemporaryDirectory() + "clm-dev-" + UUID().uuidString
    var home: String { base + "/home" }
    var trash: String { base + "/Trash" }
    var root: String { home + "/Developer/engine" }
    var target: String { root + "/target" }
    /// nil: the engine reads `ignore.json` in this home at each call, as the app does.
    var ignore: IgnoreList? = IgnoreList()

    init(entries: Int = 50_100, git: Bool = false) {
        file("Cargo.toml", "[package]")
        file("src/main.rs", "fn main() {}")
        file("target/CACHEDIR.TAG", "Signature: 8a477f597d28d172789f06886806bc55\n# made by cargo")
        file("target/.rustc_info.json", "{}")
        file("target/debug/engine", String(repeating: "x", count: 2 << 20))
        file("target/debug/incremental/engine-1/s-1/dep-graph.bin")
        let deps = target + "/debug/deps"
        try! FileManager.default.createDirectory(atPath: deps, withIntermediateDirectories: true)
        // Dated ten days back as they are made: `age()` leaves this folder's contents alone, it is too big to walk often.
        var old = [timeval(tv_sec: time(nil) - 10 * 86400, tv_usec: 0), timeval(tv_sec: time(nil) - 10 * 86400, tv_usec: 0)]
        for i in 0..<entries {
            let f = deps + "/engine-\(i).d"
            close(open(f, O_CREAT | O_WRONLY, 0o644))
            utimes(f, &old)
        }
        if git {
            file(".gitignore", "/target\n")
            for step in [["init"], ["add", "."], ["commit", "-m", "start"]] { run(step) }
        }
        age()
    }
    deinit { try? FileManager.default.removeItem(atPath: base) }

    /// Made away from the main thread: a big tree takes seconds, and other tests wait on the main actor.
    static func make(entries: Int = 50_100, git: Bool = false) async -> Project {
        await Task.detached { Project(entries: entries, git: git) }.value
    }

    @discardableResult func file(_ rel: String, _ text: String = "x") -> String {
        let p = root + "/" + rel
        try! FileManager.default.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try! text.write(toFile: p, atomically: false, encoding: .utf8)
        return p
    }

    @discardableResult func run(_ args: [String]) -> CommandResult? {
        let id = ["-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false", "-c", "init.defaultBranch=main"]
        return CommandRunner.live.run(["git", "-C", root] + id + args, 30)
    }

    /// Everything dated ten days back, the folders too, without following links.
    func age(days: Double = 10) {
        let t = time(nil) - Int(days * 86400)
        var times = [timeval(tv_sec: t, tv_usec: 0), timeval(tv_sec: t, tv_usec: 0)]
        var all: [String] = []
        if let walk = FileManager.default.enumerator(atPath: base) {
            while let rel = walk.nextObject() as? String {
                all.append(rel)
                if rel.hasSuffix("target/debug/deps") { walk.skipDescendants() }
            }
        }
        for rel in all.reversed() { lutimes(base + "/" + rel, &times) }
        utimes(base, &times)
    }

    var catalog: Catalog {
        var c = Catalog.load(from: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Rules"))
        c.expansion = ExpansionConfig(projectRoots: [home + "/Developer"])
        c.expansion.runner = .live
        return c
    }

    func group() -> BuildFolderGroup {
        var g = BuildFolderGroup(catalog: catalog)
        g.home = home
        g.isolated = false
        g.ignore = ignore
        g.processes = { [] }
        return g
    }

    func remover() -> TrashRemover {
        let guardian = RemovalGuard(home: home, allowed: [], uid: getuid(), openFiles: { _ in OpenFiles(held: []) })
        return TrashRemover(guardian: guardian, mover: FolderTrash(folder: trash))
    }

    @MainActor func page(_ remover: TrashRemover? = nil) -> DependenciesModel {
        var s = Services.fakes(remover: remover ?? self.remover(), dependencies: { Fakes.empty })
        s.buildFolders = .live(group())
        return DependenciesModel(services: s, removals: Removals())
    }

    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }
}

extension Fakes {
    fileprivate static let empty = DependencyReport(
        scannedAt: 0, seconds: 0, unusedDays: 14, check: "", projects: [], skipped: [], freed: 0, sizeOnDisk: 0, duBytes: 0,
        heldElsewhere: 0, caches: [], freedWithCaches: nil, cacheNote: nil, everything: nil, errors: 0)
}

@MainActor private func why(_ page: DependenciesModel, _ path: String) -> String { page.builds.whyNot(path) ?? "offered" }

@MainActor private func opened(_ p: Project, _ remover: TrashRemover? = nil) async -> DependenciesModel {
    let page = p.page(remover)
    await page.open()
    return page
}

// MARK: - Too big for the shared scan

@MainActor @Test func aFolderTooBigForTheSharedScanIsOfferedOnceReadInFullAndTheOneClickPlanDoesNotChange() async throws {
    let p = await Project.make()
    let remover = p.remover()
    func oneClick() async -> [String] {
        await Task.detached { plan() }.value
    }
    @Sendable func plan() -> [String] {
        let catalog = p.catalog
        let items = Artifacts.find(rules: catalog.enabled, config: catalog.expansion, options: .init(), home: p.home, isolated: false)
            .map { Scanner(catalog: catalog).item(for: $0, measure: Walker.measure($0.path), running: []) }
        let planned = remover.plan(items, maxTier: .idle, picked: [])
        return items.map { "\($0.path) \($0.tier) \($0.reasons)" } + planned.items.map(\.path) + planned.refused.map(\.path)
    }
    let before = await oneClick()
    // The one-click Clean reads it to the end too (up to 2 000 000 entries), so no entry count holds it.
    let catalog = p.catalog
    let hit = try #require(
        Artifacts.find(rules: catalog.enabled, config: catalog.expansion, options: .init(), home: p.home, isolated: false).first {
            $0.path == p.target
        })
    let item = Scanner(catalog: catalog).item(for: hit, measure: Walker.measure(hit.path), running: [])
    #expect(!item.reasons.joined().contains("more than"), "\(item.tier) \(item.reasons)")

    let page = p.page()
    await page.builds.load()
    #expect(page.builds.folders.map(\.state) == [.unchecked], "listing alone offers nothing")
    #expect(page.developerProjects.first?.folders.first?.choice == .unchecked)
    await page.builds.checkAll()
    #expect(page.builds.offered.map(\.path) == [p.target])
    #expect(page.nothingSelected && page.builds.ticked.isEmpty, "nothing is selected for the user")
    let row = try #require(page.developerProjects.first)
    #expect(row.name == "engine" && row.back == "cargo build" && row.bytes >= 2 << 20)
    #expect(page.tick(of: row) == .off)

    // The one-click Clean is the same after the page read everything and the user selected it.
    page.tickAll()
    #expect(page.builds.chosen.map(\.path) == [p.target])
    #expect(await oneClick() == before)
}

/// Each one far below where the shared scan stops looking, and past its entry budget. One tree, one at a time: a
/// tree this big is slow to make.
@MainActor @Test func aFolderTooBigForTheSharedScanWithSomethingOfTheUsersDeepInsideIsNotOffered() async throws {
    let p = await Project.make()
    let deep = "target/release/a/b/c/d/e/f/"
    for (file, reason) in [
        ("id_ed25519", "holds a key"), ("lib.rs", "may be your own work"), ("cache.sqlite", "holds a database"),
        ("data/CACHEDIR.TAG", "marked as a cache"), ("vendor/.git/HEAD", "holds a repository"),
    ] {
        let made = p.file(deep + file, file.hasSuffix("TAG") ? "Signature: 8a477f597d28d172789f06886806bc55" : "x")
        if file.hasSuffix("TAG") { p.file(deep + "data/take1.wav") }
        p.age()
        let page = await opened(p)
        #expect(page.builds.offered.isEmpty, "\(file)")
        #expect(why(page, p.target).contains(reason), "\(file): \(why(page, p.target))")
        #expect(page.developerProjects.isEmpty && page.leftOut.flatMap(\.folders).map(\.path) == [Paths.tilde(p.target)])
        try FileManager.default.removeItem(atPath: p.root + "/" + deep)
        _ = made
    }
    p.age()
    #expect(await opened(p).builds.offered.map(\.path) == [p.target], "and with all of them gone, it is offered again")
}

@MainActor @Test func aCheckThatIsStoppedOffersNothing() async {
    let p = await Project.make(entries: 2_000)
    let page = p.page()
    await page.builds.load()
    let checking = Task { await page.builds.checkAll() }
    checking.cancel()
    await checking.value
    #expect(page.builds.offered.isEmpty || page.builds.folders.allSatisfy { $0.state != .unchecked })
    page.builds.stopChecking()
    #expect(page.builds.checking == nil)
}

// MARK: - Git

@MainActor @Test func aDirtyProjectsIgnoredFolderIsOfferedAndItsChangedFileStays() async throws {
    let p = await Project.make(entries: 10, git: true)
    p.file("src/main.rs", "fn main() { todo!() }")  // uncommitted
    p.age()
    let index = Dir.mtime(p.root + "/.git/index")
    let page = await opened(p)
    let folder = try #require(page.builds.offered.first, "\(why(page, p.target))")
    #expect(Dir.mtime(p.root + "/.git/index") == index, "asking git wrote nothing, so the project does not look worked on")
    #expect(folder.cautions == ["uncommitted changes in this project stay where they are"])
    #expect(page.developerProjects.first?.folders.first?.cautions == ["Uncommitted changes in this project stay where they are"])

    page.builds.set(p.target, ticked: true)
    await page.ask()
    let question = try #require(page.question)
    #expect(question.rows.map(\.path) == [p.target])
    await page.remove(Set(question.rows.map(\.path)))
    #expect(try #require(page.removed).moved.map(\.original) == [p.target])
    #expect(!p.exists(p.target) && p.exists(p.trash))
    #expect(try String(contentsOfFile: p.root + "/src/main.rs", encoding: .utf8) == "fn main() { todo!() }", "the change stays")
}

@MainActor @Test func aFolderGitTracksAFileInIsNeverOffered() async {
    let p = await Project.make(entries: 10, git: true)
    p.file("target/debug/notes.txt")
    p.run(["add", "-f", "target/debug/notes.txt"])
    p.run(["commit", "-m", "notes"])
    p.age()
    let page = await opened(p)
    #expect(page.builds.offered.isEmpty)
    #expect(why(page, p.target) == "git tracks files in it")
}

// MARK: - Checked again at the press and after the yes

@MainActor @Test func somethingWrittenBetweenTheQuestionAndTheYesKeepsTheFolder() async throws {
    let p = await Project.make(entries: 10)
    let page = await opened(p)
    page.builds.set(p.target, ticked: true)
    await page.ask()
    let question = try #require(page.question)
    p.file("target/debug/new.rlib")
    await page.remove(Set(question.rows.map(\.path)))
    let record = try #require(page.removed)
    #expect(record.moved.isEmpty)
    #expect(record.refused.map(\.path) == [p.target] && record.refused[0].reason.contains("a build wrote to it"))
    #expect(p.exists(p.target + "/debug/new.rlib"))
}

@MainActor @Test func aPathIgnoredInsideAfterTheQuestionKeepsTheFolder() async throws {
    let p = await Project.make(entries: 10)
    p.ignore = nil
    let page = await opened(p)
    page.builds.set(p.target, ticked: true)
    await page.ask()
    let question = try #require(page.question)
    #expect(question.rows.map(\.path) == [p.target])
    // While the question is open, the user ignores something inside, in Settings.
    try IgnoreList(paths: [p.target + "/debug"]).save(home: p.home)
    await page.remove(Set(question.rows.map(\.path)))
    let record = try #require(page.removed)
    #expect(record.moved.isEmpty)
    #expect(record.refused.first?.reason.contains("which you chose to hide") == true, "\(record.refused)")
    #expect(p.exists(p.target + "/debug/engine"))
}

@MainActor @Test func whatStopsQualifyingAtThePressIsNotAskedAbout() async throws {
    let p = await Project.make(entries: 10)
    let page = await opened(p)
    page.builds.set(p.target, ticked: true)
    p.file("target/debug/x/plan.docx")
    p.age()
    await page.ask()
    let question = try #require(page.question)
    #expect(question.button == nil, "nothing to agree to, only what stays and why")
    #expect(question.rows.map(\.path) == [p.target] && question.rows[0].note.contains("may be your own work"))
    #expect(page.builds.chosen.isEmpty, "no longer selected")
    #expect(p.exists(p.target))
}

// MARK: - Undo

@MainActor @Test func undoPutsEverythingBack() async throws {
    let p = await Project.make(entries: 300)
    let before = Set(FileManager.default.enumerator(atPath: p.target)!.compactMap { $0 as? String })
    let page = await opened(p)
    page.tickAll()
    await page.ask()
    await page.remove(Set(try #require(page.question).rows.map(\.path)))
    #expect(!p.exists(p.target))
    #expect(page.rebuilds.map(\.rebuild) == ["cargo build"])
    #expect(page.movedLine != nil && page.canUndo)
    await page.undo()
    #expect(page.undone?.restored == [p.target])
    #expect(Set(FileManager.default.enumerator(atPath: p.target)!.compactMap { $0 as? String }) == before)
    #expect(page.rebuilds.isEmpty)
    #expect(page.movedBuilds.isEmpty, "what came back is not this page’s move any more")
}

// MARK: - Stop

/// A folder already offered, and a check that runs until it is stopped, as a big project's would. `blockFrom`: the
/// check calls that wait for the stop (1 is the first).
@MainActor private func stoppable(blockFrom: Int) -> DependenciesModel {
    let path = "/clm-fixture/engine/target"
    let folder = BuildFolder(
        path: path, kind: "Rust target", project: "/clm-fixture/engine", projectName: "engine", rebuild: "cargo build",
        lastWorked: 0, measure: Measure(), state: .offered)
    let calls = Mutex(0)
    var s = Services.fakes(remover: FakeRemover(), dependencies: { Fakes.empty })
    s.buildFolders = BuildFolderControl(
        list: { [folder] },
        check: { paths, _, stop in
            let n = calls.withLock {
                $0 += 1; return $0
            }
            guard n >= blockFrom else { return [folder] }
            while !stop.stopped { try? await Task.sleep(for: .milliseconds(2)) }
            var cut = folder
            cut.state = .unchecked
            return [cut].filter { paths.contains($0.path) }
        })
    return DependenciesModel(services: s, removals: Removals())
}

@MainActor @Test func stopWhileTheButtonLooksAgainLeavesTheFolderUncheckedAndUnasked() async throws {
    let page = stoppable(blockFrom: 1)
    await page.open()
    page.builds.tickAll()
    let asking = Task { await page.ask() }
    while !page.working { try? await Task.sleep(for: .milliseconds(2)) }
    page.stopChecking()
    await asking.value
    let question = try #require(page.question)
    #expect(question.button == nil, "nothing to agree to")
    #expect(page.builds.whyNot("/clm-fixture/engine/target") == "not fully checked")
    #expect(page.builds.chosen.isEmpty)
}

@MainActor @Test func stopWhileMovingMovesNothingUnchecked() async throws {
    let page = stoppable(blockFrom: 2)
    await page.open()
    page.builds.tickAll()
    await page.ask()
    let question = try #require(page.question)
    #expect(question.rows.map(\.path) == ["/clm-fixture/engine/target"])
    let moving = Task { await page.remove(Set(question.rows.map(\.path))) }
    while !page.working { try? await Task.sleep(for: .milliseconds(2)) }
    page.stopChecking()
    await moving.value
    let record = try #require(page.removed)
    #expect(record.moved.isEmpty)
    #expect(record.refused.map(\.reason) == ["not fully checked"])
}

@MainActor @Test func leavingThePageStopsALookAgain() async {
    let page = stoppable(blockFrom: 1)
    await page.open()
    let paths = Set(page.builds.folders.map(\.path))
    let looking = Task { await page.builds.checkAgain(paths) }
    try? await Task.sleep(for: .milliseconds(20))
    looking.cancel()
    await looking.value
    #expect(page.builds.whyNot("/clm-fixture/engine/target") == "not fully checked")
}
