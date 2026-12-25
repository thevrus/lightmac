// Live readers for Ask's facts. Read-only: no root, no admin prompt, no private framework, no
// network. Processes and energy come from `top` (the same Energy Impact Activity Monitor shows),
// power from IOKit's public power-source and assertion calls, last use from `AppLastUse.read` (the
// same read Uninstall and Updates show), the rest from sysctl and host statistics.
import CoreServices
import Darwin
import Foundation
import IOKit.ps
import IOKit.pwr_mgt

public struct LiveMacFacts: MacFactsProvider {
    public var runner: CommandRunner
    public var installedApps: @Sendable () async -> [InstalledApp]
    public var dates: @Sendable (_ apps: [InstalledApp]) -> [String: AppDates]
    public var runningApps: @Sendable () -> Set<String>

    public init(
        runner: CommandRunner = .live, installedApps: @escaping @Sendable () async -> [InstalledApp],
        dates: @escaping @Sendable ([InstalledApp]) -> [String: AppDates] = { AppLastUse.read(apps: $0) },
        runningApps: @escaping @Sendable () -> Set<String> = LiveMacFacts.runningAppBundles
    ) {
        self.runner = runner
        self.installedApps = installedApps
        self.dates = dates
        self.runningApps = runningApps
    }

    /// `top` takes two samples one second apart; the second covers that second.
    static let topArguments = ["/usr/bin/top", "-l", "2", "-s", "1", "-o", "power", "-stats", "pid,cpu,mem,power,command"]

    public func processes() async -> ProcessFacts? {
        let runner = runner
        return await Task.detached(priority: .userInitiated) { () -> ProcessFacts? in
            guard let out = runner.run(Self.topArguments, 5), out.status == 0 else { return nil }
            let sample = TopParser.parse(out.output)
            guard !sample.rows.isEmpty else { return nil }
            let rows = ProcessGroups.rollUp(sample.rows, path: Self.path(of:))
            return ProcessFacts(
                takenAt: Date(), seconds: 1, cpuBusy: sample.cpuBusy, processCount: sample.processCount ?? sample.rows.count, rows: rows)
        }.value
    }

    public func power() async -> PowerFacts {
        PowerFacts(takenAt: Date(), battery: SystemMacHealth.battery(), timeRemaining: Self.timeRemaining(), blockers: Self.blockers())
    }

    public func apps() async -> AppFacts? {
        let list = await installedApps()
        guard !list.isEmpty else { return nil }
        let running = AppLastUse.runningPaths(in: list, running: runningApps())
        let found = dates(list)
        let facts = list.map { a in
            // No date is "no record": no record has a value that means "never opened".
            AppFact(
                name: a.name, bytes: a.bytes > 0 ? a.bytes : nil, lastUsed: found[a.path]?.lastUsed.map(LastUsed.date) ?? .unknown,
                running: running.contains(a.path))
        }
        return AppFacts(takenAt: Date(), apps: facts)
    }

