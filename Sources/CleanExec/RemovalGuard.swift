// The checks every item passes before it may move, at planning and again right before the move.
// It judges the path as written and as the disk locates it, and refuses what holds something
// protected. NOTICE has the credit for the design; the code is our own.
import CleanKit
import Darwin
import Foundation

/// What an item looked like when it was planned. It moves only while the disk still shows exactly this.
struct Snapshot: Equatable, Sendable {
    var dev: Int32
    var ino: UInt64
    var mode: UInt16
    var size: Int64
    var mtime: Int64
    var mtimeNanos: Int
    var measure: Measure
}

func lstatOf(_ path: String) -> stat? {
    var st = stat()
    return lstat(path, &st) == 0 ? st : nil
}

public struct RemovalGuard: Sendable {
    /// At or inside these: part of macOS, never removed.
    static let systemTrees = ["/System", "/usr", "/bin", "/sbin", "/etc", "/private/etc", "/cores", "/Library/Apple", "/Library/Updates"]
    static let fixedPlaces = [
        "/", "/Applications", "/Library", "/Users", "/Users/Shared", "/Volumes", "/opt", "/private", "/private/var", "/private/tmp", "/var",
        "/tmp",
    ]
    /// Under the home folder: the user's own work, keys and synced data. Nothing at or inside these moves.
    /// The one never list, which the safety page shows with words (`SafetyPage.neverHome`).
    static let homeTrees = SafetyPage.neverHome.map(\.place)
    /// Under the home folder: these stay themselves (what is inside may go when a rule names it).
    static let homeKept = [
        "Library/Application Support", "Library/Caches", "Library/Preferences", "Library/Containers", "Library/Group Containers",
        "Library/Logs", "Library/Developer", "Library/LaunchAgents", "Library/Saved Application State",
    ]
    /// Under the home folder: where browsers keep profiles (history, logins, bookmarks, extensions). The folder
    /// stays, and so does everything inside except cache folders at their known places in `chromiumData`.
    static let browserRoots =
        (chromiumData + ["BraveSoftware", "Arc", "Firefox", "zen", "Orion"]).map { "Library/Application Support/" + $0 }
        + ["Library/Containers/com.apple.Safari"]
    /// Chromium "user data" folders, under `~/Library/Application Support`: profiles sit right inside.
    static let chromiumData = [
        "Google/Chrome", "Google/Chrome Beta", "Google/Chrome Dev", "Google/Chrome Canary", "Google/Chrome for Testing", "Chromium",
        "BraveSoftware/Brave-Browser", "BraveSoftware/Brave-Browser-Beta", "BraveSoftware/Brave-Browser-Nightly", "Microsoft Edge",
        "Microsoft Edge Beta", "Microsoft Edge Dev", "Microsoft Edge Canary", "Arc/User Data", "Vivaldi", "com.operasoftware.Opera",
        "com.operasoftware.OperaGX",
    ]
    /// Folder names that hold only caches (folded), allowed right in the user data folder or right in a profile.
    /// `<profile>/Service Worker/CacheStorage` is the one other place. Chromium's on-device AI model folder
    /// (`OptGuideOnDeviceModel`, folded below) is allowed right in the user data folder only: the browser downloads it again.
    static let browserCaches: Set<String> = ["cache", "code cache", "gpucache", "shadercache", "grshadercache"]

    /// Whether a path inside a browser root (folded, relative to the home) is at or inside one of its cache folders.
    static func isBrowserCache(_ rel: String) -> Bool {
        let support = "library/application support/"
        guard let data = chromiumData.map({ support + Paths.fold($0) }).filter({ Paths.isInside(rel, $0) }).max(by: { $0.count < $1.count })
        else { return false }
        let inside = rel.dropFirst(data.count + 1).split(separator: "/").map(String.init)
        // Google Chrome's user data is excluded: its model has its own rule and the provider skips Chrome,
        // so the imported rule must not one-click it by write age alone.
        if inside.first == "optguideondevicemodel" { return !data.hasPrefix(support + "google/chrome") }
        if inside.prefix(2).contains(where: browserCaches.contains) { return true }
        return inside.count >= 3 && inside[1] == "service worker" && inside[2] == "cachestorage"
    }
    /// Packages that are a photo, music or video library wherever they sit.
    static let librarySuffixes = SafetyPage.neverSuffixes

