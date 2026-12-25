import Foundation

/// The words for what goes with an app, the same in LightMac and in `clm`: what a leftover is in words a person knows,
/// and one sentence that says what the button will do.
public enum UninstallWords {
    /// What a leftover is: from the folder the finder found it in, else guessed from its path.
    public static func kind(of leftover: Leftover) -> String { leftover.kind?.word ?? kind(of: leftover.path) }

    /// What a leftover is, guessed from the folders on its path. Its own name and place go on the line under this.
    public static func kind(of path: String) -> String {
        for (part, name) in [
            ("/PrivilegedHelperTools/", "Helper tool"), ("/Containers/", "Containers"), ("/Group Containers/", "Containers"),
            ("/Preferences/", "Settings"),
            ("/Application Support/", "Saved data"), ("/HTTPStorages/", "Web data"), ("/WebKit/", "Web data"),
            ("/Cookies/", "Web data"), ("/Caches/", "Caches"), ("/C/", "Caches"), ("/Logs/", "Logs"),
            ("/Saved Application State/", "Open windows"), ("/LaunchAgents/", "Starts at login"),
            ("/LaunchDaemons/", "Starts with the Mac"), ("/T/", "Temporary files"),
        ] where path.contains(part) { return name }
        return "Other files"
    }

    /// "Removing Camdeck moves the app and 3 things it left behind to the Trash: 8.8 MB in all. You can undo this."
    /// `appGoes` is false when the app is in the Trash already and only what it left behind goes.
    public static func summary(app: String, appGoes: Bool, leftovers: Int, size: String) -> String {
        let things = leftovers == 1 ? "1 thing it left behind" : "\(leftovers) things it left behind"
        if !appGoes, leftovers == 0 { return "\(app) is in the Trash already. Nothing it left behind is chosen to go." }
        if !appGoes {
            return
                "\(app) is in the Trash already. Removing \(things) moves \(leftovers == 1 ? "it" : "them") to the Trash too: \(size) in all. You can undo this."
        }
        if leftovers == 0 { return "Removing \(app) moves the app to the Trash: \(size). You can undo this." }
        return "Removing \(app) moves the app and \(things) to the Trash: \(size) in all. You can undo this."
    }

    /// Said in the question before an app itself moves: Undo puts the app back, not its permissions.
    public static func permissions(apps: Int) -> String {
        apps == 1
            ? "Its privacy permissions, such as Full Disk Access, are removed too. If you put the app back, macOS asks for them again."
            : "Their privacy permissions, such as Full Disk Access, are removed too. If you put an app back, macOS asks for them again."
    }

    /// After an uninstall, when the permissions did not go the way the question said. Nil when they did.
    /// `timedOut` is a reset nobody answered for: it may have happened, so it is not said to have failed.
    public static func permissionsAfter(app: String, reset: Bool, failed: Bool, appWent: Bool, timedOut: Bool = false) -> String? {
        if reset, !appWent {
            return "\(app) stayed where it is, but its privacy permissions were already removed. "
                + "macOS asks for them again when it needs them."
        }
        if timedOut, appWent {
            return "\(app) is in the Trash, but its privacy permissions may not have been removed. "
                + "You can remove them in System Settings > Privacy & Security."
        }
        if timedOut {
            return "\(app) stayed where it is, but its privacy permissions may not have been removed. "
                + "You can remove them in System Settings > Privacy & Security."
        }
        if failed, appWent {
            return "\(app) is in the Trash, but its privacy permissions couldn't be removed. "
                + "You can remove them in System Settings > Privacy & Security."
        }
        return nil
    }

    /// The one button under the sentence.
    public static func button(app: String, appGoes: Bool) -> String {
        appGoes ? "Move \(app) to the Trash" : "Move Its Leftovers to the Trash"
    }
}

/// The Library folder a leftover was found right inside, as a person would name what it is.
public enum LeftoverKind: String, Codable, Sendable, CaseIterable {
    case helperTool, containers, settings, savedData, webData, caches, logs, openWindows, startsAtLogin, startsWithMac, scripts, alias

    public var word: String {
        switch self {
        case .helperTool: "Helper tool"
        case .containers: "Containers"
        case .settings: "Settings"
        case .savedData: "Saved data"
        case .webData: "Web data"
        case .caches: "Caches"
        case .logs: "Logs"
        case .openWindows: "Open windows"
        case .startsAtLogin: "Starts at login"
        case .startsWithMac: "Starts with the Mac"
        case .scripts: "Scripts"
        case .alias: "Alias"
        }
    }
}
