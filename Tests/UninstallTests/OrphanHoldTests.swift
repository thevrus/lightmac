// What holds an orphan back is a typed hold, never words read back; an app folder that cannot be read holds every
// orphan; the word for a leftover comes from the folder it was found in.
import CleanKit
import Darwin
import Foundation
import Testing

@testable import Uninstall

@Test func theStayDecisionReadsTheHoldNotTheWords() {
    // `staying` never sees a reason, so rewording one cannot move a documents-holding container into the offer.
    #expect(LeftoverUninstaller.staying([.documents], sizeKnown: true) == .documents)
    #expect(LeftoverUninstaller.staying([.unreadable], sizeKnown: true) == .unreadable)
    #expect(LeftoverUninstaller.staying([], sizeKnown: false) == .unreadable)
    #expect(LeftoverUninstaller.staying([.appsUnread], sizeKnown: true) == .appsUnread)
    #expect(LeftoverUninstaller.staying([.vmDisk(docker: false), .tooLarge, .incomplete], sizeKnown: true) == nil)
}

@Test func aContainerHoldingDocumentsStaysWhateverItsReasonSays() async throws {
    let f = try Fixture()
    let container = try f.dir("~/Library/Containers/com.gone.writer")
    try f.file("~/Library/Containers/com.gone.writer/Data/Documents/novel.txt")

    let finds = await f.uninstaller.orphanFinds(claimedBy: [])
    let find = try #require(finds.first { $0.leftover.path == container })
    #expect(find.holds == [.documents])
    let report = await f.uninstaller.orphanReport()
    #expect(!report.items.contains { $0.path == container })
    #expect(report.groups.flatMap(\.kept).first { $0.path == container }?.reason == "holds documents")
}

@Test func anAppFolderThatCannotBeReadHoldsEveryOrphan() async throws {
    let f = try Fixture()
    let locked = try f.dir("/Applications/Vendor")
    try f.app("/Applications/Vendor/Player.app", id: "com.gone.player")
    let container = try f.dir("~/Library/Containers/com.gone.player")
    try f.file("~/Library/Containers/com.gone.player/Data/Library/cache.db", bytes: 5000)
    #expect(chmod(locked, 0) == 0)
    defer { chmod(locked, 0o755) }

    let report = await f.uninstaller.orphanReport()
    #expect(!report.items.contains { $0.path == container }, "an app in the folder that could not be read may claim it")
    let kept = report.groups.flatMap(\.kept).first { $0.path == container }
    #expect(kept?.reason == LeftoverUninstaller.Hold.appsUnread.phrase)
    #expect(report.notes.contains { LeftoverUninstaller.isAboutAccess($0) && $0.contains("Vendor") })
    let plain = await f.uninstaller.orphans()
    #expect(plain.first { $0.path == container }?.preselected == false)

    // Read again, the app is there and claims its container.
    chmod(locked, 0o755)
    let open = await f.uninstaller.orphanReport()
    #expect(!open.items.contains { $0.path == container })
    #expect(!open.groups.flatMap(\.kept).contains { $0.path == container })
}

@Test func aLeftoverSaysWhatItIsFromTheFolderItWasFoundIn() async throws {
    let f = try Fixture()
    let scripts = try f.dir("~/Library/Application Scripts/com.gone.player")
    let container = try f.dir("~/Library/Containers/com.gone.player")
    let finds = await f.uninstaller.orphanFinds(claimedBy: [])
    let s = try #require(finds.first { $0.leftover.path == scripts }?.leftover)
    let c = try #require(finds.first { $0.leftover.path == container }?.leftover)
    #expect(UninstallWords.kind(of: s) == "Scripts", "was \"Other files\"")
    #expect(UninstallWords.kind(of: c) == UninstallWords.kind(of: container))
}

@Test func everyFolderKindSaysWhatThePathGuessSaid() {
    for (dir, kind) in LeftoverUninstaller.locations(.fixture(root: "/Users/someone")) where kind != .applicationScripts {
        let path = dir + "/com.some.app"
        #expect(kind.leftoverKind.word == UninstallWords.kind(of: path), "\(path)")
    }
}

@Test func zapNeverListsMatchTheirValuesAndTheSharedOne() {
    #expect(
        LeftoverUninstaller.zapHomeKept == [
            "Library", "Documents", "Desktop", "Downloads", "Pictures", "Movies", "Music", "Public", "Applications", ".config",
            ".local", ".cache", ".ssh", ".gnupg", ".Trash",
        ])
    let never = Set(SafetyPage.neverHome.map(\.place))
    #expect(LeftoverUninstaller.userData.allSatisfy(never.contains))
}

@Test func aToolsIdentifierIsKnownByItsShape() {
    #expect(LeftoverUninstaller.looksLikeATool("com.microsoft.playwright.chromium"))
    #expect(LeftoverUninstaller.looksLikeATool("org.python.python"))
    #expect(LeftoverUninstaller.looksLikeATool("dev.some-cli"))
    #expect(!LeftoverUninstaller.looksLikeATool("com.spotify.client"))
}
