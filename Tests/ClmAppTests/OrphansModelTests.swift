// "Left behind by deleted apps": the screen's view model against fakes, and against the real remover on a
// temp fixture tree with its own Trash folder. Nothing here reaches the real home, Trash or `pkgutil`.
import Darwin
import Foundation
import Testing
import Uninstall

@testable import CleanExec
@testable import CleanKit
@testable import ClmApp

private func left(_ path: String, _ bytes: UInt64, ticked: Bool) -> Leftover {
    Leftover(
        path: path, bytes: bytes, confidence: ticked ? .likely : .possible, reason: "named after an app that is gone", preselected: ticked)
}

private let sample = OrphanReport(
    groups: [
        OrphanGroup(
            identifier: "com.gone.player", name: "Player",
            items: [
                left("/h/Library/Containers/com.gone.player", 2_000_000, ticked: true),
                left("/h/Library/Application Support/com.gone.player", 500_000, ticked: false),
            ],
            kept: [Refusal(path: "/Library/Application Support/com.gone.player", reason: "needs an admin password")]),
        OrphanGroup(
            identifier: "org.old.notes", name: "Notes", items: [left("/h/Library/Caches/org.old.notes", 300_000, ticked: false)], kept: []),
    ])

/// The engine's answer, which a test can change between the screen's read and the button's check.
private final class Source: @unchecked Sendable {
    private let lock = NSLock()
    private var value: OrphanReport
    init(_ value: OrphanReport) { self.value = value }
    func set(_ next: OrphanReport) { lock.withLock { value = next } }
    func read() -> OrphanReport { lock.withLock { value } }
}

/// A remover that records what it was asked to plan and move.
private final class Recorder: Remover, @unchecked Sendable {
    let lock = NSLock()
    var planned: [(items: [Item], maxTier: Tier, picked: Set<String>)] = []
    var executed: [RemovalPlan] = []

    func plan(_ items: [Item], maxTier: Tier, picked: Set<String>) -> RemovalPlan {
        lock.withLock { planned.append((items, maxTier, picked)) }
        return RemovalPlan(items: items, refused: [])
    }
    func execute(_ plan: RemovalPlan) async throws -> RemovalRecord {
        lock.withLock { executed.append(plan) }
        return RemovalRecord(
            id: "r1", date: Date(), moved: plan.items.map { MovedItem(original: $0.path, trashed: "/trash" + $0.path, bytes: $0.bytes) },
            refused: plan.refused)
    }
    func undo(_ recordID: String) async throws -> UndoResult { UndoResult(restored: executed.last?.items.map(\.path) ?? [], failed: []) }
    func history() -> [RemovalRecord] { [] }
}

@MainActor @Test func theLineOnCleanCountsWhatIsOfferedAndOnlyStrongProofIsTicked() async {
    let model = OrphansModel(services: .fakes(orphans: { sample }), removals: Removals())
    #expect(model.entryLine == nil, "nothing is said before it is read")
    await model.load()
    #expect(model.entryLine == "Left behind by deleted apps: 3 items, 2.8 MB")
    #expect(model.ticked == ["/h/Library/Containers/com.gone.player"])
    #expect(model.groups.map(\.name) == ["Player", "Notes"])

    // What stays is never ticked, whoever asks.
    model.set("/Library/Application Support/com.gone.player", ticked: true)
    model.set("/somewhere/else", ticked: true)
    #expect(model.ticked == ["/h/Library/Containers/com.gone.player"])
    model.set("/h/Library/Caches/org.old.notes", ticked: true)
    #expect(model.tickedBytes == 2_300_000)
    model.set("/h/Library/Containers/com.gone.player", ticked: false)
    #expect(model.ticked == ["/h/Library/Caches/org.old.notes"])
}

@MainActor @Test func nothingOfferedMeansNoLineOnClean() async {
    let onlyKept = OrphanReport(
        groups: [OrphanGroup(identifier: "com.a.b", name: "B", items: [], kept: [Refusal(path: "/x", reason: "in use")])])
    let model = OrphansModel(services: .fakes(orphans: { onlyKept }), removals: Removals())
    await model.load()
    #expect(model.entryLine == nil)
    #expect(model.ticked.isEmpty)
    #expect(!model.hasOffers && model.emptyLine == "Nothing here can be moved right now.")
}

