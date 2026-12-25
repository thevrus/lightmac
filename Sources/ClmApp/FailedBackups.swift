import CleanKit
import Darwin
import Foundation

/// A Time Machine backup that never finished: an `.inProgress` folder on a backup disk, untouched for two days.
/// Report only. It is on another disk, root's, and Time Machine's to manage, so LightMac never removes it.
/// Where to look and the two-day window follow another project (NOTICE).
struct FailedBackup: Sendable, Equatable, Identifiable {
    var id: String { path }
    var path: String
    /// The backup disk's name, as Finder shows it.
    var disk: String
    /// Nil when it could not be measured in time.
    var bytes: UInt64?

    /// "A failed backup holds 12 GB on Backup Disk".
    var line: String {
        bytes.map { "A failed backup holds \($0.bytesText) on \(disk)" } ?? "A failed backup is on \(disk)"
    }

    static let note = "Time Machine manages its own disk, so LightMac leaves it alone."
    /// Younger than this, the backup may still be running.
    static let window: TimeInterval = 48 * 3600

    /// Folders named `*.inProgress` or `*.inprogress` right on the disk (APFS backups) or up to three levels into
    /// `Backups.backupdb` (HFS backups), not links, untouched for `window`. Reads names and dates only.
    static func find(disks: [(name: String, mount: String)], now: Date, size: (String) -> UInt64?) -> [FailedBackup] {
        var out: [FailedBackup] = []
        /// A real folder, not a link, and when it last changed.
        func folder(_ path: String) -> Int? {
            var st = stat()
            guard lstat(path, &st) == 0, st.st_mode & S_IFMT == S_IFDIR else { return nil }
            return st.st_mtimespec.tv_sec
        }
        // A few folder listings on a backup disk: not a hot path.
        func look(_ dir: String, depth: Int, disk: String) {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] {
                let path = dir + "/" + name
                guard let mtime = folder(path) else { continue }
                if name.lowercased().hasSuffix(".inprogress") {
                    if now.timeIntervalSince1970 - Double(mtime) >= window {
                        out.append(FailedBackup(path: path, disk: disk, bytes: size(path)))
                    }
                } else if depth > 1 {
                    look(path, depth: depth - 1, disk: disk)
                }
            }
        }
        for d in disks where folder(d.mount) != nil {
            look(d.mount, depth: 1, disk: d.name)
            if folder(d.mount + "/Backups.backupdb") != nil { look(d.mount + "/Backups.backupdb", depth: 3, disk: d.name) }
        }
        return out
    }

    /// The mounted Time Machine disks, from `tmutil destinationinfo -X`. Network ones are left out.
    static func disks(plist: String) -> [(name: String, mount: String)] {
        guard let data = plist.data(using: .utf8),
            let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
            let list = root["Destinations"] as? [[String: Any]]
        else { return [] }
        return list.compactMap { d in
            guard let mount = d["MountPoint"] as? String, !mount.isEmpty, (d["Kind"] as? String) != "Network" else { return nil }
            return ((d["Name"] as? String) ?? (mount as NSString).lastPathComponent, mount)
        }
    }

    /// Reads the Mac: one `tmutil` call, then only the disks it names. `du` gets 30 seconds per backup.
    static func live(_ runner: CommandRunner = .live) -> [FailedBackup] {
        guard let r = runner.run(["/usr/bin/tmutil", "destinationinfo", "-X"], 10), r.status == 0 else { return [] }
        return find(disks: disks(plist: r.output), now: Date()) { path in
            guard let du = runner.run(["/usr/bin/du", "-sk", path], 30), du.status == 0,
                let kb = du.output.split(whereSeparator: \.isWhitespace).first.flatMap({ UInt64($0) })
            else { return nil }
            return kb * 1024
        }
    }
}
