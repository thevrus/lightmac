import Darwin
import Foundation
import Synchronization
import Testing

@testable import CleanKit

// A real folder in iCloud cannot be made in a test. The walker reads the dataless bit from the
// same flags word as UF_NODUMP, which any user can set, so the tests mark fixtures with that.

private func markNoDump(_ path: String) {
    var st = stat()
    lstat(path, &st)
    #expect(chflags(path, st.st_flags | UInt32(UF_NODUMP)) == 0)
}

@Test func walkerTreatsFolderInCloudAsLeaf() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let whole = referenceMeasure(root)
    let inside = referenceMeasure(root + "/d e")
    markNoDump(root + "/d e")
    let walk = Walk()
    walk.datalessFlag = UInt32(UF_NODUMP)
    let m = walk.run([root])[0]
    #expect(m.inCloud == 1)
    // Not read, so never "read whole": every deletion check trusts errors == 0.
    #expect(m.errors == 1)
    // The folder counts once; nothing below it is read.
    #expect(m.dirs == whole.dirs - inside.dirs + 1)
    #expect(m.files == whole.files - inside.files)
    #expect(m.bytes == whole.bytes - inside.bytes)
    // The ordinary flag is not taken for iCloud.
    #expect(Walker.measure(root).inCloud == 0)
}

@Test func walkerRootInCloudIsNotOpened() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    markNoDump(root)
    let walk = Walk()
    walk.datalessFlag = UInt32(UF_NODUMP)
    var expected = Measure()
    expected.dirs = 1
    expected.inCloud = 1
    expected.errors = 1
    expected.newest = walk.run([root])[0].newest
    #expect(walk.run([root])[0] == expected)
    #expect(walk.folders.load(ordering: .relaxed) == 0)
}

@Test func listingWalkSkipsFolderInCloud() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    markNoDump(root + "/a/b")
    let seen = Mutex<[String]>([])
    let walk = Walk()
    walk.datalessFlag = UInt32(UF_NODUMP)
    walk.onFile = { f in seen.withLock { $0.append(f.path) } }
    _ = walk.run([root])
    let paths = seen.withLock { $0 }
    #expect(!paths.isEmpty)
    #expect(!paths.contains { $0.hasPrefix(root + "/a/b/") })
}

@Test func savedFolderKeepsCountInCloud() throws {
    var m = Measure()
    m.bytes = 10; m.files = 2; m.dirs = 3; m.newest = 7; m.inCloud = 4
    for split in [false, true] {
        let s = SavedDir(id: 9, m: m, split: split)
        let back = try JSONDecoder().decode(SavedDir.self, from: JSONEncoder().encode(s))
        #expect(back == s)
    }
    // Saved before: no count, read as none.
    let old = try JSONDecoder().decode(SavedDir.self, from: Data("[9,10,2,3,0,7,1]".utf8))
    #expect(old.split && old.m.inCloud == 0)
    let plain = try JSONDecoder().decode(SavedDir.self, from: Data("[9,10,2,3,0,7]".utf8))
    #expect(!plain.split && plain.m.inCloud == 0)
    #expect(String(decoding: try JSONEncoder().encode(SavedDir(id: 9, m: Measure())), as: UTF8.self) == "[9,0,0,0,0,0]")
}

@Test func measureDecodesWithoutCountInCloud() throws {
    let m = try JSONDecoder().decode(Measure.self, from: Data(#"{"bytes":1,"files":2,"dirs":3,"errors":0,"newest":5}"#.utf8))
    #expect(m.bytes == 1 && m.inCloud == 0)
}

@Test func offlineRestoresThreadPolicy() {
    let type = IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES
    let before = getiopolicy_np(type, IOPOL_SCOPE_THREAD)
    let during = Dataless.offline { getiopolicy_np(type, IOPOL_SCOPE_THREAD) }
    #expect(during == IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
    #expect(getiopolicy_np(type, IOPOL_SCOPE_THREAD) == before)
}