@MainActor @Test func whatStaysIsNotListedAndUnreadFoldersAreOneLine() async {
    var report = sample
    report.groups.append(
        OrphanGroup(
            identifier: "com.kept.only", name: "Only", items: [],
            kept: [Refusal(path: "/x", reason: "could not be read (grant Full Disk Access to check)")]))
    let found = report
    let model = OrphansModel(services: .fakes(orphans: { found }), removals: Removals())
    await model.load()
    #expect(model.shownGroups.map(\.name) == ["Player", "Notes"])
    #expect(model.accessNote?.contains("Full Disk Access") == true)

    let readable = OrphansModel(services: .fakes(orphans: { sample }), removals: Removals())
    await readable.load()
    #expect(readable.accessNote == nil)
}

@Test func oneAppUnderSeveralIdentifiersIsOneRowButAMakerAloneIsNot() {
    func group(_ id: String, _ name: String, _ bytes: UInt64) -> OrphanGroup {
        OrphanGroup(identifier: id, name: name, items: [left("/h/Library/Caches/" + id, bytes, ticked: false)], kept: [])
    }
    let rows = OrphansModel.merged([
        group("io.github.one", "One", 30), group("io.github.two", "Two", 25),
        group("ai.perplexity.app", "Perplexity", 20), group("ai.perplexity.mac", "Perplexity", 10), group("ai.perplexity", "Perplexity", 5),
        group("com.other.perplexity", "Perplexity", 5),
    ])
    #expect(rows.map(\.identifier) == ["ai.perplexity.app", "io.github.one", "io.github.two", "com.other.perplexity"])
    #expect(rows[0].items.count == 3 && rows[0].bytes == 35)
}

@MainActor @Test func theQuestionNamesEveryTickedItemUnderItsAppWhateverTheSearch() async {
    let model = OrphansModel(services: .fakes(orphans: { sample }), removals: Removals())
    await model.load()
    model.set("/h/Library/Caches/org.old.notes", ticked: true)
    model.search = "player"
    #expect(Set(model.questionRows.map(\.path)) == model.ticked)
    #expect(model.questionRows.map { $0.owner?.name } == ["Player", "Notes"])
}

@MainActor @Test func theQuestionSaysWhatIsOnlyAGuessAndOpensRowsWithAWarning() async {
    func weak(_ id: String, _ reason: String) -> OrphanGroup {
        let item = Leftover(path: "/h/" + id, bytes: 1, confidence: .possible, reason: reason, preselected: false)
        return OrphanGroup(identifier: id, name: id, items: [item], kept: [])
    }
    let report = OrphanReport(
        groups: sample.groups + [
            weak("com.a.guess", "its name is the only proof, so not selected"), weak("com.a.disk", "holds a virtual machine disk"),
        ])
    let model = OrphansModel(services: .fakes(orphans: { report }), removals: Removals())
    await model.load()
    #expect(!model.confirmMessage.contains("name only"))
    model.set("/h/com.a.guess", ticked: true)
    model.set("/h/com.a.disk", ticked: true)
    #expect(model.confirmMessage.contains("Matched by name only: 1 item."))
    let question = ListedQuestion(title: "", message: "", rows: model.questionRows, button: "Move")
    #expect(question.startsOpen == ["com.a.disk"])
}

@Test func aReasonDoesNotSayNotSelectedOnARowThatCanBeSelected() {
    let item = Leftover(
        path: "/x", bytes: 1, confidence: .possible, reason: "its name is the only proof, so not selected", preselected: false)
    #expect(OrphansModel.note(item) == "Its name is the only proof")
}

