// Activity against fakes: made-up apps, and a Quit that records what it was asked. Nothing real is read or quit.
import AppKit
import CleanKit
import Foundation
import Testing

@testable import ClmApp

private func app(_ name: String, bundle: String?, cpu: Double = 0, gb: Double = 0, energy: Double = 0, net: Double? = nil) -> ActivityApp {
    ActivityApp(
        name: name, bundle: bundle, pids: [1], cpu: cpu, memoryBytes: UInt64(gb * 1_073_741_824), energy: energy,
        downPerSecond: net, upPerSecond: net.map { _ in 0 })
}

private func sample(_ apps: [ActivityApp], measured: Bool) -> ActivitySample {
    ActivitySample(takenAt: Date(), apps: apps, processes: [], networkMeasured: measured, gpuMeasured: measured)
}

private func metrics() -> LiveMetrics {
    var m = LiveMetrics(takenAt: Date())
    m.cores = 10
    m.cpu = 0.3
    m.memoryUsed = 8 << 30
    m.memoryTotal = 16 << 30
    return m
}

@Test func eachCardSaysWhoUsesTheMostInOneSentence() {
    let apps = [
        app("Google Chrome", bundle: "/Applications/Google Chrome.app", cpu: 300, gb: 4.2, energy: 30, net: 2_000_000),
        app("Slack", bundle: "/Applications/Slack.app", cpu: 50, gb: 1, energy: 5, net: 1000),
        app("kernel_task", bundle: nil, cpu: 20, gb: 0.5),
    ]
    var m = metrics()
    m.pressure = .tight
    let cards = Dictionary(
        uniqueKeysWithValues: ActivityCards.make(sample: sample(apps, measured: true), metrics: m, history: [], readings: 2)
            .map { ($0.kind, $0) })
    #expect(cards[.memory]?.sentence == "Google Chrome is using most of your memory: 4.2 GB.")
    #expect(cards[.cpu]?.sentence == "Google Chrome is using most of your CPU: 30%.", "a share of the whole Mac, 10 cores")
    #expect(cards[.network]?.sentence == "Google Chrome is using most of your network: \(ActivityCards.rate(2_000_000)).")
    #expect(cards[.memory]?.top.map(\.app.name) == ["Google Chrome", "Slack", "kernel_task"])
    #expect(cards[.memory]?.top.first?.share == 1)
    #expect(cards[.memory]?.top.last?.app.isMacOS == true)
    #expect(cards[.health]?.sentence == nil, "only the cards about apps name one")
    for kind in [ActivityCard.Kind.battery, .cpu, .memory, .network, .gpu] {
        #expect(cards[kind]?.top.count ?? 0 <= 3)
    }
    // The verdict first, then the app causing it, the one a person can quit.
    #expect(cards[.cpu]?.note == "Busy: Google Chrome · 30%" && cards[.cpu]?.lead?.name == "Google Chrome")
    #expect(cards[.memory]?.note == "Running low: Google Chrome · 4.2 GB" && cards[.memory]?.lead?.name == "Google Chrome")
}

@Test func aQuietCPUSaysNothingAndNamesNoApp() {
    let apps = [app("Notes", bundle: "/Applications/Notes.app", cpu: 1, gb: 0.2)]
    let cpu = ActivityCards.make(sample: sample(apps, measured: true), metrics: metrics(), history: [], readings: 2)
        .first { $0.kind == .cpu }
    #expect(cpu?.note.isEmpty == true)
    #expect(cpu?.lead == nil)
}

@Test func networkAndGPUStayQuietUntilMeasured() {
    let apps = [app("Dropbox", bundle: "/Applications/Dropbox.app", cpu: 1, gb: 1)]
    let cards = ActivityCards.make(sample: sample(apps, measured: false), metrics: metrics(), history: [], readings: 1)
    #expect(cards.first { $0.kind == .network }?.sentence == "")
    #expect(cards.first { $0.kind == .gpu }?.sentence == "")
    let later = ActivityCards.make(sample: sample(apps, measured: false), metrics: metrics(), history: [], readings: 3)
    #expect(later.first { $0.kind == .gpu }?.sentence == "macOS does not say which app uses the GPU on this Mac.")
    let quiet = ActivityCards.make(sample: sample(apps, measured: true), metrics: metrics(), history: [], readings: 3)
    #expect(quiet.first { $0.kind == .network }?.sentence == "Nothing is using the network much right now.")
}

