// Package receipts: what a `.pkg` installer put on the disk, as macOS recorded it. Read through `pkgutil`'s
// three read commands only.
import CleanKit
import Darwin
import Foundation

/// Runs `pkgutil`. Only reads exist behind it: an implementation answers nil to anything else.
public protocol PackageTool: Sendable {
    func output(_ arguments: [String]) -> String?
}

/// The real `/usr/sbin/pkgutil`, for `--pkgs`, `--pkg-info <id>` and `--files <id>`. It never forgets a
/// receipt, expands a package or runs as root: those arguments do not get as far as a process.
public struct Pkgutil: PackageTool {
    public init() {}

    /// The three reads, spelled exactly. A package id is letters, digits, dots, dashes, underscores and plus signs.
    public static func allows(_ arguments: [String]) -> Bool {
        if arguments == ["--pkgs"] { return true }
        guard arguments.count == 2, arguments[0] == "--pkg-info" || arguments[0] == "--files" else { return false }
        let id = arguments[1]
        return !id.isEmpty && !id.hasPrefix("-")
            && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_" || $0 == "+") }
    }

    public func output(_ arguments: [String]) -> String? {
        guard Self.allows(arguments) else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/pkgutil")
        process.arguments = arguments
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        // Read to the end before waiting: a long file list fills the pipe.
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }
}

/// `pkgutil` output captured as text, keyed by the arguments joined with a space. For tests and fixtures.
public struct CapturedPkgutil: PackageTool {
    public var text: [String: String]
    public init(text: [String: String] = ["--pkgs": ""]) { self.text = text }
    public func output(_ arguments: [String]) -> String? {
        Pkgutil.allows(arguments) ? text[arguments.joined(separator: " ")] : nil
    }
}

struct Receipt: Sendable, Equatable {
    var id: String
    var files: [String]
}

final class ReceiptBook {
    private let tool: any PackageTool
    private var read: [String: Receipt?] = [:]
    private var folded: [String: Set<String>] = [:]
    let ids: [String]?

