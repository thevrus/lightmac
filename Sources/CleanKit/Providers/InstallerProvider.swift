import Compression
import CoreServices
import Darwin
import Foundation

extension Providers {
    /// Old installers at the top of `~/Downloads`: disk images, packages and zipped apps, told by
    /// what is in the file, not by its name. Nothing else in Downloads is ever looked at.
    ///
    /// `cold` is only for a zip, and needs all of: the bundle id of the one app inside it belongs to
    /// an app installed outside `/System` that is not Apple's, the file was downloaded from the web
    /// (macOS recorded where from), and it is at least a week old. A disk image or package whose
    /// file name is an installed app's whole name is `review` (owner's decision, docs/v1.md): a
    /// name is not proof of what is inside. A zip unpacked into a folder next to it is `review`,
    /// unless it is proven a spare copy (owner's decision 2026-12-13, docs/v1.md): downloaded from
    /// the web, a week old, a listing read whole, every file in the folder with the same size and
    /// written after the zip arrived, and nothing in the folder changed or added since. Then the
    /// zip is `cold`; the folder never is. When in doubt, the zip stays `review`.
    /// Anything else is `review` once it is 90 days old. A file whose bytes are only in iCloud is
    /// never read.
    static func installers(_ rule: Rule, home: String, isolated: Bool, now: Int64) -> [Scanner.Candidate] {
        installers(
            rule, home: home, apps: AppIndex.scan(home: home, isolated: isolated), now: now,
            lastOpened: isolated ? { _ in .unknown } : InstallerUse.spotlight)
    }

    /// Whether an installer was ever opened, by Spotlight's `kMDItemLastUsedDate`.
    public enum InstallerUse: Equatable, Sendable {
        case never, unknown
        case at(Date)

        /// `never` only when Spotlight has indexed the file (it knows its type) and holds no open date:
        /// an unindexed file, or Spotlight turned off, is `unknown`.
        static func spotlight(_ path: String) -> InstallerUse {
            guard let item = MDItemCreate(kCFAllocatorDefault, path as CFString),
                MDItemCopyAttribute(item, kMDItemContentType) != nil
            else { return .unknown }
            if let date = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date { return .at(date) }
            return .never
        }
    }

