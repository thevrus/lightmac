// The unused-dependencies screen's view model against fakes, and against the real remover on a temp
// fixture tree with its own Trash folder. Nothing here reaches the real home or the real Trash.
import Foundation
import Testing

@testable import CleanExec
@testable import CleanKit
@testable import ClmApp

private func project(
    _ root: String, folders: [String] = ["node_modules"], alone: UInt64, size: UInt64, days: Int = 40,
    manager: PackageManager = .npm, restore: String? = nil
) -> DependencyProject {
    DependencyProject(
        name: (root as NSString).lastPathComponent, root: root, folders: folders.map { root + "/" + $0 }, manager: manager,
        lockfile: "package-lock.json", restore: restore ?? "cd \(root) && npm ci", lastActivity: 1, ageDays: days, sizeOnDisk: size,
        freesAlone: alone, files: 10, checked: ["no process is running in the project"])
}

private func report(_ projects: [DependencyProject], skipped: [DependencySkip] = [], freed: UInt64) -> DependencyReport {
    DependencyReport(
        scannedAt: 0, seconds: 0, unusedDays: 14, check: "", projects: projects, skipped: skipped, freed: freed,
        sizeOnDisk: projects.reduce(0) { $0 + $1.sizeOnDisk }, duBytes: 0, heldElsewhere: 0, caches: [], freedWithCaches: nil,
        cacheNote: nil, everything: nil, errors: 0)
}

private func cold(_ path: String, _ bytes: UInt64) -> Item {
    var m = Measure()
    m.bytes = bytes
    return Item(
        path: path, rule: "t", name: path, group: "caches", bucket: "caches", cost: .redownload, tier: .cold, reasons: [], rebuild: nil,
        measure: m)
}

/// The engine's answer, which a test can change between the screen's read and the button's check.
private final class Source: @unchecked Sendable {
    private let lock = NSLock()
    private var value: DependencyReport
    private var count = 0
    init(_ value: DependencyReport) { self.value = value }
    var reads: Int { lock.withLock { count } }
    func set(_ next: DependencyReport) { lock.withLock { value = next } }
    func read() -> DependencyReport {
        lock.withLock {
            count += 1
            return value
        }
    }
}

/// A remover that records what it was asked to plan and move, and can refuse paths.
private final class LoggingRemover: Remover, @unchecked Sendable {
    let lock = NSLock()
    var refuse: [String: String] = [:]
    /// Paths the next undo cannot put back.
    var failUndo: [String: String] = [:]
    var afterExecute: (() -> Void)?
    var afterUndo: (() -> Void)?
    var log: [String] = []
    var planned: [(items: [Item], maxTier: Tier, picked: Set<String>)] = []
    var executed: [RemovalPlan] = []
    var records: [RemovalRecord] = []

    func plan(_ items: [Item], maxTier: Tier, picked: Set<String>) -> RemovalPlan {
        let r = lock.withLock {
            log.append("plan")
            planned.append((items, maxTier, picked))
            return refuse
        }
        return RemovalPlan(
            items: items.filter { r[$0.path] == nil && ($0.tier <= maxTier || picked.contains($0.path)) },
            refused: items.compactMap { i in r[i.path].map { Refusal(path: i.path, reason: $0) } })
    }

    func execute(_ plan: RemovalPlan) async throws -> RemovalRecord {
        lock.withLock {
            let record = RemovalRecord(
                id: UUID().uuidString, date: Date(),
                moved: plan.items.map { MovedItem(original: $0.path, trashed: "/T" + $0.path, bytes: $0.bytes) }, refused: plan.refused)
            log.append("execute")
            executed.append(plan)
            records.append(record)
            afterExecute?()
            return record
        }
    }

    func undo(_ recordID: String) async throws -> UndoResult {
        lock.withLock {
            guard let i = records.firstIndex(where: { $0.id == recordID }) else { return UndoResult(restored: [], failed: []) }
            records[i].undone = true
            afterUndo?()
            let all = records[i].moved.map(\.original)
            return UndoResult(
                restored: all.filter { failUndo[$0] == nil },
                failed: all.compactMap { p in failUndo[p].map { Refusal(path: p, reason: $0) } })
        }
    }

    func history() -> [RemovalRecord] { lock.withLock { records } }
}

private let shop = project("/h/dev/shop", alone: 300, size: 3_000)
private let blog = project("/h/dev/blog", alone: 1_600, size: 1_600)
private let two = report([shop, blog], freed: 4_000)

@MainActor private func model(_ source: Source, _ remover: any Remover = LoggingRemover(), removals: Removals = Removals())
    -> DependenciesModel
{
    DependenciesModel(services: .fakes(remover: remover, dependencies: { source.read() }), removals: removals)
}

extension DependenciesModel {
    /// What the question lists, and the yes to it with nothing changed in between.
    fileprivate var listed: Set<String> { Set(projects.filter { ticked.contains($0.id) }.flatMap(\.folders)) }
    fileprivate func confirm() async { await remove(listed) }
}

// MARK: - Nothing is ticked for the user

