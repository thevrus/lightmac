// Home and My Mac against fakes. Nothing here touches the disk, the network or Homebrew.
import AppKit
import BrewKit
import Foundation
import SwiftUI
import Testing

@testable import CleanKit
@testable import ClmApp

private func emptySnapshot() -> MacSnapshot {
    MacSnapshot(
        battery: nil, disk: DiskHealth(freeBytes: nil, totalBytes: nil, smart: .unknown), memory: nil, identity: MacIdentity(),
        heat: nil, cpu: CPUUsage(now: nil, average24h: nil, samples: 0), coverage: Coverage(label: nil, theftAndLoss: nil))
}

// MARK: - Home and My Mac

@Test func healthLineSaysBatteryAndDisk() {
    #expect(MacFacts.healthLine(FakeMacHealth.sample()) == "Battery good, disk 76.0 GB free")
}

@Test func coverageLabelReadsInSentenceCase() {
    #expect(MacFacts.sentenceCase("Coverage Expired") == "Coverage expired")
    #expect(MacFacts.sentenceCase("Limited Warranty") == "Limited warranty")
    #expect(MacFacts.sentenceCase("AppleCare+") == "AppleCare+")
    #expect(MacFacts.sentenceCase("AppleCare+ for Business") == "AppleCare+ for business")
}

@Test func healthLineLeavesOutWhatIsMissing() {
    var s = emptySnapshot()
    #expect(MacFacts.healthLine(s) == nil)
    s.disk.freeBytes = 50_000_000_000
    #expect(MacFacts.healthLine(s) == "Disk 50.0 GB free")
    s.memory = .tight
    #expect(MacFacts.healthLine(s) == "Disk 50.0 GB free, memory tight")
    // A battery macOS says nothing about is not called good.
    s.battery = BatteryHealth(verdict: .unknown)
    #expect(MacFacts.healthLine(s) == "Disk 50.0 GB free, memory tight")
    s.battery = BatteryHealth(verdict: .worn)
    #expect(MacFacts.healthLine(s) == "Battery worn, disk 50.0 GB free, memory tight")
}

@Test func missingHealthValuesHideTheirRows() {
    let none = MacFacts.rows(emptySnapshot())
    #expect(none.isEmpty)
    #expect(MacFacts.headline(emptySnapshot()) == nil)
    #expect(MacFacts.identity(emptySnapshot()) == nil)

    var s = emptySnapshot()
    s.memory = .busy
    s.heat = .nominal
    s.battery = BatteryHealth(verdict: .unknown)
    let rows = MacFacts.rows(s)
    #expect(rows.map(\.label) == ["Memory"])
    #expect(rows[0].value == MemoryPressure.busy.words)
    // No row ever shows a placeholder.
    for row in MacFacts.rows(FakeMacHealth.sample()) + rows {
        #expect(!row.value.isEmpty && !row.value.contains("--") && !row.value.lowercased().contains("not available"))
    }
}

@Test func macRowsUseTheEnginesWords() {
    let now = Date()
    let rows = MacFacts.rows(FakeMacHealth.sample(now: now), now: now)
    #expect(
        rows.map(\.label) == [
            "Battery", "Charge", "Disk", "Memory", "Backups", "FileVault", "Firewall", "Gatekeeper", "System Integrity Protection",
            "Last restart", "Coverage",
        ])
    #expect(rows[4].value == "On" && rows[4].note == "Time Machine backs up to Backup Disk.")
    #expect(rows[5...8].allSatisfy { $0.value == "On" && $0.note != nil && $0.settings == nil })
    #expect(rows[9].value == "3 days, 4 hours ago" && rows[9].note == nil)
    #expect(rows[0].value == BatteryVerdict.good.words)
    #expect(
        rows[0].note
            == "92% of its original capacity · above 80% for about 3 more years · 212 of 1000 cycles")
    #expect(rows[1].value == "100%" && rows[1].note == "Charged · 96\u{00A0}W charger")
    #expect(rows[2].value == "76.0 GB free of 995 GB")
    #expect(MacFacts.headline(FakeMacHealth.sample(now: now), now: now) == "You’ve used this Mac for 2 years, 3 months")
    #expect(MacFacts.identity(FakeMacHealth.sample()) == "MacBook Pro (14-inch, M5) · Apple M5 Pro · 32 GB memory · macOS 27.2 (26C101)")
}

