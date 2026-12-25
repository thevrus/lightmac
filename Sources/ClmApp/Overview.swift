import CleanKit
import SwiftUI

/// Clean's numbers in one place, for the bar under the headline and the rows under it. Nothing in one part is in
/// another: what can go is what the buttons on screen move, and the lists leave out what those buttons take.
struct Overview: Equatable {
    var canGo: UInt64
    /// What could go too, but the user took it out: still its own kind, shown as not selected.
    var notChosen: UInt64 = 0
    var decide: UInt64
    var kept: UInt64
    var free: UInt64
    var total: UInt64

    /// The rest of what is used: the system, apps, your files, the Trash.
    var other: UInt64 {
        let used = total - min(total, free)
        return used - min(used, canGo + notChosen + decide + kept)
    }

    /// Each part means something, so each reads at 3:1 or more on the page and on the bar's track (`ContrastTests`):
    /// blue for what the main button takes, amber for what waits on a decision, and the two greys. Kept has no hue, so it never looks like something to act on.
    /// Not selected is Can go's color as an outline.
    var parts: [StorageBar.Part] {
        [
            .init(name: L10n.t("Can be removed"), bytes: canGo, tone: Hue.blue),
            .init(name: L10n.t("Not selected"), bytes: notChosen, tone: Hue.blue, chosen: false),
            .init(name: L10n.t("Needs your decision"), bytes: decide, tone: Hue.amber),
            .init(name: L10n.t("Kept"), bytes: kept, tone: Look.faint),
            .init(name: nil, bytes: other, tone: Look.barOther),
        ]
    }
}

extension AppModel {
    /// Only once a scan has a result on screen, and the disk said how large it is. The bar is the startup disk: what
    /// the scan found on another volume is in none of its parts.
    var overview: Overview? {
        guard case .found = clean.phase, let plan = clean.plan, let disk = clean.disk else { return nil }
        let sum = { (items: [Item]) in items.filter { Disk.onStartupVolume($0.path) }.reduce(UInt64(0)) { $0 + $1.bytes } }
        let canGo = sum(clean.chosen)
        // Unticked on Clean: still something that can go, so it stays in that kind, shown as not selected.
        let left = plan.items.filter { !clean.isTicked($0) }
        return Overview(
            canGo: canGo, notChosen: sum(left), decide: sum(clean.items(.review)), kept: sum(clean.items(.kept)), free: disk.free,
            total: disk.total)
    }
}

struct CleanOverview: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let overview = app.overview {
            StorageBar(parts: overview.parts, free: overview.free, total: overview.total)
        }
    }
}

/// The Trash is not an item: it is thrown away already. It only says how much is in it, and opens it.
struct TrashRow: View {
    @Environment(AppModel.self) private var app
    var bytes: UInt64

    var body: some View {
        LabeledContent {
            Button(L10n.t("Open Trash")) { app.openURL(URL(fileURLWithPath: Paths.home + "/.Trash")) }
        } label: {
            Text(L10n.t("Trash"))
            Text(L10n.t("%@. Empty it to get the space back.", bytes.bytesText))
        }
    }
}

/// "Scanned 2 minutes ago" for Clean's subtitle, "just now" under a minute. Empty without a scan time.
func scanAge(_ scannedAt: Int64?, now: Date) -> String {
    guard let scannedAt, scannedAt > 0 else { return "" }
    let date = Date(timeIntervalSince1970: TimeInterval(scannedAt))
    guard now.timeIntervalSince(date) >= 60 else { return L10n.t("Scanned just now") }
    let words = RelativeDateTimeFormatter()
    words.dateTimeStyle = .named
    return L10n.t("Scanned %@", words.localizedString(for: date, relativeTo: now))
}
