// "What is System Data?": the things macOS lumps into System Data on this Mac, each with its
// size, what it is, whether it grows back and what you can do. Report only: nothing here
// deletes, moves or offers a file. Apple's own System Data number has no public API, so this
// never claims to reproduce it; what nothing here accounts for is shown as "not explained yet".
import Foundation

public struct VolumeSpace: Sendable, Equatable, Codable {
    public var capacity: UInt64
    /// Really free now (`volumeAvailableCapacity`).
    public var free: UInt64
    /// Free plus what macOS would purge for an important use (`volumeAvailableCapacityForImportantUsage`).
    public var availableWithPurgeable: UInt64

    public init(capacity: UInt64, free: UInt64, availableWithPurgeable: UInt64) {
        self.capacity = capacity
        self.free = free
        self.availableWithPurgeable = availableWithPurgeable
    }

    public var used: UInt64 { capacity > free ? capacity - free : 0 }
    /// Data macOS counts as available because it may remove it by itself (caches, snapshots).
    public var purgeable: UInt64 { availableWithPurgeable > free ? availableWithPurgeable - free : 0 }
}

/// A size as it could be read. Unreadable is never shown as zero.
public enum SpaceSize: Sendable, Equatable, Codable {
    /// `partial`: the reading limit was reached; the real size is larger.
    case bytes(UInt64, partial: Bool)
    /// Something was read and something was blocked (privacy, permissions): this many bytes were read.
    case partlyReadable(UInt64)
    /// Nothing could be read; the words say what it needs ("needs Full Disk Access").
    case unreadable(String)
    case absent

    public var known: UInt64? {
        switch self {
        case .bytes(let b, _), .partlyReadable(let b): b
        case .unreadable, .absent: nil
        }
    }

    public var isPartial: Bool {
        switch self {
        case .bytes(_, let p): p
        case .partlyReadable: true
        case .unreadable, .absent: false
        }
    }

    public var isBlocked: Bool {
        switch self {
        case .partlyReadable, .unreadable: true
        case .bytes, .absent: false
        }
    }

    static func sum(_ sizes: [SpaceSize]) -> SpaceSize {
        let read = sizes.compactMap(\.known)
        if read.isEmpty {
            if let why = sizes.lazy.compactMap({ s -> String? in if case .unreadable(let w) = s { return w } else { return nil } }).first {
                return .unreadable(why)
            }
            return .absent
        }
        let total = read.reduce(0, +)
        if sizes.contains(where: \.isBlocked) { return .partlyReadable(total) }
        return .bytes(total, partial: sizes.contains(where: \.isPartial))
    }
}

public struct SpaceEntry: Sendable, Equatable, Codable, Identifiable {
    public var id: String { path }
    public var name: String
    public var path: String
    public var size: SpaceSize
    /// A sparse file's length when it is larger than what it holds on disk (Docker.raw).
    public var logical: UInt64?
    public var note: String?

    public init(name: String, path: String, size: SpaceSize, logical: UInt64? = nil, note: String? = nil) {
        self.name = name
        self.path = path
        self.size = size
        self.logical = logical
        self.note = note
    }
}

/// The parts of the disk this Mac can name: what macOS lumps into System Data, and the rest of the
/// disk, shown so the parts add up to the space used.
public enum SpaceKind: String, Sendable, CaseIterable, Codable {
    case snapshots, vm, caches, appSupport, containers, library, developer, docker, homebrew, systemCaches, sharedLibrary, aiModels,
        backups, mail, messages
    case macOS, apps, yourFiles, iCloud, trash, otherUsers, otherVolumes

    /// Data that exists only here. Never cleaned, never offered.
    public var isYourData: Bool { [.backups, .mail, .messages, .yourFiles, .iCloud].contains(self) }

    /// Part of what macOS may count as System Data. False: "the rest of your disk", which macOS
    /// shows under its own names (macOS, Applications, Documents, iCloud Drive, Trash).
    public var isSystemData: Bool {
        ![.macOS, .apps, .yourFiles, .iCloud, .trash, .otherUsers, .otherVolumes].contains(self)
    }
}

/// What the user can do about a group. clmfm's own screens only where clmfm already handles it.
public enum SpaceNext: Sendable, Equatable, Codable {
    /// Clean finds these and moves the safe ones to the Trash, with Undo.
    case clean
    /// They belong to apps: Apps > Installed removes an app with its files.
    case uninstall
    /// clmfm does not touch these; the honest manual step.
    case manual(String)
    /// Your data: never cleaned. The words say where to manage it yourself.
    case yourData(String)

    public var opensScreen: Bool {
        switch self {
        case .clean, .uninstall: true
        case .manual, .yourData: false
        }
    }
}

