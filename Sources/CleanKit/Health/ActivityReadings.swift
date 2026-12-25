// What each app uses right now, for the Activity screen: CPU, memory, energy and threads from `top`, network per
// process from `nettop`, GPU per process from the registry (GPUClients.swift). Read-only: no root, no admin prompt,
// no network of its own (`nettop` only reads the Mac's own counters). Nothing runs unless asked: the screen asks while
// it is open, and `reset()` forgets the last readings when it closes.
import Foundation

public struct ActivityProcess: Sendable, Equatable, Identifiable {
    public var pid: Int32
    /// The executable's file name, or what `top` calls it.
    public var name: String
    /// The app it counts under ("Google Chrome" for "Google Chrome Helper (Renderer)").
    public var app: String
    public var cpu: Double
    public var memoryBytes: UInt64
    /// Activity Monitor's Energy Impact.
    public var energy: Double?
    public var threads: Int?
    /// Bytes per second since the last reading; nil until there are two.
    public var downPerSecond: Double?
    public var upPerSecond: Double?
    /// Share of the GPU's time (0...1) since the last reading; nil when not known.
    public var gpu: Double?
    /// The executable's full path, when macOS gives it.
    public var path: String?
    public var id: Int32 { pid }

    public init(
        pid: Int32, name: String, app: String, cpu: Double, memoryBytes: UInt64, energy: Double? = nil, threads: Int? = nil,
        downPerSecond: Double? = nil, upPerSecond: Double? = nil, gpu: Double? = nil, path: String? = nil
    ) {
        self.pid = pid
        self.path = path
        self.name = name
        self.app = app
        self.cpu = cpu
        self.memoryBytes = memoryBytes
        self.energy = energy
        self.threads = threads
        self.downPerSecond = downPerSecond
        self.upPerSecond = upPerSecond
        self.gpu = gpu
    }
}

/// An app with its helpers, or a process that belongs to no app. Every number is the sum over its processes.
public struct ActivityApp: Sendable, Equatable, Identifiable {
    public var name: String
    public var bundle: String?
    public var pids: [Int32]
    public var cpu: Double
    public var memoryBytes: UInt64
    public var energy: Double?
    public var threads: Int?
    public var downPerSecond: Double?
    public var upPerSecond: Double?
    public var gpu: Double?
    /// The executable of a process that stands alone (no bundle), when macOS gives it.
    public var path: String?
    public var id: String { bundle ?? name }

    public init(
        name: String, bundle: String?, pids: [Int32], cpu: Double, memoryBytes: UInt64, energy: Double? = nil, threads: Int? = nil,
        downPerSecond: Double? = nil, upPerSecond: Double? = nil, gpu: Double? = nil, path: String? = nil
    ) {
        self.name = name
        self.path = path
        self.bundle = bundle
        self.pids = pids
        self.cpu = cpu
        self.memoryBytes = memoryBytes
        self.energy = energy
        self.threads = threads
        self.downPerSecond = downPerSecond
        self.upPerSecond = upPerSecond
        self.gpu = gpu
    }

    public var network: Double? {
        guard downPerSecond != nil || upPerSecond != nil else { return nil }
        return (downPerSecond ?? 0) + (upPerSecond ?? 0)
    }

    /// Set on the Status table's one row that gathers macOS's loose processes (see `StatusRows`).
    public var isMacOSGroup = false

    /// Part of macOS, decided by where it runs from, never by lacking an app: a bundle among macOS's own parts (Finder,
    /// Dock), or a process whose executable sits where only macOS installs (`SystemProcesses.isShipped`). Apps that
    /// come with the Mac (Notes, Safari) are apps; `node` or an agent in /opt is not macOS. With no path to check (the
    /// kernel, a few root processes), only a name macOS ships counts.
    public var isMacOS: Bool {
        if isMacOSGroup { return true }
        if let bundle { return bundle.hasPrefix("/System/Library/") }
        if pids.contains(0) { return true }
        guard let path else { return SystemProcesses.isSystem(name: name) }
        return SystemProcesses.isShipped(path)
    }

    /// What this part of macOS does, in one line: only for a process macOS ships (see `SystemProcesses`). A bundled
    /// part (loginwindow, XProtect) passes the same path rule with its bundle's path.
    public var macOSSummary: String? {
        if let bundle { return SystemProcesses.entry(name: name, path: bundle)?.summary }
        return SystemProcesses.entry(name: name, path: path, pid: pids.contains(0) ? 0 : nil)?.summary
    }
}

