import CleanKit
import SwiftUI

/// Duplicates as a module. Its model stays on `AppModel` (`app.duplicates`): the view, Ask's removal, Demo and the
/// settings it shares reach it there.
struct DuplicatesModule: LightModule {
    var tab: Tab { .duplicates }
    var area: Area { .storage }
    var title: String { L10n.t("Duplicates") }
    var symbol: String { "doc.on.doc" }

    @MainActor func page() -> AnyView { AnyView(DuplicatesView()) }

    var ask: ModuleAsk? {
        ModuleAsk(
            route: .duplicates, status: "Comparing your files", step: .duplicates, button: "Review Duplicates…",
            help: "Opens Duplicate files and asks about the copies selected there.")
    }

    @MainActor func attach(to app: AppModel) {
        app.ask.duplicates = { [weak app] in await app?.duplicates.forAsk() }
    }

    @MainActor func open(in app: AppModel) {
        app.go(tab)
        app.duplicates.proposing = true
    }

    /// For everyone; never part of the one-click Clean.
    @MainActor func besideClean(in app: AppModel) -> BesideClean? {
        BesideClean(
            text: app.duplicates.entryLine, note: "The same file saved twice", spot: Spot(place: .tab(tab)))
    }
}
