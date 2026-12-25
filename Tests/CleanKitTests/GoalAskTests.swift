import Foundation
import Testing

@testable import CleanKit

@Suite struct GoalAskTests {
    private func item(_ name: String, _ gb: Double, _ tier: Tier = .junk) -> Item {
        var m = Measure()
        m.bytes = UInt64(gb * 1e9)
        return Item(
            path: "/Users/me/Library/Caches/\(name)", rule: "caches.\(name)", name: name, group: "Caches", bucket: "caches",
            cost: .rebuild, tier: tier, reasons: ["old"], measure: m)
    }

    private func ask(_ items: [Item], _ q: String) async -> AskAnswer {
        let context = AskContext(report: Report(scannedAt: 0, seconds: 1, items: items), rules: [], now: 3600)
        return await AskEngine.preanswer(q, context: context) ?? AskAnswer(text: "none", items: [], source: .rules)
    }

    @Test func readsTheSizeAskedFor() {
        #expect(GoalAnswer.bytes("I need 20 GB") == 20_000_000_000)
        #expect(GoalAnswer.bytes("free up 1.5tb please") == 1_500_000_000_000)
        #expect(GoalAnswer.bytes("can you free 500 mb") == 500_000_000)
        #expect(GoalAnswer.bytes("make room for 8 gigs") == 8_000_000_000)
    }

    @Test func ignoresQuestionsThatOnlyMentionASize() {
        #expect(GoalAnswer.bytes("Is a 20 GB file safe to delete?") == nil)
        #expect(GoalAnswer.bytes("I need space") == nil)
        #expect(GoalAnswer.bytes("free up /Users/me/Library 20 GB") == nil)
        #expect(GoalAnswer.bytes("I need 1 MB") == nil)
        // A size of memory is no space to get back from files.
        for question in [
            "I need to know why Chrome uses 8 GB of memory", "free up 8 GB of RAM", "how much memory do I need, 32 GB?",
        ] { #expect(GoalAnswer.bytes(question) == nil, "\(question)") }
        #expect(GoalAnswer.bytes("free 8 GB") == 8_000_000_000)
        #expect(GoalAnswer.bytes("my memory is full, free up 20 GB") == 20_000_000_000)
    }

    @Test func takesTheFewestItemsAndTheSnuggestLast() {
        let plan = GoalAnswer.plan(
            [item("a", 60), item("b", 12), item("c", 9), item("d", 3)].map { $0 }, goal: 20_000_000_000)
        // 60 alone reaches it, but a 12 + 9 pair is not fewer: one item. The snuggest single item that reaches 20 is 60.
        #expect(plan.items.map(\.name) == ["a"])
        let two = GoalAnswer.plan([item("b", 12), item("c", 9), item("d", 3)], goal: 20_000_000_000)
        #expect(two.items.map(\.name) == ["b", "c"] && two.sum >= 20_000_000_000)
    }

    @Test func swapsTheLastItemForASnugOne() {
        let plan = GoalAnswer.plan([item("big", 15), item("huge", 70), item("snug", 6), item("tiny", 1)], goal: 20_000_000_000)
        #expect(plan.items.map(\.name) == ["huge"])
        let tight = GoalAnswer.plan([item("x", 15), item("y", 14), item("z", 6)], goal: 20_000_000_000)
        #expect(tight.items.map(\.name) == ["x", "z"] && tight.sum == 21_000_000_000)
    }

    @Test func reachedPlanHoldsOnlySafeItems() async {
        let answer = await ask([item("a", 15), item("b", 9), item("ask", 40, .review)], "I need 20 GB")
        #expect(answer.items.map(\.name) == ["a", "b"])
        #expect(answer.items.allSatisfy { $0.verdict == .safe })
        #expect(answer.text.contains("enough for the 20.0 GB") || answer.text.contains("enough for the 20 GB"))
        #expect(answer.next == .clean)
    }

    @Test func shortPlanSaysSoAndListsDecisionsApart() async {
        let answer = await ask([item("a", 3), item("hold", 40, .review)], "I need 20 GB")
        #expect(answer.text.contains("Everything that is safe to clean reaches"))
        #expect(answer.items.first?.verdict == .safe)
        #expect(answer.items.contains { $0.name == "hold" && $0.verdict != .safe })
    }

    @Test func startersCarryNumbersAndFillWithDefaults() {
        let state = AskState(
            safeBytes: 3_400_000_000, freeBytes: 20_000_000_000, totalBytes: 500_000_000_000, unusedApps: 7, uptimeDays: 20)
        let picked = AskStarters.pick(state)
        #expect(picked.count == 4)
        #expect(picked.first?.question == "I need 20 GB")
        #expect(picked.contains { $0.text == "Free 3.4 GB safely" })
        let plain = AskStarters.pick(AskState())
        #expect(plain.count == 4 && Set(plain.map(\.question)).count == 4)
    }
}
