// "My Mac": what this Mac is and whether it is healthy. Plain values and pure parsers;
// the live readers are in SystemMacHealth.swift. Every value may be missing.
import Foundation

public struct MacSnapshot: Codable, Sendable, Equatable {
    public var battery: BatteryHealth?
    public var disk: DiskHealth
    public var memory: MemoryPressure?
    public var identity: MacIdentity
    /// Show only when not `.nominal`.
    public var heat: Heat?
    public var cpu: CPUUsage
    public var coverage: Coverage
    /// Nil when Time Machine could not be asked.
    public var backups: Backups?
    public var protection: Protection
    public init(
        battery: BatteryHealth?, disk: DiskHealth, memory: MemoryPressure?, identity: MacIdentity, heat: Heat?, cpu: CPUUsage,
        coverage: Coverage, backups: Backups? = nil, protection: Protection = Protection()
    ) {
        self.battery = battery
        self.disk = disk
        self.memory = memory
        self.identity = identity
        self.heat = heat
        self.cpu = cpu
        self.coverage = coverage
        self.backups = backups
        self.protection = protection
    }
}

// MARK: - Battery

public enum BatteryVerdict: String, Codable, Sendable {
    case good, someWear, worn, serviceRecommended, unknown
    public var words: String {
        switch self {
        case .good: "Good"
        case .someWear: "Some wear"
        case .worn: "Worn: below 80% of its original capacity"
        case .serviceRecommended: "Service recommended"
        case .unknown: "Not available"
        }
    }
}

public enum ChargeState: String, Codable, Sendable {
    case charging, charged, pluggedIn, onBattery
    public var words: String {
        switch self {
        case .charging: "Charging"
        case .charged: "Charged"
        case .pluggedIn: "Plugged in, not charging"
        case .onBattery: "On battery"
        }
    }
}

public struct BatteryHealth: Codable, Sendable, Equatable {
    public var cycles: Int?
    public var designCycles: Int?
    /// mAh when new, and what it holds now.
    public var designCapacity: Int?
    public var maxCapacity: Int?
    /// Max capacity as a percent of design: what System Settings shows as "Maximum Capacity".
    public var healthPercent: Int?
    /// Apple's own wording, only when macOS reports a problem.
    public var appleCondition: String?
    public var verdict: BatteryVerdict
    public var charge: ChargeState?
    public var chargePercent: Int?
    public var chargerWatts: Int?

    public init(verdict: BatteryVerdict = .unknown) { self.verdict = verdict }

