import Foundation

/// Who made a Status chart rise: the apps whose share grew most in the seconds before a moment on the chart.
/// Kept in memory only, for as long as the chart shows (a little over a minute), and never written anywhere.
/// The idea is Raster's (github.com/izadoesdev/raster, MIT); no code is taken from it.
public struct SpikeHistory: Sendable {
    /// What a chart measures. Each reads one number per app from an app reading.
    public enum Measure: Sendable, CaseIterable {
        /// Share of the whole Mac, 0...1.
        case cpu
        /// Share of the GPU's time, 0...1.
        case gpu
        /// Bytes.
        case memory
        /// Bytes a second, down and up together.
        case network

        /// Smaller changes are noise and are never named: one point of CPU or GPU, 50 MB, 20 KB/s.
        var least: Double {
            switch self {
            case .cpu, .gpu: 0.01
            case .memory: 50_000_000
            case .network: 20_000
            }
        }
    }

    /// One app at a moment: how much it rose over the look-back, or (`rose` false) how much it used then.
    public struct Culprit: Sendable, Equatable {
        public var id: String
        public var name: String
        public var amount: Double
        public var rose: Bool
    }

    private struct App: Sendable {
        var name: String
        var cpu: Double
        var gpu: Double?
        var memory: Double
        var network: Double?
    }

    private struct Reading: Sendable {
        var at: Date
        var cores: Double
        var apps: [String: App]
        var gpuMeasured: Bool
        var networkMeasured: Bool

        func value(_ measure: Measure, _ id: String) -> Double? {
            guard let app = apps[id] else { return 0 }
            switch measure {
            case .cpu: return app.cpu / (cores * 100)
            case .gpu: return gpuMeasured ? app.gpu ?? 0 : nil
            case .memory: return app.memory
            case .network: return networkMeasured ? app.network ?? 0 : nil
            }
        }

        func measured(_ measure: Measure) -> Bool {
            switch measure {
            case .cpu, .memory: true
            case .gpu: gpuMeasured
            case .network: networkMeasured
            }
        }
    }

    private var readings: [Reading] = []
    /// How long readings are kept: the chart's minute and the look-back before its oldest point.
    public static let kept: TimeInterval = 75
    /// How far back a moment is compared: Raster's ten seconds.
    public static let lookBack: TimeInterval = 10

    public init() {}

    public var isEmpty: Bool { readings.isEmpty }

    /// Adds an app reading and forgets those older than `kept` before it.
    public mutating func add(_ sample: ActivitySample, cores: Int) {
        var apps: [String: App] = [:]
        // Two apps with one id (two tools of one name) count as one, as the CPU averages do.
        for app in sample.apps {
            let new = App(name: app.name, cpu: app.cpu, gpu: app.gpu, memory: Double(app.memoryBytes), network: app.network)
            guard let old = apps[app.id] else {
                apps[app.id] = new
                continue
            }
            apps[app.id] = App(
                name: old.name, cpu: old.cpu + new.cpu, gpu: Self.sum(old.gpu, new.gpu), memory: old.memory + new.memory,
                network: Self.sum(old.network, new.network))
        }
        readings.append(
            Reading(
                at: sample.takenAt, cores: Double(max(1, cores)), apps: apps, gpuMeasured: sample.gpuMeasured,
                networkMeasured: sample.networkMeasured))
        readings.removeAll { sample.takenAt.timeIntervalSince($0.at) > Self.kept }
    }

    private static func sum(_ a: Double?, _ b: Double?) -> Double? { a == nil && b == nil ? nil : (a ?? 0) + (b ?? 0) }

    /// The (at most) `limit` apps that rose most in the `lookBack` before `moment`, biggest first. When nothing rose by
    /// more than noise, the apps that used the most at that moment instead, with `rose` false; empty when none used
    /// more than noise either. Nil when there is no app reading near the moment, so nothing can be said.
    public func culprits(_ measure: Measure, at moment: Date, limit: Int = 2) -> [Culprit]? {
        // The reading that the moment shows: the last one taken by then, allowing a second for the chart's own clock.
        guard
            let endIndex = readings.lastIndex(where: { $0.at <= moment.addingTimeInterval(1) && $0.measured(measure) })
        else { return nil }
        let end = readings[endIndex]
        // Too old to say anything about this moment: app readings come every five seconds.
        guard moment.timeIntervalSince(end.at) <= 6 else { return nil }
        // A second of slack: readings five seconds apart drift a little later each time, and the one two back
        // must still count as ten seconds before.
        let start = readings[..<endIndex].first {
            end.at.timeIntervalSince($0.at) <= Self.lookBack + 1 && $0.measured(measure)
        }

        if let start {
            let ids = Set(start.apps.keys).union(end.apps.keys)
            let rises = ids.compactMap { id -> Culprit? in
                guard let now = end.value(measure, id), let then = start.value(measure, id) else { return nil }
                let change = now - then
                guard change >= measure.least else { return nil }
                return Culprit(id: id, name: name(id, end, start), amount: change, rose: true)
            }
            if !rises.isEmpty { return Array(rises.sorted(by: Self.order).prefix(limit)) }
        }
        let users = end.apps.keys.compactMap { id -> Culprit? in
            guard let value = end.value(measure, id), value >= measure.least else { return nil }
            return Culprit(id: id, name: name(id, end, nil), amount: value, rose: false)
        }
        return Array(users.sorted(by: Self.order).prefix(limit))
    }

    private func name(_ id: String, _ a: Reading, _ b: Reading?) -> String { a.apps[id]?.name ?? b?.apps[id]?.name ?? id }

    /// Biggest first; a tie goes by name so the line never flickers between two equal apps.
    private static func order(_ a: Culprit, _ b: Culprit) -> Bool {
        a.amount != b.amount ? a.amount > b.amount : a.name.localizedStandardCompare(b.name) == .orderedAscending
    }
}
