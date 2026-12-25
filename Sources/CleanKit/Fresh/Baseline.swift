import Darwin
import Foundation

/// What a clean macOS has in `~`, `~/Library` and `/Library` (`Baseline/macos.json`, whose
/// `about` field says how it was built). Anything beyond it needs an owner.
public struct Baseline: Codable, Sendable, Equatable {
    public var about: [String] = []
    public var macos: [String] = []
    /// Names in `~`, `~/Library` and `/Library` a fresh install has. Exact or fnmatch patterns.
    public var home: [String]
    public var homeLibrary: [String]
    public var library: [String]
    /// Folders whose entries are checked one by one (`~/.config`), never reported whole.
    public var containers: [String]
    /// Never reported, whatever else says: documents, keys, keychains, cloud folders.
    public var kept: [String]
    /// Endings of files and bundles that are never reported, nor any folder holding one.
    public var keptSuffixes: [String]
    /// File names (fnmatch, any case) that mark credentials: a folder holding one is not reported.
    public var keptNames: [String]

    public init(
        home: [String], homeLibrary: [String], library: [String], containers: [String] = [], kept: [String] = [],
        keptSuffixes: [String] = [], keptNames: [String] = []
    ) {
        self.home = home
        self.homeLibrary = homeLibrary
        self.library = library
        self.containers = containers
        self.kept = kept
        self.keptSuffixes = keptSuffixes
        self.keptNames = keptNames
    }

    public enum Area: Sendable { case home, homeLibrary, library }

    public static func load(_ url: URL) throws -> Baseline {
        try JSONDecoder().decode(Baseline.self, from: Data(contentsOf: url))
    }

    /// `Baseline/macos.json`: $CLM_BASELINE, next to the binary, or (debug builds) in the source tree.
    public static func locate(binary: String = SourceTree.binary) -> URL? {
        if let env = ProcessInfo.processInfo.environment["CLM_BASELINE"], !env.isEmpty { return URL(fileURLWithPath: env) }
        return SourceTree.locate("Baseline/macos.json", binary: binary)
    }

    func has(_ name: String, in area: Area) -> Bool {
        let list: [String]
        switch area {
        case .home: list = home
        case .homeLibrary: list = homeLibrary
        case .library: list = library
        }
        return list.contains { $0 == name || (Paths.hasGlob($0) && fnmatch($0, name, 0) == 0) }
    }

    /// The path is one the user keeps, or sits inside one.
    func isKept(_ path: String, home h: String) -> Bool {
        for k in kept {
            let p = Self.expand(k, home: h)
            if path == p || path.hasPrefix(p + "/") { return true }
        }
        // A kept bundle or file anywhere up the path (a photo library holds thousands of files).
        return path.split(separator: "/").contains { c in keptSuffixes.contains { c.lowercased().hasSuffix($0) } }
    }

    /// A kept path sits inside this folder: reporting the folder would take it along.
    func holdsKept(_ path: String, home h: String, exists: (String) -> Bool = Paths.exists) -> Bool {
        kept.contains {
            let p = Self.expand($0, home: h)
            return p.hasPrefix(path + "/") && exists(p)
        }
    }

    enum SecretScan { case clean, found, unknown }

    /// Whether the path is, or holds, a key, a wallet, a credentials file or a kept bundle.
    func holdsSecret(_ path: String) -> Bool {
        isSecret(name: (path as NSString).lastPathComponent, at: path) || (Paths.isDir(path) && secretScan(path) != .clean)
    }

    /// Looks through a folder for a secret. A bounded walk that fails closed: a folder we cannot
    /// read, or more entries than the budget, is `unknown`, never `clean`.
    func secretScan(_ path: String, budget: Int = 250_000) -> SecretScan {
        var stack = [path], seen = 0
        while let dir = stack.popLast() {
            guard let entries = Dir.read(dir) else { return .unknown }
            seen += entries.count
            if seen > budget { return .unknown }
            for e in entries {
                let p = dir + "/" + e.name
                if isSecret(name: e.name, at: p) { return .found }
                if e.isDir && !e.isSymlink { stack.append(p) }
            }
        }
        return .clean
    }

    func isSecret(name raw: String, at path: String) -> Bool {
        let name = raw.lowercased()
        if keptNames.contains(where: { fnmatch($0.lowercased(), name, 0) == 0 }) { return true }
        guard let suffix = keptSuffixes.first(where: { name.hasSuffix($0) }) else { return false }
        // A .pem or .key may be a public certificate (every Python and Node install ships some):
        // it is a secret only when it holds a private key, or when we cannot tell.
        guard [".pem", ".key"].contains(suffix), !Paths.isDir(path) else { return true }
        // In iCloud only: the read fails rather than downloading, and an unread file counts as a secret.
        let head = Dataless.offline { () -> String in
            guard let fh = FileHandle(forReadingAtPath: path) else { return "" }
            defer { try? fh.close() }
            return String(decoding: (try? fh.read(upToCount: 256 * 1024)) ?? Data(), as: UTF8.self)
        }
        return !head.contains("-----BEGIN") || head.contains("PRIVATE KEY")
    }

    static func expand(_ p: String, home: String) -> String {
        p == "~" ? home : p.hasPrefix("~/") ? home + p.dropFirst(1) : p
    }
}
