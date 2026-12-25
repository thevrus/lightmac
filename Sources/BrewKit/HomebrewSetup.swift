import CleanKit
import Foundation

/// Whether Homebrew is on this Mac and usable for what we do with it (casks). The one answer every
/// screen and command asks; nothing else decides it.
public struct HomebrewState: Sendable, Equatable {
    public enum Status: String, Sendable, Equatable, CaseIterable {
        /// Found by its absolute path and it runs. PATH is never consulted, so a shell that was
        /// never set up after installing still counts.
        /// Any brew at a standard prefix that runs is ready, as `Homebrew.locate()` would use it.
        case ready
        case notInstalled
        /// A `brew` file is there but none at a standard prefix runs (not executable, broken, or
        /// answers wrongly).
        case notRunnable
        /// No brew runs, and this Intel Mac also lacks Apple's Command Line Tools, which Homebrew
        /// needs on Intel: the guide says to install them first. A brew that runs is never blocked
        /// for them. Apple silicon Macs install casks without them (docs.brew.sh/Installation).
        case needsCommandLineTools
    }

    public var status: Status
    /// The `brew` that was found, usable or not.
    public var found: Homebrew?
    public var appleSilicon: Bool
    /// Something worth knowing about a brew that works: an Intel copy on Apple silicon, or missing
    /// Command Line Tools on Intel. Never blocks anything.
    public var note: String?

    public init(status: Status, found: Homebrew? = nil, appleSilicon: Bool, note: String? = nil) {
        self.status = status
        self.found = found
        self.appleSilicon = appleSilicon
        self.note = note
    }

    public var isUsable: Bool { status == .ready && found != nil }
    /// The `brew` to run, only when it is usable.
    public var homebrew: Homebrew? { isUsable ? found : nil }

    public var problem: String? {
        switch status {
        case .ready: nil
        case .notInstalled: "Homebrew is not installed on this Mac."
        case .notRunnable:
            "Homebrew is in \(found?.prefix.path ?? "its folder"), but it does not run. Installing it again usually repairs it."
        case .needsCommandLineTools:
            "Apple's Command Line Tools are missing, and on an Intel Mac Homebrew needs them. Install them first, then Homebrew."
        }
    }

    static let intelCopyNote =
        "This Homebrew is the Intel copy in /usr/local. On this Mac Homebrew's supported place is /opt/homebrew, and apps installed through this copy may be the Intel build."
    static let noToolsNote =
        "Apple's Command Line Tools were not found. On Intel Macs Homebrew needs them for bottles and building from source; if an install complains, run `xcode-select --install`."

    /// The one line the CLI prints when Homebrew is not usable. Nil when ready.
    public var cliLine: String? {
        guard let problem else { return nil }
        let fix =
            status == .needsCommandLineTools
            ? "Run `\(HomebrewGuide.commandLineToolsCommand)` in Terminal, then try again."
            : "Install it from \(HomebrewGuide.homepage.absoluteString) (or Apps in the app), then try again."
        return "\(problem) \(fix)"
    }

    /// The decision, from facts the caller gathered. Prefixes are absolute; PATH plays no part.
    /// - Parameters:
    ///   - exists: whether a file is at the path at all.
    ///   - executable: whether it may be run.
    ///   - runs: whether `brew` answers `--prefix` with its own prefix.
    ///   - commandLineTools: whether `xcode-select -p` finds them. Asked only on Intel.
    ///
    /// The prefixes are tried in `Homebrew.standardPaths` order, as `Homebrew.locate()` does: any
    /// brew that worked before this check exists still works, whatever the Mac or the tools.
    public static func decide(
        appleSilicon: Bool, exists: (String) -> Bool, executable: (String) -> Bool, runs: (Homebrew) async -> Bool,
        commandLineTools: () async -> Bool
    ) async -> HomebrewState {
        var firstFound: Homebrew?
        for path in Homebrew.standardPaths where exists(path) {
            let brew = Homebrew(brew: URL(fileURLWithPath: path))
            firstFound = firstFound ?? brew
            guard executable(path), await runs(brew) else { continue }
            var note: String?
            if appleSilicon, path == Homebrew.standardPaths[1] {
                note = intelCopyNote
            } else if !appleSilicon, !(await commandLineTools()) {
                note = noToolsNote
            }
            return HomebrewState(status: .ready, found: brew, appleSilicon: appleSilicon, note: note)
        }
        if !appleSilicon, !(await commandLineTools()) {
            return HomebrewState(status: .needsCommandLineTools, found: firstFound, appleSilicon: false)
        }
        return HomebrewState(status: firstFound == nil ? .notInstalled : .notRunnable, found: firstFound, appleSilicon: appleSilicon)
    }
}

