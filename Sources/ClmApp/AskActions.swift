import CleanKit
import Foundation

/// Plain asks that mean “do this one thing”, told by their words before any model sees them: lock the
/// keyboard (or clean the screen) to wipe it, and caffeinate the Mac so it stays awake. The answer
/// changes nothing by itself; its button starts ScreenWipe or KeepAwake, as every other Ask button
/// opens the page where the action lives. Disk cleaning is deliberately not here: “clean my Mac”
/// asks about files, and “lock my Mac” is not this wipe.
enum AskAction: Equatable {
    case wipeScreen, keepAwake

    var step: AskNextStep { self == .wipeScreen ? .screenWipe : .keepAwake }

    /// The words, padded and joined, as AskRouter pads them. Apostrophes drop, so “don’t” is “dont”.
    static func padded(_ question: String) -> String {
        let words = question.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .split { !$0.isLetter && !$0.isNumber && $0 != "'" }
            .map { $0.replacingOccurrences(of: "'", with: "") }
        return " " + words.joined(separator: " ") + " "
    }

    static func intent(_ question: String) -> AskAction? {
        let q = padded(question)
        let inputs = ["keyboard", "trackpad"]
        let surfaces = inputs + ["screen", "display"]
        let lock = inputs.flatMap { noun in ["lock my \(noun)", "lock the \(noun)", "lock \(noun)"] }
        let clean = ["clean", "cleaning", "wipe", "wiping"].flatMap { verb in
            surfaces.flatMap { noun in ["\(verb) my \(noun)", "\(verb) the \(noun)", "\(verb) \(noun)"] }
        }
        if (lock + clean).contains(where: { q.contains(" \($0) ") }) { return .wipeScreen }

        let awake = [
            "caffeinate", "caffeinating", "keep awake", "keep my mac awake", "keep the mac awake",
            "keep this mac awake", "keep my screen on", "keep the screen on", "keep this screen on",
            "keep my mac on", "dont let my mac sleep", "dont let this mac sleep",
            "do not let my mac sleep", "prevent my mac from sleeping", "prevent this mac from sleeping",
            "stop my mac from sleeping",
        ]
        if awake.contains(where: { q.contains(" \($0) ") }) { return .keepAwake }
        return nil
    }

    /// What the ask gets. `awake` is KeepAwake's own state, read when the question is asked.
    func answer(awake: Bool) -> AskAnswer {
        switch self {
        case .wipeScreen:
            return AskAnswer(
                text: "Every screen goes black, so smudges show. Keys, clicks and the trackpad do nothing "
                    + "while it is up, so the keyboard is safe to wipe too. Hold Esc for a second to finish. "
                    + "It is not a lock screen: your Mac stays signed in.",
                items: [], source: .rules, next: step)
        case .keepAwake:
            if awake {
                return AskAnswer(
                    text: "Your Mac is already being kept awake. Turn \u{201C}Keep screen on\u{201D} off in Tools, "
                        + "the menu bar or Command K when you are done, or quit LightMac.",
                    items: [], source: .rules)
            }
            return AskAnswer(
                text: "Click the button and this Mac stays awake until you switch it off or quit LightMac. "
                    + "Use it for a long download, build or presentation.",
                items: [], source: .rules, next: step)
        }
    }
}
