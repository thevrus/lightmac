import Foundation
import Testing

@testable import CleanKit

@Suite struct StatusTilesTests {
    private func group(_ kind: SpaceKind, _ bytes: UInt64) -> SpaceGroup {
        SpaceGroup(kind: kind, title: "", what: "", growsBack: "", next: .manual(""), size: .bytes(bytes, partial: false))
    }

    private func report(_ groups: [SpaceGroup], complete: Bool = true, free: UInt64 = 400, capacity: UInt64 = 1000) -> SpaceReport {
        SpaceReport(
            volume: VolumeSpace(capacity: capacity, free: free, availableWithPurgeable: free), groups: groups, fromLastScan: 0,
            notExplained: nil, seconds: 0, complete: complete)
    }

    @Test func splitAddsUpToUsed() throws {
        let split = try #require(StorageSplit(report([group(.macOS, 100), group(.apps, 150), group(.developer, 50), group(.vm, 20)])))
        #expect(split.slices.map(\.part) == [.macOS, .apps, .developer, .other])
        #expect(split.slices.reduce(0) { $0 + $1.bytes } == 600)
        #expect(split.free == 400 && split.total == 1000)
    }

    @Test func yourDataKindsShareOnePart() throws {
        let split = try #require(StorageSplit(report([group(.mail, 10), group(.yourFiles, 30), group(.iCloud, 20)])))
        #expect(split.slices.first { $0.part == .yourFiles }?.bytes == 60)
    }

    @Test func overlapNeverDrawsMoreThanUsed() throws {
        let split = try #require(StorageSplit(report([group(.apps, 700), group(.macOS, 500)])))
        #expect(split.slices.reduce(0) { $0 + $1.bytes } <= 600)
        #expect(!split.slices.contains { $0.part == .other && $0.bytes > 2 })
    }

    @Test func purgeableCountsAsFreeAsEverywhereElse() throws {
        let gb: UInt64 = 1_000_000_000
        let volume = VolumeSpace(capacity: 995 * gb, free: 67 * gb, availableWithPurgeable: 76 * gb)
        let split = try #require(
            StorageSplit(
                SpaceReport(
                    volume: volume, groups: [group(.apps, 61 * gb)], fromLastScan: 0, notExplained: nil, seconds: 0,
                    complete: true)))
        #expect(split.free == 76 * gb && split.used == 919 * gb)
    }

    @Test func unfinishedReportGivesNoSplit() {
        #expect(StorageSplit(report([group(.caches, 10)], complete: false)) == nil)
        #expect(StorageSplit(SpaceReport(volume: nil, groups: [], fromLastScan: 0, notExplained: nil, seconds: 0)) == nil)
    }

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func unusedCountsOnlyOldDatedAppsNotRunning() throws {
        let old = now.addingTimeInterval(-200 * 86_400)
        let facts = AppFacts(
            takenAt: now,
            apps: [
                AppFact(name: "Big", bytes: 5_000, lastUsed: .date(old)),
                AppFact(name: "Small", bytes: 1_000, lastUsed: .date(old)),
                AppFact(name: "Open", bytes: 9_000, lastUsed: .date(old), running: true),
                AppFact(name: "Fresh", bytes: 9_000, lastUsed: .date(now.addingTimeInterval(-86_400))),
                AppFact(name: "NoRecord", bytes: 9_000, lastUsed: .unknown),
            ])
        let unused = try #require(UnusedApps.find(facts))
        #expect(unused.count == 2 && unused.bytes == 6_000 && unused.biggest == ["Big", "Small"])
    }

    @Test func undatedAppsGiveNoAnswer() {
        let facts = AppFacts(takenAt: now, apps: [AppFact(name: "A", bytes: 1, lastUsed: .unknown)])
        #expect(UnusedApps.find(facts) == nil)
    }
}