/// Finds out whether Homebrew is usable, and (later) installs it. Behind a protocol so tests
/// and the debug override can be any state without touching the real Homebrew.
public protocol HomebrewSetup: Sendable {
    func state() async -> HomebrewState

    /// Whether "Install it for me" can run here: only in the app, on Apple silicon. `clm` never downloads.
    var installsForUser: Bool { get }

    /// "Install it for me" (`HomebrewPkgInstaller`): downloads Homebrew's signed .pkg from its
    /// latest GitHub release, checks the signature, and opens it in Apple's Installer, which asks
    /// for the password. Returns once the Installer has it. Throws only `HomebrewPkgError`.
    func installForUser(progress: @escaping @Sendable (HomebrewPkgProgress) -> Void) async throws

    /// Deletes the downloaded package once no Installer runs, or once it is a day old. Quick: it
    /// looks at one folder of our own. Called at launch, when the app comes forward, and at quit.
    func tidyInstall()
}

/// Homebrew's own install instructions, in one place. The guide hands these off; only
/// `HomebrewPkgInstaller` downloads, and nothing here is ever run by us.
public enum HomebrewGuide {
    public static let homepage = URL(string: "https://brew.sh")!

    /// The one-line install command, verbatim from https://brew.sh (read 2026-12-10).
    /// Copied to the clipboard for the user to paste into Terminal; never run by us.
    public static let terminalCommand =
        #"/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)""#

    /// Where the signed .pkg is published. https://docs.brew.sh/Installation (read 2026-12-10) links
    /// the .pkg to "Homebrew/brew's latest GitHub release", this page. Opened in the browser.
    public static let installerPage = URL(string: "https://github.com/Homebrew/brew/releases/latest")!

    /// Apple's own Command Line Tools installer, named on docs.brew.sh/Installation.
    public static let commandLineToolsCommand = "xcode-select --install"

    /// docs.brew.sh/Installation: "The macOS .pkg installer supports only Apple Silicon". Its macOS
    /// minimum changes with releases, so it is not checked here: Homebrew's page and pkg decide.
    public static func installerFits(appleSilicon: Bool) -> Bool { appleSilicon }
}

/// The real check: reads two absolute paths, runs `brew --prefix` (read-only, no network) and,
/// on Intel only, `xcode-select -p`. Installs only through `pkg`, which `clm` never has.
public struct SystemHomebrewSetup: HomebrewSetup {
    public var appleSilicon: Bool
    public var baseEnvironment: [String: String]
    /// Nil everywhere but the app: without it nothing is ever downloaded.
    public var pkg: HomebrewPkgInstaller?

    public init(
        appleSilicon: Bool = BootstrapPlan.isAppleSilicon, baseEnvironment: [String: String] = ProcessInfo.processInfo.environment,
        pkg: HomebrewPkgInstaller? = nil
    ) {
        self.appleSilicon = appleSilicon
        self.baseEnvironment = baseEnvironment
        self.pkg = pkg
    }

    public var installsForUser: Bool { pkg != nil && HomebrewGuide.installerFits(appleSilicon: appleSilicon) }

    /// Looks at Homebrew again first: a Homebrew that works is never installed over.
    public func installForUser(progress: @escaping @Sendable (HomebrewPkgProgress) -> Void) async throws {
        guard let pkg else { throw HomebrewPkgError.notAvailable }
        try await pkg.install(for: await state(), progress: progress)
    }

