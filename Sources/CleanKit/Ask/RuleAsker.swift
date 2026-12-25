// Every answer is written here, from the tiers. Alone when Apple Intelligence is off or
// unsupported; with the on-device model, the model only picks the kind of answer and the
// items. Only junk, cold and idle items are ever called safe (`AskVerdict.safe`).
import Foundation

public struct RuleAsker: Asker {
    public var context: AskContext
    /// Why the model is not answering, in plain words.
    public var reason: String

    public init(context: AskContext, reason: String = "Apple Intelligence isn't available on this Mac") {
        self.context = context
        self.reason = reason
    }

    public var availability: AskAvailability { .unavailable(reason) }

    public func ask(_ question: String) async -> AskAnswer {
        if let talk = Self.smallTalk(question) { return say(talk, modelReason: reason) }
        // Live facts, a named tool and "I cannot answer that" need no AI: the note would say nothing true.
        if let early = await AskEngine.preanswer(question, context: context) { return early }
        var answer = await answer(question)
        answer.note = "This answer comes from LightMac's built-in rules, because \(reason)."
        return answer
    }

    enum Intent: String, Equatable, CaseIterable { case safe, overview, grew, fresh, explain, hello, about, other }

    /// Greetings and questions about Ask itself, told by their words so they never reach the model or
    /// the scan. Nil for everything else.
    static func smallTalk(_ question: String) -> Intent? {
        let words = question.lowercased().split { !$0.isLetter && $0 != "'" }
            .map { $0.replacingOccurrences(of: "'", with: "") }
        let hello: Set<String> = [
            "hey", "hi", "hello", "hiya", "yo", "sup", "thanks", "thank", "you", "there", "good", "morning", "evening",
        ]
        if let first = words.first, hello.contains(first), first != "you", words.allSatisfy(hello.contains) { return .hello }
        let q = " " + words.joined(separator: " ") + " "
        let about = [
            " who are you ", " what are you ", " are you an ai ", " are you ai ", " model are you ", " ai are you ", " model do you use ",
            " ai do you use ", " what can you do ", " how do you work ", " are you chatgpt ", " are you claude ", " are you apple ",
        ]
        return about.contains(where: q.contains) ? .about : nil
    }

    /// The answers that need no scan. `modelReason` says why the on-device model is not answering; nil when it is.
    func say(_ intent: Intent, modelReason: String? = nil) -> AskAnswer {
        let topics = AskEngine.topics
        let text: String
        switch intent {
        case .hello: text = "Ask me \(topics)."
        case .about:
            let who =
                modelReason.map { "I use LightMac's built-in rules, because \($0)." }
                ?? "I use Apple's on-device model, the one behind Apple Intelligence, to understand your question."
            text =
                "\(who) The sizes and verdicts come from your last scan; CPU, memory, battery and app numbers are read live when you ask. Nothing you type leaves this Mac. Ask me \(topics)."
        default: text = "I can only answer questions about this Mac. Ask me \(topics)."
        }
        return AskAnswer(text: text, items: [], source: modelReason == nil ? .model : .rules)
    }

    /// What the question is after, from its words. Unknown questions get the overview.
    static func intent(_ question: String, explain: Bool = true) -> Intent {
        let q = " " + question.lowercased() + " "
        func has(_ words: [String]) -> Bool { words.contains { q.contains($0) } }
        if has(["grew", "grow", "grown", "since last", "since the last", "changed", "bigger than", "increase", "what's new", "what is new"])
        {
            return .grew
        }
        if has(["fresh", "leftover", "left over", "score"]) { return .fresh }
        if explain, has(["what is ", "what's ", "what are ", "explain", "tell me about", "why is "]),
            !has([" full", "space", "disk", "storage"])
        {
            return .explain
        }
        if has(["delete", "safe", "clean", "remove", "free up", "get rid", "reclaim", "trash"]) { return .safe }
        return .overview
    }

    /// The answer without the "AI is off" note.
    func answer(_ question: String) async -> AskAnswer {
        let tools = AskTools(context)
        guard context.report != nil else {
            return AskAnswer(text: "There is no scan yet. Scan first, then ask again.", items: [], source: .rules)
        }
        // A question that names an item by its path or full name is about that item, whatever else it says.
        if let named = named(question, tools) { return explain(named, among: [named], tools) }
        if SafeQuestion.asked(question, tools) { return await safeWithTrash(tools) }
        var intent = Self.intent(question)
        if intent == .explain {
            if let explained = explain(question, tools) { return explained }
            // It named nothing we know: answer the rest of the question.
            intent = Self.intent(question, explain: false)
        }
        switch intent {
        case .safe: return await safeWithTrash(tools)
        case .grew: return grew(tools)
        case .fresh: return await fresh(tools)
        case .overview, .explain, .hello, .about, .other: return await overviewWithTrash(tools)
        }
    }