@Test func closedCategoriesSayWhatIsWrongInside() {
    func summaries(_ s: MacSnapshot) -> [MacGroup.Kind: String] {
        Dictionary(uniqueKeysWithValues: MacFacts.groups(s).map { ($0.id, $0.summary) })
    }
    var s = FakeMacHealth.sample()
    #expect(
        summaries(s) == [.battery: "Good", .storage: "76.0 GB free", .safety: "All on", .about: "MacBook Pro (14-inch, M5)"])
    // Every fact lands in exactly one category.
    #expect(MacFacts.groups(s).flatMap(\.facts).count == MacFacts.rows(s).count)

    s.battery?.verdict = .worn
    s.disk.smart = .failing
    s.memory = .tight
    s.heat = .hot
    s.backups = Backups(count: 0)
    s.protection = Protection(fileVault: false, firewall: false, sip: true, gatekeeper: true)
    #expect(MacFacts.groups(s).flatMap(\.facts).count == MacFacts.rows(s).count)
    let wrong = summaries(s)
    #expect(wrong[.battery] == "Worn")
    #expect(wrong[.storage] == "Disk failing · Memory tight · Hot · 76.0 GB free")
    #expect(wrong[.safety] == "Backups not set up · FileVault off", "the firewall is not counted")

    // A weak charger takes the place of a good verdict and joins a bad one.
    func battery(_ verdict: BatteryVerdict, charger: String?) -> String? {
        s.battery?.verdict = verdict
        return MacFacts.groups(s).first { $0.id == .battery }?.summary(charger: charger)
    }
    #expect(battery(.good, charger: "Charging slowly") == "Charging slowly")
    #expect(battery(.worn, charger: "Charging slowly") == "Worn · Charging slowly")
    #expect(battery(.serviceRecommended, charger: "Charging slowly")?.hasSuffix(" · Charging slowly") == true)
    #expect(battery(.worn, charger: nil) == "Worn")

    // Backups that could not be read are not called on.
    s.protection = FakeMacHealth.sample().protection
    s.backups = nil
    #expect(summaries(s)[.safety] == "Protections on")

    // Nothing read: only what the Mac is stays, for its serial number.
    #expect(MacFacts.groups(emptySnapshot()).map(\.id) == [.about])
}

@Test func backupsAndRestartRowsSayWhatToDo() {
    let now = Date()
    var s = emptySnapshot()
    s.backups = Backups(count: 0)
    s.identity.bootDate = now.addingTimeInterval(-(20 * 86_400))
    let rows = MacFacts.rows(s, now: now)
    #expect(rows.map(\.label) == ["Backups", "Last restart"])
    #expect(rows[0].value == "Not set up" && rows[0].note?.contains("System Settings") == true)
    #expect(rows[1].value == "20 days ago" && rows[1].note != nil)
    // A disk with no name still counts as on, without a made-up name.
    s.backups = Backups(count: 1)
    #expect(MacFacts.rows(s, now: now)[0].value == "On" && MacFacts.rows(s, now: now)[0].note == nil)
}

@Test func protectionIsOneLinePerGuardThatWasRead() {
    #expect(MacFacts.protection(Protection()).isEmpty, "nothing read, no line")
    let some = MacFacts.protection(Protection(fileVault: true, gatekeeper: false))
    #expect(some.map(\.label) == ["FileVault", "Gatekeeper"], "an unread guard is left out, never Off")
    #expect(some.map(\.value) == ["On", "Off"])
}

