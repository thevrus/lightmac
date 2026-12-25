import Foundation
import SQLite3

/// When an app was last used, from the newest of the records this Mac keeps, and which record said so.
/// Spotlight's date alone misses apps opened from the Dock after a restore, from the command line or by a helper.
public struct AppLastUse: Sendable, Equatable {
    public enum Source: String, Sendable {
        /// Spotlight's `kMDItemLastUsedDate`: the app was opened then.
        case spotlight
        /// The app wrote its own settings, saved state, caches or data then.
        case ownFiles
        /// Screen Time saw it in front then (only with Full Disk Access).
        case screenTime
    }

    public var date: Date
    public var source: Source

    public init(date: Date, source: Source) {
        self.date = date
        self.source = source
    }

    /// The newest of the dates that are known. On a tie, the one listed first: Spotlight, then own files, then Screen Time.
    public static func strongest(spotlight: Date?, ownFiles: Date?, screenTime: Date?) -> AppLastUse? {
        let known: [(Date?, Source)] = [(spotlight, .spotlight), (ownFiles, .ownFiles), (screenTime, .screenTime)]
        return known.compactMap { date, source in date.map { AppLastUse(date: $0, source: source) } }.max { $0.date < $1.date }
    }

    /// The app's own files, by its exact bundle ID or exact name only. Each is a file or folder to stat, never to walk.
    static func ownPaths(bundleID: String, name: String, home: String) -> [String] {
        let lib = home + "/Library/"
        var paths: [String] = []
        if safe(bundleID) {
            paths += [
                "Preferences/\(bundleID).plist", "Saved Application State/\(bundleID).savedState", "Caches/\(bundleID)",
                "Application Support/\(bundleID)", "Containers/\(bundleID)",
            ].map { lib + $0 }
        }
        if safe(name), name != bundleID { paths.append(lib + "Application Support/" + name) }
        return paths
    }

    /// The newest modification date among `ownPaths`, or nil when none exists. One `lstat` each.
    public static func newestOwnFile(bundleID: String, name: String, home: String) -> Date? {
        ownPaths(bundleID: bundleID, name: name, home: home).compactMap { path -> Date? in
            var st = stat()
            guard lstat(path, &st) == 0 else { return nil }
            let t = st.st_mtimespec
            return Date(timeIntervalSince1970: TimeInterval(t.tv_sec) + TimeInterval(t.tv_nsec) / 1e9)
        }.max()
    }

    private static func safe(_ part: String) -> Bool { !part.isEmpty && !part.contains("/") && part != "." && part != ".." }

    /// Screen Time's last time in front, by bundle ID, from `knowledgeC.db`. Read-only; any failure is an empty answer.
    /// macOS keeps that file behind Full Disk Access, and newer systems may no longer fill it.
    public static func screenTime(home: String) -> [String: Date] {
        screenTime(database: home + "/Library/Application Support/Knowledge/knowledgeC.db")
    }

    public static func screenTime(database path: String) -> [String: Date] {
        guard FileManager.default.isReadableFile(atPath: path) else { return [:] }
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return [:] }
        sqlite3_busy_timeout(db, 200)
        let sql = "SELECT ZVALUESTRING, MAX(ZENDDATE) FROM ZOBJECT WHERE ZSTREAMNAME = '/app/usage' GROUP BY ZVALUESTRING"
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [:] }
        var out: [String: Date] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let text = sqlite3_column_text(statement, 0), sqlite3_column_type(statement, 1) != SQLITE_NULL else { continue }
            // Core Data time: seconds since 2001-01-01.
            out[String(cString: text)] = Date(timeIntervalSinceReferenceDate: sqlite3_column_double(statement, 1))
        }
        return out
    }
}

/// What macOS knows about an app beyond its bundle. Either can be missing.
public struct AppDates: Sendable, Equatable {
    /// The newest evidence of use: Spotlight, the app's own files, or Screen Time. Nil when none was found.
    public var lastUse: AppLastUse?
    public var added: Date?
    public var lastUsed: Date? { lastUse?.date }

    public init(lastUse: AppLastUse? = nil, added: Date? = nil) {
        self.lastUse = lastUse
        self.added = added
    }
}

extension AppLastUse {
    /// What a list says about an app's use. A running app is in use whatever the records say.
    public enum Use: Equatable, Sendable {
        case now
        case on(Date, AppLastUse.Source)
        case never

        public init(running: Bool, _ dates: AppDates?) {
            if running {
                self = .now
            } else if let last = dates?.lastUse {
                self = .on(last.date, last.source)
            } else {
                self = .never
            }
        }

        /// Unused long enough to offer: not running, and its last use, or for a never-opened app its install, is older than
        /// the cutoff. With no date at all it is not offered: no record is not proof of no use.
        public func unused(added: Date?, before cutoff: Date) -> Bool {
            switch self {
            case .now: return false
            case .on(let date, _): return date < cutoff
            case .never: return added.map { $0 < cutoff } ?? false
            }
        }

        /// Six months before `now`: older than this counts as unused.
        public static func cutoff(_ now: Date = Date()) -> Date { Calendar.current.date(byAdding: .month, value: -6, to: now) ?? now }
    }

    /// Every app's dates in one pass, by path: Screen Time is read once, and only with Full Disk Access already granted.
    public static func read(apps: [InstalledApp], home: String = Paths.home) -> [String: AppDates] {
        guard !apps.isEmpty else { return [:] }
        let screenTime = ProblemReport.diskAccess(home: home) == .granted ? screenTime(home: home) : [:]
        return read(apps: apps, home: home, screenTime: screenTime, spotlight: LiveMacFacts.spotlightLastUsed)
    }

    /// The same from the evidence given; reads only each app's own files' modification dates and its added date.
    public static func read(
        apps: [InstalledApp], home: String, screenTime: [String: Date], spotlight: (_ appPath: String) -> Date?
    ) -> [String: AppDates] {
        Dictionary(
            apps.map { app in
                let added = try? URL(fileURLWithPath: app.path).resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate
                let own = newestOwnFile(bundleID: app.bundleID, name: app.name, home: home)
                return (
                    app.path,
                    AppDates(
                        lastUse: strongest(spotlight: spotlight(app.path), ownFiles: own, screenTime: screenTime[app.bundleID]),
                        added: added)
                )
            }
        ) { a, _ in a }
    }

    /// The paths of the apps with a process running, the app or one of its helpers. Compared by resolved path:
    /// a symlinked folder or "/Utilities/.." must not hide a running app.
    public static func runningPaths(in apps: [InstalledApp], running: Set<String> = LiveMacFacts.runningAppBundles()) -> Set<String> {
        let bundles = Set(running.map(LiveMacFacts.resolved))
        return Set(apps.filter { bundles.contains(LiveMacFacts.resolved($0.path)) }.map(\.path))
    }
}