    /// The biggest item the question names by its path or its full name.
    func named(_ question: String, _ tools: AskTools) -> Item? {
        let asked = question.lowercased()
        // "What trash can I delete" names no item, even if one is called Trash.
        let open = SafeQuestion.isOpen(question)
        return tools.items.sorted(by: { $0.bytes > $1.bytes }).first(where: {
            asked.contains($0.path.lowercased()) || asked.contains(Paths.tilde($0.path).lowercased())
                || ($0.name.count >= 4 && asked.contains($0.name.lowercased()) && (!open || SafeQuestion.points(at: $0.name, in: question)))
        })
    }

    /// The answer about one tool's items ("should I keep my Xcode stuff"): only its items, by verdict.
    func subject(_ tool: String, _ tools: AskTools) -> AskAnswer {
        let display = ["npm": "npm", "ios": "iOS", "jetbrains": "JetBrains", "vscode": "VS Code"][tool] ?? tool.capitalized
        guard context.report != nil else {
            return AskAnswer(text: "There is no scan yet. Scan first, then ask about \(display) again.", items: [], source: .rules)
        }
        let found = AskRouter.items(of: tool, tools: tools)
        guard !found.isEmpty else {
            return AskAnswer(text: "The last scan found nothing of \(display) on this Mac.", items: [], source: .rules)
        }
        let total = found.reduce(UInt64(0)) { $0 + $1.bytes }
        var text = "\(display) takes \(AskTools.size(total)) in \(count(found.count, "item")) of the last scan."
        let parts: [(AskVerdict, String)] = [
            (.safe, "is safe to clean: it is rebuilt or downloaded again when needed"), (.decide, "needs your decision"),
            (.inUse, "is in use, so keep it for now"), (.keep, "is your data and is never cleaned"),
        ]
        for (verdict, words) in parts {
            let held = found.filter { AskVerdict($0.tier) == verdict }
            guard !held.isEmpty else { continue }
            text += " \(AskTools.size(held.reduce(0) { $0 + $1.bytes })) \(words)"
            text += " (" + names(held.prefix(3)) + ")."
        }
        return AskAnswer(text: text, items: found.prefix(8).map(AskItem.init), source: .rules)
    }

    /// The answer of one kind about the items picked for it. Used for the on-device model's
    /// picks: it chooses the kind and the items, and every word comes from here.
    func compose(_ intent: Intent, picked: [Item]) async -> AskAnswer {
        let picked = picked.filter { !AskTools(context).inTrash($0.path) }
        if [.hello, .about, .other].contains(intent) { return say(intent) }
        let tools = AskTools(context)
        guard context.report != nil else {
            return AskAnswer(text: "There is no scan yet. Scan first, then ask again.", items: [], source: .rules)
        }
        var answer: AskAnswer
        switch intent {
        case .grew: return grew(tools)
        case .fresh: return await fresh(tools)
        case .hello, .about, .other: return say(intent)
        case .explain:
            if let first = picked.first { return explain(first, among: picked, tools) }
            answer = overview(tools)
        case .safe: answer = safe(tools)
        case .overview: answer = overview(tools)
        }
        let cited = picked.map(AskItem.init)
        if !cited.allSatisfy(answer.items.contains) {
            answer.text += " " + about(cited)
            answer.items = Array((cited + answer.items.filter { !cited.contains($0) }).prefix(8))
        }
        // Every answer that gets here is the safe list or the overview.
        answer.text += await trash(tools)
        return answer
    }

    /// One sentence on a set of items, by verdict. It names none of them.
    func about(_ items: [AskItem]) -> String {
        let labels: [(AskVerdict, String)] = [
            (.safe, "safe to clean"), (.decide, "needing your decision"), (.inUse, "in use"), (.keep, "your data and kept"),
        ]
        let parts = labels.compactMap { verdict, words -> String? in
            let held = items.filter { $0.verdict == verdict }
            return held.isEmpty ? nil : "\(AskTools.size(held.reduce(0) { $0 + $1.bytes })) \(words)"
        }
        return "The \(count(items.count, "item")) closest to your question: " + parts.joined(separator: ", ") + "."
    }