    /// `smart`: the `AppleSmartBattery` registry entry. `ps`: the IOPS description of the internal battery.
    /// `appleMaximum`: System Settings' own "Maximum Capacity" (from `system_profiler`), which wins over our
    /// mAh ratio: macOS smooths it, so the raw ratio can read several points lower (90% vs 94% on an M5).
    /// Nil when there is no battery.
    public static func parse(smart: [String: Any], ps: [String: Any]?, appleMaximum: Int? = nil) -> BatteryHealth? {
        if smart.isEmpty && ps == nil { return nil }
        if (smart["BatteryInstalled"] as? Bool) == false || (ps?["Is Present"] as? Bool) == false { return nil }
        // macOS 27 moved the capacities into `BatteryData`; older releases keep them at the top level.
        let data = smart["BatteryData"] as? [String: Any] ?? [:]
        func int(_ k: String) -> Int? { (smart[k] as? NSNumber)?.intValue ?? (data[k] as? NSNumber)?.intValue }
        var b = BatteryHealth(verdict: .unknown)
        b.cycles = int("CycleCount")
        b.designCycles = int("DesignCycleCount9C") ?? (ps?["DesignCycleCount"] as? NSNumber)?.intValue
        b.designCapacity = int("DesignCapacity")
        b.maxCapacity = int("NominalChargeCapacity") ?? int("AppleRawMaxCapacity")
        if let d = b.designCapacity, d > 0, let m = b.maxCapacity, m > 0 {
            b.healthPercent = min(100, Int((Double(m) * 100 / Double(d)).rounded()))
        }
        if let a = appleMaximum, (1...100).contains(a) { b.healthPercent = a }

        let condition = (ps?["BatteryHealthCondition"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let health = ps?["BatteryHealth"] as? String
        let failed = (int("PermanentFailureStatus") ?? 0) != 0
        if condition != nil || failed || ["Poor", "Check Battery"].contains(health) {
            b.appleCondition = condition ?? health ?? "Permanent failure"
            b.verdict = .serviceRecommended
        } else if let p = b.healthPercent {
            // Our own reading of capacity. Only macOS itself may say "Service recommended" (above).
            b.verdict = p >= 90 ? .good : p >= 80 ? .someWear : .worn
        } else if health == "Good" {
            b.verdict = .good
        }

        let external = (smart["ExternalConnected"] as? Bool) ?? (ps?["Power Source State"] as? String).map { $0 == "AC Power" }
        let charging = (smart["IsCharging"] as? Bool) ?? (ps?["Is Charging"] as? Bool)
        let full = (smart["FullyCharged"] as? Bool) ?? (ps?["Is Charged"] as? Bool)
        if let external {
            b.charge = !external ? .onBattery : charging == true ? .charging : full == true ? .charged : .pluggedIn
        }
        if let cur = (ps?["Current Capacity"] as? NSNumber)?.intValue, let max = (ps?["Max Capacity"] as? NSNumber)?.intValue, max > 0 {
            b.chargePercent = cur * 100 / max
        } else if let cur = int("CurrentCapacity"), let max = int("MaxCapacity"), max > 0 {
            b.chargePercent = cur * 100 / max
        }
        if external == true, let w = (smart["AdapterDetails"] as? [String: Any])?["Watts"] as? NSNumber, w.intValue > 0 {
            b.chargerWatts = w.intValue
        }
        return b
    }
}

extension BatteryHealth {
    /// "Maximum Capacity" from `system_profiler SPPowerDataType -json`, e.g. "94%" → 94.
    public static func appleMaximum(profilerJSON: Data) -> Int? {
        guard let root = (try? JSONSerialization.jsonObject(with: profilerJSON)) as? [String: Any],
            let items = root["SPPowerDataType"] as? [[String: Any]]
        else { return nil }
        for item in items {
            if let info = item["sppower_battery_health_info"] as? [String: Any],
                let raw = info["sppower_battery_health_maximum_capacity"] as? String,
                let n = Int(raw.filter(\.isNumber)), (1...100).contains(n)
            {
                return n
            }
        }
        return nil
    }
}

// MARK: - Disk, memory, heat

public enum SmartStatus: String, Codable, Sendable {
    case verified, failing, notSupported, unknown
    public var words: String {
        switch self {
        case .verified: "Verified"
        case .failing: "Failing"
        case .notSupported: "Not supported"
        case .unknown: "Not available"
        }
    }
    /// From `diskutil info -plist /`.
    public static func parse(diskutil: [String: Any]) -> SmartStatus {
        switch (diskutil["SMARTStatus"] as? String)?.lowercased() {
        case "verified": .verified
        case "failing": .failing
        case "not supported": .notSupported
        default: .unknown
        }
    }
}

public struct DiskHealth: Codable, Sendable, Equatable {
    public var freeBytes: UInt64?
    public var totalBytes: UInt64?
    public var smart: SmartStatus
    public init(freeBytes: UInt64?, totalBytes: UInt64?, smart: SmartStatus) {
        self.freeBytes = freeBytes
        self.totalBytes = totalBytes
        self.smart = smart
    }
}

public enum MemoryPressure: String, Codable, Sendable {
    case normal, busy, tight
    public var words: String {
        switch self {
        case .normal: "Normal"
        case .busy: "Busy"
        case .tight: "Tight"
        }
    }
    /// `kern.memorystatus_vm_pressure_level`: 1 normal, 2 warn, 4 critical.
    public init?(kernelLevel: Int) {
        switch kernelLevel {
        case 1: self = .normal
        case 2: self = .busy
        case 4: self = .tight
        default: return nil
        }
    }
}

public enum Heat: String, Codable, Sendable {
    case nominal, warm, hot, veryHot
    public var words: String {
        switch self {
        case .nominal: "Normal"
        case .warm: "A little warm"
        case .hot: "Hot: macOS is slowing things down a little to cool off"
        case .veryHot: "Very hot: macOS is slowing things down to cool off"
        }
    }
    public init(_ s: ProcessInfo.ThermalState) {
        switch s {
        case .nominal: self = .nominal
        case .fair: self = .warm
        case .serious: self = .hot
        case .critical: self = .veryHot
        @unknown default: self = .nominal
        }
    }
}

// MARK: - Identity

public struct MacIdentity: Codable, Sendable, Equatable {
    public var modelName: String?
    public var modelID: String?
    public var chip: String?
    public var memoryBytes: UInt64?
    public var macOSVersion: String?
    public var macOSBuild: String?
    public var bootDate: Date?
    /// When Setup Assistant finished on this Mac (birth time of `/var/db/.AppleSetupDone`).
    public var setupDate: Date?
    /// Roughly when it left the factory: install receipts older than the setup. Nil after an erase.
    public var madeAround: Date?
    public init() {}

    public var uptime: TimeInterval? { bootDate.map { Date().timeIntervalSince($0) } }

    /// Install receipts written days before Setup Assistant ran come from the factory image.
    /// After an erase and reinstall every receipt is newer than the setup, so this stays nil.
    public static func madeAround(receiptDates: [Date], setup: Date?) -> Date? {
        guard let setup, let oldest = receiptDates.min(), oldest < setup.addingTimeInterval(-86_400) else { return nil }
        return oldest
    }

    /// A NUL-padded registry string (`product-name`, `model`) as text.
    public static func registryString(_ v: Any?) -> String? {
        let s: String? =
            switch v {
            case let d as Data: String(decoding: d.prefix { $0 != 0 }, as: UTF8.self)
            case let s as String: s
            default: nil
            }
        return s.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
    }
}

public enum HealthWords {
    /// "2 years, 3 months", "5 months", "12 days".
    public static func span(from: Date, to: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: from, to: to)
        func unit(_ n: Int, _ w: String) -> String { "\(n) \(w)\(n == 1 ? "" : "s")" }
        let y = max(0, c.year ?? 0), m = max(0, c.month ?? 0), d = max(0, c.day ?? 0)
        if y == 0 && m == 0 { return unit(d, "day") }
        return [y > 0 ? unit(y, "year") : nil, m > 0 ? unit(m, "month") : nil].compactMap { $0 }.joined(separator: ", ")
    }

    /// "3 days, 4 hours", "5 hours", "12 minutes".
    public static func uptime(_ t: TimeInterval) -> String {
        let mins = Int(t / 60), h = mins / 60, d = h / 24
        func unit(_ n: Int, _ w: String) -> String { "\(n) \(w)\(n == 1 ? "" : "s")" }
        if d > 0 { return h % 24 > 0 ? "\(unit(d, "day")), \(unit(h % 24, "hour"))" : unit(d, "day") }
        return h > 0 ? unit(h, "hour") : unit(mins, "minute")
    }
}

// MARK: - CPU, coverage

public struct CPUUsage: Codable, Sendable, Equatable {
    public var now: Double?
    /// Mean of the samples the app kept over the last 24 hours; nil with no samples.
    public var average24h: Double?
    public var samples: Int
    public init(now: Double?, average24h: Double?, samples: Int) {
        self.now = now
        self.average24h = average24h
        self.samples = samples
    }
}

public struct Coverage: Codable, Sendable, Equatable {
    /// Apple's label from macOS's own cache: "Limited Warranty", "AppleCare+", "Coverage Expired".
    public var label: String?
    public var theftAndLoss: Bool?
    /// Apple's page, for a "Check in browser" button. We never call it ourselves.
    public var checkURL: String
    public static let appleCoverageURL = "https://checkcoverage.apple.com"
    public init(label: String?, theftAndLoss: Bool?, checkURL: String = Coverage.appleCoverageURL) {
        self.label = label
        self.theftAndLoss = theftAndLoss
        self.checkURL = checkURL
    }

