import Darwin
import Foundation
import Testing
@testable import CleanKit

/// A fake home in a temp folder. Every file has its age set, so none is "changed in the last hour" unless asked.
private struct DupeHome {
    let home: String

    init() throws {
        let base = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("dupes-\(UUID().uuidString)").path
        home = RemovalPath.real(base)
        for f in DuplicateFinder.standardFolders {
            try FileManager.default.createDirectory(atPath: home + "/" + f, withIntermediateDirectories: true)
        }
    }

    @discardableResult
    func put(_ rel: String, _ text: String, daysOld: Double = 30) throws -> String {
        let path = home + "/" + rel
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: URL(fileURLWithPath: path))
        age(path, daysOld)
        return path
    }

    func age(_ path: String, _ days: Double) {
        let t = Date().addingTimeInterval(-days * 86400)
        try? FileManager.default.setAttributes([.modificationDate: t], ofItemAtPath: path)
    }

    func find(added: [String] = []) -> DuplicateReport { DuplicateFinder(home: home, added: added).find() }
}

private enum RemovalPath {
    static func real(_ p: String) -> String {
        try? FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true)
        guard let r = realpath(p, nil) else { return p }
        defer { free(r) }
        return String(cString: r)
    }
}

@Suite struct DuplicatesTests {
    @Test func copySuffixes() {
        for name in ["a 1.pdf", "a (1).pdf", "a copy.pdf", "a copy 2.pdf", "a 2.pdf"] {
            #expect(DuplicateFinder.hasCopySuffix("/x/" + name))
        }
        for name in ["a.pdf", "a1.pdf", "copy.pdf", "a(1).pdf"] { #expect(!DuplicateFinder.hasCopySuffix("/x/" + name)) }
    }

    @Test func keepsUnsuffixedAndTicksOnlyDownloadsSuffixCopies() throws {
        let h = try DupeHome()
        let body = String(repeating: "report ", count: 5000)
        let keep = try h.put("Downloads/report.pdf", body, daysOld: 10)
        let copy = try h.put("Downloads/report 1.pdf", body, daysOld: 400)
        let docs = try h.put("Documents/report copy.pdf", body, daysOld: 500)
        let r = h.find()
        #expect(r.groups.count == 1)
        let g = try #require(r.groups.first)
        #expect(g.keep == keep)
        let byPath = Dictionary(uniqueKeysWithValues: g.files.map { ($0.path, $0) })
        #expect(byPath[copy]?.ticked == true)
        // In Documents: shown, never selected, and LightMac will not move it.
        #expect(byPath[docs]?.ticked == false)
        #expect(byPath[docs]?.stays != nil)
    }

    @Test func oldestThenDocumentsOverDownloads() throws {
        let h = try DupeHome()
        let desk = try h.put("Desktop/o.txt", "same bytes", daysOld: 400)
        try h.put("Downloads/o.txt", "same bytes", daysOld: 20)
        let docs = try h.put("Documents/l.txt", "other bytes", daysOld: 60)
        let down = try h.put("Downloads/l.txt", "other bytes", daysOld: 60)
        h.age(down, 60)
        try FileManager.default.setAttributes(
            [.modificationDate: try FileManager.default.attributesOfItem(atPath: docs)[.modificationDate]!], ofItemAtPath: down)
        let keeps = Set(h.find().groups.map(\.keep))
        #expect(keeps == [desk, docs])
        // Neither group has a copy-suffix name: nothing is selected at first.
        #expect(h.find().ticked.isEmpty)
    }

    @Test func differentBytesAndPartialMatchesAreNotDuplicates() throws {
        let h = try DupeHome()
        let a = String(repeating: "x", count: 100_000)
        try h.put("Downloads/a.bin", a)
        try h.put("Downloads/a 1.bin", String(a.dropLast()) + "y")  // same first 16 KB and length, last byte differs
        try h.put("Downloads/b.txt", "abc")
        try h.put("Downloads/c.txt", "abd")
        #expect(h.find().groups.isEmpty)
    }

    @Test func leavesOutWhatMustStay() throws {
        let h = try DupeHome()
        // A git repository, an app, an iCloud placeholder, a hidden file, an empty file, a file changed just now.
        try h.put("Documents/repo/.git/HEAD", "ref")
        try h.put("Documents/repo/a.txt", "repo")
        try h.put("Documents/repo/a 1.txt", "repo")
        try h.put("Downloads/X.app/Contents/r.dat", "app")
        try h.put("Downloads/X.app/Contents/r 1.dat", "app")
        try h.put("Downloads/p.png.icloud", "plist")
        try h.put("Documents/p.png.icloud", "plist")
        try h.put("Downloads/.hidden", "h")
        try h.put("Desktop/.hidden", "h")
        try h.put("Downloads/empty", "")
        try h.put("Desktop/empty", "")
        try h.put("Downloads/new.txt", "fresh")
        try h.put("Downloads/new 1.txt", "fresh", daysOld: 0)
        // Library and Photos are refused as added folders.
        try h.put("Pictures/V.photoslibrary/originals/i.heic", "photo")
        try h.put("Pictures/V.photoslibrary/originals/i 1.heic", "photo")
        let r = h.find(added: [h.home + "/Pictures", h.home + "/Library", h.home + "/Documents/repo"])
        #expect(r.groups.isEmpty)
        #expect(r.leftOut["changed in the last hour"] == 1)
        #expect(DuplicateFinder.refusal(folder: h.home + "/Library", home: h.home) != nil)
        #expect(DuplicateFinder.refusal(folder: h.home + "/Documents/repo", home: h.home) != nil)
        #expect(DuplicateFinder.refusal(folder: "/tmp", home: h.home) != nil)
        #expect(DuplicateFinder.refusal(folder: h.home + "/Pictures", home: h.home) == nil)
    }

    @Test func hardLinksAndClonesFreeNothing() throws {
        let h = try DupeHome()
        let a = try h.put("Downloads/h.bin", "linked")
        try FileManager.default.linkItem(atPath: a, toPath: h.home + "/Documents/h.bin")
        let c = try h.put("Downloads/c.bin", "cloned bytes")
        #expect(clonefile(c, h.home + "/Desktop/c.bin", 0) == 0)
        h.age(h.home + "/Desktop/c.bin", 30)
        let r = h.find()
        #expect(r.groups.isEmpty)
        #expect(r.shared.count == 2)
        #expect(r.shared.allSatisfy { $0.reason.contains("frees nothing") })
    }

    @Test func stopEndsEarly() throws {
        let h = try DupeHome()
        try h.put("Downloads/a.txt", "same")
        try h.put("Downloads/a 1.txt", "same")
        let r = DuplicateFinder(home: h.home).find(stop: { true })
        #expect(r.stopped)
        #expect(r.groups.isEmpty)
    }
}

@Suite struct DuplicateRecheckTests {
    @Test func refusesWhenKeeperChangedOrGone() throws {
        let h = try DupeHome()
        try h.put("Downloads/a.txt", "same", daysOld: 10)
        try h.put("Downloads/a 1.txt", "same", daysOld: 10)
        let g = try #require(h.find().groups.first)
        let copy = try #require(g.files.first { !$0.keep })
        #expect(DuplicateFinder.recheck(copy, keep: g.keep) == nil)
        #expect(DuplicateFinder.recheck(g.files[0], keep: g.keep) != nil)
        try h.put("Downloads/a.txt", "diff", daysOld: 10)
        #expect(DuplicateFinder.recheck(copy, keep: g.keep) != nil)
        try FileManager.default.removeItem(atPath: g.keep)
        #expect(DuplicateFinder.recheck(copy, keep: g.keep) != nil)
    }
}

@Suite struct DuplicateReviewTests {
    @Test func documentPackagesAreNeverOpened() throws {
        let h = try DupeHome()
        // A rich text document with pictures is a folder that macOS shows as one file.
        try h.put("Downloads/Notes.rtfd/TXT.rtf", "rich text")
        try h.put("Downloads/Notes 1.rtfd/TXT.rtf", "rich text")
        #expect(DuplicateFinder.isPackage(h.home + "/Downloads/Notes.rtfd"))
        #expect(h.find().groups.isEmpty)
        #expect(DuplicateFinder.refusal(folder: h.home + "/Downloads/Notes.rtfd", home: h.home) != nil)
    }

