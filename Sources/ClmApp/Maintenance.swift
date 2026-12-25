import AppKit
import CleanKit
import Foundation

/// What Optimize reads and runs. Every file it finds is only a candidate: the screen hands it to the remover, which
/// moves it to the Trash with a journal or refuses it. Commands are a fixed list; admin ones ask through macOS.
/// Tests and the demo use `.fake`, which reads no folder and runs nothing.
struct Maintenance: Sendable {
    struct Found: Sendable, Equatable {
        var path: String
        var bytes: UInt64
    }

    enum Outcome: Sendable, Equatable { case done, cancelled, failed }

    var running: @Sendable () -> Set<String>
    /// Saved window states older than 30 days, of apps not in `running`. Nil when the folder could not be read.
    var savedStates: @Sendable (_ running: Set<String>) async -> [Found]?
    /// Mail attachment copies older than 30 days. `container` says whether the newer folder may be read.
    /// Nil when a folder could not be read.
    var mailCopies: @Sendable (_ container: Bool) async -> [Found]?
    /// Finder sidebar and recent-item lists that cannot be read. Recent documents of an app are never listed.
    /// Nil when the folder could not be read.
    var brokenLists: @Sendable () async -> [Found]?
    /// Apps Open With lists that are in the Trash or gone. Nil when the list could not be read.
    var staleOpenWith: @Sendable () async -> [String]?
    var unregister: @Sendable (String) async -> Bool
    var fix: @Sendable (OptimizeModel.Fix) async -> Outcome
    /// Dates of local Time Machine snapshots, as `tmutil` writes them. Nil when they could not be read.
    var snapshots: @Sendable () async -> [String]?
    /// Deletes the local Time Machine snapshots of one date. Cannot be undone.
    var deleteSnapshot: @Sendable (String) async -> Outcome
    /// Whether Finder is told not to write `.DS_Store` on network disks. Nil when it could not be read.
    var networkStores: @Sendable () async -> Bool?
    /// Sets that, or puts macOS's default back. True when it worked.
    var setNetworkStores: @Sendable (_ off: Bool) async -> Bool
    var now: @Sendable () -> Date = { Date() }
    /// Time Machine backups that never finished, on the backup disks mounted now. Report only.
    var failedBackups: @Sendable () async -> [FailedBackup] = { [] }
    /// Whether Touch ID answers `sudo` in Terminal (`TouchIDSudo`).
    var touchID: @Sendable () async -> TouchIDSudo.State = { .unavailable }
    /// Turns it on or off through `sudo_local`; macOS asks for the password.
    var setTouchID: @Sendable (_ on: Bool) async -> Outcome = { _ in .failed }

    static let mail = "com.apple.mail"
    static let oldAfter: TimeInterval = 30 * 86_400

    // MARK: Finding, apart from the reading of the Mac, so tests run it on a temp folder

    /// `<home>/Library/Saved Application State/<bundle id>.savedState` folders untouched for 30 days, of apps that are
    /// not Apple's own and not running. A folder that could not be read whole stays. Nil when the folder is unreadable.
    static func oldSavedStates(home: String, running: Set<String>, now: Date) -> [Found]? {
        let root = home + "/Library/Saved Application State"
        return entries(root)?.compactMap { name in
            guard name.hasSuffix(".savedState") else { return nil }
            let id = String(name.dropLast(".savedState".count))
            guard !id.isEmpty, !id.lowercased().hasPrefix("com.apple."), !running.contains(id) else { return nil }
            return old(root + "/" + name, now: now)
        }
    }

    /// The two folders where Mail keeps copies of attachments you opened. Never the mail itself.
    static func mailFolders(home: String, container: Bool) -> [String] {
        [home + "/Library/Mail Downloads"]
            + (container ? [home + "/Library/Containers/com.apple.mail/Data/Library/Mail Downloads"] : [])
    }

    /// What is right inside the Mail Downloads folders, untouched for 30 days and as Mail left it: a copy saved over, or
    /// with a file saved beside it, may hold the only edit, so it stays (`KeepSafe.untouchedMailCopy`, the scan's own
    /// test). A folder that is a link is not followed. Nil when a folder that is there could not be read.
    static func oldMailCopies(home: String, container: Bool, now: Date) -> [Found]? {
        var out: [Found] = []
        for root in mailFolders(home: home, container: container) {
            var st = stat()
            if lstat(root, &st) == 0, st.st_mode & S_IFMT == S_IFLNK { continue }
            guard let names = entries(root) else { return nil }
            out += names.filter { $0 != ".DS_Store" }.compactMap { name in
                let path = root + "/" + name
                return KeepSafe.untouchedMailCopy(path) ? old(path, now: now) : nil
            }
        }
        return out
    }