@MainActor @Test func quitOnlyAsksANormalAppAndNeverAPartOfMacOS() {
    let asked = Locked<[String]>([])
    var services = Services.fakes
    services.quitter = .fake(asked: asked)
    let model = ActivityModel(services: services)
    let chrome = app("Google Chrome", bundle: "/Applications/Google Chrome.app")
    let finder = app("Finder", bundle: "/System/Library/CoreServices/Finder.app")
    let daemon = app("WindowServer", bundle: nil)

    model.askToQuit(finder)
    model.askToQuit(daemon)
    #expect(model.quitting == nil, "nothing to ask about")
    #expect(model.quit(finder) == false)
    #expect(model.quit(daemon) == false)
    #expect(asked.get.isEmpty)

    model.askToQuit(chrome)
    #expect(model.quitting == chrome, "asks before it quits")
    #expect(asked.get.isEmpty)
    #expect(model.quit(chrome))
    #expect(asked.get == ["/Applications/Google Chrome.app"])
    #expect(model.quitting == nil)
}

@MainActor @Test func anAppThatIsNotRunningAsANormalAppIsNotAsked() {
    let asked = Locked<[String]>([])
    var services = Services.fakes
    services.quitter = .fake(open: ["/Applications/Slack.app"], asked: asked)
    let model = ActivityModel(services: services)
    #expect(model.quit(app("Dropbox", bundle: "/Applications/Dropbox.app")) == false)
    #expect(model.quit(app("Slack", bundle: "/Applications/Slack.app")))
    #expect(asked.get == ["/Applications/Slack.app"])
}

@MainActor @Test func readingsStopWhenTheScreenClosesAndTheCountersAreForgotten() async throws {
    let reads = Locked(0)
    let resets = Locked(0)
    var services = Services.fakes
    services.activity = ActivityControl(
        sample: {
            reads.update { $0 += 1 }
            return FakeActivity.sample(now: Date(), n: 2)
        }, reset: { resets.update { $0 += 1 } })
    let model = ActivityModel(services: services)
    let open = Task { await model.watch() }
    for _ in 0..<100 where model.sample == nil { try await Task.sleep(for: .milliseconds(20)) }
    #expect(model.sample != nil)
    #expect(model.watching)
    open.cancel()
    await open.value
    #expect(!model.watching)
    #expect(resets.get == 1)
    // `watch()` runs its loops as child tasks, so its return is the proof that nothing reads any more: a loop that
    // outlived the screen would keep `open.value` from returning and the test would hang, not pass.
}

@MainActor @Test func leavingAndComingBackWhileAReadingRunsKeepsTheScreenReading() async throws {
    let reads = Locked(0)
    var services = Services.fakes
    services.activity = ActivityControl(
        sample: {
            // The first reading is slow and cannot be cut short, as `nettop` is.
            if reads.next() == 1 {
                await withCheckedContinuation { done in DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) { done.resume() } }
            }
            return FakeActivity.sample(now: Date(), n: 2)
        }, reset: {})
    let model = ActivityModel(services: services)
    let first = Task { await model.watch() }
    for _ in 0..<100 where reads.get == 0 { try await Task.sleep(for: .milliseconds(10)) }
    first.cancel()
    let second = Task { await model.watch() }
    await first.value
    #expect(model.watching, "the second opening is still reading after the first one ended")
    for _ in 0..<200 where model.sample == nil { try await Task.sleep(for: .milliseconds(20)) }
    #expect(model.sample != nil, "readings arrive for the screen that is open now")
    second.cancel()
    await second.value
    #expect(!model.watching)
}

@MainActor @Test func basicIsTheFirstViewAndTheChoiceIsRemembered() {
    let suite = testSuite("clmfm-activity")
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    #expect(AppSettings(defaults: defaults).activityMode == .basic)
    AppSettings(defaults: defaults).activityMode = .detailed
    #expect(AppSettings(defaults: defaults).activityMode == .detailed)
}