    /// The same, with the installed apps given. An app that lives in `~/Downloads` is not installed:
    /// it may be the copy the user runs, so it never makes a zip `cold` and is never offered.
    static func installers(
        _ rule: Rule, home: String, apps all: [InstalledApp], now: Int64, lastOpened: (String) -> InstallerUse = { _ in .unknown }
    ) -> [Scanner.Candidate] {
        let root = home + "/Downloads"
        guard !Paths.isSymlink(root), let entries = Dir.read(root) else { return [] }
        let apps = all.filter {
            !$0.path.hasPrefix("/System/") && !$0.bundleID.lowercased().hasPrefix("com.apple.") && !$0.path.hasPrefix(root + "/")
        }
        let folders = Set(entries.filter { $0.isDir && !$0.isSymlink }.map(\.name))
        var out: [Scanner.Candidate] = []
        // A folder unpacked from two zips (`Foo.zip`, `Foo (1).zip`) is offered once, with the first.
        var offered = Set<String>()
        for e in entries where !e.isDir && !e.isSymlink {
            let path = root + "/" + e.name
            var st = stat()
            guard lstat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { continue }
            // Never read a file whose bytes are not on this Mac: reading it would download it.
            guard st.st_flags & UInt32(SF_DATALESS) == 0 else { continue }
            let app: InstalledApp?
            var opened: Unpacked?
            var listing: [Zip.Entry] = []
            let ext = (e.name as NSString).pathExtension.lowercased()
            switch ext {
            case "zip":
                guard let read = Zip.entries(path) else { continue }
                listing = read
                let id = Zip.appBundleID(path, entries: listing)
                app = id.flatMap { id in apps.first { $0.bundleID.caseInsensitiveCompare(id) == .orderedSame } }
                opened = unpacked(e.name, entries: listing, in: root, folders: folders)
                guard id != nil || opened != nil else { continue }
            case "dmg":
                guard isDiskImage(path, size: Int(st.st_size)) else { continue }
                app = named(e.name, among: apps)
            case "pkg":
                guard starts(path, with: "xar!") else { continue }
                app = named(e.name, among: apps)
            default: continue
            }
            let age = max(0, now - max(Int64(st.st_mtimespec.tv_sec), Int64(st.st_birthtimespec.tv_sec)))
            var v = Verdict(tier: .review, cost: .redownload, label: e.name)
            var spare = false
            let installed = app.map { app -> String in
                let folder = (app.path as NSString).deletingLastPathComponent
                return "installed: \(app.name) in \(folder.hasPrefix(home + "/") ? "~" + folder.dropFirst(home.count) : folder)"
            }
            if let installed, ext == "zip", wasDownloaded(path) {
                v.tier = age >= 7 * 86400 ? .cold : .warm
                v.reasons = [installed, "downloaded \(Scanner.span(age)) ago"]
            } else if let installed, ext != "zip" {
                // Matched by file name only: never cleaned without the user.
                v.reasons = ["\(installed), you probably don't need this installer"]
            } else if let opened, opened.same, ext == "zip", age >= 7 * 86400, wasDownloaded(path),
                Zip.plain(listing), Zip.sidecarsOnly(listing),
                unchanged(opened.folder, since: st.st_birthtimespec, limit: places(listing, strip: opened.strip))
            {
                // Proven a spare copy (owner's decision 2026-12-13): only the zip is cleaned, never the folder.
                spare = true
                v.tier = .cold
                v.label = "\(e.name), already unpacked"
                let folder = (opened.folder as NSString).lastPathComponent
                v.reasons = [
                    "downloaded zip; its files are already unpacked in \u{201C}\(folder)\u{201D}, unchanged",
                    "downloaded \(Scanner.span(age)) ago",
                ]
                if let installed { v.reasons.append(installed) }
            } else if opened != nil {
                // Unpacked next to itself, not proven a spare copy: offered, never cleaned without the user.
                v.label = "\(e.name), unpacked next to itself"
                if let installed { v.reasons = [installed] }
            } else if age >= 90 * 86400 {
                v.reasons = ["installer downloaded \(Scanner.span(age)) ago; no installed app matches it for sure"]
            } else if ext != "zip", age >= 14 * 86400, lastOpened(path) == .never {
                // Never opened in two weeks: offered for review, never cleaned without the user.
                v.reasons = ["installer downloaded \(Scanner.span(age)) ago and never opened"]
            } else {
                continue
            }
            if let opened {
                let folder = (opened.folder as NSString).lastPathComponent
                if !spare { v.reasons.append("unpacked into \u{201C}\(folder)\u{201D} next to it") }
                if opened.same, !spare { v.reasons.append("every file in it is in \u{201C}\(folder)\u{201D} with the same size") }
                // The app a zip holds, unpacked here and installed elsewhere: the copy in Downloads is
                // offered with the zip, as one group. Never on the folder's name alone.
                // The installed copy must be elsewhere: an app run from Downloads is never offered.
                if opened.same, let installed, let app, !app.path.hasPrefix(root + "/"), app.path != opened.folder,
                    (folder as NSString).pathExtension.lowercased() == "app", offered.insert(opened.folder).inserted
                {
                    v.group = e.name
                    var f = Verdict(tier: .review, cost: .redownload, label: "\(folder), unpacked from \(e.name)")
                    f.group = e.name
                    f.reasons = [installed, "the same files as \(e.name), which is next to it"]
                    out.append(Scanner.Candidate(path: opened.folder, rule: rule, fromEach: false, verdict: f))
                }
            }
            out.append(Scanner.Candidate(path: path, rule: rule, fromEach: false, verdict: v))
        }
        return out
    }

    /// A folder next to an archive that it was unpacked into, and whether every file of the archive
    /// is in it with the same size. `strip` is the archive's one top-level item when the folder is it.
    struct Unpacked: Equatable {
        var folder: String
        var same: Bool
        var strip: String? = nil
    }

