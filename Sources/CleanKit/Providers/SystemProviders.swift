import Darwin
import Foundation

extension Providers {
    // MARK: Broken launch items

    /// Launch agents and daemons whose program no longer exists, found the way the fresh finder
    /// finds them (`LaunchItems`: only a target we can read for sure, only a path that is really
    /// gone). The ones in `/Library` need an administrator: listed, not ours to move.
    ///
    /// `junk` only when every one of these holds (`goneForSure`): the plist is a plain file straight
    /// inside `~/Library/LaunchAgents`, at least a week old, and launchd runs its program itself
    /// (`Program`, or the first of `ProgramArguments`) from an absolute path that does not exist and is
    /// not on a disk that may just be unplugged. Anything else is `review`.
    static func launchItems(_ rule: Rule, home: String, isolated: Bool, now: Int64) -> [Scanner.Candidate] {
        LaunchItems.findings(home: home, isolated: isolated, apps: AppIndex([])).compactMap { f in
            guard !Paths.isSymlink(f.path) else { return nil }
            let label = ((f.path as NSString).lastPathComponent as NSString).deletingPathExtension
            var reasons = ["points to a missing app: \(f.reason)"]
            if !f.path.hasPrefix(home + "/") { reasons.append("listed only: removing it needs an administrator") }
            var v = Verdict(tier: .review, label: "\(label) (\(rule.name))", reasons: reasons)
            if let age = goneForSure(f.path, home: home, now: now) {
                v.tier = .junk
                v.reasons.append("its program is gone for sure; the plist is \(Scanner.span(age)) old")
            }
            return Scanner.Candidate(path: f.path, rule: rule, fromEach: false, verdict: v)
        }
    }

    /// The age of a launch agent plist that may go without asking, or nil: see `launchItems`.
    ///
    /// The program must sit in a place that is always on this Mac (`sureRoots`), never in one a package manager is
    /// replacing right now (`upgrading`), and no folder on the way to it below that place may be a link: a link may
    /// point at a disk that is not plugged in. A plist with `BundleProgram` runs a program inside an app's bundle,
    /// which `Program` does not name: never sure.
    static func goneForSure(_ path: String, home: String, now: Int64) -> Int64? {
        let folder = LaunchJobs.userAgents(home: home)
        var st = stat()
        guard (path as NSString).deletingLastPathComponent == folder, !Paths.isSymlink(folder), lstat(path, &st) == 0,
            st.st_mode & S_IFMT == S_IFREG, !hasBundleProgram(path), let target = LaunchItems.target(ofPlist: path), target.direct,
            target.path.hasPrefix("/"), !target.path.split(separator: "/").contains(where: { $0 == ".." || $0 == "." }),
            let root = (sureRoots(home: home).first { target.path.hasPrefix($0) }),
            !upgrading.contains(where: { target.path.lowercased().hasPrefix($0.lowercased()) }),
            !linkOnTheWay(target.path, below: root),
            LaunchItems.isMissing(target.path)
        else { return nil }
        let age = now - max(Int64(st.st_mtimespec.tv_sec), Int64(st.st_birthtimespec.tv_sec))
        return age >= 7 * 86400 ? age : nil
    }

    /// Places that are on this Mac's own disk whenever the user is logged in.
    static func sureRoots(home: String) -> [String] { [home + "/", "/Applications/", "/Library/", "/usr/local/", "/opt/"] }

    /// Homebrew swaps these during an upgrade (its links in bin and sbin too): a program missing there may be back in a minute.
    static let upgrading = [
        "/opt/homebrew/", "/usr/local/opt/", "/usr/local/Cellar/", "/usr/local/Homebrew/", "/usr/local/bin/", "/usr/local/sbin/",
    ]

    /// Whether `path`, or any existing folder between `root` and it, is a symbolic link.
    static func linkOnTheWay(_ path: String, below root: String) -> Bool {
        var at = String(root.dropLast())
        for part in path.dropFirst(root.count).split(separator: "/") {
            at += "/" + part
            var st = stat()
            guard lstat(at, &st) == 0 else { return false }
            if st.st_mode & S_IFMT == S_IFLNK { return true }
        }
        return false
    }

    static func hasBundleProgram(_ path: String) -> Bool {
        guard let plist = LaunchJobs.read(path)
        else { return true }
        return plist["BundleProgram"] != nil
    }

    // MARK: iPhone and iPad backups

    struct Backup {
        var path: String
        var device: String
        var name: String
        var date: Date
        var finished: Bool
    }

    /// Backups older than the newest finished one of the same device: `review`, with the device
    /// name and date. The newest finished backup, anything made after it, and any backup we cannot
    /// read are never offered (the rule's `cost = "data"` keeps them protected).
    static func iosBackups(_ rule: Rule, home: String) -> [Scanner.Candidate] {
        let root = home + "/Library/Application Support/MobileSync/Backup"
        guard !Paths.isSymlink(root) else { return [] }
        func plist(_ p: String) -> [String: Any]? {
            Plist.dictionary(at: p)
        }
        var all: [Backup] = []
        for e in Dir.read(root) ?? [] where e.isDir && !e.isSymlink {
            let path = root + "/" + e.name
            guard let info = plist(path + "/Info.plist"), let date = info["Last Backup Date"] as? Date,
                let device = (info["Target Identifier"] ?? info["Unique Identifier"]) as? String, !device.isEmpty
            else { continue }
            let finished = (plist(path + "/Status.plist")?["SnapshotState"] as? String) == "finished"
            all.append(
                Backup(path: path, device: device, name: info["Device Name"] as? String ?? "a device", date: date, finished: finished))
        }
        let day = DateFormatter()
        day.dateFormat = "yyyy-MM-dd"
        var out: [Scanner.Candidate] = []
        for (_, backups) in Dictionary(grouping: all, by: { $0.device.uppercased() }) {
            guard let kept = backups.filter(\.finished).map(\.date).max() else { continue }
            for b in backups where b.date < kept {
                let v = Verdict(
                    tier: .review, label: "\(b.name) backup from \(day.string(from: b.date))",
                    reasons: [
                        "older backup of \(b.name) from \(day.string(from: b.date)); the newest, from \(day.string(from: kept)), is kept"
                    ])
                out.append(Scanner.Candidate(path: b.path, rule: rule, fromEach: false, verdict: v))
            }
        }
        return out
    }
}