@Test func forceQuitLivesOnlyBehindConfirmation() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources").standardized
    // The model and the view never force anything themselves; the view's Force Quit button only opens the
    // confirmation, and the model's forceQuit runs after it. The one forceTerminate( is the quitter's, in
    // ActivityServices, reached only through that path.
    for file in [
        "ClmApp/ActivityModel.swift", "ClmApp/ActivityView.swift",
        "CleanKit/Health/ActivityReadings.swift",
    ] {
        let text = try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)
        for call in ["forceTerminate(", "kill(", "SIGKILL", "IOReport"] {
            #expect(!text.contains(call), "\(file) has \(call)")
        }
    }
    let services = try String(contentsOf: root.appendingPathComponent("ClmApp/ActivityServices.swift"), encoding: .utf8)
    #expect(services.components(separatedBy: "forceTerminate()").count == 2, "the quitter’s one forced close")
    let model = try String(contentsOf: root.appendingPathComponent("ClmApp/ActivityModel.swift"), encoding: .utf8)
    #expect(model.contains("services.quitter.forceQuit(bundle)"))
    // Ending processes: `ProcessEnding.end` is reached only through the quitter, and the model calls the quitter's
    // `end` only inside `forceQuit`, which runs after the question.
    var callers: [String] = []
    for file in FileManager.default.enumerator(atPath: root.path)?.compactMap({ $0 as? String }) ?? [] where file.hasSuffix(".swift") {
        let text = try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)
        if text.contains("ProcessEnding.end(") { callers.append(file) }
    }
    #expect(callers == ["ClmApp/ActivityServices.swift"])
    #expect(model.components(separatedBy: "services.quitter.end").count == 2, "one call, in forceQuit")
}

/// Force Quit asks first, like Quit, and only the yes reaches the quitter.
@MainActor @Test func forceQuitAsksFirst() {
    let asked = Locked<[String]>([])
    let forced = Locked<[String]>([])
    var services = Services.fakes
    services.quitter = .fake(asked: asked, forced: forced)
    let model = ActivityModel(services: services)
    let chrome = app("Google Chrome", bundle: "/Applications/Google Chrome.app")
    let finder = app("Finder", bundle: "/System/Library/CoreServices/Finder.app")

    model.askToForceQuit(finder)
    #expect(model.forceQuitting == nil, "a part of macOS is never offered")
    model.askToForceQuit(chrome)
    #expect(model.forceQuitting == chrome, "asks before it forces")
    #expect(forced.get.isEmpty, "nothing forced before the yes")
    #expect(model.forceQuit(chrome))
    #expect(forced.get == ["/Applications/Google Chrome.app"])
    #expect(asked.get.isEmpty, "a force quit is not a quit")
}

// MARK: Status screen: ring buffer, cards, table

@Test func ringBufferKeepsTheNewestReadingsOldestFirst() {
    var ring = RingBuffer<Int>(capacity: 3)
    for n in 1...5 { ring.append(n) }
    #expect(ring.values == [3, 4, 5])
    ring.removeAll()
    #expect(ring.values.isEmpty)
}

@MainActor @Test func theModelKeepsAMinuteOfReadingsAtOneASecond() {
    let model = ActivityModel(services: Services.fakes)
    #expect(ActivityModel.kept == 60)
    for n in 0..<70 {
        var m = LiveMetrics(takenAt: Date(timeIntervalSince1970: Double(n)))
        m.cpu = Double(n) / 100
        model.take(m)
    }
    #expect(model.history.count == 60)
    #expect(model.history.first?.cpu == 0.10, "the oldest ten fell out")
    #expect(model.history.last?.cpu == 0.69)
    #expect(model.now?.cpu == 0.69)
}

@Test func allEightCardsAreThereBeforeTheFirstReading() {
    let cards = ActivityCards.make(sample: nil, metrics: nil, history: [], readings: 0, chip: "Apple M5 Pro")
    #expect(cards.map(\.kind) == [.health, .cpu, .gpu, .memory, .battery, .disk, .network, .temperature])
    #expect(cards.allSatisfy { $0.number == "—" }, "a dash until the first sample, no waiting sentence")
    #expect(cards.allSatisfy { $0.unit.isEmpty }, "and no unit standing alone beside the dash")
    let health = cards[0]
    #expect(health.badge == "M5 Pro", "the chip’s short name in the capsule")
    #expect(health.sub.isEmpty && health.foot.isEmpty)
}