    /// What can go: what is safe first, then what only the user can decide about. Project dependencies have a safe
    /// tier but Clean leaves them to their own list, so they are in neither.
    func safe(_ tools: AskTools) -> AskAnswer {
        let (apart, safe) = tools.biggest(.safe, limit: .max).reduce(into: ([Item](), [Item]())) {
            if DependencyGroup.isDependencyFolder($1.path) { $0.0.append($1) } else { $0.1.append($1) }
        }
        let decide = tools.biggest(.needsDecision, limit: 5)
        func size(_ items: [Item]) -> String { AskTools.size(items.reduce(0) { $0 + $1.bytes }) }
        var text: String
        if safe.isEmpty {
            text = "Nothing is safe to clean right now."
            let t = tools.total(.needsDecision)
            if t.count > 0 {
                text += " \(AskTools.size(t.bytes)) in \(count(t.count, "item")) needs your decision: look at each one before it goes."
            }
        } else {
            // What is safe comes from the tier alone (`AskVerdict`), never from the model's words.
            text = "\(size(safe)) is safe to clean. It goes to the Trash. You can undo."
            // The list shows eight: the headline counts them all, so it says where the rest is.
            if safe.count > 8 { text += " The 8 biggest are below; the rest is in Clean." }
            text += needsDecision(tools)
        }
        if !apart.isEmpty { text += " \(size(apart)) of project dependencies has its own list in Clean." }
        return AskAnswer(
            text: text, items: (safe.prefix(8) + decide).map(AskItem.init), source: .rules, next: safe.isEmpty ? nil : .clean)
    }

    func overview(_ tools: AskTools) -> AskAnswer {
        let all = tools.total(.all), safe = tools.total(.safe), top = tools.biggest(.all, limit: 8)
        guard all.count > 0 else {
            return AskAnswer(text: "The scan found nothing worth cleaning.", items: [], source: .rules)
        }
        var text = "The scan found \(AskTools.size(all.bytes)) in \(count(all.count, "item")). "
        text += safe.count > 0 ? "\(AskTools.size(safe.bytes)) of it is safe to clean." : "None of it is safe to clean right now."
        text += needsDecision(tools)
        let inUse = tools.total(.inUse), kept = tools.total(.protected)
        if inUse.count > 0 { text += " \(AskTools.size(inUse.bytes)) is in use and stays for now." }
        if kept.count > 0 { text += " \(AskTools.size(kept.bytes)) is your data and is never cleaned." }
        text += " The biggest: " + names(top.prefix(3), verdicts: true) + "."
        return AskAnswer(text: text, items: top.map(AskItem.init), source: .rules, next: .analyze)
    }

    func grew(_ tools: AskTools) -> AskAnswer {
        guard let grown = tools.grew(limit: 8) else {
            return AskAnswer(
                text: "I have only one scan, so there is nothing to compare with yet. Scan again and ask once more.", items: [],
                source: .rules)
        }
        guard !grown.isEmpty else {
            return AskAnswer(text: "Nothing grew since the scan before.", items: [], source: .rules)
        }
        let total = grown.reduce(0) { $0 + $1.grewBy }
        let parts = grown.prefix(3).map { g in
            "\(g.item.name) (\(g.isNew ? "new, " : "+")\(AskTools.size(g.grewBy)), \(Self.short(g.item.verdict)))"
        }
        let text =
            "Since the scan before, \(count(grown.count, "item")) grew by \(AskTools.size(total)) in total. The most: "
            + parts.joined(separator: ", ") + "."
        return AskAnswer(text: text, items: grown.map(\.item), source: .rules)
    }

    func fresh(_ tools: AskTools) async -> AskAnswer {
        guard let fresh = await tools.fresh() else {
            return AskAnswer(text: "The fresh Mac score is not available here.", items: [], source: .rules)
        }
        var text =
            "A fresh Mac would not have \(AskTools.size(fresh.score.bytes)) in \(count(fresh.score.items, "item")) that no installed app or tool owns. These are leftovers to look at, not a list that is safe to delete: decide for each one."
        if !fresh.top.isEmpty {
            text +=
                " The biggest: "
                + fresh.top.prefix(3).map { "\(Paths.tilde($0.path)) (\(AskTools.size($0.bytes)))" }.joined(separator: ", ") + "."
        }
        return AskAnswer(text: text, items: [], source: .rules)
    }

    /// Explains the item or rule the question names, or nil when it names none.
    func explain(_ question: String, _ tools: AskTools) -> AskAnswer? {
        for word in Self.subjects(question) {
            let found = tools.find(word)
            if let item = found.first { return explain(item, among: found, tools) }
            if let note = tools.rules(matching: word).first {
                // No item, so no tier: the rule's own words ("safe to drop") are not repeated.
                return AskAnswer(text: "\(note.name): the last scan found none of it on this Mac.", items: [], source: .rules)
            }
        }
        return nil
    }

