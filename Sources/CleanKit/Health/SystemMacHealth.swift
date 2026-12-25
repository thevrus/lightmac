// Live readers for "My Mac". Read-only, no root, no network. Never logs the serial.
import Darwin
import Foundation
import IOKit
import IOKit.ps

public struct SystemMacHealth: MacHealth {
    public var samples: CPUSampleStore
    public init(samples: CPUSampleStore = .standard) { self.samples = samples }

    public func snapshot() async -> MacSnapshot {
        let before = CPUTicks.read()
        try? await Task.sleep(for: .milliseconds(500))
        let after = CPUTicks.read()
        let now = before.flatMap { b in after.flatMap { CPUTicks.usage(from: b, to: $0) } }
        let avg = samples.average()
        let heat = Heat(ProcessInfo.processInfo.thermalState)
        let memory = Sysctl.int("kern.memorystatus_vm_pressure_level").flatMap(MemoryPressure.init)
        return MacSnapshot(
            battery: Self.battery(), disk: Self.disk(), memory: memory,
            identity: Self.identity(), heat: heat, cpu: CPUUsage(now: now, average24h: avg.value, samples: avg.samples),
            coverage: Self.coverage(), backups: Self.backups(), protection: Self.protection())
    }

    public func serialNumber() -> String? {
        Registry.property(service: "IOPlatformExpertDevice", kIOPlatformSerialNumberKey) as? String
    }

    // MARK: readers

    static func battery() -> BatteryHealth? {
        let smart = Registry.properties(service: "AppleSmartBattery") ?? [:]
        var ps: [String: Any]?
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        {
            ps = list.lazy.compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
                .first { ($0[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType }
        }
        if smart.isEmpty && ps == nil { return nil }
        return BatteryHealth.parse(smart: smart, ps: ps, appleMaximum: AppleMaximumCache.shared.value())
    }

    static func disk() -> DiskHealth {
        let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey,
        ])
        let free = v?.volumeAvailableCapacityForImportantUsage.map { UInt64(max(0, $0)) }
        let total = v?.volumeTotalCapacity.map { UInt64(max(0, $0)) }
        return DiskHealth(freeBytes: free, totalBytes: total, smart: SmartStatus.parse(diskutil: diskutilInfo()))
    }

    /// `diskutil info -plist /`: the only public way to read SMART status without root.
    static func diskutilInfo() -> [String: Any] {
        // diskutil can hang when diskarbitrationd is stuck (a sleeping external disk): give up after 3 s.
        guard let r = LiveCommand.run(["/usr/sbin/diskutil", "info", "-plist", "/"], timeout: 3) else { return [:] }
        return (try? PropertyListSerialization.propertyList(from: Data(r.output.utf8), format: nil)) as? [String: Any] ?? [:]
    }

    public static func identity() -> MacIdentity {
        var id = MacIdentity()
        id.modelID = Sysctl.string("hw.model")
        id.modelName = MacIdentity.registryString(Registry.property(path: "IODeviceTree:/product", "product-name")) ?? id.modelID
        id.chip = Sysctl.string("machdep.cpu.brand_string")
        id.memoryBytes = Sysctl.int("hw.memsize").map { UInt64($0) }
        let v = ProcessInfo.processInfo.operatingSystemVersion
        id.macOSVersion = "\(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : "")
        id.macOSBuild = Sysctl.string("kern.osversion")
        id.bootDate = Sysctl.bootTime()
        id.setupDate = birth("/var/db/.AppleSetupDone")
        let receipts = (try? FileManager.default.contentsOfDirectory(atPath: "/var/db/receipts")) ?? []
        id.madeAround = MacIdentity.madeAround(
            receiptDates: receipts.filter { $0.hasSuffix(".plist") }.compactMap { birth("/var/db/receipts/" + $0) }, setup: id.setupDate)
        return id
    }

    static func backups() -> Backups? {
        guard let r = LiveCommand.run(["/usr/bin/tmutil", "destinationinfo", "-X"], timeout: 3) else { return nil }
        return Backups.parse(destinationInfo: r.output)
    }