@Test func onlyAnOffGuardOpensItsSettingsPage() {
    let off = MacFacts.protection(Protection(fileVault: false, firewall: false, sip: false, gatekeeper: false))
    #expect(off.map(\.value) == ["Off", "Off", "Off", "Off"])
    #expect(
        off.map { $0.settings?.absoluteString } == [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?FileVault",
            "x-apple.systempreferences:com.apple.Network-Settings.extension?Firewall",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Security",
            nil,
        ])
    #expect(off[3].note?.contains("Recovery") == true, "no page for it, so the line says what to do")
    let on = MacFacts.protection(Protection(fileVault: true, firewall: true, sip: true, gatekeeper: true))
    #expect(on.allSatisfy { $0.settings == nil })
}

@Test func anUnreadGuardIsNotCalledAllOn() {
    var s = FakeMacHealth.sample()
    func closed() -> String? { MacFacts.groups(s).first { $0.id == .safety }?.summary }
    #expect(closed() == "All on")
    s.protection.gatekeeper = nil
    #expect(closed() == "3 protections on")
    s.protection = Protection(firewall: true)
    #expect(closed() == "1 protection on")
    s.protection = Protection()
    #expect(closed() == "Backups on")
}

@Test func theFirewallOffIsNoAlarm() {
    #expect(MacFacts.offSummary(Protection()) == nil)
    #expect(MacFacts.offSummary(Protection(firewall: false)) == "Firewall off")
    #expect(MacFacts.offSummary(Protection(fileVault: false, firewall: false)) == "FileVault off")
    #expect(MacFacts.offSummary(Protection(fileVault: false, firewall: false, sip: false)) == "2 protections off")
    #expect(MacFacts.protection(Protection(firewall: false))[0].note?.contains("how macOS comes") == true)
}

@MainActor @Test func serialIsReadOnlyWhenAsked() async {
    let health = FakeMacHealth()
    let app = layoutApp(.fakes(health: health))
    await app.start()
    await app.mac.load()
    #expect(app.mac.snapshot != nil)
    #expect(app.mac.healthLine == "Battery good, disk 76.0 GB free")
    #expect(health.serialReads == 0)
    #expect(app.mac.serial == nil)

    app.mac.showSerial()
    #expect(health.serialReads == 1)
    #expect(app.mac.serial == "C02DEMO123XY")
    app.mac.hideSerial()
    #expect(app.mac.serial == nil)
    // Loading again does not read it.
    await app.mac.load()
    #expect(health.serialReads == 1)
}

@MainActor @Test func thisMacFollowsTheLiveReadings() async throws {
    var old = FakeMacHealth.sample()
    old.battery?.chargePercent = 66
    old.battery?.charge = .pluggedIn
    let app = layoutApp(.fakes(health: FakeMacHealth(snapshot: old)))
    await app.mac.load()
    func value(_ label: String) -> String? { app.mac.groups.flatMap(\.facts).first { $0.label == label }?.value }
    #expect(value("Charge") == "66%")

    var m = LiveMetrics(takenAt: Date())
    m.battery = old.battery
    m.battery?.chargePercent = 100
    m.battery?.charge = .charged
    m.pressure = .busy
    m.heat = .warm
    m.diskFree = 50_000_000_000
    app.activity.take(m)
    #expect(value("Charge") == "100%")
    #expect(value("Memory") == "Busy")
    #expect(value("Heat") == "A little warm")
    #expect(value("Disk")?.hasPrefix("50.0 GB free") == true)
    // The slow checks are not part of a live reading, and stay.
    #expect(app.mac.snapshot?.protection == old.protection)
    #expect(app.mac.snapshot?.disk.smart == .verified)

    // The same battery again is no change, a few bytes are not shown, and an empty reading clears nothing.
    m.diskFree = 50_000_000_001
    #expect(!app.mac.take(m))
    #expect(app.mac.snapshot?.disk.freeBytes == 50_000_000_000)
    app.mac.take(LiveMetrics(takenAt: Date()))
    #expect(value("Charge") == "100%")
}

