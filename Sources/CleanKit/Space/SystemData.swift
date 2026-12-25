// Measures the parts of the disk, group by group, in parallel: what macOS lumps into System Data,
// and the rest of the disk (macOS itself, apps, your files, Trash, other users and volumes) so the
// parts add up to the space used. Each folder is read with a limit, and every group is handed on as
// soon as it is measured. No admin prompt, no private API, no network. Nothing is deleted.
import CoreServices
import Darwin
import Foundation

/// What the breakdown asks of the system. Tests fake it; folders are read from fixture trees.
public protocol SpaceSystem: Sendable {
    func volume(_ path: String) -> VolumeSpace?
    func device(of path: String) -> String?
    func command(_ argv: [String], timeout: TimeInterval) -> CommandResult?
    /// The app's name for a bundle id, when an app with it is installed.
    func appName(bundleID: String) -> String?
}

public struct LiveSpaceSystem: SpaceSystem {
    public init() {}

    public func volume(_ path: String) -> VolumeSpace? {
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
        ]
        guard let v = try? URL(fileURLWithPath: path).resourceValues(forKeys: keys), let total = v.volumeTotalCapacity,
            let free = v.volumeAvailableCapacity
        else { return nil }
        let important = v.volumeAvailableCapacityForImportantUsage.map { max(0, $0) } ?? Int64(free)
        return VolumeSpace(capacity: UInt64(max(0, total)), free: UInt64(max(0, free)), availableWithPurgeable: UInt64(important))
    }

    public func device(of path: String) -> String? {
        var s = statfs()
        guard statfs(path, &s) == 0 else { return nil }
        let from = withUnsafeBytes(of: &s.f_mntfromname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return from.hasPrefix("/dev/") ? String(from.dropFirst(5)) : nil
    }

    public func command(_ argv: [String], timeout: TimeInterval) -> CommandResult? {
        CommandRunner.live.run(argv, timeout)
    }

    public func appName(bundleID: String) -> String? {
        guard let urls = LSCopyApplicationURLsForBundleIdentifier(bundleID as CFString, nil)?.takeRetainedValue() as? [URL],
            let url = urls.first
        else { return nil }
        let info = Bundle(url: url)?.infoDictionary
        let name = (info?["CFBundleDisplayName"] as? String) ?? (info?["CFBundleName"] as? String)
        return name ?? url.deletingPathExtension().lastPathComponent
    }
}

/// Where each part lives. `.live` is this Mac; tests point every path into a fixture tree.
public struct SpaceLocations: Sendable {
    public var home: String
    public var vm: String
    public var libraryCaches: String
    /// This user's temporary and cache folder under /private/var/folders. Nil when unknown.
    public var userTemp: String?
    public var simulatorImages: String
    /// Homebrew's install prefixes, Apple silicon first.
    public var homebrewPrefixes: [String]
    public var sharedLibrary: String
    public var applications: String
    public var users: String

    public init(
        home: String, vm: String, libraryCaches: String, userTemp: String?, simulatorImages: String, homebrewPrefixes: [String],
        sharedLibrary: String, applications: String, users: String
    ) {
        self.home = home
        self.vm = vm
        self.libraryCaches = libraryCaches
        self.userTemp = userTemp
        self.simulatorImages = simulatorImages
        self.homebrewPrefixes = homebrewPrefixes
        self.sharedLibrary = sharedLibrary
        self.applications = applications
        self.users = users
    }

    /// This Mac. With `CLM_ISOLATED=1` only the home folder is read.
    public static var live: SpaceLocations {
        let home = Paths.home
        guard !Paths.isolated else {
            let none = home + "/.clm-isolated-none"
            return SpaceLocations(
                home: home, vm: none, libraryCaches: none, userTemp: nil, simulatorImages: none, homebrewPrefixes: [],
                sharedLibrary: none, applications: none, users: none)
        }
        // $DARWIN_USER_CACHE_DIR is /var/folders/xx/yyyy/C; its parent holds the user's C, T and 0.
        let temp = Paths.darwinUserCacheDir.map { ($0 as NSString).deletingLastPathComponent }
        return SpaceLocations(
            home: home, vm: "/private/var/vm", libraryCaches: "/Library/Caches", userTemp: temp,
            simulatorImages: "/Library/Developer/CoreSimulator/Images", homebrewPrefixes: Paths.homebrewPrefixes,
            sharedLibrary: "/Library", applications: "/Applications", users: "/Users")
    }
}

/// A value worked out once and shared by the groups measured in parallel.
final class Once<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T?
    private var done = false
    func get(_ make: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        if done, let value { return value }
        let v = make()
        value = v
        done = true
        return v
    }
}

public struct SystemDataBreakdown: Sendable {
    public var locations: SpaceLocations
    public var system: any SpaceSystem
    /// Folders read under each System Data root at most. A root with more is shown as partly measured.
    public var folderCap: Int
    /// The same for your files and apps, which hold far more folders.
    public var homeFolderCap: Int
    public var topN: Int
    private let apfs = Once<ApfsSplit?>()

