import Foundation
import IOKit

/// One connected Bluetooth device's charge, for the small rings on Status's Battery card. Read-only and local:
/// HID accessories from their IOKit registry entries, AirPods and other devices from `system_profiler`'s JSON.
/// Nothing is read unless Status is on screen, and then at most once a minute.
struct AccessoryRing: Identifiable, Equatable {
    var name: String
    /// 0...100: the device's main charge, or an AirPod's left one when there is no main.
    var percent: Int
    var left: Int?
    var right: Int?
    var casePercent: Int?
    var charging = false
    var id: String { name }

    /// The SF Symbol inside the ring.
    var symbol: String {
        let n = name.lowercased()
        if n.contains("airpods pro") { return "airpodspro" }
        if n.contains("airpods") { return "airpods" }
        if n.contains("iphone") { return "iphone" }
        if n.contains("ipad") { return "ipad" }
        if n.contains("trackpad") { return "rectangle.and.hand.point.up.left" }
        if n.contains("mouse") { return "magicmouse" }
        if n.contains("keyboard") { return "keyboard" }
        return "dot.radiowaves.left.and.right"
    }

    /// Under twenty percent wants attention.
    var low: Bool { percent < 20 }

    /// "AirPods Pro · L 80% · R 75% · Case 40%", or "Magic Trackpad · 64%" for a single charge.
    /// Charging says so after the name ("Magic Keyboard · Charging · 88%"), never as a bolt alone.
    var tooltip: String {
        var parts = [name]
        if charging { parts.append("Charging") }
        if let left, let right {
            parts.append("L \(left)%")
            parts.append("R \(right)%")
            if let casePercent { parts.append("Case \(casePercent)%") }
            return parts.joined(separator: " · ")
        }
        if let casePercent, left == nil, right == nil {
            parts.append("Case \(casePercent)%")
        }
        parts.append("\(percent)%")
        return parts.joined(separator: " · ")
    }
}

enum AccessoryRings {
    /// AirPods first, then iPhone and iPad, then keyboards, mice, trackpads, then anything else; by name
    /// within a kind. The phones rank ahead of the pointing devices so they stay inside the three shown
    /// rings on a day when everything reports at once.
    static func ordered(_ rings: [AccessoryRing]) -> [AccessoryRing] {
        func rank(_ ring: AccessoryRing) -> Int {
            let n = ring.name.lowercased()
            if n.contains("airpods") { return 0 }
            if n.contains("iphone") || n.contains("ipad") { return 1 }
            if n.contains("keyboard") { return 2 }
            if n.contains("mouse") { return 3 }
            if n.contains("trackpad") { return 4 }
            return 5
        }
        return rings.sorted { (rank($0), $0.name) < (rank($1), $1.name) }
    }

    /// Both sources by device name; the profiler's entry wins (it carries AirPods' buds and case), but a charge
    /// either source saw keeps the ring charging.
    static func merge(profiler: [AccessoryRing], hid: [AccessoryRing]) -> [AccessoryRing] {
        var byName: [String: AccessoryRing] = [:]
        for ring in hid { byName[ring.name] = ring }
        for ring in profiler {
            var merged = ring
            if let hidRing = byName[ring.name] { merged.charging = ring.charging || hidRing.charging }
            byName[ring.name] = merged
        }
        return ordered(Array(byName.values))
    }

    // MARK: Parsing

    /// "80%" as 80; nil for anything else. Values outside 0...100 are not charges.
    static func percent(_ value: Any?) -> Int? {
        guard let text = value as? String else {
            return (value as? NSNumber).flatMap { (0...100).contains($0.intValue) ? $0.intValue : nil }
        }
        var digits = text.trimmingCharacters(in: .whitespaces)
        if digits.hasSuffix("%") { digits = String(digits.dropLast()) }
        guard let n = Int(digits), (0...100).contains(n) else { return nil }
        return n
    }

    /// Connected devices from `system_profiler SPBluetoothDataType -json`. Devices that are only paired are
    /// skipped even when the profiler still reports a cached charge for them.
    static func parseProfiler(_ data: Data) -> [AccessoryRing] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let types = root["SPBluetoothDataType"] as? [[String: Any]],
            let connected = types.first?["device_connected"] as? [[String: Any]]
        else { return [] }
        return connected.compactMap { entry in
            guard let (name, anyInfo) = entry.first(where: { $0.value is [String: Any] }),
                let info = anyInfo as? [String: Any]
            else { return nil }
            return ring(name: name, info: info)
        }
    }

    private static func ring(name: String, info: [String: Any]) -> AccessoryRing? {
        let main = percent(info["device_batteryLevelMain"])
        let left = percent(info["device_batteryLevelLeft"])
        let right = percent(info["device_batteryLevelRight"])
        let casePercent = percent(info["device_batteryLevelCase"])
        guard let percent = main ?? left ?? right ?? casePercent else { return nil }
        return AccessoryRing(
            name: name, percent: percent, left: left, right: right, casePercent: casePercent,
            charging: charging(info))
    }

    /// An explicit charging flag, when a source states one. `BatteryStatusFlags` is not decoded: its bits are
    /// not public, and a guessed bolt would be a wrong answer.
    private static func charging(_ info: [String: Any]) -> Bool {
        for key in ["Charging", "IsCharging", "device_charging"] {
            if let flag = info[key] as? Bool, flag { return true }
            if let flag = info[key] as? String, flag.lowercased() == "true" { return true }
        }
        return false
    }

    /// One HID registry entry's properties: a Bluetooth accessory with a product name and a charge.
    /// The built-in keyboard and trackpad (Transport "FIFO") are not accessories and never become a ring.
    static func parseHID(_ properties: [String: Any]) -> AccessoryRing? {
        if let transport = properties["Transport"] as? String, transport != "Bluetooth" { return nil }
        guard let name = properties["Product"] as? String, !name.isEmpty,
            let percent = (properties["BatteryPercent"] as? NSNumber).flatMap({ (0...100).contains($0.intValue) ? $0.intValue : nil })
        else { return nil }
        return AccessoryRing(name: name, percent: percent, charging: charging(properties))
    }

    // MARK: Reading (call off the main thread)

    /// Every Bluetooth HID accessory that reports a charge. Entries need no name or no charge are skipped.
    static func readHID() -> [AccessoryRing] {
        var iterator: io_iterator_t = 0
        guard
            IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"), &iterator)
                == kIOReturnSuccess
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var out: [AccessoryRing] = []
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            var properties: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(entry, &properties, kCFAllocatorDefault, 0) == kIOReturnSuccess,
                let dict = properties?.takeRetainedValue() as? [String: Any], let ring = parseHID(dict),
                !out.contains(where: { $0.name == ring.name })
            {
                out.append(ring)
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }
        return out
    }

    /// Connected devices from `system_profiler`. Blocks for about a second; call off the main thread.
    static func readProfiler() -> [AccessoryRing] {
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
}