    /// The non-empty folder beside `zip` named as Archive Utility names what it unpacks: `Foo` or
    /// `Foo 2` for `Foo.zip` or `Foo (1).zip`, or the one item at the top of the zip (`Foo.app`).
    /// Reads only the sizes of the folder's files, never their contents.
    static func unpacked(_ zip: String, entries: [Zip.Entry], in root: String, folders: Set<String>) -> Unpacked? {
        let stem = (zip as NSString).deletingPathExtension
        let files = entries.filter { e in
            !e.name.hasPrefix("__MACOSX/") && !e.name.hasPrefix("/") && !e.name.split(separator: "/").contains("..")
        }
        guard files.count == entries.filter({ !$0.name.hasPrefix("__MACOSX/") }).count else { return nil }
        let tops = Set(files.compactMap { $0.name.split(separator: "/").first.map(String.init) })
        let single = tops.count == 1 ? tops.first : nil
        let base = baseStem(stem)
        var names = [stem, base, stem + " 2", base + " 2"]
        if let single { names += [single, single + " 2"] }
        // Every candidate is tried: `Foo` must not hide a matching `Foo.app`. One that matches wins.
        var seen = Set<String>(), first: Unpacked?
        for name in names where seen.insert(name).inserted && folders.contains(name) {
            let folder = root + "/" + name
            guard let inside = Dir.read(folder), !inside.isEmpty else { continue }
            if matches(files, folder: folder, strip: nil) { return Unpacked(folder: folder, same: true) }
            if let single, matches(files, folder: folder, strip: single) { return Unpacked(folder: folder, same: true, strip: single) }
            if first == nil { first = Unpacked(folder: folder, same: false) }
        }
        return first
    }

    /// How many files and folders unpacking the archive can make inside the folder: every entry and
    /// every folder on the way to one. With `strip`, the folder is the archive's one top-level item,
    /// so that item is not counted. Bounds the walk of the folder it was unpacked into.
    static func places(_ entries: [Zip.Entry], strip: String? = nil) -> Int {
        let unpacked = entries.filter { !$0.name.hasPrefix("__MACOSX/") }
        let skip = sidecars(unpacked)
        var all = Set<String>()
        for e in unpacked where !skip.contains(e.name) {
            var parts = e.name.split(separator: "/")
            if let strip {
                guard parts.first.map(String.init) == strip else { continue }
                parts.removeFirst()
            }
            for i in parts.indices { all.insert(parts[...i].joined(separator: "/")) }
        }
        return all.count
    }

    /// Nothing in `folder`, nor the folder itself, was changed or made after `since`: no file edited
    /// (even to the same size), added or removed. Every file was written after `since`: unpacking
    /// happens after the download, so a file older than the zip came from an older copy. Never
    /// follows a link: a link, an entry that cannot be read, one whose bytes are only in iCloud, or
    /// more than `limit` entries is a no.
    static func unchanged(_ folder: String, since: timespec, limit: Int) -> Bool {
        // Compared as (seconds, nanoseconds): no arithmetic on dates, so none can overflow.
        let cut = (since.tv_sec, since.tv_nsec)
        func fresh(_ path: String) -> Bool {
            var st = stat()
            guard lstat(path, &st) == 0, st.st_flags & UInt32(SF_DATALESS) == 0 else { return false }
            let kind = st.st_mode & S_IFMT
            guard kind == S_IFREG || kind == S_IFDIR,
                (st.st_mtimespec.tv_sec, st.st_mtimespec.tv_nsec) <= cut,
                (st.st_birthtimespec.tv_sec, st.st_birthtimespec.tv_nsec) <= cut
            else { return false }
            // The inode change date cannot be set back: a file unpacked before the zip was born has
            // one older than the zip, whatever dates were copied onto it.
            return kind == S_IFDIR || (st.st_ctimespec.tv_sec, st.st_ctimespec.tv_nsec) >= cut
        }
        guard fresh(folder) else { return false }
        var dirs = [folder], seen = 0
        while let dir = dirs.popLast() {
            guard let inside = Dir.read(dir) else { return false }
            for e in inside {
                seen += 1
                let path = dir + "/" + e.name
                guard seen <= limit, !e.isSymlink, fresh(path) else { return false }
                if e.isDir { dirs.append(path) }
            }
        }
        return true
    }

    /// "Foo (1)" is "Foo": the name a browser gives a second download of the same file.
    static func baseStem(_ stem: String) -> String {
        guard stem.hasSuffix(")"), let open = stem.lastIndex(of: "("), open > stem.startIndex,
            stem[stem.index(before: open)] == " "
        else { return stem }
        let number = stem[stem.index(after: open)..<stem.index(before: stem.endIndex)]
        guard !number.isEmpty, number.allSatisfy(\.isNumber) else { return stem }
        return String(stem[..<stem.index(before: open)])
    }

