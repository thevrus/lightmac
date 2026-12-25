import Foundation
import Testing
@testable import ClmApp

/// The picture comes from the path's text. Only an app in an app folder is looked at, once, and nothing else is read.
@Test func aPathsPictureReadsNothingButAnInstalledApp() {
    let home = "/Users/a"
    var asked: [String] = []
    func source(_ path: String, _ isFolder: Bool? = nil) -> FileIcons.Source {
        FileIcons.source(path: path, home: home, isFolder: isFolder) {
            asked.append($0)
            return true
        }
    }
    // Generic, and no read at all.
    #expect(source("/Users/a/Developer/shop") == .folder)
    #expect(source("~/Library/Caches/com.tinyspeck.slackmacgap") == .folder)
    #expect(source("/Users/a/Library/Preferences/com.apple.dt.Xcode.plist") == .kind("plist"))
    #expect(source("/Users/a/Desktop/report.pdf") == .kind("pdf"))
    #expect(source("/Volumes/Backup/old.dmg") == .kind("dmg"))
    #expect(source("/Users/a/Library/Logs/thing.weird", false) == .document)
    #expect(source("/Users/a/Desktop/notes", false) == .document)
    for sneaky in [
        "/Users/a/Library/Containers/com.x/Data/Thing.app", "/Users/a/library/Containers/X.app", "/Users/a//Library/Group Containers/X.app",
        "/Applications/../Users/a/Library/Containers/X.app", "/Applications/Sub/X.app", "/System/Volumes/Data/Applications/X.app",
        "/Users/b/Applications/X.app", "/Users/a/Desktop/X.app",
    ] {
        #expect(source(sneaky) != .app(sneaky), "\(sneaky)")
    }
    #expect(asked.isEmpty, "nothing outside the app folders is read")
    // An app where apps are: its own icon, after one look that it is a bundle there.
    #expect(source("/Applications/Xcode.app") == .app("/Applications/Xcode.app"))
    #expect(source("/applications//./Slack.app") == .app("/applications/Slack.app"))
    #expect(source("~/Applications/Tool.app") == .app("/Users/a/Applications/Tool.app"))
    #expect(source("/System/Applications/Notes.app") == .app("/System/Applications/Notes.app"))
    #expect(asked.count == 4)
    // A link in the app folder is not followed.
    #expect(FileIcons.source(path: "/Applications/Link.app", home: home) { _ in false } != .app("/Applications/Link.app"))
}

/// An app outside the app folders is the plain picture of an app: drawn once, then known at once, with no empty frame
/// each time its row shows. This is how Analyze shows an app in a folder of downloads.
@MainActor @Test func anAppOutsideTheAppFoldersIsKnownAfterItsFirstLook() async {
    let path = "/nowhere/Downloads/Thing.app"
    #expect(FileIcons.source(path: path, home: "/Users/a", isFolder: false) { _ in true } == .kind("app"))
    _ = await FileIcons.load(path, isFolder: false)
    #expect(FileIcons.known(path, isFolder: false) != nil)
}