    /// Under the home folder: each child of these is one app's whole data folder. A hand pick never takes one whole
    /// (`handPickRefusal`); Uninstall and the rules that name what is inside still may.
    static let appDataRoots = ["Library/Containers", "Library/Group Containers", "Library/Application Support"]

    let home: String
    /// Folders outside the home whose contents may be removed (`/Applications` for uninstalls).
    let allowed: [String]
    let uid: uid_t
    /// Runs git for the unsaved-work check of a hand pick. Isolated runs never start a tool, so such a pick that holds a
    /// project stays.
    let git: CommandRunner
    /// What is held open right now, or nil when that cannot be read (then nothing moves).
    /// `fresh` asks for a new reading instead of one up to a second old.
    let openFiles: @Sendable (_ fresh: Bool) -> OpenFiles?
    private let roots: [String]
    private let homes: [String]
    private let homeDev: dev_t?

    public init(home: String, allowed: [String] = [], uid: uid_t = getuid()) {
        self.init(home: home, allowed: allowed, uid: uid, openFiles: OpenFiles.cached())
    }

    init(
        home: String, allowed: [String], uid: uid_t = getuid(), openFiles: @escaping @Sendable (Bool) -> OpenFiles?,
        git: CommandRunner = Paths.isolated ? .none : .live
    ) {
        self.home = home
        self.allowed = allowed
        self.uid = uid
        self.openFiles = openFiles
        self.git = git
        // Each root as written and as the disk names it (`/var` is `/private/var`).
        func spellings(_ p: String) -> [String] { Array(Set([p, Paths.real(p)].compactMap { $0 }.map(Paths.fold))) }
        homes = spellings(home)
        roots = homes + allowed.flatMap(spellings)
        homeDev = lstatOf(home)?.st_dev
    }

    static func located(_ path: String) -> String? {
        guard let parent = Paths.real((path as NSString).deletingLastPathComponent) else { return nil }
        return (parent == "/" ? "" : parent) + "/" + (path as NSString).lastPathComponent
    }

    /// The path with every folder that exists named as the disk names it, and the rest as written.
    static func nearest(_ path: String) -> String {
        var rest: [String] = []
        var p = path
        while p.count > 1 {
            if let r = Paths.real(p) { return ([r == "/" ? "" : r] + rest.reversed()).joined(separator: "/") }
            rest.append((p as NSString).lastPathComponent)
            p = (p as NSString).deletingLastPathComponent
        }
        return path
    }

    /// The item's own name as the disk spells it (a link is named, never followed). Two paths with one key are one item.
    static func key(_ path: String) -> String {
        if let st = lstatOf(path), st.st_mode & S_IFMT != S_IFLNK, let full = Paths.real(path) { return Paths.fold(full) }
        return Paths.fold(located(path) ?? nearest(path))
    }

    /// Why an item of this tier may not go, or nil. `protected` never goes; above `idle` only when picked by hand.
    static func tierRefusal(_ item: Item, maxTier: Tier, picked: Set<String>) -> String? {
        if item.tier == .protected { return "protected: \(Tier.protected.meaning)" }
        if picked.contains(item.path) || item.tier.goes(upTo: maxTier) { return nil }
        return !item.tier.autoCleanable
            ? "\(item.tier.rawValue) (\(item.tier.meaning)): only removed when you pick it" : "\(item.tier.rawValue): not in this plan"
    }

