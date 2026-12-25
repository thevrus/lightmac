// What Left alone says about each item: one plain sentence, true for the hold it stands for.
@testable import CleanKit
import Foundation
import Testing

@testable import ClmApp

private func kept(
    _ tier: Tier, _ reasons: [String] = [], path: String = "/h/Library/Caches/a", bytes: UInt64 = 5_000_000, app: AppHold? = nil,
    project: ProjectHold? = nil
) -> Item {
    var m = Measure()
    m.bytes = bytes
    var item = Item(
        path: path, rule: "t", name: "Cache", group: "g", bucket: "caches", cost: .redownload, tier: tier, reasons: reasons, rebuild: nil,
        measure: m)
    item.appHold = app
    item.projectHold = project
    return item
}

private let running = ["Slack": "Slack", "zoom.us": "Zoom", "Electron": "Electron"]

@Test func aKeptItemNamesTheAppToQuitOnlyWhenQuittingIsEnough() {
    let free = "In use by Zoom. Quit it and scan again to clean this."
    let held = kept(.hot, ["zoom.us is running"], app: AppHold(app: "zoom.us", tier: .cold))
    #expect(KeptWords.why(held, apps: running) == free, "the Mac's own name, however small the item")
    // Quit, it would still be recently used: the app is named, nothing is promised.
    let recent = kept(.hot, ["Slack is running"], app: AppHold(app: "Slack", tier: .warm))
    #expect(KeptWords.why(recent, apps: running) == "In use by Slack. The next scan checks it again.")
    // Not an app one can quit, not running any more, or a name many apps share.
    let unnamed: [(String, [String: String])] = [("photoanalysisd", running), ("Slack", [:]), ("Electron", running)]
    for (hold, apps) in unnamed {
        let item = kept(.hot, ["\(hold) is running"], app: AppHold(app: hold, tier: .cold))
        #expect(KeptWords.why(item, apps: apps) == "In use at the last scan. The next scan checks it again.")
        #expect(KeptWords.next([item], apps: apps) == nil)
    }
    // Its project is open too: quitting the app would not be enough.
    let both = kept(.hot, app: AppHold(app: "Slack", tier: .cold), project: .open("zsh"))
    #expect(KeptWords.quit(both, apps: running) == nil)
}

@Test func aKeptGroupNamesTheAppThatKeepsTheMost() {
    let slack = AppHold(app: "Slack", tier: .cold), zoom = AppHold(app: "zoom.us", tier: .idle)
    let items = [
        kept(.hot, bytes: 1_000_000_000, app: slack), kept(.hot, bytes: 1_000_000_000, app: slack),
        kept(.hot, bytes: 1_500_000_000, app: zoom),
        kept(.warm, bytes: 9_000_000_000),
    ]
    #expect(KeptWords.next(items, apps: running) == "Quit Slack, then scan again to clean \(UInt64(2_000_000_000).bytesText)")
    #expect(KeptWords.next([items[3]], apps: running) == nil)
}

@Test func everyHoldHasItsOwnPlainSentence() {
    let cases: [(Item, String)] = [
        (kept(.protected, ["holds data, not a cache"]), "This may hold files or settings you need. Clean never removes it."),
        (kept(.review, ["needs your decision"]), "This may hold files or settings you need. Clean never removes it."),
        (
            kept(.cold, path: "/h/code/shop/node_modules"),
            "Part of one of your projects. Clean takes it only when the project has not changed for 90 days."
        ),
        (kept(.hot, project: .open("node")), "Part of a project that was open at the last scan. The next scan checks it again."),
        (kept(.warm, project: .uncommitted), "Part of a project you worked on in the last week, so it stays for now."),
        (kept(.warm, project: .worktree("hot")), "Part of a project an AI assistant may still be using, so it stays for now."),
        (
            kept(.warm, project: .unchecked),
            "LightMac could not check whether this project is open, so it stays. The next scan checks it again."
        ),
        (kept(.warm, project: .unsure("part of it stays: x")), "Part of this may still be in use, so it stays for now."),
        (kept(.hot, ["bun is running"]), "In use at the last scan. The next scan checks it again."),
        (
            kept(.hot, ["last changed 5 min ago"]),
            "Changed shortly before the last scan, so it may be in use. The next scan checks it again."
        ),
        (
            kept(.hot, ["could not check which files are open"]),
            "LightMac could not check whether this is in use, so it stays. The next scan checks it again."
        ),
        (kept(.warm, ["last changed 2 d ago"]), "Used recently. Clean offers it after it goes unused for a while."),
        (kept(.idle), "LightMac could not be sure this is safe to move, so it stays. The next scan checks it again."),
    ]
    for (item, words) in cases {
        let said = KeptWords.why(item, apps: running)
        #expect(said == words)
        for engine in ["hot", "warm", "only removed", "("] {
            #expect(!said.localizedCaseInsensitiveContains(engine), "\(said) has an engine word")
        }
    }
}
