// "AirPods battery status?", "my keyboard battery": the charge of a named Bluetooth accessory, never this Mac's own
// battery. Written by code from the connected devices' reported charges. A device that reports nothing is said so,
// with what is connected named instead; this Mac's battery is never substituted for another device's.
import Foundation

enum AccessoriesAnswer {
    /// Device words: the question is about one of these, not about the Mac in the room.
    static let deviceWords = [
        "airpods", "airpod", "beats", "earbuds", "earbud", "buds", "headphones", "headphone", "headset",
        "keyboard", "mouse", "trackpad", "pencil",
    ]
    /// Words that ask for a charge. A device named without one of these is not answered here.
    static let chargeWords = [
        "battery", "batteries", "charge", "charged", "charging", "status", "level", "percent", "percentage", "dead", "dying",
    ]
    /// Words in a question that never name a device.
    static let stopWords: Set<String> = [
        "battery", "batteries", "accessory", "accessories", "bluetooth", "charge", "charged", "charging", "status", "level",
        "percent", "percentage", "dead", "dying", "low", "left", "right", "case", "the", "my", "is", "are", "was", "were",
        "have", "has", "had", "what", "whats", "what's", "how", "much", "many", "when", "where", "which", "whose", "who",
        "do", "does", "did", "can", "could", "would", "you", "please", "tell", "give", "show", "check", "get", "got",
        "and", "or", "in", "on", "of", "a", "an", "it", "its", "this", "that", "save", "saving",
    ]
    /// How a word for headphones finds the device that reports under its own name.
    static let headphoneWords: Set<String> = ["headphones", "headphone", "headset", "earbuds", "earbud", "buds"]
    static let headphoneNames: Set<String> = ["airpods", "beats", "headphones", "headphone", "earbuds", "buds"]

    /// `q` is `AskRouter.padded`. A named accessory asked about a charge, or accessories in general asked about
    /// theirs ("accessory batteries", "bluetooth battery status"). "Apple Watch" is a device; "watch" alone is not.
    static func asked(_ q: String) -> Bool {
        func has(_ words: [String]) -> Bool { words.contains { q.contains(" \($0) ") } }
        let charge = has(chargeWords)
        guard charge else { return false }
        if has(deviceWords) || q.contains(" apple watch ") { return true }
        return has(["accessory", "accessories"]) || q.contains(" bluetooth battery ") || q.contains(" bluetooth batteries ")
    }

    /// `q` is `AskRouter.padded`. This Mac's battery is asked for too, beside the accessory's.
    static func alsoAsksMacBattery(_ q: String) -> Bool {
        ["mac", "macbook", "laptop"].contains { q.contains(" \($0) ") }
            && ["battery", "batteries"].contains { q.contains(" \($0) ") }
    }

    /// The connected accessories the question names, in read order. A generic question ("accessory batteries")
    /// names none and gets them all. The words it names a device by, in the question's order, come back too.
    static func matching(_ batteries: [AccessoryBattery], _ q: String) -> (found: [AccessoryBattery], named: [String]) {
        let words = q.split(separator: " ").map(String.init)
        var named: [String] = []
        for word in words where word.count >= 3 && !stopWords.contains(word) && !named.contains(word) {
            named.append(word)
        }
        if named.isEmpty { return (batteries, named) }
        let found = batteries.filter { battery in
            let nameWords = battery.name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            return named.contains { word in
                nameWords.contains(word)
                    || (headphoneWords.contains(word) && nameWords.contains { headphoneNames.contains($0) })
            }
        }
        return (found, named)
    }

    static func answer(_ batteries: [AccessoryBattery]?, question: String) -> AskAnswer {
        guard let batteries else {
            return AskAnswer(
                text: "I cannot read accessory batteries here. Status > Battery shows the charge of each connected accessory.",
                items: [], source: .rules)
        }
        let q = AskRouter.padded(question)
        let (found, named) = matching(batteries, q)
        var points: [String] = []
        var notes: [String] = []
        if batteries.isEmpty {
            points.append(
                "No connected accessory reports a charge right now. AirPods and other Bluetooth devices report theirs only while connected."
            )
        } else if found.isEmpty {
            let asked = named.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
            points.append(
                "I cannot read a charge for \(asked.isEmpty ? "that device" : asked): no connected accessory with that name "
                    + "reports one. Reporting a charge: " + batteries.map(\.displayName).joined(separator: ", ") + ".")
        } else if found.count == 1, let only = found.first, only.left != nil || only.casePercent != nil {
            if let left = only.left { points.append("Left: \(left)%") }
            if let right = only.right { points.append("Right: \(right)%") }
            if let casePercent = only.casePercent { points.append("Case: \(casePercent)%") }
            if only.charging { notes.append("\(only.displayName) is charging.") }
            if only.low { notes.append("Under 20% wants a charge soon.") }
            return AskAnswer(
                text: ActivityAnswer.compose("\(only.displayName): \(only.percent)%.", points, notes), items: [], source: .rules,
                facts: facts(found))
        } else {
            let lows = found.filter(\.low)
            if !lows.isEmpty {
                notes.append(
                    lows.map(\.displayName).joined(separator: ", ") + (lows.count == 1 ? " is" : " are") + " under 20%: charge soon.")
            }
            let verdict =
                found.count == 1 ? "Your \(found[0].displayName) is at \(found[0].percent)%." : "Connected accessories:"
            // One point per device, name first: "AirPods Pro: left 78%, right 78%, case 100%".
            return AskAnswer(
                text: ActivityAnswer.compose(verdict, found.map(\.line), notes), items: [], source: .rules, facts: facts(found))
        }
        return AskAnswer(text: ActivityAnswer.compose("Accessories:", points, notes), items: [], source: .rules, facts: facts(found))
    }

    static func facts(_ batteries: [AccessoryBattery]) -> String? {
        guard !batteries.isEmpty else { return nil }
        return "Accessories: " + batteries.map(\.line).joined(separator: "; ")
    }
}
