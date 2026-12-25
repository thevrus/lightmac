import Foundation
import Testing

@testable import CleanKit

/// The speed budget: sizing a folder with `Walker` (getattrlistbulk) stays at least twice as fast as FileManager's
/// enumeration on the same tree (measured about 6x, AGENTS.md). Relative, so a slow or busy Mac does not fail it;
/// best of three each, on a temp fixture tree only, never the real home.
@Test func walkerStaysTwiceAsFastAsFileManager() throws {
    let root = NSTemporaryDirectory() + "clm-speed-" + UUID().uuidString
    let fm = FileManager.default
    defer { try? fm.removeItem(atPath: root) }
    for dir in 0..<120 {
        let path = root + "/p\(dir / 12)/d\(dir)"
        try fm.createDirectory(atPath: path, withIntermediateDirectories: true)
        for file in 0..<60 { fm.createFile(atPath: path + "/f\(file)", contents: Data(count: file * 13)) }
    }
    func best(_ run: () -> Void) -> Duration {
        let clock = ContinuousClock()
        return (0..<3).map { _ in clock.measure(run) }.min()!
    }
    var walked = Measure()
    let walker = best { walked = Walker.measure(root) }
    let reference = best { _ = referenceMeasure(root) }
    #expect(walked.files == 7_200, "the walk saw every file")
    #expect(walker * 2 < reference, "Walker \(walker) is no longer twice as fast as FileManager \(reference)")
}