public struct ActivitySample: Sendable, Equatable {
    public var takenAt: Date
    public var apps: [ActivityApp]
    public var processes: [ActivityProcess]
    /// The network numbers cover the time since the last reading; false on the first.
    public var networkMeasured: Bool
    /// The GPU numbers cover the time since the last reading; false on the first, or when macOS does not say.
    public var gpuMeasured: Bool

    public init(takenAt: Date, apps: [ActivityApp], processes: [ActivityProcess], networkMeasured: Bool, gpuMeasured: Bool) {
        self.takenAt = takenAt
        self.apps = apps
        self.processes = processes
        self.networkMeasured = networkMeasured
        self.gpuMeasured = gpuMeasured
    }
}

public struct Traffic: Sendable, Equatable {
    public var down: UInt64
    public var up: UInt64
    public init(down: UInt64, up: UInt64) {
        self.down = down
        self.up = up
    }
}

public enum NettopParser {
    /// `nettop -L 1 -P -x -J bytes_in,bytes_out`: a header line, then "name.pid,in,out," per process. A name may hold
    /// dots; the number after the last one is the process. Lines that cannot be read are skipped.
    public static func parse(_ text: String) -> [Int32: Traffic] {
        var out: [Int32: Traffic] = [:]
        for line in text.split(separator: "\n") {
            let fields = line.split(separator: ",", omittingEmptySubsequences: false)
            guard fields.count >= 3, let dot = fields[0].lastIndex(of: "."), let pid = Int32(fields[0][fields[0].index(after: dot)...]),
                let down = UInt64(fields[1].trimmingCharacters(in: .whitespaces)),
                let up = UInt64(fields[2].trimmingCharacters(in: .whitespaces))
            else { continue }
            let was = out[pid] ?? Traffic(down: 0, up: 0)
            out[pid] = Traffic(down: was.down + down, up: was.up + up)
        }
        return out
    }

    /// Bytes per second between two readings. A process missing from the first, or whose counters went back (a new
    /// process with a reused number), has no rate.
    public static func rates(from a: [Int32: Traffic], to b: [Int32: Traffic], seconds: Double) -> [Int32: (down: Double, up: Double)] {
        guard seconds > 0 else { return [:] }
        var out: [Int32: (down: Double, up: Double)] = [:]
        for (pid, now) in b {
            guard let was = a[pid], now.down >= was.down, now.up >= was.up else { continue }
            out[pid] = (Double(now.down - was.down) / seconds, Double(now.up - was.up) / seconds)
        }
        return out
    }
}

public enum ActivityGroups {
    /// Our own samplers: they would show up as using the CPU only because the screen is open.
    static let samplers: Set<String> = ["top", "nettop"]

    /// Turns `top`'s rows into processes and apps. A process inside an app's bundle counts under that app (its
    /// helpers too, see `ProcessGroups.bundle`); one outside any bundle counts under the app macOS holds responsible
    /// for it, when that app has a bundle; otherwise it stands alone. Apps come out in `top`'s order.
    public static func group(
        _ rows: [TopRow], network: [Int32: (down: Double, up: Double)]?, gpu: [Int32: Double]?, path: (Int32) -> String?,
        responsible: (Int32) -> Int32
    ) -> (apps: [ActivityApp], processes: [ActivityProcess]) {
        var processes: [ActivityProcess] = []
        var apps: [String: ActivityApp] = [:]
        var order: [String] = []
        for row in rows where !samplers.contains(row.command) {
            let own = path(row.pid)
            var bundle = own.flatMap(ProcessGroups.bundle(of:))
            if bundle == nil {
                let parent = responsible(row.pid)
                if parent != row.pid { bundle = path(parent).flatMap(ProcessGroups.bundle(of:)) }
            }
            let file = own.flatMap { $0.split(separator: "/").last.map(String.init) } ?? row.command
            let appName = bundle.map { String(($0 as NSString).lastPathComponent.dropLast(4)) } ?? file
            let rate = network?[row.pid]
            let p = ActivityProcess(
                pid: row.pid, name: file, app: appName, cpu: row.cpu, memoryBytes: row.memoryBytes, energy: row.power, threads: row.threads,
                downPerSecond: network.map { _ in rate?.down ?? 0 }, upPerSecond: network.map { _ in rate?.up ?? 0 },
                gpu: gpu.map { min(1, $0[row.pid] ?? 0) }, path: own)
            processes.append(p)
            let key = bundle ?? "process:" + file
            if var a = apps[key] {
                a.pids.append(p.pid)
                a.cpu += p.cpu
                a.memoryBytes += p.memoryBytes
                a.energy = sum(a.energy, p.energy)
                a.threads = sum(a.threads, p.threads)
                a.downPerSecond = sum(a.downPerSecond, p.downPerSecond)
                a.upPerSecond = sum(a.upPerSecond, p.upPerSecond)
                a.gpu = sum(a.gpu, p.gpu).map { min(1, $0) }
                // Same name from two places: no one path speaks for all, so none is named.
                if a.path != own { a.path = nil }
                apps[key] = a
            } else {
                apps[key] = ActivityApp(
                    name: appName, bundle: bundle, pids: [p.pid], cpu: p.cpu, memoryBytes: p.memoryBytes, energy: p.energy,
                    threads: p.threads, downPerSecond: p.downPerSecond, upPerSecond: p.upPerSecond, gpu: p.gpu,
                    path: bundle == nil ? own : nil)
                order.append(key)
            }
        }
        return (order.compactMap { apps[$0] }, processes)
    }

