// Anonymous usage counts: the switch stops everything and sizes leave rounded.
// A recording provider only; nothing is sent anywhere.
import Foundation
import Synchronization
import Testing

@testable import CleanKit
@testable import ClmApp

private final class Recorder: AnalyticsProvider {
    private let log = Mutex<[(String, [String: AnalyticsValue])]>([])
    var events: [String] { log.withLock { $0.map(\.0) } }
    var last: [String: AnalyticsValue]? { log.withLock { $0.last?.1 } }
    func send(_ event: String, _ properties: [String: AnalyticsValue]) { log.withLock { $0.append((event, properties)) } }
    func setEnabled(_ on: Bool) {}
}

@Test func theSwitchOffSendsNothing() {
    let recorder = Recorder()
    let on = Mutex(false)
    let analytics = Analytics(provider: recorder, enabled: { on.withLock { $0 } })
    analytics.track(.cleanUndone)
    #expect(recorder.events.isEmpty)
    on.withLock { $0 = true }
    analytics.track(.cleanFinished(freedBytes: 3_200_000_000))
    #expect(recorder.events == ["clean_finished"])
    #expect(recorder.last == ["freed": .text("1-5GB")], "sizes go out as a range, never exact bytes")
}

@Test func sizesAreRounded() {
    let mb: UInt64 = 1_000_000
    #expect(AnalyticsEvent.bucket(0) == "0")
    #expect(AnalyticsEvent.bucket(99 * mb) == "<100MB")
    #expect(AnalyticsEvent.bucket(100 * mb) == "100MB-1GB")
    #expect(AnalyticsEvent.bucket(1000 * mb) == "1-5GB")
    #expect(AnalyticsEvent.bucket(5000 * mb) == "5-20GB")
    #expect(AnalyticsEvent.bucket(25_000 * mb) == "20GB+")
}

/// "No telemetry" is a promise: nothing leaves until the person says yes.
@MainActor @Test func theSettingIsOffUntilTurnedOn() throws {
    let defaults = try #require(UserDefaults(suiteName: testSuite("clmfm-analytics")))
    #expect(!Analytics.isOn(defaults))
    #expect(!AppSettings(defaults: defaults).shareUsage)
    AppSettings(defaults: defaults).shareUsage = true
    #expect(Analytics.isOn(defaults), "Analytics reads the key Settings writes")
}
