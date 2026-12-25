// "Not used lately" (logic ported from Spare, MIT): only watched time counts, and the app in front is never idle.
import Foundation
import Testing

@testable import CleanKit

private let start = Date(timeIntervalSince1970: 1_000_000)
private func at(hours: Double) -> Date { start.addingTimeInterval(hours * 3600) }

@Test func timeBeforeWatchingStartedNeverCounts() {
    let log = AppUseLog(watchingSince: start)
    // Launched a day before LightMac started watching, never seen in front since.
    let launched = start.addingTimeInterval(-24 * 3600)
    #expect(log.unused("/Applications/Slack.app", launched: launched, now: at(hours: 1)) == 3600)
    #expect(IdleApps.find([("/Applications/Slack.app", launched)], log: log, now: at(hours: 1)).isEmpty)
    #expect(IdleApps.find([("/Applications/Slack.app", launched)], log: log, now: at(hours: 3)).first?.unused == TimeInterval(3 * 3600))
}

@Test func theFrontmostAppIsNeverIdle() {
    var log = AppUseLog(watchingSince: start, frontmost: "/Applications/Xcode.app")
    #expect(log.unused("/Applications/Xcode.app", launched: nil, now: at(hours: 10)) == 0)
    log.activated("/Applications/Safari.app", at: at(hours: 1))
    #expect(log.unused("/Applications/Safari.app", launched: nil, now: at(hours: 9)) == 0)
    // Xcode was in front until Safari came forward, so its unused time starts then, not at its own activation.
    #expect(log.unused("/Applications/Xcode.app", launched: nil, now: at(hours: 4)) == 3 * 3600)
}

@Test func anAppLaunchedAfterWatchingStartedCountsFromItsLaunch() {
    let log = AppUseLog(watchingSince: start)
    #expect(log.unused("/Applications/Zoom.app", launched: at(hours: 5), now: at(hours: 6)) == 3600)
    #expect(log.unused("/Applications/Zoom.app", launched: nil, now: at(hours: 6)) == 6 * 3600)
}

@Test func onlyAppsPastTheThresholdShowLongestFirst() {
    var log = AppUseLog(watchingSince: start)
    log.activated("/Applications/A.app", at: at(hours: 1))
    log.activated("/Applications/B.app", at: at(hours: 2))
    log.activated("/Applications/C.app", at: at(hours: 4))
    // A last in front until 2 h, B until 4 h, C in front now.
    let found = IdleApps.find(
        [("/Applications/A.app", nil), ("/Applications/B.app", nil), ("/Applications/C.app", nil)], log: log, now: at(hours: 5.5))
    #expect(found.map(\.path) == ["/Applications/A.app"], "B at 1.5 h is under two hours; C is in front")
    #expect(IdleApps.threshold == 2 * 3600)
    let exactly = IdleApps.find([("/Applications/B.app", nil)], log: log, now: at(hours: 6))
    #expect(exactly.map(\.path) == ["/Applications/B.app"], "two hours counts")
    let later = IdleApps.find([("/Applications/B.app", nil), ("/Applications/A.app", nil)], log: log, now: at(hours: 9))
    #expect(later.map(\.path) == ["/Applications/A.app", "/Applications/B.app"])
}

@Test func unusedTimeInPlainWords() {
    #expect(IdleApps.describe(5 * 3600 + 1800) == "Not used in 5 h")
    #expect(IdleApps.describe(3 * 86400) == "Not used in 3 days")
    #expect(IdleApps.describe(25 * 60) == "Not used in 25 min")
}

@Test func eightHoursAsleepDoNotCountAsUnused() {
    var log = AppUseLog(watchingSince: start)
    log.activated("/Applications/Slack.app", at: at(hours: 0))
    log.activated("/Applications/Xcode.app", at: at(hours: 0.1))
    // Slack was used until 0.1 h; the Mac sleeps 8 h, then is awake 10 minutes.
    log.skip(from: at(hours: 0.2), to: at(hours: 8.2))
    let now = at(hours: 8.2 + 10.0 / 60)
    #expect(IdleApps.find([("/Applications/Slack.app", nil)], log: log, now: now).isEmpty)
    #expect(abs(log.unused("/Applications/Slack.app", launched: nil, now: now) - 16 * 60) < 0.001, "6 min before sleep, 10 after")
}

@Test func anotherUsersSessionDoesNotCountAsUnused() {
    var log = AppUseLog(watchingSince: start, frontmost: "/Applications/Xcode.app")
    // Slack open since watching started; the person switches to another user for 5 h after one hour.
    log.skip(from: at(hours: 1), to: at(hours: 6))
    #expect(IdleApps.find([("/Applications/Slack.app", nil)], log: log, now: at(hours: 6.5)).isEmpty)
    #expect(IdleApps.find([("/Applications/Slack.app", nil)], log: log, now: at(hours: 7)).first?.unused == TimeInterval(2 * 3600))
}

@Test func timeAwayBeforeTheLastUseIsNotSkippedTwice() {
    var log = AppUseLog(watchingSince: start)
    log.skip(from: at(hours: 1), to: at(hours: 3))
    log.activated("/Applications/Slack.app", at: at(hours: 4))
    log.activated("/Applications/Xcode.app", at: at(hours: 4))
    #expect(log.unused("/Applications/Slack.app", launched: nil, now: at(hours: 7)) == 3 * 3600)
    // An app launched while away counts from its launch, less the part still away.
    #expect(log.unused("/Applications/Zoom.app", launched: at(hours: 2), now: at(hours: 7)) == 4 * 3600)
}

@Test func busyMeansTwoPercentOnAverageOverTheLastMinute() {
    var cpu = RecentCPU()
    cpu.add(["music": 8, "notes": 0.1], at: start)
    #expect(cpu.busy("notes"), "one reading is not enough to call anything quiet")
    for n in 1...3 { cpu.add(["notes": 0.1], at: start.addingTimeInterval(Double(n) * 5)) }
    #expect(!cpu.busy("notes"))
    #expect(cpu.average("music") == 2, "missing from a reading counts 0 there")
    cpu.add([:], at: start.addingTimeInterval(61))
    #expect(cpu.average("music") == 0, "readings older than a minute are forgotten")
    #expect(IdleApps.busyCPU == 2)
    #expect(IdleApps.smallMemory == 300 * 1_048_576)
}
