// Live readings for the Status screen and the menu bar panel. Read-only: no root, no prompt, no network.
// GPU load comes from the IOKit registry, temperatures and fan speed from the system management
// controller (read calls only; this file has no write call), network bytes from the interface counters.
import Darwin
import Foundation
import IOKit
import SystemConfiguration

/// One reading of the whole Mac. A value macOS does not give is nil, never a placeholder.
public struct LiveMetrics: Sendable, Equatable {
    public struct Fan: Sendable, Equatable {
        public var rpm: Double
        public var max: Double?
        public init(rpm: Double, max: Double?) {
            self.rpm = rpm
            self.max = max
        }
        public var load: Double? { max.flatMap { $0 > 0 ? min(1, rpm / $0) : nil } }
    }

    public var takenAt: Date
    public var cpu: Double?
    /// 0...1 per core, efficiency cores first; nil on the first reading or where macOS does not say.
    public var perCore: [Double]?
    /// How many of `cores` are efficiency cores; nil on chips that have none (Intel, and some of Apple's).
    public var efficiencyCores: Int?
    /// Bytes per second the start-up disk read and wrote since the reading before; nil until there are two.
    public var diskReadPerSecond: Double?
    public var diskWritePerSecond: Double?
    /// Power into or out of the battery right now, in watts; nil when macOS reports no current.
    public var batteryWatts: Double?
    /// What the adapter really gives. Nil on battery, where macOS does not report it, and for the minute after plugging in
    /// when it still reads zero.
    public var adapterWatts: Double?
    public var load1: Double?
    /// The load averages over five and fifteen minutes, beside `load1`.
    public var load5: Double?
    public var load15: Double?
    public var cores: Int?
    public var cpuCelsius: Double?
    public var gpu: Double?
    public var gpuCores: Int?
    public var gpuCelsius: Double?
    public var memoryUsed: UInt64?
    public var memoryTotal: UInt64?
    public var swapUsed: UInt64?
    /// The three parts of `memoryUsed`, as Activity Monitor names them: app memory, wired, compressed.
    public var memoryApp: UInt64?
    public var memoryWired: UInt64?
    public var memoryCompressed: UInt64?
    /// 0...1: how much of memory macOS cannot hand out right now.
    public var memoryPressure: Double?
    public var pressure: MemoryPressure?
    public var diskFree: UInt64?
    public var diskTotal: UInt64?
    public var downPerSecond: Double?
    public var upPerSecond: Double?
    /// "Wi-Fi", "Ethernet", "VPN". Nil when offline.
    public var network: String?
    /// The connection's address, proxy and Wi-Fi link; nil when offline.
    public var link: NetworkLink?
    public var fans: [Fan] = []
    public var heat: Heat?
    public var battery: BatteryHealth?
    public var uptime: TimeInterval?

    public init(takenAt: Date) { self.takenAt = takenAt }
    public var memory: Double? {
        guard let memoryUsed, let memoryTotal, memoryTotal > 0 else { return nil }
        return min(1, Double(memoryUsed) / Double(memoryTotal))
    }
    public var diskUsed: UInt64? {
        guard let diskFree, let diskTotal else { return nil }
        return diskTotal > diskFree ? diskTotal - diskFree : 0
    }
}

/// Per-core busy shares between two sets of tick counts: nil when the cores do not line up or no time passed.
public enum CoreLoad {
    public static func usage(from a: [CPUTicks], to b: [CPUTicks]) -> [Double]? {
        guard !a.isEmpty, a.count == b.count else { return nil }
        var out: [Double] = []
        for (x, y) in zip(a, b) {
            guard let v = CPUTicks.usage(from: x, to: y) else { return nil }
            out.append(v)
        }
        return out
    }
}

/// Rates between two cumulative byte counters: nil unless time passed and neither counter went backwards.
public enum ByteRates {
    public static func rate(from a: (read: UInt64, write: UInt64), to b: (read: UInt64, write: UInt64), seconds: Double) -> (
        read: Double, write: Double
    )? {
        guard seconds > 0, b.read >= a.read, b.write >= a.write else { return nil }
        return (Double(b.read - a.read) / seconds, Double(b.write - a.write) / seconds)
    }
}

