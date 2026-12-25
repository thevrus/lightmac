// After a clean: the one open app whose quitting would let the most more go.
import AppKit
import Foundation

public struct QuitHint: Codable, Sendable, Equatable {
    public var app: String
    public var bytes: UInt64

    /// Less than this is not worth a line.
    public static let minBytes: UInt64 = 100_000_000

    /// Process names a rule may list that many apps share: quitting the one named would not free the cache.
    static let shared: Set<String> = ["Electron"]

    /// The app that, quit, would free the most more in a clean up to `maxTier`, if that is at least `minBytes`. Only
    /// items kept for that app alone count, only while it runs as an app in the Dock (`apps`, by process name), never a
    /// project's dependency folder (their own rule decides), never what Clean cannot take, and never above `idle`: the
    /// hint never names more than one click may take. `taken` is what the clean moved. Nil otherwise.
    public static func best(_ items: [Item], maxTier: Tier, apps: [String: String], taken: Set<String> = []) -> QuitHint? {
        var sums: [String: UInt64] = [:]
        for item in items where item.tier == .hot {
            guard let hold = item.appHold, hold.tier.goes(upTo: maxTier), !shared.contains(hold.app), let name = apps[hold.app],
                !OldProjects.governs(item), !item.reasons.contains(KeepSafe.perUserTempReason), !Paths.inPerUserTemp(item.path),
                !taken.contains(where: { item.path == $0 || item.path.hasPrefix($0 + "/") })
            else { continue }
            sums[name, default: 0] += item.bytes
        }
        guard let most = sums.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }), most.value >= minBytes
        else { return nil }
        return QuitHint(app: most.key, bytes: most.value)
    }

    /// Regular apps running now (those in the Dock), by the process name `proc_name` gives (at most 32 characters of the
    /// executable's name), to the name the Mac shows. Daemons and helpers are not in it.
    public static func regularApps() -> [String: String] {
        var out: [String: String] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let exec = app.executableURL?.lastPathComponent, let name = app.localizedName else { continue }
            out[String(exec.prefix(32)), default: name] = name
        }
        return out
    }

    public var line: String { "Quit \(app) to free \(bytes.bytesText) more." }
}