    private static func sum<T: AdditiveArithmetic>(_ a: T?, _ b: T?) -> T? {
        guard a != nil || b != nil else { return nil }
        return (a ?? .zero) + (b ?? .zero)
    }
}

/// Takes readings while the Activity screen is open, and keeps the last network and GPU counters for the next one.
public final class ActivitySampler: @unchecked Sendable {
    private let runner: CommandRunner
    private let lock = NSLock()
    private var traffic: (at: Date, bytes: [Int32: Traffic])?
    private var gpu = GPUClients.Usage()
    /// Bumped by `reset()`. A reading that started before a reset is dropped, so old counters never come back.
    private var epoch = 0

    public init(runner: CommandRunner = .live) { self.runner = runner }

    /// Two samples a second apart; the second covers that second.
    static let topArguments = ["/usr/bin/top", "-l", "2", "-s", "1", "-stats", "pid,cpu,mem,power,th,command"]
    /// One reading of every process's byte counters. `nettop` takes about five seconds for it.
    static let nettopArguments = ["/usr/bin/nettop", "-L", "1", "-P", "-x", "-J", "bytes_in,bytes_out"]

    /// Blocks for about five seconds: call it off the main thread. Nil when `top` gives nothing, or when `reset()` came
    /// while it ran. Without `network` it skips `nettop` and takes about two seconds: Ask reads it that way, since one
    /// reading has no network rate to give anyway.
    public func sample(network: Bool = true, now: () -> Date = Date.init) -> ActivitySample? {
        let runner = runner
        let started = lock.withLock { epoch }
        let counted = Locked<String?>(nil)
        let waiting = DispatchGroup()
        if network {
            DispatchQueue.global(qos: .utility).async(group: waiting) {
                counted.set(runner.run(Self.nettopArguments, 10).flatMap { $0.status == 0 ? $0.output : nil })
            }
        }
        let top = runner.run(Self.topArguments, 8)
        waiting.wait()
        guard let top, top.status == 0 else { return nil }
        let rows = TopParser.parse(top.output).rows
        guard !rows.isEmpty else { return nil }
        let at = now()

        return lock.withLock { () -> ActivitySample? in
            guard epoch == started else { return nil }
            var rates: [Int32: (down: Double, up: Double)]?
            if let text = counted.get {
                let bytes = NettopParser.parse(text)
                if let last = traffic, at.timeIntervalSince(last.at) < 60 {
                    rates = NettopParser.rates(from: last.bytes, to: bytes, seconds: at.timeIntervalSince(last.at))
                }
                traffic = (at, bytes)
            }
            let shares = GPUClients.readClients().flatMap { gpu.sample($0, at: DispatchTime.now().uptimeNanoseconds, interval: 6) }
            let grouped = ActivityGroups.group(
                rows, network: rates, gpu: shares, path: LiveMacFacts.path(of:), responsible: ResponsiblePid.of)
            return ActivitySample(
                takenAt: at, apps: grouped.apps, processes: grouped.processes, networkMeasured: rates != nil, gpuMeasured: shares != nil)
        }
    }

    /// The screen closed: the next reading starts over, so it never covers the time nobody was looking.
    public func reset() {
        lock.withLock {
            epoch += 1
            traffic = nil
            gpu = GPUClients.Usage()
        }
    }
}