    @Test func numberedPagesAreNotCopies() throws {
        let h = try DupeHome()
        try h.put("Downloads/Page 1.png", "blank page")
        try h.put("Downloads/Page 2.png", "blank page")
        try h.put("Downloads/scan.pdf", "scanned")
        try h.put("Downloads/old/scan 1.pdf", "scanned")
        let r = h.find()
        #expect(r.groups.count == 2)
        #expect(r.ticked.isEmpty, "neither is a copy beside its original")
    }

    @Test func linksAndOtherSpellingsAreRefused() throws {
        let h = try DupeHome()
        try h.put("Library/Prefs/p.dat", "pref")
        try h.put("Library/Prefs/p 1.dat", "pref")
        try h.put("Documents/Inner/a.txt", "doc")
        let fm = FileManager.default
        try fm.createSymbolicLink(atPath: h.home + "/LibLink", withDestinationPath: h.home + "/Library/Prefs")
        try fm.createSymbolicLink(atPath: h.home + "/DocLink", withDestinationPath: h.home + "/Documents/Inner")
        #expect(DuplicateFinder.refusal(folder: h.home + "/LibLink", home: h.home) != nil)
        #expect(DuplicateFinder.refusal(folder: h.home + "/DocLink", home: h.home) != nil)
        #expect(DuplicateFinder.refusal(folder: h.home + "/downloads", home: h.home) != nil)
        let finder = DuplicateFinder(home: h.home, added: [h.home + "/LibLink", h.home + "/downloads"])
        #expect(finder.roots.count == 3)
        #expect(finder.refused.count == 2)
        try h.put("Downloads/x.txt", "same")
        try h.put("Downloads/x 1.txt", "same")
        #expect(finder.find().groups.map(\.files.count) == [2], "each file once, under one spelling")
    }

