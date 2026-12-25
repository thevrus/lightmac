// What starts with your Mac: launch agents and daemons outside Apple's system folder, and the login
// items macOS lists. Read-only: it lists and explains. Nothing here unloads, disables, moves or
// removes anything, and it never asks for an admin password.
import CoreServices
import Darwin
import Foundation

public struct StartupItem: Sendable, Equatable, Codable, Identifiable {
    public enum Kind: String, Sendable, Codable {
        /// `~/Library/LaunchAgents`: runs for you only.
        case userAgent
        /// `/Library/LaunchAgents`: runs for every user who logs in.
        case agent
        /// `/Library/LaunchDaemons`: runs as the system, from startup.
        case daemon
        /// An app that opens at login (System Settings > Login Items).
        case loginItem
        /// A background item macOS lists whose record is not in the folders above (often inside an app).
        case backgroundItem
    }

    /// The record path, or `btm:` and the identifier for an item from macOS's list.
    public var id: String
    public var label: String
    public var name: String
    /// The app it belongs to, or the label's vendor ("com.google").
    public var owner: String
    /// The app bundle the program sits in, when that app is installed.
    public var ownerApp: String?
    /// The installed app this belongs to, found by where its program sits or by its bundle identifier. Nil: none found.
    public var app: String?
    public var appName: String?
    /// Where the record is: a plist path, or where macOS keeps its list.
    public var record: String
    public var kind: Kind
    public var program: String?
    public var runsAtLogin: Bool
    /// What launchd does when it stops, from `KeepAlive` (launchd.plist(5)). Nil: it is not started again.
    public var restart: Restart?
    /// What else starts it: a timer, a file change, a disk. Nil: only login or a request.
    public var trigger: Trigger?
    /// Turned off: launchd's own on/off list when it names the item, the plist's `Disabled` otherwise.
    public var disabled: Bool
    public var programMissing: Bool
    /// The program is gone and no app it sat in is installed: left over from an app that is no longer installed.
    public var leftover: Bool

    public enum Restart: String, Sendable, Codable {
        /// `KeepAlive` true: started again whenever it stops.
        case always
        /// `SuccessfulExit` true: started again each time it exits cleanly.
        case afterSuccess
        /// `SuccessfulExit` false: started again when it exits with an error.
        case afterFailure
        /// `Crashed` true: started again when it crashes.
        case afterCrash
        /// `PathState` with every path true: kept running while the path exists.
        case whilePathExists
        /// `PathState` with every path false: kept running while the path does not exist.
        case whilePathMissing
        /// Anything else (other jobs, `AfterInitialDemand`, the retired `NetworkState`, unknown keys, several keys
        /// that launchd ORs): no meaning is guessed.
        case conditional
    }

    public enum Trigger: String, Sendable, Codable { case timer, files, mount }

    public init(
        id: String, label: String, name: String, owner: String, ownerApp: String? = nil, app: String? = nil, appName: String? = nil,
        record: String, kind: Kind, program: String?, runsAtLogin: Bool = false, restart: Restart? = nil, trigger: Trigger? = nil,
        disabled: Bool = false, programMissing: Bool = false, leftover: Bool = false
    ) {
        self.id = id
        self.label = label
        self.name = name
        self.owner = owner
        self.ownerApp = ownerApp
        self.app = app
        self.appName = appName
        self.record = record
        self.kind = kind
        self.program = program
        self.runsAtLogin = runsAtLogin
        self.restart = restart
        self.trigger = trigger
        self.disabled = disabled
        self.programMissing = programMissing
        self.leftover = leftover
    }

    public var staysRunning: Bool { restart == .always }

    public var when: String {
        if disabled { return "Turned off" }
        let start = kind == .daemon ? "Starts with the Mac" : "Starts at login"
        if restart == .always { return start + " and keeps running" }
        let base: String =
            if runsAtLogin { start } else {
                switch trigger {
                case .timer: "Runs now and then"
                case .files: "Runs when certain files change"
                case .mount: "Runs when a disk is mounted"
                case nil: "Starts only when something asks for it"
                }
            }
        let again: String? =
            switch restart {
            case .always, nil: nil
            case .afterSuccess: "starts again each time it finishes without an error"
            case .afterFailure: "restarts if it stops with an error"
            case .afterCrash: "restarts if it crashes"
            case .whilePathExists: "kept running while a file it watches is there"
            case .whilePathMissing: "kept running while a file it watches is not there"
            case .conditional: "macOS restarts it under conditions the item sets"
            }
        return again.map { base + "; " + $0 } ?? base
    }

