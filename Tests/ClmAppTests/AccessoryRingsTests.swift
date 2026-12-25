// Bluetooth accessory rings: parsing system_profiler's JSON and HID properties from fixtures. Nothing real is read.
import AppKit
import Foundation
import SwiftUI
import Testing

@testable import ClmApp

private func fixture() throws -> Data {
    let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/bluetooth.json")
    return try Data(contentsOf: url)
}

@Test func profilerJSONGivesConnectedDevicesAndSkipsTheRest() throws {
    let rings = AccessoryRings.parseProfiler(try fixture())
    #expect(
        rings.map(\.name) == ["AirPods Pro", "Magic Trackpad", "Magic Keyboard"],
        "the light with no charge and the paired AirPods are not rings")
    let airpods = rings[0]
    #expect(airpods.left == 80 && airpods.right == 75 && airpods.casePercent == 40)
    #expect(airpods.percent == 80, "the left bud stands in when there is no main charge")
    #expect(airpods.charging == false)
    #expect(rings[2].charging == true, "an explicit charging flag is kept")
}

@Test func profilerJSONThatIsNotThatJSONGivesNothing() {
    #expect(AccessoryRings.parseProfiler(Data("{}".utf8)).isEmpty)
    #expect(AccessoryRings.parseProfiler(Data("not json".utf8)).isEmpty)
    #expect(
        AccessoryRings.parseProfiler(
            Data(#"{"SPBluetoothDataType": [{"device_connected": [{"X": {"device_batteryLevelMain": "full"}}]}]}"#.utf8)
        ).isEmpty,
        "a charge that is not a percent is no ring")
}

@Test func hidEntriesBecomeRingsOnlyForBluetoothAccessories() {
    let trackpad: [String: Any] = [
        "Product": "Magic Trackpad", "BatteryPercent": NSNumber(value: 64), "Transport": "Bluetooth",
        "BatteryStatusFlags": NSNumber(value: 5),
    ]
    #expect(AccessoryRings.parseHID(trackpad) == AccessoryRing(name: "Magic Trackpad", percent: 64))
    #expect(
        AccessoryRings.parseHID([
            "Product": "Apple Internal Keyboard / Trackpad", "BatteryPercent": NSNumber(value: 100), "Transport": "FIFO",
        ]) == nil,
        "the built-in keyboard is not an accessory")
    #expect(AccessoryRings.parseHID(["Product": "", "BatteryPercent": NSNumber(value: 100), "Transport": "Bluetooth"]) == nil)
    #expect(AccessoryRings.parseHID(["Product": "Magic Mouse", "BatteryPercent": NSNumber(value: 140), "Transport": "Bluetooth"]) == nil)
    #expect(AccessoryRings.parseHID(["Product": "Magic Mouse", "Transport": "Bluetooth"]) == nil)
    let charging: [String: Any] = [
        "Product": "Magic Keyboard", "BatteryPercent": NSNumber(value: 88), "Transport": "Bluetooth", "Charging": true,
    ]
    #expect(AccessoryRings.parseHID(charging)?.charging == true)
}

@Test func mergeKeepsOneRingPerDeviceAndEitherCharging() {
    let profiler = [AccessoryRing(name: "Magic Trackpad", percent: 64)]
    let hid = [AccessoryRing(name: "Magic Trackpad", percent: 63, charging: true), AccessoryRing(name: "Magic Mouse", percent: 41)]
    let merged = AccessoryRings.merge(profiler: profiler, hid: hid)
    #expect(merged.map(\.name) == ["Magic Mouse", "Magic Trackpad"], "mice before trackpads, as ordered")
    #expect(merged.first { $0.name == "Magic Trackpad" }?.percent == 64, "the profiler’s charge wins")
    #expect(merged.first { $0.name == "Magic Trackpad" }?.charging == true, "either source charging is enough")
}

