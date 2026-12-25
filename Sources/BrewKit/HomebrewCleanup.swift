import Foundation

/// Homebrew's own cleanup of old versions and downloads older than 30 days, behind a preview and a question. It deletes
/// for good (no Trash), so it is never part of one-click Clean. `brew cleanup` is Homebrew's documented command.
public struct HomebrewCleanup: Sendable {
    /// The preview: the same command with `-n`, which only lists.
    public static let previewArguments = ["cleanup", "-n", "--prune=30"]
    public static let runArguments = ["cleanup", "--prune=30"]

    /// Nil: no Homebrew on this Mac.
    public var brew: (any BrewServicesBrew)?

    public init(brew: (any BrewServicesBrew)?) { self.brew = brew }

    /// The Homebrew on this Mac, looked up now, with no password helper.
    public static func live(base: [String: String] = ProcessInfo.processInfo.environment) -> HomebrewCleanup {
        HomebrewCleanup(
            brew: Homebrew.locate().map {
                BrewRunner(brew: $0.brew, environment: BrewServicesControl.environment(homebrew: $0, base: base))
            })
    }

    /// What the cleanup would free, as brew rounds it. Nil when Homebrew is missing or the preview failed.
    public func preview() async -> UInt64? {
        guard let brew, let r = try? await brew.capture(Self.previewArguments), r.status == 0 else { return nil }
        return HomebrewUpkeep.parseCleanup(r.output)
    }

    /// Runs `brew cleanup --prune=30`. True when brew finished without an error.
    public func run() async -> Bool {
        guard let brew, let status = try? await brew.run(Self.runArguments, onLine: { _ in }) else { return false }
        return status == 0
    }
}