public final class LiveMetricsSampler: @unchecked Sendable {
    private let lock = NSLock()
    private var ticks: CPUTicks?
    private var coreTicks: [CPUTicks]?
    private var diskBytes: (at: Date, read: UInt64, write: UInt64)?
    private var net: (at: Date, byName: [String: (down: UInt32, up: UInt32)])?
    private let smc = SMC()
    /// Read once: the efficiency-core count and the boot disk do not change while the app runs.
    private let efficiencyCoresCache: Int?
    private let bootDiskService: io_object_t

    public init() {
        efficiencyCoresCache = Self.efficiencyCores(
            levels: Sysctl.int("hw.nperflevels") ?? 0, name: { Sysctl.string("hw.perflevel\($0).name") },
            cores: { Sysctl.int("hw.perflevel\($0).physicalcpu") })
        bootDiskService = Self.findBootDisk()
    }

    /// Level 0 is the fastest kind of core, and the only one on Intel: the efficiency cores are found by name.
    static func efficiencyCores(levels: Int, name: (Int) -> String?, cores: (Int) -> Int?) -> Int? {
        guard levels > 1 else { return nil }
        return (1..<levels).first { name($0) == "Efficiency" }.flatMap(cores)
    }

    deinit {
        if bootDiskService != 0 { IOObjectRelease(bootDiskService) }
    }