@MainActor @Test func theChargerIsReadWhenTheChargeMoves() async {
    final class Reads: @unchecked Sendable { var count = 0 }
    let reads = Reads()
    let battery = BatteryModel(
        power: { PowerState(onAdapter: true, batteryPercent: 66) }, energy: { _ in [] }, awake: { [] },
        plug: {
            reads.count += 1
            return nil
        })
    let app = layoutApp(.fakes(), battery: battery)
    await app.mac.load()
    var m = LiveMetrics(takenAt: Date())
    m.battery = FakeMacHealth.sample().battery
    m.battery?.chargePercent = 66
    app.activity.take(m)
    #expect(reads.count == 1)
    app.activity.take(m)
    #expect(reads.count == 1, "nothing moved")
}

@MainActor @Test func aLoadDropsAnOlderLiveReading() async {
    let mac = MyMacModel(health: FakeMacHealth())
    var m = LiveMetrics(takenAt: Date().addingTimeInterval(-60))
    m.battery = FakeMacHealth.sample().battery
    m.battery?.chargePercent = 67
    mac.take(m)
    await mac.load()
    #expect(mac.snapshot?.battery?.chargePercent == 100)
}

@MainActor @Test func aSlowLoadKeepsTheNewerLiveReading() async {
    struct SlowHealth: MacHealth {
        let started: AsyncStream<Void>.Continuation
        let finish: AsyncStream<Void>
        func snapshot() async -> MacSnapshot {
            var s = FakeMacHealth.sample()
            s.battery?.chargePercent = 66
            started.yield()
            for await _ in finish { break }
            return s
        }
        func serialNumber() -> String? { nil }
    }
    let (began, started) = AsyncStream<Void>.makeStream()
    let (finish, finished) = AsyncStream<Void>.makeStream()
    let mac = MyMacModel(health: SlowHealth(started: started, finish: finish))
    let load = Task { await mac.load() }
    for await _ in began { break }
    var m = LiveMetrics(takenAt: Date())
    m.battery = FakeMacHealth.sample().battery
    m.battery?.chargePercent = 67
    mac.take(m)
    finished.yield()
    await load.value
    #expect(mac.snapshot?.battery?.chargePercent == 67)
}

@MainActor @Test func serialThatMacOSWithholdsIsSaidSo() async {
    let app = layoutApp(.fakes(health: FakeMacHealth(serial: nil)))
    app.mac.showSerial()
    #expect(app.mac.serial == nil)
    #expect(app.mac.serialMissing)
}

@Test func freedThisWeekCountsOnlyRecentRemovalsNotPutBack() {
    let now = Date()
    func record(_ id: String, daysAgo: Double, bytes: UInt64, undone: Bool = false) -> RemovalRecord {
        RemovalRecord(
            id: id, date: now.addingTimeInterval(-daysAgo * 86_400),
            moved: [MovedItem(original: "/a/" + id, trashed: "/t/" + id, bytes: bytes)],
            refused: [], undone: undone)
    }
    let history = [
        record("a", daysAgo: 1, bytes: 10), record("b", daysAgo: 6, bytes: 5, undone: true), record("c", daysAgo: 9, bytes: 100),
    ]
    #expect(CleanModel.freed(history, since: now.addingTimeInterval(-7 * 86_400)) == 10)
}

@MainActor @Test func theWindowHasFiveSectionsAndHistoryIsInsideClean() {
    #expect(!Area.allCases.contains { $0.title == "History" || $0.title == "Settings" })
    let app = layoutApp(.fakes)
    #expect(app.tab == .clean)
    app.place = .ask
    app.showHistory()
    #expect(app.tab == .clean)
    #expect(app.cleanPath == [.history])
    // Pressing the place you are in goes back to its first page; another place keeps its own.
    app.choose(.clean)
    #expect(app.cleanPath.isEmpty)
    app.go(.clean, route: [.page(.fresh)])
    #expect(app.tab == .clean)
    #expect(app.cleanPath == [.fresh])
    app.menuLeftovers("/Users/demo/.Trash/Slack.app")
    #expect(app.tab?.area == .apps)
    #expect(app.tab == .uninstall)
}
