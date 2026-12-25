import Foundation
import Testing

/// The built `clm` on a fixture home: the only way to give the providers' scan a home of its own.
@Test func aScanPutsAppModelsInReview() throws {
    let f = try CLIFixture()
    defer { f.remove() }
    let model = f.home.appendingPathComponent(".paseo/models/b.gguf")
    try FileManager.default.createDirectory(at: model.deletingLastPathComponent(), withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: model.path, contents: nil)
    let handle = try FileHandle(forWritingTo: model)
    try handle.truncate(atOffset: 101_000_000)
    try handle.close()
    let run = try f.run(["scan", "--json", "--min-mb", "0"])
    let items = try #require((run.json as? [String: Any])?["items"] as? [[String: Any]], "\(run.err)")
    let item = try #require(items.first { $0["rule"] as? String == "clmfm.apps.ai-models" })
    #expect((item["path"] as? String)?.hasSuffix(".paseo/models/b.gguf") == true)
    #expect(item["tier"] as? String == "review")
}

/// The built `clm` on a fixture home, so the scan never reads the real one.
@Test func aScanMakesAnOldRotatedLogJunkARecentOneWarmAndAnOpenOneHeld() throws {
    let f = try CLIFixture()
    defer { f.remove() }
    let logs = f.home.appendingPathComponent(".x/logs")
    try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
    func put(_ name: String, daysOld: Double) throws -> String {
        let path = logs.appendingPathComponent(name).path
        FileManager.default.createFile(atPath: path, contents: Data(repeating: 1, count: 4096))
        let date = Date().addingTimeInterval(-daysOld * 86_400)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: path)
        return path
    }
    for live in ["old.log", "new.log", "open.log"] { _ = try put(live, daysOld: 0) }
    _ = try put("old.log.1", daysOld: 30)
    _ = try put("new.log.1", daysOld: 2)
    let held = try put("open.log.1", daysOld: 30)
    let handle = try #require(FileHandle(forReadingAtPath: held))
    defer { try? handle.close() }
    let run = try f.run(["scan", "--json", "--min-mb", "0"])
    let items = try #require((run.json as? [String: Any])?["items"] as? [[String: Any]], "\(run.err)")
    var by: [String: String] = [:]
    for item in items where item["rule"] as? String == "clmfm.dotfolder.rotated-logs" {
        if let path = item["path"] as? String, let tier = item["tier"] as? String { by[(path as NSString).lastPathComponent] = tier }
    }
    #expect(by["old.log.1"] == "junk")
    #expect(by["new.log.1"] == "warm")
    #expect(by["open.log.1"] == "hot")
}
