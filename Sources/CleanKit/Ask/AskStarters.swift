// The questions Ask offers before anyone types: four, picked from what is true of this Mac right now, each carrying
// its own number. Pure: the app hands over what it already knows and nothing here reads a disk.
import Foundation

public struct AskStarter: Sendable, Equatable {
    public var symbol: String
    /// What the button says, with its number.
    public var text: String
    /// What is asked when it is pressed: always a plain question the engine answers by its words.
    public var question: String
}

public struct AskState: Sendable, Equatable {
    public var safeBytes: UInt64?
    public var freeBytes: UInt64?
    public var totalBytes: UInt64?
    public var unusedApps: Int?
    public var uptimeDays: Int?

    public init(
        safeBytes: UInt64? = nil, freeBytes: UInt64? = nil, totalBytes: UInt64? = nil, unusedApps: Int? = nil, uptimeDays: Int? = nil
    ) {
        self.safeBytes = safeBytes
        self.freeBytes = freeBytes
        self.totalBytes = totalBytes
        self.unusedApps = unusedApps
        self.uptimeDays = uptimeDays
    }
}

public enum AskStarters {
    /// The disk is short below this share free.
    static let lowFree = 0.15
    /// Past this many days without a restart, slowness is a fair first question.
    static let longUptime = 14

    public static func pick(_ s: AskState) -> [AskStarter] {
        var out: [AskStarter] = []
        if let free = s.freeBytes, let total = s.totalBytes, total > 0, Double(free) / Double(total) < lowFree {
            out.append(AskStarter(symbol: "internaldrive", text: "I need 20 GB", question: "I need 20 GB"))
        }
        if let safe = s.safeBytes, safe > 0 {
            out.append(AskStarter(symbol: "trash", text: "Free \(safe.bytesText) safely", question: "What can I delete safely?"))
        }
        if let days = s.uptimeDays, days >= longUptime {
            out.append(AskStarter(symbol: "gauge.with.needle", text: "Up \(days) days: how is my Mac?", question: "How is my Mac doing?"))
        }
        if let n = s.unusedApps, n > 0 {
            out.append(
                AskStarter(
                    symbol: "square.grid.2x2", text: "\(n) \(n == 1 ? "app" : "apps") you don't use",
                    question: "Which apps don't I use?"))
        }
        let rest = [
            AskStarter(symbol: "trash", text: "What can I delete safely?", question: "What can I delete safely?"),
            AskStarter(symbol: "internaldrive", text: "What is taking the most space?", question: "What is taking the most space?"),
            AskStarter(symbol: "battery.50percent", text: "What's killing my battery?", question: "What's killing my battery?"),
            AskStarter(
                symbol: "antenna.radiowaves.left.and.right", text: "What's using my network?", question: "What's using my network?"),
            AskStarter(symbol: "square.grid.2x2", text: "Which apps don't I use?", question: "Which apps don't I use?"),
        ]
        for starter in rest where !out.contains(where: { $0.question == starter.question }) { out.append(starter) }
        return Array(out.prefix(4))
    }
}
