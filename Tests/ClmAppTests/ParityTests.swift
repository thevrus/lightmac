import CleanKit
import Testing

@testable import ClmApp

/// Owner, 2026-12-11: what the app can do, `clm` can do, or a line says why not. Every engine the app holds (`Services`)
/// must be claimed. This does not see a new button on an engine that is already claimed: review does.
private func unclaimed(_ labels: [String]) -> [String] {
    /// Facts about the app's own state, and its opt-in usage counts: nothing a person does.
    let notActions: Set<String> = ["system", "rulesProblem", "analytics"]
    let claimed = Set(
        ActionList.all.flatMap(\.services) + ActionList.appOnly.flatMap(\.services) + ActionList.planned.flatMap(\.services))
    return labels.filter { !claimed.contains($0) && !notActions.contains($0) }
}

@MainActor @Test func everyEngineOfTheAppHasACommandOrAReason() {
    let labels = Mirror(reflecting: Services.fakes).children.compactMap(\.label)
    #expect(labels.count > 20)
    let missing = unclaimed(labels)
    #expect(missing.isEmpty, "\(missing): add a clm command for it, or a line to ActionList.appOnly that says why it stays in the app")
    // An engine nobody thought of does not pass.
    #expect(unclaimed(labels + ["shredder"]) == ["shredder"])
}

@Test func everyAppOnlyLineSaysWhy() {
    #expect(ActionList.appOnly.allSatisfy { !$0.name.isEmpty && !$0.why.isEmpty })
    // A planned command is not there yet: once it is, its planned line goes.
    for p in ActionList.planned { #expect(ActionList.action(p.command) == nil, "\(p.command) is built: take it out of planned") }
}