@Test func aCardWithNoReadingForItsNumberHidesItsUnit() {
    var m = metrics()
    m.cpu = nil
    m.memoryUsed = nil
    m.downPerSecond = nil
    let cards = Dictionary(
        uniqueKeysWithValues: ActivityCards.make(sample: nil, metrics: m, history: [], readings: 0).map { ($0.kind, $0) })
    #expect(cards[.cpu]?.number == "—" && cards[.cpu]?.unit.isEmpty == true)
    #expect(cards[.memory]?.number == "—" && cards[.memory]?.unit.isEmpty == true)
    #expect(cards[.network]?.number == "—" && cards[.network]?.unit.isEmpty == true)
}

@Test func cardWordsComeFromTheReading() {
    var m = metrics()
    m.cpu = 0.34
    m.cores = 10
    m.cpuCelsius = 82
    m.load1 = 6.2
    m.heat = .nominal
    m.memoryUsed = 24_600_000_000
    m.memoryTotal = 32 << 30
    m.swapUsed = 4_600_000_000
    m.pressure = .normal
    m.diskFree = 76_000_000_000
    m.diskTotal = 995_000_000_000
    m.diskReadPerSecond = 2_000_000
    m.diskWritePerSecond = 512
    m.downPerSecond = 27_000
    m.upPerSecond = 881_000
    m.network = "Wi-Fi"
    m.fans = [LiveMetrics.Fan(rpm: 2504, max: 6550)]
    var b = BatteryHealth(verdict: .good)
    b.charge = .charged
    b.chargePercent = 100
    b.healthPercent = 94
    b.cycles = 133
    b.chargerWatts = 96
    m.battery = b
    m.batteryWatts = 9
    m.adapterWatts = 24
    m.uptime = 6 * 86_400 + 3 * 3600

    let cards = Dictionary(
        uniqueKeysWithValues: ActivityCards.make(sample: nil, metrics: m, history: [], readings: 0, chip: "Apple M5").map { ($0.kind, $0) })
    #expect(cards[.health]?.badge == "M5")
    #expect(cards[.health]?.sub == "76 GB free. Cleaning would help.")
    #expect(cards[.health]?.foot.hasPrefix("up 6 days") == true)
    #expect(cards[.cpu]?.number == "34")
    #expect(cards[.cpu]?.badge == "10 cores", "the cores, not the degrees: those are the Temperature card's")
    #expect(cards[.cpu]?.note.isEmpty == true, "no sample yet, so no app to name")
    #expect(cards[.cpu]?.noteMore == "10 cores · Load average 6.2")
    #expect(cards[.memory]?.badge.isEmpty == true, "normal is no news: a chip only when macOS warns")
    #expect(cards[.memory]?.details.isEmpty == false, "the readings still open, from the title")
    #expect(cards[.memory]?.note == "Plenty free · \((UInt64(32 << 30) - 24_600_000_000).memoryText)", "normal pressure says so")
    #expect(cards[.memory]?.noteMore == "22.9 GB used · 4.3 GB swap")
    #expect(cards[.battery]?.titleNote == "133 cycles", "beside BATTERY, in the wider first column")
    #expect(cards[.battery]?.side == "24W")
    #expect(cards[.battery]?.badge == "94% health")
    #expect(cards[.battery]?.note == "Battery full · 24W from the adapter", "the state first, then the figure")
    #expect(cards[.disk]?.number == "76.0" && cards[.disk]?.unit == "GB free")
    #expect(cards[.disk]?.badge == "995 GB")
    #expect(cards[.disk]?.note.isEmpty == true, "Status fills it with what Clean can free")
    #expect(cards[.disk]?.noteMore == "Read 2.0 MB/s · Write <1 KB/s")
    #expect(cards[.network]?.badge == "Wi-Fi")
    #expect(cards[.network]?.note == "Busy · Up 881 KB/s", "busy, and no app reading yet to name who")
    #expect(cards[.network]?.noteMore == "Down 27 KB/s \u{00B7} Up 881 KB/s")
    #expect(cards[.temperature]?.number == "82" && cards[.temperature]?.unit == "°C", "the hotter of CPU and GPU")
    #expect(cards[.temperature]?.badge.isEmpty == true, "normal heat is no news")
    #expect(cards[.temperature]?.note == "Fan 2,504 RPM")
    #expect(cards[.temperature]?.warns == false)
}

