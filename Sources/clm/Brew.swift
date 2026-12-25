import BrewKit
import CleanKit
import Foundation

/// Which Homebrew a command may use, and how. Every command that runs `brew` or reads its catalog gets it here and
/// nowhere else (a test holds the other files to that), so a test run never reaches the real one, no command passes on
/// the user's raw environment, and nothing is installed or updated but under `CaskOnly`.
enum Brew {
    /// A variable only tests set is there (`Paths.moveProblem` reads the same ones).
    static var isTest: Bool {
        Paths.testVariables.contains { ProcessInfo.processInfo.environment[$0] != nil }
    }

    /// Homebrew on this Mac. A test run has none, whatever this Mac has; a test variable on the real home is refused,
    /// not taken for "no Homebrew".
    ///
    /// A debug build only, which is what `swift test` runs: a test may name its stand-in with `CLM_BREW_PATH`, and only
    /// one that really is inside a test home that is not the real one. A release build does not have that code, so no
    /// variable can make the `clm` people install run a program of the caller's choosing.
    static func find() throws -> Homebrew? {
        guard isTest else { return Homebrew.locate() }
        if Paths.moveProblem() != nil {
            throw CLIError.refused(
                "A test variable (\(Paths.testVariables.joined(separator: ", "))) is set, but the home is your real one, so Homebrew "
                    + "is not used. Unset it to use Homebrew. Nothing changed.")
        }
        #if DEBUG
            guard let path = ProcessInfo.processInfo.environment["CLM_BREW_PATH"], !path.isEmpty else { return nil }
            guard let brew = Paths.real(path), let home = Paths.real(Paths.home), home != "/", brew.hasPrefix(home + "/"),
                !Homebrew.standardPaths.compactMap(Paths.real).contains(brew)
            else { throw CLIError.refused("CLM_BREW_PATH must name a program inside the test home. Nothing changed.") }
            // The file that was checked, not a link that can point elsewhere by the time it runs.
            return Homebrew(brew: URL(fileURLWithPath: brew))
        #else
            return nil
        #endif
    }

    /// Whether it is usable. Asking runs `brew --prefix`, so a test run goes by the file alone.
    static func state() throws -> HomebrewState {
        guard isTest else { return blocking { await HomebrewSetups.live(environment: environment()).state() } }
        let brew = try find()
        return HomebrewState(status: brew == nil ? .notInstalled : .ready, found: brew, appleSilicon: BootstrapPlan.isAppleSilicon)
    }

    /// This process's environment without the `HOMEBREW_*` settings clm does not pass on (`CaskOnly.passedEnvironment`).
    /// Homebrew reads its own `brew.env` files over all of this, so an install or update is refused while one of them sets
    /// such a setting (`lockProblem`, `envNote`).
    static func environment(_ base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        CaskOnly.passedEnvironment(base)
    }

    /// What every plan that ends in a `brew` run says of the user's settings.
    static let envNote =
        "clm passes on none of your HOMEBREW_* settings but the ones that forbid installs. Homebrew reads its own brew.env "
        + "files itself (/etc/homebrew/brew.env, <prefix>/etc/homebrew/brew.env, ~/.homebrew/brew.env): while one of them "
        + "sets anything else, clm installs and updates nothing."

    /// Where a test run's `/etc/homebrew/brew.env` is: inside its own home, never this Mac's.
    private static var systemRoot: String { isTest ? Paths.home : "" }

    /// Refuses when Homebrew cannot be held to apps only now: a `brew.env` file or a copied `homebrew/core` tap would
    /// undo its lock on command line tools (`CaskOnly.lockProblem`). Asked for a plan and again before one is spent;
    /// the queue asks once more before each step.
    static func checkLock() throws {
        if let why = try installer().lockProblem() ?? updater().lockProblem() { throw CLIError.refused(why + " Nothing changed.") }
    }

    /// A test run has no network. In a debug build its "server" is a folder in the test home, which answers with the
    /// file of the same name or not at all; a release build's test run reaches nothing.
    private struct TestServer: HTTPFetcher {
        func fetch(_ url: URL, etag: String?) async throws -> FetchResult {
            #if DEBUG
                let file = BrewKitPaths.support.appendingPathComponent("homebrew-api-test-server/" + url.lastPathComponent)
                if let data = try? Data(contentsOf: file) { return .fresh(data, etag: nil) }
            #endif
            throw URLError(.notConnectedToInternet)
        }
    }
    /// `fresh`: for the moment before something is installed. The catalog is asked for again, and a saved copy never
    /// stands in for an answer.
    private static func cache(fresh: Bool = false) -> APICache {
        var cache = APICache(dir: BrewKitPaths.apiCache, fetcher: isTest ? TestServer() : URLSessionFetcher())
        cache.mustBeFresh = fresh
        return cache
    }

    static func installer(fresh: Bool = false) throws -> HomebrewInstaller {
        var installer = HomebrewInstaller(homebrew: try find(), cache: cache(fresh: fresh), baseEnvironment: environment())
        installer.askpass = false
        installer.caskOnly = true
        installer.systemRoot = systemRoot
        return installer
    }
    static func updates(_ brew: Homebrew?) -> AppUpdates {
        AppUpdates(
            homebrew: brew, cache: cache(), baseEnvironment: environment(), appFolders: isTest ? [Paths.home + "/Applications"] : nil)
    }
    static func updater() throws -> AppUpdater {
        var updater = AppUpdater(homebrew: try find(), baseEnvironment: environment())
        updater.askpass = false
        updater.caskOnly = true
        updater.systemRoot = systemRoot
        return updater
    }
    /// The state of Homebrew itself. Reads only.
    static func upkeep(_ brew: Homebrew) async throws -> HomebrewUpkeep {
        try await HomebrewUpkeep.read(brew, baseEnvironment: environment())
    }

    static func services() throws -> BrewServicesControl { .live(homebrew: try find(), base: environment()) }
}
