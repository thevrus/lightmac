// The answers behind Ask's slash commands. Each is the one a plain question gets, written by code from the tiers and
// live facts: no on-device model has a part in it.
import Foundation

public enum AskTopic: String, CaseIterable, Sendable {
    case clean, space, review, apps, startup, health

    /// Answered from the scan, so without one there is nothing to say.
    public var needsScan: Bool {
        switch self {
        case .clean, .space, .review: true
        case .apps, .startup, .health: false
        }
    }
}

extension AskEngine {
    /// `filter` narrows the topics that list things; the others ignore it.
    public static func answer(_ topic: AskTopic, filter: String = "", context: AskContext) async -> AskAnswer {
        let rules = RuleAsker(context: context)
        let facts = FactsAnswerer(context: context)
        switch topic {
        case .clean: return await rules.scanned { await rules.safeWithTrash($0) }
        case .space: return await rules.scanned { await rules.overviewWithTrash($0) }
        case .review: return rules.review(filter)
        case .apps where filter.isEmpty: return await facts.answer([.heaviestApps, .unusedApps], question: "")
        case .apps: return facts.apps(named: filter, in: await context.facts?.apps())
        case .startup: return StartupAnswer.answer(await context.startup?())
        case .health: return await facts.answer([.system], question: "")
        }
    }
}

extension RuleAsker {
    /// `body`'s answer from the scan, or the one that asks for a scan first.
    func scanned(_ body: (AskTools) async -> AskAnswer) async -> AskAnswer {
        guard context.report != nil else {
            return AskAnswer(text: "There is no scan yet. Scan first, then ask again.", items: [], source: .rules)
        }
        return await body(AskTools(context))
    }

    /// Everything only the user can decide about, biggest first.
    func review(_ filter: String = "") -> AskAnswer {
        guard context.report != nil else {
            return AskAnswer(text: "There is no scan yet. Scan first, then ask again.", items: [], source: .rules)
        }
        let all = AskTools(context).biggest(.needsDecision, limit: .max)
        let found = all.filter { filter.isEmpty || AskEngine.matches(filter, [$0.name, Paths.tilde($0.path)]) }
        guard !found.isEmpty else {
            return AskAnswer(
                text: all.isEmpty ? "Nothing needs your decision." : "Nothing that needs your decision matches \u{201C}\(filter)\u{201D}.",
                items: [], source: .rules)
        }
        let size = AskTools.size(found.reduce(0) { $0 + $1.bytes })
        var text =
            "\(size) in \(count(found.count, "item")) needs your decision. LightMac never takes \(found.count == 1 ? "it" : "these") by itself."
        if found.count > 8 { text += " The biggest 8 are listed." }
        return AskAnswer(text: text, items: found.prefix(8).map(AskItem.init), source: .rules)
    }
}

extension AskEngine {
    public static func matches(_ filter: String, _ texts: [String]) -> Bool {
        texts.contains { $0.localizedCaseInsensitiveContains(filter) }
    }
}

extension FactsAnswerer {
    /// The size and last use of the apps whose name holds `name`.
    func apps(named name: String, in facts: AppFacts?) -> AskAnswer {
        guard let facts, !facts.apps.isEmpty else {
            return AskAnswer(text: "I could not read the installed apps.", items: [], source: .rules)
        }
        let found = facts.apps.filter { AskEngine.matches(name, [$0.name]) }.sorted { ($0.bytes ?? 0) > ($1.bytes ?? 0) }
        guard !found.isEmpty else {
            return AskAnswer(text: "No installed app matches \u{201C}\(name)\u{201D}.", items: [], source: .rules, next: .uninstall)
        }
        let lines = found.prefix(5).map { app in
            var used = "no record of when it was last used"
            if case .date(let d) = app.lastUsed { used = "last used \(day(d))" }
            if app.running { used = "running now" }
            return "\(app.name): \(sizeOrDash(app.bytes)), \(used)."
        }
        let more = found.count > 5 ? ["\(found.count - 5) more match."] : []
        return AskAnswer(
            text: (lines + more).joined(separator: "\n"), items: [], source: .rules,
            facts: block(Gathered(processes: nil, power: nil, apps: facts, system: nil, asked: [.apps])), next: .uninstall)
    }
}
