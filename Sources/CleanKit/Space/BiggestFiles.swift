// The person's own big files, wherever they sit in the home folder, for the Biggest Files list. Read-only.
import CoreServices
import Darwin
import Foundation

/// One big file, with what macOS knows about when it was last opened.
public struct BigFile: Sendable, Equatable, Identifiable {
    public enum Opened: Sendable, Equatable {
        case at(Date)
        /// macOS has the file in its index and knows no opening. It counts from the day the file arrived.
        case never(arrived: Date?)
        /// Not indexed, or Spotlight is off: nothing can be said.
        case unknown
    }

    public var id: String { path }
    public var path: String
    public var name: String { (path as NSString).lastPathComponent }
    /// On disk: what emptying the Trash would free.
    public var bytes: UInt64
    public var modified: Date
    public var opened: Opened
    /// Another file shares its blocks (a hard link or an APFS clone): removing this one alone may free nothing.
    public var shared: Bool
    /// False in the folders the remover never moves anything from (`SafetyPage.neverHome`).
    public var movable: Bool

    public init(path: String, bytes: UInt64, modified: Date, opened: Opened = .unknown, shared: Bool = false, movable: Bool = true) {
        self.path = path
        self.bytes = bytes
        self.modified = modified
        self.opened = opened
        self.shared = shared
        self.movable = movable
    }
}

public struct BiggestFilesReport: Sendable, Equatable {
    /// Biggest first.
    public var files: [BigFile] = []
    /// Files and folders that could not be read.
    public var unreadable: UInt64 = 0
    /// Ended early: `files` is only part of it.
    public var stopped = false
    public init(files: [BigFile] = [], unreadable: UInt64 = 0, stopped: Bool = false) {
        self.files = files
        self.unreadable = unreadable
        self.stopped = stopped
    }
}

/// Finds files of 250 MB and more, and those of 50 MB and more that were not opened or changed for six months.
///
/// Never looked into: the Library folder (app data, not your files), hidden folders, apps, photo and other libraries,
/// document packages, tools' own folders and git repositories, as for duplicates (`DuplicateFinder.enters`).
public struct BiggestFilesFinder: Sendable {
    public static let bigBytes: UInt64 = 250_000_000
    public static let oldBytes: UInt64 = 50_000_000
    public static let oldDays = 180

    var home: String
    var big = bigBytes
    var old = oldBytes
    var now = Date()
    /// Asked only about files big enough to be listed.
    var opened: @Sendable (String) -> BigFile.Opened = { Self.spotlight($0) }

    public init(home: String = Paths.home) { self.home = Paths.real(home) ?? home }

    /// `stop` is asked before each folder: true ends the look, with what was found so far.
    public func find(stop: @escaping @Sendable () -> Bool = { false }) -> BiggestFilesReport {
        let least = min(big, old)
        let library = Paths.fold(home + "/Library")
        let found = Locked<[WalkedFile]>([])
        let errors = Walker.files(
            [home], enters: { Paths.fold($0) != library && DuplicateFinder.enters($0) }, stop: stop
        ) { file in
            if file.onDisk >= least { found.update { $0.append(file) } }
        }
        var report = BiggestFilesReport(unreadable: errors.reduce(0, +))
        for file in found.get where !(file.path as NSString).lastPathComponent.hasPrefix(".") {
            let modified = Date(timeIntervalSince1970: Double(file.modified))
            let use = opened(file.path)
            guard file.onDisk >= big || isOld(modified, use) else { continue }
            report.files.append(
                BigFile(
                    path: file.path, bytes: file.onDisk, modified: modified, opened: use,
                    shared: file.links > 1 || file.cloneCount > 1,
                    movable: SafetyPage.neverReason("~" + file.path.dropFirst(home.count)) == nil))
        }
        report.files.sort { ($1.bytes, $0.path) < ($0.bytes, $1.path) }
        report.stopped = stop()
        return report
    }

    /// Six months without an opening or a change. Unknown is not old: a file nobody can vouch for is not called unused.
    private func isOld(_ modified: Date, _ use: BigFile.Opened) -> Bool {
        let cutoff = now.addingTimeInterval(-Double(Self.oldDays) * 86_400)
        guard modified < cutoff else { return false }
        switch use {
        case .at(let date): return date < cutoff
        // Its own dates can be older than the download, so the day it arrived decides.
        case .never(let arrived): return arrived.map { $0 < cutoff } ?? false
        case .unknown: return false
        }
    }

    static func spotlight(_ path: String) -> BigFile.Opened {
        guard let item = MDItemCreate(kCFAllocatorDefault, path as CFString), MDItemCopyAttribute(item, kMDItemContentType) != nil
        else { return .unknown }
        if let date = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date { return .at(date) }
        let added = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate
        return .never(arrived: added)
    }
}