    static func protection() -> Protection {
        func out(_ argv: [String]) -> String { LiveCommand.run(argv, timeout: 3)?.output ?? "" }
        return Protection(
            fileVault: Protection.fileVault(out(["/usr/bin/fdesetup", "status"])),
            firewall: Protection.firewall(out(["/usr/libexec/ApplicationFirewall/socketfilterfw", "--getglobalstate"])),
            sip: Protection.sip(out(["/usr/bin/csrutil", "status"])),
            gatekeeper: Protection.gatekeeper(out(["/usr/sbin/spctl", "--status"])))
    }

    static func birth(_ path: String) -> Date? {
        var st = stat()
        guard lstat(path, &st) == 0 else { return nil }
        let t = st.st_birthtimespec
        return Date(timeIntervalSince1970: TimeInterval(t.tv_sec) + TimeInterval(t.tv_nsec) / 1e9)
    }

    /// macOS's own coverage cache, written by its NewDeviceOutreach daemon. We never ask Apple.
    static func coverage() -> Coverage {
        guard let serial = SystemMacHealth().serialNumber(), !serial.contains("/"), !serial.isEmpty,
            let data = FileManager.default.contents(
                atPath: Paths.home + "/Library/Application Support/com.apple.NewDeviceOutreach/caches/coverageDetails/\(serial).json")
        else { return Coverage(label: nil, theftAndLoss: nil) }
        return Coverage.parse(data, serial: serial)
    }
}

enum Registry {
    static func properties(service: String) -> [String: Any]? {
        let s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(service))
        guard s != 0 else { return nil }
        defer { IOObjectRelease(s) }
        return properties(of: s)
    }

    private static func properties(of entry: io_registry_entry_t) -> [String: Any]? {
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(entry, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS else { return nil }
        return props?.takeRetainedValue() as? [String: Any]
    }

    /// Every service of this kind, for hardware a Mac can have several of.
    static func all(service: String) -> [[String: Any]] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(service), &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var out: [[String: Any]] = []
        while case let s = IOIteratorNext(iterator), s != 0 {
            defer { IOObjectRelease(s) }
            if let dict = properties(of: s) { out.append(dict) }
        }
        return out
    }

    static func property(service: String, _ key: String) -> Any? {
        let s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(service))
        guard s != 0 else { return nil }
        defer { IOObjectRelease(s) }
        return IORegistryEntryCreateCFProperty(s, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    static func property(path: String, _ key: String) -> Any? {
        let e = IORegistryEntryFromPath(kIOMainPortDefault, path)
        guard e != 0 else { return nil }
        defer { IOObjectRelease(e) }
        return IORegistryEntryCreateCFProperty(e, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}

enum Sysctl {
    static func int(_ name: String) -> Int? {
        var v: Int64 = 0, size = MemoryLayout<Int64>.size
        guard sysctlbyname(name, &v, &size, nil, 0) == 0 else { return nil }
        // Some values are 32-bit (`kern.memorystatus_vm_pressure_level`).
        return size == 4 ? Int(Int32(truncatingIfNeeded: v)) : Int(v)
    }

    static func string(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        let s = String(cString: buf)
        return s.isEmpty ? nil : s
    }

    static func bootTime() -> Date? {
        var tv = timeval(), size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &tv, &size, nil, 0) == 0, tv.tv_sec > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(tv.tv_sec) + TimeInterval(tv.tv_usec) / 1e6)
    }
}

/// What this Mac is, read once: for the Health chip's panel.
public enum ThisMac {
    /// "Mac17,2".
    public static let model: String? = Sysctl.string("hw.model")
    /// "27.2.1 (26B131)".
    public static let macOS: String = {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let number = v.patchVersion > 0 ? "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)" : "\(v.majorVersion).\(v.minorVersion)"
        return Sysctl.string("kern.osversion").map { "\(number) (\($0))" } ?? number
    }()
}

/// System Settings' "Maximum Capacity" changes over weeks, and live metrics read the battery every few seconds:
/// ask `system_profiler` (about 60 ms) at most every 10 minutes.
final class AppleMaximumCache: @unchecked Sendable {
    static let shared = AppleMaximumCache()
    private let lock = NSLock()
    private var cached: (at: Date, value: Int?)?

    func value(now: Date = Date()) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        if let c = cached, now.timeIntervalSince(c.at) < 600 { return c.value }
        let r = LiveCommand.run(["/usr/sbin/system_profiler", "SPPowerDataType", "-json"], timeout: 3)
        let v = r.flatMap { BatteryHealth.appleMaximum(profilerJSON: Data($0.output.utf8)) }
        cached = (now, v)
        return v
    }
}