    /// The path with symlinks resolved, "." and ".." removed and no trailing slash.
    static func resolved(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// Spotlight's `kMDItemLastUsedDate` for a bundle (public MDItem API).
    public static let spotlightLastUsed: @Sendable (String) -> Date? = { path in
        guard let item = MDItemCreate(kCFAllocatorDefault, path as CFString) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }

    /// Spotlight's count of how often a bundle was opened (`kMDItemUseCount`, as `mdls` shows it). Nil: no record.
    public static let spotlightTimesOpened: @Sendable (String) -> Int? = { path in
        guard let item = MDItemCreate(kCFAllocatorDefault, path as CFString) else { return nil }
        return (MDItemCopyAttribute(item, "kMDItemUseCount" as CFString) as? NSNumber)?.intValue
    }

    public static let runningAppBundles: @Sendable () -> Set<String> = {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return Set(pids.prefix(Int(max(0, n))).compactMap { path(of: $0).flatMap(ProcessGroups.bundle(of:)) })
    }

    public func systemState() async -> SystemFacts {
        let before = CPUTicks.read()
        try? await Task.sleep(for: .milliseconds(500))
        let after = CPUTicks.read()
        var s = SystemFacts(takenAt: Date())
        s.cpuBusy = before.flatMap { b in after.flatMap { CPUTicks.usage(from: b, to: $0) } }
        s.memoryTotal = Sysctl.int("hw.memsize").map { UInt64($0) }
        if let vm = Self.vmStats() {
            s.memoryUsed = vm.used
            s.compressed = vm.compressed
        }
        s.swapUsed = Self.swapUsed()
        s.pressure = Sysctl.int("kern.memorystatus_vm_pressure_level").flatMap(MemoryPressure.init)
        var load = [Double](repeating: 0, count: 3)
        if getloadavg(&load, 3) > 0 { s.load1 = load[0] }
        s.cores = ProcessInfo.processInfo.activeProcessorCount
        s.heat = Heat(ProcessInfo.processInfo.thermalState)
        s.uptime = Sysctl.bootTime().map { Date().timeIntervalSince($0) }
        // Not `SystemMacHealth.disk()`: that also runs diskutil, which can hang for seconds.
        let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey,
        ])
        s.diskFree = v?.volumeAvailableCapacityForImportantUsage.map { UInt64(max(0, $0)) }
        s.diskTotal = v?.volumeTotalCapacity.map { UInt64(max(0, $0)) }
        return s
    }

    // MARK: Readers

    static func path(of pid: Int32) -> String? {
        guard pid > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: 4096)
        let n = proc_pidpath(pid, &buf, UInt32(buf.count))
        return n > 0 ? text(buf) : nil
    }

    static func text(_ buf: [CChar]) -> String {
        String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    static func name(of pid: Int32) -> String? {
        if let p = path(of: pid) { return ProcessGroups.owner(path: p, command: "") }
        var buf = [CChar](repeating: 0, count: 256)
        return proc_name(pid, &buf, UInt32(buf.count)) > 0 ? text(buf) : nil
    }

    static func timeRemaining() -> TimeRemaining? {
        let t = IOPSGetTimeRemainingEstimate()
        if t == kIOPSTimeRemainingUnlimited { return .onPower }
        if t == kIOPSTimeRemainingUnknown { return .calculating }
        return t > 0 ? .minutes(Int(t / 60)) : nil
    }

    static func blockers() -> [SleepBlocker]? {
        var dict: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&dict) == kIOReturnSuccess, let raw = dict?.takeRetainedValue() as? [NSNumber: Any] else {
            return nil
        }
        var byPID: [Int32: [[String: Any]]] = [:]
        for (pid, list) in raw { byPID[pid.int32Value] = list as? [[String: Any]] ?? [] }
        return SleepBlockers.from(byPID, name: name(of:), app: app(of:), me: getpid())
    }

    /// What keeps this Mac or its screen awake right now. Read-only, no permission.
    public static func sleepBlockers() -> [SleepBlocker]? { blockers() }

    /// The app bundle's name a process runs from, nil outside any app.
    static func app(of pid: Int32) -> String? {
        path(of: pid).flatMap(ProcessGroups.bundle(of:)).map { String(($0 as NSString).lastPathComponent.dropLast(4)) }
    }

    /// Memory used as Activity Monitor counts it (app memory + wired + compressed), and each of those parts.
    static func vmStats() -> (used: UInt64, app: UInt64, wired: UInt64, compressed: UInt64)? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        }
        guard r == KERN_SUCCESS else { return nil }
        let page = UInt64(max(0, Sysctl.int("hw.pagesize") ?? Int(getpagesize())))
        let app = UInt64(info.internal_page_count) &- UInt64(min(info.purgeable_count, info.internal_page_count))
        let wired = UInt64(info.wire_count) * page
        let compressed = UInt64(info.compressor_page_count) * page
        return (app * page + wired + compressed, app * page, wired, compressed)
    }

    static func swapUsed() -> UInt64? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return nil }
        return usage.xsu_used
    }
}