@Test func batteryCardNeverCallsTheBatterysOwnPowerTheAdapters() {
    func card(_ charge: ChargeState, adapter: Double?) -> ActivityCard? {
        var m = metrics()
        var b = BatteryHealth(verdict: .good)
        b.charge = charge
        b.chargePercent = 30
        b.chargerWatts = charge == .onBattery ? nil : 65
        m.battery = b
        m.batteryWatts = 30
        m.adapterWatts = adapter
        return ActivityCards.make(sample: nil, metrics: m, history: [], readings: 0).first { $0.kind == .battery }
    }
    #expect(card(.pluggedIn, adapter: 14)?.note == "Plugged in · 14W from the adapter", "draining at 30 W with a weak charger")
    #expect(card(.pluggedIn, adapter: 14)?.side == "14W")
    #expect(card(.charging, adapter: nil)?.note == "Charging · 65W adapter", "just plugged in: only what it can give")
    #expect(card(.charging, adapter: nil)?.side == "")
    #expect(card(.onBattery, adapter: nil)?.note == "On battery · 30W from the battery")
}

@Test func batteryIsADashAndTemperatureNamesNoFanWhenTheMacHasNone() {
    var m = metrics()
    m.fans = []
    m.battery = nil
    m.cpuCelsius = 51
    let cards = Dictionary(
        uniqueKeysWithValues: ActivityCards.make(sample: nil, metrics: m, history: [], readings: 0).map { ($0.kind, $0) })
    #expect(cards[.temperature]?.number == "51", "a Mac with no fan still has a temperature")
    #expect(cards[.temperature]?.note.isEmpty == true)
    #expect(cards[.battery]?.number == "—")
    #expect(cards[.battery]?.note.isEmpty == true)
}

@Test func aStoppedFanIsSaidOffAndAHotMacIsSlowingDown() {
    var m = metrics()
    m.fans = [LiveMetrics.Fan(rpm: 0, max: 6550)]
    m.cpuCelsius = 104
    m.heat = .hot
    let card = ActivityCards.make(sample: nil, metrics: m, history: [], readings: 0).first { $0.kind == .temperature }
    #expect(card?.note == "Fan off")
    #expect(card?.badge == "Slowing down")
    #expect(card?.warns == true)
}

@Test func ratesAndWattsAreWrittenShort() {
    #expect(ActivityCards.rate(0) == "0 KB/s")
    #expect(ActivityCards.rate(512) == "<1 KB/s")
    #expect(ActivityCards.rate(1024) == "1 KB/s")
    #expect(ActivityCards.rate(2_000_000) == "2.0 MB/s")
    #expect(ActivityCards.watts(24.4) == "24W")
    #expect(ActivityCards.chipName("Apple M5 Pro") == "M5 Pro")
    #expect(ActivityCards.chipName("Apple M5") == "M5")
    #expect(ActivityCards.chipName(nil) == "")
    #expect(ActivityCards.chipName("Intel Core i7") == "Intel Core i7")
}

@MainActor @Test func theTableFiltersAndSortsByItsColumns() {
    let model = ActivityModel(services: Services.fakes)
    #expect(model.sort == .memory, "sorted by memory by default")
    let chrome = app("Google Chrome", bundle: "/Applications/Google Chrome.app", cpu: 300, gb: 4.2)
    let slack = app("Slack", bundle: "/Applications/Slack.app", cpu: 50, gb: 1)
    let zoom = ActivityApp(name: "zoom.us", bundle: "/Applications/zoom.us.app", pids: [900, 901], cpu: 10, memoryBytes: 3 << 30)
    model.take(sample([chrome, slack, zoom], measured: true))

    #expect(model.filteredApps("").map(\.name) == ["Google Chrome", "zoom.us", "Slack"], "by memory")
    #expect(model.filteredApps("CHRO").map(\.name) == ["Google Chrome"], "the search is not case-sensitive")
    #expect(model.filteredApps("  slack ").map(\.name) == ["Slack"], "the search text is trimmed")
    model.sort = .cpu
    #expect(model.filteredApps("").map(\.name) == ["Google Chrome", "Slack", "zoom.us"], "by CPU share of one core")
    model.sort = .pid
    #expect(model.filteredApps("").first?.name == "zoom.us", "by process number, the helper’s pid included")
    model.sort = .name
    #expect(model.filteredApps("").map(\.name) == ["Google Chrome", "Slack", "zoom.us"])
}

// MARK: Not used lately

