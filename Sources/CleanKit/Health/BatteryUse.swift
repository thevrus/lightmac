import Darwin
import Foundation

/// One process's energy so far, as macOS counts it (`proc_pid_rusage`, `ri_energy_nj`): a running total since the
/// process started, so two readings a minute apart catch every spike of a process alive at both. A process that starts
/// and ends between two readings is missed, so shares lean a little toward apps that stay open.
public struct EnergyReading: Sendable, Equatable {
    public var pid: Int32
    /// When the process started, in seconds since 1970: a reused process number is a new process.
    public var started: Double
    /// The app it counts under: its bundle, or the app macOS holds responsible for it (Terminal for a build run in it).
    /// Nil for macOS's own services, which are never named as using the battery.
    public var app: String?
    public var nanojoules: UInt64

    public init(pid: Int32, started: Double, app: String?, nanojoules: UInt64) {
        self.pid = pid
        self.started = started
        self.app = app
        self.nanojoules = nanojoules
    }
}

/// Which apps used the battery since it was unplugged. Kept in memory only, never written or sent, and started over
/// at each unplug. Shares are of what the apps used, not of the battery: the screen and macOS itself are not apps.
public struct BatteryUse: Sendable {
    public struct Share: Sendable, Equatable {
        public var app: String
        /// 0...1 of what all apps used.
        public var share: Double
    }

    /// Before this long, a share says more about the last minute than about the battery.
    public static let settles: TimeInterval = 10 * 60
    public let since: Date
    private var last: [Int32: (started: Double, nanojoules: UInt64)] = [:]
    private var lastAt: Date
    private var used: [String: Double] = [:]

    /// `baseline`: the readings at the moment of unplugging. Nothing before it counts.
    public init(since: Date, baseline: [EnergyReading]) {
        self.since = since
        lastAt = since
        for r in baseline { last[r.pid] = (r.started, r.nanojoules) }
    }

    public mutating func add(_ readings: [EnergyReading], at now: Date) {
        var next: [Int32: (started: Double, nanojoules: UInt64)] = [:]
        for r in readings {
            next[r.pid] = (r.started, r.nanojoules)
            let delta: UInt64
            if let was = last[r.pid], was.started == r.started {
                delta = r.nanojoules >= was.nanojoules ? r.nanojoules - was.nanojoules : 0
            } else if r.started >= lastAt.timeIntervalSince1970 {
                // Started since the last reading: all of its energy is new.
                delta = r.nanojoules
            } else {
                // Seen for the first time but older (a reading that failed before): from now on only.
                delta = 0
            }
            if delta > 0, let app = r.app { used[app, default: 0] += Double(delta) }
        }
        last = next
        lastAt = now
    }

    /// The `n` apps that used the most, largest first.
    public func top(_ n: Int) -> [Share] {
        let total = used.values.reduce(0, +)
        guard total > 0 else { return [] }
        return used.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(n)
            .map { Share(app: $0.key, share: $0.value / total) }
    }

    /// Long enough unplugged, and something was used.
    public func ready(at now: Date) -> Bool { now.timeIntervalSince(since) >= Self.settles && !top(1).isEmpty }
}

/// Reads every process this user can read. Root's processes fail without root and are left out: they are macOS's.
public enum EnergyCounters {
    /// `known`: the last reading, so an app's name is looked up once per process, not once a minute.
    public static func read(known: [EnergyReading] = []) -> [EnergyReading] {
        var names: [Int32: (started: Double, app: String?)] = [:]
        for r in known { names[r.pid] = (r.started, r.app) }
        var pids = [Int32](repeating: 0, count: 8192)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.size)))
        guard n > 0 else { return [] }
        var out: [EnergyReading] = []
        out.reserveCapacity(n)
        for pid in pids.prefix(min(n, pids.count)) where pid > 0 {
            guard let nj = energy(pid), let started = started(pid) else { continue }
            let name: String?
            if let seen = names[pid], seen.started == started { name = seen.app } else { name = app(pid) }
            out.append(EnergyReading(pid: pid, started: started, app: name, nanojoules: nj))
        }
        return out
    }

    static func energy(_ pid: Int32) -> UInt64? {
        var info = rusage_info_v6()
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
        }
        return r == 0 ? info.ri_energy_nj : nil
    }

    static func started(_ pid: Int32) -> Double? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000
    }

    /// The app a process counts under, as Activity groups it: its own bundle; else the AI agent it runs for (Claude
    /// Code in a terminal, and every build and search it starts), which macOS would charge to the terminal; else its
    /// responsible app's.
    static func app(_ pid: Int32) -> String? {
        if let bundle = LiveMacFacts.path(of: pid).flatMap(ProcessGroups.bundle(of:)) { return name(bundle) }
        if let agent = AgentProcesses.agent(of: pid, parent: parent(of:), path: LiveMacFacts.path(of:)) { return agent }
        let parent = ResponsiblePid.of(pid)
        if parent != pid, let bundle = LiveMacFacts.path(of: parent).flatMap(ProcessGroups.bundle(of:)) { return name(bundle) }
        return nil
    }

    static func parent(of pid: Int32) -> Int32? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return Int32(bitPattern: info.pbi_ppid)
    }

    private static func name(_ bundle: String) -> String { String((bundle as NSString).lastPathComponent.dropLast(4)) }
}