    /// The `._name` entries next to a `name` in the same listing: they hold that item's extended
    /// attributes, and unpacking puts them back on the item itself. A `._name` with no `name` is a
    /// file like any other.
    static func sidecars(_ entries: [Zip.Entry]) -> Set<String> {
        let names = Set(entries.map(\.name))
        var out = Set<String>()
        for e in entries where !e.name.hasSuffix("/") {
            let slash = e.name.lastIndex(of: "/").map { e.name.index(after: $0) } ?? e.name.startIndex
            let last = e.name[slash...]
            guard last.hasPrefix("._"), last.count > 2 else { continue }
            let item = String(e.name[..<slash]) + last.dropFirst(2)
            if names.contains(item) || names.contains(item + "/") { out.insert(e.name) }
        }
        return out
    }

    /// One file on disk, however its name is spelled.
    private struct FileID: Hashable { var dev: Int32; var ino: UInt64 }

    /// Every entry of the archive is at the same place in `folder`, each file with the same size, and
    /// no two entries are the same file on disk (`Notes.txt` and `notes.txt` are one file on a disk
    /// that ignores case). With `strip`, the archive's one top-level item is `folder` itself. Files
    /// the user added do not count.
    static func matches(_ entries: [Zip.Entry], folder: String, strip: String?) -> Bool {
        var files = 0
        var seen = Set<FileID>()
        let skip = sidecars(entries)
        for e in entries where !skip.contains(e.name) {
            var rel = e.name.hasSuffix("/") ? String(e.name.dropLast()) : e.name
            if let strip {
                if rel == strip { continue }
                guard rel.hasPrefix(strip + "/") else { return false }
                rel = String(rel.dropFirst(strip.count + 1))
            }
            var st = stat()
            guard lstat(folder + "/" + rel, &st) == 0 else { return false }
            let kind = st.st_mode & S_IFMT
            if e.name.hasSuffix("/") {
                guard kind == S_IFDIR else { return false }
            } else {
                guard kind == S_IFREG || kind == S_IFLNK, Int(st.st_size) == e.size else { return false }
                files += 1
                seen.insert(FileID(dev: st.st_dev, ino: st.st_ino))
            }
        }
        return files > 0 && seen.count == files
    }

    /// macOS records where a file came from when a browser downloads it. A disk image the user
    /// made has no such record.
    static func wasDownloaded(_ path: String) -> Bool {
        getxattr(path, "com.apple.metadata:kMDItemWhereFroms", nil, 0, 0, XATTR_NOFOLLOW) > 0
    }

    static func starts(_ path: String, with magic: String) -> Bool {
        Dataless.offline {
            guard let f = FileHandle(forReadingAtPath: path) else { return false }
            defer { try? f.close() }
            return (try? f.read(upToCount: magic.utf8.count)) == Data(magic.utf8)
        }
    }

    /// A plain disk image ends with a `koly` block. An encrypted one does not, so the images
    /// people keep documents in are never taken for installers.
    static func isDiskImage(_ path: String, size: Int) -> Bool {
        Dataless.offline {
            guard size > 512, let f = FileHandle(forReadingAtPath: path) else { return false }
            defer { try? f.close() }
            guard (try? f.seek(toOffset: UInt64(size - 512))) != nil else { return false }
            return (try? f.read(upToCount: 4)) == Data("koly".utf8)
        }
    }

