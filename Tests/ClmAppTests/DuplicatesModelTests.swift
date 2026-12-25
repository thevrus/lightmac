// Duplicate files: the page's model against fakes, and against the real remover on a temp fixture home with its own
// Trash folder. Nothing here reaches the real home or the real Trash.
import Darwin
import Foundation
import Testing

@testable import CleanExec
@testable import CleanKit
@testable import ClmApp

@MainActor private func settings(asked: Bool) -> AppSettings {
    let s = AppSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-dupes"))!)
    s.duplicatesAsked = asked
    return s
}

/// A home in a temp folder with a numbered copy in Downloads and a copy in Documents.
private final class DupeMac {
    let root: String
    var home: String { root + "/home" }
    var trash: String { home + "/.Trash" }

    init() throws {
        let base = NSTemporaryDirectory() + "clmfm-dupes-model-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true)
        root = String(cString: realpath(base, nil))
        let old = Date().addingTimeInterval(-30 * 86400)
        for (rel, days) in [("Downloads/report.pdf", 30.0), ("Downloads/report 1.pdf", 20.0), ("Documents/report copy.pdf", 10.0)] {
            let path = home + "/" + rel
            try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            // 1 MB each: two extra copies clear the page's floor, so the file gets a row.
            try Data(repeating: 9, count: 1_000_000).write(to: URL(fileURLWithPath: path))
            try FileManager.default.setAttributes([.modificationDate: old.addingTimeInterval(-days * 86400)], ofItemAtPath: path)
        }
        try FileManager.default.createDirectory(atPath: home + "/Desktop", withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: trash, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(atPath: root) }

    var services: Services {
        let guardian = RemovalGuard(home: home, allowed: [], uid: getuid(), openFiles: { _ in OpenFiles(held: []) })
        var services = Services.fakes(remover: TrashRemover(guardian: guardian, mover: FolderTrash(folder: trash)))
        let home = home
        services.duplicates = { added, stop in DuplicateFinder(home: home, added: added).find(stop: stop) }
        services.duplicateRecheck = { DuplicateFinder.recheck($0, keep: $1) }
        return services
    }

    func onDisk(_ rel: String) -> Bool { lstatOf(home + "/" + rel) != nil }
}

@MainActor @Test func asksOnceBeforeTheFirstLook() async {
    let s = settings(asked: false)
    let model = DuplicatesModel(services: .fakes, removals: Removals(), settings: s)
    await model.load()
    #expect(model.phase == .asking, "nothing is read before the user agrees")
    #expect(await model.forAsk() == nil)
    await model.agree()
    #expect(model.phase == .loaded)
    #expect(s.duplicatesAsked)
    #expect(DuplicatesModel(services: .fakes, removals: Removals(), settings: s).phase == .idle, "asked once for good")
}

@MainActor @Test func onlyNumberedCopiesInDownloadsStartSelected() async {
    let model = DuplicatesModel(services: .fakes, removals: Removals(), settings: settings(asked: true))
    await model.load()
    let ticked = Set(FakeDuplicates.report.ticked.map(\.path))
    #expect(model.ticked == ticked)
    #expect(model.ticked.allSatisfy { $0.contains("/Downloads/") && DuplicateFinder.hasCopySuffix($0) })
    // The copy that stays and a copy LightMac will not move cannot be selected.
    for g in model.groups { model.set(g.keep, ticked: true) }
    let documents = model.groups.flatMap(\.files).first { $0.stays != nil }!
    model.set(documents.path, ticked: true)
    #expect(model.ticked == ticked)
}

@MainActor private func model(with report: DuplicateReport) async -> DuplicatesModel {
    var services = Services.fakes
    services.duplicates = { _, _ in report }
    let model = DuplicatesModel(services: services, removals: Removals(), settings: settings(asked: true))
    await model.load()
    return model
}

/// The fake list plus one tiny file saved twice in Downloads, its numbered copy selected by the finder.
private var withTiny: DuplicateReport {
    var r = FakeDuplicates.report
    let home = Paths.home
    r.groups.append(
        DuplicateGroup(
            keep: home + "/Downloads/note.txt", why: "its name has no copy number",
            files: [
                DuplicateFile(
                    path: home + "/Downloads/note.txt", bytes: 4096, onDisk: 4096, modified: 1, keep: true, ticked: false, stays: nil),
                DuplicateFile(
                    path: home + "/Downloads/note 1.txt", bytes: 4096, onDisk: 4096, modified: 2, keep: false, ticked: true, stays: nil),
            ]))
    return r
}

@MainActor @Test func smallDuplicatesAreHiddenCountedAndNeverSelectedOrMoved() async {
    let model = await model(with: withTiny)
    let tiny = Paths.home + "/Downloads/note 1.txt"
    #expect(model.groups.count == FakeDuplicates.report.groups.count)
    #expect(model.hiddenLine == "1 small duplicate hidden")
    #expect(!model.ticked.contains(tiny), "a hidden copy never starts selected")
    model.tickAll()
    model.set(tiny, ticked: true)
    #expect(!model.ticked.contains(tiny), "nor can it be selected")
    #expect(!model.deckCards.map(\.path).contains(tiny))
    #expect(model.extra == FakeDuplicates.report.extra, "the headline counts only what is shown")
}

@MainActor @Test func nothingWorthRemovingIsACalmLineNotAList() async {
    var r = withTiny
    r.groups = [r.groups.last!]
    let model = await model(with: r)
    #expect(model.groups.isEmpty && model.headline == "No duplicates worth removing")
    #expect(model.hiddenLine == "1 small duplicate hidden")
    #expect(model.ticked.isEmpty && model.entryLine == "Duplicate files")
}

@MainActor @Test func oneCheckboxPerFileTakesItsMovableCopiesOnly() async {
    let model = await model(with: FakeDuplicates.report)
    let tax = model.groups.first { $0.files.contains { $0.stays != nil } }!
    #expect(model.tickedCount(tax) == 0)
    model.set(group: tax, ticked: true)
    #expect(model.tickedCount(tax) == DuplicatesModel.movable(tax).count && DuplicatesModel.movable(tax).count == 1)
    #expect(!model.ticked.contains(tax.keep) && !tax.files.contains { $0.stays != nil && model.ticked.contains($0.path) })
    model.set(group: tax, ticked: false)
    #expect(model.tickedCount(tax) == 0)
}

@Test func rowsReadAsPeopleNameThings() {
    func group(_ keep: String, stays: String? = nil) -> DuplicateGroup {
        let f = { (p: String, k: Bool) in
            DuplicateFile(path: p, bytes: 28, onDisk: 4096, modified: 0, keep: k, ticked: false, stays: k ? nil : stays)
        }
        return DuplicateGroup(keep: keep, why: "it is the oldest copy", files: [f(keep, true), f(keep + "x", false), f(keep + "y", false)])
    }
    let home = Paths.home
    #expect(DuplicatesModel.title(group(home + "/Documents/ipc/downlink/0000000179191387451 6.msg")) == "downlink")
    #expect(DuplicatesModel.title(group(home + "/Downloads/3F2504E0-4F89-11D3-9A0C-0305E82C3301.json")) == "Downloads")
    #expect(DuplicatesModel.title(group(home + "/Downloads/Tax return 2025.pdf")) == "Tax return 2025.pdf")
    #expect(DuplicatesModel.title(group(home + "/Desktop/IMG_1234.jpg")) == "IMG_1234.jpg")
    #expect(DuplicatesModel.detail(group(home + "/Downloads/a.pdf")) == "3 identical copies \u{00B7} 8 KB extra")
    #expect(DuplicatesModel.short(home + "/Documents/ipc/downlink/a.msg") == "~/Documents/\u{2026}/downlink/a.msg")
    #expect(DuplicatesModel.short(home + "/Downloads/a.pdf") == "~/Downloads/a.pdf")
    let docs = group(
        home + "/Documents/a.pdf", stays: "LightMac never moves files out of Documents. Show it in Finder to remove it yourself")
    #expect(DuplicatesModel.leftToYou(docs) == "In Documents: LightMac leaves these to you", "said once, short")
    #expect(DuplicatesModel.leftToYou(group(home + "/Downloads/a.pdf")) == nil)
}

@MainActor @Test func theBarCountsWhatTheButtonMoves() async {
    let model = await model(with: FakeDuplicates.report)
    #expect(model.ticked.count == 3)
    #expect(model.buttonTitle == "Move to Trash\u{2026}")
    #expect(model.totalLine.hasPrefix("3 copies \u{00B7} "))
    #expect(model.confirmTitle == "Move 3 copies to the Trash?")
}

@Test func itemsRefuseKeeperStaysUntickedAndRecheck() {
    let report = FakeDuplicates.report
    let files = report.groups.flatMap(\.files)
    let keep = files.first(where: \.keep)!.path
    let stays = files.first { $0.stays != nil }!.path
    let ticked = Set(report.ticked.map(\.path))
    let first = ticked.sorted()[0]
    let named = ticked.union([keep, stays, "/elsewhere"])
    let (items, refused) = DuplicatesModel.items(report, ticked: ticked, named: named) { f, _ in f.path == first ? "changed" : nil }
    #expect(Set(items.map(\.path)) == ticked.subtracting([first]))
    #expect(items.allSatisfy { $0.tier == .review && $0.measure.newest > 0 }, "a hand pick, never a one-click tier")
    #expect(Set(refused.map(\.path)) == [first, keep, stays, "/elsewhere"])
}

@MainActor @Test func selectedCopyGoesToTheTrashAndUndoPutsItBack() async throws {
    let mac = try DupeMac()
    let model = DuplicatesModel(services: mac.services, removals: Removals(), settings: settings(asked: true))
    await model.load()
    #expect(model.ticked == [mac.home + "/Downloads/report 1.pdf"])
    await model.remove(model.ticked.union([mac.home + "/Documents/report copy.pdf"]))
    let record = try #require(model.removed)
    #expect(record.moved.map(\.original) == [mac.home + "/Downloads/report 1.pdf"])
    #expect(!mac.onDisk("Downloads/report 1.pdf"))
    #expect(mac.onDisk("Downloads/report.pdf") && mac.onDisk("Documents/report copy.pdf"), "the kept copy and Documents stay")
    for moved in record.moved { #expect(lstatOf(moved.trashed) != nil, "in the Trash, not deleted") }
    #expect(!model.groups.flatMap(\.files).contains { $0.path == mac.home + "/Downloads/report 1.pdf" }, "off the list, with no new look")
    #expect(model.movedLine != nil && model.canUndo)

    // A later press that moves nothing leaves that Undo standing.
    await model.remove([mac.home + "/Documents/report copy.pdf"])
    #expect(model.movedLine == nil && model.stayed.count == 1 && model.canUndo)
    await model.undo()
    #expect(model.undone?.failed.isEmpty == true)
    #expect(model.undoneLine == "Put back 1 item" && !model.canUndo && model.stayed.isEmpty)
    #expect(model.groups.flatMap(\.files).contains { $0.path == mac.home + "/Downloads/report 1.pdf" }, "back on the list")
    #expect(mac.onDisk("Downloads/report 1.pdf"))
}

@MainActor @Test func aChangedKeeperStopsTheMove() async throws {
    let mac = try DupeMac()
    let model = DuplicatesModel(services: mac.services, removals: Removals(), settings: settings(asked: true))
    await model.load()
    try Data(repeating: 1, count: 40_000).write(to: URL(fileURLWithPath: mac.home + "/Downloads/report.pdf"))
    await model.remove(model.ticked)
    #expect(model.removed?.moved.isEmpty == true)
    #expect(model.movedLine == nil && !model.canUndo && model.stayed.count == 1, "the list stays and says what did not move")
    #expect(mac.onDisk("Downloads/report 1.pdf"))
}

// MARK: Choosing which copy stays

/// Does something to the disk between the check and the move, then plans as the real remover does.
private struct Meddling: Remover {
    var real: any Remover
    var meddle: @Sendable () -> Void
    func plan(_ items: [Item], maxTier: Tier, picked: Set<String>) -> RemovalPlan {
        defer { meddle() }
        return real.plan(items, maxTier: maxTier, picked: picked)
    }
    func execute(_ plan: RemovalPlan) async throws -> RemovalRecord { try await real.execute(plan) }
    func undo(_ recordID: String) async throws -> UndoResult { try await real.undo(recordID) }
    func history() -> [RemovalRecord] { real.history() }
    var trashFolders: [String] { real.trashFolders }
}

@MainActor private func listed(_ report: DuplicateReport) async -> DuplicatesModel { await model(with: report) }
@MainActor private func opened(_ mac: DupeMac) async -> DuplicatesModel { await model(on: mac) }

@MainActor private func model(on mac: DupeMac, _ services: Services? = nil) async -> DuplicatesModel {
    let model = DuplicatesModel(
        services: services ?? mac.services, removals: Removals(), settings: settings(asked: true), home: mac.home)
    await model.load()
    return model
}

/// Exactly one copy of every file stays, it is the one the group names, and it is never selected.
@MainActor private func oneStays(_ model: DuplicatesModel) -> Bool {
    model.groups.allSatisfy { g in
        g.files.filter(\.keep).map(\.path) == [g.keep] && !model.ticked.contains(g.keep)
            && g.files.allSatisfy { $0.stays == nil || !model.ticked.contains($0.path) }
    }
}

@MainActor @Test func choosingNothingOrTheSameCopyIsTheAutomaticChoice() async throws {
    let mac = try DupeMac()
    let found = DuplicateFinder(home: mac.home).find()
    let model = await model(on: mac)
    #expect(model.groups == found.groups && model.ticked == Set(found.ticked.map(\.path)))
    model.keep(found.groups[0].keep)
    model.keep("/elsewhere")
    #expect(model.groups == found.groups && model.ticked == Set(found.ticked.map(\.path)))
    // There and back is the automatic choice again, its reason too.
    model.keep(mac.home + "/Downloads/report 1.pdf")
    #expect(model.groups != found.groups)
    model.keep(found.groups[0].keep)
    #expect(model.groups == found.groups && model.ticked == Set(found.ticked.map(\.path)))
    // Looking again starts from the automatic choice.
    model.keep(mac.home + "/Downloads/report 1.pdf")
    await model.reload()
    #expect(model.groups == found.groups)
}

@MainActor @Test func oneCopyStaysWhateverIsClicked() async {
    let model = await model(with: FakeDuplicates.report)
    let paths = model.groups.flatMap(\.files).map(\.path)
    let order = paths
    #expect(oneStays(model))
    for a in paths {
        for b in paths {
            model.keep(a)
            model.tickAll()
            model.set(a, ticked: true)
            model.keep(b)
            #expect(oneStays(model), "\(a), then \(b)")
            model.select(only: paths)
            #expect(oneStays(model))
            let (items, _) = DuplicatesModel.items(model.report!, ticked: Set(paths), named: Set(paths)) { _, _ in nil }
            for g in model.groups {
                #expect(!items.contains { $0.path == g.keep }, "even if every copy were selected and named")
                #expect(items.filter { i in g.files.contains { $0.path == i.path } }.count < g.files.count)
            }
        }
    }
    #expect(model.groups.flatMap(\.files).map(\.path) == order, "no row changes place")
}

@MainActor @Test func theChosenCopyStaysAndTheOldOneGoesAndComesBack() async throws {
    let mac = try DupeMac()
    let model = await model(on: mac)
    let old = mac.home + "/Downloads/report.pdf", mine = mac.home + "/Downloads/report 1.pdf"
    model.keep(mine)
    #expect(model.ticked == [old], "its extra copies were selected, and still are")
    let group = try #require(model.groups.first)
    #expect(group.keep == mine && model.note(group.files.first { $0.keep }!, in: group) == "Stays: you chose it")
    #expect(model.questionRows.map(\.path) == [old] && model.questionRows[0].note.contains("report 1.pdf"))
    await model.remove(model.ticked)
    #expect(model.removed?.moved.map(\.original) == [old])
    #expect(mac.onDisk("Downloads/report 1.pdf") && !mac.onDisk("Downloads/report.pdf") && mac.onDisk("Documents/report copy.pdf"))
    #expect(oneStays(model))
    await model.undo()
    #expect(mac.onDisk("Downloads/report.pdf"))
    #expect(model.groups.first?.keep == mine && oneStays(model), "the choice stands after Undo")
}

@MainActor @Test func nothingIsSelectedByChoosingUnlessAllExtraCopiesWere() async throws {
    let mac = try DupeMac()
    let model = await model(on: mac)
    model.set(mac.home + "/Downloads/report 1.pdf", ticked: false)
    model.keep(mac.home + "/Downloads/report 1.pdf")
    #expect(model.ticked.isEmpty)
}

@MainActor @Test func aCopyTheRemoverRefusesCanStayButNeverGo() async throws {
    let mac = try DupeMac()
    let docs = mac.home + "/Documents/report copy.pdf"
    let model = await model(on: mac)
    model.keep(docs)
    #expect(model.groups.first?.keep == docs && oneStays(model))
    // Back to a copy in Downloads: the one in Documents is left to the person again.
    model.keep(mac.home + "/Downloads/report 1.pdf")
    model.tickAll()
    model.set(docs, ticked: true)
    #expect(model.ticked == [mac.home + "/Downloads/report.pdf"])

    // The automatic choice may itself sit in Documents, where the finder gives it no reason. It must not become movable.
    var r = FakeDuplicates.report
    r.groups = [r.groups[1]]
    let fake = await listed(r)
    let kept = r.groups[0].keep
    fake.keep(Paths.home + "/Downloads/Tax return 2025.pdf")
    fake.tickAll()
    #expect(fake.ticked.isEmpty && fake.groups[0].files.first { $0.path == kept }?.stays != nil)
    let (items, refused) = DuplicatesModel.items(fake.report!, ticked: [kept], named: [kept]) { _, _ in nil }
    #expect(items.isEmpty && refused.map(\.path) == [kept])
}

@MainActor @Test func aChosenCopyThatChangedOrIsGoneStopsTheMove() async throws {
    for remove in [true, false] {
        let mac = try DupeMac()
        let model = await model(on: mac)
        let mine = mac.home + "/Downloads/report 1.pdf"
        model.keep(mine)
        if remove {
            try FileManager.default.removeItem(atPath: mine)
        } else {
            // The same length, other bytes: only reading it again can tell.
            try Data(repeating: 1, count: 1_000_000).write(to: URL(fileURLWithPath: mine))
        }
        await model.remove(model.ticked)
        #expect(model.removed?.moved.isEmpty == true && model.stayed.count == 1)
        #expect(mac.onDisk("Downloads/report.pdf"))
    }
}

@MainActor @Test func aKeptCopyChangedAfterTheComparisonStopsTheMoveToo() async throws {
    for remove in [true, false] {
        let mac = try DupeMac()
        let mine = mac.home + "/Downloads/report 1.pdf"
        var services = mac.services
        services.remover = Meddling(real: services.remover) {
            if remove {
                try? FileManager.default.removeItem(atPath: mine)
            } else {
                try? Data(repeating: 1, count: 1_000_000).write(to: URL(fileURLWithPath: mine))
            }
        }
        let model = await model(on: mac, services)
        model.keep(mine)
        await model.remove(model.ticked)
        #expect(model.removed?.moved.isEmpty == true && model.stayed.count == 1)
        #expect(mac.onDisk("Downloads/report.pdf"))
    }
}

@MainActor @Test func sharedCopiesAreNoSavingAndNoChoice() async throws {
    let mac = try DupeMac()
    let before = await opened(mac).extra
    let old = Date().addingTimeInterval(-40 * 86400)
    for name in ["linked", "cloned"] {
        let a = mac.home + "/Downloads/\(name).mov", b = mac.home + "/Desktop/\(name).mov"
        try Data(repeating: name == "linked" ? 3 : 4, count: 2_000_000).write(to: URL(fileURLWithPath: a))
        if name == "linked" { #expect(link(a, b) == 0) } else { #expect(clonefile(a, b, 0) == 0) }
        for path in [a, b] { try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: path) }
    }
    let model = await model(on: mac)
    model.keep(mac.home + "/Desktop/linked.mov")
    model.keep(mac.home + "/Desktop/cloned.mov")
    model.tickAll()
    #expect(model.extra == before && model.groups.count == 1, "never counted as extra copies")
    #expect(!model.ticked.contains { $0.hasSuffix(".mov") } && model.report?.shared.count == 2)

    // A second name made after the look: moving the copy would free nothing, so it stays.
    model.keep(mac.home + "/Downloads/report 1.pdf")
    #expect(link(mac.home + "/Downloads/report.pdf", mac.home + "/Desktop/other name.pdf") == 0)
    await model.remove([mac.home + "/Downloads/report.pdf"])
    #expect(model.removed?.moved.isEmpty == true && mac.onDisk("Downloads/report.pdf"))
}

@Test func askAnswersAndPointsAtTheList() {
    var context = AskContext(report: nil)
    context.duplicates = { nil }
    #expect(AskRouter.route("do I have duplicate files?", tools: AskTools(context)) == .duplicates)
    #expect(AskRouter.route("delete my duplicates", tools: AskTools(context)) == .duplicates)
    // Without the Duplicates tool the question is not routed to it.
    #expect(AskRouter.route("do I have duplicate files?", tools: AskTools(AskContext(report: nil))) != .duplicates)
    let yes = DuplicatesAnswer.answer(FakeDuplicates.report)
    #expect(yes.next == .duplicates && yes.text.hasPrefix("Yes: 3 files"))
    #expect(yes.text.contains("frees nothing"))
    #expect(DuplicatesAnswer.answer(nil).text.contains("not looked"))
    #expect(DuplicatesAnswer.answer(DuplicateReport()).text.hasPrefix("No file"))
}

/// The copy that stays was missing at both looks: "the same as before" must not let the other copy go.
@Test func nothingGoesWhenTheKeptFileWasMissingBothTimes() {
    let copy = Item.picked(path: "/nonexistent-clmfm/copy.mov", bytes: 5, name: "copy.mov", reason: "a duplicate")
    let missing = "/nonexistent-clmfm/kept.mov"
    let plan = RemovalPlan(items: [copy], refused: [])
    let (left, refused) = DuplicatesModel.stillKept(plan, keeps: [copy.path: missing], stamps: [missing: DuplicatesModel.stamp(missing)])
    #expect(left.items.isEmpty)
    #expect(refused.map(\.path) == [copy.path])
}