    /// Blocks for a few milliseconds (about 100 ms the first time): call it off the main thread.
    public func sample(now: Date = Date()) -> LiveMetrics {
        lock.withLock {
            var m = LiveMetrics(takenAt: now)
            let next = CPUTicks.read()
            m.cpu = ticks.flatMap { a in next.flatMap { CPUTicks.usage(from: a, to: $0) } }
            ticks = next
            let coresNow = Self.coreTicks()
            m.perCore = coreTicks.flatMap { a in coresNow.flatMap { CoreLoad.usage(from: a, to: $0) } }
            coreTicks = coresNow
            m.efficiencyCores = efficiencyCoresCache
            if let total = bootDiskTotals() {
                if let last = diskBytes,
                    let r = ByteRates.rate(
                        from: (last.read, last.write), to: (total.read, total.write), seconds: now.timeIntervalSince(last.at))
                {
                    m.diskReadPerSecond = r.read
                    m.diskWritePerSecond = r.write
                }
                diskBytes = (now, total.read, total.write)
            }
            var load = [Double](repeating: 0, count: 3)
            if getloadavg(&load, 3) == 3 {
                m.load1 = load[0]
                m.load5 = load[1]
                m.load15 = load[2]
            }
            m.cores = ProcessInfo.processInfo.activeProcessorCount

            let gpus = Registry.all(service: "IOAccelerator")
            m.gpu = GPUTotal.busiest(gpus)
            m.gpuCores = gpus.lazy.compactMap { ($0["gpu-core-count"] as? NSNumber)?.intValue }.first
            m.memoryTotal = Sysctl.int("hw.memsize").map { UInt64($0) }
            if let vm = LiveMacFacts.vmStats() {
                m.memoryUsed = vm.used
                m.memoryApp = vm.app
                m.memoryWired = vm.wired
                m.memoryCompressed = vm.compressed
            }
            m.swapUsed = LiveMacFacts.swapUsed()
            m.memoryPressure = Sysctl.int("kern.memorystatus_level").map { 1 - min(1, max(0, Double($0) / 100)) }
            m.pressure = Sysctl.int("kern.memorystatus_vm_pressure_level").flatMap(MemoryPressure.init)
            let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [
                .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey,
            ])
            m.diskFree = v?.volumeAvailableCapacityForImportantUsage.map { UInt64(max(0, $0)) }
            m.diskTotal = v?.volumeTotalCapacity.map { UInt64(max(0, $0)) }

            let counters = Self.counters()
            if let last = net, now.timeIntervalSince(last.at) > 0.1 {
                let rate = Self.rate(from: last.byName, to: counters, seconds: now.timeIntervalSince(last.at))
                m.downPerSecond = rate.down
                m.upPerSecond = rate.up
            }
            net = (now, counters)
            m.network = Self.networkName()
            if m.network != nil { m.link = NetworkLink.read(store: SCDynamicStoreCreate(nil, "LightMac" as CFString, nil, nil)) }

            m.cpuCelsius = smc.average(.cpu)
            m.gpuCelsius = smc.average(.gpu)
            m.fans = smc.fans()
            m.heat = Heat(ProcessInfo.processInfo.thermalState)
            m.battery = SystemMacHealth.battery()
            m.batteryWatts = Self.batteryWatts()
            m.adapterWatts = ChargerReading.read()?.arrivingWatts.flatMap { $0 >= 1 ? $0 : nil }
            m.uptime = Sysctl.bootTime().map { now.timeIntervalSince($0) }
            return m
        }
    }

    // MARK: Per-core, disk, battery power

    /// Tick counts per core from `host_processor_info`; nil where macOS does not say.
    static func coreTicks() -> [CPUTicks]? {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var size: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &size) == KERN_SUCCESS,
            let info, count > 0
        else { return nil }
        defer {
            let kernelSize = vm_size_t(size) * vm_size_t(MemoryLayout<integer_t>.size)
            _ = vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), kernelSize)
        }
        let stride = size / count
        guard stride >= 4 else { return nil }
        return (0..<Int(count)).map { i in
            let base = i * Int(stride)
            return CPUTicks(
                user: UInt64(bitPattern: Int64(info[base])), system: UInt64(bitPattern: Int64(info[base + 1])),
                idle: UInt64(bitPattern: Int64(info[base + 2])), nice: UInt64(bitPattern: Int64(info[base + 3])))
        }
    }

    /// Cumulative bytes the boot disk reports, read from the service found once at start-up: several storage
    /// drivers exist (partitions, volumes), and the one with the most traffic at start-up is the physical disk
    /// the numbers belong to; the others would restate part of it.
    static func findBootDisk() -> io_object_t {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iter) == KERN_SUCCESS, iter != 0
        else { return 0 }
        defer { IOObjectRelease(iter) }
        var best: io_object_t = 0
        var bestTotal: UInt64 = 0
        var entry = IOIteratorNext(iter)
        while entry != 0 {
            defer { IOObjectRelease(entry); entry = IOIteratorNext(iter) }
            guard let stats = statistics(of: entry), let read = stats.read, let write = stats.write else { continue }
            if read + write > bestTotal {
                bestTotal = read + write
                if best != 0 { IOObjectRelease(best) }
                IOObjectRetain(entry)
                best = entry
            }
        }
        return best
    }

    /// One driver's "Statistics" property, as stored: nil values where it does not report them.
    private static func statistics(of entry: io_object_t) -> (read: UInt64?, write: UInt64?)? {
        guard
            let stats = IORegistryEntryCreateCFProperty(entry, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
                as? [String: Any]
        else { return nil }
        return ((stats["Bytes (Read)"] as? NSNumber)?.uint64Value, (stats["Bytes (Write)"] as? NSNumber)?.uint64Value)
    }

    /// The boot disk's cumulative bytes, from its cached service: one property read per sample.
    private func bootDiskTotals() -> (read: UInt64, write: UInt64)? {
        guard bootDiskService != 0, let stats = Self.statistics(of: bootDiskService), let read = stats.read, let write = stats.write
        else { return nil }
        return (read, write)
    }

    /// Instantaneous battery power: current (mA, negative while discharging) times voltage (mV), in watts.
    static func batteryWatts() -> Double? {
        guard let smart = Registry.properties(service: "AppleSmartBattery"),
            let amps = ((smart["InstantAmperage"] as? NSNumber) ?? (smart["Amperage"] as? NSNumber))?.intValue,
            let volts = (smart["Voltage"] as? NSNumber)?.intValue, amps != 0, volts > 0
        else { return nil }
        return abs(Double(amps) * Double(volts)) / 1_000_000
    }

    // MARK: Network

    /// The kernel's counters are 32 bits wide and wrap; a wrapping difference is still right.
    static func rate(
        from a: [String: (down: UInt32, up: UInt32)], to b: [String: (down: UInt32, up: UInt32)], seconds: Double
    ) -> (down: Double, up: Double) {
        guard seconds > 0 else { return (0, 0) }
        var down = 0.0, up = 0.0
        // An interface that was not there before has no difference to show.
        for (name, now) in b {
            guard let was = a[name] else { continue }
            down += Double(now.down &- was.down)
            up += Double(now.up &- was.up)
        }
        return (down / seconds, up / seconds)
    }

    /// Real interfaces only (`en*`): a VPN's bytes pass through one of them and would count twice.
    private static func counters() -> [String: (down: UInt32, up: UInt32)] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [:] }
        defer { freeifaddrs(list) }
        var out: [String: (down: UInt32, up: UInt32)] = [:]
        var p = list
        while let i = p {
            defer { p = i.pointee.ifa_next }
            guard let addr = i.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK), let data = i.pointee.ifa_data else { continue }
            let name = String(cString: i.pointee.ifa_name)
            guard name.hasPrefix("en") else { continue }
            let d = data.assumingMemoryBound(to: if_data.self).pointee
            out[name] = (d.ifi_ibytes, d.ifi_obytes)
        }
        return out
    }

    private static func networkName() -> String? {
        guard let store = SCDynamicStoreCreate(nil, "LightMac" as CFString, nil, nil) else { return nil }
        for key in ["State:/Network/Global/IPv4", "State:/Network/Global/IPv6"] {
            guard let d = SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any], let bsd = d["PrimaryInterface"] as? String
            else { continue }
            if bsd.hasPrefix("utun") || bsd.hasPrefix("ppp") || bsd.hasPrefix("ipsec") { return "VPN" }
            let all = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
            guard let hit = all.first(where: { SCNetworkInterfaceGetBSDName($0) as String? == bsd }) else { return bsd }
            switch SCNetworkInterfaceGetInterfaceType(hit) {
            case kSCNetworkInterfaceTypeIEEE80211: return "Wi-Fi"
            case kSCNetworkInterfaceTypeEthernet: return "Ethernet"
            default: return SCNetworkInterfaceGetLocalizedDisplayName(hit) as String? ?? bsd
            }
        }
        return nil
    }
}