    /// Words in an installer's file name that are not part of the app's name.
    static let installerNoise: Set<String> = [
        "mac", "macos", "osx", "darwin", "arm", "arm64", "aarch64", "x64", "x86", "amd64", "64bit", "intel", "universal", "univ",
        "apple", "silicon", "applesilicon", "latest", "stable", "release", "beta", "alpha", "rc", "build", "signed", "installer",
        "setup", "install", "en", "us", "enus",
    ]
    /// Words before an app's name in an installer's file name: `Install Foo.dmg`, `Setup-Foo.pkg`.
    static let installerLead: Set<String> = ["install", "installer", "setup", "get", "download"]
    /// A version or build after the app's name: `2024a`, `b12`, `r3`, `rc2`, `build45`, `beta3`, or a
    /// commit hash (seven or more hex digits, at least one a number).
    static let versionWord = try! NSRegularExpression(
        pattern: "^(v?[0-9]+[a-z]{0,3}[0-9]*|b[0-9]+|r[0-9]+|rc[0-9]*|build[0-9]*|beta[0-9]*|alpha[0-9]*|(?=[a-f]*[0-9])[0-9a-f]{7,})$")
    /// Names people give their own disk images. An app that happens to share one never matches by name.
    static let personalNames: Set<String> = [
        "documents", "backup", "backups", "photos", "pictures", "notes", "files", "archive", "data", "music", "movies", "videos",
        "mail", "books", "work", "personal", "private", "keys", "passwords", "wallet", "taxes", "home", "family",
    ]

    /// The installed app a file name is the whole name of: `Slack-4.41.105-macOS.dmg` is Slack,
    /// `googlechrome.dmg` is Google Chrome, `Install Foo-2.0-rc1.dmg` is Foo. Part of a name, or a
    /// name with other words, is no match.
    static func named(_ file: String, among apps: [InstalledApp]) -> InstalledApp? {
        let stem = (file as NSString).deletingPathExtension
        var words: [Substring] = [], tail = false
        var all = stem.split(whereSeparator: { " -_.()[]+".contains($0) })[...]
        while let first = all.first, installerLead.contains(first.lowercased()) { all.removeFirst() }
        for w in all {
            let lower = w.lowercased()
            // The first word is the app's name unless it is a plain number: `2FAS` is a name.
            let version =
                w.allSatisfy(\.isNumber) || (w.first == "v" && w.count > 1 && w.dropFirst().allSatisfy(\.isNumber))
                || (!words.isEmpty && versionWord.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)) != nil)
            if version || installerNoise.contains(lower) {
                tail = true
            } else if tail {
                // A word after the version (`Signal 2023 archive`) names something else: no match.
                return nil
            } else {
                words.append(w)
            }
        }
        let name = AppIndex.norm(words.joined())
        guard name.count >= 3, !personalNames.contains(name) else { return nil }
        return apps.first { a in
            let folder = ((a.path as NSString).lastPathComponent as NSString).deletingPathExtension
            return AppIndex.norm(a.name) == name || AppIndex.norm(folder) == name
        }
    }
}

/// Just enough of the zip format to list a zip and read a zipped app's bundle id. Anything unusual
/// (zip64, encryption, a huge listing) is "not a zip we read".
enum Zip {
    static func le(_ d: Data, _ at: Int, _ n: Int) -> Int {
        (0..<n).reduce(0) { $0 | Int(d[d.startIndex + at + $1]) << (8 * $1) }
    }

    struct Entry: Equatable {
        var name: String
        var method: Int
        var packed: Int
        var size: Int
        var header: Int
    }

    final class Reader {
        let f: FileHandle
        let size: Int
        init?(_ path: String) {
            guard let f = FileHandle(forReadingAtPath: path) else { return nil }
            self.f = f
            size = Int((try? f.seekToEnd()) ?? 0)
        }
        deinit { try? f.close() }
        /// Never downloads a zip that is only in iCloud: the read fails instead.
        func read(_ offset: Int, _ count: Int) -> Data? {
            Dataless.offline {
                guard offset >= 0, count >= 0, offset + count <= size, (try? f.seek(toOffset: UInt64(offset))) != nil,
                    let d = try? f.read(upToCount: count), d.count == count
                else { return nil }
                return d
            }
        }
    }

