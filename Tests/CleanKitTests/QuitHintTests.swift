import Foundation
import Testing
@testable import CleanKit

// "Quit Slack to free 1.2 GB more." after a clean (priorities 11c). No disk is read: sizes and ages are given.

private let now: Int64 = 1_000_000_000

private func measure(_ bytes: UInt64, ageDays: Double) -> Measure {
    var m = Measure()
    m.bytes = bytes
    m.newest = now - Int64(ageDays * 86400)
    return m
}

private func scanned(_ apps: [String], ageDays: Double, running: Set<String>, verdict: Verdict? = nil) -> Item {
    var o = ScanOptions()
    o.now = now
    var r = Rule.stub(id: "r")
    r.running_apps = apps
    let c = Candidate(path: "/h/Library/Caches/r", rule: r, fromEach: false, verdict: verdict)
    return Scanner(catalog: Catalog(rules: [r]), options: o).item(for: c, measure: measure(500_000_000, ageDays: ageDays), running: running)
}

@Test func anItemKeptByOneRunningAppSaysWhatItWouldBeWithoutIt() {
    let held = scanned(["Slack"], ageDays: 30, running: ["Slack"])
    #expect(held.tier == .hot && held.appHold == AppHold(app: "Slack", tier: .cold))
    // Used yesterday: quitting does not make it one-click.
    #expect(scanned(["Slack"], ageDays: 1, running: ["Slack"]).appHold?.tier == .warm)
    // Not running: nothing holds it.
    #expect(scanned(["Slack"], ageDays: 30, running: []).appHold == nil)
    // Two of its apps run: quitting one frees nothing, so no single app is named.
    #expect(
        scanned(["Google Chrome", "Google Chrome Beta"], ageDays: 30, running: ["Google Chrome", "Google Chrome Beta"]).appHold == nil)
    // Another keep reason stays after the app quits.
    var keep = Verdict()
    keep.floor = .review
    #expect(scanned(["Slack"], ageDays: 30, running: ["Slack"], verdict: keep).appHold?.tier == .review)
    // Used just now (by `usedAt`, not its newest write): quitting would still leave it warm,
    // so the hint must not promise a one-click clean.
    var justUsed = Verdict()
    justUsed.usedAt = now
    #expect(scanned(["Slack"], ageDays: 90, running: ["Slack"], verdict: justUsed).appHold?.tier.autoCleanable == false)
}

private func hot(
    _ app: String, _ bytes: UInt64, then tier: Tier = .cold, now nowTier: Tier = .hot, path: String? = nil, rule: String = "r"
) -> Item {
    var m = Measure()
    m.bytes = bytes
    return Item(
        path: path ?? "/h/\(app)/\(bytes)", rule: rule, name: app, group: "", bucket: "caches", cost: .rebuild, tier: nowTier,
        reasons: ["\(app) is running"], rebuild: nil, measure: m, appHold: AppHold(app: app, tier: tier))
}

@Test func theHintNamesTheOneAppThatFreesTheMost() {
    let items = [hot("Slack", 700_000_000), hot("Slack", 500_000_000), hot("Spotify", 900_000_000)]
    let hint = QuitHint.best(items, maxTier: .idle, apps: ["Slack": "Slack", "Spotify": "Spotify"])
    #expect(hint == QuitHint(app: "Slack", bytes: 1_200_000_000))
    #expect(hint?.line == "Quit Slack to free 1.2 GB more.")
}

