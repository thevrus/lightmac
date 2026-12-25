import CleanKit
import Foundation

/// Which app a cask is about, read from its artifacts. The catalog and Homebrew's install
/// receipts write these the same way.
struct CaskIdentity: Sendable, Equatable {
    /// File names of the apps it puts in an Applications folder (`Figma.app`), lowercased.
    var apps: Set<String> = []
    /// Apps it removes by path, for casks that install with a `.pkg` (`/Applications/zoom.us.app`).
    var removes: Set<String> = []
    /// Bundle ids it quits or signals, lowercased.
    var quits: Set<String> = []
    /// Identifiers its leftovers are named after, lowercased.
    var leftovers: Set<String> = []

    /// It puts only command-line pieces on the Mac (`binary`, man pages, completions): no app, no installer. Its `zap`
    /// list does not count: Homebrew reads it only on `uninstall --zap`, never on an upgrade.
    var commandLineOnly = false

    var ids: Set<String> { quits.union(leftovers) }

    private static let commandLineKinds: Set<String> = ["binary", "manpage", "bash_completion", "zsh_completion", "fish_completion", "zap"]

    init(artifacts: [Any]) {
        let kinds = artifacts.compactMap { ($0 as? [String: Any]).map { Set($0.keys) } }
        commandLineOnly =
            kinds.count == artifacts.count && kinds.contains { $0.contains("binary") }
            && kinds.allSatisfy { !$0.isEmpty && $0.isSubset(of: Self.commandLineKinds) }
        for case let a as [String: Any] in artifacts {
            if let app = a["app"] as? [Any] { addApp(app, target: a["target"] as? String) }
            for case let stanza as [String: Any] in (a["uninstall"] as? [Any]) ?? [] {
                quits.formUnion(Self.strings(stanza["quit"]).map { $0.lowercased() })
                // `signal` is [name, bundle id], or a list of such pairs.
                let signal = Self.strings(stanza["signal"]) + ((stanza["signal"] as? [Any]) ?? []).flatMap { ($0 as? [String]) ?? [] }
                quits.formUnion(signal.filter { $0.contains(".") }.map { $0.lowercased() })
                removes.formUnion(Self.strings(stanza["delete"]).filter { $0.hasSuffix(".app") })
            }
            for case let stanza as [String: Any] in (a["zap"] as? [Any]) ?? [] {
                for key in ["trash", "delete"] { leftovers.formUnion(Self.strings(stanza[key]).compactMap(Self.identifier)) }
            }
        }
    }

    private mutating func addApp(_ app: [Any], target: String?) {
        let renamed = app.lazy.compactMap { ($0 as? [String: Any])?["target"] as? String }.first
        guard let path = target ?? renamed ?? app.first as? String else { return }
        // An app put inside some other folder is a helper, not something a person installed.
        let folder = (path as NSString).deletingLastPathComponent
        guard !path.hasPrefix("/") || folder == "/Applications" || folder.hasPrefix("/Applications/") else { return }
        apps.insert((path as NSString).lastPathComponent.lowercased())
    }

    /// `~/Library/Preferences/com.figma.Desktop.plist` → `com.figma.desktop`.
    private static func identifier(_ path: String) -> String? {
        var name = Substring((path as NSString).lastPathComponent.lowercased())
        for ending in ["*", ".plist", ".savedstate", ".binarycookies"] where name.hasSuffix(ending) { name = name.dropLast(ending.count) }
        while name.hasSuffix(".") { name = name.dropLast() }
        guard name.contains("."), !name.contains(where: { "*?[{ ".contains($0) }), !name.hasSuffix(".app") else { return nil }
        return String(name)
    }

    static func strings(_ v: Any?) -> [String] {
        if let s = v as? String { return [s] }
        return (v as? [Any])?.compactMap { $0 as? String } ?? []
    }
}

struct CaskVersionRecord: Sendable, Equatable {
    var token: String
    var version: String
    var identity: CaskIdentity
    var autoUpdates: Bool
    /// Homebrew still offers it, and it runs on this macOS.
    var usable: Bool
    /// What Homebrew installs with it.
    var needs = CaskNeeds()
    /// See `CaskTarget.containers`.
    var containers: [String?] = [nil]
}