    /// `.sfl2`/`.sfl3`/`.sfl4` files in `com.apple.sharedfilelist` that are not a readable property list. macOS makes a
    /// new one when it is gone. `com.apple.LSSharedFileList.ApplicationRecentDocuments` is each app's history and is
    /// never read. Nil when a folder could not be read.
    static func brokenSharedLists(home: String) -> [Found]? {
        let root = home + "/Library/Application Support/com.apple.sharedfilelist"
        var out: [Found] = []
        var unreadable = false
        func look(_ folder: String, depth: Int) {
            guard let names = entries(folder) else {
                unreadable = true
                return
            }
            for name in names where !name.hasSuffix("ApplicationRecentDocuments") {
                let path = folder + "/" + name
                var st = stat()
                guard lstat(path, &st) == 0 else { continue }
                if st.st_mode & S_IFMT == S_IFDIR, depth < 2 {
                    look(path, depth: depth + 1)
                } else if st.st_mode & S_IFMT == S_IFREG, ["sfl2", "sfl3", "sfl4"].contains((name as NSString).pathExtension),
                    let data = FileManager.default.contents(atPath: path),
                    (try? PropertyListSerialization.propertyList(from: data, format: nil)) == nil
                {
                    out.append(Found(path: path, bytes: UInt64(st.st_size)))
                }
            }
        }
        look(root, depth: 0)
        return unreadable ? nil : out
    }

    /// What a folder holds, sorted. Empty when it is not there; nil when it is there and could not be read.
    private static func entries(_ folder: String) -> [String]? {
        do {
            return try FileManager.default.contentsOfDirectory(atPath: folder).sorted()
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        } catch {
            return nil
        }
    }

    /// The item when it and everything inside is older than 30 days and was read whole.
    private static func old(_ path: String, now: Date) -> Found? {
        var st = stat()
        guard lstat(path, &st) == 0, st.st_mode & S_IFMT != S_IFLNK else { return nil }
        let m = Walker.measure(path)
        let newest = max(Int64(st.st_mtimespec.tv_sec), m.newest)
        guard m.errors == 0, Double(newest) < now.timeIntervalSince1970 - oldAfter else { return nil }
        return Found(path: path, bytes: m.bytes)
    }

    enum Presence: Equatable { case there, gone, unknown }

    /// Places where an app comes and goes by design, or that is another disk: never counted as gone.
    static let neverGone = ["/Volumes/", "/System/", "/Library/Developer/CoreSimulator/", "/private/var/folders/", "/var/folders/"]

