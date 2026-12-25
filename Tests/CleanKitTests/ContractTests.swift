import Testing

@testable import CleanKit

/// The tier rules, record and undo every remover must honour live in CleanExecTests (`removerTierContract`),
/// run against FakeRemover and TrashRemover alike.

/// A remover that refuses the app bundle: the leftovers must stay too.
private struct RefusesBundle: Remover {
    let bundle: String
    func plan(_ items: [Item], maxTier: Tier, picked: Set<String>) -> RemovalPlan {
        RemovalPlan(
            items: items.filter { $0.path != bundle },
            refused: items.filter { $0.path == bundle }.map { Refusal(path: $0.path, reason: "not owned by you") })
    }
    func execute(_ plan: RemovalPlan) async throws -> RemovalRecord { RemovalRecord(id: "x", date: .now, moved: [], refused: []) }
    func undo(_ recordID: String) async throws -> UndoResult { UndoResult(restored: [], failed: []) }
    func history() -> [RemovalRecord] { [] }
}

@Test func uninstallMovesNothingWhenTheAppItselfIsRefused() {
    let app = InstalledApp(bundleID: "com.x.app", name: "X", path: "/Applications/X.app", version: nil, bytes: 10, cask: nil)
    let leftover = Leftover(
        path: "/Users/u/Library/Caches/com.x.app", bytes: 5, confidence: .certain, reason: "bundle ID", preselected: true)
    let plan = RefusesBundle(bundle: app.path).plan(
        uninstall: UninstallPlan(app: app, leftovers: [leftover], notes: []), picked: [leftover.path])
    #expect(plan.items.isEmpty)
    #expect(plan.refused.map(\.path) == [app.path, leftover.path])
}