@MainActor @Test func nothingIsTickedAtStartOrAfterLookingAgain() async {
    let deps = DependenciesModel(services: .fakes(), removals: Removals())
    #expect(deps.entryLine == nil, "no line on Clean before the group is read")
    await deps.load()
    #expect(deps.projects.count == Fakes.dependencies.projects.count)
    #expect(deps.ticked.isEmpty)
    #expect(deps.entryLine == "Unused installed packages: 6.3 GB you can get back by reinstalling")  // the one check of the wording
    deps.tickAll()
    #expect(deps.allTicked)
    await deps.reload()
    #expect(deps.ticked.isEmpty)
}

@MainActor @Test func theScreenIsAStorageTabAndOpeningItMovesNothing() async {
    let remover = LoggingRemover()
    let app = layoutApp(.fakes(remover: remover))
    #expect(Tab.developer.area == .storage, "not a sidebar item")
    app.go(.activity)
    app.go(.developer)
    #expect(app.tab == .developer)
    await app.deps.load()
    #expect(app.deps.ticked.isEmpty)
    // Without a tick the button does nothing, even if something calls it.
    await app.deps.confirm()
    #expect(remover.log.isEmpty)
    #expect(app.deps.removed == nil)
}

@MainActor @Test func aRowSaysWhatWasCheckedAndHowToGetItBack() async throws {
    let deps = model(Source(two))
    await deps.load()
    let row = try #require(deps.developerProjects.first { $0.name == "shop" })
    #expect(row.root == "/h/dev/shop" && row.bytes == 300, "only what it frees")
    #expect(row.back == "npm ci")
    let folder = try #require(row.folders.first)
    #expect(folder.name == "node_modules" && folder.command == "cd /h/dev/shop && npm ci")
    #expect(folder.lines == ["3 KB on disk, partly shared with other projects or the package cache"])
    #expect(folder.notes == ["Nothing is running in the project"], "what was checked and found fine is the row's help")
    #expect(DependenciesModel.shown("cd \(Paths.home)/dev/shop && npm ci") == "cd ~/dev/shop && npm ci")
}

// MARK: - The total

@MainActor @Test func theTotalIsExactForTheWholeSetAndSaysAboutForAPart() async {
    let deps = model(Source(two))
    await deps.load()
    #expect(deps.totalLine.contains("4 KB"), "the whole set's total before anything is ticked")
    #expect(deps.tickedBytes == 0)

    // One of two: its own number, and the word "about". What it shares with the other is not counted.
    deps.set(shop.id, ticked: true)
    #expect(deps.tickedBytes == 300)
    #expect(deps.totalLine.contains("about 300 bytes") && deps.confirmMessage.contains("about 300 bytes"))
    #expect(deps.confirmTitle.contains("1 project"))

    // Both: the number the engine measured for the set, more than the two alone (1 900).
    deps.set(blog.id, ticked: true)
    #expect(deps.tickedBytes == 4_000)
    #expect(deps.totalLine.contains("4 KB") && !deps.totalLine.contains("about"), "the measured total is exact")
    #expect(deps.confirmMessage.contains("4 KB") && !deps.confirmMessage.contains("about 4 KB"))

    deps.set("/h/dev/unknown", ticked: true)
    #expect(deps.ticked.count == 2, "only an offered project can be ticked")
}

@Test func theJournalAddsUpToTheMeasuredTotalWhenEverythingGoes() {
    let all = DependenciesModel.projectBytes(two, ticked: [shop.id, blog.id])
    #expect(all.values.reduce(0, +) == 4_000)
    #expect((all[shop.id] ?? 0) >= 300 && (all[blog.id] ?? 0) >= 1_600)
    #expect(DependenciesModel.projectBytes(two, ticked: [shop.id]) == [shop.id: 300])
}

@MainActor @Test func leftOutFoldersAreGroupedByTheKindOfReason() async {
    let skipped = [
        DependencySkip(path: "/h/dev/a/node_modules", reason: "you worked in a 2 d ago"),
        DependencySkip(path: "/h/dev/b/node_modules", reason: "you worked in b 5 h ago"),
        DependencySkip(path: "/h/dev/c/node_modules", reason: "node is running in c (pid 7)"),
        DependencySkip(path: "/h/dev/d/Pods", reason: "no lockfile next to it: nothing could bring it back"),
    ]
    let deps = model(Source(report([], skipped: skipped, freed: 0)))
    await deps.load()
    #expect(deps.leftOut.map(\.title) == ["Used recently", "Open in a terminal or running", "No lockfile to bring it back"])
    #expect(deps.leftOut[0].folders.map(\.reason) == ["you worked in a 2 d ago", "you worked in b 5 h ago"])
    #expect(deps.leftOut[0].countTitle == "2 folders")
    // A terminal open in a project is listed with that reason, beside a running program (priorities 11e).
    let running = "node is running in c (pid 7)"
    #expect(DependenciesModel.leftOutTitle("a terminal is open in e") == DependenciesModel.leftOutTitle(running))
    #expect(DependenciesModel.buildTitle("a terminal is open in e") == DependenciesModel.buildTitle(running))
    #expect(deps.entryLine == nil && deps.developerProjects.isEmpty)
}

// MARK: - The button

