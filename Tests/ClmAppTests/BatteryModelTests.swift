// My Mac's battery rows from the fakes: what shows on battery, on power, and for LightMac's own Keep Awake.
import CleanKit
import Foundation
import Testing

@testable import ClmApp

@MainActor @Test func batteryRowsShowOnBatteryAfterTenMinutes() async {
    let b = BatteryModel.demo()
    let t0 = Date()
    // The fakes count as unplugged 80 minutes ago, with apps that started after: one reading makes shares.
    await b.tick(at: t0)
    let row = b.useRow
    #expect(row?.value == "Google Chrome")
    #expect(row?.note == "51% of what apps used in the last hour. Then Xcode 28%, Slack 11%.")
    #expect(b.lowPowerRow?.value == "Off")
    #expect(b.awakeRow?.value == "zoom.us")
    #expect(b.awakeRow?.label == "Keeping your Mac awake")
}

@MainActor @Test func onPowerOnlyTheAwakeRowShowsAndUseStartsOver() async {
    final class Plug: @unchecked Sendable { var onAdapter = false }
    let plug = Plug()
    let b = BatteryModel(
        power: { PowerState(onAdapter: plug.onAdapter, batteryPercent: 80) },
        energy: { _ in [EnergyReading(pid: 1, started: 0, app: "Chrome", nanojoules: UInt64(Date().timeIntervalSince1970 * 1e9))] },
        awake: { [SleepBlocker(process: "coreaudiod", what: "system sleep")] })
    let t0 = Date()
    await b.tick(at: t0)
    #expect(b.since == t0)
    plug.onAdapter = true
    await b.tick(at: t0 + 3_600)
    #expect(b.useRow == nil && b.lowPowerRow == nil && b.since == nil)
    // A system service is never offered as something to quit.
    #expect(b.awakeRow == nil)
}

@MainActor @Test func ownKeepAwakeSaysTheUserTurnedItOn() async {
    let b = BatteryModel(
        power: { PowerState(onAdapter: true, batteryPercent: nil) }, energy: { _ in [] },
        awake: { [SleepBlocker(process: "LightMac", what: "display sleep", isSelf: true)] })
    await b.tick()
    #expect(b.awakeRow?.label == "Keeping the screen on")
    #expect(b.awakeRow?.note == "You turned on Keep Awake.")
    #expect(b.lowPowerRow == nil)
}

@MainActor @Test func chargerRowSaysWhatToDo() async {
    func row(_ r: ChargerReading?, seconds: Double = 0) -> MacFact? {
        let b = BatteryModel(
            power: { PowerState(onAdapter: true, batteryPercent: 40) }, energy: { _ in [] }, awake: { [] }, plug: { r })
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for s in stride(from: 0, through: seconds, by: 30) { b.checkCharger(at: start + s) }
        return b.chargerRow
    }
    #expect(row(nil) == nil, "unplugged")
    let good = row(ChargerReading(agreedWatts: 65, arrivingWatts: 64.5, batteryWatts: 20, hoursToFull: 2, percent: 40))
    #expect(good?.value == "Charging well" && good?.note == "Your Mac is getting 65\u{00A0}W. The charger and the cable are fine.")
    let weak = row(ChargerReading(agreedWatts: 15, arrivingWatts: 14, batteryWatts: -10, percent: 40), seconds: 120)
    #expect(weak?.value == "Not keeping up")
    #expect(weak?.note?.contains("another cable or a stronger charger") == true)
    let brick = row(
        ChargerReading(agreedWatts: 30, offeredWatts: 30, arrivingWatts: 29, batteryWatts: 4, hoursToFull: 9, percent: 40),
        seconds: 120)
    #expect(brick?.value == "Charging slowly")
    #expect(brick?.note == "The cable is fine, but only 30\u{00A0}W is offered here. Try a stronger charger.")
    let dead = row(ChargerReading(agreedWatts: 15, arrivingWatts: 0, batteryWatts: -10, percent: 40), seconds: 210)
    #expect(dead?.value == "Not charging")
}