    public init(
        locations: SpaceLocations = .live, system: any SpaceSystem = LiveSpaceSystem(), folderCap: Int = 25_000,
        homeFolderCap: Int = 100_000, topN: Int = 8
    ) {
        self.locations = locations
        self.system = system
        self.folderCap = folderCap
        self.homeFolderCap = homeFolderCap
        self.topN = topN
    }

    static let noAdmin = "size not readable without admin"
    static let needsAccess = "needs Full Disk Access or admin"

    /// Reads the volume first, then measures every group in parallel, System Data first, telling
    /// `progress` as each is done (absent groups are not told). `scanItems` are the last scan's items.
    public func run(
        scanItems: [(path: String, bytes: UInt64)] = [], progress: @escaping @Sendable (SpaceProgress) -> Void = { _ in }
    ) async -> SpaceReport {
        let start = Date()
        let volume = system.volume(locations.home)
        progress(.volume(volume))
        // Two rounds: System Data first, so it is on screen in seconds; then the rest of the disk, whose
        // home folders hold far more files. Within a round every group is measured at once.
        var groups = await measure(SpaceKind.allCases.filter(\.isSystemData), progress)
        progress(.systemDataDone)
        groups += await measure(SpaceKind.allCases.filter { !$0.isSystemData }, progress)
        return Self.report(volume: volume, groups: groups, scanItems: scanItems, seconds: Date().timeIntervalSince(start))
    }

    private func measure(_ kinds: [SpaceKind], _ progress: @escaping @Sendable (SpaceProgress) -> Void) async -> [SpaceGroup] {
        await withTaskGroup(of: SpaceGroup.self) { tasks in
            for kind in kinds {
                tasks.addTask {
                    let g = await Self.offPool { self.group(kind) }
                    if g.size != .absent { progress(.group(g)) }
                    return g
                }
            }
            var all: [SpaceGroup] = []
            for await g in tasks { all.append(g) }
            return all
        }
    }

    /// Absent groups dropped, biggest first, and the remainder. Not `complete` (only the System Data groups so
    /// far): no remainder, since half the groups would leave most of the disk "not explained".
    public static func report(
        volume: VolumeSpace?, groups: [SpaceGroup], scanItems: [(path: String, bytes: UInt64)], seconds: Double, complete: Bool = true
    ) -> SpaceReport {
        let shown = groups.filter { $0.size != .absent }.sorted { a, b in
            let x = a.size.known ?? 0, y = b.size.known ?? 0
            return x != y ? x > y : a.kind.rawValue < b.kind.rawValue
        }
        let outside = SpaceMath.outside(scanItems, roots: groups.flatMap(\.roots))
        let rest = complete ? volume.map { SpaceMath.notExplained(used: $0.used, groups: shown, fromLastScan: outside) } : nil
        return SpaceReport(
            volume: volume, groups: shown, fromLastScan: outside, notExplained: rest, seconds: seconds, complete: complete)
    }

