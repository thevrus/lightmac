import Darwin
import Foundation
import Testing
@testable import CleanKit

/// Reference size: lstat every entry, count hard links once. Slow but obviously right.
func referenceMeasure(_ root: String) -> (bytes: UInt64, files: UInt64, dirs: UInt64) {
    var bytes: UInt64 = 0, files: UInt64 = 0, dirs: UInt64 = 1
    var seen = Set<UInt64>()
    let e = FileManager.default.enumerator(atPath: root)!
    while let rel = e.nextObject() as? String {
        var st = stat()
        guard lstat(root + "/" + rel, &st) == 0 else { continue }
        if (st.st_mode & S_IFMT) == S_IFDIR { dirs += 1; continue }
        files += 1
        if st.st_nlink > 1 && !seen.insert(UInt64(st.st_ino)).inserted { continue }
        bytes += UInt64(st.st_blocks) * 512
    }
    return (bytes, files, dirs)
}

func makeTree() throws -> String {
    let root = NSTemporaryDirectory() + "clm-walk-" + UUID().uuidString
    let fm = FileManager.default
    try fm.createDirectory(atPath: root + "/a/b/c", withIntermediateDirectories: true)
    try fm.createDirectory(atPath: root + "/d e/ünï cødé", withIntermediateDirectories: true)
    for (i, dir) in ["", "/a", "/a/b", "/a/b/c", "/d e", "/d e/ünï cødé"].enumerated() {
        for j in 0..<20 {
            let size = (i * 7919 + j * 104_729) % 300_000
            try Data(repeating: UInt8(j), count: size).write(to: URL(fileURLWithPath: root + dir + "/f\(j).bin"))
        }
    }
    try fm.linkItem(atPath: root + "/a/f1.bin", toPath: root + "/a/b/hardlink.bin")
    try fm.createSymbolicLink(atPath: root + "/a/link-to-d", withDestinationPath: root + "/d e")
    return root
}

@Test func walkerMatchesLstatReference() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    let m = Walker.measure(root)
    let ref = referenceMeasure(root)
    #expect(m.errors == 0)
    #expect(m.bytes == ref.bytes)
    #expect(m.files == ref.files)  // the symlink is a file entry for both
    #expect(m.dirs == ref.dirs)
    #expect(m.newest > 0)
}

@Test func walkerMeasuresSingleFileAndMissingPath() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    var st = stat()
    lstat(root + "/a/f3.bin", &st)
    #expect(Walker.measure(root + "/a/f3.bin").bytes == UInt64(st.st_blocks) * 512)
    #expect(Walker.measure(root + "/nope").errors == 1)
}

@Test func walkerHandlesTrailingSlash() throws {
    let root = try makeTree()
    defer { try? FileManager.default.removeItem(atPath: root) }
    #expect(Walker.measure(root + "/").bytes == Walker.measure(root).bytes)
}