/// How busy the GPU is, from its `PerformanceStatistics`. Apple chips and most others say "Device Utilization %";
/// some older GPUs only "GPU Activity(%)".
public enum GPUTotal {
    public static func busy(_ stats: [String: Any]) -> Double? {
        let value = (stats["Device Utilization %"] as? NSNumber) ?? (stats["GPU Activity(%)"] as? NSNumber)
        return value.map { min(1, max(0, $0.doubleValue / 100)) }
    }

    /// Many Intel MacBook Pros have two GPUs and use one at a time: the busier one is the number.
    static func busiest(_ gpus: [[String: Any]]) -> Double? {
        gpus.compactMap { ($0["PerformanceStatistics"] as? [String: Any]).flatMap(busy) }.max()
    }
}

/// Temperatures and fan speed, read-only. Key names differ between chips, so the keys are listed once
/// and sorted by prefix: `Tp`/`Te` are the CPU's cores, `Tg` the GPU (Apple chips); `TC`/`TG` on Intel.
final class SMC {
    enum Part { case cpu, gpu }

    private var connection: io_connect_t = 0
    private var cpuKeys: [UInt32] = []
    private var gpuKeys: [UInt32] = []
    private var fanCount = 0
    private var listed = false

    deinit { if connection != 0 { IOServiceClose(connection) } }

    func average(_ part: Part) -> Double? {
        open()
        return Self.average((part == .cpu ? cpuKeys : gpuKeys).compactMap { value($0) })
    }

    /// A sensor that is asleep reads 0 or nonsense: only believable values count.
    static func average(_ values: [Double]) -> Double? {
        let good = values.filter { $0 > 10 && $0 < 130 }
        return good.isEmpty ? nil : good.reduce(0, +) / Double(good.count)
    }

