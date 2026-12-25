import Foundation
import Testing
@testable import CleanKit

// Fixtures captured from a MacBook Pro M5 on macOS 27.2.1 (`ioreg -r -c AppleSmartBattery -a`,
// IOPS, `diskutil info -plist /`), trimmed to the keys we read. Serials removed.
nonisolated(unsafe) private let m5Smart: [String: Any] = [
    "BatteryInstalled": true, "CycleCount": 133, "DesignCycleCount9C": 1000, "MaxCapacity": 100, "CurrentCapacity": 100,
    "ExternalConnected": true, "IsCharging": false, "FullyCharged": true,
    "AdapterDetails": ["Watts": 68, "Description": "pd charger"],
    "BatteryData": [
        "DesignCapacity": 6249, "NominalChargeCapacity": 5856, "AppleRawMaxCapacity": 5704, "MaxCapacity": 100, "CurrentCapacity": 100,
    ],
]
nonisolated(unsafe) private let m5PS: [String: Any] = [
    "Type": "InternalBattery", "Is Present": true, "Is Charging": false, "Is Charged": true, "Current Capacity": 100,
    "Max Capacity": 100, "Power Source State": "AC Power", "DesignCycleCount": 300,
]

@Test func batteryFromMacOS27Layout() throws {
    let b = try #require(BatteryHealth.parse(smart: m5Smart, ps: m5PS))
    #expect(b.cycles == 133 && b.designCycles == 1000)
    #expect(b.designCapacity == 6249 && b.maxCapacity == 5856)
    #expect(b.healthPercent == 94)  // System Settings shows 94% on this Mac
    #expect(b.verdict == .good && b.appleCondition == nil)
    #expect(b.charge == .charged && b.chargePercent == 100 && b.chargerWatts == 68)
}

@Test func batteryFromOlderTopLevelLayoutOnBattery() throws {
    // Older macOS (and Intel) keep capacities at the top level, and MaxCapacity in mAh.
    let smart: [String: Any] = [
        "CycleCount": 812, "DesignCapacity": 5103, "AppleRawMaxCapacity": 4300, "MaxCapacity": 4300, "CurrentCapacity": 2150,
        "ExternalConnected": false, "IsCharging": false, "AdapterDetails": ["Watts": 0],
    ]
    let b = try #require(BatteryHealth.parse(smart: smart, ps: nil))
    #expect(b.healthPercent == 84 && b.verdict == .someWear)
    #expect(b.charge == .onBattery && b.chargePercent == 50 && b.chargerWatts == nil)
    #expect(b.designCycles == nil)
}

@Test func appleConditionWinsOverCapacity() throws {
    var ps = m5PS
    ps["BatteryHealthCondition"] = "Check Battery"
    let b = try #require(BatteryHealth.parse(smart: m5Smart, ps: ps))
    #expect(b.verdict == .serviceRecommended && b.appleCondition == "Check Battery")

    var worn = m5Smart
    worn["BatteryData"] = ["DesignCapacity": 6249, "NominalChargeCapacity": 4800]
    #expect(BatteryHealth.parse(smart: worn, ps: m5PS)?.verdict == .worn)  // 77%: our reading, not Apple's
    var failed = m5Smart
    failed["PermanentFailureStatus"] = 1
    #expect(BatteryHealth.parse(smart: failed, ps: m5PS)?.verdict == .serviceRecommended)
}

@Test func desktopHasNoBatteryAndMissingKeysNeverCrash() throws {
    #expect(BatteryHealth.parse(smart: [:], ps: nil) == nil)
    #expect(BatteryHealth.parse(smart: ["BatteryInstalled": false], ps: nil) == nil)
    let bare = try #require(BatteryHealth.parse(smart: ["CycleCount": "junk"], ps: nil))
    #expect(bare.cycles == nil && bare.healthPercent == nil && bare.verdict == .unknown && bare.charge == nil)
    #expect(BatteryHealth.parse(smart: ["DesignCapacity": 0, "NominalChargeCapacity": 10], ps: nil)?.healthPercent == nil)
}

@Test func pluggedInNotChargingAndCharging() {
    var s = m5Smart
    s["FullyCharged"] = false
    #expect(BatteryHealth.parse(smart: s, ps: nil)?.charge == .pluggedIn)
    s["IsCharging"] = true
    #expect(BatteryHealth.parse(smart: s, ps: nil)?.charge == .charging)
}

