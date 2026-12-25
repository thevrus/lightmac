import Foundation

/// Where this run's throwaway settings are written. A suite with a plain name becomes a file in `~/Library/Preferences`
/// that stays after the test, even an emptied one: 414,000 of them made every uninstall on the owner's Mac slow.
private let suiteFolder: String = {
    let folder = NSTemporaryDirectory() + "clmfm-test-settings-\(getpid())"
    try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    atexit { try? FileManager.default.removeItem(atPath: NSTemporaryDirectory() + "clmfm-test-settings-\(getpid())") }
    return folder
}()

/// A new settings suite for one test: `UserDefaults(suiteName: testSuite("deck"))`. A suite named by a full path is
/// kept in that file, so nothing reaches the real Preferences folder.
func testSuite(_ name: String) -> String { suiteFolder + "/\(name)-\(UUID().uuidString)" }
