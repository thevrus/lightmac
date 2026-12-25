// What starts ticked in Clean: a hold always beats "used this week", wherever the item sits.
import Foundation
import Testing

@testable import CleanKit

private let home = Paths.home

private func cache(_ path: String, _ tier: Tier = .warm, bytes: UInt64 = 1_000_000_000, hold: ProjectHold? = nil) -> Item {
    var m = Measure()
    m.bytes = bytes
    m.newest = 1_000
    var i = Item(
        path: home + "/" + path, rule: "r", name: path, group: "", bucket: "build", cost: .rebuild, tier: tier, reasons: ["why"],
        rebuild: "the next build", measure: m)
    i.projectHold = hold
    return i
}

@Test(arguments: [ProjectHold.unchecked, .unsure("could not check"), .uncommitted, .worktree("node has it open"), .open("zsh")])
func aHeldItemIsNeverOfferedNorTheFolderAroundIt(hold: ProjectHold) {
    #expect(DeepClean.offers([cache("p/target", hold: hold)]).isEmpty)
    #expect(DeepClean.offers([cache("p/cache"), cache("p/cache/inner", hold: hold)]).isEmpty)
    #expect(DeepClean.tickedPicks([cache("p/target", hold: hold)], xcodeIsOpen: false, ignore: IgnoreList()).paths.isEmpty)
    #expect(DeepClean.oneClickBytes([cache("p/target", hold: hold)], xcodeIsOpen: false) == 0)
}

@Test func theNumberWithoutAPlanCountsEachByteOnceAndOnlyWhatCleanTicks() {
    let items = [
        cache("a", .cold, bytes: 100_000_000), cache("b", bytes: 200_000_000), cache("b/old", .cold, bytes: 50_000_000),
        cache("c", .review), cache("d", .hot), cache("p/node_modules", .cold), cache(".Trash/x"),
    ]
    #expect(DeepClean.oneClickBytes(items, xcodeIsOpen: false) == 350_000_000)
    let picks = DeepClean.tickedPicks(items, xcodeIsOpen: false, ignore: IgnoreList())
    #expect(picks.paths == [home + "/b"] && picks.bytes == 200_000_000, "what Clean takes anyway is not counted as more")
    var xcode = cache("dd")
    xcode.bucket = "xcode"
    #expect(DeepClean.oneClickBytes([xcode], xcodeIsOpen: true) == 0)
    #expect(DeepClean.oneClickBytes([xcode], xcodeIsOpen: false) == 1_000_000_000)
}

@Test func anUnreadableProcessListHoldsBuildFoldersAndOtherCheckoutsAreTheUsersWork() {
    let t = Tree()
    t.file("target/debug/x")
    #expect(Artifacts.authoredContent(t.root + "/target") == nil)
    for name in [".hg", ".svn", ".jj"] {
        t.dir("\(name)-t/\(name)")
        #expect(Artifacts.authoredContent(t.root + "/\(name)-t") == .authored("a \(name)"))
        #expect(Dependencies.userWork(t.root + "/\(name)-t") == .authored("a \(name)"))
    }
    t.file("mine/.env")
    #expect(Artifacts.authoredContent(t.root + "/mine") == .authored("a .env"))
    // A copy a build made further down is output.
    t.file("next/standalone/.env")
    #expect(Artifacts.authoredContent(t.root + "/next") == nil)
}
