import CleanKit
import CryptoKit
import Foundation

/// `AppInstaller` backed by Homebrew: the catalog from formulae.brew.sh, the groups from
/// `Catalog/groups.json`, installs through `brew install --cask`, one at a time.
public struct HomebrewInstaller: AppInstaller {
    /// Where brew is, asked at each use: Homebrew installed while the app runs is found without a relaunch.
    public var locate: @Sendable () -> Homebrew?
    public var homebrew: Homebrew? { locate() }
    public var cache: APICache
    public var groupsFile: GroupsFile?
    public var baseEnvironment: [String: String]
    public var askpassDir: URL
    /// Whether brew may ask for the password in a window. Off, an app that needs an administrator fails at once.
    public var askpass = true
    /// Casks only, checked at every step (`CaskOnly`): what `clm` installs with. Off, Homebrew installs what a cask needs.
    public var caskOnly = false
    /// `CaskOnly.systemRoot`: empty but in a test.
    public var systemRoot = ""
    /// Third-party taps (`user/tap/name`) are refused unless the caller opts in for this
    /// installer: brew would add that repository and run its Ruby code.
    public var allowTaps: Bool
    /// Where apps Homebrew did not install are looked for. None by default, so a test never reads the real ones.
    public var appFolders: [String] = []
    private let decoded = DecodedCatalog()
    /// Time each stop signal gets on cancel (see `BrewRunner.stopGrace`).
    public var stopGrace: Duration = .seconds(2)

    public init(
        homebrew: Homebrew? = Homebrew.locate(),
        cache: APICache = APICache(dir: BrewKitPaths.apiCache, fetcher: URLSessionFetcher()),
        groupsFile: GroupsFile? = GroupsFile.defaultURL().flatMap { try? GroupsFile.load($0) },
        baseEnvironment: [String: String] = ProcessInfo.processInfo.environment,
        askpassDir: URL = BrewKitPaths.support,
        allowTaps: Bool = false
    ) {
        self.locate = { homebrew }
        self.cache = cache
        self.groupsFile = groupsFile
        self.baseEnvironment = baseEnvironment
        self.askpassDir = askpassDir
        self.allowTaps = allowTaps
    }

    /// The live installer: brew is looked up at its absolute path at each use, never through PATH.
    public static func live() -> HomebrewInstaller {
        var installer = HomebrewInstaller()
        installer.locate = { Homebrew.locate() }
        installer.appFolders = AppBundle.defaultFolders
        return installer
    }

    public var homebrewInstalled: Bool { homebrew != nil }

    public func catalog() async throws -> [CatalogApp] {
        async let list = cache.get(CaskCatalog.casksURL, key: "cask") { [appFolders, decoded] data in
            try decoded.of(data) {
                (try CaskCatalog.parseCasks($0), appFolders.isEmpty ? [] : try CaskCatalog.parseVersions($0, platform: .current))
            }
        }
        async let installs = cache.get(CaskCatalog.installsURL, key: "cask-install-30d", decode: CaskCatalog.parseInstalls)
        let (records, identities) = try await list
        // Popularity is a nice-to-have; a missing analytics file must not hide the catalog.
        let counts = (try? await installs) ?? [:]
        let apps = AppBundle.discover(in: appFolders), casks = homebrew.map { InstalledCask.all(prefix: $0.prefix) } ?? []
        let outside = AppsOnMac.outside(apps: apps, installed: casks, catalog: identities, top: appFolders.first)
        return CaskCatalog.build(
            casks: records, installs: counts, pricing: groupsFile?.pricing ?? [:], installed: homebrew?.installedCasks() ?? [],
            outside: outside, editions: AppsOnMac.editions(apps: apps, installed: casks, catalog: identities, outside: outside))
    }

    /// The version each cask would install on this Mac, by token.
    public func versions() async throws -> [String: String] { try await targets().mapValues(\.version) }

