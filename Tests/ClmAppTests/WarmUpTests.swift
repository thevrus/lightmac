import CleanKit
import Testing

@testable import ClmApp

/// Counts reads of the app list and holds each one until `open`, so a second visit can arrive mid-read.
@MainActor
private final class SlowUninstaller: Uninstaller {
    var reads = 0
    var open = false

    func started() async { while reads == 0 { await Task.yield() } }

    func installedApps() async -> [InstalledApp] {
        reads += 1
        while !open { await Task.yield() }
        return [FakeUninstaller.slack]
    }

    func plan(for app: InstalledApp) async -> UninstallPlan { await FakeUninstaller().plan(for: app) }
    func orphans() async -> [Leftover] { [] }
    func recheck(_ plan: UninstallPlan, picked: Set<String>) async -> [Refusal] { [] }
}

@MainActor @Test func aTabOpenedDuringTheWarmUpJoinsItsReadInsteadOfStartingAnother() async {
    let slow = SlowUninstaller()
    let model = UninstallModel(services: Services.fakes(uninstaller: slow), removals: Removals())
    let warm = Task { await model.load() }
    await slow.started()
    let visit = Task { await model.load() }
    for _ in 0..<20 { await Task.yield() }
    slow.open = true
    await warm.value
    await visit.value
    #expect(slow.reads == 1)
    #expect(model.apps.map(\.name) == ["Slack"])
}

@MainActor @Test func refreshPressedDuringARunningReadNeverLeavesTheListLoading() async {
    let slow = SlowUninstaller()
    let model = UninstallModel(services: Services.fakes(uninstaller: slow), removals: Removals())
    let warm = Task { await model.load() }
    await slow.started()
    let refresh = Task { await model.reload() }
    for _ in 0..<20 { await Task.yield() }
    slow.open = true
    await warm.value
    await refresh.value
    #expect(model.loaded, "a refresh that joined a running read still ends with the list loaded")
}
