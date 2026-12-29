/// One thing LightMac can do: the command, and the app screen that does the same. `clm`'s help, `clm capabilities`,
/// and the tests that keep the app and `clm` level all read `ActionList`.
/// What an action takes as input is not written here: ArgumentParser knows every flag (`Sources/clm/Inputs.swift`).
public struct Action: Codable, Sendable, Equatable {
    public enum Effect: String, Codable, Sendable { case reads, changes }
    /// "ignore.add". Also the kind of plan a changing action saves.
    public var name: String
    public var command: [String]
    /// One line: the command's abstract and the tool's description.
    public var summary: String
    public var effect: Effect
    /// Shows a plan first and needs its id. Only a changing action has one; one without it must be confirmed another way.
    public var needsPlan: Bool
    public var removes: Bool
    /// Talks to Homebrew's servers.
    public var network: Bool
    /// "My Mac > System Data"; "" when the app has no screen for it.
    public var screen: String
    /// The members of the app's `Services` it covers.
    public var services: [String]
    /// The name of the JSON shape it prints.
    public var output: String

    static func reads(
        _ name: String, _ summary: String, output: String, screen: String = "", services: [String] = [], network: Bool = false
    ) -> Action {
        Action(
            name: name, command: name.split(separator: ".").map(String.init), summary: summary, effect: .reads, needsPlan: false,
            removes: false, network: network, screen: screen, services: services, output: output)
    }

    static func changes(
        _ name: String, _ summary: String, output: String, screen: String, services: [String] = [], needsPlan: Bool = true,
        removes: Bool = false, network: Bool = false
    ) -> Action {
        Action(
            name: name, command: name.split(separator: ".").map(String.init), summary: summary, effect: .changes, needsPlan: needsPlan,
            removes: removes, network: network, screen: screen, services: services, output: output)
    }
}

/// Something the app does that `clm` does not, on purpose.
public struct AppOnly: Codable, Sendable, Equatable {
    public var name, why: String
    public var services: [String]
}

/// Something the app does that `clm` will do too, and does not yet.
public struct Planned: Codable, Sendable, Equatable {
    public var command: [String]
    public var services: [String]
}

public enum ActionList {
    /// Goes up when any JSON shape loses or renames a key.
    public static let schema = 1
    /// The app's version, or "dev" for a build outside the app.
    public static var version: String { ProblemReport.bundleVersion().version }

    public static let all: [Action] = [
        .reads(
            "scan", "Find what can be cleaned. Changes nothing.", output: "Report", screen: "Clean",
            services: ["scanner", "scanForClean", "lastReport", "backgroundScan"]),
        .reads(
            "setup", "New-Mac setup: app groups that install through Homebrew. Installs nothing yet.", output: "[Group]",
            screen: "Apps > Store", services: ["hasFullDiskAccess"]),
        .changes(
            "clean", "Move what a plan covers to the Trash. Shows what would move unless you pass --yes.", output: "CleanResult",
            screen: "Clean", services: ["planClean", "remover", "oldProjects"], removes: true),
        .changes(
            "undo", "Put back what a clean moved to the Trash.", output: "UndoResult", screen: "Activity", services: ["remover"],
            needsPlan: false),
        // The one remover without a plan: the caller names every path, in place of `rm` (`Sources/clm/Trash.swift`).
        .changes(
            "trash", "Move the files or folders you name to the Trash, in place of rm. Undo puts them back.", output: "TrashResult",
            screen: "", services: ["remover"], needsPlan: false, removes: true),
        .reads(
            "uninstall", "An app and what it left behind, with a confidence for each item. Dry run only: changes nothing.",
            output: "UninstallPlan", screen: "Apps > Installed", services: ["uninstaller", "uninstallRemover", "privacy"]),
        .reads(
            "ask", "Ask about your disk in plain words. Answers on this Mac; suggests only, changes nothing.", output: "Answer",
            screen: "Ask", services: ["asker", "askRules", "askActivity"]),
        .reads(
            "updates.list", "Installed apps with a newer version. Lists only: updates nothing.", output: "AppUpdateReport",
            screen: "Apps > Updates", services: ["updates"], network: true),
        .changes(
            "updates.install", "Update apps that Homebrew installed. Shows the plan first.", output: "BrewResult",
            screen: "Apps > Updates", services: ["updates"], network: true),
        .reads(
            "store.list", "The app collections LightMac picked, with a line on why each app is there. Installs nothing.", output: "Store",
            screen: "Apps > Store", services: ["collections", "categories"], network: true),
        .reads(
            "store.info", "One app in Homebrew's catalog: what it is, its version, whether it is installed.", output: "StoreApp",
            screen: "Apps > Store", services: ["installer"], network: true),
        .changes(
            "install", "Install apps from Homebrew's catalog. Shows the plan first.", output: "BrewResult", screen: "Apps > Store",
            services: ["installer"], network: true),
        .reads(
            "leftovers.list", "What deleted apps left behind, by app, with the proof for each item. Lists only: changes nothing.",
            output: "OrphanReport", screen: "Apps > Left behind by deleted apps", services: ["orphans"]),
        .changes(
            "leftovers.clean",
            "Move what deleted apps left behind to the Trash: what the app selects by itself, and what you pick. Shows the plan first.",
            output: "RemovalResult", screen: "Apps > Left behind by deleted apps", services: ["orphans", "uninstallRemover"],
            removes: true),
    ]