    /// One `coverageDetails/<serial>.json` file. The file's serial must match this Mac's.
    public static func parse(_ data: Data, serial: String) -> Coverage {
        guard let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            (d["serialNumber"] as? String) == serial,
            let label = (d["coverageLabel"] as? String).flatMap({ $0.isEmpty ? nil : $0 })
        else { return Coverage(label: nil, theftAndLoss: nil) }
        return Coverage(label: label, theftAndLoss: d["hasTheftAndLossBenefit"] as? Bool)
    }
}

// MARK: - Backups

/// Time Machine's backup disks, from `tmutil destinationinfo -X` (no root, no Full Disk Access). The date of the
/// last backup needs both (`tmutil latestbackup`), so it is not read.
public struct Backups: Codable, Sendable, Equatable {
    /// How many backup disks Time Machine has; 0 when it has none.
    public var count: Int
    /// Their names as Finder shows them, when tmutil gives one.
    public var names: [String]
    public init(count: Int, names: [String] = []) {
        self.count = count
        self.names = names
    }

    /// Nil when the output is not a plist (tmutil missing or failed): the row is dropped, nothing guessed.
    /// With no disk set up tmutil prints an empty dictionary.
    public static func parse(destinationInfo output: String) -> Backups? {
        guard let d = (try? PropertyListSerialization.propertyList(from: Data(output.utf8), format: nil)) as? [String: Any]
        else { return nil }
        let list = d["Destinations"] as? [[String: Any]] ?? []
        return Backups(count: list.count, names: list.compactMap { ($0["Name"] as? String).flatMap { $0.isEmpty ? nil : $0 } })
    }
}

// MARK: - Protection

/// macOS's four built-in guards, each from its own tool's status line (no root). Nil when the tool said nothing we know.
/// Status only: nothing is scanned or changed.
public struct Protection: Codable, Sendable, Equatable {
    public var fileVault: Bool?
    public var firewall: Bool?
    public var sip: Bool?
    public var gatekeeper: Bool?
    public init(fileVault: Bool? = nil, firewall: Bool? = nil, sip: Bool? = nil, gatekeeper: Bool? = nil) {
        self.fileVault = fileVault
        self.firewall = firewall
        self.sip = sip
        self.gatekeeper = gatekeeper
    }

