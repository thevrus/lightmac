// The verdict each Status card's note leads with, one test per state, and which app the Network card names.
import CleanKit
import Foundation
import Testing

@testable import ClmApp

private func app(_ name: String, cpu: Double = 0, gb: Double = 0, down: Double? = nil, up: Double? = nil) -> ActivityApp {
    ActivityApp(
        name: name, bundle: "/Applications/\(name).app", pids: [1], cpu: cpu, memoryBytes: UInt64(gb * 1_073_741_824),
        downPerSecond: down, upPerSecond: up)
}

/// A share of a 10-core Mac, as the CPU card counts it.
private func tenCores(_ app: ActivityApp) -> Double { app.cpu / 1000 }

// MARK: CPU and GPU

@Test func loadSaysNothingBeforeTheFirstAppReading() {
    #expect(StatusVerdict.load(apps: nil, whole: 0.9, share: tenCores).text == "")
}

@Test func loadSaysNothingWhenNoAppWorksHard() {
    let note = StatusVerdict.load(apps: [app("Notes", cpu: 40)], whole: 0.2, share: tenCores)
    #expect(note.text.isEmpty && note.lead == nil)
}

@Test func loadNamesTheAppWorkingHard() {
    let note = StatusVerdict.load(apps: [app("Notes", cpu: 40), app("Google Chrome", cpu: 450)], whole: 0.6, share: tenCores)
    #expect(note.text == "Busy: Google Chrome · 45%" && note.lead?.name == "Google Chrome")
}

@Test func loadSaysManyAppsWhenNoOneIsToBlame() {
    let apps = (1...8).map { app("App \($0)", cpu: 100) }
    let note = StatusVerdict.load(apps: apps, whole: 0.85, share: tenCores)
    #expect(note.text == "Busy: many apps · 85%" && note.lead == nil)
}

@Test func gpuWithoutPerAppReadingsJudgesTheWholeChip() {
    #expect(StatusVerdict.load(apps: [], whole: 0.1, share: { $0.gpu ?? 0 }).text.isEmpty)
    #expect(StatusVerdict.load(apps: [], whole: 0.9, share: { $0.gpu ?? 0 }).text == "Busy: many apps · 90%")
    #expect(StatusVerdict.load(apps: [], whole: nil, share: { $0.gpu ?? 0 }).text == "")
}

// MARK: Memory

@Test func memoryIsPlentyFreeAtNormalPressure() {
    let note = StatusVerdict.memory(apps: [app("Xcode", gb: 9)], pressure: .normal, used: 8 << 30, total: 16 << 30)
    #expect(note.text == "Plenty free · \(UInt64(8 << 30).memoryText)" && note.lead == nil)
}

@Test func memoryRunningLowNamesTheAppHoldingTheMost() {
    let note = StatusVerdict.memory(
        apps: [app("Safari", gb: 2), app("Xcode", gb: 9)], pressure: .tight, used: 15 << 30, total: 16 << 30)
    #expect(note.text == "Running low: Xcode · \(UInt64(9 * 1_073_741_824).memoryText)" && note.lead?.name == "Xcode")
}

@Test func memoryGettingFullWithNoAppReadingSaysWhatIsUsed() {
    let note = StatusVerdict.memory(apps: nil, pressure: .busy, used: 14 << 30, total: 16 << 30)
    #expect(note.text == "Getting full · \(UInt64(14 << 30).memoryText) used")
}

@Test func memoryWithoutPressureSaysWhatIsUsed() {
    #expect(StatusVerdict.memory(apps: nil, pressure: nil, used: 8 << 30, total: nil).text == "\(UInt64(8 << 30).memoryText) used")
}

// MARK: Network

@Test func networkIsQuietUnderTheBusyRate() {
    let note = StatusVerdict.network(apps: [app("Dropbox", up: 300_000)], down: 20_000, up: 300_000, online: true)
    #expect(note.text == "Quiet · Up 300 KB/s" && note.lead == nil, "quiet names no app, however small the spike")
}

@Test func networkNamesTheUploadingApp() {
    let apps = [app("Safari", down: 200_000, up: 0), app("Dropbox", down: 10_000, up: 4_800_000)]
    let note = StatusVerdict.network(apps: apps, down: 300_000, up: 4_900_000, online: true)
    #expect(note.text == "Uploading: Dropbox · \(ActivityCards.rate(4_800_000))" && note.lead?.name == "Dropbox")
}

@Test func networkNamesTheDownloadingApp() {
    let apps = [app("App Store", down: 12_000_000, up: 40_000)]
    let note = StatusVerdict.network(apps: apps, down: 12_100_000, up: 50_000, online: true)
    #expect(note.text == "Downloading: App Store · \(ActivityCards.rate(12_000_000))")
}

@Test func networkBusyBeforeAnyAppReadingNamesNoOne() {
    let note = StatusVerdict.network(apps: nil, down: 27_000, up: 881_000, online: true)
    #expect(note.text == "Busy · Up 881 KB/s" && note.lead == nil)
}

@Test func networkOfflineAndUnreadSayso() {
    #expect(StatusVerdict.network(apps: nil, down: 0, up: 0, online: false).text == "Not connected")
    #expect(StatusVerdict.network(apps: nil, down: nil, up: nil, online: true).text == "")
}

@Test func theHogIsTheAppMovingTheMostDownAndUpTogether() {
    let apps = [
        app("Slack", down: 30_000, up: 30_000),
        app("Dropbox", down: 100_000, up: 2_000_000),
        app("Safari", down: 1_500_000, up: 100_000),
    ]
    #expect(StatusVerdict.hog(apps)?.name == "Dropbox")
}

@Test func theHogIsNeverAnAppUnderTheLeastRate() {
    #expect(StatusVerdict.hog([app("Messages", down: 20_000, up: 20_000), app("Notes")]) == nil)
    #expect(StatusVerdict.hog([]) == nil)
}

@Test func aTiedHogGoesByNameSoTheNoteNeverFlickers() {
    let apps = [app("Zoom", down: 600_000, up: 0), app("Arc", down: 600_000, up: 0)]
    #expect(StatusVerdict.hog(apps)?.name == "Arc")
    #expect(StatusVerdict.hog(apps.reversed())?.name == "Arc")
}

// MARK: Temperature and battery

@Test func aWarmMacNamesTheAppHeatingIt() {
    let chrome = app("Google Chrome", cpu: 500)
    let note = StatusVerdict.heat(.warm, busiest: chrome, share: 0.5, fan: "Fan 4,200 RPM")
    #expect(note.text == "Heated by Google Chrome · Fan 4,200 RPM" && note.lead?.name == "Google Chrome")
}

@Test func aNormalOrUnbusyMacSaysOnlyTheFan() {
    let chrome = app("Google Chrome", cpu: 500)
    #expect(StatusVerdict.heat(.nominal, busiest: chrome, share: 0.5, fan: "Fan off").text == "Fan off")
    #expect(StatusVerdict.heat(.hot, busiest: chrome, share: 0.1, fan: nil).text == "")
}

@Test func batteryStateComesBeforeItsFigure() {
    #expect(
        StatusVerdict.battery(state: "Battery full", power: "24W from the adapter", percent: 100, onBattery: false)
            == "Battery full · 24W from the adapter")
}

@Test func aLowBatterySaysPlugInSoon() {
    #expect(
        StatusVerdict.battery(state: "On battery", power: "12W from the battery", percent: 14, onBattery: true)
            == "Plug in soon · 12W from the battery")
}