@MainActor @Test func notUsedLatelyListsOnlyQuittableAppsPastTwoHoursAndQuitAsksFirst() {
    let asked = Locked<[String]>([])
    var services = Services.fakes
    services.quitter = .fake(asked: asked)
    var clock = Date(timeIntervalSince1970: 2_000_000)
    let use = AppUse(now: { clock }, center: NotificationCenter())
    let model = ActivityModel(services: services, use: use)
    let chrome = app("Google Chrome", bundle: "/Applications/Google Chrome.app", gb: 2)
    let slack = app("Slack", bundle: "/Applications/Slack.app", gb: 1)
    let finder = app("Finder", bundle: "/System/Library/CoreServices/Finder.app", gb: 1)
    let daemon = app("WindowServer", bundle: nil, gb: 1)
    for _ in 0..<RecentCPU.enough { model.take(sample([chrome, slack, finder, daemon], measured: true)) }

    #expect(model.idleApps.isEmpty, "nothing counts before watching starts")
    use.start(frontmost: "/Applications/Slack.app")
    clock += 3 * 3600
    model.refreshIdle()
    #expect(model.idleApps.map(\.app.name) == ["Google Chrome"], "Slack is in front; Finder and WindowServer are macOS")
    #expect(model.idleApps.first?.unused == TimeInterval(3 * 3600))

    use.activated("/Applications/Google Chrome.app")
    model.refreshIdle()
    #expect(model.idleApps.isEmpty, "Chrome is in front again, and Slack was in use until now")

    clock += 2 * 3600
    model.refreshIdle()
    #expect(model.idleApps.map(\.app.name) == ["Slack"])
    model.askToQuit(slack)
    #expect(model.quitting == slack)
    #expect(asked.get.isEmpty, "nothing quits before the yes")
}

/// A model watching since `clock`, with `apps` open three hours later and none of them in front.
@MainActor private func idleAfterThreeHours(_ readings: [[ActivityApp]], ownBundle: String = "/Applications/LightMac.app")
    -> [String]
{
    var clock = Date(timeIntervalSince1970: 2_000_000)
    let use = AppUse(now: { clock }, center: NotificationCenter())
    let model = ActivityModel(services: Services.fakes, use: use, ownBundle: ownBundle)
    use.start(frontmost: "/Applications/Xcode.app")
    clock += 3 * 3600
    // Fewer than `RecentCPU.enough` readings count every app as busy: repeat the last one to reach it.
    let readings = readings + Array(repeating: readings.last ?? [], count: max(0, RecentCPU.enough - readings.count))
    for (n, apps) in readings.enumerated() {
        model.take(ActivitySample(takenAt: clock + Double(n) * 5, apps: apps, processes: [], networkMeasured: true, gpuMeasured: true))
    }
    return model.idleApps.map(\.app.name)
}

@MainActor @Test func anAppBusyInTheBackgroundIsNotListed() {
    let quiet = app("Notes", bundle: "/Applications/Notes.app", cpu: 0.3, gb: 1)
    let music = app("Music", bundle: "/Applications/Music.app", cpu: 4, gb: 1)
    #expect(idleAfterThreeHours([[quiet, music]]) == ["Notes"], "music playing uses CPU")
    // A short spike averages out over the minute; a steady 2% does not.
    let spike = app("Music", bundle: "/Applications/Music.app", cpu: 5, gb: 1)
    let rest = app("Music", bundle: "/Applications/Music.app", cpu: 0, gb: 1)
    #expect(idleAfterThreeHours([[spike], [rest], [rest], [rest]]) == ["Music"], "5% once in four readings is 1.25%")
    let steady = app("Music", bundle: "/Applications/Music.app", cpu: 2, gb: 1)
    #expect(idleAfterThreeHours([[steady], [steady], [steady]]).isEmpty, "2% on average counts as busy")
}

@Test func anAppCountsAsBusyUntilThereAreEnoughReadings() {
    var cpu = RecentCPU()
    let t = Date(timeIntervalSince1970: 1_000)
    #expect(cpu.busy("a"), "no readings: busy")
    cpu.add(["a": 0], at: t)
    cpu.add(["a": 0], at: t + 5)
    #expect(cpu.busy("a"), "two quiet seconds prove nothing")
    cpu.add(["a": 0], at: t + 10)
    #expect(!cpu.busy("a"))
}