/// What Homebrew installs with a cask. From its `depends_on` (docs.brew.sh/Cask-Cookbook#stanza-depends_on): other
/// casks and formulae, each a string or a list of them in the cask's DSL and a list in the API's JSON. And from its
/// download, which `depends_on` never mentions: the unpacker for that kind of archive (`Unpackers`).
public struct CaskNeeds: Sendable, Equatable {
    public var casks: [String] = []
    public var formulae: [String] = []
    /// Formulae Homebrew installs to open the download when they are not installed and linked, as far as the catalog
    /// can say: by the declared `container type`, else by the URL's ending.
    public var unpackers: [String] = []
    /// Keys of `depends_on` this does not know, a `cask` or `formula` that is not a list of names, and a `container
    /// type` this does not know. A newer Homebrew may install something for them, so a caller that cannot tell refuses.
    public var unknown: [String] = []

    public init(casks: [String] = [], formulae: [String] = [], unpackers: [String] = [], unknown: [String] = []) {
        (self.casks, self.formulae, self.unpackers, self.unknown) = (casks, formulae, unpackers, unknown)
    }

    /// The keys that install nothing: requirements on the system and the chip.
    static let requirements: Set<String> = ["macos", "maximum_macos", "arch", "linux"]

    init(dependsOn: Any?, container: Any? = nil, url: Any? = nil) {
        let type = (container as? [String: Any])?["type"] as? String
        if let container, !(container is NSNull), !(container is [String: Any]) { unknown.append("container") }
        // A type that is not a name: Homebrew would go by it, and this cannot.
        if let odd = (container as? [String: Any])?["type"], !(odd is NSNull), !(odd is String) { unknown.append("container type") }
        switch Unpackers.declared(type: type, url: url as? String)?.need {
        case .formula(let name): unpackers.append(name)
        case .cask(let name): casks.append(name)
        case nil: if let type, Unpackers.named(type) == nil { unknown.append("container type \(type)") }
        }
        guard let value = dependsOn, !(value is NSNull) else { return }
        guard let d = value as? [String: Any] else {
            unknown.append("depends_on")
            return
        }
        for (key, value) in d.sorted(by: { $0.key < $1.key }) {
            switch key {
            case "cask", "formula":
                let names = value as? [String] ?? (value as? String).map { [$0] }
                guard let names else {
                    unknown.append(key)
                    continue
                }
                if key == "cask" { casks += names } else { formulae += names }
            case _ where Self.requirements.contains(key): continue
            default: unknown.append(key)
            }
        }
    }

    /// Both, each name once: what a Mac with a variation of its own needs, and what the main entry says.
    func adding(_ other: CaskNeeds) -> CaskNeeds {
        func union(_ a: [String], _ b: [String]) -> [String] { a + b.filter { !a.contains($0) } }
        return CaskNeeds(
            casks: union(casks, other.casks), formulae: union(formulae, other.formulae),
            unpackers: union(unpackers, other.unpackers), unknown: union(unknown, other.unknown))
    }
}

/// The names Homebrew's API uses for a macOS version and chip.
public struct MacPlatform: Sendable, Equatable {
    public var major: Int
    public var appleSilicon: Bool
    public init(major: Int, appleSilicon: Bool) {
        self.major = major
        self.appleSilicon = appleSilicon
    }

    public static var current: MacPlatform {
        MacPlatform(major: ProcessInfo.processInfo.operatingSystemVersion.majorVersion, appleSilicon: BootstrapPlan.isAppleSilicon)
    }

    /// `arm64_sequoia`. Nil for a macOS newer than this list: the catalog's main entry is for the newest one.
    var tag: String? {
        let names = [
            11: "big_sur", 12: "monterey", 13: "ventura", 14: "sonoma", 15: "sequoia", 26: "tahoe", 27: "golden_gate",
        ]
        return names[major].map { appleSilicon ? "arm64_" + $0 : $0 }
    }
}