    /// Walker blocks its thread; keep it off Swift's cooperative pool.
    static func offPool<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { c in DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: work()) } }
    }

    public func group(_ kind: SpaceKind) -> SpaceGroup {
        let start = Date()
        var g = build(kind)
        g.seconds = Date().timeIntervalSince(start)
        return g
    }

    // MARK: - Where things are

    private var lib: String { locations.home + "/Library" }
    private var containerRoots: [String] { [lib + "/Containers", lib + "/Group Containers"] }
    private var developerParts: [(String, String)] {
        let d = lib + "/Developer"
        return [
            ("Xcode build files (DerivedData)", d + "/Xcode/DerivedData"),
            ("Xcode archives", d + "/Xcode/Archives"),
            ("iOS device support", d + "/Xcode/iOS DeviceSupport"),
            ("watchOS device support", d + "/Xcode/watchOS DeviceSupport"),
            ("Simulator devices", d + "/CoreSimulator/Devices"),
            ("Simulator caches", d + "/CoreSimulator/Caches"),
        ]
    }
    private var aiParts: [(String, String)] {
        let h = locations.home
        return [
            ("Ollama", h + "/.ollama/models"), ("LM Studio", h + "/.lmstudio/models"),
            ("LM Studio (old place)", h + "/.cache/lm-studio/models"), ("Hugging Face cache", h + "/.cache/huggingface/hub"),
        ]
    }
    private var colimaDisk: String { locations.home + "/.colima/_lima/colima/diffdisk" }
    private var photosLibrary: String { locations.home + "/Pictures/Photos Library.photoslibrary" }
    /// Library folders other groups measure whole; "Other Library files" is what is left.
    private var libraryNamed: [String] {
        [
            lib + "/Caches", lib + "/Application Support", lib + "/Mail", lib + "/Messages", lib + "/Mobile Documents",
            lib + "/Developer",
        ] + containerRoots
    }

    // MARK: - The groups

    private func build(_ kind: SpaceKind) -> SpaceGroup {
        switch kind {
        case .snapshots: return snapshots()
        case .vm: return vm()
        case .caches:
            let root = lib + "/Caches"
            let m = topChildren([root], skip: { $0 == "Homebrew" })
            return SpaceGroup(
                kind: kind, title: "App caches", what: "Files apps keep to start and load faster.",
                growsBack: "Yes: apps make them again as you use them.", next: .clean, size: m.size, entries: m.entries, roots: [root],
                unreadableFolders: m.blocked)
        case .appSupport:
            let root = lib + "/Application Support"
            let m = topChildren([root], skip: { $0 == "MobileSync" })
            return SpaceGroup(
                kind: kind, title: "Application Support",
                what: "Settings and data apps keep for themselves. An app you removed often leaves its folder here.",
                growsBack: "Only while the app is installed and used.", next: .uninstall, size: m.size, entries: m.entries,
                roots: [root], unreadableFolders: m.blocked)
        case .containers:
            let m = topChildren(containerRoots, skip: { $0 == "com.docker.docker" || $0.hasSuffix(".dev.orbstack") }) { appLabel($0) }
            return SpaceGroup(
                kind: kind, title: "App containers",
                what: "Data of App Store and sandboxed apps, one folder per app or app group.",
                growsBack: "Only while the app is installed and used.", next: .uninstall, size: m.size, entries: m.entries,
                roots: containerRoots, unreadableFolders: m.blocked)
        case .library:
            let parts = Self.others(under: lib, named: libraryNamed)
            let m = folded(parts.map { (($0 as NSString).lastPathComponent, $0) }, cap: folderCap)
            return SpaceGroup(
                kind: kind, title: "Other Library files",
                what: "Settings, logs, saved window states and other files apps keep in your Library.",
                growsBack: "Yes, while the apps that made them are used.", next: .uninstall, size: m.size, entries: m.entries,
                roots: parts, unreadableFolders: m.blocked)
        case .developer: return developer()
        case .docker: return docker()
        case .homebrew: return homebrew()
        case .systemCaches: return systemCaches()
        case .sharedLibrary:
            let parts = Self.others(under: locations.sharedLibrary, named: [locations.libraryCaches, locations.simulatorImages])
            let m = folded(parts.map { ($0, $0) }, cap: folderCap)
            return SpaceGroup(
                kind: kind, title: "Shared app files (/Library)",
                what: "Files apps install for every user: plug-ins, sound libraries, drivers, helpers.",
                growsBack: "Only when apps install them again.",
                next: .manual("They belong to the apps that installed them; remove the app, or use its own uninstaller."),
                size: m.size, entries: m.entries, roots: parts, unreadableFolders: m.blocked)
        case .aiModels:
            let m = measuredParts(aiParts, cap: folderCap)
            return SpaceGroup(
                kind: kind, title: "Local AI models",
                what: "Models downloaded to run AI on this Mac. Each is large and slow to download again.",
                growsBack: "Only if you download the model again.",
                next: .manual("Remove a model in the tool that downloaded it: `ollama rm`, LM Studio's model list, or `hf cache delete`."),
                size: m.size, entries: m.entries, roots: aiParts.map(\.1), unreadableFolders: m.blocked)
        case .backups:
            let root = lib + "/Application Support/MobileSync/Backup"
            let m = measuredParts([("iPhone and iPad backups", root)], cap: folderCap)
            return SpaceGroup(
                kind: kind, title: "iPhone and iPad backups", what: "Full backups of your devices made by Finder.",
                growsBack: "Each new backup of a device replaces its last one.",
                next: .yourData("Your data, never cleaned. Delete an old backup in Finder: select the device, then Manage Backups."),
                size: m.size, entries: m.entries, roots: [root], unreadableFolders: m.blocked)
        case .mail:
            let root = lib + "/Mail"
            let m = measuredParts([("Mail", root)], cap: folderCap)
            return SpaceGroup(
                kind: kind, title: "Mail", what: "Your mail and its attachments, kept on this Mac.", growsBack: "It grows with your mail.",
                next: .yourData("Your data, never cleaned. Delete large mail in Mail itself."),
                size: m.size, entries: m.entries, roots: [root], unreadableFolders: m.blocked)
        case .messages:
            let root = lib + "/Messages"
            let m = measuredParts([("Messages", root)], cap: folderCap)
            return SpaceGroup(
                kind: kind, title: "Messages", what: "Your messages and the photos and files sent in them.",
                growsBack: "It grows with your messages.",
                next: .yourData(
                    "Your data, never cleaned. Review large attachments in System Settings > General > Storage > Messages."),
                size: m.size, entries: m.entries, roots: [root], unreadableFolders: m.blocked)
        case .macOS: return macOS()
        case .apps:
            let roots = [locations.applications, locations.home + "/Applications"]
            let m = topChildren(roots, skip: { _ in false }, cap: homeFolderCap)
            return SpaceGroup(
                kind: kind, title: "Apps", what: "The apps in Applications, yours and the ones that came with this Mac.",
                growsBack: "Only when you install them again.", next: .uninstall, size: m.size, entries: m.entries, roots: roots,
                unreadableFolders: m.blocked)
        case .yourFiles: return yourFiles()
        case .iCloud:
            let root = lib + "/Mobile Documents"
            // All of Mobile Documents: iCloud Drive and the iCloud folders of apps such as Pages. Named for all of it.
            let m = measuredParts([("iCloud files kept on this Mac", root)], cap: homeFolderCap)
            return SpaceGroup(
                kind: kind, title: "iCloud files kept on this Mac",
                what: "Files in iCloud Drive and in apps' iCloud folders that are downloaded to this Mac.",
                growsBack: "Files you open are downloaded again.",
                next: .yourData("Your data, never cleaned. In Finder, Remove Download keeps a file in iCloud and frees its space here."),
                size: m.size, entries: m.entries, roots: [root], unreadableFolders: m.blocked)
        case .trash:
            let root = locations.home + "/.Trash"
            let m = measuredParts([("Trash", root)], cap: homeFolderCap)
            return SpaceGroup(
                kind: kind, title: "Trash",
                what: "Files you moved to the Trash, including what LightMac moved there (Undo can bring those back).",
                growsBack: "It grows until the Trash is emptied.",
                next: .manual("Empty it in Finder: Finder > Empty Trash. This screen never empties it."),
                size: m.size, entries: m.entries, roots: [root], unreadableFolders: m.blocked)
        case .otherUsers: return otherUsers()
        case .otherVolumes:
            guard let split = apfsSplit() else {
                return SpaceGroup(
                    kind: kind, title: "Other volumes on this disk", what: "Other volumes sharing this disk's space.",
                    growsBack: "", next: .manual("Manage them in Disk Utility."), size: .unreadable("not readable"))
            }
            let entries = split.others.map { SpaceEntry(name: $0.name, path: "volume:" + $0.device, size: Self.size(of: $0)) }
            return SpaceGroup(
                kind: kind, title: "Other volumes on this disk",
                what: "Other volumes that share this disk's space, such as another macOS or a volume you added.",
                growsBack: "They grow with what is stored on them.", next: .manual("Manage them in Disk Utility."),
                size: entries.isEmpty ? .absent : SpaceSize.sum(entries.map(\.size)), entries: entries)
        }
    }

    private func snapshots() -> SpaceGroup {
        let words = (
            title: "Local Time Machine snapshots",
            what: "Copies of the disk macOS keeps for a while so Time Machine and updates can go back.",
            grows: "Yes, while Time Machine is on: about one an hour, each kept up to a day.",
            next: SpaceNext.manual(
                "macOS removes them by itself when space runs low. To remove one now: Disk Utility, View > Show APFS Snapshots.")
        )
        guard let out = system.command(["tmutil", "listlocalsnapshots", "/"], timeout: 10), out.status == 0 else {
            return SpaceGroup(
                kind: .snapshots, title: words.title, what: words.what, growsBack: words.grows, next: words.next,
                size: .unreadable("tmutil did not answer"), unreadableFolders: 0)
        }
        let list = SnapshotList.parse(out.output)
        let day = Date.FormatStyle(date: .abbreviated, time: .shortened)
        let entries = list.map { s in
            SpaceEntry(name: s.date.map { $0.formatted(day) } ?? s.name, path: "snapshot:" + s.name, size: .unreadable(Self.noAdmin))
        }
        // A snapshot's size needs admin, not Full Disk Access: not counted as an unreadable folder.
        return SpaceGroup(
            kind: .snapshots, title: list.isEmpty ? words.title : "\(words.title) (\(list.count))", what: words.what,
            growsBack: words.grows, next: words.next, size: list.isEmpty ? .bytes(0, partial: false) : .unreadable(Self.noAdmin),
            entries: entries, unreadableFolders: 0)
    }

    /// A volume's size from `diskutil`; not readable (never zero) when it gave none.
    static func size(of v: ApfsVolume) -> SpaceSize {
        v.used.map { .bytes($0, partial: false) } ?? .unreadable("diskutil gave no size")
    }

    private func vm() -> SpaceGroup {
        let entries = files(in: locations.vm) { $0 == "sleepimage" || $0.hasPrefix("swapfile") }
        // The VM volume's use is the whole of it (swap, the sleep image and what macOS keeps beside them).
        let size: SpaceSize = apfsSplit()?.vm.map(Self.size(of:)) ?? total(entries, root: locations.vm)
        return SpaceGroup(
            kind: .vm, title: "Swap and sleep image",
            what: "Memory macOS moved to disk, and the copy of memory it keeps for deep sleep.",
            growsBack: "Yes: macOS makes them again as it needs them.",
            next: .manual("macOS manages these. A restart empties swap; there is nothing to delete by hand."),
            size: size, entries: entries, roots: [locations.vm])
    }

    private func macOS() -> SpaceGroup {
        let words = (
            title: "macOS itself",
            what: "The sealed system volume, plus the volumes macOS starts up, updates and recovers from."
        )
        guard let split = apfsSplit() else {
            return SpaceGroup(
                kind: .macOS, title: words.title, what: words.what, growsBack: "", next: .manual("macOS manages it."),
                size: .unreadable("not readable"), unreadableFolders: 0)
        }
        let label = ["System": "System (sealed, read-only)", "Preboot": "Preboot", "Recovery": "Recovery", "Update": "Update"]
        let entries = split.macOS.map { v in
            SpaceEntry(
                name: v.roles.first.flatMap { label[$0] } ?? v.name, path: "volume:" + v.device, size: Self.size(of: v))
        }.sorted(by: Self.biggestFirst)
        return SpaceGroup(
            kind: .macOS, title: words.title, what: words.what, growsBack: "It changes with each macOS update.",
            next: .manual("macOS manages it; nothing here can or should be removed."),
            size: entries.isEmpty ? .unreadable("not readable") : SpaceSize.sum(entries.map(\.size)), entries: entries,
            unreadableFolders: 0)
    }

    private func developer() -> SpaceGroup {
        let d = lib + "/Developer"
        var parts = developerParts + [("Simulator runtimes", locations.simulatorImages)]
        let other = Self.others(under: d, named: developerParts.map(\.1))
        let present = parts.filter { Paths.exists($0.1) && !Paths.isSymlink($0.1) }
        let sized = sizes(present.map(\.1) + other, cap: folderCap)
        let sizes = sized.sizes
        var entries = zip(present, sizes).map { SpaceEntry(name: $0.0.0, path: $0.0.1, size: $0.1) } + sized.sharedEntry(at: d)
        if !other.isEmpty {
            let otherSize = SpaceSize.sum(Array(sizes.dropFirst(present.count)))
            entries.append(SpaceEntry(name: "Other developer files", path: d + "/…", size: otherSize))
        }
        entries += simulatorRuntimeEntries()
        entries.sort(by: Self.biggestFirst)
        if let i = entries.firstIndex(where: { $0.path == d + "/Xcode/Archives" }) {
            entries[i].note = "Builds you shipped; keep the ones you may need to debug."
        }
        parts.append(("", d))
        return SpaceGroup(
            kind: .developer, title: "Xcode and simulators",
            what: "Build files, device symbols and simulators Xcode makes as you work.",
            growsBack: "Yes: the next build or device connection makes them again.", next: .clean,
            size: entries.isEmpty ? .absent : SpaceSize.sum(entries.map(\.size)), entries: entries,
            roots: parts.map(\.1), unreadableFolders: sizes.filter(\.isBlocked).count)
    }

    /// One line per installed simulator runtime, sized by what `simctl runtime list -j` says (their disk images sit
    /// in a system asset folder, not under /Library/Developer). Read only: nothing is offered to remove. Nothing
    /// when Xcode or simctl is missing or does not answer in time.
    private func simulatorRuntimeEntries() -> [SpaceEntry] {
        // Never start xcrun on a Mac with no simulators, nor when only the home folder is read.
        guard !Paths.isolated, Paths.exists((locations.simulatorImages as NSString).deletingLastPathComponent),
            let out = system.command(["xcrun", "simctl", "runtime", "list", "-j"], timeout: 15), out.status == 0
        else { return [] }
        return Self.simulatorRuntimes(listJSON: out.output, skipUnder: [locations.simulatorImages, locations.applications])
    }

    /// Runtimes from `simctl runtime list -j`: "iOS 26.5" and its size in bytes. Runtimes whose image is under
    /// `skipUnder` are left out: they are already measured as files there (legacy downloads, bundled with Xcode).
    static func simulatorRuntimes(listJSON: String, skipUnder: [String]) -> [SpaceEntry] {
        guard let map = try? JSONSerialization.jsonObject(with: Data(listJSON.utf8)) as? [String: [String: Any]] else { return [] }
        return map.values.compactMap { r -> SpaceEntry? in
            guard let bytes = (r["sizeBytes"] as? NSNumber)?.uint64Value, bytes > 0 else { return nil }
            let path = (r["path"] as? String) ?? ""
            if skipUnder.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) { return nil }
            let bundle = (((r["runtimeBundlePath"] as? String) ?? "") as NSString).lastPathComponent as NSString
            let named = bundle.deletingPathExtension
            let label = named.isEmpty ? ((r["runtimeIdentifier"] as? String) ?? "Simulator") : named
            var e = SpaceEntry(
                name: "\(label) simulator runtime", path: "simruntime:" + ((r["identifier"] as? String) ?? label),
                size: .bytes(bytes, partial: false))
            e.note = "Installed by Xcode; remove it in Xcode > Settings > Components."
            return e
        }.sorted(by: biggestFirst)
    }

    private func docker() -> SpaceGroup {
        let h = locations.home
        let disks: [(String, String)] = [
            ("Docker Desktop disk", h + "/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"),
            ("Docker Desktop disk", h + "/Library/Containers/com.docker.docker/Data/vms/0/Docker.raw"),
            ("OrbStack disk", h + "/Library/Group Containers/HUAQ24HBR6.dev.orbstack/data/data.img"),
            ("Colima disk", colimaDisk),
        ]
        let entries = disks.compactMap { name, path -> SpaceEntry? in
            guard let f = Self.fileSize(path) else { return nil }
            let note = f.logical > f.onDisk ? "Its length is \(AskTools.size(f.logical)), but only what it holds uses the disk." : nil
            return SpaceEntry(name: name, path: path, size: .bytes(f.onDisk, partial: false), logical: f.logical, note: note)
        }
        return SpaceGroup(
            kind: .docker, title: "Docker and Linux VMs",
            what: "One big disk file holding all your containers, images and build cache.",
            growsBack: "It grows as you pull images and build; it rarely shrinks by itself.",
            next: .manual(
                "Prune inside Docker (`docker system prune`, or Troubleshoot > Clean up in Docker Desktop). Never delete the disk file itself."
            ),
            size: entries.isEmpty ? .absent : total(entries), entries: entries, roots: entries.map(\.path))
    }

    private func homebrew() -> SpaceGroup {
        var paths: [(String, String)] = []
        for prefix in locations.homebrewPrefixes {
            if prefix == "/usr/local" {
                // /usr/local is shared with other tools: only Homebrew's own folders.
                paths += ["Cellar", "Caskroom", "Homebrew"].map { ("Homebrew in /usr/local/\($0)", prefix + "/" + $0) }
            } else {
                paths.append(("Homebrew (\(prefix))", prefix))
            }
        }
        paths.append(("Homebrew downloads", lib + "/Caches/Homebrew"))
        let m = measuredParts(paths, cap: folderCap)
        return SpaceGroup(
            kind: .homebrew, title: "Homebrew", what: "Command-line tools and apps installed with Homebrew, and its downloads.",
            growsBack: "Downloads and old versions pile up with each upgrade.", next: .clean,
            size: m.size, entries: m.entries, roots: paths.map(\.1), unreadableFolders: m.blocked)
    }

    private func systemCaches() -> SpaceGroup {
        var m = topChildren([locations.libraryCaches], skip: { _ in false })
        var roots = [locations.libraryCaches]
        if let temp = locations.userTemp {
            let t = measuredParts([("Your temporary files (/private/var/folders)", temp)], cap: folderCap)
            m.entries += t.entries
            m.size = SpaceSize.sum([m.size, t.size])
            m.blocked += t.blocked
            roots.append(temp)
        }
        m.entries.sort(by: Self.biggestFirst)
        return SpaceGroup(
            kind: .systemCaches, title: "System caches and temporary files",
            what: "Caches shared by all users (icons, fonts, updates) and this account's temporary files.",
            growsBack: "Yes: macOS makes them again.",
            next: .manual("macOS clears these itself; a restart clears temporary files. Folders owned by the system need admin to read."),
            size: m.size, entries: m.entries, roots: roots, unreadableFolders: m.blocked)
    }

    /// Everything in the home folder no other group measures, by top-level folder (Photos library named).
    private func yourFiles() -> SpaceGroup {
        let h = locations.home
        let named =
            [lib, h + "/.Trash", h + "/Applications", colimaDisk, photosLibrary] + aiParts.map(\.1)
        let parts = Self.others(under: h, named: named)
        // Shown by top-level folder: "Pictures" holds what is left of it once the Photos library has its own line.
        var labelled = parts.map { p in (String(p.dropFirst(h.count + 1).prefix { $0 != "/" }), p) }
        if Paths.exists(photosLibrary) { labelled.append(("Photos library", photosLibrary)) }
        let m = folded(labelled, cap: homeFolderCap)
        return SpaceGroup(
            kind: .yourFiles, title: "Your files",
            what: "Your folders: Desktop, Documents, Downloads, Pictures, projects and the rest of your home folder.",
            growsBack: "They grow with what you keep.",
            next: .yourData("Your data, never cleaned. Review the biggest folders in Finder yourself."),
            size: m.size, entries: m.entries, roots: labelled.map(\.1), unreadableFolders: m.blocked)
    }

    private func otherUsers() -> SpaceGroup {
        let me = (locations.home as NSString).lastPathComponent
        guard Paths.exists(locations.users) else {
            return SpaceGroup(
                kind: .otherUsers, title: "Other users", what: "", growsBack: "", next: .manual(""), size: .absent, unreadableFolders: 0)
        }
        guard let names = Dir.read(locations.users) else {
            return SpaceGroup(
                kind: .otherUsers, title: "Other users", what: "Home folders of the other accounts on this Mac.", growsBack: "",
                next: .manual("Each user manages their own files."), size: .unreadable(Self.needsAccess), unreadableFolders: 1)
        }
        let others = names.filter { $0.isDir && !$0.isSymlink && $0.name != me && !$0.name.hasPrefix(".") }
            .map { ($0.name == "Shared" ? "Shared folder" : $0.name, locations.users + "/" + $0.name) }
        let m = measuredParts(others, cap: folderCap)
        return SpaceGroup(
            kind: .otherUsers, title: "Other users and Shared",
            what: "Home folders of the other accounts on this Mac, and the Shared folder.",
            growsBack: "They grow with what those users keep.",
            next: .manual("Each user manages their own files. Their folders are private: they read as not readable here."),
            size: m.size, entries: m.entries, roots: others.map(\.1), unreadableFolders: m.blocked)
    }

    private func apfsSplit() -> ApfsSplit? {
        apfs.get {
            guard let data = system.device(of: locations.home),
                let out = system.command(["diskutil", "apfs", "list", "-plist"], timeout: 15), out.status == 0,
                let list = ApfsList.parse(out.output)
            else { return nil }
            return ApfsList.split(list, dataDevice: data, rootDevice: system.device(of: "/"))
        }
    }

    // MARK: - Measuring

    struct Measured {
        var size: SpaceSize
        var entries: [SpaceEntry]
        var blocked: Int
    }

    /// Named paths, each its own line; missing ones dropped.
    private func measuredParts(_ paths: [(String, String)], cap: Int) -> Measured {
        let present = paths.filter { Paths.exists($0.1) && !Paths.isSymlink($0.1) }
        let sized = sizes(present.map(\.1), cap: cap)
        let own = zip(present, sized.sizes).map { SpaceEntry(name: $0.0.0, path: $0.0.1, size: $0.1) }
        let entries = (own + sized.sharedEntry(at: present.first?.1 ?? "")).sorted(by: Self.biggestFirst)
        return Measured(
            size: entries.isEmpty ? .absent : SpaceSize.sum(entries.map(\.size)), entries: entries,
            blocked: entries.filter(\.size.isBlocked).count)
    }

    /// Paths measured, the biggest `topN` shown, the rest folded, locked ones on a line of their own.
    private func folded(_ paths: [(String, String)], cap: Int, listed: Bool = true) -> Measured {
        let sized = sizes(paths.map(\.1), cap: cap)
        // Parts with the same name are one line (a home folder measured in pieces around a named part).
        // Copies shared between two parts are one more line, counted once.
        var entries: [SpaceEntry] = sized.sharedEntry(at: paths.first?.1 ?? "")
        for (part, size) in zip(paths, sized.sizes) {
            if let i = entries.firstIndex(where: { $0.name == part.0 }) {
                entries[i].size = SpaceSize.sum([entries[i].size, size])
            } else {
                entries.append(SpaceEntry(name: part.0, path: part.1, size: size))
            }
        }
        let read = entries.filter { $0.size.known != nil }.sorted(by: Self.biggestFirst)
        let locked = entries.filter { $0.size == .unreadable(Self.needsAccess) }
        var shown = Array(read.prefix(topN))
        let rest = read.dropFirst(topN)
        if !rest.isEmpty {
            let restSize = SpaceSize.sum(rest.map(\.size))
            shown.append(SpaceEntry(name: "\(rest.count) more", path: (paths.first?.1 ?? "") + "/…more", size: restSize))
        }
        if locked.count == 1 {
            shown += locked
        } else if locked.count > 1 {
            shown.append(
                SpaceEntry(name: "\(locked.count) folders not readable", path: (paths.first?.1 ?? "") + "/…locked", size: locked[0].size))
        }
        let size: SpaceSize = entries.isEmpty ? (listed ? .bytes(0, partial: false) : .absent) : SpaceSize.sum(entries.map(\.size))
        return Measured(size: size, entries: shown, blocked: entries.filter(\.size.isBlocked).count)
    }

    /// Every child of the roots measured (one parallel walk), shown folded. An unlistable root is unreadable, never zero.
    private func topChildren(_ roots: [String], skip: (String) -> Bool, cap: Int? = nil, label: (String) -> String = { $0 }) -> Measured {
        var paths: [(String, String)] = []
        var unlisted: [SpaceEntry] = []
        var anyRoot = false, anyListed = false
        for root in roots where Paths.exists(root) {
            anyRoot = true
            guard let children = Dir.read(root) else {
                unlisted.append(SpaceEntry(name: Paths.tilde(root), path: root, size: .unreadable(Self.needsAccess)))
                continue
            }
            anyListed = true
            for c in children where !c.isSymlink && !skip(c.name) && c.name != ".DS_Store" {
                paths.append((label(c.name), root + "/" + c.name))
            }
        }
        guard anyRoot else { return Measured(size: .absent, entries: [], blocked: 0) }
        var m = folded(paths, cap: cap ?? folderCap, listed: anyListed)
        if !unlisted.isEmpty {
            m.entries = unlisted + m.entries
            m.size = anyListed ? SpaceSize.sum([m.size] + unlisted.map(\.size)) : unlisted[0].size
            m.blocked += unlisted.count
        }
        return m
    }

    /// What is under `base` that none of `named` covers: each child of `base`, and of every folder on the
    /// way down to a named path, that is neither named nor holds a named path. Symlinks are left out.
    static func others(under base: String, named: [String]) -> [String] {
        guard Paths.isDir(base), let children = Dir.read(base) else { return [] }
        var out: [String] = []
        for c in children where !c.isSymlink && c.name != ".DS_Store" {
            let p = base + "/" + c.name
            if named.contains(p) { continue }
            if c.isDir, named.contains(where: { $0.hasPrefix(p + "/") }) {
                out += others(under: p, named: named)
            } else {
                out.append(p)
            }
        }
        return out
    }

    /// Files in a folder picked by name, on disk and by length. Unlistable folder: one unreadable line.
    private func files(in dir: String, _ pick: (String) -> Bool) -> [SpaceEntry] {
        guard Paths.exists(dir) else { return [] }
        guard let names = Dir.read(dir) else { return [SpaceEntry(name: dir, path: dir, size: .unreadable(Self.needsAccess))] }
        return names.filter { !$0.isDir && !$0.isSymlink && pick($0.name) }.compactMap { e in
            let p = dir + "/" + e.name
            guard let f = Self.fileSize(p) else { return nil }
            return SpaceEntry(name: e.name, path: p, size: .bytes(f.onDisk, partial: false), logical: f.logical)
        }.sorted(by: Self.biggestFirst)
    }

    /// The row for clones and hard links whose copies sit in two of a group's folders.
    public static let sharedRow = "Shared between folders (counted once)"

    /// Sizes of paths, and the copies they share with each other (counted once, in no path's size).
    struct Sized {
        var sizes: [SpaceSize]
        var shared: UInt64

        /// The shared row, when anything is shared.
        func sharedEntry(at path: String) -> [SpaceEntry] {
            guard shared > 0 else { return [] }
            return [SpaceEntry(name: SystemDataBreakdown.sharedRow, path: path + "/…shared", size: .bytes(shared, partial: false))]
        }
    }

    /// Sizes of paths that are not inside one another, read together with a folder limit per path.
    /// Nothing listable: unreadable. Something read and something blocked: partly readable, with what was read.
    /// A clone or hard link with copies under two of the paths is in neither path's size but in `shared`, once.
    func sizes(_ paths: [String], cap: Int? = nil) -> Sized {
        guard !paths.isEmpty else { return Sized(sizes: [], shared: 0) }
        var readable: [Int] = []
        var out = [SpaceSize](repeating: .absent, count: paths.count)
        for (i, p) in paths.enumerated() {
            var st = stat()
            guard lstat(p, &st) == 0 else { continue }
            if (st.st_mode & S_IFMT) == S_IFDIR {
                guard let d = opendir(p) else { out[i] = .unreadable(Self.needsAccess); continue }
                closedir(d)
            }
            readable.append(i)
        }
        let walk = Walker.measure(readable.map { paths[$0] }, folderCap: cap ?? folderCap)
        for (i, m) in zip(readable, walk.roots) {
            // A folder in iCloud uses no space here: only what failed to read makes a size unknown.
            if m.measure.errors > m.measure.inCloud {
                out[i] = m.measure.bytes == 0 && m.measure.files == 0 ? .unreadable(Self.needsAccess) : .partlyReadable(m.measure.bytes)
            } else {
                out[i] = .bytes(m.measure.bytes, partial: m.partial)
            }
        }
        return Sized(sizes: out, shared: walk.shared)
    }

    /// A file's length and the space it really uses (a sparse file uses less). Nil when missing or not a file.
    static func fileSize(_ path: String) -> (logical: UInt64, onDisk: UInt64)? {
        var st = stat()
        guard lstat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { return nil }
        return (UInt64(max(0, st.st_size)), UInt64(max(0, st.st_blocks)) * 512)
    }

    private func total(_ entries: [SpaceEntry], root: String? = nil) -> SpaceSize {
        if entries.isEmpty { return root.map { Paths.exists($0) ? .bytes(0, partial: false) : .absent } ?? .absent }
        return SpaceSize.sum(entries.map(\.size))
    }

    /// "com.apple.mail" → "Mail"; "group.com.apple.notes" and "UBF8T346G9.Office" tried without their prefix.
    private func appLabel(_ folder: String) -> String {
        var id = folder
        if id.hasPrefix("group.") { id.removeFirst(6) }
        let parts = id.split(separator: ".", maxSplits: 1)
        if parts.count == 2, parts[0].count == 10, parts[0].allSatisfy({ $0.isUppercase || $0.isNumber }) { id = String(parts[1]) }
        if let name = system.appName(bundleID: id) ?? (id != folder ? system.appName(bundleID: folder) : nil) {
            return "\(name) (\(folder))"
        }
        return folder
    }

    static func biggestFirst(_ a: SpaceEntry, _ b: SpaceEntry) -> Bool {
        let x = a.size.known ?? 0, y = b.size.known ?? 0
        return x != y ? x > y : a.name < b.name
    }
}
