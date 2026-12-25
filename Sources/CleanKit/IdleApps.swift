// Apps left open but not used lately. Logic ported from Spare (github.com/coreyhaines31/spare,
// Sources/SpareCore/IdleApps.swift at 241d755), MIT License, Copyright (c) 2026 Corey Haines. See NOTICE.
// Unlike Spare, nothing is saved: the log lives in memory for as long as LightMac runs.
import Foundation

/// When each app was last the frontmost one, as LightMac saw it. Pure: the caller passes every time.
public struct AppUseLog: Sendable, Equatable {
    /// When LightMac started watching. Time before it never counts as unused.
    public let watchingSince: Date
    /// The app in front now (its bundle path), never unused.
    public private(set) var frontmost: String?
    private var lastUsed: [String: Date] = [:]
    /// Times nobody could use the Mac (asleep, another user's session). They never count as unused.
    private var away: [(from: Date, to: Date)] = []

    public init(watchingSince: Date, frontmost: String? = nil) {
        self.watchingSince = watchingSince
        self.frontmost = frontmost
        if let frontmost { lastUsed[frontmost] = watchingSince }
    }

    /// An app came to the front. The one it replaced was in use until now.
    public mutating func activated(_ path: String, at date: Date) {
        if let frontmost { lastUsed[frontmost] = date }
        lastUsed[path] = date
        frontmost = path
    }

    /// The Mac slept, or the person switched to another user, from `from` to `to`: that time is skipped for every app.
    public mutating func skip(from: Date, to: Date) {
        guard to > from else { return }
        away.append((from, to))
    }

    /// How long the app has gone without being in front, less the time the Mac was away. Clamped to when watching
    /// started and to the app's launch, so the estimate errs short. The frontmost app is never unused.
    public func unused(_ path: String, launched: Date?, now: Date) -> TimeInterval {
        guard path != frontmost else { return 0 }
        let since = max(lastUsed[path] ?? watchingSince, watchingSince, launched ?? .distantPast)
        let skipped = away.reduce(0.0) { sum, gap in sum + max(0, min(gap.to, now).timeIntervalSince(max(gap.from, since))) }
        return max(0, now.timeIntervalSince(since) - skipped)
    }

    public static func == (a: AppUseLog, b: AppUseLog) -> Bool {
        a.watchingSince == b.watchingSince && a.frontmost == b.frontmost && a.lastUsed == b.lastUsed
            && a.away.map(\.from) == b.away.map(\.from) && a.away.map(\.to) == b.away.map(\.to)
    }
}

public enum IdleApps {
    /// Two hours, as Spare's command line uses.
    public static let threshold: TimeInterval = 2 * 3600
    /// An app using less memory than this is left off: quitting it frees little. Spare's cut-off.
    public static let smallMemory: UInt64 = 300 * 1_048_576
    /// Busy in the background (music playing, a call, an export): an average of 2% of one core or more over the last
    /// minute of readings. An app at rest sits well under 1%.
    public static let busyCPU: Double = 2
    public static let busyWindow: TimeInterval = 60

    public static func find(
        _ open: [(path: String, launched: Date?)], log: AppUseLog, now: Date, threshold: TimeInterval = threshold
    ) -> [(path: String, unused: TimeInterval)] {
        open.compactMap { app in
            let time = log.unused(app.path, launched: app.launched, now: now)
            return time >= threshold ? (app.path, time) : nil
        }
        .sorted { $0.unused > $1.unused }
    }

    public static func describe(_ time: TimeInterval) -> String {
        let hours = Int(time / 3600)
        if hours >= 48 { return "Not used in \(hours / 24) days" }
        if hours >= 1 { return "Not used in \(hours) h" }
        return "Not used in \(max(1, Int(time / 60))) min"
    }
}

/// Each app's CPU over the last minute of Activity's readings, to tell an app at rest from one busy in the background.
public struct RecentCPU: Sendable, Equatable {
    /// Per reading: when, and each app's CPU (percent of one core) by its id.
    private var readings: [Reading] = []
    private struct Reading: Sendable, Equatable {
        var at: Date
        var cpu: [String: Double]
    }

    public init() {}

    /// Adds a reading and forgets those older than `IdleApps.busyWindow` before it.
    public mutating func add(_ cpu: [String: Double], at: Date) {
        readings.append(Reading(at: at, cpu: cpu))
        readings.removeAll { at.timeIntervalSince($0.at) > IdleApps.busyWindow }
    }

    /// The app's average over the readings kept; an app missing from one counts 0 there.
    public func average(_ id: String) -> Double {
        guard !readings.isEmpty else { return 0 }
        return readings.reduce(0) { $0 + ($1.cpu[id] ?? 0) } / Double(readings.count)
    }

    /// Readings needed before an app may count as not busy: one reading is a single second of CPU, too little to
    /// tell a call or an export from rest.
    public static let enough = 3

    /// Busy until there are `enough` readings, then when the average is at or over `IdleApps.busyCPU`.
    public func busy(_ id: String) -> Bool { readings.count < Self.enough || average(id) >= IdleApps.busyCPU }
}
