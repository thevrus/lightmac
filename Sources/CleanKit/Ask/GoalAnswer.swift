// "I need 20 GB": the fewest safe items that reach the number, chosen by code from the tiers. The words alone decide
// it, before any model. Only items whose tier is safe (junk, cold, idle) can be in the plan; what needs a decision is
// listed after it, never counted toward the goal and never ticked.
import Foundation

enum GoalAnswer {
    /// The most items one plan lists. Past it the goal is called out of reach rather than a wall of rows.
    static let listMax = 25
    static let smallest: UInt64 = 100_000_000
    static let largest: UInt64 = 100_000_000_000_000

    private static let wants = [
        "i need", "need ", "free up", "free ", "make room", "make space", "get back", "get me", "reclaim", "clear ", "give me",
        "i want", "can you free", "gain ", "save ",
    ]

    /// The size the question asks to get back, in decimal bytes as the app shows sizes: "I need 20 GB", "free up 500mb",
    /// "make room for 1.5 TB". Nil when no size follows a word that asks for space, the question names a path,
    /// or the size is of memory: cleaning files frees none of it.
    static func bytes(_ question: String) -> UInt64? {
        guard !question.contains("/"), !question.contains("~") else { return nil }
        let q = " " + question.lowercased() + " "
        guard wants.contains(where: q.contains) else { return nil }
        // As the router reads it: "memory" with a word of the disk beside it ("my memory is full") is about the disk.
        if AskRouter.topics(question).contains(.memory), !AskRouter.mentionsDiskSpace(AskRouter.padded(question)) { return nil }
        let size = #"(\d+(?:[.,]\d+)?)\s*(tb|terabytes?|gb|gigabytes?|gigs?|g|mb|megabytes?|m)\b"#
        guard let range = q.range(of: size, options: .regularExpression) else { return nil }
        let found = String(q[range])
        let digits = found.prefix { $0.isNumber || $0 == "." || $0 == "," }.replacingOccurrences(of: ",", with: ".")
        guard let value = Double(digits), value > 0 else { return nil }
        let unit = found.dropFirst(digits.count).trimmingCharacters(in: .whitespaces)
        let scale: Double = unit.hasPrefix("t") ? 1e12 : unit.hasPrefix("g") ? 1e9 : 1e6
        let total = value * scale
        guard total >= Double(smallest), total <= Double(largest) else { return nil }
        return UInt64(total)
    }

    /// Biggest first until the goal is met, then the last item swapped for the smallest one that still meets it, so a
    /// goal of 20 GB does not take a 60 GB folder when a 21 GB one is there.
    static func plan(_ safe: [Item], goal: UInt64) -> (items: [Item], sum: UInt64) {
        let sorted = safe.sorted { $0.bytes > $1.bytes }
        var picked: [Item] = []
        var sum: UInt64 = 0
        for item in sorted where sum < goal && picked.count < listMax {
            picked.append(item)
            sum += item.bytes
        }
        guard sum >= goal, let last = picked.last else { return (picked, sum) }
        let before = sum - last.bytes
        let need = goal - before
        let rest = sorted.filter { candidate in !picked.contains { $0.path == candidate.path } }
        if let snug = rest.filter({ $0.bytes >= need }).min(by: { $0.bytes < $1.bytes }), snug.bytes < last.bytes {
            picked[picked.count - 1] = snug
            sum = before + snug.bytes
        }
        return (picked, sum)
    }
}

extension RuleAsker {
    func goal(_ target: UInt64) async -> AskAnswer {
        let tools = AskTools(context)
        guard context.report != nil else {
            return AskAnswer(text: "There is no scan yet. Scan first, then ask again.", items: [], source: .rules)
        }
        let safe = tools.biggest(.safe, limit: .max).filter { !DependencyGroup.isDependencyFolder($0.path) }
        guard !safe.isEmpty else { return await safeWithTrash(tools) }
        let (picked, sum) = GoalAnswer.plan(safe, goal: target)
        let wanted = AskTools.size(target)
        var text: String
        var items = picked
        if sum >= target {
            text =
                "\(count(picked.count, "item")) \(picked.count == 1 ? "frees" : "free") \(AskTools.size(sum)), enough for the \(wanted) you asked for. They go to the Trash. You can undo."
        } else {
            let all = safe.reduce(UInt64(0)) { $0 + $1.bytes }
            text = "Everything that is safe to clean reaches \(AskTools.size(min(sum, all))) of the \(wanted) you asked for."
            text += needsDecision(tools)
            if tools.total(.needsDecision).count > 0 { text += " Look at each one before it goes." }
            items += tools.biggest(.needsDecision, limit: 5)
        }
        text += await trash(tools)
        return AskAnswer(text: text, items: items.map(AskItem.init), source: .rules, next: .clean)
    }
}
