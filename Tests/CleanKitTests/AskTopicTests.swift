import Testing

@testable import CleanKit

/// `/clean` and `/space` give what the plain questions they stand for get, without going through the word router.
@Test func slashCommandsAnswerAsTheirQuestions() async {
    var m = Measure()
    m.bytes = 2_000_000_000
    let items = [
        Item(
            path: "/Users/me/Library/Caches/com.example.app", rule: "caches.app", name: "Example cache", group: "Caches",
            bucket: "caches", cost: .rebuild, tier: .junk, reasons: ["unused for 40 days"], measure: m),
        Item(
            path: "/Users/me/Movies/big.mov", rule: "user.big", name: "big.mov", group: "Big files", bucket: "files", cost: .data,
            tier: .review, reasons: ["a big file"], measure: m),
    ]
    for report in [Report(scannedAt: 0, seconds: 1, items: items), nil] {
        let context = AskContext(report: report, rules: [], now: 3600)
        let rules = RuleAsker(context: context)
        for (topic, question) in [(AskTopic.clean, "What can I delete safely?"), (.space, "What is taking the most space?")] {
            let direct = await AskEngine.answer(topic, context: context)
            let routed = await rules.answer(question)
            #expect(direct == routed, "\(topic)")
        }
    }
}
