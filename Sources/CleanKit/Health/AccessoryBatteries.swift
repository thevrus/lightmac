// The charge of keyboards, mice and trackpads paired with this Mac, from their public IOKit registry entries, and of
// AirPods and other Bluetooth devices, from `system_profiler`'s JSON. Read-only; no private framework.
import Foundation

public struct AccessoryBattery: Sendable, Equatable, Identifiable {
    public var name: String
    /// 0...100: the device's main charge, or an AirPod's left one when there is no main.
    public var percent: Int
    public var left: Int?
    public var right: Int?
    public var casePercent: Int?
    public var charging = false
    public var id: String { name }
    public init(name: String, percent: Int, left: Int? = nil, right: Int? = nil, casePercent: Int? = nil, charging: Bool = false) {
        self.name = name
        self.percent = percent
        self.left = left
        self.right = right
        self.casePercent = casePercent
        self.charging = charging
    }

    /// The name without its owner's possessive ("Alex’s AirPods Pro" reads "AirPods Pro").
    public var displayName: String {
        let parts = name.split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2, parts[0].hasSuffix("’s") || parts[0].hasSuffix("'s") else { return name }
        return parts[1]
    }

    /// "AirPods Pro: left 78%, right 78%, case 100%", or "Magic Trackpad: 64%".
    public var line: String {
        if let left, let right {
            var s = "\(displayName): left \(left)%, right \(right)%"
            if let casePercent { s += ", case \(casePercent)%" }
            return s + (charging ? ", charging" : "")
        }
        if let casePercent, left == nil, right == nil {
            return "\(displayName): case \(casePercent)%" + (charging ? ", charging" : "")
        }
        return "\(displayName): \(percent)%" + (charging ? ", charging" : "")
    }

    /// Under twenty percent on the device (or either bud) wants attention soon.
    public var low: Bool { !charging && min(percent, left ?? 100, right ?? 100) < 20 }
}

public enum AccessoryBatteries {
    /// From one registry entry's properties: "Product" and "BatteryPercent". Nil for an entry without both.
    public static func parse(_ properties: [String: Any]) -> AccessoryBattery? {
        guard let name = properties["Product"] as? String, !name.isEmpty,
            let percent = (properties["BatteryPercent"] as? NSNumber)?.intValue, (0...100).contains(percent)
        else { return nil }
        return AccessoryBattery(name: name, percent: percent)
    }

    /// Every paired accessory that reports a charge, each name once.
    public static func read() -> [AccessoryBattery] {
        var out: [AccessoryBattery] = []
        for battery in Registry.all(service: "AppleDeviceManagementHIDEventService").compactMap(parse)
        where !out.contains(where: { $0.name == battery.name }) {
            out.append(battery)
        }
        return out
    }

    // MARK: - system_profiler (AirPods, and every other connected Bluetooth device)

    /// "80%" as 80; nil for anything else. Values outside 0...100 are not charges.
    static func percent(_ value: Any?) -> Int? {
        guard let text = value as? String else {
            return (value as? NSNumber).flatMap { (0...100).contains($0.intValue) ? $0.intValue : nil }
        }
        var digits = text.trimmingCharacters(in: .whitespaces)
        if digits.hasSuffix("%") { digits = String(digits.dropLast()) }
        guard let n = Int(digits.trimmingCharacters(in: .whitespaces)), (0...100).contains(n) else { return nil }
        return n
    }

    /// An explicit charging flag, when a source states one. Guessed flags would be a wrong answer.
    static func charging(_ info: [String: Any]) -> Bool {
        for key in ["Charging", "IsCharging", "device_charging"] {
            if let flag = info[key] as? Bool, flag { return true }
            if let flag = info[key] as? String, flag.lowercased() == "true" { return true }
        }
        return false
    }

    /// Connected devices from `system_profiler SPBluetoothDataType -json`. Devices that are only paired are
    /// skipped even when the profiler still reports a cached charge for them.
    public static func parseProfiler(_ data: Data) -> [AccessoryBattery] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let types = root["SPBluetoothDataType"] as? [[String: Any]],
            let connected = types.first?["device_connected"] as? [[String: Any]]
        else { return [] }
        return connected.compactMap { entry in
            guard let (name, anyInfo) = entry.first(where: { $0.value is [String: Any] }),
                let info = anyInfo as? [String: Any]
            else { return nil }
            let main = percent(info["device_batteryLevelMain"])
            let left = percent(info["device_batteryLevelLeft"])
            let right = percent(info["device_batteryLevelRight"])
            let casePercent = percent(info["device_batteryLevelCase"])
            guard let percent = main ?? left ?? right ?? casePercent else { return nil }
            return AccessoryBattery(
                name: name, percent: percent, left: left, right: right, casePercent: casePercent, charging: charging(info))
        }
    }

    /// Connected devices from `system_profiler`. Blocks for about a second; call off the main thread.
    public static func readProfiler() -> [AccessoryBattery] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return [] }
        return parseProfiler(data)
    }

    /// Every accessory that reports a charge, each name once: the profiler's entry wins (it carries AirPods'
    /// buds and case), but a charge either source saw keeps the device marked charging.
    public static func readAll() -> [AccessoryBattery] {
        var byName: [String: AccessoryBattery] = [:]
        for battery in read() { byName[battery.name] = battery }
        for battery in readProfiler() {
            var merged = battery
            if let known = byName[battery.name] { merged.charging = battery.charging || known.charging }
            byName[battery.name] = merged
        }
        return Array(byName.values)
    }
}