@Test func smartStatusFromDiskutil() {
    #expect(SmartStatus.parse(diskutil: ["SMARTStatus": "Verified", "DeviceIdentifier": "disk3s1s1"]) == .verified)
    #expect(SmartStatus.parse(diskutil: ["SMARTStatus": "Failing"]) == .failing)
    #expect(SmartStatus.parse(diskutil: ["SMARTStatus": "Not Supported"]) == .notSupported)
    #expect(SmartStatus.parse(diskutil: [:]) == .unknown)
}

@Test func memoryPressureAndHeatWords() {
    #expect(MemoryPressure(kernelLevel: 1) == .normal)
    #expect(MemoryPressure(kernelLevel: 2) == .busy)
    #expect(MemoryPressure(kernelLevel: 4) == .tight)
    #expect(MemoryPressure(kernelLevel: 0) == nil)
    #expect(Heat(.nominal) == .nominal && Heat(.serious) == .hot)
}

@Test func coverageReadsOnlyThisMacsFile() {
    // Shape of macOS's coverageDetails cache, with a made-up serial.
    let json = Data(
        #"{"serialNumber":"TESTSERIAL1","coverageLabel":"Limited Warranty","hasTheftAndLossBenefit":false,"coverageHash":"x"}"#.utf8)
    let c = Coverage.parse(json, serial: "TESTSERIAL1")
    #expect(c.label == "Limited Warranty" && c.theftAndLoss == false && c.checkURL == "https://checkcoverage.apple.com")
    #expect(Coverage.parse(json, serial: "OTHER").label == nil)
    #expect(Coverage.parse(Data("not json".utf8), serial: "TESTSERIAL1").label == nil)
}

@Test func identityHelpers() {
    let setup = Date(timeIntervalSince1970: 1_761_491_442)  // 2025-10-26
    let factory = setup.addingTimeInterval(-9 * 86_400)
    #expect(MacIdentity.madeAround(receiptDates: [setup.addingTimeInterval(60), factory], setup: setup) == factory)
    // After an erase and reinstall every receipt is about as new as the setup: no guess.
    #expect(MacIdentity.madeAround(receiptDates: [setup.addingTimeInterval(-600)], setup: setup) == nil)
    #expect(MacIdentity.madeAround(receiptDates: [factory], setup: nil) == nil)
    #expect(MacIdentity.registryString(Data("MacBook Pro (14-inch, M5)\0\0".utf8)) == "MacBook Pro (14-inch, M5)")
    #expect(MacIdentity.registryString(Data([0, 0])) == nil && MacIdentity.registryString(42) == nil)
}

@Test func plainWords() {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    let from = cal.date(from: DateComponents(year: 2024, month: 9, day: 1))!
    func at(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d))! }
    #expect(HealthWords.span(from: from, to: at(2026, 12, 9), calendar: cal) == "2 years, 3 months")
    #expect(HealthWords.span(from: from, to: at(2025, 9, 1), calendar: cal) == "1 year")
    #expect(HealthWords.span(from: from, to: at(2024, 9, 13), calendar: cal) == "12 days")
    #expect(HealthWords.uptime(3 * 86_400 + 4 * 3600) == "3 days, 4 hours")
    #expect(HealthWords.uptime(3600) == "1 hour" && HealthWords.uptime(720) == "12 minutes")
}

@Test func cpuUsageFromTicks() {
    let a = CPUTicks(user: 100, system: 50, idle: 800, nice: 0)
    let b = CPUTicks(user: 160, system: 70, idle: 920, nice: 0)
    #expect(CPUTicks.usage(from: a, to: b) == 0.4)
    #expect(CPUTicks.usage(from: a, to: a) == nil)
    #expect(CPUTicks.usage(from: b, to: a) == nil)  // counters went back: no answer
}

/// Reads this Mac's own counters: the one part of the CPU reading that needs a live machine.
@Test func cpuTicksReadOnThisMac() {
    #expect(CPUTicks.read() != nil)
}

@Test func sampleStoreKeepsOnePerFiveMinutesFor24Hours() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clm-cpu-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = CPUSampleStore(url: dir.appendingPathComponent("cpu.json"))
    #expect(store.average().value == nil)
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    #expect(try store.record(0.2, at: t0))
    #expect(try store.record(0.9, at: t0.addingTimeInterval(120)) == false)  // too soon
    #expect(try store.record(0.4, at: t0.addingTimeInterval(300)))
    let avg = store.average(now: t0.addingTimeInterval(600))
    #expect(avg.samples == 2 && abs((avg.value ?? 0) - 0.3) < 1e-9)
    // A day later the old samples drop out of the window and the file.
    #expect(try store.record(1.5, at: t0.addingTimeInterval(86_500)))
    #expect(store.load().count == 2)
    #expect(store.average(now: t0.addingTimeInterval(86_500)).value == 0.7)  // 0.4 and 1.0 (clamped)
}