@MainActor @Test func nestedAwayTimeIsSkippedOnceAndAReturnWithoutALeaveDoesNothing() {
    var clock = Date(timeIntervalSince1970: 2_000_000)
    let use = AppUse(now: { clock }, center: NotificationCenter())
    use.start(frontmost: "/Applications/Xcode.app")
    use.activated("/Applications/Slack.app")
    use.activated("/Applications/Xcode.app")  // Slack last used now
    let open: [(path: String, launched: Date?)] = [("/Applications/Slack.app", nil)]
    use.returned(.asleep)  // no leave: nothing changes
    clock += 3600
    use.left(.asleep)
    use.left(.otherSession)
    clock += 5 * 3600
    use.returned(.asleep)
    #expect(use.idle(open).isEmpty, "still in the other session: the time away so far is skipped")
    clock += 3600
    use.returned(.otherSession)
    clock += 30 * 60
    // 1 h before, 30 min after; the 6 h away counted once, not at all.
    #expect(use.idle(open).map(\.unused) == [])
    clock += 30 * 60
    #expect(use.idle(open).map(\.unused) == [TimeInterval(2 * 3600)])
}

@MainActor @Test func aClockGoingBackWhileAwayNeverMakesAnAppIdle() {
    var clock = Date(timeIntervalSince1970: 2_000_000)
    let use = AppUse(now: { clock }, center: NotificationCenter())
    use.start(frontmost: "/Applications/Xcode.app")
    use.activated("/Applications/Slack.app")
    use.activated("/Applications/Xcode.app")
    let open: [(path: String, launched: Date?)] = [("/Applications/Slack.app", nil)]
    clock += 3600
    use.left(.asleep)
    clock -= 2 * 3600
    use.returned(.asleep)
    clock += 30 * 60
    #expect(use.idle(open).isEmpty)
}

@MainActor @Test func anAppUsingUnder300MBIsNotListed() {
    let small = app("Calculator", bundle: "/Applications/Calculator.app", gb: 0.2)
    let big = app("Figma", bundle: "/Applications/Figma.app", gb: 0.3)
    #expect(idleAfterThreeHours([[small, big]]) == ["Figma"], "300 MB and up is worth quitting")
}

@MainActor @Test func lightMacNeverOffersItself() {
    let me = app("LightMac", bundle: "/Applications/LightMac.app", gb: 1)
    let other = app("Slack", bundle: "/Applications/Slack.app", gb: 1)
    #expect(idleAfterThreeHours([[me, other]]) == ["Slack"])
    let model = ActivityModel(services: Services.fakes, ownBundle: "/Applications/LightMac.app")
    #expect(!model.canQuit(me))
    model.askToQuit(me)
    #expect(model.quitting == nil)
    #expect(model.quit(me) == false)
    let byDefault = ActivityModel(services: Services.fakes)
    #expect(!byDefault.canQuit(app("Self", bundle: Bundle.main.bundlePath)), "the default is Bundle.main")
}

@MainActor @Test func watchingLiveSkipsSleepAndOtherSessions() async throws {
    let center = NotificationCenter()
    var clock = Date(timeIntervalSince1970: 2_000_000)
    let use = AppUse(now: { clock }, center: center, frontmost: { "/Applications/Xcode.app" })
    use.startLive()
    use.startLive()
    #expect(use.log?.frontmost == "/Applications/Xcode.app")
    let slack = [(path: "/Applications/Slack.app", launched: Date?.none)]
    func post(_ name: Notification.Name) async {
        center.post(name: name, object: nil)
        await Task.yield()
    }

    clock += 600
    await post(NSWorkspace.willSleepNotification)
    clock += 8 * 3600
    #expect(use.idle(slack).isEmpty, "asleep: the night so far does not count")
    await post(NSWorkspace.didWakeNotification)
    clock += 600
    #expect(use.idle(slack).isEmpty, "20 minutes awake, not 8 h")

    await post(NSWorkspace.sessionDidResignActiveNotification)
    clock += 5 * 3600
    await post(NSWorkspace.sessionDidBecomeActiveNotification)
    clock += 600
    #expect(use.idle(slack).isEmpty, "another user’s session does not count either")

    clock += 2 * 3600
    #expect(use.idle(slack).map(\.unused) == [TimeInterval(2 * 3600 + 1800)], "only the awake time adds up")
}