@Test func theHintStaysQuietWhenQuittingWouldNotLetEnoughGo() {
    // Under 100 MB.
    #expect(QuitHint.best([hot("Slack", 99_000_000)], maxTier: .idle, apps: ["Slack": "Slack"]) == nil)
    #expect(QuitHint.best([hot("Slack", 100_000_000)], maxTier: .idle, apps: ["Slack": "Slack"])?.bytes == 100_000_000)
    // Quit since the scan.
    #expect(QuitHint.best([hot("Slack", 1_000_000_000)], maxTier: .idle, apps: [:]) == nil)
    // Would still be warm, or need a decision: one click never takes it.
    #expect(QuitHint.best([hot("Slack", 1_000_000_000, then: .warm)], maxTier: Plan.deep.maxTier, apps: ["Slack": "Slack"]) == nil)
    #expect(QuitHint.best([hot("Slack", 1_000_000_000, then: .review)], maxTier: .idle, apps: ["Slack": "Slack"]) == nil)
    // Above what this plan takes: quick takes junk only.
    #expect(QuitHint.best([hot("Slack", 1_000_000_000, then: .cold)], maxTier: Plan.quick.maxTier, apps: ["Slack": "Slack"]) == nil)
    // Raised past hot by something else (the hidden list): quitting does not free it.
    #expect(QuitHint.best([hot("Slack", 1_000_000_000, now: .review)], maxTier: .idle, apps: ["Slack": "Slack"]) == nil)
}

@Test func anOldSavedReportWithoutHoldsStillReads() throws {
    let item = hot("Slack", 1)
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(item)) as! [String: Any]
    json["appHold"] = nil
    let back = try JSONDecoder().decode(Item.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(back.appHold == nil && back.path == item.path)
}

@Test func theHintNamesOnlyAnAppInTheDockByTheNameTheMacShows() {
    let big: UInt64 = 1_000_000_000
    // The rule lists `zoom.us`; the Dock calls it Zoom.
    #expect(QuitHint.best([hot("zoom.us", big)], maxTier: .idle, apps: ["zoom.us": "Zoom"])?.line == "Quit Zoom to free 1.0 GB more.")
    // A daemon or helper running under that name is no app to quit.
    #expect(QuitHint.best([hot("photoanalysisd", big)], maxTier: .idle, apps: ["Slack": "Slack"]) == nil)
    // Electron is many apps: quitting the one called Electron does not free their cache.
    #expect(QuitHint.best([hot("Electron", big)], maxTier: .idle, apps: ["Electron": "Electron"]) == nil)
}

@Test func theHintLeavesOutWhatCleanTookOrCannotTake() {
    let big: UInt64 = 1_000_000_000, apps = ["Slack": "Slack"]
    // Moved by this clean (picked by hand), or inside what it moved.
    let moved = hot("Slack", big, path: "/h/Library/Caches/Slack")
    #expect(QuitHint.best([moved], maxTier: .idle, apps: apps, taken: [moved.path]) == nil)
    #expect(QuitHint.best([moved], maxTier: .idle, apps: apps, taken: ["/h/Library/Caches"]) == nil)
    #expect(QuitHint.best([moved], maxTier: .idle, apps: apps, taken: ["/h/Library/Caches/Sl"])?.bytes == big)
    // macOS's temporary folder for this account: the remover refuses it.
    var temp = hot("Slack", big)
    temp.reasons.append(KeepSafe.perUserTempReason)
    #expect(QuitHint.best([temp], maxTier: .idle, apps: apps) == nil)
    // A project's dependency folder: the old-project rule decides it, not the app.
    #expect(QuitHint.best([hot("Slack", big, path: "/h/code/shop/node_modules")], maxTier: .idle, apps: apps) == nil)
}

@Test func anAppHoldOnWhatLaterChecksJudgeIsDropped() {
    // A build folder of a project open in a terminal, whose rule also waits for a running app: the open-project check
    // skips it as already hot, so quitting the app could still leave it held. Read-aware caches the same.
    var items = [
        hot("Xcode", 1_000_000_000, path: "/h/code/shop/target"), hot("bun", 1_000_000_000, rule: Scanner.readAwareRules.first!),
        hot("Slack", 1_000_000_000, path: "/h/Library/Caches/Slack"),
    ]
    Scanner.dropUnsureHolds(&items, checkedLater: ["/h/code/shop/target"])
    #expect(items.map(\.appHold?.app) == [nil, nil, "Slack"])
}
