import Foundation
import Testing

@testable import Uninstall

/// The parsed cask.json is reused only while the file is the same: a changed file is read again.
@Test func theCachedCaskListIsReadAgainWhenTheFileChanges() throws {
    let dir = NSTemporaryDirectory() + "clm-caskindex-" + UUID().uuidString
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let path = dir + "/cask.json"
    func save(_ zap: String) throws {
        let all: [[String: Any]] = [
            ["token": "foo", "artifacts": [["zap": [["trash": [zap]]]]]],
            ["token": "foo", "artifacts": [["zap": [["trash": ["~/second"]]]]]],
        ]
        try JSONSerialization.data(withJSONObject: all).write(to: URL(fileURLWithPath: path))
    }
    try save("~/Library/Foo")
    #expect(Casks.cachedZap(token: "foo", cache: path)?.zap == ["~/Library/Foo"], "the first entry for a token decides")
    #expect(Casks.cachedZap(token: "bar", cache: path) == nil)
    try save("~/Library/FooLonger")
    #expect(Casks.cachedZap(token: "foo", cache: path)?.zap == ["~/Library/FooLonger"])
    try FileManager.default.removeItem(atPath: path)
    #expect(Casks.cachedZap(token: "foo", cache: path) == nil)
}