@MainActor @Test func theButtonHandsOnlyTheTickedFoldersToTheRemoverAsPickedReviewItems() async throws {
    let remover = LoggingRemover()
    let deps = model(Source(two), remover)
    await deps.load()
    deps.set(blog.id, ticked: true)
    await deps.confirm()
    let asked = try #require(remover.planned.first)
    #expect(asked.items.map(\.path) == ["/h/dev/blog/node_modules"])
    #expect(asked.items.allSatisfy { $0.tier == .review && !$0.tier.autoCleanable })
    #expect(asked.picked == ["/h/dev/blog/node_modules"])
    #expect(asked.maxTier == .idle)
    #expect(remover.executed.map { $0.items.map(\.path) } == [["/h/dev/blog/node_modules"]])
    let record = try #require(deps.removed)
    #expect(record.moved.map(\.original) == ["/h/dev/blog/node_modules"])
    #expect(record.bytes == 1_600)
    #expect(deps.restoreCommands == ["cd /h/dev/blog && npm ci"])
    #expect(deps.ticked.isEmpty)
}

@MainActor @Test func theButtonWaitsBehindTheGateForACleanInProgress() async throws {
    let remover = LoggingRemover()
    let removals = Removals()
    let source = Source(two)
    let services = Services.fakes(
        remover: remover, dependencies: { source.read() },
        planClean: { tier in
            let plan = remover.plan([cold("/h/cache", 100)], maxTier: tier, picked: [])
            try? await Task.sleep(for: .milliseconds(150))  // room for this screen to plan in between
            return plan
        })
    let clean = CleanModel(
        services: services, removals: removals, settings: AppSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-deps"))!)
    )
    let deps = DependenciesModel(services: services, removals: removals)
    await clean.scan()
    await deps.load()
    deps.tickAll()
    remover.lock.withLock { remover.log = [] }
    async let cleaning: Void = clean.clean()
    try await Task.sleep(for: .milliseconds(40))
    await deps.confirm()
    await cleaning
    #expect(remover.log == ["plan", "execute", "plan", "execute"])
    #expect(remover.executed.map { $0.items.map(\.path) } == [["/h/cache"], ["/h/dev/shop/node_modules", "/h/dev/blog/node_modules"]])
}

@MainActor @Test func aFolderTheRemoverRefusesIsReportedAndStays() async throws {
    let remover = LoggingRemover()
    remover.refuse["/h/dev/shop/node_modules"] = "in use by node"
    let deps = model(Source(two), remover)
    await deps.load()
    deps.tickAll()
    await deps.confirm()
    let record = try #require(deps.removed)
    #expect(record.moved.map(\.original) == ["/h/dev/blog/node_modules"])
    #expect(record.refused == [Refusal(path: "/h/dev/shop/node_modules", reason: "in use by node")])
    #expect(deps.restoreCommands == ["cd /h/dev/blog && npm ci"])
}

@MainActor @Test func aProjectUsedSinceItWasListedIsRefusedWithoutAskingTheRemover() async throws {
    let remover = LoggingRemover()
    let source = Source(two)
    let deps = model(source, remover)
    await deps.load()
    deps.tickAll()
    // The user opened the shop project again before pressing the button.
    source.set(
        report([blog], skipped: [DependencySkip(path: "/h/dev/shop/node_modules", reason: "you worked in shop 1 min ago")], freed: 1_600))
    await deps.confirm()
    #expect(source.reads == 3, "load, checked again at the press, read again for the line on Clean")
    #expect(remover.planned.first?.items.map(\.path) == ["/h/dev/blog/node_modules"])
    let record = try #require(deps.removed)
    #expect(record.moved.map(\.original) == ["/h/dev/blog/node_modules"])
    #expect(record.refused == [Refusal(path: "/h/dev/shop/node_modules", reason: "you worked in shop 1 min ago")])
}

@MainActor @Test func undoGoesThroughTheRemoversHistoryAndTellsClean() async throws {
    let remover = LoggingRemover()
    let removals = Removals()
    let deps = model(Source(two), remover, removals: removals)
    var changes = 0
    removals.onJournalChanged = { changes += 1 }
    await deps.load()
    deps.tickAll()
    await deps.confirm()
    #expect(changes == 1)
    #expect(deps.movedLine != nil && deps.canUndo)
    await deps.undo()
    #expect(remover.records.first?.undone == true)
    #expect(deps.undone?.restored.count == 2)
    #expect(deps.undoneLine == "Put back 2 folders" && !deps.canUndo)
    #expect(deps.restoreCommands.isEmpty)
    #expect(changes == 2)
    // History sees the same removal.
    let history = HistoryModel(services: .fakes(remover: remover), removals: Removals())
    await history.refresh()
    #expect(history.records.first?.undone == true)
}

// MARK: - The question listed some folders; the project changed while it was open

@MainActor @Test func aFolderTheProjectGainedWhileTheQuestionWasOpenStays() async throws {
    let remover = LoggingRemover()
    let source = Source(two)
    let deps = model(source, remover)
    await deps.load()
    deps.tickAll()
    let listed = deps.listed
    let grown = project("/h/dev/shop", folders: ["node_modules", "web/node_modules"], alone: 1_000, size: 4_000)
    source.set(report([grown, blog], freed: 5_000))
    await deps.refresh()
    #expect(deps.ticked.contains(grown.id) && deps.listed.count == 3, "still ticked, and it holds one more folder now")

    await deps.remove(listed)
    #expect(remover.executed.map { $0.items.map(\.path) } == [["/h/dev/shop/node_modules", "/h/dev/blog/node_modules"]])
    let record = try #require(deps.removed)
    #expect(record.refused.map(\.path) == ["/h/dev/shop/web/node_modules"], "and the result says it stayed")
    #expect(record.moved.map(\.bytes) == [500, 1_600], "half of the project went, so half of its bytes count")
}

