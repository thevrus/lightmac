import CleanKit
import CoreServices
import Darwin
import Foundation
import Security

public struct Signing: Sendable, Equatable {
    public var teamID: String?
    /// App groups from the `com.apple.security.application-groups` entitlement.
    public var groups: [String]
    public init(teamID: String? = nil, groups: [String] = []) {
        self.teamID = teamID
        self.groups = groups
    }
}

/// Everything the uninstaller reads from outside: folders, the code signature, running
/// processes, LaunchServices and sizes. Tests swap every part for a fixture.
public struct UninstallEnvironment: Sendable {
    public var home: String
    /// Put in front of every system path (`/Applications`, `/Library`). Empty on a real Mac.
    public var root: String
    /// Homebrew prefixes whose `Caskroom` maps apps to casks. Read only, `brew` never runs.
    public var brewPrefixes: [String]
    /// BrewKit's cached copy of `formulae.brew.sh/api/cask.json`, for zap stanzas of casks
    /// whose install receipt has none.
    public var caskCache: String?
    public var signing: @Sendable (String) -> Signing
    public var runningPaths: @Sendable () -> [String]
    /// Where LaunchServices knows an app with this bundle ID, wherever it is installed.
    public var registered: @Sendable (String) -> [String]
    /// Size of a file or folder. `errors` counts what could not be read, so a size with errors is a lower bound.
    public var measure: @Sendable (String) -> Measure
    /// Whether the item itself (a link is not followed) belongs to the user running the app. What does not,
    /// the Trash step refuses.
    public var ownedByUser: @Sendable (String) -> Bool = { path in
        var st = stat()
        return lstat(path, &st) == 0 && st.st_uid == geteuid()
    }
    /// `pkgutil`, for package receipts. Reads only (`--pkgs`, `--pkg-info`, `--files`).
    public var pkgutil: any PackageTool = Pkgutil()
    /// Where Spotlight knows an app bundle with this bundle ID, anywhere it indexes (a folder deep inside
    /// Applications, a copy never opened). Nil when Spotlight cannot be asked: then nobody can say there is none.
    public var bundleSearch: @Sendable (String) -> [String]? = Live.spotlight
    /// The identifier a file's code signature claims (`com.foo.app.helper`), read without verifying it. Nil when unsigned.
    public var codeIdentifier: @Sendable (String) -> String? = Live.codeIdentifier
    /// Whether the path sits on a local volume mounted read-only: an installer disk image left open, a backup.
    /// A network share is never one: a read-only share can serve a real install.
    public var readOnlyVolume: @Sendable (String) -> Bool = Live.readOnlyVolume

    public init(
        home: String, root: String = "", brewPrefixes: [String] = Paths.homebrewPrefixes, caskCache: String? = nil,
        signing: @escaping @Sendable (String) -> Signing = Live.signing,
        runningPaths: @escaping @Sendable () -> [String] = Live.runningPaths,
        registered: @escaping @Sendable (String) -> [String] = Live.registered,
        measure: @escaping @Sendable (String) -> Measure = { Walker.measure($0) }
    ) {
        self.home = home
        self.root = root
        self.brewPrefixes = brewPrefixes
        self.caskCache = caskCache
        self.signing = signing
        self.runningPaths = runningPaths
        self.registered = registered
        self.measure = measure
    }

    /// This Mac. `CLM_HOME` still moves the home folder.
    public static func live() -> UninstallEnvironment {
        let home = Paths.home
        return UninstallEnvironment(
            home: home, caskCache: home + "/" + Paths.homebrewCaskCacheRelative)
    }

    /// A fixture tree: system folders under `root`, home at `root/home`, nothing read from the
    /// real Mac (no signatures, processes or LaunchServices unless the test supplies them).
    public static func fixture(root: String) -> UninstallEnvironment {
        var env = UninstallEnvironment(
            home: root + "/home", root: root, brewPrefixes: [root + "/opt/homebrew"], caskCache: nil,
            signing: { _ in Signing() }, runningPaths: { [] }, registered: { _ in [] })
        // No package is installed on a fixture Mac until a test says so; the real `pkgutil` never runs.
        env.pkgutil = CapturedPkgutil()
        // Spotlight answers, and knows no app, until a test says otherwise; the real index is never asked.
        env.bundleSearch = { _ in [] }
        // No file is signed on a fixture Mac until a test says so.
        env.codeIdentifier = { _ in nil }
        // Every fixture volume is writable until a test says otherwise.
        env.readOnlyVolume = { _ in false }
        return env
    }