    func fans() -> [LiveMetrics.Fan] {
        open()
        return (0..<min(fanCount, 8)).compactMap { i in
            value(Self.code("F\(i)Ac")).map { LiveMetrics.Fan(rpm: max(0, $0), max: value(Self.code("F\(i)Mx"))) }
        }
    }

    private func open() {
        guard !listed else { return }
        listed = true
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else {
            connection = 0
            return
        }
        fanCount = read(Self.code("FNum"))?.bytes.first.map(Int.init) ?? 0
        let count = read(Self.code("#KEY"))?.bytes.reduce(0) { $0 << 8 | Int($1) } ?? 0
        for i in 0..<min(count, 10_000) {
            var q = Call()
            q.command = 8  // the key at this index
            q.index = UInt32(i)
            guard let key = send(q)?.key else { continue }
            switch (UInt8(truncatingIfNeeded: key >> 24), UInt8(truncatingIfNeeded: key >> 16)) {
            case (0x54, 0x70), (0x54, 0x65), (0x54, 0x43): if value(key) != nil { cpuKeys.append(key) }  // Tp Te TC
            case (0x54, 0x67), (0x54, 0x47): if value(key) != nil { gpuKeys.append(key) }  // Tg TG
            default: break
            }
        }
        (cpuKeys, gpuKeys) = Self.sensors(cpu: cpuKeys, gpu: gpuKeys, appleSilicon: Sysctl.int("hw.optional.arm64") == 1)
    }

    /// The keys to average. `Tp` is a core on Apple chips and the power board on Intel, where `TC` also names heatsinks and
    /// the built-in GPU (`TCGC`), so the parts themselves win: cores (`TC0C`, `TC1c`, `TCAC`) and GPU diodes (`TG0D`).
    /// Key meanings checked against exelban/stats, Modules/Sensors/values.swift, 2026-12-24.
    static func sensors(cpu: [UInt32], gpu: [UInt32], appleSilicon: Bool) -> (cpu: [UInt32], gpu: [UInt32]) {
        func prefer(_ keys: [UInt32], _ wanted: (UInt32) -> Bool) -> [UInt32] {
            let best = keys.filter(wanted)
            return best.isEmpty ? keys : best
        }
        func letter(_ key: UInt32, _ shift: UInt32) -> Character { Character(UnicodeScalar(UInt8(truncatingIfNeeded: key >> shift))) }
        if appleSilicon { return (prefer(cpu) { letter($0, 16) != "C" }, gpu) }
        // Without core sensors only the chip's own other ones count: a heatsink or charger would read too cool.
        func named(_ names: [String], in keys: [UInt32]) -> [UInt32] { keys.filter(names.map(code).contains) }
        let cores = cpu.filter {
            letter($0, 16) == "C" && "0123456789AB".contains(letter($0, 8)) && "Cc".contains(letter($0, 0))
        }
        let dies = gpu.filter { letter($0, 0) == "D" }
        return (
            cores.isEmpty ? named(["TC0D", "TC0E", "TC0F", "TCXC", "TCAD", "TC0P"], in: cpu) : cores,
            gpu.isEmpty ? named(["TCGC"], in: cpu) : dies.isEmpty ? named(["TG0P"], in: gpu) : dies
        )
    }

    private func value(_ key: UInt32) -> Double? {
        read(key).flatMap { Self.number(type: $0.type, bytes: $0.bytes) }
    }

    /// Apple chips answer in `flt `. Intel Macs also use big-endian fixed point: `sp78` for temperatures
    /// (signed, 8 fraction bits), `fpe2` for fans (2 fraction bits).
    static func number(type: UInt32, bytes: [UInt8]) -> Double? {
        if type == code("flt "), bytes.count == 4 {
            let v = bytes.withUnsafeBytes { $0.loadUnaligned(as: Float.self) }
            return v.isFinite ? Double(v) : nil
        }
        guard bytes.count == 2 else { return nil }
        let raw = UInt16(bytes[0]) << 8 | UInt16(bytes[1])
        if type == code("sp78") { return Double(Int16(bitPattern: raw)) / 256 }
        if type == code("fpe2") { return Double(raw) / 4 }
        return nil
    }