@MainActor @Test func theButtonMovesOnlyTickedItemsAsHandPicksNeverAsCleanItems() async throws {
    let recorder = Recorder()
    let model = OrphansModel(services: .fakes(remover: recorder, orphans: { sample }), removals: Removals())
    await model.load()
    await model.remove(model.ticked)

    let plan = try #require(recorder.planned.last)
    #expect(plan.items.map(\.path) == ["/h/Library/Containers/com.gone.player"])
    #expect(plan.picked == Set(plan.items.map(\.path)))
    // Tier `review`: the one-click Clean can never take one of these, whatever plan it makes.
    #expect(plan.items.allSatisfy { $0.tier == .review && !$0.tier.autoCleanable && !$0.oneClick })
    #expect(plan.maxTier <= .idle)
    #expect(model.removed?.moved.map(\.original) == ["/h/Library/Containers/com.gone.player"])
    #expect(model.movedLine == "Moved 2.0 MB to the Trash" && model.stayed.isEmpty)
    #expect(model.hasOffers && model.canUndo, "the list stays, with Undo")

    // The next pick moves without a refresh in between, and Undo is then about that one.
    model.set("/h/Library/Caches/org.old.notes", ticked: true)
    await model.undo()
    #expect(model.undoneLine == "Put back 1 item" && !model.canUndo)
    await model.remove(["/h/Library/Caches/org.old.notes"])
    #expect(model.removed?.moved.map(\.original) == ["/h/Library/Caches/org.old.notes"])
    #expect(model.undone == nil && model.canUndo)
}

@MainActor @Test func anItemThatStoppedBeingAnOrphanSinceItWasListedDoesNotMove() async throws {
    let source = Source(sample)
    let recorder = Recorder()
    let model = OrphansModel(services: .fakes(remover: recorder, orphans: { source.read() }), removals: Removals())
    await model.load()
    model.set("/h/Library/Caches/org.old.notes", ticked: true)

    // Between the list and the press: the player's app is running again, and Notes was reinstalled.
    var changed = sample
    changed.groups[0].kept.append(Refusal(path: changed.groups[0].items[0].path, reason: "an app with this identifier is running"))
    changed.groups[0].items.removeFirst()
    changed.groups.remove(at: 1)
    source.set(changed)
    await model.remove(model.ticked)

    #expect(recorder.executed.isEmpty && recorder.planned.isEmpty, "nothing was handed to the remover")
    let record = try #require(model.removed)
    #expect(record.moved.isEmpty)
    #expect(record.refused.first { $0.path.hasSuffix("Containers/com.gone.player") }?.reason == "an app with this identifier is running")
    #expect(record.refused.first { $0.path.hasSuffix("org.old.notes") }?.reason.contains("no longer") == true)
    #expect(model.movedLine == nil && !model.canUndo)
    #expect(model.stayed.count == 2 && model.stayedTitle == "Left alone")
}

@MainActor @Test func aRemovalThatMovesNothingKeepsTheUndoOfTheOneBefore() async throws {
    let source = Source(sample)
    let model = OrphansModel(services: .fakes(remover: Recorder(), orphans: { source.read() }), removals: Removals())
    await model.load()
    await model.remove(model.ticked)
    model.set("/h/Library/Caches/org.old.notes", ticked: true)
    // Notes was reinstalled while the question was open.
    var changed = sample
    changed.groups.remove(at: 1)
    source.set(changed)
    await model.remove(["/h/Library/Caches/org.old.notes"])
    #expect(model.movedLine == nil && model.stayed.map(\.path) == ["/h/Library/Caches/org.old.notes"])
    #expect(model.canUndo)
    await model.undo()
    #expect(model.undone?.restored == ["/h/Library/Containers/com.gone.player"])
    #expect(model.stayed.isEmpty && !model.canUndo)
}

@MainActor @Test func aFolderTheListGainedWhileTheQuestionWasOpenStays() async throws {
    let source = Source(sample)
    let recorder = Recorder()
    let model = OrphansModel(services: .fakes(remover: recorder, orphans: { source.read() }), removals: Removals())
    await model.load()
    let listed = model.ticked
    // A fresh look selects what has strong proof by itself: here one folder the question never listed.
    var grown = sample
    grown.groups[0].items.append(left("/h/Library/Caches/com.gone.player", 900_000, ticked: true))
    source.set(grown)
    await model.reload()
    #expect(model.ticked.count == 2)

    await model.remove(listed)
    #expect(recorder.executed.map { $0.items.map(\.path) } == [["/h/Library/Containers/com.gone.player"]])
    #expect(model.removed?.moved.map(\.original) == ["/h/Library/Containers/com.gone.player"])
}