@Test func tooltipsAndSymbolsSayWhatTheRingShows() {
    let airpods = AccessoryRing(name: "AirPods Pro", percent: 80, left: 80, right: 75, casePercent: 40)
    #expect(airpods.tooltip == "AirPods Pro · L 80% · R 75% · Case 40%")
    #expect(airpods.symbol == "airpodspro")
    #expect(AccessoryRing(name: "AirPods", percent: 50).symbol == "airpods")
    #expect(AccessoryRing(name: "iPad (103)", percent: 100).symbol == "ipad")
    #expect(AccessoryRing(name: "iPhone Vadim (2)", percent: 71).symbol == "iphone")
    #expect(AccessoryRing(name: "Magic Trackpad", percent: 64).tooltip == "Magic Trackpad · 64%")
    #expect(AccessoryRing(name: "Magic Trackpad", percent: 64).symbol == "rectangle.and.hand.point.up.left")
    #expect(AccessoryRing(name: "Magic Mouse", percent: 41).symbol == "magicmouse")
    #expect(AccessoryRing(name: "Magic Keyboard", percent: 88).symbol == "keyboard")
    #expect(AccessoryRing(name: "Some Speaker", percent: 30).symbol == "dot.radiowaves.left.and.right")
    #expect(AccessoryRing(name: "Magic Mouse", percent: 19).low == true)
    #expect(AccessoryRing(name: "Magic Mouse", percent: 20).low == false)
}

@Test func chargingRingsDrawGreenAndOthersKeepTheScale() throws {
    let system = try #require(NSAppearance(named: .darkAqua))
    func resolvedTone(_ color: Color) -> NSColor {
        var out = NSColor.gray
        system.performAsCurrentDrawingAppearance { out = NSColor(color).usingColorSpace(.sRGB) ?? .gray }
        return out
    }
    func sameTone(_ a: NSColor, _ b: NSColor) -> Bool {
        abs(a.redComponent - b.redComponent) < 0.001 && abs(a.greenComponent - b.greenComponent) < 0.001
            && abs(a.blueComponent - b.blueComponent) < 0.001
    }
    let green = resolvedTone(Look.statusBatteryGreen)
    #expect(green.greenComponent > green.redComponent && green.greenComponent > green.blueComponent, "the battery green is green")
    let charging = resolvedTone(AccessoryRingBadge.tone(for: AccessoryRing(name: "Magic Keyboard", percent: 88, charging: true)))
    #expect(sameTone(charging, green), "a charging ring draws in battery green, not the scale's blue")
    let lowCharging = resolvedTone(AccessoryRingBadge.tone(for: AccessoryRing(name: "Magic Mouse", percent: 10, charging: true)))
    #expect(sameTone(lowCharging, green), "charging is green even where the scale alone would warn coral")
    let plain = resolvedTone(AccessoryRingBadge.tone(for: AccessoryRing(name: "Magic Trackpad", percent: 88)))
    #expect(!sameTone(plain, green), "a ring that is not charging keeps the scale's color")
}

@Test func connectedPhonesBecomeRingsAndDisconnectedOnesDoNot() {
    let connected = #"""
        {"SPBluetoothDataType": [{"device_connected": [
            {"iPad (103)": {"device_batteryLevelMain": "100%"}},
            {"iPhone Vadim (2)": {"device_batteryLevelMain": "71%"}}]}]}
        """#
    let rings = AccessoryRings.parseProfiler(Data(connected.utf8))
    #expect(rings.map(\.name) == ["iPad (103)", "iPhone Vadim (2)"], "a connected phone reporting its charge is a ring")
    #expect(rings.map(\.percent) == [100, 71])
    let disconnected = #"""
        {"SPBluetoothDataType": [{"device_connected": [], "device_not_connected": [
            {"iPad (103)": {"device_batteryLevelMain": "100%"}}]}]}
        """#
    #expect(
        AccessoryRings.parseProfiler(Data(disconnected.utf8)).isEmpty,
        "a disconnected phone's last-seen charge is stale, so it is no ring")
}

@Test func phonesRankAfterAirPods() {
    let rings = [
        AccessoryRing(name: "Magic Trackpad", percent: 64),
        AccessoryRing(name: "Magic Keyboard", percent: 88),
        AccessoryRing(name: "iPhone Vadim (2)", percent: 71),
        AccessoryRing(name: "AirPods Pro", percent: 80),
        AccessoryRing(name: "iPad (103)", percent: 100),
    ]
    let ordered = AccessoryRings.ordered(rings)
    #expect(
        ordered.map(\.name) == ["AirPods Pro", "iPad (103)", "iPhone Vadim (2)", "Magic Keyboard", "Magic Trackpad"],
        "phones come after AirPods and ahead of the pointing devices")
}