/// AI coding agents that run in a terminal, known by their program's name or install folder. Only native programs:
/// an agent started as `node something.js` shows as node and is left to its terminal, never guessed at.
public enum AgentProcesses {
    /// Install folders first: Claude Code's native build lives in `~/.local/share/claude/versions/<version>`, so the
    /// program's own name is a version number there.
    static let folders: [(String, String)] = [
        ("/.local/share/claude/versions/", "Claude Code"), ("/@anthropic-ai/claude-code/", "Claude Code"),
        ("/@openai/codex/", "Codex"),
    ]
    static let programs: [String: String] = [
        "claude": "Claude Code", "codex": "Codex", "gemini": "Gemini CLI", "opencode": "OpenCode",
        "cursor-agent": "Cursor Agent", "aider": "Aider", "goose": "Goose",
    ]
    /// Deep enough for an agent's shell, its build tool and the compiler under it; a loop in the table cannot hang.
    static let depth = 12

    /// The agent a program is, from its path. Nil for everything else.
    public static func agent(executable path: String) -> String? {
        if let hit = folders.first(where: { path.contains($0.0) }) { return hit.1 }
        return programs[(path as NSString).lastPathComponent.lowercased()]
    }

    /// The agent this process is, or runs for: itself or the nearest of its parents that is one. Stops at launchd.
    public static func agent(of pid: Int32, parent: (Int32) -> Int32?, path: (Int32) -> String?) -> String? {
        var current = pid
        for _ in 0..<depth {
            if let found = path(current).flatMap(agent(executable:)) { return found }
            guard let up = parent(current), up > 1, up != current else { return nil }
            current = up
        }
        return nil
    }
}

/// How long the battery stays above 80% of its original capacity at this Mac's own pace. Nil when that cannot be said
/// honestly: too new, too few cycles, already below 80%, or nothing to go on.
public enum BatteryRunway {
    public static func years(battery b: BatteryHealth, setup: Date?, now: Date = Date()) -> Double? {
        guard let health = b.healthPercent, health > 80, let cycles = b.cycles, cycles >= 50, let setup,
            b.verdict != .serviceRecommended
        else { return nil }
        let months = now.timeIntervalSince(setup) / (365.25 / 12 * 86_400)
        guard months >= 6 else { return nil }
        let pace = Double(cycles) / months
        // Over 30 cycles a month is a full charge a day and more: the setup date is newer than the battery (macOS was
        // erased and set up again), so the pace cannot be known.
        guard pace > 0, pace <= 30 else { return nil }
        let left: Double
        if health < 100 {
            // This battery's own wear per cycle so far.
            left = Double(health - 80) / (Double(100 - health) / Double(cycles))
        } else {
            left = Double((b.designCycles ?? 1000) - cycles)
        }
        guard left > 0 else { return nil }
        return left / pace / 12
    }

    /// "above 80% for about 4 more years". Nil when `years` is nil.
    public static func words(battery b: BatteryHealth, setup: Date?, now: Date = Date()) -> String? {
        guard let y = years(battery: b, setup: setup, now: now) else { return nil }
        if y >= 10 { return "above 80% for many more years" }
        if y < 1 {
            let m = max(1, Int((y * 12).rounded()))
            return "above 80% for about \(m) more \(m == 1 ? "month" : "months")"
        }
        let whole = Int(y.rounded())
        return "above 80% for about \(whole) more \(whole == 1 ? "year" : "years")"
    }
}