@MainActor @Test func aListedItemThatIsNoLongerTickedStays() async throws {
    let recorder = Recorder()
    let model = OrphansModel(services: .fakes(remover: recorder, orphans: { sample }), removals: Removals())
    await model.load()
    model.set("/h/Library/Caches/org.old.notes", ticked: true)
    let listed = model.ticked
    model.set("/h/Library/Caches/org.old.notes", ticked: false)
    await model.remove(listed)
    #expect(recorder.executed.map { $0.items.map(\.path) } == [["/h/Library/Containers/com.gone.player"]])
    #expect(model.removed?.refused.map(\.path) == ["/h/Library/Caches/org.old.notes"])
}

@MainActor @Test func withNothingTickedTheButtonDoesNothing() async {
    let recorder = Recorder()
    let model = OrphansModel(services: .fakes(remover: recorder, orphans: { sample }), removals: Removals())
    await model.load()
    model.set("/h/Library/Containers/com.gone.player", ticked: false)
    await model.remove(model.ticked)
    #expect(recorder.planned.isEmpty && model.removed == nil)
}

/// A fake Mac in the system temp folder with leftovers of an app that is gone, and a Trash folder of its own.
private final class OrphanMac: @unchecked Sendable {
    let root = NSTemporaryDirectory() + "clm-orphans-" + UUID().uuidString
    let fm = FileManager.default
    var home: String { root + "/home" }
    var trash: String { root + "/Trash" }
    var container: String { home + "/Library/Containers/com.gone.player" }
    var support: String { home + "/Library/Application Support/com.gone.player" }
    var system: String { root + "/Library/Application Support/com.gone.player" }
    var env: UninstallEnvironment {
        var e = UninstallEnvironment.fixture(root: root)
        // A real process list is never empty; an empty one means it could not be read, and then nothing is offered.
        e.runningPaths = { ["/sbin/launchd"] }
        return e
    }

    init() throws {
        for (path, bytes) in [(container + "/Data/Library/cache.db", 6000), (support + "/state.json", 800), (system + "/shared.dat", 50)] {
            try fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            fm.createFile(atPath: path, contents: Data(repeating: 7, count: bytes))
        }
    }
    deinit { try? fm.removeItem(atPath: root) }

    var services: Services {
        let guardian = RemovalGuard(home: home, allowed: [root + "/Applications"], uid: getuid(), openFiles: { _ in OpenFiles(held: []) })
        let clean = TrashRemover(guardian: guardian, mover: FolderTrash(folder: trash))
        let wired = Services.removers(clean: clean, sandboxed: false, home: home, env: env, mover: FolderTrash(folder: trash))
        let env = env
        var services = Services.fakes(remover: wired.clean, orphans: { await LeftoverUninstaller(env: env).orphanReport() })
        services.uninstallRemover = UninstallRemover(inner: clean, caskrooms: env.caskrooms)
        return services
    }

    func onDisk(_ path: String) -> Bool { lstatOf(path) != nil }
}

