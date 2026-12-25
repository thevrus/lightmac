// Battery use since unplugging, the battery runway, and who keeps the Mac awake: pure, from made-up readings.
import Foundation
import Testing

@testable import CleanKit

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func r(_ pid: Int32, _ app: String, _ joules: UInt64, started: Double = 0) -> EnergyReading {
    EnergyReading(pid: pid, started: started, app: app, nanojoules: joules * 1_000_000_000)
}

@Test func batteryUseCountsOnlyWhatHappenedAfterUnplugging() {
    // Chrome had used 900 J before the unplug: none of it counts.
    var use = BatteryUse(since: t0, baseline: [r(1, "Chrome", 900), r(2, "Xcode", 10)])
    use.add([r(1, "Chrome", 960), r(2, "Xcode", 30)], at: t0 + 600)
    let top = use.top(3)
    #expect(top.map(\.app) == ["Chrome", "Xcode"])
    #expect(abs(top[0].share - 0.75) < 0.001)
}

@Test func batteryUseAddsHelpersUnderTheirAppAndCountsNewProcessesWhole() {
    var use = BatteryUse(since: t0, baseline: [r(1, "Chrome", 0)])
    // A helper that started after the unplug: all of its energy is the session's. One that was already running but
    // never read before (its read failed) counts from now on only.
    use.add(
        [r(1, "Chrome", 10), r(5, "Chrome", 30, started: (t0 + 60).timeIntervalSince1970), r(6, "Slack", 500, started: 1)], at: t0 + 120)
    use.add(
        [r(1, "Chrome", 10), r(5, "Chrome", 30, started: (t0 + 60).timeIntervalSince1970), r(6, "Slack", 510, started: 1)], at: t0 + 180)
    #expect(use.top(5) == [.init(app: "Chrome", share: 40.0 / 50), .init(app: "Slack", share: 10.0 / 50)])
}

@Test func batteryUseTreatsAReusedProcessNumberAsANewProcess() {
    var use = BatteryUse(since: t0, baseline: [r(7, "Old", 1_000, started: 5)])
    // Process 7 ended and the number went to a new app that started after the last reading.
    use.add([r(7, "New", 20, started: (t0 + 30).timeIntervalSince1970)], at: t0 + 60)
    #expect(use.top(3).map(\.app) == ["New"])
}

@Test func batteryUseNeverNamesMacOSsOwnServices() {
    var use = BatteryUse(since: t0, baseline: [r(1, "Chrome", 0), EnergyReading(pid: 2, started: 0, app: nil, nanojoules: 0)])
    use.add([r(1, "Chrome", 5), EnergyReading(pid: 2, started: 0, app: nil, nanojoules: 50_000_000_000)], at: t0 + 60)
    #expect(use.top(3) == [.init(app: "Chrome", share: 1)])
}

@Test func batteryUseWaitsTenMinutesBeforeSayingAnything() {
    var use = BatteryUse(since: t0, baseline: [r(1, "Chrome", 0)])
    use.add([r(1, "Chrome", 5)], at: t0 + 60)
    #expect(!use.ready(at: t0 + 60))
    #expect(use.ready(at: t0 + 600))
    #expect(!BatteryUse(since: t0, baseline: []).ready(at: t0 + 3_600))
}

private func battery(health: Int?, cycles: Int?, verdict: BatteryVerdict = .good) -> BatteryHealth {
    var b = BatteryHealth(verdict: verdict)
    b.healthPercent = health
    b.cycles = cycles
    b.designCycles = 1000
    return b
}

private let year: TimeInterval = 365.25 * 86_400

@Test func runwayUsesThisBatterysOwnWearAndPace() {
    // 2 years, 240 cycles (10 a month), 94%: 6 points per 240 cycles, so 14 points left last 560 cycles, 56 months.
    let words = BatteryRunway.words(battery: battery(health: 94, cycles: 240), setup: t0 - 2 * year, now: t0)
    #expect(words == "above 80% for about 5 more years")
}

