import CleanKit
import Foundation
import Testing

@testable import ClmApp

/// The three rows and the grey line of a Status card.
@Suite struct StatusCardRowsTests {
    private func app(_ name: String, cpu: Double = 0, memory: UInt64 = 1 << 30) -> ActivityApp {
        ActivityApp(
            name: name, bundle: "/Applications/\(name).app", pids: [Int32(name.count)], cpu: cpu, memoryBytes: memory, energy: nil,
            threads: nil, downPerSecond: nil, upPerSecond: nil, gpu: nil)
    }

    private func cards(_ apps: [ActivityApp], _ change: (inout LiveMetrics) -> Void) -> [ActivityCard.Kind: ActivityCard] {
        var m = LiveMetrics(takenAt: .now)
        m.cores = 10
        m.cpu = 0.4
        change(&m)
        let sample = ActivitySample(takenAt: .now, apps: apps, processes: [], networkMeasured: false, gpuMeasured: false)
        return Dictionary(
            uniqueKeysWithValues: ActivityCards.make(sample: sample, metrics: m, history: [], readings: 3, chip: "Apple M5").map {
                ($0.kind, $0)
            })
    }

    @Test func theLineSaysBusyAndTheRowNamesTheApp() throws {
        let cpu = try #require(cards([app("Xcode", cpu: 400), app("Mail", cpu: 10)]) { _ in }[.cpu])
        #expect(cpu.headline == "Busy", "the app is in the rows, so the line does not name it too")
        #expect(cpu.rows().map(\.name) == ["Xcode", "Mail"] && cpu.rows()[0].value == "40%")
        #expect(cpu.rows().contains { $0.mark == .app(cpu.lead!) }, "Quit needs the blamed app's own row")
    }

    @Test func aCalmCardSaysThePlainFact() throws {
        let cpu = try #require(cards([app("Mail", cpu: 10)]) { _ in }[.cpu])
        #expect(cpu.headline == "10 cores" && cpu.lead == nil)
    }

    @Test func anAppBlamedButNotInTheTopThreeStillGetsARow() {
        let top = ["A", "Bb", "Ccc"].map { ActivityCard.Top(app: app($0), value: "1", share: 1) }
        var lead = app("Hogger")
        lead.downPerSecond = 1_000_000
        lead.upPerSecond = 9_000_000
        let card = ActivityCard(
            kind: .network, title: "", symbol: "", number: "1", note: "Uploading: Hogger · 9 MB/s", top: top, lead: lead)
        #expect(card.rows().map(\.name) == ["A", "Bb", "Hogger"] && card.rows().last?.value == ActivityCards.rate(10_000_000))
    }

