import CleanKit
import Foundation

// Where the window can be: five sections in the top bar (Clean, Apps, Space, Status, Tools). The Tools page holds
// every tool as a tile: the quick tools, and the pages a newcomer does not need up top (Ask, Tidy Up, Startup,
// History). A section's tabs sit under the bar. A tab may push pages (with Back).

enum Area: String, CaseIterable, Identifiable {
    /// The top bar's order (the pages opened from Tools are left out of it).
    case clean, apps, storage, speedUp, activity, startup, toolkit
    var id: Self { self }

    var title: String {
        switch self {
        case .clean: L10n.t("Clean")
        case .apps: L10n.t("Apps")
        case .storage: L10n.t("Space")
        case .speedUp: L10n.t("Tidy Up")
        case .activity: L10n.t("Status")
        case .startup: L10n.t("Startup")
        case .toolkit: L10n.t("Tools")
        }
    }

    /// Opened from a tile on the Tools page, not the top bar: fewer words up top for someone new, every page still a
    /// click away.
    var inTools: Bool { self == .speedUp || self == .startup }
    static var topBar: [Area] { allCases.filter { !$0.inTools } }
    static var onTools: [Area] { allCases.filter(\.inTools) }
    /// The ⌘ digit that opens it: the top bar's sections first, then the Tools page's: Ask, then its pages.
    var key: Int {
        if let at = Area.topBar.firstIndex(of: self) { return at + 1 }
        return Area.askKey + 1 + (Area.onTools.firstIndex(of: self) ?? 0)
    }
    static var askKey: Int { topBar.count + 1 }

    /// Its symbol, on the Tools page and in the command bar.
    var symbol: String {
        switch self {
        case .clean: "eraser"
        case .apps: "square.grid.2x2"
        case .storage: "chart.pie"
        case .speedUp: "bolt"
        case .activity: "waveform.path.ecg"
        case .startup: "power"
        case .toolkit: "wrench.and.screwdriver"
        }
    }

    /// Every tab of the section, in the toolbar's order (`Tab`'s case order). Developer is among them even where it is
    /// hidden; a module's tab only while its module is registered.
    var tabs: [Tab] { Tab.allCases.filter { $0.area == self } }
    var first: Tab { tabs[0] }

    /// Apps keeps each tab's page once built, behind the one on screen, so going back to a tab is instant. Building one
    /// of its long lists takes 80-150 ms.
    var keepsPages: Bool { self == .apps }
}

/// A page a sidebar row or a toolbar tab opens. The raw value is the stable name a later link would use.
enum Tab: String, CaseIterable, Identifiable {
    case clean
    case uninstall, leftovers, updates, install, tools, startup
    case speedUp
    case folders, duplicates, systemData, developer
    case activity
    case toolkit
    var id: Self { self }

    var module: (any LightModule)? { Modules.module(for: self) }

    /// Its section. A module's tab asks its module, and has none while the module is not registered: it is in no
    /// toolbar and `AppModel.go` refuses it.
    var area: Area? {
        switch self {
        case .clean: .clean
        case .uninstall, .leftovers, .updates, .install: .apps
        case .startup: .startup
        case .speedUp: .speedUp
        case .folders, .systemData, .developer: .storage
        case .activity: .activity
        case .toolkit: .toolkit
        case .duplicates, .tools: module?.area
        }
    }

    var title: String {
        switch self {
        case .clean: L10n.t("Clean")
        case .uninstall: L10n.t("Uninstall")
        case .leftovers: L10n.t("Left Behind")
        case .updates: L10n.t("Updates")
        case .install: L10n.t("Install")
        case .startup: L10n.t("Startup")
        case .speedUp: L10n.t("Tidy Up")
        case .folders: L10n.t("Folders")
        case .systemData: L10n.t("System Data")
        case .developer: L10n.t("Developer")
        case .activity: L10n.t("Status")
        case .toolkit: L10n.t("Tools")
        case .duplicates, .tools: module?.title ?? rawValue
        }
    }
}

/// Where the window is, before any page pushed inside it.
enum Place: Hashable {
    case tab(Tab)
    case ask

    var row: Place {
        if case .tab(let tab) = self, let area = tab.area { return .tab(area.first) }
        return self
    }
}

struct Spot: Hashable {
    var place: Place
    var route: [Route] = []
}

enum Route: Hashable {
    case list(DetailsFilter)
    case page(CleanPage)
    case store(StorePage)
    /// Optimize's Fix a Problem list, one level under its hero.
    case fixes
}

enum StorePage: Hashable { case collection(String), category(String), app(String) }

/// One click from Clean: what was moved, the AI tools' files, what a fresh Mac would not have, and what deleted apps
/// left behind.
enum CleanPage: Hashable { case history, ai, fresh, orphans }

enum DeveloperMode: String, CaseIterable, Identifiable {
    case automatic, always, never
    var id: Self { self }
    var title: String {
        switch self {
        case .automatic: L10n.t("Automatically")
        case .always: L10n.t("Always")
        case .never: L10n.t("Never")
        }
    }
}

/// Signs that this Mac is used to write software, read from what the scan and the dependency list already found and from
/// a handful of fixed folders. Never a walk of its own.
enum DeveloperSignals {
    static let names: Set<String> = ["node_modules", "Pods", "DerivedData", ".gradle", "venv", ".venv", ".npm", ".pnpm-store"]
    /// Folders in the home folder that only developer tools make.
    static let homeFolders = [
        ".cargo", ".rustup", ".npm", ".pnpm-store", ".gradle", "Library/Developer/Xcode/DerivedData",
        "Library/Containers/com.docker.docker", ".docker",
    ]
    static let xcode = "/Applications/Xcode.app"

    /// Whether a found path is a developer's: a dependency or build folder, a package cache, Docker's data.
    /// - Parameter exists: asked only for the Cargo.toml beside a `target` folder.
    static func found(in paths: [String], exists: (String) -> Bool) -> Bool {
        paths.contains { path in
            let parts = path.split(separator: "/")
            if parts.contains(where: { names.contains(String($0)) }) || path.contains("com.docker.docker") { return true }
            // Rust's build folder sits beside its Cargo.toml.
            guard let at = parts.lastIndex(of: "target") else { return false }
            return exists("/" + parts[..<at].joined(separator: "/") + "/Cargo.toml")
        }
    }

    /// Xcode, or a folder only developer tools make, in the home folder. A few looks, read once per launch.
    static func atHome(_ home: String = NSHomeDirectory(), exists: (String) -> Bool = FileManager.default.fileExists) -> Bool {
        exists(xcode) || homeFolders.contains { exists(home + "/" + $0) }
    }
}
