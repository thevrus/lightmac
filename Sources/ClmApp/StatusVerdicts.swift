import CleanKit
import Foundation

/// The verdict a Status card's note leads with: what is going on, in plain words, and when something is wrong, the app
/// that causes it, before the figure ("Busy: Google Chrome · 45%"). The idea is Wavebug's ("Your Wi-Fi is fine; the
/// delay is from your provider"); no code is taken from it. Each verdict reads only what its card already holds:
/// the per-app figures come from the app reading Status takes every five seconds while it is on screen.
/// The figure goes after the last " · ", which the card keeps whole when a long app name is cut.
enum StatusVerdict {
    /// One app using a quarter of the whole Mac's CPU or GPU is working hard. Under that, no app is to blame.
    static let hardShare = 0.25
    /// The whole chip at least this busy with no one app at `hardShare`: many apps at once.
    static let busyWhole = 0.7
    /// Down and up together at this rate or more, the network is busy and the note names who uses it: 500 KB/s,
    /// about 4 Mbps, enough to slow a video call.
    static let busyNetwork: Double = 500_000
    /// An app moving less than this is never named as the network's hog: 50 KB/s is a chat app, not a cause.
    static let leastNetwork: Double = 50_000

    struct Note {
        var text: String
        /// The app the note names, so the card can offer to quit it. Nil when nothing is wrong.
        var lead: ActivityApp?
        /// The verdict alone ("Busy"), where the app is named beside it: a Status card lists the app in a row of its own.
        var word = ""
    }

    /// CPU or GPU. `apps` nil: no app reading yet, so nothing is said. `share` is an app's part of the whole chip,
    /// 0...1; `whole` is the chip's own reading, nil when macOS gives none.
    static func load(apps: [ActivityApp]?, whole: Double?, share: (ActivityApp) -> Double) -> Note {
        guard let apps else { return Note(text: "") }
        if let top = apps.max(by: { share($0) < share($1) }), share(top) >= hardShare {
            return Note(text: L10n.t("Busy: %@", top.name) + " · " + ActivityCards.percent(share(top)), lead: top, word: L10n.t("Busy"))
        }
        let all = whole ?? (apps.isEmpty ? nil : apps.reduce(0) { $0 + share($1) })
        guard let all else { return Note(text: "") }
        if all >= busyWhole { return Note(text: L10n.t("Busy: many apps") + " · " + ActivityCards.percent(all)) }
        return Note(text: "")
    }

    /// Memory, by macOS's own pressure: plenty free while it says normal; when it warns, the app holding the most.
    static func memory(apps: [ActivityApp]?, pressure: MemoryPressure?, used: UInt64?, total: UInt64?) -> Note {
        guard let pressure else { return Note(text: used.map { L10n.t("%@ used", $0.memoryText) } ?? "") }
        if pressure == .normal {
            guard let used, let total, total > used else { return Note(text: L10n.t("Plenty free")) }
            return Note(text: L10n.t("Plenty free") + " · " + (total - used).memoryText)
        }
        let word = pressure == .tight ? L10n.t("Running low") : L10n.t("Getting full")
        if let top = apps?.max(by: { $0.memoryBytes < $1.memoryBytes }), top.memoryBytes > 0 {
            return Note(text: "\(word): \(top.name) · \(top.memoryBytes.memoryText)", lead: top, word: word)
        }
        return Note(text: word + (used.map { " · " + L10n.t("%@ used", $0.memoryText) } ?? ""))
    }

    /// Network: quiet, or busy and who is moving the most. The card's number is both ways together, so a quiet note says
    /// how much of it is upload. `apps` nil: no per-app rate yet (none read, or the first reading, which has nothing to compare with).
    static func network(apps: [ActivityApp]?, down: Double?, up: Double?, online: Bool) -> Note {
        guard down != nil || up != nil else { return Note(text: "") }
        guard online else { return Note(text: L10n.t("Not connected")) }
        let upText = L10n.t("Up %@", ActivityCards.rate(up ?? 0))
        guard (down ?? 0) + (up ?? 0) >= busyNetwork else { return Note(text: L10n.t("Quiet") + " · " + upText) }
        guard let hog = hog(apps ?? []) else { return Note(text: L10n.t("Busy") + " · " + upText) }
        let sending = (hog.upPerSecond ?? 0) > (hog.downPerSecond ?? 0)
        let rate = ActivityCards.rate(sending ? hog.upPerSecond ?? 0 : hog.downPerSecond ?? 0)
        let verb = sending ? L10n.t("Uploading: %@", hog.name) : L10n.t("Downloading: %@", hog.name)
        return Note(text: verb + " · " + rate, lead: hog, word: L10n.t("Busy"))
    }

    /// The app moving the most over the network, down and up together, when it moves at least `leastNetwork`.
    /// A tie goes by name, so the note never flickers between two equal apps.
    static func hog(_ apps: [ActivityApp]) -> ActivityApp? {
        let ranked = apps.filter { ($0.network ?? 0) >= leastNetwork }.sorted { a, b in
            let x = a.network ?? 0
            let y = b.network ?? 0
            return x != y ? x > y : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        return ranked.first
    }

    /// Temperature: when the Mac is warm or hotter and one app works the CPU hard, that app is named before the fan.
    static func heat(_ heat: Heat?, busiest: ActivityApp?, share: Double, fan: String?) -> Note {
        let warm = heat == .warm || heat == .hot || heat == .veryHot
        guard warm, let busiest, share >= hardShare else { return Note(text: fan ?? "") }
        return Note(
            text: L10n.t("Heated by %@", busiest.name) + (fan.map { " · " + $0 } ?? ""), lead: busiest)
    }

    /// Battery: low and on battery says to plug in; otherwise its state, then where the power comes from.
    static func battery(state: String?, power: String?, percent: Int?, onBattery: Bool) -> String {
        let low = onBattery && (percent ?? 100) < 20
        return [low ? L10n.t("Plug in soon") : state, power].compactMap { $0 }.joined(separator: " · ")
    }
}
