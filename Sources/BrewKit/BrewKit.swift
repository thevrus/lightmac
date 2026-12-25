// Homebrew for the app and the command line: its catalog, curated groups, installs, updates and the queue that runs them.
import CleanKit
import Foundation

public enum BrewError: Error, Equatable, CustomStringConvertible {
    case homebrewMissing
    case badResponse(url: String, status: Int)
    case groupsMissing
    case commandFailed(command: String, status: Int)

    public var description: String {
        switch self {
        case .homebrewMissing: "Homebrew is not installed."
        case .badResponse(let url, let status): "\(url) answered HTTP \(status)."
        case .groupsMissing: "Catalog/groups.json was not found. Set CLM_CATALOG to its path."
        case .commandFailed(let command, let status): "`brew \(command)` stopped with status \(status)."
        }
    }
}

/// Where BrewKit keeps its own files. Under `CLM_HOME` in tests, so they never touch the real home.
public enum BrewKitPaths {
    public static var support: URL {
        URL(fileURLWithPath: Paths.supportFolder, isDirectory: true)
    }
    public static var apiCache: URL {
        URL(fileURLWithPath: Paths.home).appendingPathComponent(Paths.homebrewCaskCacheRelative).deletingLastPathComponent()
    }
}