@MainActor @Test func tickedLeftoversGoToTheTrashAndUndoPutsThemBack() async throws {
    let mac = try OrphanMac()
    let model = OrphansModel(services: mac.services, removals: Removals())
    await model.load()
    #expect(model.ticked == [mac.container], "only the container is strong proof")
    #expect(model.groups.first?.kept.map(\.path) == [mac.system], "outside the home it stays, and says why")
    model.set(mac.support, ticked: true)
    model.set(mac.system, ticked: true)
    #expect(!model.ticked.contains(mac.system))

    await model.remove(model.ticked)
    #expect(model.failure == nil)
    let record = try #require(model.removed)
    #expect(record.moved.map(\.original).sorted() == [mac.support, mac.container].sorted())
    #expect(!mac.onDisk(mac.container) && !mac.onDisk(mac.support))
    #expect(mac.onDisk(mac.system), "never touched")
    for moved in record.moved { #expect(mac.onDisk(moved.trashed), "in the Trash, not deleted") }
    // The shared Library folders themselves stay.
    #expect(mac.onDisk(mac.home + "/Library/Containers") && mac.onDisk(mac.home + "/Library/Application Support"))

    await model.undo()
    #expect(model.undone?.failed.isEmpty == true)
    #expect(mac.onDisk(mac.container + "/Data/Library/cache.db") && mac.onDisk(mac.support + "/state.json"))
}

/// Ignored while the list was on screen: the ignore list is read again at the press.
@MainActor @Test func aLeftoverThatHoldsSomethingIgnoredStays() async throws {
    let mac = try OrphanMac()
    var services = mac.services
    let ignore = MemoryIgnoreStore()
    services.ignore = ignore
    let model = OrphansModel(services: services, removals: Removals())
    await model.load()
    model.set(mac.support, ticked: true)
    try ignore.add(mac.support + "/state.json")
    await model.remove(model.ticked)
    let record = try #require(model.removed)
    #expect(record.moved.map(\.original) == [mac.container] && mac.onDisk(mac.support + "/state.json"))
    #expect(record.refused.contains { $0.path == mac.support && $0.reason.contains("which you chose to hide") })
    // The list read after it offers it no more: it is named with what stays, so no question can hold it.
    #expect(!model.groups.flatMap(\.items).contains { $0.path == mac.support })
    #expect(model.groups.flatMap(\.kept).contains { $0.path == mac.support && $0.reason.contains("which you chose to hide") })
    model.set(mac.support, ticked: true)
    #expect(!model.ticked.contains(mac.support))
}

/// An ignored rule is on the list by its name only; what it covers is looked up at the press.
@MainActor @Test func aLeftoverAnIgnoredRuleCoversStays() async throws {
    let mac = try OrphanMac()
    let folder = URL(fileURLWithPath: mac.home + "/rules")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let rule = """
        [[rule]]
        id = "state"
        name = "State"
        bucket = "caches"
        kind = "path"
        paths = ["\(mac.support)/state.json"]
        cost = "redownload"
        """
    try Data(rule.utf8).write(to: folder.appendingPathComponent("test.toml"))
    var services = mac.services
    let ignore = MemoryIgnoreStore()
    services.ignore = ignore
    services.catalog = Catalog.load(from: folder)
    let model = OrphansModel(services: services, removals: Removals())
    await model.load()
    model.set(mac.support, ticked: true)
    try ignore.add("state")
    await model.remove(model.ticked)
    let record = try #require(model.removed)
    #expect(record.moved.map(\.original) == [mac.container] && mac.onDisk(mac.support + "/state.json"))
    #expect(record.refused.contains { $0.path == mac.support && $0.reason.contains("which you chose to hide") })
    // The list read after it offers it no more: it is named with what stays, so no question can hold it.
    #expect(!model.groups.flatMap(\.items).contains { $0.path == mac.support })
    #expect(model.groups.flatMap(\.kept).contains { $0.path == mac.support && $0.reason.contains("which you chose to hide") })
    model.set(mac.support, ticked: true)
    #expect(!model.ticked.contains(mac.support))
}

@Test func aRawMacOSErrorNeverReachesTheScreen() {
    let raw = "could not move to the Trash: Error Domain=NSCocoaErrorDomain Code=513 \"no permission\" UserInfo={}"
    #expect(Refusal(path: "/x", reason: raw).plainReason == "macOS did not allow it. Turning on Full Disk Access may help.")
    let other = "could not move to the Trash: Error Domain=NSPOSIXErrorDomain Code=5 \"io\""
    #expect(Refusal(path: "/x", reason: other).plainReason == "macOS could not move it to the Trash.")
    #expect(Refusal(path: "/x", reason: "in use").plainReason == "in use")
    #expect([Refusal(path: "/x/one", reason: "")].stayedLine == "one was left alone.")
    #expect([Refusal(path: "/x/one", reason: ""), Refusal(path: "/x/two", reason: "")].stayedLine == "one and two were left alone.")
}
