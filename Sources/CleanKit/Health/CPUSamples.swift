import Darwin
import Foundation

/// Cumulative CPU ticks from `host_statistics(HOST_CPU_LOAD_INFO)`.
public struct CPUTicks: Sendable, Equatable {
    public var user, system, idle, nice: UInt64
    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        (self.user, self.system, self.idle, self.nice) = (user, system, idle, nice)
    }

    /// Busy share (0...1) between two readings; nil if no time passed.
    public static func usage(from a: CPUTicks, to b: CPUTicks) -> Double? {
        let busy = (b.user &- a.user) &+ (b.system &- a.system) &+ (b.nice &- a.nice)
        let total = busy &+ (b.idle &- a.idle)
        guard b.user >= a.user, b.system >= a.system, b.idle >= a.idle, b.nice >= a.nice, total > 0 else { return nil }
        return Double(busy) / Double(total)
    }

    public static func read() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard r == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks
        return CPUTicks(
            user: UInt64(t.0), system: UInt64(t.1), idle: UInt64(t.2), nice: UInt64(t.3))
    }
}

/// A small rolling store of CPU samples the app records: at most one per 5 minutes, kept 24 hours.
/// `clm` only reads it; nothing here runs in the background.
public struct CPUSampleStore: Sendable {
    public struct Sample: Codable, Sendable, Equatable {
        public var t: Date
        public var usage: Double
    }
    public static let minInterval: TimeInterval = 300
    public static let window: TimeInterval = 86_400
    public var url: URL

    public init(url: URL) { self.url = url }

    /// `~/Library/Application Support/clmfm/cpu-samples.json` under `Paths.home`.
    public static var standard: CPUSampleStore {
        CPUSampleStore(url: URL(fileURLWithPath: Paths.supportFolder + "/cpu-samples.json"))
    }

    public func load() -> [Sample] {
        guard let d = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Sample].self, from: d)) ?? []
    }

    /// Adds a sample unless the last one is under 5 minutes old; drops samples older than 24 h.
    /// Returns whether it was kept.
    @discardableResult
    public func record(_ usage: Double, at now: Date = Date()) throws -> Bool {
        var s = load().filter { now.timeIntervalSince($0.t) < Self.window && $0.t <= now }
        if let last = s.last, now.timeIntervalSince(last.t) < Self.minInterval { return false }
        s.append(Sample(t: now, usage: min(1, max(0, usage))))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(s).write(to: url, options: .atomic)
        return true
    }

    public func average(now: Date = Date()) -> (value: Double?, samples: Int) {
        let s = load().filter { now.timeIntervalSince($0.t) < Self.window && $0.t <= now }
        return (s.isEmpty ? nil : s.reduce(0) { $0 + $1.usage } / Double(s.count), s.count)
    }
}