@Test func runwaySaysNothingWhenItCannotBeHonest() {
    #expect(BatteryRunway.years(battery: battery(health: 94, cycles: 20), setup: t0 - 2 * year, now: t0) == nil)
    #expect(BatteryRunway.years(battery: battery(health: 94, cycles: 240), setup: t0 - 86_400 * 30, now: t0) == nil)
    #expect(BatteryRunway.years(battery: battery(health: 79, cycles: 900), setup: t0 - 4 * year, now: t0) == nil)
    #expect(BatteryRunway.years(battery: battery(health: 94, cycles: 240), setup: nil, now: t0) == nil)
    #expect(
        BatteryRunway.years(battery: battery(health: 90, cycles: 400, verdict: .serviceRecommended), setup: t0 - 3 * year, now: t0)
            == nil)
    // macOS set up again 7 months ago on a 3-year-old battery: 600 cycles look like 86 a month. Say nothing.
    #expect(BatteryRunway.years(battery: battery(health: 88, cycles: 600), setup: t0 - 7 * year / 12, now: t0) == nil)
    // Barely used: many years, not a made-up exact number.
    #expect(
        BatteryRunway.words(battery: battery(health: 100, cycles: 60), setup: t0 - 2 * year, now: t0) == "above 80% for many more years")
}

@Test func sleepBlockersNameTheAppSomeoneCanQuit() {
    let byPID: [Int32: [[String: Any]]] = [
        // caffeinate acting for T3 Code: T3 Code is the one to quit.
        10: [["AssertType": "PreventUserIdleSystemSleep", "AssertionOnBehalfOfPID": NSNumber(value: 20)]],
        // A system service: nothing to quit.
        30: [["AssertType": "PreventUserIdleSystemSleep", "AssertName": "com.apple.audio"]],
        // LightMac's own Keep Awake.
        40: [["AssertType": "PreventUserIdleDisplaySleep", "AssertName": "LightMac keeps this Mac awake"]],
    ]
    let names: [Int32: String] = [10: "caffeinate", 20: "T3 Code", 30: "coreaudiod", 40: "LightMac"]
    let apps: [Int32: String] = [20: "T3 Code", 40: "LightMac"]
    let blockers = SleepBlockers.from(byPID, name: { names[$0] }, app: { apps[$0] }, me: 40)
    #expect(blockers.first { $0.process == "caffeinate" }?.app == "T3 Code")
    #expect(blockers.first { $0.process == "coreaudiod" }?.app == nil)
    #expect(blockers.first { $0.process == "LightMac" }?.isSelf == true)
}

@Test func liveEnergyCountersReadThisProcess() {
    // Our own process is always readable without root.
    let mine = EnergyCounters.read().first { $0.pid == getpid() }
    #expect(mine != nil)
    #expect((mine?.started ?? 0) > 0)
}

/// Claude Code in a terminal is named, not charged to the terminal, and so is a build it starts; other programs are not.
@Test func anAgentAndWhatItRunsCountUnderTheAgent() {
    #expect(AgentProcesses.agent(executable: "/Users/me/.local/share/claude/versions/2.1.3") == "Claude Code")
    #expect(AgentProcesses.agent(executable: "/opt/homebrew/bin/codex") == "Codex")
    #expect(AgentProcesses.agent(executable: "/usr/bin/swift") == nil)
    #expect(AgentProcesses.agent(executable: "/opt/homebrew/bin/node") == nil, "node is never guessed at")
    // Terminal (10) → zsh (20) → claude (30) → zsh (40) → swift-frontend (50).
    let parents: [Int32: Int32] = [50: 40, 40: 30, 30: 20, 20: 10, 10: 1]
    let paths: [Int32: String] = [
        50: "/usr/bin/swift-frontend", 40: "/bin/zsh", 30: "/Users/me/.local/share/claude/versions/2.1.3", 20: "/bin/zsh",
        10: "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal",
    ]
    let agent = { (pid: Int32) in AgentProcesses.agent(of: pid, parent: { parents[$0] }, path: { paths[$0] }) }
    #expect(agent(50) == "Claude Code")
    #expect(agent(30) == "Claude Code")
    #expect(agent(20) == nil, "the shell the agent was started from is the terminal's")
    // A parent table that loops ends without an answer.
    #expect(AgentProcesses.agent(of: 7, parent: { $0 == 7 ? 8 : 7 }, path: { _ in "/bin/zsh" }) == nil)
}