    public enum Guard: Sendable { case fileVault, gatekeeper, sip }

    /// The guards read as off. An unread one is not "off", and neither is the firewall: macOS ships with it off.
    public var missing: [Guard] {
        [(Guard.fileVault, fileVault), (.gatekeeper, gatekeeper), (.sip, sip)].filter { $0.1 == false }.map(\.0)
    }

    /// `fdesetup status`: "FileVault is On." (also "On, but needs to be restarted to finish"), "FileVault is Off.",
    /// "Encryption in progress: ...", "Decryption in progress: ...". Off until a pending restart turns it on.
    public static func fileVault(_ out: String) -> Bool? {
        if out.contains("FileVault is On") || out.contains("Encryption in progress") { return true }
        if out.contains("FileVault is Off") || out.contains("Decryption in progress") { return false }
        return nil
    }

    /// `socketfilterfw --getglobalstate`: "Firewall is enabled. (State = 1)", "... block all ...", "Firewall is disabled."
    public static func firewall(_ out: String) -> Bool? {
        if out.contains("Firewall is enabled") || out.contains("block all") { return true }
        if out.contains("Firewall is disabled") { return false }
        return nil
    }

    /// `csrutil status`: "enabled." or "disabled."; a custom configuration has parts turned off, so it is not on.
    public static func sip(_ out: String) -> Bool? {
        guard let status = out.components(separatedBy: "System Integrity Protection status:").dropFirst().first else { return nil }
        let s = status.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("enabled") { return true }
        if s.hasPrefix("disabled") || s.contains("Custom Configuration") { return false }
        return nil
    }

    /// `spctl --status`: "assessments enabled" or "assessments disabled".
    public static func gatekeeper(_ out: String) -> Bool? {
        if out.contains("assessments enabled") { return true }
        if out.contains("assessments disabled") { return false }
        return nil
    }
}