    private func read(_ key: UInt32) -> (type: UInt32, bytes: [UInt8])? {
        var q = Call()
        q.key = key
        q.command = 9  // what the key holds
        guard let info = send(q)?.info, info.size > 0, info.size <= 32 else { return nil }
        q.info.size = info.size
        q.command = 5  // its value
        guard let r = send(q) else { return nil }
        return (info.type, withUnsafeBytes(of: r.bytes) { Array($0.prefix(Int(info.size))) })
    }

    private func send(_ q: Call) -> Call? {
        guard connection != 0 else { return nil }
        var q = q, r = Call()
        var size = MemoryLayout<Call>.stride
        guard IOConnectCallStructMethod(connection, 2, &q, size, &r, &size) == KERN_SUCCESS, r.result == 0 else { return nil }
        return r
    }

    static func code(_ s: String) -> UInt32 { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }

    private struct Version { var a: UInt8 = 0, b: UInt8 = 0, c: UInt8 = 0, d: UInt8 = 0, release: UInt16 = 0 }
    private struct Limits { var version: UInt16 = 0, length: UInt16 = 0, cpu: UInt32 = 0, gpu: UInt32 = 0, memory: UInt32 = 0 }
    private struct Info { var size: UInt32 = 0, type: UInt32 = 0, attributes: UInt8 = 0 }
    /// The controller's 80-byte message, field for field.
    private struct Call {
        var key: UInt32 = 0
        var version = Version()
        var limits = Limits()
        var info = Info()
        var padding: UInt16 = 0
        var result: UInt8 = 0
        var status: UInt8 = 0
        var command: UInt8 = 0
        var index: UInt32 = 0
        var bytes: (UInt64, UInt64, UInt64, UInt64) = (0, 0, 0, 0)
    }
}

/// One number for how the Mac is doing, and every reason it is not 100. Each deduction is named on screen.
public struct HealthScore: Sendable, Equatable {
    public struct Note: Sendable, Equatable {
        public var text: String
        public var points: Int
        public init(text: String, points: Int) {
            self.text = text
            self.points = points
        }
    }
    public var score: Int
    public var notes: [Note]

    public var word: String {
        switch score {
        case 90...: "Excellent"
        case 75..<90: "Good"
        case 55..<75: "Fair"
        default: "Needs attention"
        }
    }

    public init(_ m: LiveMetrics, smart: SmartStatus = .unknown) {
        var notes: [Note] = []
        if let free = m.diskFree, let total = m.diskTotal, total > 0 {
            if free * 20 < total {
                notes.append(Note(text: "The disk is almost full", points: 35))
            } else if free * 10 < total || free < 20_000_000_000 {
                notes.append(Note(text: "The disk is getting full", points: 20))
            }
        }
        if smart == .failing { notes.append(Note(text: "The disk reports a fault. Back up now", points: 60)) }
        switch m.pressure {
        case .busy: notes.append(Note(text: "Memory is busy", points: 10))
        case .tight: notes.append(Note(text: "Memory is tight. Quit an app you don't need", points: 25))
        case .normal, nil: break
        }
        switch m.heat {
        case .warm: notes.append(Note(text: "A little warm", points: 3))
        case .hot: notes.append(Note(text: "Hot, so macOS is slowing down", points: 15))
        case .veryHot: notes.append(Note(text: "Very hot, so macOS is slowing down", points: 30))
        case .nominal, nil: break
        }
        switch m.battery?.verdict {
        case .worn: notes.append(Note(text: "The battery is worn", points: 10))
        case .serviceRecommended: notes.append(Note(text: "The battery needs service", points: 20))
        default: break
        }
        if let up = m.uptime, up > 30 * 86_400 { notes.append(Note(text: "Not restarted for over 30 days", points: 5)) }
        self.notes = notes.sorted { $0.points > $1.points }
        score = max(0, 100 - notes.reduce(0) { $0 + $1.points })
    }
}