@MainActor @Test func aListedFolderThatIsGoneOrNoLongerTickedIsSkippedAndNothingTakesItsPlace() async throws {
    let remover = LoggingRemover()
    let source = Source(two)
    let deps = model(source, remover)
    await deps.load()
    deps.tickAll()
    let listed = deps.listed
    // The shop moved its folder, and the blog is no longer ticked.
    source.set(report([project("/h/dev/shop", folders: ["web/node_modules"], alone: 300, size: 3_000), blog], freed: 1_900))
    await deps.refresh()
    deps.set(blog.id, ticked: false)

    await deps.remove(listed)
    #expect(remover.planned.isEmpty && remover.executed.isEmpty)
    let record = try #require(deps.removed)
    #expect(record.moved.isEmpty && Set(record.refused.map(\.path)) == listed)
    #expect(deps.movedLine == nil && !deps.canUndo && Set(deps.stayed.map(\.path)) == listed)
}

// MARK: - On disk: a temp home, its own Trash folder, the real remover

/// A fake home in the system temp folder with two projects. Removed when the test ends.
private final class Tree: @unchecked Sendable {
    let root = NSTemporaryDirectory() + "clm-deps-" + UUID().uuidString
    var home: String { root + "/home" }
    var trash: String { root + "/Trash" }
    let fm = FileManager.default

    init() {
        for name in ["shop", "blog"] {
            let dir = home + "/Developer/\(name)/node_modules/left-pad"
            try! fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try! Data("module.exports = 1".utf8).write(to: URL(fileURLWithPath: dir + "/index.js"))
            try! Data("{}".utf8).write(to: URL(fileURLWithPath: home + "/Developer/\(name)/package-lock.json"))
        }
    }
    deinit { try? fm.removeItem(atPath: root) }

    func remover() -> TrashRemover {
        let guardian = RemovalGuard(home: home, allowed: [], uid: getuid(), openFiles: { _ in OpenFiles(held: []) })
        return TrashRemover(guardian: guardian, mover: FolderTrash(folder: trash))
    }
    func folder(_ name: String) -> String { home + "/Developer/\(name)/node_modules" }
    func exists(_ path: String) -> Bool { fm.fileExists(atPath: path) }
}

@MainActor @Test func onDiskOnlyTheTickedFolderGoesToTheTrashAndUndoPutsItBack() async throws {
    let tree = Tree()
    let a = project(tree.home + "/Developer/shop", alone: 18, size: 18)
    let b = project(tree.home + "/Developer/blog", alone: 18, size: 18)
    let deps = model(Source(report([a, b], freed: 36)), tree.remover())
    await deps.load()

    // Looking moves nothing, and neither does the button with nothing ticked.
    await deps.confirm()
    #expect(tree.exists(tree.folder("shop")) && tree.exists(tree.folder("blog")))
    #expect(!tree.exists(tree.trash))

    deps.set(a.id, ticked: true)
    await deps.confirm()
    let record = try #require(deps.removed)
    #expect(record.moved.map(\.original) == [tree.folder("shop")])
    #expect(record.refused.isEmpty)
    #expect(!tree.exists(tree.folder("shop")))
    #expect(tree.exists(record.moved[0].trashed + "/left-pad/index.js"), "moved to the Trash, not deleted")
    #expect(tree.exists(tree.folder("blog") + "/left-pad/index.js"), "the unticked project is untouched")
    #expect(tree.exists(tree.home + "/Developer/shop/package-lock.json"), "only the dependency folder moved")

    await deps.undo()
    #expect(deps.undone?.restored == [tree.folder("shop")])
    #expect(tree.exists(tree.folder("shop") + "/left-pad/index.js"))
}

@MainActor @Test func onDiskAFolderThatIsGoneIsReportedNotSkippedSilently() async throws {
    let tree = Tree()
    let a = project(tree.home + "/Developer/shop", alone: 18, size: 18)
    let b = project(tree.home + "/Developer/blog", alone: 18, size: 18)
    let deps = model(Source(report([a, b], freed: 36)), tree.remover())
    await deps.load()
    deps.tickAll()
    try tree.fm.removeItem(atPath: tree.folder("blog"))
    await deps.confirm()
    let record = try #require(deps.removed)
    #expect(record.moved.map(\.original) == [tree.folder("shop")])
    #expect(record.refused.map(\.path) == [tree.folder("blog")])
}

// MARK: - Clean never takes these