public struct SpaceGroup: Sendable, Equatable, Codable, Identifiable {
    public var id: SpaceKind { kind }
    public let kind: SpaceKind
    public var title: String
    public var what: String
    /// Whether it comes back after removal, in words.
    public var growsBack: String
    /// Never a screen button for your data, whatever was passed in.
    public let next: SpaceNext
    public var size: SpaceSize
    public var entries: [SpaceEntry]
    /// Folders and files this group covers, so the last scan's items inside are not counted twice.
    public var roots: [String]
    public var seconds: Double
    /// Folders inside that could not be read, fully or partly. Full Disk Access may open them.
    public var unreadableFolders: Int
    /// Folders read only up to the folder limit ("or more"): how much of them was not read is unknown.
    public var cappedFolders: Int

    public init(
        kind: SpaceKind, title: String, what: String, growsBack: String, next: SpaceNext, size: SpaceSize,
        entries: [SpaceEntry] = [], roots: [String] = [], seconds: Double = 0, unreadableFolders: Int? = nil,
        cappedFolders: Int? = nil
    ) {
        self.unreadableFolders = unreadableFolders ?? entries.filter { $0.size.isBlocked }.count
        self.cappedFolders = cappedFolders ?? entries.filter { if case .bytes(_, true) = $0.size { true } else { false } }.count
        self.kind = kind
        self.title = title
        self.what = what
        self.growsBack = growsBack
        if kind.isYourData, !Self.isYourData(next) {
            self.next = .yourData("Your data: LightMac never cleans it.")
        } else {
            self.next = next
        }
        self.size = size
        self.entries = entries
        self.roots = roots
        self.seconds = seconds
    }

    private static func isYourData(_ n: SpaceNext) -> Bool {
        if case .yourData = n { return true }
        return false
    }
}

public struct SpaceReport: Sendable, Equatable, Codable {
    public var volume: VolumeSpace?
    public var groups: [SpaceGroup]
    /// Items of the last scan that no group covers.
    public var fromLastScan: UInt64
    /// Used space minus what the groups and the last scan account for. Nil without the volume.
    public var notExplained: UInt64?
    public var seconds: Double
    /// False while only the System Data groups are measured and the rest of the disk is not yet.
    public var complete: Bool

    public init(
        volume: VolumeSpace?, groups: [SpaceGroup], fromLastScan: UInt64, notExplained: UInt64?, seconds: Double, complete: Bool = true
    ) {
        self.volume = volume
        self.groups = groups
        self.fromLastScan = fromLastScan
        self.notExplained = notExplained
        self.seconds = seconds
        self.complete = complete
    }

    public var unreadableFolders: Int { groups.reduce(0) { $0 + $1.unreadableFolders } }
    public var cappedFolders: Int { groups.reduce(0) { $0 + $1.cappedFolders } }
    public var snapshotCount: Int { groups.first { $0.kind == .snapshots }?.entries.count ?? 0 }
    public var systemData: [SpaceGroup] { groups.filter(\.kind.isSystemData) }
    public var rest: [SpaceGroup] { groups.filter { !$0.kind.isSystemData } }
}

public struct ApfsVolume: Sendable, Equatable, Codable {
    public var name: String
    public var device: String
    public var roles: [String]
    /// Nil when `diskutil` gave no usable `CapacityInUse`: shown as not readable, never as zero.
    public var used: UInt64?
}

/// The volumes of the container this Mac's data lives in, sorted by what they are.
public struct ApfsSplit: Sendable, Equatable {
    /// This Mac's sealed system volume, Preboot, Recovery and Update.
    public var macOS: [ApfsVolume]
    public var vm: ApfsVolume?
    public var data: ApfsVolume?
    /// Everything else in the container: another macOS, a volume you added.
    public var others: [ApfsVolume]
}

public enum ApfsList {
    /// Containers and their volumes. Nil when the output is not the plist `diskutil` writes.
    public static func parse(_ output: String) -> [(reference: String, volumes: [ApfsVolume])]? {
        guard let data = output.data(using: .utf8),
            let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
            let containers = root["Containers"] as? [[String: Any]]
        else { return nil }
        return containers.map { c in
            let volumes = (c["Volumes"] as? [[String: Any]] ?? []).compactMap { v -> ApfsVolume? in
                guard let device = v["DeviceIdentifier"] as? String else { return nil }
                let used = (v["CapacityInUse"] as? NSNumber).flatMap { $0.int64Value >= 0 ? $0.uint64Value : nil }
                return ApfsVolume(name: v["Name"] as? String ?? device, device: device, roles: v["Roles"] as? [String] ?? [], used: used)
            }
            return (c["ContainerReference"] as? String ?? "", volumes)
        }
    }