    public var kindWords: String {
        switch kind {
        case .userAgent: "Launch agent, for you only"
        case .agent: "Launch agent, for every user"
        case .daemon: "Background service, runs as the system"
        case .loginItem: "Opens at login"
        case .backgroundItem: "Background item macOS lists"
        }
    }

    /// The one warning there is. Nil for an item whose program is there.
    public var note: String? {
        if leftover { return "Left over from an app that is no longer installed: its program is gone." }
        if programMissing { return "The program it points at is missing inside \(owner)." }
        return nil
    }
}

public struct StartupReport: Sendable, Equatable, Codable {
    public var items: [StartupItem]
    /// Records that exist but could not be read as a launchd plist.
    public var unreadable: [String]
    /// Sources not read, each with the reason in words.
    public var notRead: [String]
    /// Records only the system may read (their file permissions). Their names are all that can be said.
    public var protected: [String]
    /// Items whose on/off state launchd's own list changed from what their plist says.
    public var overridden: Int

    public init(items: [StartupItem], unreadable: [String], notRead: [String], protected: [String] = [], overridden: Int = 0) {
        self.items = items
        self.unreadable = unreadable
        self.notRead = notRead
        self.protected = protected
        self.overridden = overridden
    }

    /// "com.jumpcloud.agent" from a protected record's file name.
    public static func label(ofRecord path: String) -> String {
        ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    public var leftovers: Int { items.filter(\.leftover).count }
}

public struct StartupGroup: Sendable, Equatable, Identifiable {
    public var id: String { owner }
    public var owner: String
    public var ownerApp: String?
    public var items: [StartupItem]
    public var leftovers: Int { items.filter(\.leftover).count }

    /// Grouped by app, groups holding a leftover first, then by name. Inside a group, leftovers first.
    public static func groups(_ items: [StartupItem]) -> [StartupGroup] {
        let byOwner = Dictionary(grouping: items, by: \.owner)
        let groups = byOwner.map { owner, held in
            StartupGroup(
                owner: owner, ownerApp: held.compactMap(\.ownerApp).first,
                items: held.sorted { ($0.leftover ? 0 : 1, $0.name.lowercased()) < ($1.leftover ? 0 : 1, $1.name.lowercased()) })
        }
        return groups.sorted { a, b in
            let la = a.leftovers > 0 ? 0 : 1, lb = b.leftovers > 0 ? 0 : 1
            return (la, a.owner.lowercased()) < (lb, b.owner.lowercased())
        }
    }
}

/// What `sfltool dumpbtm` gave, or why it was not run.
public enum LoginItemsDump: Sendable, Equatable {
    case text(String)
    case notRun(String)
}

/// The only reads the finder does. Tests pass a fixture tree.
public protocol StartupFiles: Sendable {
    func list(_ dir: String) -> [String]?
    func read(_ path: String) -> Data?
    /// The file is there but its permissions keep this user out.
    func denied(_ path: String) -> Bool
    func exists(_ path: String) -> Bool?
    func loginItems() -> LoginItemsDump
}

/// Files on disk under `root` ("" on the real Mac).
public struct DiskStartupFiles: StartupFiles {
    let root: String
    let dump: @Sendable () -> LoginItemsDump

    public init(root: String = "", dump: @escaping @Sendable () -> LoginItemsDump) {
        self.root = root
        self.dump = dump
    }

    /// The largest record read. launchd plists are a few KB; anything bigger is not one.
    static let maxRecord = 1_048_576

    public func list(_ dir: String) -> [String]? { try? FileManager.default.contentsOfDirectory(atPath: root + dir) }

