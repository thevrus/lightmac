// "Any updates available", "what's outdated", "is Slack outdated": what is behind its newest version, written by
// code from the updates check. Ask itself updates nothing; the answer points to Updates, where the button is.
import Foundation

enum UpdatesAnswer {
    /// `q` is `AskRouter.padded`. Bare "update" is not counted: Homebrew updating itself keeps its old route.
    static func asked(_ q: String) -> Bool {
        if q.contains(" outdated ") { return true }
        let phrases = [
            "updates available", "available updates", "any updates", "check for updates", "software update",
            "software updates", "app updates", "updates for my apps", "newer version", "newer versions", "are there updates",
        ]
        return phrases.contains { q.contains(" \($0) ") }
    }

    /// Words that ask, never name a thing.
    static let stopWords: Set<String> = [
        "what", "whats", "what's", "any", "anything", "there", "updates", "update", "available", "outdated", "behind",
        "newer", "version", "versions", "latest", "have", "has", "did", "does", "is", "are", "was", "were", "the", "my", "me",
        "check", "for", "software", "app", "apps", "please", "tell", "give", "show", "get", "got", "can", "you", "do", "i",
    ]

    static func answer(_ summary: UpdatesSummary?, question: String) -> AskAnswer {
        guard let summary else {
            return AskAnswer(
                text: "I cannot check for updates here. Apps > Updates shows what is behind its newest version.", items: [],
                source: .rules, next: .updates)
        }
        // (line, how it updates) for every kind, in the order a person would act on them.
        var all: [(line: UpdateLine, how: String)] = summary.brew.map { ($0, "through Homebrew") }
        all += summary.elsewhere.map { ($0, "by itself") }
        all += summary.tools.map { ($0, "command-line tool") }

        let q = AskRouter.padded(question)
        let named = q.split(separator: " ").map(String.init).filter { $0.count >= 4 && !stopWords.contains($0) }
        let asked = all.filter { entry in
            let nameWords = entry.line.name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            return named.contains { nameWords.contains($0) || entry.line.name.lowercased().contains($0) }
        }
        var notes = summary.problems
        if !named.isEmpty {
            if asked.isEmpty {
                notes.append("Apps > Updates shows every app and tool that was checked.")
                return AskAnswer(
                    text: ActivityAnswer.compose(
                        "Nothing you named is behind in what I could read.", [], notes), items: [], source: .rules,
                    next: .updates)
            }
            let points = asked.map { "\($0.line.name): \($0.line.installed) → \($0.line.available) (\($0.how))" }
            let verdict = "\(asked[0].line.name) is behind its newest version."
            return AskAnswer(
                text: ActivityAnswer.compose(verdict, points, notes), items: [], source: .rules, facts: facts(asked), next: .updates)
        }
        if summary.isEmpty {
            let verdict =
                summary.problems.isEmpty
                ? "Nothing is behind that I could read: every app and tool checked is current."
                : "Nothing is behind in what could be read."
            return AskAnswer(
                text: ActivityAnswer.compose(verdict, [], notes), items: [], source: .rules, next: .updates)
        }
        var kinds: [String] = []
        if !summary.brew.isEmpty { kinds.append("\(summary.brew.count) through Homebrew") }
        if !summary.elsewhere.isEmpty { kinds.append("\(summary.elsewhere.count) by themselves") }
        if !summary.tools.isEmpty { kinds.append("\(summary.tools.count) command-line tools") }
        let verdict = "\(all.count) behind: " + kinds.joined(separator: ", ") + "."
        let points = all.map { "\($0.line.name): \($0.line.installed) → \($0.line.available) (\($0.how))" }
        return AskAnswer(
            text: ActivityAnswer.compose(verdict, points, notes, limit: 8), items: [], source: .rules, facts: facts(all),
            next: .updates)
    }

    static func facts(_ entries: [(line: UpdateLine, how: String)]) -> String? {
        guard !entries.isEmpty else { return nil }
        return "Outdated: " + entries.map { "\($0.line.name) \($0.line.installed) → \($0.line.available)" }.joined(separator: "; ")
    }
}