    init(_ tool: any PackageTool) {
        self.tool = tool
        ids = tool.output(["--pkgs"]).map { $0.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.isEmpty } }
    }

    /// Where the package's paths start, from `--pkg-info`. Nil for another disk or text that names no place.
    static func location(_ info: String) -> String? {
        var volume: String?
        var location: String?
        for line in info.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("volume:") { volume = line.dropFirst(7).trimmingCharacters(in: .whitespaces) }
            if line.hasPrefix("location:") { location = line.dropFirst(9).trimmingCharacters(in: .whitespaces) }
        }
        return volume == "/" ? location : nil
    }

    /// A listed path as a full path. Nil when it climbs (`..`) or names nothing.
    static func absolute(_ listed: String, location: String) -> String? {
        let parts = (location + "/" + listed).split(separator: "/").filter { $0 != "." }
        guard !parts.isEmpty, !parts.contains("..") else { return nil }
        return "/" + parts.joined(separator: "/")
    }

    /// The receipt, or nil when any part of it could not be read or one of its paths climbs out.
    func receipt(_ id: String) -> Receipt? {
        if let known = read[id] { return known }
        var result: Receipt?
        if let info = tool.output(["--pkg-info", id]), let location = Self.location(info), let list = tool.output(["--files", id]) {
            var files: [String] = []
            var sound = true
            for line in list.split(whereSeparator: \.isNewline) {
                guard let path = Self.absolute(String(line), location: location) else {
                    sound = false
                    break
                }
                files.append(path)
            }
            if sound { result = Receipt(id: id, files: files) }
        }
        read[id] = .some(result)
        return result
    }

    func paths(_ receipt: Receipt) -> Set<String> {
        if let known = folded[receipt.id] { return known }
        let set = Set(receipt.files.map(Paths.fold))
        folded[receipt.id] = set
        return set
    }

    /// Whether a package id reads as this bundle ID's: the same, an extension of it, or from the same maker.
    static func related(_ package: String, to bundleID: String) -> Bool {
        let p = package.lowercased(), b = bundleID.lowercased()
        guard !b.isEmpty, !p.hasPrefix("com.apple.") else { return false }
        if sameApp(p, b) { return true }
        guard let maker = Identifier.vendor(of: b) ?? Identifier.twoPartDomain(b) else { return false }
        return p.hasPrefix(maker + ".")
    }

    /// One identifier is the other, or goes on from it after a dot (the shorter one three parts or more).
    static func sameApp(_ a: String, _ b: String) -> Bool {
        let a = a.lowercased(), b = b.lowercased()
        if a == b { return true }
        let (short, long) = a.count < b.count ? (a, b) : (b, a)
        return Identifier.componentCount(of: short) >= 3 && long.hasPrefix(short + ".")
    }

    /// Folders that are programs or parts of one, by their extension.
    static let programFolders: Set<String> = [
        "app", "framework", "kext", "dext", "systemextension", "plugin", "bundle", "appex", "xpc", "prefpane", "component", "vst",
        "vst3", "driver", "qlgenerator", "mdimporter", "saver", "jdk",
    ]
    static let commandFolders: Set<String> = ["bin", "sbin", "libexec"]

    /// The first program the package installed that is still on the disk: a bundle, or a file in a `bin`
    /// folder. Data and settings it left behind do not count. `disk` puts a listed path where it really is,
    /// or answers nil for one that does not count.
    func liveProgram(_ receipt: Receipt, disk: (String) -> String?) -> String? {
        var checked = Set<String>()
        for file in receipt.files {
            let parts = file.split(separator: "/")
            var program: String?
            if let i = parts.firstIndex(where: {
                !$0.hasPrefix("._") && Self.programFolders.contains(($0 as NSString).pathExtension.lowercased())
            }) {
                program = "/" + parts[...i].joined(separator: "/")
            } else if parts.count >= 2, Self.commandFolders.contains(String(parts[parts.count - 2])) {
                program = file
            }
            guard let program, checked.insert(program).inserted, let place = disk(program) else { continue }
            var st = stat()
            // A folder listed inside a `bin` folder is not a program; a real file or a bundle is.
            if lstat(place, &st) == 0, program != file || (st.st_mode & S_IFMT) != S_IFDIR { return program }
        }
        return nil
    }
}

struct ReceiptFindings {
    var packages: [String] = []
    var offered: [(path: String, package: String)] = []
    var kept: [Refusal] = []
    var more = 0
}

extension LeftoverUninstaller {
    /// Said of what the Trash step would refuse for want of a password.
    public static let adminStays = "needs an admin password, which LightMac does not ask for"

    /// At or inside these: part of macOS. Nothing here is ever offered, whoever lists it.
    static let systemTrees = [
        "/System", "/usr", "/bin", "/sbin", "/Library/Apple", "/Library/Updates", "/etc", "/private", "/var", "/cores", "/dev",
    ]

    /// The macOS tree a path is in, or nil. `/usr/local` is not macOS's.
    static func systemTree(_ path: String) -> String? {
        let p = Paths.fold(path)
        if Paths.isAtOrInside(p, "/usr/local") { return nil }
        return systemTrees.first { Paths.isAtOrInside(p, Paths.fold($0)) }
    }

    /// A path on the startup disk as the fixture or this Mac really holds it, and back.
    func disk(_ listed: String) -> String { env.system(listed) }
    func listed(_ disk: String) -> String {
        env.root.isEmpty || !disk.hasPrefix(env.root + "/") ? disk : String(disk.dropFirst(env.root.count))
    }

    static let keptLimit = 40