    /// A regular file of at most 1 MB, else nil. A FIFO or device is never opened: reading one could block.
    public func read(_ path: String) -> Data? {
        var st = stat()
        guard stat(root + path, &st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_size <= Self.maxRecord else { return nil }
        return FileManager.default.contents(atPath: root + path)
    }
    public func denied(_ path: String) -> Bool { access(root + path, R_OK) != 0 && errno == EACCES }

    public func exists(_ path: String) -> Bool? {
        var st = stat()
        if stat(root + path, &st) == 0 { return true }
        return errno == ENOENT || errno == ENOTDIR ? false : nil
    }

    public func loginItems() -> LoginItemsDump { dump() }

    public static let live = DiskStartupFiles(dump: { LoginItemsReader(uid: getuid(), run: LiveCommand.run).dump() })
}

/// macOS's own Login Items list. `sfltool dumpbtm` asks for an admin password unless it runs as root, so it
/// is started only when it already is (`sudo clm startup`, the user's own choice). The app never runs as root.
public struct LoginItemsReader: Sendable {
    let uid: uid_t
    let run: @Sendable (_ argv: [String], _ timeout: TimeInterval) -> CommandResult?

    public init(uid: uid_t, run: @escaping @Sendable (_ argv: [String], _ timeout: TimeInterval) -> CommandResult?) {
        self.uid = uid
        self.run = run
    }

    public func dump() -> LoginItemsDump {
        guard uid == 0 else { return .notRun("macOS asks for an admin password to list them, and LightMac never asks for one") }
        guard let r = run(["/usr/bin/sfltool", "dumpbtm"], 10), r.status == 0 else { return .notRun("macOS did not list them") }
        return .text(r.output)
    }
}

public struct StartupFinder: Sendable {
    let files: any StartupFiles
    let home: String
    let uid: uid_t
    /// Whether LaunchServices knows an app with this bundle identifier anywhere on the Mac. Tests pass their own.
    let appIsKnown: @Sendable (String) -> Bool

    public init(
        files: any StartupFiles, home: String = NSHomeDirectory(), uid: uid_t = getuid(),
        appIsKnown: @escaping @Sendable (String) -> Bool = { _ in false }
    ) {
        self.files = files
        self.home = home
        self.uid = uid
        self.appIsKnown = appIsKnown
    }

    /// LaunchServices: any registered app with this bundle identifier, on any volume.
    public static let launchServices: @Sendable (String) -> Bool = { id in
        guard let urls = LSCopyApplicationURLsForBundleIdentifier(id as CFString, nil)?.takeRetainedValue() as? [URL] else {
            return false
        }
        return !urls.isEmpty
    }

    /// launchd's own on/off lists, readable without admin: the system's for daemons, this user's for agents.
    static let overrideFolder = "/var/db/com.apple.xpc.launchd"

    /// Label → turned off, or nil when the list cannot be read. Nothing is claimed from a list not read.
    func overrides(_ file: String) -> [String: Bool]? {
        guard let data = files.read(Self.overrideFolder + "/" + file) else { return nil }
        let dict = Plist.dictionary(data)
        return dict?.compactMapValues { $0 as? Bool }
    }

    public static var live: StartupFinder { StartupFinder(files: DiskStartupFiles.live, appIsKnown: launchServices) }

    /// Lists the three launchd folders and macOS's login items. `/System/Library` is Apple's and never read.
    public func find() -> StartupReport {
        var items: [StartupItem] = [], unreadable: [String] = [], notRead: [String] = [], protected: [String] = []
        var overridden = 0
        let system = overrides("disabled.plist"), user = overrides("disabled.\(uid).plist")
        let folders: [(String, StartupItem.Kind)] = [
            (LaunchJobs.userAgents(home: home), .userAgent), (LaunchJobs.systemFolders[0], .agent), (LaunchJobs.systemFolders[1], .daemon),
        ]
        for (dir, kind) in folders {
            guard let names = files.list(dir) else {
                // A folder that is not there holds nothing; one that is there but unreadable is said.
                if files.exists(dir) != false { notRead.append("\(Paths.tilde(dir)) could not be read.") }
                continue
            }
            for name in names.sorted() where name.hasSuffix(".plist") {
                let path = dir + "/" + name
                guard let data = files.read(path) else {
                    if files.denied(path) { protected.append(path) } else { unreadable.append(path) }
                    continue
                }
                // `<dict/>`: launchd starts nothing from it.
                if let dict = Plist.dictionary(data), dict.isEmpty {
                    continue
                }
                guard var item = Self.item(plist: data, path: path, kind: kind) else {
                    unreadable.append(path)
                    continue
                }
                if Self.isApple(label: item.label, program: item.program) { continue }
                // Daemons live in the system domain; agents in this user's. launchd's list beats the plist.
                if let off = (kind == .daemon ? system : user)?[item.label] {
                    if off != item.disabled { overridden += 1 }
                    item.disabled = off
                }
                items.append(finish(item))
            }
        }
        switch files.loginItems() {
        case .text(let text):
            let records = Set(items.map(\.record)), labels = Set(items.map(\.label))
            var seen = Set<String>()
            for r in LoginItemsParser.items(text) {
                guard let item = loginItem(r), !records.contains(item.record), !labels.contains(item.label),
                    seen.insert(item.id).inserted
                else { continue }
                items.append(item)
            }
        case .notRun(let why):
            notRead.append("Login Items and background items macOS lists: \(why).")
        }
        if !items.isEmpty {
            let apps = installedApps()
            items = items.map { named($0, apps: apps) }
        }
        return StartupReport(items: items, unreadable: unreadable, notRead: notRead, protected: protected, overridden: overridden)
    }

