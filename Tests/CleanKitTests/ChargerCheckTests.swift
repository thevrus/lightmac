// Is the cable enough: made-up readings around the ones measured on an M5 (65 W charger, 2026-12-22).
import Foundation
import Testing

@testable import CleanKit

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func smart(
    amps: Int, watts: Int = 65, arriving: Int = 64_503, percent: Int = 30, full: Bool = false, notCharging: Int = 0, slow: Int = 0,
    external: Bool = true
) -> [String: Any] {
    [
        "ExternalConnected": external, "FullyCharged": full, "Voltage": 11_064, "Amperage": NSNumber(value: Int64(amps)),
        "CurrentCapacity": percent, "MaxCapacity": 100, "AdapterDetails": ["Watts": watts],
        "PowerTelemetryData": ["SystemPowerIn": arriving, "SystemLoad": 44_442],
        "ChargerData": ["NotChargingReason": notCharging, "SlowChargingReason": slow],
        "BatteryData": ["AppleRawCurrentCapacity": 5486 * percent / 100, "AppleRawMaxCapacity": 5486],
    ]
}

/// The verdict of a charger that was already in when the readings began, after `seconds` of the same reading.
private func verdict(_ smart: [String: Any], after seconds: Double = 0) -> ChargerCheck.Verdict? {
    var c = ChargerCheck()
    for s in stride(from: 0, through: seconds, by: 30) { c.add(ChargerReading.parse(smart: smart), at: t0 + s) }
    return c.verdict
}

@Test func chargerReadingParsesTheRegistry() throws {
    let r = try #require(ChargerReading.parse(smart: smart(amps: 1800)))
    #expect(r.agreedWatts == 65 && r.arrivingWatts == 64.503 && r.percent == 30)
    #expect(abs(r.batteryWatts - 19.9) < 0.1)
    #expect(abs((r.hoursToFull ?? 0) - 2.13) < 0.01)
    #expect(ChargerReading.parse(smart: smart(amps: -900, external: false)) == nil)
    #expect(ChargerReading.parse(smart: [:]) == nil)
    // The registry keeps a negative current as an unsigned number.
    var raw = smart(amps: 0)
    raw["Amperage"] = NSNumber(value: UInt64(bitPattern: -2731))
    #expect(abs(try #require(ChargerReading.parse(smart: raw)).batteryWatts + 30.2) < 0.1)
}

@Test func chargerVerdicts() {
    #expect(verdict(smart(amps: 1800)) == .well)
    #expect(verdict(smart(amps: 400, watts: 30, arriving: 28_000), after: 120) == .slow)
    #expect(verdict(smart(amps: 400, watts: 30, arriving: 28_000), after: 90) == .checking, "not said on the first reading")
    #expect(verdict(smart(amps: 0, watts: 30, arriving: 29_000), after: 120) == .slow, "it only just carries the Mac")
    #expect(verdict(smart(amps: -900, watts: 15, arriving: 14_000), after: 120) == .notKeepingUp)
    #expect(verdict(smart(amps: 0, percent: 100, full: true)) == .enough)
    var unknown = smart(amps: 200)
    unknown["BatteryData"] = nil
    #expect(verdict(unknown) == .enough, "filling, but nobody knows how fast: never called fine")
    let less = ChargerReading(agreedWatts: 30, offeredWatts: 45, arrivingWatts: 29, batteryWatts: 1)
    #expect(!less.chargerIsTheLimit, "the Mac took less than was offered")
}

@Test func chargerIsNotBlamedForWhatMacOSDoes() {
    #expect(verdict(smart(amps: 200, arriving: 30_000, percent: 95)) == .well, "every battery fills slowly near full")
    #expect(verdict(smart(amps: 200, arriving: 30_000, percent: 50, slow: 1)) == .well, "slowed for heat")
    #expect(verdict(smart(amps: 0, arriving: 20_000, percent: 80, notCharging: 1)) == .enough, "a charge limit")
    #expect(verdict(smart(amps: -900, arriving: 0, percent: 90, notCharging: 1), after: 120) == .enough, "draining to a limit")
}

