// Ask your Mac: picks who answers, and turns the model's picks into an answer written by code.
import Foundation

public enum AskEngine {
    /// The on-device model when this Mac has it, the built-in rules otherwise.
    public static func asker(_ context: AskContext, useModel: Bool = true) -> any Asker {
        guard useModel else { return RuleAsker(context: context, reason: "turned off for this question") }
        #if canImport(FoundationModels)
            if #available(macOS 26.0, *) { return ModelAsker(context: context) }
        #endif
        return RuleAsker(context: context, reason: "it needs macOS 26 or later with Apple Intelligence")
    }

    /// Where `clm ask` gets the scan from. It never scans on its own: a scan
    /// reads the whole home folder and saves the index, so it needs to be asked for.
    public enum ScanSource: Equatable, Sendable { case saved, scanNow, none }

    public static func scanSource(hasSaved: Bool, scanRequested: Bool) -> ScanSource {
        scanRequested ? .scanNow : hasSaved ? .saved : .none
    }

    /// Who is asking. `clm ask` never scans on its own, so it asks for one only where the answer is nothing without it.
    /// The app scans by itself, so it also does where a scan makes the answer whole.
    public enum Surface: Sendable { case app, cli }

    /// Whether the question needs a scan to be answered. Live questions, and ones Ask cannot answer, do not.
    public static func needsScan(_ question: String, context: AskContext, for surface: Surface) async -> Bool {
        let tools = AskTools(context)
        // "I need 20 GB" is planned from the scan, whatever else its words are about.
        if surface == .app, GoalAnswer.bytes(question) != nil { return true }
        var route = AskRouter.route(question, tools: tools)
        // Only the app looks: `clm ask` answers such a question without a scan, as it always did.
        if surface == .app, case .appInfo(let query, let askInstalled) = route {
            route = reroute(question, query: query, askInstalled: askInstalled, apps: await context.facts?.apps(), tools: tools) ?? route
        }
        switch route {
        case .subject, .scan: return true
        case .checkup: return surface == .app
        case .facts, .activity, .notAnswerable, .smallTalk, .systemData, .startup, .brewServices, .accessories, .appInfo, .identity,
            .updates, .history, .duplicates:
            return false
        }
    }

    /// Whether the question itself asks for the fresh Mac score. Reading it walks the home folder,
    /// so the model cannot decide to.
    public static func wantsFresh(_ question: String) -> Bool { RuleAsker.intent(question) == .fresh }

    /// The full checkup: the last scan, the Trash, what starts by itself, the battery and the disk,
    /// from what Ask already has. For `/checkup`, which has no question for the router to route.
    public static func checkup(context: AskContext) async -> AskAnswer {
        await CheckupAnswer.answer(context)
    }

    /// Turns what the model returned into an answer. The model returns two things only, and
    /// neither is ever shown: a kind, which picks the built-in answer to write, and paths,
    /// which count only when each is exactly an item of the scan. Every word of the answer and
    /// every verdict is written by `RuleAsker` from the tiers, so no wording of the model can
    /// call an item safe. An unknown kind gets the built-in answer for the question.
    static func answer(kind: String, paths: [String], question: String, context: AskContext) async -> AskAnswer {
        let rules = RuleAsker(context: context), tools = AskTools(context)
        // What is safe is never the model's to say, and the items it picked would push the safe ones out of sight.
        if rules.named(question, tools) == nil, SafeQuestion.asked(question, tools) { return await rules.answer(question) }
        guard let intent = RuleAsker.Intent(rawValue: kind) else {
            var answer = await rules.answer(question)
            answer.note = "Answered by LightMac, not the AI."
            return answer
        }
        var seen = Set<String>()
        let picked = paths.prefix(8).compactMap(tools.item(at:)).filter { seen.insert($0.path).inserted }
        // "Explain" with no item of the scan picked: the built-in answer finds what the question names.
        if intent == .explain && picked.isEmpty { return await rules.answer(question) }
        var answer = await rules.compose(intent, picked: picked)
        answer.source = .model
        return answer
    }
}

/// Reads the fresh Mac score at most once for a question, and remembers what it read.
actor FreshOnce {
    private let read: @Sendable () async -> FreshSummary?
    private var task: Task<FreshSummary?, Never>?
    private(set) var seen: FreshSummary?

    init(_ read: @escaping @Sendable () async -> FreshSummary?) { self.read = read }

    func get() async -> FreshSummary? {
        if task == nil { task = Task { [read] in await read() } }
        let value = await task!.value
        seen = value
        return value
    }
}