@MainActor @Test func watchingLiveFollowsTheFrontmostApp() async throws {
    let center = NotificationCenter()
    var clock = Date(timeIntervalSince1970: 2_000_000)
    let use = AppUse(
        now: { clock }, center: center, frontmost: { "/Applications/Slack.app" }, activatedPath: { $0.userInfo?["path"] as? String })
    use.startLive()
    clock += 3 * 3600
    #expect(use.idle([("/Applications/Slack.app", nil)]).isEmpty, "in front")
    let path = "/Applications/Notes.app"
    center.post(name: NSWorkspace.didActivateApplicationNotification, object: nil, userInfo: ["path": path])
    await Task.yield()
    #expect(use.log?.frontmost == path)
    clock += 2 * 3600
    #expect(use.idle([("/Applications/Slack.app", nil)]).map(\.path) == ["/Applications/Slack.app"])
}

// MARK: Cached derivations

@MainActor @Test func cardsAreRebuiltOncePerReadingNotPerRender() {
    let model = ActivityModel(services: Services.fakes)
    #expect(model.cards.count == 8)
    #expect(model.cards.first?.number == "—", "dashes before the first reading")
    model.take(metrics())
    #expect(model.cards.first { $0.kind == .cpu }?.number == "30")
    model.setChip("Apple M5 Pro")
    #expect(model.cards.first { $0.kind == .health }?.badge == "M5 Pro", "the chip rebuilds the cards")
}

@MainActor @Test func seriesAndFilterMemoFollowTheReading() {
    func withCPU(_ value: Double) -> LiveMetrics {
        var m = metrics()
        m.cpu = value
        return m
    }
    let model = ActivityModel(services: Services.fakes)
    model.take(withCPU(0.2))
    model.take(withCPU(0.4))
    #expect(model.series.cpu == [0.2, 0.4])
    #expect(model.series.networkPeak == 1, "no network rates yet, so the floor of 1")
    let chrome = app("Google Chrome", bundle: "/Applications/Google Chrome.app", cpu: 300, gb: 4.2)
    let slack = app("Slack", bundle: "/Applications/Slack.app", cpu: 50, gb: 1)
    model.take(sample([chrome, slack], measured: true))
    #expect(model.filteredApps("").map(\.name) == ["Google Chrome", "Slack"], "by memory")
    model.sort = .name
    #expect(model.filteredApps("").map(\.name) == ["Google Chrome", "Slack"], "the memo keys on the sort too")
    model.take(sample([slack], measured: true))
    #expect(model.filteredApps("").map(\.name) == ["Slack"], "a new sample invalidates the memo")
}

@Test func theTableEndsWithOneQuietLineAndSaysSwapOnlyWhenUsed() {
    let line = TableStatus.line(apps: 20, processes: 686, swap: 0, free: 475_000_000_000, battery: 80)
    #expect(line == "20 apps · 686 processes · 475 GB free · 80% battery")
    let swapping = TableStatus.line(apps: 1, processes: 1, swap: 2 << 30, free: nil, battery: nil)
    #expect(swapping == "1 app · 1 process · 2 GB memory on disk")
}

@Test func optionClickLandsOnTheFirstOfEqualPeaks() {
    // Counted back from the newest: the first 0.9 is three readings back, so the rise before it stays on screen.
    #expect(peakBack([0.1, 0.9, 0.2, 0.9, 0.3]) == 3)
    #expect(peakBack([]) == nil)
}

@Test func chipPanelsSayTheReadingsBehindTheNumber() {
    var m = metrics()
    m.cpuCelsius = 93
    m.efficiencyCores = 4
    m.load1 = 23.63
    m.load5 = 24.49
    m.load15 = 18.47
    m.memoryWired = 3 << 30
    var hotter = LiveMetrics(takenAt: Date())
    hotter.cpuCelsius = 99
    let cards = Dictionary(
        uniqueKeysWithValues: ActivityCards.make(sample: nil, metrics: m, history: [hotter, m], readings: 2).map { ($0.kind, $0) })
    let cpu = cards[.cpu]!
    #expect(cpu.badge == "10 cores")
    #expect(cpu.details.map(\.label) == ["CPU Temperature", "Cores", "Load Average"])
    #expect(cpu.details[0].value == "93°C" && cpu.details[0].more == "Max 99°C")
    #expect(cpu.details[1].more == "6 performance · 4 efficiency")
    #expect(cpu.details[2].value == "23.63 · 24.49 · 18.47")
    #expect(cards[.memory]!.details.map(\.label) == ["Wired Memory", "Installed"])
}
