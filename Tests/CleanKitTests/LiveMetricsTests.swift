import Foundation
import Testing
@testable import CleanKit

@Test func networkCountersThatWrapStillGiveTheRightRate() {
    let r = LiveMetricsSampler.rate(
        from: ["en0": (down: .max - 99, up: 10)], to: ["en0": (down: 100, up: 30), "en7": (down: 5_000, up: 5_000)], seconds: 2)
    // 200 bytes across the wrap in two seconds; an interface that just appeared has no difference yet.
    #expect(r.down == 100 && r.up == 10)
    #expect(LiveMetricsSampler.rate(from: [:], to: [:], seconds: 0).down == 0)
}

@Test func aSleepingSensorDoesNotPullTheTemperatureDown() {
    #expect(SMC.average([50, 60, 0, -127, 900]) == 55)
    #expect(SMC.average([0, 0]) == nil)
}

@Test func intelSensorsAreReadInTheirOwnFormats() {
    #expect(SMC.number(type: SMC.code("sp78"), bytes: [0x3A, 0x80]) == 58.5)
    #expect(SMC.number(type: SMC.code("sp78"), bytes: [0xFF, 0x00]) == -1)
    #expect(SMC.number(type: SMC.code("fpe2"), bytes: [0x1F, 0x40]) == 2000)
    #expect(SMC.number(type: SMC.code("flt "), bytes: [0, 0, 0x6A, 0x42]) == 58.5)
    #expect(SMC.number(type: SMC.code("ui8 "), bytes: [58]) == nil)
}

@Test func onlyTheChipsOwnSensorsAreAveraged() {
    func pick(_ cpu: [String], _ gpu: [String], apple: Bool) -> [[UInt32]] {
        let r = SMC.sensors(cpu: cpu.map(SMC.code), gpu: gpu.map(SMC.code), appleSilicon: apple)
        return [r.cpu, r.gpu]
    }
    func keys(_ cpu: [String], _ gpu: [String]) -> [[UInt32]] { [cpu.map(SMC.code), gpu.map(SMC.code)] }
    // Intel: not the power board, the heatsink or the built-in GPU, which is the GPU when there is no other.
    #expect(pick(["Tp0P", "TC0P", "TC1C", "TC2c", "TCGC"], [], apple: false) == keys(["TC1C", "TC2c"], ["TCGC"]))
    #expect(pick(["Tp0P", "TC0P", "TCGC"], ["TG0D", "TG0H"], apple: false) == keys(["TC0P"], ["TG0D"]))
    // No sensor of the chip itself: nothing, not the heatsink's or the charger's number.
    #expect(pick(["TC0H", "TCHP", "TCSA"], ["TG0H"], apple: false) == keys([], []))
    #expect(pick(["Tp0P", "TC0P"], ["Tg05"], apple: true) == keys(["Tp0P"], ["Tg05"]))
    #expect(pick(["TC0P"], [], apple: true) == keys(["TC0P"], []))
}

@Test func efficiencyCoresAreFoundByNameAndIntelHasNone() {
    func count(_ levels: [(String, Int)]) -> Int? {
        LiveMetricsSampler.efficiencyCores(levels: levels.count, name: { levels[$0].0 }, cores: { levels[$0].1 })
    }
    #expect(count([("Super", 4), ("Efficiency", 6)]) == 6)
    #expect(count([("Super", 6), ("Performance", 12)]) == nil)
    #expect(count([("Standard", 8)]) == nil)
    #expect(count([]) == nil)
}

@Test func twoGPUsShowTheBusierOne() {
    let idle: [String: Any] = ["PerformanceStatistics": ["Device Utilization %": NSNumber(value: 0)]]
    let used: [String: Any] = ["PerformanceStatistics": ["Device Utilization %": NSNumber(value: 60)]]
    #expect(GPUTotal.busiest([idle, used]) == 0.6)
    #expect(GPUTotal.busiest([[:]]) == nil)
}

@Test func healthScoreNamesEveryDeduction() {
    var m = LiveMetrics(takenAt: Date())
    m.diskTotal = 1_000_000_000_000
    m.diskFree = 500_000_000_000
    m.pressure = .normal
    m.heat = .nominal
    m.uptime = 3600
    let fine = HealthScore(m)
    #expect(fine.score == 100 && fine.notes.isEmpty && fine.word == "Excellent")

    m.diskFree = 10_000_000_000
    m.pressure = .tight
    let bad = HealthScore(m)
    #expect(bad.score == 100 - bad.notes.reduce(0) { $0 + $1.points })
    #expect(bad.notes.first?.text == "The disk is almost full" && bad.notes.count == 2)
    #expect(bad.word != "Excellent")

    #expect(HealthScore(LiveMetrics(takenAt: Date())).score == 100)
}

@Test func folderMapListsOneLevelAndMeasuresWhatIsUnderIt() async throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    try FileManager.default.createSymbolicLink(atPath: root + "/away", withDestinationPath: "/Applications")
    let listed = try #require(FolderMap.list(root))
    #expect(listed.filter(\.isFolder).map(\.name).sorted() == ["a", "d e"])
    #expect(listed.count == 22 && !listed.contains { $0.name == "away" }, "a link's data is elsewhere")

    final class Box: @unchecked Sendable {
        let lock = NSLock()
        var got: [FolderEntry] = []
    }
    let box = Box()
    await FolderMap.measure(listed) { batch in box.lock.withLock { box.got += batch } }
    #expect(box.got.count == listed.count)
    #expect(box.got.first { $0.name == "a" }?.bytes == Walker.measure(root + "/a").bytes)
    #expect(FolderMap.list(root + "/missing") == nil)
}
