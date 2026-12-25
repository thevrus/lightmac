import CleanKit
import Foundation

/// The privacy permissions macOS keeps for one app (Full Disk Access, Accessibility, Camera, Screen Recording and the
/// rest): `tccutil reset All <bundle ID>` takes them away when the app is uninstalled, so its rows do not stay behind in
/// System Settings. That needs no admin password and moves no file.
///
/// It runs right before the app moves to the Trash, never after: tccutil finds an app through LaunchServices, which
/// forgets a bundle the moment it is in the Trash (tested 2026-12-15, OSStatus -10814). A permission cannot be put
/// back, so Undo does not restore it; macOS asks again when the app wants it.
public struct PrivacyGrants: Sendable {
    public enum Outcome: Sendable, Equatable {
        case reset
        /// Not tried, with the reason.
        case kept(String)
        /// tccutil ran and said no.
        case failed
        /// tccutil did not answer in time, or could not start: nobody knows whether anything was removed.
        case timedOut
    }

    static let tccutil = "/usr/bin/tccutil"
    static let anotherCopy = "another copy of the app stays"
    static let running = "the app is open"
    static let nothingHeld = "it has no privacy permissions"

    let runner: CommandRunner
    /// Where LaunchServices knows an app with this bundle ID (`UninstallEnvironment.registered`).
    let registered: @Sendable (String) -> [String]
    /// Every running process's executable path (`UninstallEnvironment.runningPaths`). An open app is refused at the move,
    /// and would stay without its permissions.
    let running: @Sendable () -> [String]
    /// This app's own bundle ID: LightMac never resets its own permissions.
    let own: String?

    public init(
        runner: CommandRunner, registered: @escaping @Sendable (String) -> [String],
        running: @escaping @Sendable () -> [String] = { [] }, own: String? = Bundle.main.bundleIdentifier
    ) {
        self.runner = runner
        self.registered = registered
        self.running = running
        self.own = own
    }

    /// Runs nothing: every app reads as holding no permission, so none is reset or promised.
    public static let none = PrivacyGrants(
        runner: CommandRunner { _, _ in CommandResult(status: 1, output: "") }, registered: { _ in [] }, own: nil)

    public static func live(_ env: UninstallEnvironment) -> PrivacyGrants {
        PrivacyGrants(runner: .live, registered: env.registered, running: env.runningPaths)
    }

    /// A plain reverse-DNS ID that cannot read as a flag, and not one of Apple's.
    static func isResettable(_ id: String) -> Bool {
        id.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9.\-_]{0,254}/) != nil && !id.lowercased().hasPrefix("com.apple.")
    }

    /// Why this app's permissions stay, or nil when they may be reset. A copy elsewhere shares the bundle ID, and
    /// tccutil cannot tell copies apart: resetting would take that copy's permissions too. An open app is refused
    /// here too, so the question and the reset agree: the move refuses an open app, and it would stay without its
    /// permissions if they were already taken.
    public func refusal(_ app: InstalledApp) -> String? {
        let id = app.bundleID
        guard Self.isResettable(id) else { return "not an app LightMac resets" }
        if let own, own.caseInsensitiveCompare(id) == .orderedSame { return "LightMac itself" }
        guard !app.path.contains("/.Trash/") else { return "the app is in the Trash already" }
        let target = Self.real(app.path)
        let inside = target + "/"
        if running().contains(where: { $0.hasPrefix(inside) || Self.real($0).hasPrefix(inside) }) { return Self.running }
        let others = registered(id).filter { copy in
            !copy.contains("/.Trash/") && !copy.contains("/.Trashes/") && Paths.exists(copy) && Self.real(copy) != target
        }
        guard others.isEmpty else { return Self.anotherCopy }
        return holdsAny(id) ? nil : Self.nothingHeld
    }

    /// Whether macOS keeps any privacy decision for the bundle ID: `tccutil list -b` reads it without Full Disk Access and
    /// exits 1 when there is none. A macOS without `list` (usage error, 64) or a failed run is not known to hold
    /// nothing, so the reset is still tried.
    func holdsAny(_ id: String) -> Bool {
        // Two seconds: this only decides whether the question promises a reset, and it may run for every ticked app.
        guard let result = runner.run([Self.tccutil, "list", "-b", id], 2) else { return true }
        return result.status != 1
    }

    /// Resets every permission of the app. Call it right before the app moves, after the plan's own checks. The move can
    /// still refuse the app (changed, the Trash said no); the caller says when an app stayed after its reset.
    public func reset(_ app: InstalledApp) -> Outcome {
        if let why = refusal(app) { return .kept(why) }
        guard let result = runner.run([Self.tccutil, "reset", "All", app.bundleID], 10) else { return .timedOut }
        return result.status == 0 ? .reset : .failed
    }

    private static func real(_ path: String) -> String { URL(fileURLWithPath: path).resolvingSymlinksInPath().path }
}
