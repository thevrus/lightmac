// The update feed and the public key. Nothing here talks to Sparkle or the network.
import Foundation
import Testing

@testable import ClmApp

@Test func updateFeedAllowsOnlyItsHTTPSAddress() {
    #expect(UpdateFeed.allowed(UpdateFeed.url) == UpdateFeed.url)
    let http = "http://github.com/thevrus/lightmac/releases/latest/download/appcast.xml"
    #expect(UpdateFeed.allowed(http) == nil)
    #expect(UpdateFeed.allowed("https://example.com/appcast.xml") == nil)
}

@Test func publicKeyRejectsThePlaceholder() {
    #expect(UpdateFeed.keyIsReal(UpdateFeed.publicKeyPlaceholder) == false)
    #expect(UpdateFeed.keyIsReal(nil) == false)
    #expect(UpdateFeed.keyIsReal("pfIShU4dEXqPd5ObYNfDBiQWcXozk7estwzTnF9BamQ=") == true)
}

@Test func releaseNotesStayPlainText() {
    let notes = UpdateFeed.plainNotes(
        "<p>Fixed a crash.</p><img src=\"https://evil.example/a.png\"><script src=\"https://evil.example/x.js\"></script>")
    #expect(notes == "Fixed a crash.")
    #expect(!notes.contains("<"))
    #expect(!notes.contains("evil.example"))
    #expect(UpdateFeed.plainNotes("Tom &amp; Jerry") == "Tom & Jerry")
    #expect(UpdateFeed.plainNotes("Fixed <still") == "Fixed <still")
}

@Test func releasePlistUsesTheAppFeedAndRefusesSilentInstall() throws {
    let plist = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("scripts/release/Info.plist")
    let root = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil) as? [String: Any]
    let dict = try #require(root)
    #expect(dict["SUFeedURL"] as? String == UpdateFeed.url)
    #expect(dict["SUAutomaticallyUpdate"] as? Bool == false)
    #expect(dict["SUAllowsAutomaticUpdates"] as? Bool == false)
}