    /// Why this place may never be removed, judged from its name as written and as located. nil when it may.
    func placeRefusal(_ path: String, mustExist: Bool = true) -> String? {
        if path.contains("://") || !path.hasPrefix("/") { return "not a file on disk" }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        if parts.isEmpty || parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) || path.utf8.contains(0) {
            return "not a plain full path"
        }
        // Judged as written, as its folder is located, and as the disk spells the item itself: a disk that
        // ignores case and some Unicode differences opens a protected folder under names the lists do not hold.
        let located = Self.located(path)
        if located == nil && mustExist { return "its folder is gone" }
        for name in Set([Paths.fold(path), Paths.fold(located ?? Self.nearest(path)), Self.key(path)]) {
            if let why = nameRefusal(name) { return why }
        }
        return nil
    }

    private func nameRefusal(_ name: String) -> String? {
        func hit(_ list: [String], _ test: (String) -> Bool) -> String? { list.first { test(Paths.fold($0)) } }
        if let t = hit(Self.systemTrees, { name == $0 || Paths.isInside(name, $0) }) { return "part of macOS (\(t))" }
        if let t = hit(Self.fixedPlaces, { name == $0 }) { return "a system folder (\(t))" }
        guard roots.contains(where: { Paths.isInside(name, $0) }) else { return "outside your home folder" }
        if Self.librarySuffixes.contains(where: { s in name.split(separator: "/").contains { $0.hasSuffix(s) } }) {
            return "a photo, music or video library"
        }
        for h in homes where Paths.isInside(name, h) {
            let rel = String(name.dropFirst(h.count + 1))
            if !rel.contains("/") { return "a top-level folder of your home" }
            if let t = hit(Self.homeTrees, { rel == $0 || Paths.isInside(rel, $0) }) { return "in ~/\(t), which is never cleaned" }
            if let t = hit(Self.homeTrees + Self.homeKept + Self.browserRoots, { rel == $0 || Paths.isInside($0, rel) }) {
                return "holds ~/\(t), which stays"
            }
            if let b = hit(Self.browserRoots, { Paths.isInside(rel, $0) }), !Self.isBrowserCache(rel) {
                return "browser profile data in ~/\(b): only its caches are cleaned"
            }
        }
        // A root that is not the home (an allow-list folder) must not hold the home either.
        if homes.contains(where: { $0 == name || Paths.isInside($0, name) }) { return "holds your home folder" }
        return nil
    }

    /// Why an item picked freely by hand (`Item.handPickRule`) may not go, or nil. Nothing vouches for such an item but
    /// the user's click, so it may not be an app (Uninstall removes those with what they left), a whole app's data
    /// folder, or a project with work only on this Mac. Other items pass: a rule or a finder already judged them.
    func handPickRefusal(_ item: Item) -> String? {
        guard item.rule == Item.handPickRule, item.path.hasPrefix("/") else { return nil }
        let path = item.path
        let names = Set([Paths.fold(path), Paths.fold(Self.located(path) ?? Self.nearest(path)), Self.key(path)])
        // The bundle itself or anything inside one.
        if names.contains(where: { $0.split(separator: "/").contains { $0.hasSuffix(".app") } }) { return Self.isAnApp }
        // A project's history: the project needs it. The whole project folder is judged on its own (below).
        if names.contains(where: { $0.split(separator: "/").contains(".git") }) {
            return "a project’s history (.git), which the project needs"
        }
        for name in names {
            for h in homes where Paths.isInside(name, h) {
                let rel = String(name.dropFirst(h.count + 1))
                let parent = (rel as NSString).deletingLastPathComponent
                if Self.appDataRoots.contains(where: { Paths.fold($0) == parent }) || Self.isWholeContainerData(rel) {
                    return "all of an app’s saved data. To remove an app with its data, use Uninstall in Apps"
                }
            }
        }
        // Outside the home (Applications), a folder that holds an app: that app goes through Uninstall too.
        if !homes.contains(where: { h in names.contains { Paths.isInside($0, h) } }), Self.holdsApp(path) {
            return "holds an app. To remove an app, use Uninstall in Apps"
        }
        switch UnsavedWork.check(path, home: home, runner: git) {
        case .none: return nil
        case .unsaved(let project):
            return "a project with unsaved changes (\((project as NSString).lastPathComponent))"
        case .unknown(let why): return "could not check it for projects with unsaved changes: \(why)"
        }
    }

    /// Inside a sandboxed app's container, the folders that hold all its data: `Data`, `Data/Documents`, `Data/Library`
    /// and `Data/Library/Application Support`. `rel` is folded and relative to the home. `Data/Library/Caches` is not.
    static func isWholeContainerData(_ rel: String) -> Bool {
        let parts = rel.split(separator: "/").map(String.init)
        guard parts.count >= 4, parts[0] == "library", parts[1] == "containers", parts[3] == "data" else { return false }
        return [[], ["documents"], ["library"], ["library", "application support"]].contains(Array(parts.dropFirst(4)))
    }

    static let isAnApp = "an app. To remove an app with what it left behind, use Uninstall in Apps"

    /// An `.app` right in the folder or one level down.
    static func holdsApp(_ path: String) -> Bool {
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: path)) ?? [] {
            if name.lowercased().hasSuffix(".app") { return true }
            let sub = path + "/" + name
            guard let st = lstatOf(sub), st.st_mode & S_IFMT == S_IFDIR else { continue }
            if ((try? fm.contentsOfDirectory(atPath: sub)) ?? []).contains(where: { $0.lowercased().hasSuffix(".app") }) { return true }
        }
        return false
    }

    /// Why the item on disk may not move right now, or nil. Reads the disk; never changes it.
    func diskRefusal(_ path: String, fresh: Bool = false) -> String? {
        guard let st = lstatOf(path) else { return "no longer there" }
        let type = st.st_mode & S_IFMT
        if type == S_IFLNK { return "a symbolic link" }
        guard type == S_IFDIR || type == S_IFREG else { return "not a file or folder" }
        guard let homeDev, st.st_dev == homeDev else { return "on another disk" }
        guard st.st_uid == uid else { return "not owned by you" }
        if st.st_flags & UInt32(SF_RESTRICTED | SF_NOUNLINK | SF_IMMUTABLE | UF_IMMUTABLE) != 0 { return "locked or protected by macOS" }
        guard let open = openFiles(fresh) else { return "could not check which files are open" }
        guard let located = Paths.real(path) else { return "its folder is gone" }
        if let who = open.holder(of: located) { return "in use by \(who)" }
        return nil
    }

    func refusal(_ path: String) -> String? { placeRefusal(path) ?? diskRefusal(path) }

    /// Why what is on disk is not what the scan measured, or nil. `nested` is the size of the scan's other items
    /// inside this one, which the scan leaves out of a folder's own size. An item picked by hand has no scan to
    /// compare with (`newest` is 0).
    static func changedSinceScan(_ item: Item, now: Measure, nested: UInt64 = 0) -> String? {
        if now.errors > 0 { return "could not read everything inside it" }
        guard item.measure.newest > 0 else { return nil }
        if now.newest > item.measure.newest { return "changed since the scan" }
        // More than the scan accounted for: something was added, or it holds an item the scan left out.
        return now.bytes > item.bytes + nested ? "holds more than the scan saw" : nil
    }

    func snapshot(_ path: String) -> Snapshot? {
        guard let st = lstatOf(path) else { return nil }
        return Snapshot(
            dev: st.st_dev, ino: UInt64(st.st_ino), mode: st.st_mode, size: Int64(st.st_size), mtime: Int64(st.st_mtimespec.tv_sec),
            mtimeNanos: st.st_mtimespec.tv_nsec, measure: Walker.measure(path))
    }
}
