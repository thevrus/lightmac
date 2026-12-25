import CleanKit
import Foundation

/// Updates apps Homebrew installed, one at a time, through the same queue as installs: the same
/// progress events, password prompt and cancelling. Never runs without an explicit user action.
public struct AppUpdater: Sendable {
    public var homebrew: Homebrew?
    public var baseEnvironment: [String: String]
    public var askpassDir: URL
    /// Whether brew may ask for the password in a window. Off, an app that needs an administrator fails at once.
    public var askpass = true
    /// Casks only, checked at every step (`CaskOnly`): what `clm` updates with. A command-line tool is then refused.
    public var caskOnly = false
    /// `CaskOnly.systemRoot`: empty but in a test.
    public var systemRoot = ""
    /// Time each stop signal gets on cancel (see `BrewRunner.stopGrace`).
    public var stopGrace: Duration = .seconds(2)
    public var isRunning: @Sendable (String) -> Bool

    public init(
        homebrew: Homebrew? = Homebrew.locate(),
        baseEnvironment: [String: String] = ProcessInfo.processInfo.environment,
        askpassDir: URL = BrewKitPaths.support,
        isRunning: (@Sendable (String) -> Bool)? = nil
    ) {
        self.homebrew = homebrew
        self.baseEnvironment = baseEnvironment
        self.askpassDir = askpassDir
        self.isRunning = isRunning ?? { RunningApps.isRunning($0) }
    }

    /// On top of the install environment: brew must not quit an app itself (it would if the user
    /// opens it during the download), and must not clean up other packages while updating this one.
    static let extraEnvironment = ["HOMEBREW_NO_UPGRADE_QUIT_CASKS": "1", "HOMEBREW_NO_INSTALL_CLEANUP": "1"]

    /// The exact commands `update` runs, as they would be typed in Terminal: the download, then the update.
    public func command(for update: AppUpdate) throws -> String {
        guard let homebrew else { throw BrewError.homebrewMissing }
        if let why = refusal(update) { throw UpdateRefused(reason: why) }
        let job = BrewJob(token: update.token, action: .update, formula: update.tool == .formula, refusal: { nil })
        let env = Homebrew.fixedEnvironment.merging(Self.extraEnvironment) { _, ours in ours }
        func line(_ env: [String: String], _ arguments: [String]) -> String {
            (env.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" } + [homebrew.brew.path] + arguments).joined(separator: " ")
        }
        return line(env, job.fetch) + " && " + line(BrewQueue.applyEnvironment(env), job.apply)
    }

    /// The output line sent when Stop has to wait for an app that is being replaced.
    public static func finishingLine(for app: String) -> String { BrewQueue.finishingLine(app) }

    /// Why this app cannot be updated right now, or nil.
    public func whyNot(_ update: AppUpdate) -> String? {
        refusal(update) ?? (isRunning(update.path) ? Self.openLine(for: update.app) : nil)
    }

    /// What `whyNot` says of an app that is open, so a screen can tell this refusal from a failure.
    public static func openLine(for app: String) -> String { "\(app) is open. Quit it first, then update it." }

    private func refusal(_ update: AppUpdate) -> String? {
        if update.how != .brew { return "Homebrew does not manage this copy of \(update.app). Open it to update it." }
        if caskOnly, update.tool == .formula { return CaskOnly.toolLine }
        // `brew upgrade` on a tool that is not installed would install it.
        if update.tool == .formula {
            let short = String(update.token.split(separator: "/").last ?? "")
            guard CaskToken.isValid(update.token, allowTaps: true), homebrew?.installedFormulae().contains(short) == true else {
                return "Homebrew has no installed tool called \(update.token)."
            }
            return nil
        }
        // `brew upgrade` on a cask that is not installed would not be an update.
        guard CaskToken.isValid(update.token), homebrew?.installedCasks().contains(update.token) == true else {
            return "Homebrew has no installed app called \(update.token)."
        }
        return nil
    }

    private func environment(_ homebrew: Homebrew) -> [String: String] {
        homebrew.environment(base: baseEnvironment, askpass: askpass ? (try? Askpass.install(in: askpassDir))?.path : Askpass.never)
            .merging(Self.extraEnvironment) { _, ours in ours }
    }

    /// Why casks cannot be updated under `CaskOnly` now, or nil: see `CaskOnly.lockProblem`.
    public func lockProblem() -> String? {
        homebrew.flatMap { CaskOnly(homebrew: $0, systemRoot: systemRoot).lockProblem(environment: environment($0)) }
    }

    /// Events carry the update's `key`: the cask token, or `formula:` and the token. An app that is open is reported and left alone. Cancelling stops
    /// a download at once; an app that is already being replaced is finished first, and its last
    /// output line is then `finishingLine(for:)`.
    ///
    /// `containers`: each cask's declared `container type` in the catalog as it is now (`CaskTarget.containers`); with
    /// `caskOnly`, a cask without an entry is refused.
    public func update(
        _ updates: [AppUpdate], containers: [String: [String?]] = [:], events: @escaping @Sendable (InstallEvent) -> Void
    ) async throws {
        guard let homebrew else { throw BrewError.homebrewMissing }
        let env = environment(homebrew)

        // One cask can hold several apps; it is updated once, and all of them must be closed.
        var keys: [String] = []
        for u in updates where !keys.contains(u.key) { keys.append(u.key) }
        let jobs = keys.map { key in
            let apps = updates.filter { $0.key == key }
            let token = apps[0].token
            // A command-line tool has no app to read before and after: Homebrew's word is all there is.
            if let tool = apps[0].tool {
                return BrewJob(
                    token: token, name: apps[0].app, action: .update, formula: tool == .formula,
                    refusal: { refusal(apps[0]) })
            }
            let before = apps.map { AppBundle.read($0.path)?.versions }
            return BrewJob(
                token: token, name: apps[0].app, action: .update, declared: containers[token],
                refusal: { apps.lazy.compactMap { whyNot($0) }.first },
                outcome: { brewSaidDone in
                    let after = apps.map { AppBundle.read($0.path)?.versions }
                    // An app that is gone or unreadable was not updated, whatever brew said.
                    if let gone = zip(apps, after).first(where: { $0.1 == nil })?.0 {
                        return .init(ok: false, message: "\(gone.app) is no longer at \(gone.path). Look in Homebrew's Caskroom backup.")
                    }
                    guard after == before else { return .init(ok: true) }
                    let was = before[0]?.short ?? apps[0].installed
                    if brewSaidDone { return .init(ok: true, message: "Updated. \(apps[0].app) still calls itself version \(was).") }
                    // brew also reports success when it decides there is nothing to do.
                    return .init(ok: false, message: "Homebrew finished, but \(apps[0].app) is still version \(was).")
                })
        }
        try await BrewQueue(
            runner: BrewRunner(brew: homebrew.brew, environment: env, stopGrace: stopGrace),
            caskOnly: caskOnly ? CaskOnly(homebrew: homebrew, systemRoot: systemRoot) : nil
        ).run(jobs, events: events)
    }
}

public struct UpdateRefused: Error, Equatable, CustomStringConvertible {
    public var reason: String
    public var description: String { reason }
}
