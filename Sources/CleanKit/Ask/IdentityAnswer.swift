// "What Mac do I have", "what macOS version is this": this Mac's model, chip, memory and system version, written
// by code from the identity reading. A question about how the Mac is doing stays the system facts' answer.
import Foundation

enum IdentityAnswer {
    /// `q` is `AskRouter.padded`. The Mac itself asked about, not its health, state or apps.
    static func asked(_ q: String) -> Bool {
        let phrases = [
            "what mac do i have", "which mac do i have", "what kind of mac", "what mac is this", "what computer do i have",
            "macos version", "mac os version", "what version of macos", "what version of mac os", "mac model",
            "how old is my mac", "how old is my macbook", "how old is this mac", "when was my mac made", "what chip does my mac",
        ]
        return phrases.contains { q.contains(" \($0) ") }
    }

    static func answer(_ id: MacIdentity?) -> AskAnswer {
        guard let id else {
            return AskAnswer(
                text: "I cannot read this Mac's model and macOS version here. Status > My Mac shows them.", items: [], source: .rules)
        }
        let ram = id.memoryBytes.map { "\(ActivityAnswer.gb($0)) memory" }
        let os = id.macOSVersion.map { "macOS \($0)" + (id.macOSBuild.map { " (\($0))" } ?? "") }
        let verdict = [id.modelName ?? id.modelID, id.chip, ram, os].compactMap { $0 }.joined(separator: " · ")
        guard !verdict.isEmpty else {
            return AskAnswer(
                text: "I cannot read this Mac's model and macOS version here. Status > My Mac shows them.", items: [], source: .rules)
        }
        var points: [String] = []
        if let boot = id.bootDate {
            points.append("Running for \(HealthWords.uptime(Date().timeIntervalSince(boot))) since the last restart")
        }
        if let made = id.madeAround {
            let year = DateFormatter()
            year.locale = Locale(identifier: "en_US_POSIX")
            year.dateFormat = "yyyy"
            points.append("Made around \(year.string(from: made))")
        }
        return AskAnswer(
            text: ActivityAnswer.compose(verdict + ".", points, []), items: [], source: .rules, facts: "Mac: " + verdict)
    }
}
