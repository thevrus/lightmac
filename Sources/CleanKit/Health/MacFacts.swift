// Live facts about this Mac that Ask can answer from: what runs now, the battery, the apps, memory.
// Plain values and the one protocol that reads them. The live reader is in
// Health/LiveMacFacts.swift; tests pass a fake. Every value may be missing, and a missing value is
// said as missing, never guessed.
import Foundation

public struct ProcessRow: Codable, Sendable, Equatable {
    public var name: String
    public var processes: Int
    /// CPU in percent of one core, summed over the processes (can pass 100 on several cores).
    public var cpu: Double
    /// Memory as Activity Monitor's Memory column counts it.
    public var memoryBytes: UInt64
    /// Activity Monitor's Energy Impact, summed. Nil when the sample had no energy column.
    public var energy: Double?

    public init(name: String, processes: Int = 1, cpu: Double, memoryBytes: UInt64, energy: Double?) {
        self.name = name
        self.processes = processes
        self.cpu = cpu
        self.memoryBytes = memoryBytes
        self.energy = energy
    }
}

/// Every running process, grouped per app, measured over a short window so the numbers are steady.
public struct ProcessFacts: Codable, Sendable, Equatable {
    public var takenAt: Date
    public var seconds: Double
    /// Share of all cores busy (0...1) over the window, when known.
    public var cpuBusy: Double?
    public var processCount: Int
    public var rows: [ProcessRow]

    public init(takenAt: Date, seconds: Double, cpuBusy: Double?, processCount: Int, rows: [ProcessRow]) {
        self.takenAt = takenAt
        self.seconds = seconds
        self.cpuBusy = cpuBusy
        self.processCount = processCount
        self.rows = rows
    }

    public func top(cpu n: Int) -> [ProcessRow] { Array(rows.sorted { $0.cpu > $1.cpu }.prefix(n)) }
    public func top(memory n: Int) -> [ProcessRow] { Array(rows.sorted { $0.memoryBytes > $1.memoryBytes }.prefix(n)) }
    public func top(energy n: Int) -> [ProcessRow] {
        Array(rows.filter { $0.energy != nil }.sorted { ($0.energy ?? 0) > ($1.energy ?? 0) }.prefix(n))
    }
}

public struct SleepBlocker: Codable, Sendable, Equatable {
    public var process: String
    public var what: String
    public var reason: String?
    /// The process it acts for ("caffeinate for T3 Code"), when macOS says.
    public var onBehalfOf: String?
    /// The app someone can quit to let the Mac sleep: the bundle the process (or the one it acts for) runs from. Nil
    /// for system services and command-line tools, which nobody should be asked to quit.
    public var app: String?
    /// LightMac itself holds it: the user turned on Keep Awake.
    public var isSelf: Bool

    public init(
        process: String, what: String, reason: String? = nil, onBehalfOf: String? = nil, app: String? = nil, isSelf: Bool = false
    ) {
        self.process = process
        self.what = what
        self.reason = reason
        self.onBehalfOf = onBehalfOf
        self.app = app
        self.isSelf = isSelf
    }

    enum CodingKeys: String, CodingKey { case process, what, reason, onBehalfOf, app, isSelf }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        process = try c.decode(String.self, forKey: .process)
        what = try c.decode(String.self, forKey: .what)
        reason = try c.decodeIfPresent(String.self, forKey: .reason)
        onBehalfOf = try c.decodeIfPresent(String.self, forKey: .onBehalfOf)
        app = try c.decodeIfPresent(String.self, forKey: .app)
        isSelf = try c.decodeIfPresent(Bool.self, forKey: .isSelf) ?? false
    }
}

public enum TimeRemaining: Codable, Sendable, Equatable {
    case minutes(Int)
    /// macOS is still estimating (just unplugged).
    case calculating
    /// On power: no time limit.
    case onPower
}

public struct PowerFacts: Codable, Sendable, Equatable {
    public var takenAt: Date
    public var battery: BatteryHealth?
    public var timeRemaining: TimeRemaining?
    /// Nil when they could not be read; empty when nothing keeps the Mac awake.
    public var blockers: [SleepBlocker]?

    public init(takenAt: Date, battery: BatteryHealth?, timeRemaining: TimeRemaining?, blockers: [SleepBlocker]?) {
        self.takenAt = takenAt
        self.battery = battery
        self.timeRemaining = timeRemaining
        self.blockers = blockers
    }
}

/// When an app was last used: the newest of Spotlight, its own files and Screen Time (`AppLastUse`). There is
/// no "never opened": no record has a value that means it, and a missing date may only mean it was not recorded.
public enum LastUsed: Codable, Sendable, Equatable {
    case date(Date)
    /// No record of when it was last used (Spotlight off or still indexing, nothing saved). Not "old".
    case unknown
}

public struct AppFact: Codable, Sendable, Equatable {
    public var name: String
    public var bytes: UInt64?
    public var lastUsed: LastUsed
    /// Running at the time of the read: never called unused, whatever its date.
    public var running: Bool

    public init(name: String, bytes: UInt64?, lastUsed: LastUsed, running: Bool = false) {
        self.name = name
        self.bytes = bytes
        self.lastUsed = lastUsed
        self.running = running
    }
}

public struct AppFacts: Codable, Sendable, Equatable {
    public var takenAt: Date
    public var apps: [AppFact]

    public init(takenAt: Date, apps: [AppFact]) {
        self.takenAt = takenAt
        self.apps = apps
    }

    /// False when no record dated any of the apps: last-used dates cannot be told then.
    public var anyDated: Bool { apps.contains { $0.lastUsed != .unknown } }
}

public struct SystemFacts: Codable, Sendable, Equatable {
    public var takenAt: Date
    public var memoryTotal: UInt64?
    /// As Activity Monitor's "Memory Used": app memory, wired and compressed.
    public var memoryUsed: UInt64?
    public var compressed: UInt64?
    public var swapUsed: UInt64?
    public var pressure: MemoryPressure?
    /// Share of all cores busy (0...1), over half a second.
    public var cpuBusy: Double?
    public var load1: Double?
    public var cores: Int?
    public var heat: Heat?
    public var uptime: TimeInterval?
    public var diskFree: UInt64?
    public var diskTotal: UInt64?

    public init(takenAt: Date) { self.takenAt = takenAt }
}

/// Reads live facts. Each read is read-only: no root, no network, nothing written. The app and
/// `clm` use `LiveMacFacts`; tests use a fake.
public protocol MacFactsProvider: Sendable {
    func processes() async -> ProcessFacts?
    func power() async -> PowerFacts
    func apps() async -> AppFacts?
    func systemState() async -> SystemFacts
}