    @Test func aLinkWithOneNameHereIsCountedAsLeftOut() throws {
        let h = try DupeHome()
        let a = try h.put("Downloads/h.bin", "linked")
        try FileManager.default.createDirectory(atPath: h.home + "/Elsewhere", withIntermediateDirectories: true)
        try FileManager.default.linkItem(atPath: a, toPath: h.home + "/Elsewhere/h.bin")
        let r = h.find()
        #expect(r.shared.isEmpty)
        #expect(r.leftOut.values.reduce(0, +) == 1)
    }

    /// A sparse file's length is many times what it holds on disk. The JSON claim is on-disk bytes of the extra copies,
    /// never their length: the scorecard read 33.8 MB claimed against 1.2 MB really freed.
    @Test func jsonClaimIsOnDiskNotLength() throws {
        let h = try DupeHome()
        for name in ["big.bin", "big 1.bin"] {
            let path = h.home + "/Downloads/" + name
            let fd = open(path, O_CREAT | O_WRONLY, 0o644)
            #expect(fd >= 0)
            _ = "head".withCString { write(fd, $0, 4) }
            #expect(ftruncate(fd, 32 << 20) == 0)
            close(fd)
            h.age(path, 30)
        }
        let g = try #require(h.find().groups.first)
        #expect(g.bytes == 32 << 20)
        #expect(g.extra < 1 << 20)
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(g)) as? [String: Any])
        #expect((json["claimed_free"] as? NSNumber)?.uint64Value == g.extra)
        #expect(json["keep"] as? String == g.keep)
    }
}