    public static let appOnly: [AppOnly] = [
        AppOnly(
            name: "Try Undo", why: "The first run's screen for people new to the app; `clm undo` is the command.", services: ["testFile"]),
        AppOnly(name: "Empty the Trash", why: "It cannot be undone.", services: ["trash", "stillInTrash"]),
        AppOnly(
            name: "Install Homebrew", why: "Apple's installer needs the user's password.", services: ["homebrew", "handOff"]),
        AppOnly(name: "Change settings and reminders", why: "They are the user's own choices for the app.", services: []),
        AppOnly(name: "Quit an app", why: "It can lose unsaved work.", services: ["quitter"]),
        AppOnly(name: "Keep the Mac awake", why: "It lasts only while the app runs.", services: []),
        AppOnly(name: "Play a sound when a job is done", why: "It is how the app sounds, not a job.", services: ["sounds"]),
        // Everything below had a `clm` command until the CLI was cut to the essential three jobs
        // (clean, uninstall, set up, plus Ask). The app keeps the features; the commands do not come back.
        AppOnly(
            name: "How far this Mac is from a fresh install",
            why: "The CLI keeps only the essential commands; this stays in the app.", services: ["fresh"]),
        AppOnly(
            name: "Unused project dependencies and build folders",
            why: "The CLI keeps only the essential commands; this stays in the app.",
            services: ["dependencies", "buildFolders"]),
        AppOnly(
            name: "Print a problem report", why: "The CLI keeps only the essential commands; this stays in the app.",
            services: ["diskAccess"]),
        AppOnly(
            name: "Say which rule covers a path", why: "The CLI keeps only the essential commands; this stays in the app.",
            services: ["catalog"]),
        AppOnly(
            name: "Hide items with the ignore list",
            why: "The CLI keeps only the essential commands; this stays in the app.", services: ["ignore"]),
        AppOnly(
            name: "Report this Mac's health", why: "The CLI keeps only the essential commands; this stays in the app.",
            services: ["health", "macFacts", "newMacFacts"]),
        AppOnly(
            name: "Explain System Data", why: "The CLI keeps only the essential commands; this stays in the app.",
            services: ["space"]),
        AppOnly(
            name: "What starts with your Mac, and stopping it",
            why: "The CLI keeps only the essential commands; this stays in the app.",
            services: ["startup", "startupSwitch"]),
        AppOnly(
            name: "Homebrew services in the background",
            why: "The CLI keeps only the essential commands; this stays in the app.", services: ["brewServices"]),
        AppOnly(
            name: "Remove a Homebrew tool",
            why: "In Terminal, brew uninstall already does it; the app adds what each tool does, when it last ran, and what goes with it.",
            services: ["brewTools"]),
        AppOnly(
            name: "Find duplicate files", why: "The CLI keeps only the essential commands; this stays in the app.",
            services: ["duplicates", "duplicateRecheck"]),
        AppOnly(
            name: "Measure a folder for Analyze", why: "The CLI keeps only the essential commands; this stays in the app.",
            services: ["folderMap"]),
        AppOnly(
            name: "List your biggest files", why: "The CLI keeps only the essential commands; this stays in the app.",
            services: ["biggestFiles"]),
        AppOnly(
            name: "Live status numbers", why: "The CLI keeps only the essential commands; this stays in the app.",
            services: ["metrics", "activity"]),
        AppOnly(
            name: "Maintenance tasks", why: "The CLI keeps only the essential commands; this stays in the app.",
            services: ["maintenance"]),
        AppOnly(
            name: "Clean Docker leftovers", why: "The CLI keeps only the essential commands; this stays in the app.",
            services: ["docker"]),
        AppOnly(
            name: "Clean up Homebrew downloads", why: "The CLI keeps only the essential commands; this stays in the app.",
            services: ["brewCleanup"]),
        AppOnly(
            name: "Install clm and the agent skill", why: "It puts clm itself in place, so it is there before clm can run.",
            services: ["agentTools"]),
        AppOnly(
            name: "AI tool cleanup", why: "The CLI keeps only the essential commands; this stays in the app.",
            services: ["aiTools"]),
    ]

    public static let planned: [Planned] = [
        Planned(command: ["store", "search"], services: ["installer"]),
        Planned(command: ["uninstall", "--yes"], services: ["uninstallRemover", "privacy"]),
        Planned(command: ["updates", "cleanup"], services: ["brewCleanup"]),
    ]

    public static func action(_ command: [String]) -> Action? { all.first { $0.command == command } }

    /// The help line of a command. Stops the program for a command the list does not have: the first test run shows it.
    public static func summary(_ command: String...) -> String {
        guard let a = action(command) else { fatalError("clm \(command.joined(separator: " ")) is not in ActionList") }
        return a.summary
    }
}
