import Foundation

/// launchd job definitions: where they live and what they run. Each caller walks the folders and filters the jobs its
/// own way (what it does with a missing, unreadable or linked plist differs on purpose); this only names the places
/// and reads the keys the same way everywhere.
public enum LaunchJobs {
    public static func userAgents(home: String) -> String { home + "/Library/LaunchAgents" }

    /// Agents and daemons installed for every user. `/System/Library` is Apple's and never listed.
    public static let systemFolders = ["/Library/LaunchAgents", "/Library/LaunchDaemons"]

    public static func read(_ path: String) -> [String: Any]? { Plist.dictionary(at: path) }

    /// `ProgramArguments` as strings. `allStrings`: nil unless every item is a string (an array with a number or a
    /// dictionary in it is no arguments at all); otherwise the strings, other items dropped.
    public static func arguments(_ job: [String: Any], allStrings: Bool) -> [String]? {
        if allStrings { return job["ProgramArguments"] as? [String] }
        return (job["ProgramArguments"] as? [Any])?.compactMap { $0 as? String }
    }

    /// What launchd runs: `Program`, else the first item of `ProgramArguments` when that is a string. `allStrings`:
    /// the first item counts only when every item is a string.
    public static func program(_ job: [String: Any], allStrings: Bool = false) -> String? {
        if let p = job["Program"] as? String { return p }
        if allStrings { return (job["ProgramArguments"] as? [String])?.first }
        return (job["ProgramArguments"] as? [Any])?.first as? String
    }
}