    /// What the receipts of the package that installed `app` list outside the bundle, sorted into what may
    /// be a row and what stays. A receipt is the app's only when its id reads as the app's bundle ID or
    /// maker and it lists this bundle where it is now. Nothing is a row when: macOS owns the place, another
    /// receipt lists it too, it is an extension or a shared framework, the package also installed an app that
    /// is still here, another installed app has a claim on it, a program inside it runs, or moving it needs
    /// a password. Anything that could not be read stays.
    func receiptFindings(app: InstalledApp, target: Profile, others: [Profile], found: Set<String>) -> ReceiptFindings {
        var out = ReceiptFindings()
        let book = ReceiptBook(env.pkgutil)
        guard !target.isApple, !app.bundleID.isEmpty, let ids = book.ids else { return out }
        let own = Paths.fold(listed(app.path))
        let matched = ids.filter { ReceiptBook.related($0, to: app.bundleID) }.compactMap(book.receipt).filter {
            book.paths($0).contains(own)
        }
        guard !matched.isEmpty else { return out }
        out.packages = matched.map(\.id)
        let running = env.runningPaths().map(Paths.resolved)
        var kept: [String: String] = [:]
        var waiting: [(path: String, package: String)] = []

        for receipt in matched {
            let outside = receipt.files.filter { !Paths.isAtOrInside(Paths.fold($0), own) && Paths.exists(disk($0)) }
            // Another app from the same package that is still here uses what the package shares.
            var companions = Set<String>()
            for file in outside {
                let parts = file.split(separator: "/")
                guard let i = parts.firstIndex(where: { !$0.hasPrefix("._") && $0.lowercased().hasSuffix(".app") }) else { continue }
                companions.insert(String(parts[i]))
            }
            let companion = companions.sorted().first
            for unit in units(outside) {
                let path = disk(unit)
                guard kept[path] == nil, !waiting.contains(where: { $0.path == path }) else { continue }
                // Already in the list for a reason of its own, or inside something that is.
                if found.contains(where: { Paths.isAtOrInside(path, $0) }) { continue }
                let parts = unit.split(separator: "/").map { $0.lowercased() }
                // Another app is uninstalled from its own row, never as a piece of this one.
                if parts.contains(where: { !$0.hasPrefix("._") && $0.hasSuffix(".app") }) { continue }
                let extensions = Set(parts.map { ($0 as NSString).pathExtension })
                if let tree = Self.systemTree(unit) {
                    kept[path] = "part of macOS (\(tree)), which LightMac never touches"
                } else if !extensions.isDisjoint(with: ["kext", "dext", "systemextension"])
                    || ["/Library/Extensions", "/Library/SystemExtensions", "/Library/DriverExtensions"].contains(where: {
                        Paths.isAtOrInside(unit, $0)
                    })
                {
                    kept[path] = "a system extension: only macOS removes these safely"
                } else if extensions.contains("framework") || Paths.isAtOrInside(unit, "/Library/Frameworks") {
                    kept[path] = "a shared framework that other apps may use"
                } else if let companion {
                    kept[path] = "the package (\(receipt.id)) also installed \(companion), which is still on this Mac"
                } else if Self.isUserData(path, env) {
                    kept[path] = "synced or keychain data"
                } else if Paths.isSymlink(path) {
                    kept[path] = "a link: LightMac never moves links"
                } else if throughLink(path) {
                    kept[path] = "reached through a link, so it is really somewhere else: LightMac never follows links"
                } else if needsAdmin(path) {
                    kept[path] = Self.adminStays
                } else if !Self.deepEnough(path, env) {
                    kept[path] = "outside the Library folders an app keeps its own files in: yours to decide"
                } else if running.isEmpty {
                    kept[path] = "could not check which programs are running"
                } else if running.contains(where: { Paths.isAtOrInside($0, Paths.resolved(path)) }) {
                    kept[path] = "a program inside it is running"
                } else if env.measure(path).errors > 0 {
                    kept[path] = Self.unreadable
                } else if let rival = rival(path, target: target, others: others) {
                    kept[path] = rival
                } else {
                    waiting.append((path, receipt.id))
                }
            }
        }

        // A file two receipts list belongs to neither alone. Every other receipt is read only now, when
        // something would otherwise be offered; one that cannot be read keeps everything.
        if !waiting.isEmpty {
            let units = waiting.map { (path: $0.path, key: Paths.fold(listed($0.path)), package: $0.package) }
            var unread = false
            for id in ids {
                let mine = units.filter { $0.package != id && kept[$0.path] == nil }
                guard !mine.isEmpty else { continue }
                guard let other = book.receipt(id) else {
                    unread = true
                    continue
                }
                let theirs = book.paths(other)
                for unit in mine where theirs.contains(unit.key) || theirs.contains(where: { $0.hasPrefix(unit.key + "/") }) {
                    kept[unit.path] = "also listed by package \(id)"
                }
            }
            for unit in units where kept[unit.path] == nil {
                if unread {
                    kept[unit.path] = "could not read every package receipt, so nobody can say it is this app's alone"
                } else {
                    out.offered.append((unit.path, unit.package))
                }
            }
        }
        let all = kept.sorted { $0.key < $1.key }.map { Refusal(path: $0.key, reason: $0.value) }
        out.kept = Array(all.prefix(Self.keptLimit))
        out.more = all.count - out.kept.count
        return out
    }