    /// Splits the container holding `dataDevice` ("disk3s5"). `rootDevice` is what "/" is mounted
    /// from ("disk3s1s1", a snapshot of the system volume "disk3s1"). Nil when the data volume is not listed.
    public static func split(
        _ containers: [(reference: String, volumes: [ApfsVolume])], dataDevice: String, rootDevice: String?
    ) -> ApfsSplit? {
        guard let c = containers.first(where: { $0.volumes.contains { $0.device == dataDevice } }) else { return nil }
        var split = ApfsSplit(macOS: [], vm: nil, data: nil, others: [])
        for v in c.volumes {
            if v.device == dataDevice {
                split.data = v
            } else if let root = rootDevice, root == v.device || root.hasPrefix(v.device + "s") {
                split.macOS.append(v)
            } else if v.roles.contains("VM") {
                split.vm = v
            } else if !v.roles.isEmpty, v.roles.allSatisfy({ ["Preboot", "Recovery", "Update", "xART", "Hardware"].contains($0) }) {
                split.macOS.append(v)
            } else {
                split.others.append(v)
            }
        }
        return split
    }
}

/// What the breakdown has so far: the volume first, then each group as it is measured.
public enum SpaceProgress: Sendable, Equatable {
    case volume(VolumeSpace?)
    case group(SpaceGroup)
    /// Every System Data group has been told; the rest of the disk is being measured.
    case systemDataDone
}

/// A local snapshot, as `tmutil listlocalsnapshots` names it.
public struct LocalSnapshot: Sendable, Equatable, Codable {
    public var name: String
    /// From a Time Machine name (`com.apple.TimeMachine.2026-12-09-101112.local`); nil for other snapshots.
    public var date: Date?
}

public enum SpaceMath {
    /// Bytes the groups account for. Unreadable sizes add nothing: they are not guessed.
    public static func explained(_ groups: [SpaceGroup]) -> UInt64 {
        groups.reduce(0) { $0 + ($1.size.known ?? 0) }
    }

    /// The last scan's bytes outside every group root. An item inside a root, or holding one, is
    /// left out (counted by the group, or it would count the group twice); a nested item counts once.
    public static func outside(_ items: [(path: String, bytes: UInt64)], roots: [String]) -> UInt64 {
        func inside(_ p: String, _ r: String) -> Bool { p == r || p.hasPrefix(r.hasSuffix("/") ? r : r + "/") }
        var total: UInt64 = 0
        var counted: [String] = []
        for item in items.filter({ $0.path.hasPrefix("/") }).sorted(by: { $0.path.count < $1.path.count }) {
            if roots.contains(where: { inside(item.path, $0) || inside($0, item.path) }) { continue }
            if counted.contains(where: { inside(item.path, $0) }) { continue }
            counted.append(item.path)
            total += item.bytes
        }
        return total
    }

    /// What nothing here accounts for. Never negative: overlaps can make the parts add up to more than used.
    public static func notExplained(used: UInt64, groups: [SpaceGroup], fromLastScan: UInt64) -> UInt64 {
        let accounted = explained(groups) &+ fromLastScan
        return used > accounted ? used - accounted : 0
    }
}

public enum SnapshotList {
    /// Snapshot names from `tmutil listlocalsnapshots /`. The header, blank lines, errors and
    /// anything that is not one plain name are skipped.
    public static func parse(_ output: String) -> [LocalSnapshot] {
        output.split(whereSeparator: \.isNewline).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasSuffix(":"), line.contains("."),
                line.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) })
            else { return nil }
            return LocalSnapshot(name: line, date: date(line))
        }
    }

    /// `com.apple.TimeMachine.2026-12-09-101112.local` → that local time.
    static func date(_ name: String) -> Date? {
        let parts = name.split(separator: ".")
        guard let stamp = parts.first(where: { $0.count == 17 && $0.filter { $0 == "-" }.count == 3 }) else { return nil }
        let f = stamp.split(separator: "-")
        guard f.count == 4, f[3].count == 6, let y = Int(f[0]), let mo = Int(f[1]), let d = Int(f[2]), let hms = Int(f[3]) else {
            return nil
        }
        var c = DateComponents()
        c.year = y; c.month = mo; c.day = d
        c.hour = hms / 10000; c.minute = hms / 100 % 100; c.second = hms % 100
        guard (1...12).contains(mo), (1...31).contains(d), c.hour! < 24, c.minute! < 60, c.second! < 60 else { return nil }
        return Calendar(identifier: .gregorian).date(from: c)
    }
}