// MARK: - Backups

@Test func backupsParseTmutilDestinationInfo() {
    // Captured on macOS 27.2.1 with no backup disk: an empty dictionary.
    let none = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
        </dict>
        </plist>
        """
    #expect(Backups.parse(destinationInfo: none) == Backups(count: 0))
    // Shape with a disk: key names from tmutil itself (Destinations, Name, Kind, MountPoint, ID).
    let one = """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict><key>Destinations</key><array>
        <dict><key>ID</key><string>A1B2</string><key>Kind</key><string>Local</string><key>Name</key><string>Backups</string></dict>
        <dict><key>ID</key><string>C3D4</string><key>Kind</key><string>Network</string></dict>
        </array></dict></plist>
        """
    #expect(Backups.parse(destinationInfo: one) == Backups(count: 2, names: ["Backups"]))
    #expect(Backups.parse(destinationInfo: "") == nil)
    #expect(Backups.parse(destinationInfo: "tmutil: No destinations configured.") == nil)
}

// MARK: - Protection

@Test func protectionReadsEachToolsStatusLine() {
    // Strings from macOS 27.2.1's fdesetup, socketfilterfw, csrutil and spctl.
    #expect(Protection.fileVault("FileVault is On.\n") == true)
    #expect(Protection.fileVault("FileVault is On, but needs to be restarted to finish.") == true)
    #expect(Protection.fileVault("Encryption in progress: Percent completed = 40") == true)
    #expect(Protection.fileVault("FileVault is Off.") == false)
    #expect(Protection.fileVault("FileVault is Off, but will be enabled after the next restart.") == false)
    #expect(Protection.fileVault("") == nil)
    #expect(Protection.firewall("Firewall is enabled. (State = 1)") == true)
    #expect(Protection.firewall("Firewall is set to block all non-essential incoming connections") == true)
    #expect(Protection.firewall("Firewall is disabled. (State = 0)") == false)
    #expect(Protection.firewall("") == nil)
    #expect(Protection.sip("System Integrity Protection status: enabled.") == true)
    #expect(Protection.sip("System Integrity Protection status: disabled.") == false)
    #expect(Protection.sip("System Integrity Protection status: unknown (Custom Configuration).\n\nConfiguration:") == false)
    #expect(Protection.sip("") == nil)
    #expect(Protection.gatekeeper("assessments enabled") == true)
    #expect(Protection.gatekeeper("assessments disabled") == false)
    #expect(Protection.gatekeeper("") == nil)
}

@Test func systemSettingsMaximumCapacityWins() throws {
    // Same M5 later: NominalChargeCapacity drifted to 5640 (90%), System Settings still said 94%.
    var smart = m5Smart
    smart["BatteryData"] = ["DesignCapacity": 6249, "NominalChargeCapacity": 5640, "AppleRawMaxCapacity": 5488]
    #expect(BatteryHealth.parse(smart: smart, ps: m5PS)?.healthPercent == 90)
    #expect(BatteryHealth.parse(smart: smart, ps: m5PS, appleMaximum: 94)?.healthPercent == 94)
    #expect(BatteryHealth.parse(smart: smart, ps: m5PS, appleMaximum: 0)?.healthPercent == 90)  // nonsense ignored
}

@Test func appleMaximumFromSystemProfiler() {
    // `system_profiler SPPowerDataType -json`, trimmed, from the same Mac.
    let json = """
        {"SPPowerDataType":[{"_name":"spbattery_information","sppower_battery_health_info":{
        "sppower_battery_cycle_count":133,"sppower_battery_health":"Good",
        "sppower_battery_health_maximum_capacity":"94%"}},{"_name":"sppower_information"}]}
        """
    #expect(BatteryHealth.appleMaximum(profilerJSON: Data(json.utf8)) == 94)
    #expect(BatteryHealth.appleMaximum(profilerJSON: Data(#"{"SPPowerDataType":[{"_name":"x"}]}"#.utf8)) == nil)
    #expect(BatteryHealth.appleMaximum(profilerJSON: Data("not json".utf8)) == nil)
}