    @Test func heatNamesTheAppThatCausesIt() throws {
        let card = try #require(
            cards([app("Xcode", cpu: 500)]) {
                $0.cpuCelsius = 96
                $0.gpuCelsius = 80
                $0.heat = .hot
            }[.temperature])
        #expect(card.headline == "Slowing down")
        #expect(card.rows().map(\.name) == ["Xcode", "CPU", "GPU"])
        #expect(card.rows().first?.help == "Heated by Xcode")
    }

    @Test func healthKeepsItsIssueWordChipAndUptime() throws {
        let card = try #require(
            cards([]) {
                $0.diskFree = 76_000_000_000
                $0.diskTotal = 995_000_000_000
                $0.uptime = 3 * 86400
            }[.health])
        #expect(card.headline == "76 GB free. Cleaning would help.")
        #expect(card.rows().map(\.name) == ["Overall", "Chip", "Uptime"] && card.rows()[1].value == "M5")
    }

    @Test func aFourthAccessoryIsCountedAndNamedOnHover() {
        let card = ActivityCard(kind: .battery, title: "", symbol: "", number: "90")
        let rings = ["Keyboard", "Mouse", "Trackpad", "Speaker"].map { AccessoryRing(name: $0, percent: 50) }
        #expect(card.rows(accessories: Array(rings.prefix(3))).map(\.name) == ["Keyboard", "Mouse", "Trackpad"])
        let rows = card.rows(accessories: rings)
        #expect(rows.count == 3 && rows[2].value == "+2" && rows[2].help.contains("Speaker") && rows[2].help.contains("Trackpad"))
    }

    @Test func aNearlyEmptyDeviceIsNeverFoldedAwayAndWarns() {
        let card = ActivityCard(kind: .battery, title: "", symbol: "", number: "90")
        let rings = [
            AccessoryRing(name: "AirPods", percent: 80), AccessoryRing(name: "iPhone", percent: 70),
            AccessoryRing(name: "Keyboard", percent: 60, charging: true), AccessoryRing(name: "Mouse", percent: 8),
        ]
        let rows = card.rows(accessories: rings)
        #expect(rows.first?.name == "Mouse" && rows.first?.low == true)
        #expect(card.rows(accessories: [rings[2]]).first?.value == "Charging · 60%")
    }

    @Test func twoCopiesOfOneAppAreTwoRows() {
        let copies = ["/Applications/A.app", "/Users/x/A.app"].map { path in
            var copy = app("A")
            copy.bundle = path
            return ActivityCard.Top(app: copy, value: "1", share: 1)
        }
        let card = ActivityCard(kind: .cpu, title: "", symbol: "", number: "1", top: copies)
        #expect(Set(card.rows().map(\.id)).count == 2)
    }

    @Test func heatWithNoSensorIsSaidInTheLine() throws {
        let card = try #require(cards([]) { $0.heat = .hot }[.temperature])
        #expect(card.figure == "—" && card.headline == "Slowing down")
    }

    @Test func theConnectionIsOneHoverAway() throws {
        let card = try #require(
            cards([]) {
                $0.network = "Ethernet"
                $0.downPerSecond = 10
                $0.upPerSecond = 10
            }[.network])
        #expect(card.details.contains { $0.value == "Ethernet" })
    }

    /// The rows count both ways, so the number does too: an app never shows more than the whole.
    @Test func theNetworkNumberIsBothWays() throws {
        let card = try #require(
            cards([]) {
                $0.network = "Wi-Fi"
                $0.downPerSecond = 110_000
                $0.upPerSecond = 890_000
            }[.network])
        #expect("\(card.number) \(card.unit)" == ActivityCards.rate(1_000_000))
    }

    /// Every colour in Storage's bar has a row that names it, and the pieces add up to what is used.
    @Test @MainActor func storagesBarAndRowsAgree() throws {
        let gb: UInt64 = 1_000_000_000
        let sizes: [(SpaceKind, UInt64)] = [(.macOS, 26), (.apps, 61), (.yourFiles, 524), (.developer, 129), (.caches, 12)]
        let groups = sizes.map { kind, size in
            SpaceGroup(
                kind: kind, title: "", what: "", growsBack: "", next: .manual(""), size: .bytes(size * gb, partial: false))
        }
        let volume = VolumeSpace(capacity: 995 * gb, free: 76 * gb, availableWithPurgeable: 76 * gb)
        let split = try #require(
            StorageSplit(
                SpaceReport(volume: volume, groups: groups, fromLastScan: 0, notExplained: nil, seconds: 0, complete: true)))
        for room in [2, 5] {
            let named = StorageCard.named(split, room: room)
            #expect(named.count == room && named.first?.part == .yourFiles)
            let parts = StorageCard.parts(split, named: named)
            #expect(parts.dropLast().map(\.name) == named.filter { $0.part != .other }.map(\.part.title))
            #expect(parts.reduce(0) { $0 + $1.bytes } == split.used)
            // The disk holds 167 GB no kind explains: a grey piece that size has a row too.
            #expect(StorageCard.sized(named, split).map(\.bytes) == parts.map(\.bytes))
        }
    }
}
