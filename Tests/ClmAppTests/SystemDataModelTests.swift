// What is System Data? on the fakes. Nothing here measures the disk.
import Foundation
import Testing

@testable import CleanKit
@testable import ClmApp

@MainActor @Test func theScreenFillsFromTheBreakdownAndOffersOnlyScreens() async {
    let app = AppModel(services: .fakes)
    let model = app.systemData
    await model.load()
    #expect(model.phase == .done)
    #expect(model.capacity != nil)
    #expect(Set(model.rows.map(\.id)) == Set(FakeSpace.report.groups.filter(SystemDataModel.isShown).map(\.kind)))
    for row in model.rows {
        let group = FakeSpace.report.groups.first { $0.kind == row.id }!
        // An action only where a screen here already handles it; your data and manual steps get words, never a button.
        if row.action != nil { #expect(group.next.opensScreen || [.aiModels, .docker, .homebrew].contains(group.kind), "\(row.id)") }
        if group.next.opensScreen, !group.kind.isYourData { #expect(row.action != nil, "\(row.id)") }
        if group.kind.isYourData { #expect(row.action == nil && row.advice != nil) }
    }
    // Two plain groups: what the user can free, and what macOS manages. Unreadable sizes are a dash, said once.
    #expect(model.freeRows.allSatisfy { $0.action != nil && $0.id.isSystemData })
    #expect(model.managedRows.allSatisfy { $0.action == nil && $0.id.isSystemData })
    #expect(model.managedRows.contains { $0.id == .snapshots && $0.size == SystemDataModel.dash })
    #expect(model.blockedNote != nil)
    #expect(model.rows.first { $0.id == .docker }?.entries.first?.note?.contains("Length") == true)
    // The hero is the biggest thing the user can act on.
    #expect(model.hero.act == .open(model.freeRows.first!.action!))
    #expect(model.hero.title == "\(SystemDataModel.rough(model.freeTotal)) here can be freed")
}

@MainActor @Test func actionsOpenScreensAndNothingElse() async {
    let app = AppModel(services: .fakes)
    await app.systemData.load()
    app.systemData.open(.clean)
    #expect(app.tab == .clean)
    app.systemData.open(.uninstall)
    #expect(app.tab == .uninstall)
    app.systemData.open(.oldVersions)
    #expect(app.tab == .updates)
    app.systemData.open(.developer)
    #expect(app.tab == .developer)
    app.systemData.open(.aiTools)
    #expect(app.tab == .clean && app.route == [.page(.ai)])
    app.go(.systemData)
    #expect(app.tab == .systemData)
}

@MainActor @Test func aScreenThatIsNotOfferedIsNeverAnAction() async {
    let app = AppModel(services: .fakes)
    let model = app.systemData
    model.canOpen = { $0 == .clean || $0 == .uninstall }
    let brew = SpaceGroup(kind: .homebrew, title: "Homebrew", what: "", growsBack: "", next: .clean, size: .bytes(5, partial: false))
    let ai = SpaceGroup(
        kind: .aiModels, title: "Local AI models", what: "", growsBack: "", next: .manual("ollama rm"), size: .bytes(5, partial: false))
    // Homebrew's downloads are in Clean when Remove Old Versions has nothing; AI models without AI Tools are words only.
    #expect(model.row(brew).action == .clean)
    #expect(model.row(ai).action == nil && model.row(ai).advice == "ollama rm")
}

@MainActor @Test func askAboutSystemDataMeasuresOnceAndOpensTheScreen() async {
    let app = AppModel(services: .fakes)
    await app.ask.ask("what is system data")
    let turn = app.ask.turns.last!
    #expect(turn.next == .systemData)
    #expect(turn.text?.contains("Docker and Linux VMs") == true)
    // The breakdown Ask measured is the screen's too.
    #expect(app.systemData.phase == .done && app.systemData.report == FakeSpace.report)
    app.ask.openNext(turn)
    #expect(app.tab == .systemData)
}

/// What the fake disk run did, in order. The slow rest of the disk waits on a gate the test opens, not on a clock.
private final class RunLog: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [String] = []
    func add(_ e: String) { lock.withLock { events.append(e) } }
    var all: [String] { lock.withLock { events } }
}

@MainActor @Test(.timeLimit(.minutes(1)))
func askAnswersAsSoonAsSystemDataIsMeasured() async {
    // The rest of the disk takes much longer: Ask must not wait for it. The run is held open on a gate that
    // only opens after Ask has answered; if Ask waited for the run, this test would never get past `ask`.
    let full = FakeSpace.report
    let log = RunLog()
    let (gate, open) = AsyncStream<Void>.makeStream()
    let app = AppModel(
        services: .fakes(space: { _, progress in
            progress(.volume(full.volume))
            for g in full.systemData { progress(.group(g)) }
            log.add("system data measured")
            progress(.systemDataDone)
            for await _ in gate { break }
            log.add("rest started")
            for g in full.rest { progress(.group(g)) }
            log.add("rest done")
            return full
        }))
    await app.ask.ask("what is system data")
    // Answered after the system data was measured and before anything later happened.
    #expect(log.all == ["system data measured"])
    let text = app.ask.turns.last?.text ?? ""
    #expect(text.contains("Docker and Linux VMs"))
    #expect(text.contains("still being measured"))
    // Once the whole run ends, the screen has the full report without measuring again.
    open.yield()
    open.finish()
    while log.all.last != "rest done" { await Task.yield() }
    while app.systemData.report != full { await Task.yield() }
    #expect(log.all == ["system data measured", "rest started", "rest done"])

    #expect(app.systemData.report == full)

    // A finished report is reused: answered at once, the rest of the disk included.
    await app.ask.ask("what is system data")
    #expect(app.ask.turns.last?.text?.contains("still being measured") == false)
}

private func blockedReport(_ unreadable: Int) -> SpaceReport {
    let containers = SpaceGroup(
        kind: .containers, title: "App containers", what: "", growsBack: "", next: .uninstall, size: .partlyReadable(4096),
        unreadableFolders: unreadable)
    let files = SpaceGroup(
        kind: .yourFiles, title: "Your files", what: "", growsBack: "", next: .yourData("Your data, never cleaned."),
        size: .bytes(9_000_000_000, partial: false))
    return SystemDataBreakdown.report(
        volume: VolumeSpace(capacity: 20_000_000_000, free: 1_000_000_000, availableWithPurgeable: 1_000_000_000),
        groups: [containers, files], scanItems: [], seconds: 1)
}

@MainActor @Test func mostOfTheDiskUnseenMakesFullDiskAccessTheOneAction() async {
    let report = blockedReport(512)
    let app = AppModel(services: .fakes(fullDiskAccess: false, space: { _, _ in report }))
    var opened = 0
    app.systemData.onOpenAccessSettings = { opened += 1 }
    await app.systemData.load()
    let model = app.systemData
    #expect(model.unreadableFolders == 512)
    #expect(model.offersAccessSettings)
    #expect(model.hero.act == .fullDiskAccess)
    #expect(model.hero.title.hasSuffix("can’t be seen yet"))
    #expect(model.hero.buttonTitle == "Give Full Disk Access")
    // The hero says it, so the line under the bar does not repeat it.
    #expect(model.remainder == nil)
    #expect(model.remainderNote?.contains("512 folders that could not be read (with Full Disk Access") == true)
    model.act()
    #expect(opened == 1)
    // The rest of the disk is its own group; your files never get an action.
    #expect(model.restRows.map(\.id) == [.yourFiles])
    #expect(model.restRows.allSatisfy { $0.action == nil })
    #expect(model.freeRows.map(\.id) == [.containers])
    #expect(model.freeRows.first?.size.hasSuffix("+") == true)
    #expect(model.freeRows.first?.sizeHelp != nil)

    // With Full Disk Access already on, the hero is what can be freed and the remainder is one quiet line.
    let granted = AppModel(services: .fakes(fullDiskAccess: true, space: { _, _ in report }))
    await granted.systemData.load()
    #expect(!granted.systemData.offersAccessSettings)
    #expect(granted.systemData.hero.act == .open(.uninstall))
    #expect(granted.systemData.remainder?.hasSuffix("not explained yet") == true)

    // Nothing unreadable: no access action at all.
    let clear = AppModel(services: .fakes(fullDiskAccess: false, space: { _, _ in blockedReport(0) }))
    await clear.systemData.load()
    #expect(!clear.systemData.offersAccessSettings && clear.systemData.hero.act != .fullDiskAccess)
}

@Test func sizesAreRoundedAndShort() {
    #expect(SystemDataModel.size(.bytes(49_600_000_000, partial: false)) == "50 GB")
    #expect(SystemDataModel.size(.bytes(4_240_000_000, partial: false)) == "4 GB")
    #expect(SystemDataModel.size(.bytes(512_000_000, partial: false)) == "512 MB")
    #expect(SystemDataModel.size(.bytes(24_400_000_000, partial: true)) == "24 GB+")
    #expect(SystemDataModel.size(.partlyReadable(22_400_000_000)) == "22 GB+")
    #expect(SystemDataModel.size(.unreadable("needs Full Disk Access or admin")) == SystemDataModel.dash)
    #expect(SystemDataModel.sizeHelp(.unreadable("needs Full Disk Access or admin")) == "Needs Full Disk Access or admin.")
    #expect(SystemDataModel.sizeHelp(.bytes(1, partial: false)) == nil)
    #expect(SystemDataModel.rough(1_200_000_000_000) == "1.2 TB")
}

@Test func noneAndAbsentGroupsAreHidden() {
    let none = SpaceGroup(kind: .snapshots, title: "", what: "", growsBack: "", next: .manual(""), size: .bytes(0, partial: false))
    let absent = SpaceGroup(kind: .docker, title: "", what: "", growsBack: "", next: .manual(""), size: .absent)
    let blocked = SpaceGroup(kind: .mail, title: "", what: "", growsBack: "", next: .yourData(""), size: .unreadable("x"))
    #expect(!SystemDataModel.isShown(none) && !SystemDataModel.isShown(absent) && SystemDataModel.isShown(blocked))
}

/// Status's Storage tile names one thing: the biggest line anyone can free, by its own name, across every group.
@MainActor @Test func theLargestThingToFreeIsOneNamedLineAcrossGroups() async {
    let gb: UInt64 = 1_000_000_000
    func line(_ name: String, _ path: String, _ bytes: UInt64) -> SpaceEntry {
        SpaceEntry(name: name, path: path, size: .bytes(bytes, partial: false))
    }
    func group(_ kind: SpaceKind, _ next: SpaceNext, _ entries: [SpaceEntry], size: UInt64? = nil) -> SpaceGroup {
        SpaceGroup(
            kind: kind, title: "\(kind)", what: "", growsBack: "", next: next,
            size: .bytes(size ?? entries.reduce(0) { $0 + ($1.size.known ?? 0) }, partial: false), entries: entries)
    }
    let report = SpaceReport(
        volume: VolumeSpace(capacity: 500 * gb, free: 50 * gb, availableWithPurgeable: 50 * gb),
        groups: [
            // The biggest group, but every line is small: the 20 GB line elsewhere wins.
            group(
                .caches, .clean,
                [line("Chrome", "/c/1", 9 * gb), line("Spotify", "/c/2", 8 * gb), line("12 more", "/c/…more", 30 * gb)]),
            group(.developer, .clean, [line("Simulator runtimes", "/d/1", 20 * gb), line("Other developer files", "/d/…", 25 * gb)]),
            // Mail is the user's own: never offered, however big.
            group(.mail, .yourData("Yours"), [line("Mail", "/m", 90 * gb)]),
        ],
        fromLastScan: 0, notExplained: nil, seconds: 0, complete: true)
    let app = AppModel(services: .fakes(fullDiskAccess: true, space: { _, _ in report }))
    await app.systemData.load()
    let top = app.systemData.biggestFree
    #expect(top?.name == "Simulator runtimes")
    #expect(top?.bytes == 20 * gb)
    #expect(top?.kind == .developer)
}