@Test func chargerWaitsForFreshFiguresAfterPlugging() {
    // As measured: for about a minute after the plug the battery still reads as draining and no power arrives.
    var c = ChargerCheck()
    c.add(nil, at: t0)
    #expect(c.verdict == nil)
    for s in stride(from: 3.0, through: 75, by: 3) {
        c.add(ChargerReading.parse(smart: smart(amps: -2731, arriving: 0)), at: t0 + s)
        #expect(c.verdict == .checking)
    }
    c.add(ChargerReading.parse(smart: smart(amps: 1800)), at: t0 + 93)
    #expect(c.verdict == .well)
    // Figures still old past the wait prove nothing by themselves: the drain is counted from the first fresh one.
    c = ChargerCheck()
    c.add(nil, at: t0)
    for s in stride(from: 3.0, through: 150, by: 3) { c.add(ChargerReading.parse(smart: smart(amps: -2731, arriving: 0)), at: t0 + s) }
    #expect(c.verdict == .checking)
    // No power at all, past any lag: the cable is dead.
    #expect(verdict(smart(amps: -2731, arriving: 0), after: 180) == .checking, "the wait, then not yet two minutes of drain")
    #expect(verdict(smart(amps: -2731, arriving: 0), after: 210) == .notKeepingUp)
}

@Test func chargerIgnoresAShortBurstAndStartsOverOnASwap() {
    var c = ChargerCheck()
    c.add(ChargerReading.parse(smart: smart(amps: 1800)), at: t0)
    c.add(ChargerReading.parse(smart: smart(amps: -500)), at: t0 + 60)
    #expect(c.verdict == .well, "a burst of work")
    c.add(ChargerReading.parse(smart: smart(amps: -500)), at: t0 + 180)
    #expect(c.verdict == .notKeepingUp)
    c.add(ChargerReading.parse(smart: smart(amps: 1800, watts: 96)), at: t0 + 183)
    #expect(c.verdict == .checking, "another charger")
    c.add(ChargerReading.parse(smart: smart(amps: 1800, watts: 96)), at: t0 + 900)
    #expect(c.verdict == .checking, "the Mac slept")
}

@Test func chargerIsNotCalledSlowForAShortBurst() {
    // An export on a charger that is fine: for some seconds nearly all its power goes to the work, not the battery.
    let burst = ChargerReading.parse(smart: smart(amps: 270, arriving: 64_000, percent: 50))
    var c = ChargerCheck()
    c.add(ChargerReading.parse(smart: smart(amps: 1800)), at: t0)
    for s in stride(from: 3.0, through: 60, by: 3) {
        c.add(burst, at: t0 + s)
        #expect(c.verdict == .well)
    }
    c.add(ChargerReading.parse(smart: smart(amps: 1800)), at: t0 + 63)
    c.add(burst, at: t0 + 66)
    c.add(burst, at: t0 + 180)
    #expect(c.verdict == .well, "the first burst is over: the count starts again")
    c.add(burst, at: t0 + 186)
    #expect(c.verdict == .slow, "two minutes of it is the charger")
    // Now draining, now filling a little: one shortage, not two short bursts.
    c = ChargerCheck()
    c.add(ChargerReading.parse(smart: smart(amps: 1800)), at: t0)
    c.add(ChargerReading.parse(smart: smart(amps: -500)), at: t0 + 60)
    c.add(burst, at: t0 + 120)
    #expect(c.verdict == .well)
    c.add(burst, at: t0 + 180)
    #expect(c.verdict == .slow)
}

@Test func chargerIsNamedOnlyWhenItIsSurelyTheCharger() throws {
    func limit(_ milliamps: Int, _ millivolts: Int, arriving: Int) throws -> Bool {
        let watts = milliamps * millivolts / 1_000_000
        var raw = smart(amps: 100, watts: watts, arriving: arriving)
        raw["AdapterDetails"] = [
            "Watts": watts,
            "UsbHvcMenu": [
                ["Index": 0, "MaxCurrent": 3000, "MaxVoltage": 5000],
                ["Index": 1, "MaxCurrent": milliamps, "MaxVoltage": millivolts],
            ],
        ]
        return try #require(ChargerReading.parse(smart: raw)).chargerIsTheLimit
    }
    #expect(try limit(1500, 20_000, arriving: 29_000), "30 W: any cable carries more")
    #expect(try limit(3250, 20_000, arriving: 64_000), "65 W: only a good cable lets it offer that")
    #expect(try !limit(3000, 20_000, arriving: 59_000), "60 W: a stronger charger may be held back by a plain cable")
    #expect(try !limit(5000, 20_000, arriving: 98_000), "100 W: a 140 W charger stops there on a 5 A cable")
    #expect(try !limit(1500, 20_000, arriving: 9_000), "the charger could give more: it may be the cable")
    #expect(try !limit(3000, 5000, arriving: 14_000), "plain 5 V: a cable or a charger")
}
