import Foundation

// Anonymous usage counts, the basics only: how often the app opens and Scan, Clean, Undo, Uninstall and Install run,
// and roughly how much a scan finds and a clean frees. No screens, clicks or navigation. Never a path, a file or app name, a cask token, or anything the person keeps.
// Opt-in: nothing is sent until the person turns on "Share anonymous usage" in Settings. "No telemetry" is a
// promise LightMac makes, so the default stays off.
//
// The provider is swappable: PostHog today (`PostHogAnalytics.swift`); another service is one more type that
// conforms to `AnalyticsProvider`, picked in `Analytics.live()`. Nothing else in the app names a provider.

/// A value an event may carry: only small, closed facts, so no provider ever receives free text from the Mac.
enum AnalyticsValue: Sendable, Hashable {
    case text(String)
    case number(Int)
    case flag(Bool)

    /// What a provider SDK takes.
    var plain: Any {
        switch self {
        case .text(let s): s
        case .number(let n): n
        case .flag(let b): b
        }
    }
}

/// Where events go.
protocol AnalyticsProvider: Sendable {
    func send(_ event: String, _ properties: [String: AnalyticsValue])
    /// The person's switch. Off stops new events at once; a provider should hold none in a queue, so nothing
    /// waits to go after it (an event that failed offline may still be retried).
    func setEnabled(_ on: Bool)
}

/// Every event the app sends. A closed list, so what leaves the Mac is reviewable in one place.
enum AnalyticsEvent: Sendable, Equatable {
    case appOpened(atLogin: Bool)
    case scanFinished(foundBytes: UInt64)
    case cleanFinished(freedBytes: UInt64)
    case cleanUndone
    case appUninstalled
    case appsInstalled(count: Int)

    var name: String {
        switch self {
        case .appOpened: "app_opened"
        case .scanFinished: "scan_finished"
        case .cleanFinished: "clean_finished"
        case .cleanUndone: "clean_undone"
        case .appUninstalled: "app_uninstalled"
        case .appsInstalled: "apps_installed"
        }
    }

    var properties: [String: AnalyticsValue] {
        switch self {
        case .appOpened(let atLogin): ["at_login": .flag(atLogin)]
        case .scanFinished(let bytes): ["found": .text(Self.bucket(bytes))]
        case .cleanFinished(let bytes): ["freed": .text(Self.bucket(bytes))]
        case .cleanUndone, .appUninstalled: [:]
        case .appsInstalled(let count): ["count": .number(count)]
        }
    }

    /// Sizes go out rounded into a few ranges, never as exact bytes.
    static func bucket(_ bytes: UInt64) -> String {
        let mb: UInt64 = 1_000_000, gb = 1000 * mb
        switch bytes {
        case 0: return "0"
        case ..<(100 * mb): return "<100MB"
        case ..<gb: return "100MB-1GB"
        case ..<(5 * gb): return "1-5GB"
        case ..<(20 * gb): return "5-20GB"
        default: return "20GB+"
        }
    }
}

/// The app's one door to analytics: the provider plus the person's switch, read on every event.
struct Analytics: Sendable {
    static let enabledKey = "shareUsage"

    /// Nil when no service is configured: a `swift run` build, tests, demo runs, or a release built without a token.
    let provider: (any AnalyticsProvider)?
    private let enabled: @Sendable () -> Bool

    init(provider: (any AnalyticsProvider)?, enabled: @escaping @Sendable () -> Bool) {
        self.provider = provider
        self.enabled = enabled
    }

    static let off = Analytics(provider: nil, enabled: { false })

    /// Settings hides the switch when there is nothing to switch.
    var isAvailable: Bool { provider != nil }

    func track(_ event: AnalyticsEvent) {
        guard let provider, enabled() else { return }
        provider.send(event.name, event.properties)
    }

    /// The Settings switch moved.
    func setEnabled(_ on: Bool) { provider?.setEnabled(on) }

    /// Off until the person turns it on. Read from the standard defaults, which are safe from any thread.
    static func isOn(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: enabledKey)
    }

    /// The release build's provider. The token comes from the bundle's Info.plist (`make-release.sh` writes it),
    /// so `swift run`, tests and a release built without one send nothing.
    static func live() -> Analytics {
        #if canImport(PostHog)
            let bundle = Bundle.main
            if let token = bundle.object(forInfoDictionaryKey: "PostHogProjectToken") as? String, !token.isEmpty {
                let host = bundle.object(forInfoDictionaryKey: "PostHogHost") as? String
                return Analytics(provider: PostHogAnalytics(token: token, host: host, enabled: isOn()), enabled: { isOn() })
            }
        #endif
        return .off
    }
}
