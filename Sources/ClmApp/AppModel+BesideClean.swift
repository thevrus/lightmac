import CleanKit
import Foundation

struct BesideClean {
    var text: String
    var note: String
    var spot: Spot
}

extension AppModel {
    var besideClean: [BesideClean] {
        var out: [BesideClean] = []
        // Plain names until they are read; gone once they are read and empty.
        let pushed = { (page: CleanPage) in Spot(place: .tab(.clean), route: [.page(page)]) }
        // For anyone with AI models: hidden only when Settings says Never.
        if clean.canShowDetails, showsAITools {
            out.append(.init(text: L10n.t("What AI tools keep"), note: L10n.t("Models, sessions and caches"), spot: pushed(.ai)))
        }
        if let line = orphans.entryLine ?? (orphans.report == nil ? L10n.t("Left behind by deleted apps") : nil) {
            out.append(.init(text: line, note: L10n.t("Files of apps that are gone"), spot: Spot(place: .tab(.leftovers))))
        }
        // Modules' lines (Duplicates) sit here, in their registry order.
        out += Modules.all.compactMap { $0.besideClean(in: self) }
        if let line = clean.freshLine(fresh.score) ?? (fresh.score == nil ? L10n.t("What a fresh Mac wouldn’t have") : nil) {
            out.append(.init(text: line, note: L10n.t("No app uses these"), spot: pushed(.fresh)))
        }
        // Shown only when this Mac already has developer tools.
        if showsDeveloper {
            out.append(
                .init(
                    text: L10n.t("Developer"), note: L10n.t("Build folders and installed packages in your projects"),
                    spot: Spot(place: .tab(.developer))))
        }
        return out
    }
}
