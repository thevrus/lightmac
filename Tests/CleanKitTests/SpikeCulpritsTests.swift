// Who made a Status chart rise: the apps that grew most in the ten seconds before the moment pointed at.
import Foundation
import Testing

@testable import CleanKit

private let t0 = Date(timeIntervalSince1970: 2_000_000)

private func app(_ name: String, cpu: Double = 0, memoryGB: Double = 0, gpu: Double? = nil, down: Double? = nil) -> ActivityApp {
    ActivityApp(
        name: name, bundle: "/Applications/\(name).app", pids: [1], cpu: cpu, memoryBytes: UInt64(memoryGB * 1_000_000_000),
        downPerSecond: down, upPerSecond: down == nil ? nil : 0, gpu: gpu)
}

private func sample(_ seconds: Double, _ apps: [ActivityApp], measured: Bool = true) -> ActivitySample {
    ActivitySample(takenAt: t0.addingTimeInterval(seconds), apps: apps, processes: [], networkMeasured: measured, gpuMeasured: measured)
}

@Test func theAppThatRoseIsNamedFirstWithItsRiseInPointsOfTheWholeMac() {
    var history = SpikeHistory()
    // Ten cores: 240% of one core is 24 points of the whole Mac.
    history.add(sample(0, [app("Aside", cpu: 20), app("Spotlight", cpu: 5), app("Mail", cpu: 50)]), cores: 10)
    history.add(sample(5, [app("Aside", cpu: 140), app("Spotlight", cpu: 7), app("Mail", cpu: 50)]), cores: 10)
    history.add(sample(10, [app("Aside", cpu: 260), app("Spotlight", cpu: 9), app("Mail", cpu: 40)]), cores: 10)

    let names = history.culprits(.cpu, at: t0.addingTimeInterval(10)) ?? []
    #expect(names.map(\.name) == ["Aside"])
    #expect(names.first?.rose == true)
    #expect(abs((names.first?.amount ?? 0) - 0.24) < 0.0001)
}

@Test func aSteadyMomentNamesWhoUsedTheMostThen() {
    var history = SpikeHistory()
    history.add(sample(0, [app("Mail", cpu: 300), app("Slack", cpu: 100)]), cores: 10)
    history.add(sample(5, [app("Mail", cpu: 300), app("Slack", cpu: 100)]), cores: 10)

    let names = history.culprits(.cpu, at: t0.addingTimeInterval(5)) ?? []
    #expect(names.map(\.name) == ["Mail", "Slack"])
    #expect(names.allSatisfy { !$0.rose })
}

@Test func aMomentBeforeAnyAppReadingNamesNobody() {
    var history = SpikeHistory()
    history.add(sample(30, [app("Mail", cpu: 300)]), cores: 10)
    #expect(history.culprits(.cpu, at: t0.addingTimeInterval(10)) == nil)
    // Nor one long after the last reading: app readings stopped, so the chart's moment says nothing about apps.
    #expect(history.culprits(.cpu, at: t0.addingTimeInterval(45)) == nil)
}

@Test func anAppThatOpenedDuringTheLookBackRoseFromNothing() {
    var history = SpikeHistory()
    history.add(sample(0, [app("Mail", memoryGB: 1)]), cores: 8)
    history.add(sample(5, [app("Mail", memoryGB: 1), app("Xcode", memoryGB: 3)]), cores: 8)

    let names = history.culprits(.memory, at: t0.addingTimeInterval(5)) ?? []
    #expect(names.map(\.name) == ["Xcode"])
    #expect(names.first?.amount == 3_000_000_000)
}

@Test func readingsWithoutGPUOrNetworkNumbersAreNeverCompared() {
    var history = SpikeHistory()
    // The first reading has no network numbers; comparing to it would make every app look like it rose.
    history.add(sample(0, [app("Dropbox", down: nil)], measured: false), cores: 8)
    history.add(sample(5, [app("Dropbox", down: 500_000)]), cores: 8)

    let names = history.culprits(.network, at: t0.addingTimeInterval(5)) ?? []
    #expect(names.map(\.name) == ["Dropbox"])
    #expect(names.first?.rose == false)
}

@Test func noiseIsNeverNamed() {
    var history = SpikeHistory()
    // Half a point of CPU is noise, and so is an app using almost nothing.
    history.add(sample(0, [app("Finder", cpu: 1)]), cores: 10)
    history.add(sample(5, [app("Finder", cpu: 6)]), cores: 10)
    #expect(history.culprits(.cpu, at: t0.addingTimeInterval(5)) == [])
}

@Test func readingsThatDriftPastFiveSecondsStillLookTenSecondsBack() {
    var history = SpikeHistory()
    // nettop takes a little over five seconds, so the reading two back is just over ten seconds old.
    history.add(sample(0, [app("Aside", cpu: 20)]), cores: 10)
    history.add(sample(5.05, [app("Aside", cpu: 30)]), cores: 10)
    history.add(sample(10.1, [app("Aside", cpu: 260)]), cores: 10)
    let names = history.culprits(.cpu, at: t0.addingTimeInterval(10.1)) ?? []
    #expect(abs((names.first?.amount ?? 0) - 0.24) < 0.0001)
}

@Test func twoAppsWithOneIdCountAsOne() {
    var history = SpikeHistory()
    let tool = ActivityApp(name: "node", bundle: nil, pids: [1], cpu: 200, memoryBytes: 0)
    history.add(sample(0, [tool, tool]), cores: 10)
    let names = history.culprits(.cpu, at: t0) ?? []
    #expect(names.map(\.name) == ["node"])
    #expect(abs((names.first?.amount ?? 0) - 0.4) < 0.0001)
}

@Test func readingsOlderThanTheChartAreForgotten() {
    var history = SpikeHistory()
    history.add(sample(0, [app("Mail", cpu: 300)]), cores: 10)
    history.add(sample(SpikeHistory.kept + 5, [app("Slack", cpu: 300)]), cores: 10)
    // The old reading is gone, so the moment compares with nothing and names who used the most then.
    let names = history.culprits(.cpu, at: t0.addingTimeInterval(SpikeHistory.kept + 5)) ?? []
    #expect(names.map(\.name) == ["Slack"])
    #expect(names.first?.rose == false)
}