    // MARK: The app an item belongs to

    /// An app in one of the Applications folders: where it is, its name as Finder shows it, and its bundle identifier.
    struct FoundApp: Sendable, Equatable {
        var path: String
        var name: String
        var id: String?
    }

    /// The apps straight inside /Applications, /Applications/Utilities and ~/Applications. Only their Info.plist is read.
    /// Also one folder down (Setapp, Adobe, Utilities), never deeper.
    func installedApps() -> [FoundApp] {
        ["/Applications", home + "/Applications"].flatMap { dir -> [FoundApp] in
            let names = (files.list(dir) ?? []).sorted()
            let top = names.filter { $0.hasSuffix(".app") }.map { dir + "/" + $0 }
            let below = names.filter { !$0.hasSuffix(".app") && !$0.hasPrefix(".") }.flatMap { sub in
                (files.list(dir + "/" + sub) ?? []).sorted().filter { $0.hasSuffix(".app") }.map { dir + "/" + sub + "/" + $0 }
            }
            return (top + below).map { path in
                FoundApp(path: path, name: String((path as NSString).lastPathComponent.dropLast(4)), id: bundleID(path))
            }
        }
    }

    /// An app that may still own this item: one named like its gone bundle, one of the same vendor in the app folders,
    /// or one LaunchServices knows by an identifier that starts its label. Any of these, and the item is not gone.
    func mayStillBeInstalled(_ i: StartupItem, apps: [FoundApp]) -> Bool {
        let gone = i.program.flatMap(Self.appBundle).map { ((($0 as NSString).lastPathComponent) as NSString).deletingPathExtension }
        if let gone, apps.contains(where: { $0.name.lowercased() == gone.lowercased() }) { return true }
        let parts = i.label.split(separator: ".").map(String.init)
        if parts.count >= 3 {
            let vendor = (parts[0] + "." + parts[1] + ".").lowercased()
            if apps.contains(where: { $0.id?.lowercased().hasPrefix(vendor) == true }) { return true }
            for n in 3...parts.count where appIsKnown(parts.prefix(n).joined(separator: ".")) { return true }
        }
        return false
    }

    func bundleID(_ app: String) -> String? {
        guard let data = files.read(app + "/Contents/Info.plist"),
            let dict = Plist.dictionary(data)
        else { return nil }
        return dict["CFBundleIdentifier"] as? String
    }

    /// Finds the installed app: the one its program sits in, else the app whose bundle identifier starts its label (or
    /// its helper's identifier, or its program's dotted file name), else the app named like the Application Support
    /// folder its program sits in. Nothing is guessed from the vendor alone: two apps of one vendor are not told apart.
    /// An item whose app is found this way is not left over, whatever happened to its program.
    func named(_ raw: StartupItem, apps: [FoundApp]) -> StartupItem {
        var i = raw
        if let own = i.ownerApp, let app = apps.first(where: { $0.path == own }) {
            i.app = app.path
            i.appName = app.name
            return i
        }
        var ids = [i.label]
        if let own = i.ownerApp, let id = bundleID(own) { ids.append(id) }
        if let file = i.program.map({ ($0 as NSString).lastPathComponent }), file.contains(".") { ids.append(file) }
        let wanted = ids.map { $0.lowercased() }
        let byID = apps.filter { app in
            guard let id = app.id?.lowercased(), id.split(separator: ".").count >= 3 else { return false }
            return wanted.contains { $0 == id || $0.hasPrefix(id + ".") }
        }
        .max { ($0.id?.count ?? 0) < ($1.id?.count ?? 0) }
        let bySupport = i.program.flatMap(Self.supportFolder).flatMap { folder in
            apps.first { $0.name.lowercased() == folder.lowercased() }
        }
        if let app = byID ?? bySupport {
            i.app = app.path
            i.appName = app.name
            i.leftover = false
        }
        if i.leftover, mayStillBeInstalled(i, apps: apps) { i.leftover = false }
        return i
    }