    /// What installing each cask would put on this Mac, by token: its version and what Homebrew installs with it.
    public func targets() async throws -> [String: CaskTarget] {
        let all = try await cache.get(CaskCatalog.casksURL, key: "cask") { try CaskCatalog.parseVersions($0, platform: .current) }
        return Dictionary(
            all.map { ($0.token, CaskTarget(version: $0.version, needs: $0.needs, containers: $0.containers)) },
            uniquingKeysWith: { a, _ in a })
    }

    public func groups() -> [AppGroup] { groupsFile?.appGroups ?? [] }

    /// The environment brew gets for installs. The askpass helper is always set: with Touch ID
    /// for sudo, pam_tid still runs first and the helper only covers Touch ID failing.
    public func installEnvironment() -> [String: String] {
        guard let homebrew else { return [:] }
        let helper = askpass ? (try? Askpass.install(in: askpassDir))?.path : Askpass.never
        return homebrew.environment(base: baseEnvironment, askpass: helper)
    }

    public func install(_ tokens: [String], events: @escaping @Sendable (InstallEvent) -> Void) async throws {
        try await install(tokens, requires: [:], events: events)
    }

    /// Why casks cannot be installed under `CaskOnly` now, or nil: see `CaskOnly.lockProblem`.
    public func lockProblem() -> String? {
        homebrew.flatMap { CaskOnly(homebrew: $0, systemRoot: systemRoot).lockProblem(environment: installEnvironment()) }
    }

    /// The same, and a cask in `requires` is not installed until every cask it lists is: brew would install a missing
    /// one itself, unasked. Give the ones they need first in `tokens`. `containers`: each cask's declared `container
    /// type` in the catalog as it is now (`CaskTarget.containers`); with `caskOnly`, a cask without an entry is refused.
    public func install(
        _ tokens: [String], requires: [String: [String]], containers: [String: [String?]] = [:],
        events: @escaping @Sendable (InstallEvent) -> Void
    ) async throws {
        guard let homebrew else { throw BrewError.homebrewMissing }
        let allowTaps = self.allowTaps
        let jobs = tokens.map { token in
            BrewJob(token: token, action: .install, declared: containers[token]) {
                if let missing = requires[token]?.first(where: { !homebrew.installedCasks().contains($0) }) {
                    return "\(token) needs \(missing), which is not installed."
                }
                guard !CaskToken.isValid(token, allowTaps: allowTaps) else { return nil }
                return token.contains("/") && CaskToken.isValid(token, allowTaps: true)
                    ? "\(token) comes from a third-party tap, which setup does not install from."
                    : "\(token) is not a cask name."
            }
        }
        try await BrewQueue(
            runner: BrewRunner(brew: homebrew.brew, environment: installEnvironment(), stopGrace: stopGrace),
            caskOnly: caskOnly ? CaskOnly(homebrew: homebrew, systemRoot: systemRoot) : nil
        ).run(jobs, events: events)
    }
}

/// What installing one cask would put on this Mac.
public struct CaskTarget: Sendable, Equatable {
    public var version: String
    public var needs: CaskNeeds
    /// The `container type` its catalog entries declare, nil for one that declares none: the main entry's, and this
    /// Mac's own variation's when that says another. What `CaskOnly.verdict` judges a download by.
    public var containers: [String?]
    public init(version: String, needs: CaskNeeds = CaskNeeds(), containers: [String?] = [nil]) {
        (self.version, self.needs, self.containers) = (version, needs, containers)
    }
}

/// The catalog as last decoded. The file is 15 MB and the Store reads it on each visit; it changes a few times a day.
private final class DecodedCatalog: @unchecked Sendable {
    typealias Value = ([CaskRecord], [CaskVersionRecord])
    private let lock = NSLock()
    private var last: (digest: SHA256.Digest, value: Value)?

    func of(_ data: Data, decode: (Data) throws -> Value) rethrows -> Value {
        let digest = SHA256.hash(data: data)
        if let last = lock.withLock({ last }), last.digest == digest { return last.value }
        let value = try decode(data)
        lock.withLock { last = (digest, value) }
        return value
    }
}
