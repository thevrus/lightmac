import CleanKit

/// Where an answer's button goes and what it says: one table for `AskModel.button` and `AppModel.open`. The button's
/// words come from the page's own title, so a renamed tab renames the button.
struct AskDestination {
    let tab: Tab
    var route: [Route] = []
    /// The button's name when it opens a pushed page, whose name is not a tab's.
    var name: String?
    /// The help line; `place` is the page's name.
    let help: (_ place: String) -> String

    var place: String { name ?? tab.title }
}

extension AskNextStep {
    /// Nil for a module's step: its module opens it and names the button.
    var destination: AskDestination? {
        switch self {
        case .clean: AskDestination(tab: .clean) { _ in "Opens Clean, where you click the button." }
        case .analyze:
            AskDestination(tab: .folders) {
                "Opens \($0), where you see what takes space."
            }
        // Shown even where Developer's tab is hidden: the answer named it.
        case .projects:
            AskDestination(tab: .developer, name: "Projects") { "Opens \($0) in Developer." }
        case .leftovers:
            AskDestination(tab: .clean, route: [.page(.orphans)], name: "Leftovers") { _ in
                "Opens the list in Clean."
            }
        case .history:
            AskDestination(tab: .clean, route: [.page(.history)], name: "History") { _ in "Opens what was moved. Undo is there." }
        case .uninstall:
            AskDestination(tab: .uninstall) { "Opens \($0)." }
        case .updates: AskDestination(tab: .updates) { _ in "Opens the list." }
        case .startup:
            AskDestination(tab: .startup) { _ in
                "Opens the list in \(Area.apps.title)."
            }
        case .systemData:
            AskDestination(tab: .systemData) { _ in
                "Opens the breakdown in \(Area.storage.title)."
            }
        case .activity:
            AskDestination(tab: .activity) { "Opens \($0), where every app’s numbers update live." }
        case .duplicates, .screenWipe, .keepAwake: nil
        }
    }
}

/// The line under a question while it is read, shared by the routes and the slash commands that do the same work.
enum AskStatus {
    static let scan = "Looking through the last scan"
    static let apps = "Looking at your apps"
    static let startup = "Looking at what starts with your Mac"
    static let health = "Reading what your Mac is doing"
    static let checkup = "Giving your Mac a checkup"
}