    /// The listed paths as the largest pieces that are the package's alone: a file, or a folder in which
    /// everything on the disk is listed, when the folder is a bundle or sits right inside one of the Library
    /// folders apps keep their own folders in. Shared folders on the way (`/Library`, `/usr/local/bin`) are
    /// never a piece, however little they hold.
    func units(_ outside: [String]) -> [String] {
        let listedSet = Set(outside.map(Paths.fold))
        let shelves = Set(Self.locations(env).map { Paths.fold(listed($0.dir)) })
        var wholly: [String: Bool] = [:]
        func isDir(_ path: String) -> Bool { Apps.isDir(disk(path)) }
        func whole(_ dir: String) -> Bool {
            if let known = wholly[dir] { return known }
            var result = false
            if case .entries(let names) = Self.list(disk(dir)) {
                result = names.allSatisfy { name in
                    let child = dir + "/" + name
                    return listedSet.contains(Paths.fold(child)) && (!isDir(child) || whole(child))
                }
                // `list` hides Finder's own files; anything else hidden was counted.
            }
            wholly[dir] = result
            return result
        }
        func mayBeAPiece(_ dir: String) -> Bool {
            let name = (dir as NSString).lastPathComponent
            let parent = Paths.fold((dir as NSString).deletingLastPathComponent)
            return (ReceiptBook.programFolders.contains((name as NSString).pathExtension.lowercased()) || shelves.contains(parent))
                && whole(dir)
        }
        var pieces: [String] = []
        for path in outside.sorted() {
            if pieces.contains(where: { Paths.isAtOrInside(path, $0) }) { continue }
            if isDir(path) { if mayBeAPiece(path) { pieces.append(path) } } else { pieces.append(path) }
        }
        return pieces
    }

    /// A folder on the way to the path is a link: what the path names is really somewhere else.
    func throughLink(_ path: String) -> Bool {
        guard env.root.isEmpty || path.hasPrefix(env.root + "/") else { return true }
        var dir = env.root
        for part in path.dropFirst(env.root.count).split(separator: "/").dropLast() {
            dir += "/" + part
            if Paths.isSymlink(dir) { return true }
        }
        return false
    }

    /// In the home folder's Library, deep enough to be one app's: below one of the folders every app
    /// shares. Documents, the Desktop and every other place in the home folder are the user's own.
    static func deepEnough(_ path: String, _ env: UninstallEnvironment) -> Bool {
        guard path.hasPrefix(env.home + "/") else { return false }
        let rel = path.dropFirst(env.home.count + 1).split(separator: "/")
        return rel.first == "Library" && rel.count >= 3
    }

    /// Why another installed app has a claim on the path, by the name of the folder it sits in under a
    /// Library folder (or its own name), or nil.
    private func rival(_ path: String, target: Profile, others: [Profile]) -> String? {
        var key = Candidate.key((path as NSString).lastPathComponent, kind: .support)
        for (dir, k) in Self.locations(env) where path.hasPrefix(dir + "/") {
            guard let first = path.dropFirst(dir.count + 1).split(separator: "/").first else { continue }
            key = LeftoverUninstaller.key(at: dir + "/" + first, kind: k)
        }
        let candidate = Candidate(key)
        let claimants = others.filter { !$0.isCopy(of: target) && $0.path != target.path && $0.evidence(for: candidate) != nil }
        guard !claimants.isEmpty else { return nil }
        return "also matches \(Array(Set(claimants.map(\.display))).sorted().joined(separator: ", ")), which is installed"
    }
}