extension CaskCatalog {
    /// Versions and identities from `cask.json`, as they apply to this Mac: an older macOS or an
    /// Intel Mac can get another version than the main entry says (`variations`).
    static func parseVersions(_ data: Data, platform: MacPlatform) throws -> [CaskVersionRecord] {
        guard let all = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw CocoaError(.propertyListReadCorrupt)
        }
        let out = all.compactMap { entry -> CaskVersionRecord? in
            var c = entry
            if let tag = platform.tag, let own = (entry["variations"] as? [String: Any])?[tag] as? [String: Any] {
                c.merge(own) { _, new in new }
            }
            guard let token = c["token"] as? String, let version = c["version"] as? String else { return nil }
            let platforms = c["supported_platforms"] as? [String] ?? []
            let runs = platform.tag.map { platforms.isEmpty || platforms.contains($0) } ?? true
            let type: ([String: Any]) -> String? = { ($0["container"] as? [String: Any])?["type"] as? String }
            return CaskVersionRecord(
                token: token, version: version, identity: CaskIdentity(artifacts: c["artifacts"] as? [Any] ?? []),
                autoUpdates: c["auto_updates"] as? Bool ?? false, usable: runs && c["disabled"] as? Bool != true,
                // A variation replaces the main `depends_on`, `container` and `url`; both count, so a need is never missed.
                needs: CaskNeeds(dependsOn: entry["depends_on"], container: entry["container"], url: entry["url"])
                    .adding(CaskNeeds(dependsOn: c["depends_on"], container: c["container"], url: c["url"])),
                containers: type(entry) == type(c) ? [type(c)] : [type(entry), type(c)])
        }
        // The same file feeds the app store; an answer with no casks must not replace a good copy.
        guard !out.isEmpty else { throw CocoaError(.propertyListReadCorrupt) }
        return out
    }
}

/// A cask Homebrew installed, read from `<prefix>/Caskroom/<token>` without running brew.
struct InstalledCask: Sendable, Equatable {
    var token: String
    /// `homebrew/cask`, or the third-party tap it came from.
    var tap: String?
    var version: String?
    var identity: CaskIdentity
    /// Where Homebrew put its apps.
    var linkedApps: Set<String>

    static func all(prefix: URL) -> [InstalledCask] {
        let fm = FileManager.default
        let room = prefix.appendingPathComponent("Caskroom").path
        // By Homebrew's own test (`Homebrew.installedCasks`): a folder a failed install left is not an installed cask.
        let installed = Homebrew(brew: prefix.appendingPathComponent("bin/brew")).installedCasks()
        return ((try? fm.contentsOfDirectory(atPath: room)) ?? []).sorted().filter(installed.contains).map { token in
            let dir = room + "/" + token
            let receipt = fm.contents(atPath: dir + "/.metadata/INSTALL_RECEIPT.json")
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let source = receipt?["source"] as? [String: Any]
            var linked: Set<String> = []
            for version in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where !version.hasPrefix(".") {
                for item in (try? fm.contentsOfDirectory(atPath: dir + "/" + version)) ?? [] where item.hasSuffix(".app") {
                    if let to = try? fm.destinationOfSymbolicLink(atPath: dir + "/" + version + "/" + item), to.hasPrefix("/") {
                        linked.insert(to)
                    }
                }
            }
            return InstalledCask(
                token: token, tap: source?["tap"] as? String, version: source?["version"] as? String,
                identity: CaskIdentity(artifacts: receipt?["uninstall_artifacts"] as? [Any] ?? []), linkedApps: linked)
        }
    }

    /// Whether Homebrew put `app` on this Mac with this cask.
    func installed(_ app: AppBundle) -> Bool {
        if linkedApps.contains(app.path) { return true }
        // A cask with its own app elsewhere is not about this copy.
        guard linkedApps.isEmpty, identity.apps.isEmpty else { return false }
        let id = app.bundleID.lowercased()
        return identity.removes.contains(app.path) || identity.quits.contains(id)
    }

    /// The cask has no app of its own and names this one only among its leftovers. That is a hint,
    /// not proof that Homebrew installed it.
    func mentions(_ app: AppBundle) -> Bool {
        linkedApps.isEmpty && identity.apps.isEmpty && identity.leftovers.contains(app.bundleID.lowercased())
    }
}
