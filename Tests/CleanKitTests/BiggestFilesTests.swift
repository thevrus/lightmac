import Foundation
import Testing

@testable import CleanKit

/// A fake home in a temp folder. Sizes are small: the finder's limits are lowered to match.
private final class BigHome {
    let home: String
    init() throws {
        let path = NSTemporaryDirectory() + "clm-biggest-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        home = try #require(Paths.real(path))
    }
    deinit { try? FileManager.default.removeItem(atPath: home) }

    func put(_ rel: String, kb: Int, daysOld: Double = 0) throws {
        let path = home + "/" + rel
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Data(repeating: 7, count: kb * 1024).write(to: URL(fileURLWithPath: path))
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -daysOld * 86_400)], ofItemAtPath: path)
    }

    /// Big is 400 KB, old is 100 KB.
    func find(_ opened: @escaping @Sendable (String) -> BigFile.Opened = { _ in .unknown }) -> [BigFile] {
        var finder = BiggestFilesFinder(home: home)
        finder.big = 400 * 1024
        finder.old = 100 * 1024
        finder.opened = opened
        return finder.find().files
    }
    func names(_ files: [BigFile]) -> [String] { files.map { String($0.path.dropFirst(home.count + 1)) } }
}

@Suite struct BiggestFilesTests {
    @Test func listsBigFilesFromEveryDepthBiggestFirst() throws {
        let h = try BigHome()
        try h.put("top.zip", kb: 500)
        try h.put("a/b/c/d/deep.mov", kb: 900)
        try h.put("a/small.txt", kb: 4)
        #expect(h.names(h.find()) == ["a/b/c/d/deep.mov", "top.zip"])
    }

    @Test func leavesOutAppDataAppsLibrariesAndRepositories() throws {
        let h = try BigHome()
        for rel in [
            "Library/Containers/vm.raw", "library-notes/keep.bin", ".ollama/model", "My.app/Contents/big",
            "Pictures/P.photoslibrary/o/a.jpg",
            "code/.git/pack", "code/data.bin", "web/node_modules/x/y",
        ] {
            try h.put(rel, kb: 500)
        }
        #expect(h.names(h.find()) == ["library-notes/keep.bin"])
    }

    @Test func aSmallerFileIsListedOnlyWhenKnownToBeUnused() throws {
        let h = try BigHome()
        for name in ["opened-long-ago", "opened-lately", "never-old", "never-new", "unknown"] { try h.put(name, kb: 150, daysOld: 400) }
        try h.put("written-lately", kb: 150, daysOld: 3)
        let long = Date(timeIntervalSinceNow: -300 * 86_400), lately = Date(timeIntervalSinceNow: -5 * 86_400)
        let files = h.find { path in
            switch (path as NSString).lastPathComponent {
            case "opened-long-ago", "written-lately": .at(long)
            case "opened-lately": .at(lately)
            case "never-old": .never(arrived: long)
            // An old date inside a file downloaded this week.
            case "never-new": .never(arrived: lately)
            default: .unknown
            }
        }
        #expect(Set(h.names(files)) == ["opened-long-ago", "never-old"])
    }

    @Test func foldersTheRemoverNeverTouchesAreNotMovable() throws {
        let h = try BigHome()
        for rel in ["Documents/a.bin", "Movies/x/b.mov", "Downloads/c.iso"] { try h.put(rel, kb: 500) }
        let files = h.find()
        #expect(files.count == 3)
        #expect(h.names(files.filter(\.movable)) == ["Downloads/c.iso"])
    }

    @Test func aHardLinkSaysItSharesItsSpace() throws {
        let h = try BigHome()
        try h.put("a.bin", kb: 500)
        try FileManager.default.linkItem(atPath: h.home + "/a.bin", toPath: h.home + "/b.bin")
        let files = h.find()
        #expect(files.count == 2 && files.allSatisfy(\.shared))
    }

    @Test func stoppingSaysTheListIsPartial() throws {
        let h = try BigHome()
        #expect(BiggestFilesFinder(home: h.home).find(stop: { true }).stopped)
        #expect(!BiggestFilesFinder(home: h.home).find().stopped)
    }
}