    func system(_ path: String) -> String { root + path }

    /// Folders outside the home whose contents an uninstall may move to the Trash, and an Undo may put
    /// back into: the Applications folder, and each Homebrew `Caskroom` for a cask's own record
    /// (`Caskroom/<token>`). Only for the remover that uninstalls and undoes. The remover that cleans
    /// keeps to the Applications folder, so no cleaning rule ever reaches into a Caskroom.
    public var removalRoots: [String] { SafetyPage.allowedOutsideHome.map(system) + caskrooms }

    /// Each Homebrew prefix's `Caskroom`: one folder per installed cask, named by its token.
    public var caskrooms: [String] { brewPrefixes.map { $0 + "/Caskroom" } }

    func expand(_ path: String) -> String {
        if path == "~" { return home }
        if path.hasPrefix("~/") { return home + path.dropFirst(1) }
        if path.hasPrefix("$HOME/") { return home + path.dropFirst(5) }
        return path.hasPrefix("/") ? root + path : path
    }
}

/// The real readers. Each one only reads.
public enum Live {
    @Sendable public static func signing(_ appPath: String) -> Signing {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: appPath) as CFURL, [], &code) == errSecSuccess, let code
        else { return Signing() }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
            let dict = info as? [String: Any]
        else { return Signing() }
        let team = dict[kSecCodeInfoTeamIdentifier as String] as? String
        let ents = dict[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        let groups = ents?["com.apple.security.application-groups"] as? [String] ?? []
        return Signing(teamID: team, groups: groups)
    }

    /// The signing identifier a file's signature claims. Only the embedded signature is read: nothing is validated,
    /// so nothing goes to the network (`kSecCSNoNetworkAccess` applies to validation calls only, and these two
    /// calls reject it with `errSecCSInvalidFlags`). A Team ID is not returned: it names a maker, never one app.
    @Sendable public static func codeIdentifier(_ path: String) -> String? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess, let code else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, [], &info) == errSecSuccess, let dict = info as? [String: Any] else { return nil }
        return dict[kSecCodeInfoIdentifier as String] as? String
    }

    @Sendable public static func readOnlyVolume(_ path: String) -> Bool {
        var fs = statfs()
        return statfs(path, &fs) == 0 && (fs.f_flags & UInt32(MNT_RDONLY)) != 0 && (fs.f_flags & UInt32(MNT_LOCAL)) != 0
            && withUnsafeBytes(of: &fs.f_mntonname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } != "/"
    }

    @Sendable public static func runningPaths() -> [String] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        var out: [String] = []
        var buf = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        for pid in pids.prefix(Int(max(0, n))) where pid > 0 {
            let n = Int(proc_pidpath(pid, &buf, UInt32(buf.count)))
            if n > 0 { out.append(String(decoding: buf.prefix(n).map { UInt8(bitPattern: $0) }, as: UTF8.self)) }
        }
        return out
    }

    @Sendable public static func registered(_ bundleID: String) -> [String] {
        guard let urls = LSCopyApplicationURLsForBundleIdentifier(bundleID as CFString, nil)?.takeRetainedValue() as? [URL]
        else { return [] }
        return urls.map(\.path)
    }

    /// Spotlight answers at all: it finds the Finder, which every Mac has. False when indexing is off.
    private static let spotlightAnswers = !(query("com.apple.finder") ?? []).isEmpty

    /// Paths of the bundles Spotlight lists for a bundle ID, or nil when it cannot be asked. Reads the index only.
    @Sendable public static func spotlight(_ bundleID: String) -> [String]? {
        spotlightAnswers ? query(bundleID) : nil
    }

    private static func query(_ bundleID: String) -> [String]? {
        // The id goes into a query string: only the characters a bundle ID is made of.
        guard !bundleID.isEmpty, bundleID.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_") })
        else { return nil }
        let text = "kMDItemCFBundleIdentifier == \"\(bundleID)\"c" as CFString
        guard let query = MDQueryCreate(kCFAllocatorDefault, text, nil, nil),
            MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue))
        else { return nil }
        var paths: [String] = []
        for i in 0..<MDQueryGetResultCount(query) {
            guard let raw = MDQueryGetResultAtIndex(query, i) else { continue }
            let item = Unmanaged<MDItem>.fromOpaque(raw).takeUnretainedValue()
            if let path = MDItemCopyAttribute(item, kMDItemPath) as? String { paths.append(path) }
        }
        return paths
    }
}