    /// Paths `lsregister -dump` lists for apps that are in a Trash or surely gone from the startup disk. `presence`
    /// must say `.gone` only when the disk said so; anything it cannot tell stays.
    static func staleApps(dump: String, home: String, presence: (String) -> Presence) -> [String] {
        var out: [String] = []
        for line in dump.split(separator: "\n") where line.hasPrefix("path:") {
            var path = line.dropFirst("path:".count).trimmingCharacters(in: .whitespaces)
            // Newer macOS writes the record's number after the path.
            if let r = path.range(of: #" \(0x[0-9a-fA-F]+\)$"#, options: .regularExpression) { path.removeSubrange(r) }
            guard path.hasPrefix("/"), path.hasSuffix(".app"), !out.contains(path) else { continue }
            let inTrash = path.hasPrefix(home + "/.Trash/")
            let gone = !neverGone.contains { path.hasPrefix($0) } && !path.contains("/CoreSimulator/") && presence(path) == .gone
            if inTrash || gone { out.append(path) }
        }
        return out
    }

    /// Gone only when `lstat` answers "no such file", the folder above can be read, and that folder is on the
    /// startup disk. A folder we may not read (EPERM), or another disk, is `.unknown`.
    static func presence(_ path: String) -> Presence {
        var st = stat()
        if lstat(path, &st) == 0 { return .there }
        guard errno == ENOENT else { return .unknown }
        let parent = (path as NSString).deletingLastPathComponent
        guard access(parent, R_OK) == 0, let dir = opendir(parent) else { return .unknown }
        closedir(dir)
        var fs = statfs()
        guard statfs(parent, &fs) == 0 else { return .unknown }
        let mount = withUnsafePointer(to: &fs.f_mntonname) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
        // The startup disk is `/` and, for user files, its data volume.
        return mount == "/" || mount == "/System/Volumes/Data" ? .gone : .unknown
    }

    /// `tmutil listlocalsnapshots /` output to Time Machine dates. OS-update and other snapshots are never listed.
    static func timeMachineDates(_ list: String) -> [String] {
        list.split(separator: "\n").compactMap { line in
            let s = line.trimmingCharacters(in: .whitespaces)
            guard let m = s.wholeMatch(of: #/com\.apple\.TimeMachine\.(\d{4}-\d{2}-\d{2}-\d{6})\.local/#) else { return nil }
            return String(m.1)
        }
    }

    /// When a snapshot date was taken, read in `zone` (this Mac's by default). Nil for anything that is not exactly
    /// a date. `man tmutil` gives the format, YYYY-MM-DD-HHMMSS, but not the time zone, so callers that decide by age
    /// read it both ways (`date(_:zones:)`).
    static func date(_ snapshot: String, zone: TimeZone = .current) -> Date? {
        guard snapshot.wholeMatch(of: #/\d{4}-\d{2}-\d{2}-\d{6}/#) != nil else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        return f.date(from: snapshot)
    }

    /// The later of the two readings, local and UTC: a date counts as old only if it is old either way.
    static func latestReading(_ snapshot: String) -> Date? {
        guard let local = date(snapshot), let utc = date(snapshot, zone: TimeZone(identifier: "UTC")!) else { return nil }
        return max(local, utc)
    }

    /// `tmutil deletelocalsnapshots <date>` with the admin password through macOS. Nil for anything but a date, so
    /// no other text can reach the shell.
    static func deleteCommand(_ snapshot: String) -> [String]? {
        guard date(snapshot) != nil else { return nil }
        return admin("/usr/bin/tmutil deletelocalsnapshots \(snapshot)")
    }

    /// Runs one fixed shell line as root, after macOS asks for the password. The password never reaches us.
    /// `line` goes inside an AppleScript string, so its backslashes and quotes are escaped for AppleScript.
    static func admin(_ line: String) -> [String] {
        let quoted = line.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return ["/usr/bin/osascript", "-e", "do shell script \"\(quoted)\" with administrator privileges"]
    }

    static let lsregister =
        "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

    /// What a command's exit says. macOS's password window answers -128 when the user cancels it.
    static func outcome(_ result: CommandResult?) -> Outcome {
        guard let result else { return .failed }
        if result.status == 0 { return .done }
        return result.output.contains("-128") ? .cancelled : .failed
    }
}

extension Maintenance {
    static var live: Maintenance {
        let home = Paths.home
        let run = CommandRunner.live.run
        return Maintenance(
            running: { Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)) },
            savedStates: { running in await Background.run { oldSavedStates(home: home, running: running, now: Date()) } },
            mailCopies: { container in await Background.run { oldMailCopies(home: home, container: container, now: Date()) } },
            brokenLists: { await Background.run { brokenSharedLists(home: home) } },
            staleOpenWith: {
                await Background.run {
                    guard let r = run([lsregister, "-dump"], 60), r.status == 0 else { return nil }
                    return staleApps(dump: r.output, home: home, presence: presence)
                }
            },
            unregister: { path in await Background.run { run([lsregister, "-u", path], 20)?.status == 0 } },
            // Two minutes: the password window waits for the user.
            fix: { fix in await Background.run { outcome(run(fix.command, 120)) } },
            snapshots: {
                await Background.run {
                    guard let r = run(["/usr/bin/tmutil", "listlocalsnapshots", "/"], 20), r.status == 0 else { return nil }
                    return timeMachineDates(r.output)
                }
            },
            deleteSnapshot: { date in
                guard let argv = deleteCommand(date) else { return .failed }
                return await Background.run { outcome(run(argv, 300)) }
            },
            networkStores: {
                await Background.run {
                    guard let r = run(["/usr/bin/defaults", "read", domain, networkKey], 10) else { return nil }
                    // Not set at all is macOS's default: Finder writes them.
                    return r.status == 0 ? r.output.trimmingCharacters(in: .whitespacesAndNewlines) == "1" : false
                }
            },
            setNetworkStores: { off in
                await Background.run {
                    let argv =
                        off
                        ? ["/usr/bin/defaults", "write", domain, networkKey, "-bool", "true"]
                        : ["/usr/bin/defaults", "delete", domain, networkKey]
                    return run(argv, 10)?.status == 0
                }
            },
            failedBackups: { await Background.run(qos: .utility) { FailedBackup.live() } },
            touchID: { await Background.run { TouchIDSudo.read() } },
            setTouchID: { on in
                await Background.run { outcome(run(admin(on ? TouchIDSudo.enableScript : TouchIDSudo.disableScript), 120)) }
            })
    }

    static let domain = "com.apple.desktopservices"
    static let networkKey = "DSDontWriteNetworkStores"

    /// Reads no folder and runs nothing: what the demo and tests start from.
    static var fake: Maintenance {
        let home = Paths.home
        return Maintenance(
            running: { [] },
            savedStates: { _ in
                [
                    Found(path: home + "/Library/Saved Application State/com.example.Notes.savedState", bytes: 2_400_000),
                    Found(path: home + "/Library/Saved Application State/com.example.Paint.savedState", bytes: 18_100_000),
                ]
            },
            mailCopies: { _ in [Found(path: home + "/Library/Mail Downloads/6F1C-invoice", bytes: 1_200_000_000)] },
            brokenLists: { [] },
            staleOpenWith: { [home + "/.Trash/Old Editor.app"] },
            unregister: { _ in true },
            fix: { _ in .done },
            snapshots: { ["2026-12-08-091500", "2026-12-09-091500", "2026-12-11-081500"] },
            deleteSnapshot: { _ in .done },
            networkStores: { false },
            setNetworkStores: { _ in true },
            now: { Maintenance.date("2026-12-11-120000") ?? Date() })
    }
}