    public func tidyInstall() { pkg?.tidy() }

    public func state() async -> HomebrewState {
        let env = baseEnvironment
        return await HomebrewState.decide(
            appleSilicon: appleSilicon,
            exists: { FileManager.default.fileExists(atPath: $0) },
            executable: { FileManager.default.isExecutableFile(atPath: $0) },
            runs: { brew in await Self.answersPrefix(brew, base: env) },
            commandLineTools: { await Self.exitsZero("/usr/bin/xcode-select", ["-p"]) })
    }

    /// `brew --prefix` is answered by brew's shell part (no Ruby, no network) and must print the
    /// prefix the file is in. Ten seconds at most.
    static func answersPrefix(_ brew: Homebrew, base: [String: String]) async -> Bool {
        let runner = BrewRunner(brew: brew.brew, environment: brew.environment(base: base, askpass: nil))
        let result = await withTaskGroup(of: (status: Int32, output: Data)?.self) { group in
            group.addTask { try? await runner.capture(["--prefix"]) }
            group.addTask {
                try? await Task.sleep(for: .seconds(10))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard let result, result.status == 0 else { return false }
        let printed = String(decoding: result.output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return URL(fileURLWithPath: printed).standardizedFileURL.path == brew.prefix.standardizedFileURL.path
    }

    static func exitsZero(_ tool: String, _ arguments: [String]) async -> Bool {
        await withCheckedContinuation { c in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: tool)
                p.arguments = arguments
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                p.standardInput = FileHandle.nullDevice
                do {
                    try p.run()
                    p.waitUntilExit()
                    c.resume(returning: p.terminationStatus == 0)
                } catch {
                    c.resume(returning: false)
                }
            }
        }
    }
}

/// One fixed state, for the debug override and tests. Never installs.
public struct FixedHomebrewSetup: HomebrewSetup {
    public var fixed: HomebrewState
    public init(_ fixed: HomebrewState) { self.fixed = fixed }
    public func state() async -> HomebrewState { fixed }
    public var installsForUser: Bool { false }
    public func installForUser(progress: @escaping @Sendable (HomebrewPkgProgress) -> Void) async throws {
        throw HomebrewPkgError.notAvailable
    }
    public func tidyInstall() {}
}

public enum HomebrewSetups {
    /// The check the app and `clm` use. In DEBUG builds only, `CLM_DEBUG_HOMEBREW` set to a
    /// `HomebrewState.Status` raw value (`notInstalled`, `notRunnable`, `needsCommandLineTools`)
    /// pretends that state, so the missing path can be seen without uninstalling anything.
    /// `needsCommandLineTools` pretends an Intel Mac. Release builds do not compile the override.
    /// A pretended state never installs: the Mac it runs on usually has Homebrew.
    ///
    /// `environment` is also what the check's `brew --prefix` runs with.
    ///
    /// `opener` is Apple's Installer, which only the app hands in. Without it (`clm`) nothing can be
    /// downloaded: "Install it for me" does not exist there.
    public static func live(
        environment: [String: String] = ProcessInfo.processInfo.environment, opener: (any PkgOpener)? = nil
    ) -> any HomebrewSetup {
        #if DEBUG
            if let raw = environment["CLM_DEBUG_HOMEBREW"], let status = HomebrewState.Status(rawValue: raw) {
                let arm = status == .needsCommandLineTools ? false : BootstrapPlan.isAppleSilicon
                let found: Homebrew? =
                    switch status {
                    case .notInstalled, .needsCommandLineTools: nil
                    default: Homebrew(brew: URL(fileURLWithPath: Homebrew.standardPaths[arm ? 0 : 1]))
                    }
                return FixedHomebrewSetup(HomebrewState(status: status, found: found, appleSilicon: arm))
            }
        #endif
        let pkg = opener.map { HomebrewPkgInstaller(network: URLSessionPkgNetwork(), tools: ProcessPkgTools(), opener: $0) }
        return SystemHomebrewSetup(baseEnvironment: environment, pkg: pkg)
    }
}