    /// "Aside" for a program under `…/Library/Application Support/Aside/`.
    static func supportFolder(_ program: String) -> String? {
        guard let r = program.range(of: "/Library/Application Support/") else { return nil }
        let rest = program[r.upperBound...].split(separator: "/")
        return rest.count >= 2 ? String(rest[0]) : nil
    }

    /// A launchd plist, binary or XML. Nil when it is not a dictionary with a label.
    static func item(plist data: Data, path: String, kind: StartupItem.Kind) -> StartupItem? {
        guard let dict = Plist.dictionary(data),
            let label = dict["Label"] as? String, !label.isEmpty
        else { return nil }
        let program = LaunchJobs.program(dict)
        let (restart, atLoad) = keepAlive(dict["KeepAlive"])
        let trigger: StartupItem.Trigger? =
            if dict["StartInterval"] != nil || dict["StartCalendarInterval"] != nil {
                .timer
            } else if dict["WatchPaths"] != nil || dict["QueueDirectories"] != nil {
                .files
            } else if dict["StartOnMount"] as? Bool == true {
                .mount
            } else {
                nil
            }
        return StartupItem(
            id: path, label: label, name: label, owner: label, record: path, kind: kind, program: program,
            runsAtLogin: (dict["RunAtLoad"] as? Bool ?? false) || atLoad, restart: restart, trigger: trigger,
            disabled: dict["Disabled"] as? Bool ?? false)
    }

    /// `KeepAlive` as launchd.plist(5) defines it. "The use of this key implicitly implies RunAtLoad, causing launchd
    /// to speculatively launch the job", so any form but `false` starts it at load. True restarts it whenever it
    /// stops; `SuccessfulExit` after an exit with status zero (true) or not (false); `Crashed` true after a crash;
    /// `PathState` while its paths exist (true) or not (false). Anything else, or several keys, is conditional.
    static func keepAlive(_ value: Any?) -> (StartupItem.Restart?, atLoad: Bool) {
        switch value {
        case let b as Bool: return b ? (.always, true) : (nil, false)
        case let d as [String: Any] where !d.isEmpty:
            guard d.count == 1, let (key, v) = d.first else { return (.conditional, true) }
            switch (key, v) {
            case ("SuccessfulExit", let exit as Bool): return (exit ? .afterSuccess : .afterFailure, true)
            case ("Crashed", true as Bool): return (.afterCrash, true)
            case ("PathState", let paths as [String: Any]) where !paths.isEmpty:
                let states = Set(paths.values.compactMap { $0 as? Bool })
                guard states.count == 1, paths.values.allSatisfy({ $0 is Bool }) else { return (.conditional, true) }
                return (states.first! ? .whilePathExists : .whilePathMissing, true)
            default: return (.conditional, true)
            }
        default: return (nil, false)
        }
    }

    /// Apple's own: a `com.apple.` label running a program from the sealed system. A `com.apple.` label running
    /// anything else is shown, since Apple does not put its own programs there.
    static func isApple(label: String, program: String?) -> Bool {
        guard let program else { return label.hasPrefix("com.apple.") }
        if program.hasPrefix("/System/") { return true }
        let system = ["/usr/bin/", "/usr/sbin/", "/usr/libexec/", "/usr/lib/", "/bin/", "/sbin/", "/Library/Apple/"]
        return label.hasPrefix("com.apple.") && system.contains(where: program.hasPrefix)
    }

    /// Fills in the name, the owner and whether the program is still there.
    func finish(_ raw: StartupItem) -> StartupItem {
        var i = raw
        if let program = i.program, program.hasPrefix("/") {
            // A shell or system tool ("/bin/zsh -lc …") says nothing of its own: the label does.
            let tool = ["/bin/", "/usr/bin/", "/usr/sbin/", "/sbin/"].contains(where: program.hasPrefix)
            i.name = tool ? i.label : (program as NSString).lastPathComponent
        }
        return owned(i, fallback: Self.vendor(i.label))
    }

