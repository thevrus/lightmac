import Foundation
import Testing

@testable import CleanKit

private let gb: UInt64 = 1 << 30

private func item(_ path: String, _ tier: Tier, _ size: UInt64, _ name: String, rule: String = "r") -> Item {
    var m = Measure()
    m.bytes = size * gb
    return Item(
        path: path, rule: rule, name: name, group: "", bucket: "caches", cost: .rebuild, tier: tier, reasons: [], rebuild: nil, measure: m)
}

/// The Mac in the picture that showed the mistake: the biggest items need a decision.
private let decide = [
    item("/h/.ollama/models", .review, 49, "Ollama models", rule: "ollama.models"),
    item("/h/dev/rocket/target", .review, 32, "Rust target directories", rule: "rust.target"),
    item("/h/.Trash", .review, 20, "Trash", rule: "trash"),
]
private let safe = [
    item("/h/Library/Caches/Homebrew", .cold, 8, "Homebrew downloads", rule: "brew.cache"),
    item("/h/Library/Logs", .junk, 1, "Logs", rule: "logs"),
]

private func context(_ items: [Item]) -> AskContext {
    AskContext(report: Report(scannedAt: 1_000_000, seconds: 1, items: items), now: 1_000_100)
}

private let wordings = [
    "What can I delete safely?", "what can i safely delete", "What is safe to delete?", "what's safe to remove?", "WHAT IS SAFE TO ERASE",
    "Which files can I remove without any problem?", "is there anything I can throw away?", "What can I get rid of?",
    "how do I free up space?", "How can I make more space on my Mac?", "help me clean up my disk", "clean my mac", "clean everything",
    "what junk do I have?", "What trash can I delete?", "what don't I need?", "Show me stuff I don't need", "can I delete something?",
    "what can go?", "which caches can I clear?", "what could I wipe", "What logs can I delete?", "tell me what to delete",
    "my disk is full, what should I delete?", "what can I delete to make my Mac faster?", "What can I purge right now", "anything useless?",
    "what is taking space that I can delete?", "explain what I can safely remove", "why is my disk full and what can I delete?",
    "What can I delete to increase free space?", "What can I safely delete to refresh my Mac?",
    "Which files that haven't changed in years can I delete?", "How do I get more storage?", "I'm low on disk, what should go?",
    "What can I delete to free up memory?", "how do I get more room",
    "What can I safely delete before the update?", "delete", "free up space please", "i need more space",
]

@Test(arguments: wordings) func everyWordingLeadsWithWhatIsSafe(_ question: String) async {
    let context = context(decide + safe)
    // The words send it to the scan; a live fact or a refusal would answer something else.
    #expect(await AskEngine.preanswer(question, context: context) == nil)
    // Whatever the model makes of it, and whatever it picks.
    for kind in ["safe", "explain", "overview", "grew", "fresh", "other", "hello", "nonsense"] {
        let answer = await AskEngine.answer(kind: kind, paths: decide.map(\.path), question: question, context: context)
        #expect(
            answer.text.hasPrefix("\(AskTools.size(9 * gb)) is safe to clean. It goes to the Trash. You can undo."),
            "\(kind): \(answer.text)")
        #expect(answer.items.map(\.verdict) == [.safe, .safe, .decide, .decide, .decide])
        #expect(answer.next == .clean)
        // Nothing is free until the Trash is emptied, so the answer never says it is.
        #expect(!answer.text.lowercased().contains("free"))
    }
    #expect(await RuleAsker(context: context).answer(question).next == .clean)
}

@Test(arguments: wordings) func whenNothingIsSafeThatComesFirst(_ question: String) async {
    let answer = await AskEngine.answer(kind: "explain", paths: [decide[0].path], question: question, context: context(decide))
    #expect(answer.text.hasPrefix("Nothing is safe to clean right now. \(AskTools.size(101 * gb)) in 3 items needs your decision"))
    #expect(answer.items.map(\.verdict) == [.decide, .decide, .decide] && answer.next == nil)
}

@Test(arguments: [
    "Can I delete my Ollama models?", "is rocket safe to delete?", "what are Ollama models and can I delete them?",
    "can I remove /h/.ollama/models",
    "how do I delete the Rust target directories?",
]) func aQuestionThatNamesAnItemIsAboutThatItem(_ question: String) async {
    let tools = AskTools(context(decide + safe))
    #expect(!SafeQuestion.asked(question, tools) || RuleAsker(context: tools.context).named(question, tools) != nil)
}

@Test(arguments: [
    "how do I lose weight?", "how do I clear my throat", "what is taking the most space?", "why is my disk full?",
    "which apps don't I use?",
    "how much free space do I have?", "any leftovers?", "What grew since the last scan?", "is my documents folder safe to delete?",
]) func otherQuestionsStayWhatTheyAre(_ question: String) async {
    #expect(!SafeQuestion.isPlain(question) || question.contains("free space"))
    if !question.contains("how do I"), !question.contains("free space") {
        #expect(!SafeQuestion.asked(question, AskTools(context(decide + safe))))
    }
    if question.contains("how do I") { #expect(await AskEngine.preanswer(question, context: context(safe)) == AskEngine.notAnswerable) }
}

/// Clean never takes them, so a total with them in it would promise more than its button gives.
@Test func projectDependenciesAreNotInTheSafeTotal() async {
    let deps = item("/h/dev/shop/node_modules", .cold, 30, "node_modules", rule: "node.modules")
    let answer = await RuleAsker(context: context(safe + [deps])).answer("What can I delete safely?")
    #expect(answer.text.hasPrefix("\(AskTools.size(9 * gb)) is safe to clean. It goes to the Trash. You can undo."))
    #expect(answer.text.contains("\(AskTools.size(30 * gb)) of project dependencies has its own list in Clean."))
    #expect(!answer.items.contains { $0.path == deps.path })
    let only = await RuleAsker(context: context([deps])).answer("What can I delete safely?")
    #expect(only.text.hasPrefix("Nothing is safe to clean right now.") && only.next == nil)
}

/// The short lead promises only the Trash and Undo; it never says the items come back on their own, so data that
/// cannot be made again is never promised to be.
@Test func onlyWhatCanBeMadeAgainIsSaidToBe() async {
    var lost = item("/h/Library/old", .idle, 2, "Old data")
    #expect(!(await RuleAsker(context: context(safe)).answer("what can go?").text.contains("again")))
    lost.cost = .data
    let answer = await RuleAsker(context: context(safe + [lost])).answer("what can go?")
    #expect(answer.text.contains("is safe to clean. It goes to the Trash. You can undo.") && !answer.text.contains("again"))
}

/// A question about growth or a fresh Mac keeps its own answer, also beside a word for removing.
@Test(arguments: ["what grew since the last scan that I can delete?", "can I delete leftovers?", "can I delete what's new?"])
func whatGrewIsNotTheSafeList(_ question: String) {
    #expect(!SafeQuestion.asked(question, AskTools(context(decide + safe))))
}

@Test(arguments: ["what is using my memory?", "what can I remove from RAM?", "clean up my memory"])
func liveMemoryStaysLive(_ question: String) {
    #expect(AskRouter.route(question, tools: AskTools(context(safe))) == .activity([.memory]))
}
