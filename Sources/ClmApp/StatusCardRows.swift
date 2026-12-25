import CleanKit
import Foundation

/// One of the three rows at a Status card's foot: a picture, a name and its amount.
struct StatusCardRow: Identifiable, Equatable {
    enum Mark: Equatable {
        /// The app's own icon, or the plain one for a part of macOS.
        case app(ActivityApp)
        case symbol(String)
    }
    var mark: Mark
    var name: String
    var value: String
    /// The whole of it, when the row says less: an AirPods case's own charge, the devices a last row counts.
    var help = ""
    /// Nearly empty: the amount is drawn in the warning colour.
    var low = false
    /// An app by its place, not its name: two copies of one app are two rows.
    var id: String { if case .app(let app) = mark { app.id } else { name } }

    static let shown = 3
}

extension ActivityCard {
    /// The grey line under the card's name: what is going on, else the plain fact its chip used to hold ("14 cores").
    /// The app at fault is in the rows, so the line does not name it too.
    var headline: String { [saysHeatInWords ? number : "", word, note, sub, badge].first { !$0.isEmpty } ?? "" }

    /// No sensor, so the number is a word ("Slowing down"): it goes in the line, too long to stand as a number.
    private var saysHeatInWords: Bool { kind == .temperature && unit.isEmpty && number != "—" }

    /// The number at the card's right.
    var figure: String { saysHeatInWords ? "—" : number }

    /// What the number is made of: the apps behind it, or the readings where no app is. At most three.
    /// The app the card's verdict blames is always one of them, so Quit stands on its own row.
    func rows(accessories: [AccessoryRing] = []) -> [StatusCardRow] {
        switch kind {
        case .health:
            return [
                unit.isEmpty ? nil : StatusCardRow(mark: .symbol("heart"), name: L10n.t("Overall"), value: unit),
                badge.isEmpty ? nil : StatusCardRow(mark: .symbol("cpu"), name: L10n.t("Chip"), value: badge),
                uptime.isEmpty ? nil : StatusCardRow(mark: .symbol("clock"), name: L10n.t("Uptime"), value: uptime),
            ].compactMap { $0 }
        case .temperature:
            let parts = details.map { detail in
                StatusCardRow(
                    mark: .symbol(detail.label == L10n.t("CPU") ? "cpu" : detail.label == L10n.t("GPU") ? "display" : "fan"),
                    name: detail.label, value: detail.value)
            }
            // An app's share of the CPU under a number in degrees: the row says why the app is there.
            let causes = top.map { cause in
                var row = Self.row(cause)
                row.help = L10n.t("Heated by %@", cause.app.name)
                return row
            }
            return Array((causes + parts).prefix(StatusCardRow.shown))
        case .battery where !accessories.isEmpty:
            let more = accessories.count > StatusCardRow.shown
            // A nearly empty one is never folded away.
            let ordered = accessories.filter(\.low) + accessories.filter { !$0.low }
            var rows = ordered.prefix(more ? StatusCardRow.shown - 1 : StatusCardRow.shown).map { ring in
                StatusCardRow(
                    mark: .symbol(ring.symbol), name: ring.name,
                    value: ring.charging ? L10n.t("Charging") + " · \(ring.percent)%" : "\(ring.percent)%",
                    help: ring.tooltip, low: ring.low && !ring.charging)
            }
            if more {
                let rest = ordered.dropFirst(rows.count)
                rows.append(
                    StatusCardRow(
                        mark: .symbol("ellipsis"), name: L10n.t("Others"), value: "+\(rest.count)",
                        help: rest.map(\.tooltip).joined(separator: "\n")))
            }
            return rows
        case .disk: return []
        case .cpu, .gpu, .memory, .network, .battery:
            var shown = top
            if let lead, !shown.contains(where: { $0.app.id == lead.id }) {
                // The network blames the app moving the most; a tie may leave it out of the three.
                shown = Array(shown.prefix(StatusCardRow.shown - 1))
                // Its note gives one direction; the other rows count both.
                let value = kind == .network ? ActivityCards.rate(lead.network ?? 0) : note.components(separatedBy: " · ").last ?? ""
                shown.append(Top(app: lead, value: value, share: 0))
            }
            return shown.map(Self.row)
        }
    }

    private static func row(_ top: Top) -> StatusCardRow {
        StatusCardRow(mark: .app(top.app), name: top.app.name, value: top.value)
    }
}