    /// The owner and the missing-program check. A relative path, `~` or a bare name ("node") is not checked: only
    /// a full path can be said to be gone. Left over only when no app it sat in is installed.
    func owned(_ raw: StartupItem, fallback: String) -> StartupItem {
        var i = raw
        if let program = i.program, program.hasPrefix("/") { i.programMissing = files.exists(program) == false }
        if let bundle = i.program.flatMap(Self.appBundle) {
            i.owner = ((bundle as NSString).lastPathComponent as NSString).deletingPathExtension
            if files.exists(bundle) == true { i.ownerApp = bundle }
        } else {
            i.owner = fallback
        }
        // Gone only for a program that sat inside an app bundle on the startup disk. A script, a Homebrew binary or
        // anything on another volume (which may only be unplugged) is never called gone.
        let bundle = i.program.flatMap(Self.appBundle)
        let onStartupDisk = i.program.map { !$0.hasPrefix("/Volumes/") } ?? false
        i.leftover = i.programMissing && i.ownerApp == nil && bundle != nil && onStartupDisk
        return i
    }

    /// `/Applications/Zoom.app` for any path inside it, or for the bundle itself.
    static func appBundle(_ path: String) -> String? {
        if path.hasSuffix(".app") { return path }
        guard let r = path.range(of: ".app/") else { return nil }
        return String(path[..<r.lowerBound]) + ".app"
    }

    /// "com.google" from "com.google.keystone.agent"; a short label stays whole.
    static func vendor(_ label: String) -> String {
        let parts = label.split(separator: ".")
        return parts.count >= 3 ? parts.prefix(2).joined(separator: ".") : label
    }

    /// One record of macOS's list as an item. Nil for developer records and Apple's own.
    func loginItem(_ r: LoginItemRecord) -> StartupItem? {
        let type = r.type.lowercased()
        guard !type.contains("developer") else { return nil }
        let urlPath = r.url.flatMap { URL(string: $0)?.path }.map { $0.hasSuffix("/") && $0.count > 1 ? String($0.dropLast()) : $0 }
        guard let program = r.executable ?? urlPath else { return nil }
        // The identifier carries a type number in front: "2.com.docker.docker".
        let label: String = {
            guard let id = r.identifier else { return r.name ?? program }
            if let dot = id.firstIndex(of: "."), Int(id[..<dot]) != nil { return String(id[id.index(after: dot)...]) }
            return id
        }()
        if Self.isApple(label: label, program: program) || urlPath?.hasPrefix("/System/") == true { return nil }
        let isApp = type.hasPrefix("app")
        let settings = "Login Items list in System Settings"
        let record = urlPath.map { $0.hasSuffix(".plist") ? $0 : settings } ?? settings
        let item = StartupItem(
            id: "btm:" + (r.identifier ?? program), label: label, name: r.name?.removingPercentEncoding ?? r.name ?? label,
            owner: label, record: record, kind: isApp ? .loginItem : .backgroundItem, program: program, runsAtLogin: true,
            disabled: r.disposition?.contains("disabled") ?? false)
        return owned(item, fallback: r.developer ?? Self.vendor(label))
    }
}

public struct LoginItemRecord: Sendable, Equatable {
    public var name: String?
    public var type: String
    public var disposition: String?
    public var identifier: String?
    public var url: String?
    public var executable: String?
    public var developer: String?
}

/// Reads `sfltool dumpbtm` text: records start with "#1:", fields are "Key: value". Text it does not know is skipped.
public enum LoginItemsParser {
    public static func items(_ text: String) -> [LoginItemRecord] {
        var out: [LoginItemRecord] = []
        var fields: [String: String]?
        func flush() {
            guard let f = fields, let type = f["Type"], f["Name"] != nil || f["Identifier"] != nil else { return }
            out.append(
                LoginItemRecord(
                    name: f["Name"], type: type, disposition: f["Disposition"], identifier: f["Identifier"], url: f["URL"],
                    executable: f["Executable Path"], developer: f["Developer Name"]))
        }
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#"), line.hasSuffix(":"), Int(line.dropFirst().dropLast()) != nil {
                flush()
                fields = [:]
                continue
            }
            guard fields != nil, let sep = line.range(of: ": ") else { continue }
            let key = String(line[..<sep.lowerBound]), value = String(line[sep.upperBound...]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty, !value.isEmpty else { continue }
            fields?[key] = value
        }
        flush()
        return out
    }
}
