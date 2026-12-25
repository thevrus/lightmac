import CleanKit
import Foundation
import Testing

@testable import ClmApp

private func record(_ id: String, gb: UInt64, day: Double, undone: Bool = false) -> RemovalRecord {
    RemovalRecord(
        id: id, date: Date(timeIntervalSince1970: day * 86_400),
        moved: [MovedItem(original: "/a/\(id)", trashed: "/t/\(id)", bytes: gb * 1_000_000_000)],
        refused: [], undone: undone)
}

@Test func lifetimeTotalLeavesOutWhatUndoPutBack() {
    let total = LifetimeTotal([record("a", gb: 4, day: 300), record("b", gb: 3, day: 10), record("c", gb: 50, day: 5, undone: true)])
    #expect(total.bytes == 7_000_000_000)
    #expect(total.since == Date(timeIntervalSince1970: 10 * 86_400))
    #expect(total.undos == 1)
    #expect(total.shown)
}

@Test func oneUndoReadsAsOnce() {
    func note(undos: Int) -> String? {
        LifetimeTotal((0..<undos).map { record("u\($0)", gb: 1, day: 5, undone: true) }).note
    }
    #expect(note(undos: 0) == nil)
    #expect(note(undos: 1) == "Undo used once")
    #expect(note(undos: 3) == "Undo used 3 times")
}

@Test func lifetimeTotalStaysHiddenUnderFiveGigabytes() {
    #expect(!LifetimeTotal([record("a", gb: 4, day: 1)]).shown)
    #expect(!LifetimeTotal([]).shown)
}

@Test func lifetimeShareTextNamesNoFile() {
    let text = LifetimeTotal([record("secret-project", gb: 9, day: 1)]).shareText
    #expect(!text.contains("secret-project"))
    #expect(text.contains("lightmac.app"))
}