    /// Every entry of a zip, from its central directory alone. nil for anything unusual.
    static func entries(_ path: String) -> [Entry]? {
        guard let r = Reader(path), r.size > 22 else { return nil }
        // The end record sits in the last 64 KB, before an optional comment.
        let tailSize = min(r.size, 65_557)
        guard let tail = r.read(r.size - tailSize, tailSize),
            let end = stride(from: tailSize - 22, through: 0, by: -1).first(where: { le(tail, $0, 4) == 0x0605_4b50 })
        else { return nil }
        // A zip64 end record sits just before the plain one: not a zip we read.
        guard end < 20 || le(tail, end - 20, 4) != 0x0706_4b50 else { return nil }
        let count = le(tail, end + 10, 2), dirSize = le(tail, end + 12, 4), dirOffset = le(tail, end + 16, 4)
        // One disk, the end record and its comment the last bytes, and the directory right before it.
        guard le(tail, end + 4, 2) == 0, le(tail, end + 6, 2) == 0, le(tail, end + 8, 2) == count,
            end + 22 + le(tail, end + 20, 2) == tailSize, dirOffset + dirSize == r.size - tailSize + end,
            count > 0, count < 0xFFFF, dirSize < 32 << 20, dirOffset < 0xFFFF_FFFF, let dir = r.read(dirOffset, dirSize)
        else {
            return nil
        }
        var at = 0, out: [Entry] = []
        for _ in 0..<count {
            guard at + 46 <= dir.count, le(dir, at, 4) == 0x0201_4b50 else { return nil }
            let nameLen = le(dir, at + 28, 2), next = at + 46 + nameLen + le(dir, at + 30, 2) + le(dir, at + 32, 2)
            guard next <= dir.count, le(dir, at + 8, 2) & 1 == 0,
                let name = String(data: dir.subdata(in: dir.startIndex + at + 46..<dir.startIndex + at + 46 + nameLen), encoding: .utf8)
            else { return nil }
            out.append(
                Entry(
                    name: name, method: le(dir, at + 10, 2), packed: le(dir, at + 20, 4), size: le(dir, at + 24, 4),
                    header: le(dir, at + 42, 4)))
            at = next
        }
        // The listing is read whole: it ends where the end record says, with nothing left over.
        guard at == dir.count else { return nil }
        return out
    }

    /// No size or offset in the listing is a zip64 marker: a listing we read whole, not one that
    /// only points elsewhere.
    static func plain(_ listing: [Entry]) -> Bool {
        !listing.isEmpty && listing.allSatisfy { $0.size != 0xFFFF_FFFF && $0.packed != 0xFFFF_FFFF && $0.header != 0xFFFF_FFFF }
    }

    /// `__MACOSX/` holds only folders and `._` files, none outside it: nothing in it that unpacking
    /// would write as a file of its own, unseen by the rest of the listing.
    static func sidecarsOnly(_ listing: [Entry]) -> Bool {
        listing.allSatisfy { e in
            guard e.name.hasPrefix("__MACOSX/") else { return true }
            let parts = e.name.split(separator: "/", omittingEmptySubsequences: false)
            guard !parts.contains("..") else { return false }
            return e.name.hasSuffix("/") || (parts.last.map { $0.hasPrefix("._") && $0.count > 2 } ?? false)
        }
    }

    /// The bundle id of the app a zip holds, when the zip holds one app and nothing else.
    static func appBundleID(_ path: String, entries listing: [Entry]? = nil) -> String? {
        guard let listing = listing ?? entries(path) else { return nil }
        var app: String?, info: Entry?
        for e in listing where !e.name.hasPrefix("__MACOSX/") {
            // Every entry must sit inside one top-level `Name.app`.
            guard let top = e.name.split(separator: "/").first.map(String.init), top.hasSuffix(".app"), e.name.hasPrefix(top + "/"),
                app == nil || app == top
            else { return nil }
            app = top
            if e.name == top + "/Contents/Info.plist" { info = e }
        }
        guard let info, info.size > 0, info.size < 1 << 20, info.packed > 0, info.packed < 1 << 20, let r = Reader(path),
            let local = r.read(info.header, 30), le(local, 0, 4) == 0x0403_4b50,
            let packed = r.read(info.header + 30 + le(local, 26, 2) + le(local, 28, 2), info.packed)
        else { return nil }
        var plist = packed
        if info.method == 8 {
            var raw = [UInt8](repeating: 0, count: info.size)
            let n = packed.withUnsafeBytes {
                compression_decode_buffer(&raw, info.size, $0.bindMemory(to: UInt8.self).baseAddress!, packed.count, nil, COMPRESSION_ZLIB)
            }
            guard n == info.size else { return nil }
            plist = Data(raw)
        } else if info.method != 0 {
            return nil
        }
        let dict = Plist.dictionary(plist)
        return dict?["CFBundleIdentifier"] as? String
    }
}