@MainActor @Test func theOneClickPlanLeavesProjectDependenciesOut() async throws {
    // The scan may call a project's node_modules cold. Unless the project is old (OldProjects), Clean leaves it to
    // its own screen: here neither has a lockfile on disk.
    let found = Report(
        scannedAt: 0, seconds: 0,
        items: [cold("/h/cache", 100), cold("/h/dev/shop/node_modules", 3_000), cold("/h/dev/ml/.venv", 500)])
    let remover = LoggingRemover()
    let services = Services.fakes(scanner: FakeScanService(report: found), remover: remover, lastReport: found)
    let clean = CleanModel(
        services: services, removals: Removals(),
        settings: AppSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-deps"))!))
    await clean.showPrevious()
    #expect(clean.previousBytes == 100)
    await clean.scan()
    #expect(clean.plan?.items.map(\.path) == ["/h/cache"])
    #expect(clean.plan?.bytes == 100)
    #expect(clean.plan?.refused.allSatisfy { $0.reason.hasPrefix("project dependencies, taken only from an old project") } == true)
    #expect(clean.plan?.refused.count == 2)
    #expect(clean.oldProjects.isEmpty && clean.oldProjectsLine == nil)
    await clean.clean()
    #expect(remover.executed.map { $0.items.map(\.path) } == [["/h/cache"]])

    // Ticking on the dependencies screen changes nothing about Clean's plan.
    let app = layoutApp(.fakes(scanner: FakeScanService(report: found), remover: LoggingRemover()))
    await app.deps.load()
    app.deps.tickAll()
    await app.clean.scan()
    let offered = Set(Fakes.dependencies.projects.flatMap(\.folders))
    #expect(app.clean.plan?.items.contains { offered.contains($0.path) || $0.isProjectDependency } == false)
    #expect(app.clean.plan?.items.map(\.path) == ["/h/cache"])
}

@MainActor @Test func aCleanNeverMovesADependencyFolderEvenWhenAPlanHoldsOne() async {
    let remover = LoggingRemover()
    let services = Services.fakes(
        remover: remover, planClean: { _ in RemovalPlan(items: [cold("/h/dev/shop/node_modules", 3_000)], refused: []) })
    let clean = CleanModel(
        services: services, removals: Removals(),
        settings: AppSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-deps"))!))
    await clean.scan()
    #expect(clean.plan?.items.isEmpty == true)
    await clean.clean()
    #expect(remover.executed.isEmpty)
}

@Test func withoutAHandPickNoRemoverTakesTheItemsThisScreenBuilds() {
    let built = DependenciesModel.items(
        shown: two, fresh: two, ticked: [shop.id, blog.id], named: Set(two.projects.flatMap(\.folders)))
    #expect(built.refused.isEmpty)
    #expect(built.items.count == 2)
    #expect(built.items.allSatisfy { $0.tier == .review && !$0.oneClick })
    // The way Clean plans: no picks. The real remover lets none of them through.
    let tree = Tree()
    let items = [Item.picked(path: tree.folder("shop"), bytes: 18, name: "shop", reason: "unused project dependencies")]
    let plan = tree.remover().plan(items, maxTier: .idle, picked: [])
    #expect(plan.items.isEmpty)
    #expect(plan.refused.map(\.path) == [tree.folder("shop")])
    #expect(tree.exists(tree.folder("shop")))
}

// MARK: - Review fixes after the first version

@MainActor @Test func whenAnyProjectStaysTheJournalCountsEachMovedProjectAlone() async throws {
    // Everything going together frees more than the two alone (4 000 vs 1 900): the shared part is spread.
    let all = LoggingRemover()
    let together = model(Source(two), all)
    await together.load()
    together.tickAll()
    await together.confirm()
    #expect(try #require(together.removed).bytes == 4_000)

    // The shop stays behind: what it shared with the blog is not freed, so the blog counts its own 1 600.
    let remover = LoggingRemover()
    remover.refuse["/h/dev/shop/node_modules"] = "in use by node"
    let deps = model(Source(two), remover)
    await deps.load()
    deps.tickAll()
    await deps.confirm()
    let record = try #require(deps.removed)
    #expect(record.moved.map(\.original) == ["/h/dev/blog/node_modules"])
    #expect(record.moved.map(\.bytes) == [1_600])
    #expect(record.bytes == 1_600)
    // The remover writes its history from the items it is handed: they must carry the lower number already.
    #expect(remover.executed.last?.items.map(\.bytes) == [1_600])
    #expect(remover.records.last?.moved.map(\.bytes) == [1_600], "History and freed this week read this")
    #expect(remover.planned.last?.items.map(\.bytes).sorted() == [1_670, 2_330], "the plan was asked with the shared numbers")
}

@MainActor @Test func whenAProjectIsHeldBackAtThePressTheJournalOnDiskCountsTheMovedOneAlone() async throws {
    let tree = Tree()
    let a = project(tree.home + "/Developer/shop", alone: 300, size: 3_000)
    let b = project(tree.home + "/Developer/blog", alone: 1_600, size: 1_600)
    let remover = tree.remover()
    let deps = model(Source(report([a, b], freed: 4_000)), remover)
    await deps.load()
    deps.tickAll()
    // The shop's folder goes away before the press: the remover refuses it in its plan, the blog still moves.
    try tree.fm.moveItem(atPath: tree.folder("shop"), toPath: tree.root + "/elsewhere")
    await deps.confirm()
    let record = try #require(deps.removed)
    #expect(record.moved.map(\.original) == [tree.folder("blog")])
    #expect(record.refused.map(\.path) == [tree.folder("shop")])
    let written = try #require(remover.history().first)
    #expect(written.moved.map(\.bytes) == [1_600], "the journal on disk, which History reads")
    #expect(written.bytes == 1_600)

    // Refused before the remover is asked (a new check no longer offers the shop): the same lower number.
    let tree2 = Tree()
    let a2 = project(tree2.home + "/Developer/shop", alone: 300, size: 3_000)
    let b2 = project(tree2.home + "/Developer/blog", alone: 1_600, size: 1_600)
    let source = Source(report([a2, b2], freed: 4_000))
    let remover2 = tree2.remover()
    let deps2 = model(source, remover2)
    await deps2.load()
    deps2.tickAll()
    let skip = DependencySkip(path: tree2.folder("shop"), reason: "a process is running in the project")
    source.set(report([b2], skipped: [skip], freed: 1_600))
    await deps2.confirm()
    #expect(remover2.history().first?.moved.map(\.bytes) == [1_600])
}

@MainActor @Test func twoProjectsInOneFolderStayApartAndMoveAndUndoOnTheirOwn() async throws {
    let root = "/h/dev/api"
    let js = project(root, folders: ["node_modules"], alone: 400, size: 400)
    let py = project(root, folders: [".venv"], alone: 700, size: 700, manager: .uv, restore: "cd \(root) && uv sync")
    #expect(js.id != py.id, "root plus manager is the identity")
    let both = report([js, py], freed: 1_100)

    let source = Source(both)
    let remover = LoggingRemover()
    let deps = model(source, remover)
    await deps.load()
    #expect(deps.developerProjects.map(\.folders.count) == [2], "one project, two folders")
    deps.tickAll()
    #expect(deps.ticked.count == 2, "one folder, two projects, two ticks")
    deps.untickAll()

    deps.set(js.id, ticked: true)
    #expect(deps.ticked == [js.id], "ticking the npm project does not tick the python one")
    await deps.confirm()
    #expect(remover.executed.map { $0.items.map(\.path) } == [[root + "/node_modules"]])
    #expect(deps.restoreCommands == ["cd \(root) && npm ci"])
    await deps.undo()
    #expect(deps.undone?.restored == [root + "/node_modules"])
    #expect(deps.restoreCommands.isEmpty)

    await deps.reload()
    deps.set(py.id, ticked: true)
    await deps.confirm()
    #expect(remover.executed.map { $0.items.map(\.path) }.last == [root + "/.venv"])
    #expect(deps.restoreCommands == ["cd \(root) && uv sync"])
}

@MainActor @Test func anUndoThatPutsBackOnlySomeFoldersSaysPartlyAndKeepsTheRestOfTheInstallList() async throws {
    let source = Source(two)
    let remover = LoggingRemover()
    // Both folders are in the Trash, so the engine lists nothing; after the undo only blog is back.
    remover.afterExecute = { source.set(report([], freed: 0)) }
    remover.afterUndo = { source.set(report([blog], freed: 300)) }
    let deps = model(source, remover)
    await deps.load()
    deps.tickAll()
    await deps.confirm()
    #expect(deps.movedLine != nil)

    remover.failUndo["/h/dev/shop/node_modules"] = "something is there already"
    await deps.undo()
    #expect(deps.undone?.restored == ["/h/dev/blog/node_modules"])
    #expect(deps.undoneLine == "Partly put back" && deps.stayed.map(\.path) == ["/h/dev/shop/node_modules"])
    #expect(deps.restoreCommands == ["cd /h/dev/shop && npm ci"], "only what stayed in the Trash, though the engine drops it")
}

@MainActor @Test func aSecondRemovalNeedsNoRefreshAndAnEmptyOneKeepsTheUndo() async throws {
    let source = Source(two)
    let remover = LoggingRemover()
    let deps = model(source, remover)
    await deps.load()
    deps.set(blog.id, ticked: true)
    remover.afterExecute = { source.set(report([shop], freed: 300)) }
    await deps.confirm()
    #expect(deps.canUndo && deps.projects.map(\.id) == [shop.id])

    // The shop is worked on again while its question is open: nothing moves, and the blog can still come back.
    deps.set(shop.id, ticked: true)
    let listed = deps.listed
    source.set(report([], freed: 0))
    await deps.remove(listed)
    #expect(deps.movedLine == nil && Set(deps.stayed.map(\.path)) == listed && deps.canUndo)
    #expect(deps.restoreCommands == ["cd /h/dev/blog && npm ci"])

    source.set(report([shop], freed: 300))
    await deps.refresh()
    deps.set(shop.id, ticked: true)
    remover.afterExecute = { source.set(report([], freed: 0)) }
    await deps.confirm()
    #expect(remover.executed.count == 2 && deps.movedLine != nil)
    #expect(Set(deps.restoreCommands) == ["cd /h/dev/blog && npm ci", "cd /h/dev/shop && npm ci"], "both are in the Trash")
    await deps.undo()
    #expect(remover.records.map(\.undone) == [false, true], "Undo is about the newest removal")
    #expect(deps.restoreCommands == ["cd /h/dev/blog && npm ci"])
}

/// `remove()` and `undo()` re-read the group while still working, so the line on Clean follows the engine.
@MainActor @Test func theLineOnCleanFollowsTheEngineAfterARemovalAndAfterItsUndo() async {
    let source = Source(two)
    let remover = LoggingRemover()
    // What the engine reports once the blog's folder is in the Trash, and again once it is back.
    remover.afterExecute = { source.set(report([shop], freed: 300)) }
    remover.afterUndo = { source.set(two) }
    let deps = model(source, remover)
    await deps.load()
    #expect(deps.entryLine?.contains("4 KB") == true)

    deps.set(blog.id, ticked: true)
    await deps.confirm()
    let afterRemove = deps.entryLine
    #expect(deps.removed != nil, "the screen still shows what was removed")
    #expect(deps.restoreCommands == ["cd /h/dev/blog && npm ci"], "the engine no longer lists blog, its install command stays")
    await deps.undo()
    let afterUndo = deps.entryLine
    #expect(deps.undoneLine == "Put back 1 folder")
    #expect(deps.restoreCommands.isEmpty, "everything went back, nothing to install")

    #expect(afterRemove?.contains("300 bytes") == true)
    #expect(afterUndo?.contains("4 KB") == true)
}

@MainActor @Test func undoingADependencyRemovalDoesNotRaiseTheMenuBarNumber() async throws {
    let found = Report(scannedAt: 0, seconds: 0, items: [cold("/h/cache", 100)])
    let remover = LoggingRemover()
    let app = layoutApp(.fakes(scanner: FakeScanService(report: found), remover: remover, dependencies: { Source(two).read() }))
    app.keep.adopt(found)
    let before = try #require(app.keep.reclaimable)
    #expect(before == 100)

    await app.deps.load()
    app.deps.tickAll()
    await app.deps.confirm()
    #expect(remover.records.count == 1)
    #expect(app.clean.undoable?.id == remover.records.first?.id, "Clean offers Undo for it")
    #expect(app.keep.reclaimable == before, "moving them never lowered the number")

    await app.clean.undo()
    #expect(remover.records.first?.undone == true)
    #expect(app.keep.reclaimable == before, "putting them back does not raise it")
}

// MARK: - What the question says before the Trash

@MainActor @Test func theQuestionSaysHandChangesAreNotBroughtBackWhenTheyCouldNotBeSeen() async {
    let store = project("/h/dev/store", alone: 500, size: 500, manager: .pnpm, restore: "cd /h/dev/store && pnpm install --frozen-lockfile")
    let classic = project("/h/dev/classic", alone: 200, size: 200, manager: .yarn)
    let deps = model(Source(report([shop, store, classic], freed: 1_000)))
    await deps.load()
    let limit =
        "If you edited files inside these folders, those edits go to the Trash too. A reinstall won’t bring them back. "
        + "Undo and the Trash do, until the Trash is emptied."

    // npm alone: every file is dated by its install, so a hand change would have left the project out.
    deps.set(shop.id, ticked: true)
    #expect(!deps.confirmMessage.contains("changed by hand"))
    #expect(deps.confirmMessage.hasSuffix("each project’s command installs them again."))

    deps.set(store.id, ticked: true)
    #expect(deps.confirmMessage.hasSuffix("each project’s command installs them again. " + limit))
    deps.set(store.id, ticked: false)
    deps.set(classic.id, ticked: true)
    #expect(deps.confirmMessage.hasSuffix(limit))
}

// MARK: - Old projects in Clean

/// An old npm project on disk, all its work pushed (a fake `git` says so), its folder in the scan as cold.
@MainActor private struct OldProjectHome {
    // Not under NSTemporaryDirectory(): that is /var/folders, this account's temporary folder, with rules of its own.
    let root = "/private/tmp/clmfm-old-\(UUID().uuidString)"
    var project: String { root + "/code/shop" }
    var folder: String { project + "/node_modules" }

    init() throws {
        let fm = FileManager.default
        try fm.createDirectory(atPath: project + "/.git", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: folder + "/left-pad", withIntermediateDirectories: true)
        for f in ["package.json", "package-lock.json", "src.js"] { fm.createFile(atPath: project + "/" + f, contents: Data("{}".utf8)) }
        let old = Date(timeIntervalSinceNow: -400 * 86400)
        for f in ["package.json", "package-lock.json", "src.js"] {
            try fm.setAttributes([.modificationDate: old], ofItemAtPath: project + "/" + f)
        }
        fm.createFile(atPath: folder + "/left-pad/index.js", contents: Data("x".utf8))
        fm.createFile(atPath: folder + "/.package-lock.json", contents: Data())
        // Installed as long ago: a recent install would be use.
        for f in ["left-pad/index.js", ".package-lock.json"] {
            try fm.setAttributes([.modificationDate: old], ofItemAtPath: folder + "/" + f)
        }
    }

    func remove() { try? FileManager.default.removeItem(atPath: root) }

    /// `open` is what holds the project when Clean asks.
    func rule(open: @escaping @Sendable () -> [(path: String, by: String)] = { [] }) -> OldProjects {
        var rule = OldProjects()
        rule.home = root
        rule.open = open
        rule.runner = CommandRunner { argv, _ in
            let args = argv.filter { $0 != "--no-optional-locks" }.dropFirst(5)
            return CommandResult(status: 0, output: args.first == "remote" ? "origin\n" : "")
        }
        return rule
    }

    func services(_ remover: LoggingRemover, open: @escaping @Sendable () -> [(path: String, by: String)] = { [] }) -> Services {
        let found = Report(scannedAt: 0, seconds: 0, items: [cold("/h/cache", 100), cold(folder, 3_000)])
        var services = Services.fakes(scanner: FakeScanService(report: found), remover: remover, lastReport: found)
        services.oldProjects = rule(open: open)
        return services
    }
}

@MainActor @Test func anOldProjectsFoldersCountInCleansNumberOnALineOfTheirOwn() async throws {
    let home = try OldProjectHome()
    defer { home.remove() }
    let remover = LoggingRemover()
    let clean = CleanModel(
        services: home.services(remover), removals: Removals(),
        settings: AppSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-old"))!))
    await clean.scan()
    #expect(clean.plan?.items.map(\.path) == ["/h/cache", home.folder])
    #expect(clean.chosenBytes == 3_100)
    #expect(clean.oldProjects.map(\.name) == ["shop"])
    #expect(clean.oldProjectsLine?.contains(UInt64(3_000).bytesText) == true)
    // Unticked in Details: the line follows what Clean moves.
    clean.tick(clean.plan!.items.filter { $0.path == home.folder }, false)
    #expect(clean.oldProjectsLine == nil)
    clean.tick(clean.plan!.items.filter { $0.path == home.folder }, true)
    await clean.clean()
    #expect(remover.executed.map { $0.items.map(\.path) } == [["/h/cache", home.folder]])
}

/// Ruling 5 hides screens, never what Clean takes: with developer tools set to Never, the old project is still on its
/// line and in the plan, and Clean's number is the one Always gives. Only the AI Tools and Developer rows go.
@MainActor @Test func showDeveloperToolsNeverChangesWhatCleanTakes() async throws {
    let home = try OldProjectHome()
    defer { home.remove() }
    func app(_ mode: DeveloperMode) async -> AppModel {
        let settings = AppSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-mode"))!)
        settings.developerMode = mode
        let services = home.services(LoggingRemover())
        let app = AppModel(services: services, settings: settings, helper: .fakes(services: services))
        app.developerAtHome = false
        await app.clean.scan()
        return app
    }
    let never = await app(.never), always = await app(.always)
    #expect(never.clean.oldProjectsLine != nil, "the line is still offered")
    #expect(never.clean.oldProjectsLine == always.clean.oldProjectsLine)
    #expect(never.clean.chosenBytes == always.clean.chosenBytes && never.clean.chosenBytes == 3_100)
    #expect(never.clean.plan?.items.map(\.path) == always.clean.plan?.items.map(\.path))
    #expect(never.clean.plan?.items.map(\.path).contains(home.folder) == true)
    #expect(!never.besideClean.contains { $0.text == "What AI tools keep" }, "the AI Tools row is gone")
    #expect(always.besideClean.contains { $0.text == "What AI tools keep" })
    #expect(!never.besideClean.contains { $0.spot.place == .tab(.developer) })
}

@MainActor @Test func keepHidesAnOldProjectAndAProjectOpenedSinceTheScanStays() async throws {
    let home = try OldProjectHome()
    defer { home.remove() }
    // Keep: the Hidden list takes its folders, and Clean's plan and line drop them at once.
    let app = layoutApp(home.services(LoggingRemover()))
    await app.clean.scan()
    #expect(app.clean.oldProjects.count == 1)
    for folder in app.clean.oldProjects[0].folders { app.ignore.ignore(path: folder) }
    #expect(app.clean.plan?.items.map(\.path) == ["/h/cache"])
    #expect(app.clean.oldProjects.isEmpty && app.clean.oldProjectsLine == nil)

    // Opened in a terminal between the scan and the press: the rule is asked again, the folder stays and says so.
    let opened = Opened()
    let remover = LoggingRemover()
    let folder = home.project
    let clean = CleanModel(
        services: home.services(remover, open: { opened.now ? [(folder, "zsh")] : [] }), removals: Removals(),
        settings: AppSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-old"))!))
    await clean.scan()
    #expect(clean.oldProjects.count == 1)
    opened.now = true
    await clean.clean()
    #expect(remover.executed.map { $0.items.map(\.path) } == [["/h/cache"]])
    guard case .cleaned(let record) = clean.phase else { Issue.record("not cleaned"); return }
    #expect(record.refused.map(\.path).contains(home.folder))
}

private final class Opened: @unchecked Sendable { var now = false }

/// A warning shows once on the project only when every folder that can go carries it; otherwise each folder keeps its own.
@Test func aWarningIsSharedOnlyWhenEveryPickedFolderCarriesIt() {
    func folder(_ name: String, _ cautions: [String], _ choice: DeveloperFolder.Choice = .pick) -> DeveloperFolder {
        DeveloperFolder(id: name, isBuild: false, name: name, path: "/p/" + name, bytes: 1, choice: choice, cautions: cautions)
    }
    func project(_ folders: [DeveloperFolder]) -> DeveloperProject {
        DeveloperProject(root: "/p", name: "p", folders: folders, lastWorked: 0)
    }
    #expect(project([folder("a", ["edited"]), folder("b", ["edited"])]).sharedCautions == ["edited"])
    #expect(project([folder("a", ["edited"]), folder("b", [])]).sharedCautions.isEmpty)
    #expect(project([folder("a", ["edited"])]).sharedCautions.isEmpty)
    #expect(project([folder("a", ["edited"]), folder("b", ["edited"], .stays)]).sharedCautions.isEmpty)
}