    func explain(_ item: Item, among found: [Item], _ tools: AskTools) -> AskAnswer {
        var text = "\(item.name) at \(Paths.tilde(item.path)) takes \(AskTools.size(item.bytes)). "
        // A rule's own words ("entries for deleted projects are safe to drop") are only repeated for
        // an item whose tier is safe.
        if AskVerdict(item.tier) == .safe, let about = tools.rule(id: item.rule).flatMap({ $0.description ?? $0.recommend }) {
            text += about.trimmedSentence + " "
        }
        text += Self.sentence(AskVerdict(item.tier), tier: item.tier)
        // "Needs your decision" was just said; it is no reason of its own.
        let why = item.reasons.filter { $0 != "needs your decision" }
        if !why.isEmpty { text += " Why: \(why.joined(separator: "; "))." }
        if let back = item.rebuild ?? tools.rule(id: item.rule)?.rebuild { text += " To get it back: \(back.trimmedSentence)" }
        return AskAnswer(text: text, items: found.prefix(8).map(AskItem.init), source: .rules)
    }

    /// The words of a question that could name an item: paths first, then longer words.
    static func subjects(_ question: String) -> [String] {
        let skip: Set<String> = [
            "what", "whats", "what's", "is", "are", "the", "this", "that", "explain", "tell", "me", "about", "why", "folder", "file",
            "there", "and", "can", "delete", "it", "safe", "for", "does", "what's", "big", "so", "my", "mac", "on", "in", "to", "do",
        ]
        let words = question.split(whereSeparator: { " \t\n\"'?!,".contains($0) }).map(String.init)
        let paths = words.filter { $0.contains("/") || $0.hasPrefix("~") }
        let rest = words.map { $0.trimmingCharacters(in: .punctuationCharacters) }.filter {
            $0.count >= 3 && !skip.contains($0.lowercased())
        }
        return paths + rest
    }

    // MARK: Words

    func needsDecision(_ tools: AskTools) -> String {
        let t = tools.total(.needsDecision)
        return t.count > 0
            ? " Another \(AskTools.size(t.bytes)) in \(count(t.count, "item")) needs your decision and is not part of that." : ""
    }

    /// One line about the Trash, when the scan found things in it: they are left out of every list and total.
    /// The Trash is measured here only, and only when the scan found something in it. An empty Trash gets no line.
    func trash(_ tools: AskTools) async -> String {
        let found = tools.trashed
        guard !found.isEmpty else { return "" }
        let size = await context.trash?() ?? TrashSize(bytes: found.reduce(0) { $0 + $1.bytes })
        guard size.bytes > 0 else { return "" }
        let holds = "\n\nYour Trash holds \(AskTools.size(size.bytes))."
        return size.undoable > 0
            ? holds + " Emptying it gets that space back; what LightMac moved there can't be undone after that."
            : holds + " Empty it in Finder to get that space back."
    }

    /// The answers that list what can go, with the line about the Trash.
    func safeWithTrash(_ tools: AskTools) async -> AskAnswer {
        var answer = safe(tools)
        answer.text += await trash(tools)
        return answer
    }

    func overviewWithTrash(_ tools: AskTools) async -> AskAnswer {
        var answer = overview(tools)
        answer.text += await trash(tools)
        return answer
    }

    func names(_ items: some Sequence<Item>, verdicts: Bool = false) -> String {
        items.map { i in
            "\(i.name) (\(AskTools.size(i.bytes))" + (verdicts ? ", \(Self.short(AskVerdict(i.tier)))" : "") + ")"
        }.joined(separator: ", ")
    }

    func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }

    static func short(_ verdict: AskVerdict) -> String {
        switch verdict {
        case .safe: "safe to clean"
        case .inUse: "in use"
        case .decide: "needs your decision"
        case .keep: "your data, kept"
        }
    }

    static func sentence(_ verdict: AskVerdict, tier: Tier) -> String {
        switch verdict {
        case .safe: "It is safe to clean (\(tier.rawValue): \(tier.meaning))."
        case .inUse: "It is in use (\(tier.rawValue)), so leave it for now."
        case .decide: "It needs your decision: it is not cleaned unless you pick it yourself."
        case .keep: "It is your data and is never cleaned."
        }
    }
}

extension String {
    /// Trimmed, ending in a full stop.
    fileprivate var trimmedSentence: String {
        let t = trimmingCharacters(in: .whitespacesAndNewlines)
        return t.hasSuffix(".") || t.hasSuffix("!") || t.hasSuffix("?") ? t : t + "."
    }
}
