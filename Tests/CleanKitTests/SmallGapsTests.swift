import Foundation
import Testing

@testable import CleanKit

/// A fake home in the temp folder: nothing here reads the real one.
private final class Home {
    let path: String
    init() {
        let p = NSTemporaryDirectory() + "clm-gaps-" + UUID().uuidString
        try! FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true)
        path = Paths.real(p)!
    }
    deinit { try? FileManager.default.removeItem(atPath: path) }

    @discardableResult func file(_ rel: String, bytes: UInt64 = 4, daysOld: Int = 30) -> String {
        let p = path + "/" + rel
        try! FileManager.default.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: p, contents: Data("data".utf8))
        // Sparse: a large size without the disk space.
        let h = FileHandle(forWritingAtPath: p)!
        try! h.truncate(atOffset: bytes)
        try! h.close()
        let date = Date().addingTimeInterval(-Double(daysOld) * 86400)
        try! FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: p)
        return p
    }

    func relative(_ found: [CleanKit.Scanner.Candidate]) -> [String] { found.map { String($0.path.dropFirst(path.count + 1)) }.sorted() }
}

private func rule(_ id: String) -> Rule {
    let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Rules/clmfm").standardized
    let catalog = Catalog.load(from: dir)
    #expect(catalog.problems.isEmpty)
    return catalog.rules.first { $0.id == id }!
}

private let now = Int64(Date().timeIntervalSince1970)

@Test func onlyRotatedLogsInDotFolderLogFoldersAreOffered() {
    let h = Home()
    for name in ["app.ndjson.1", "app.ndjson.10", "a.old", "a.log.gz", "a.log.2.gz", "app.ndjson", "a.log", "a.gz", "app.2026.12.13"] {
        h.file(".t3/userdata/logs/" + name)
    }
    h.file(".t3/userdata/logs/a")
    h.file(".tool/log/sub/x.log")
    h.file(".tool/log/sub/x.log.1")
    // Each refused file has its live sibling, so only the folder refuses it.
    for d in ["app/logs", ".tool/data", ".bare/logs", ".Trash/logs"] { h.file(d + "/x.log") }
    h.file(".repo/.git/logs/refs/heads/release")
    // Not under a dot-folder, not in a logs folder, in a repository, in the Trash.
    h.file("app/logs/x.log.1")
    h.file(".tool/data/x.log.1")
    h.file(".repo/.git/logs/refs/heads/release.1")
    h.file(".bare/HEAD")
    h.file(".bare/objects/x")
    h.file(".bare/logs/x.log.1")
    h.file(".Trash/logs/x.log.1")
    let found = Providers.rotatedLogs(rule("clmfm.dotfolder.rotated-logs"), home: h.path, now: now)
    #expect(
        h.relative(found) == [
            ".t3/userdata/logs/a.log.2.gz", ".t3/userdata/logs/a.log.gz", ".t3/userdata/logs/a.old",
            ".t3/userdata/logs/app.ndjson.1", ".t3/userdata/logs/app.ndjson.10", ".tool/log/sub/x.log.1",
        ])
    #expect(found.allSatisfy { $0.verdict?.tier == .junk && $0.verdict?.floor == nil })
}

@Test func aRecentRotatedLogIsWarmAndAnOpenOneIsHeld() throws {
    let h = Home()
    h.file(".x/logs/new.log")
    h.file(".x/logs/open.log")
    h.file(".x/logs/new.log.1", daysOld: 2)
    let held = h.file(".x/logs/open.log.1")
    let handle = try #require(FileHandle(forReadingAtPath: held))
    defer { try? handle.close() }
    let found = Providers.rotatedLogs(rule("clmfm.dotfolder.rotated-logs"), home: h.path, now: now)
    let by = Dictionary(uniqueKeysWithValues: found.map { (($0.path as NSString).lastPathComponent, $0.verdict!) })
    #expect(by["new.log.1"]?.tier == .warm && by["new.log.1"]?.floor == nil)
    #expect(by["open.log.1"]?.floor == .hot)
}

@Test func olderBundledClaudeVersionsAreOfferedButNotTheNewestOrARunningOne() throws {
    let h = Home()
    let versions = "Library/Application Support/Claude/claude-code"
    for v in ["2.1.9", "2.1.300", "2.1.335", "2.1.341"] { h.file("\(versions)/\(v)/cli.js") }
    var r = rule("clmfm.claude.desktop-code-versions")
    r.params?["path"] = .string(h.path + "/" + versions)
    func offered() -> [String] {
        Providers.versions(r, config: ExpansionConfig(), home: h.path, isolated: false).map { ($0.path as NSString).lastPathComponent }
            .sorted()
    }
    #expect(offered() == ["2.1.300", "2.1.335", "2.1.9"])
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sleep")
    p.arguments = ["30"]
    p.currentDirectoryURL = URL(fileURLWithPath: h.path + "/" + versions + "/2.1.300")
    try p.run()
    defer { p.terminate() }
    #expect(offered() == ["2.1.335", "2.1.9"])
}

@Test func onlyLargeModelsInAppsModelFoldersAreOffered() {
    let h = Home()
    let big: UInt64 = 101_000_000
    let support = "Library/Application Support"
    h.file("\(support)/hex/models/whisper/weights.safetensors", bytes: big)
    h.file("\(support)/Foo/Models/a.mlmodelc/weights/weight.bin", bytes: big)
    h.file(".paseo/models/b.gguf", bytes: big)
    // Too small, not a model file, not in a models folder, recordings, and Ollama's and LM Studio's.
    h.file("\(support)/hex/models/small.gguf", bytes: 1_000)
    h.file("\(support)/hex/models/blob.bin", bytes: big)
    h.file("\(support)/Foo/data/c.gguf", bytes: big)
    h.file("\(support)/hex/meetings/models/d.gguf", bytes: big)
    h.file("\(support)/LM Studio/models/e.gguf", bytes: big)
    h.file("\(support)/Ollama/models/f.gguf", bytes: big)
    h.file(".lmstudio/models/g.gguf", bytes: big)
    h.file(".ollama/models/i.gguf", bytes: big)
    let r = rule("clmfm.apps.ai-models")
    #expect(
        h.relative(Providers.appModels(r, home: h.path)) == [
            ".paseo/models/b.gguf", "\(support)/Foo/Models/a.mlmodelc", "\(support)/hex/models/whisper/weights.safetensors",
        ])
}

// MARK: - The tier a scan gives

@Test func aScanPutsBundledClaudeVersionsInReviewAndHoldsThemWhileTheAppRuns() {
    let h = Home()
    let versions = "Library/Application Support/Claude/claude-code"
    for v in ["2.1.9", "2.1.300"] { h.file("\(versions)/\(v)/cli.js") }
    var r = rule("clmfm.claude.desktop-code-versions")
    #expect(r.running_apps == ["Claude"])
    r.params?["path"] = .string(h.path + "/" + versions)
    func scanned(runningApps: [String]?) -> [Item] {
        var r = r
        r.running_apps = runningApps
        var options = ScanOptions()
        options.index = .off
        options.ignore = IgnoreList()
        options.minBytes = 0
        options.home = h.path
        return CleanKit.Scanner(catalog: Catalog(rules: [r]), options: options).runAll(progress: nil).all.items
    }
    // Whether Claude runs on this Mac is not the test's to say.
    let free = scanned(runningApps: nil)
    #expect(free.map(\.path) == [h.path + "/" + versions + "/2.1.9"])
    #expect(free.first?.tier == .review)
    // A name that is running for certain: this test's own process.
    var name = [CChar](repeating: 0, count: 256)
    proc_name(getpid(), &name, UInt32(name.count))
    let held = scanned(runningApps: [name.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }])
    #expect(held.first?.tier == .hot)
}

// MARK: - Rotated logs: what is refused

private func rotated(_ h: Home) -> [String] {
    h.relative(Providers.rotatedLogs(rule("clmfm.dotfolder.rotated-logs"), home: h.path, now: now))
}

/// A rotated copy and the live log beside it.
private func pair(_ h: Home, _ dir: String, _ copy: String = "x.log.1", _ live: String = "x.log") {
    h.file(dir + "/" + copy)
    h.file(dir + "/" + live)
}

@Test func numberedFilesWithoutALiveLogAreData() {
    let h = Home()
    // ZooKeeper's transaction logs, Erlang's ring, and a dated archive a shell writes.
    for f in [".zk/logs/log.1", ".zk/logs/log.2", ".zk/logs/snapshot.1"] { h.file(f) }
    for f in ["erlang.log.1", "erlang.log.2", "erlang.log.3"] { h.file(".rabbit/log/" + f) }
    h.file(".logs/shell/2025.log.gz")
    h.file(".x/logs/shell/2025.log.gz")
    h.file(".x/logs/dir.log/inside")
    h.file(".x/logs/dir.log.1")
    pair(h, ".ok/logs", "server.1.gz", "server")
    pair(h, ".ok/logs", "y.old", "y")
    pair(h, ".ok/logs/shell", "2025.log.gz", "2025.log")
    #expect(rotated(h) == [".ok/logs/server.1.gz", ".ok/logs/shell/2025.log.gz", ".ok/logs/y.old"])
}

@Test func chatLogsHistoriesAndArchivesAreKept() {
    let h = Home()
    pair(h, ".weechat/logs", "irc.libera.#swift.weechatlog.1", "irc.libera.#swift.weechatlog")
    pair(h, ".a/logs", "core.weechatlog.1", "core.weechatlog")
    pair(h, ".b/logs", "Chat.log.1", "Chat.log")
    pair(h, ".irc/logs")
    pair(h, ".c/logs", "history.1", "history")
    pair(h, ".d/Archive/logs")
    #expect(rotated(h) == [])
}

@Test func logsReachOneFolderDownAndNoFurther() {
    let h = Home()
    pair(h, ".x/logs")
    pair(h, ".x/logs/one")
    pair(h, ".x/logs/one/two")
    pair(h, ".x/logs/one/two/log")
    #expect(rotated(h) == [".x/logs/one/x.log.1", ".x/logs/x.log.1"])
}

@Test func auditTranscriptSessionJournalAndBackupLogsAreKept() {
    let h = Home()
    pair(h, ".vault/logs", "audit.log.1", "audit.log")
    pair(h, ".agent/logs", "transcript.jsonl.1", "transcript.jsonl")
    pair(h, ".e/logs", "session.log.1", "session.log")
    pair(h, ".f/logs", "journal.log.1", "journal.log")
    pair(h, ".backup/app/logs")
    #expect(rotated(h) == [])
}

@Test func aLiveLogThatIsNotARealFileProvesNothing() throws {
    let h = Home()
    h.file(".x/logs/x.log.1")
    try FileManager.default.createSymbolicLink(atPath: h.path + "/.x/logs/x.log", withDestinationPath: h.path + "/nowhere")
    h.file(".y/logs/y.log.1")
    #expect(mkfifo(h.path + "/.y/logs/y.log", 0o600) == 0)
    #expect(rotated(h) == [])
}

@Test func theWalkStopsFourFoldersDown() {
    let h = Home()
    pair(h, ".x/a/b/c/logs")
    pair(h, ".y/a/b/c/d/logs")
    #expect(rotated(h) == [".x/a/b/c/logs/x.log.1"])
}

@Test(arguments: ["node_modules", "worktrees", "registry", "Cache"])
func foldersThatAreNotTheAppsLogsAreSkipped(_ name: String) {
    let h = Home()
    pair(h, ".x/\(name)/logs")
    #expect(rotated(h) == [])
}

@Test func aFolderHoldingAGitIsNotRead() {
    let h = Home()
    h.file(".x/repo/.git")  // a worktree's `.git` is a file
    pair(h, ".x/repo/logs")
    #expect(rotated(h) == [])
}

@Test func aBareRepositoryIsNotRead() {
    let h = Home()
    h.file(".x/repo/HEAD")
    h.file(".x/repo/objects/o")
    pair(h, ".x/repo/logs")
    #expect(rotated(h) == [])
}

@Test func linksAndSpecialFilesAreNotRotatedLogs() throws {
    let h = Home()
    let fm = FileManager.default
    h.file("real/logs/x.log.1")
    h.file("real/logs/x.log")
    h.file(".x/logs/x.log")
    h.file(".x/logs/pipe.log")
    try fm.createSymbolicLink(atPath: h.path + "/.x/logs/x.log.1", withDestinationPath: h.path + "/real/logs/x.log.1")
    try fm.createSymbolicLink(atPath: h.path + "/.x/linked", withDestinationPath: h.path + "/real")
    try fm.createSymbolicLink(atPath: h.path + "/.linked", withDestinationPath: h.path + "/real")
    #expect(mkfifo(h.path + "/.x/logs/pipe.log.1", 0o600) == 0)
    #expect(rotated(h) == [])
}

@Test func rotatedLogsAreHeldWhenOpenFilesCannotBeListed() {
    let h = Home()
    pair(h, ".x/logs")
    let found = Providers.rotatedLogs(rule("clmfm.dotfolder.rotated-logs"), home: h.path, now: now, openFiles: { nil })
    #expect(found.count == 1 && found.first?.verdict?.floor == .hot)
}

// MARK: - Claude versions: what is kept

private let claudeVersions = "Library/Application Support/Claude/claude-code"

private func claude(_ h: Home) -> Rule {
    for v in ["2.1.9", "2.1.300", "2.1.341"] { h.file("\(claudeVersions)/\(v)/cli.js") }
    var r = rule("clmfm.claude.desktop-code-versions")
    r.params?["path"] = .string(h.path + "/" + claudeVersions)
    return r
}

private func offeredVersions(_ r: Rule, _ h: Home) -> [String] {
    Providers.versions(r, config: ExpansionConfig(), home: h.path, isolated: false).map { ($0.path as NSString).lastPathComponent }.sorted()
}

/// Waits until the process has the arguments it will keep, so a launcher's own do not answer for it.
private func started(_ p: Process, arguments: [String]) throws {
    try p.run()
    for _ in 0..<500 where Processes.arguments(p.processIdentifier) != arguments { usleep(10_000) }
    #expect(Processes.arguments(p.processIdentifier) == arguments)
}

@Test func everyClaudeVersionIsKeptWhenProcessesCannotBeListed() {
    let h = Home()
    let r = claude(h)
    let found = Providers.versions(r, config: ExpansionConfig(), home: h.path, isolated: false, usedPaths: { nil })
    #expect(found.isEmpty)
    #expect(offeredVersions(r, h) == ["2.1.300", "2.1.9"])
}

@Test func aClaudeVersionNamedByARunningProgramIsKept() throws {
    let h = Home()
    let r = claude(h)
    let file = h.path + "/" + claudeVersions + "/2.1.300/cli.js"
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/tail")
    p.arguments = ["-f", file]
    p.currentDirectoryURL = URL(fileURLWithPath: "/")
    p.standardOutput = FileHandle.nullDevice
    try started(p, arguments: ["/usr/bin/tail", "-f", file])
    defer { p.terminate() }
    #expect(offeredVersions(r, h) == ["2.1.9"])
}

@Test func aClaudeVersionAProgramRunsFromIsKept() throws {
    let h = Home()
    let r = claude(h)
    let binary = h.path + "/" + claudeVersions + "/2.1.300/claude"
    let source = h.file("wait.c")
    try "#include <unistd.h>\nint main(void) { sleep(30); return 0; }\n".write(toFile: source, atomically: true, encoding: .utf8)
    let cc = Process()
    cc.executableURL = URL(fileURLWithPath: "/usr/bin/cc")
    cc.arguments = [source, "-o", binary]
    try cc.run()
    cc.waitUntilExit()
    #expect(cc.terminationStatus == 0)
    // `argv[0]` is not the path, so only the executable's own path names the version.
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/bash")
    p.arguments = ["-c", "exec -a claude \"$0\"", binary]
    p.currentDirectoryURL = URL(fileURLWithPath: "/")
    try started(p, arguments: ["claude"])
    defer { p.terminate() }
    #expect(offeredVersions(r, h) == ["2.1.9"])
}

// MARK: - App models: what is refused

private let bigModel: UInt64 = 101_000_000

private func models(_ h: Home) -> [String] { h.relative(Providers.appModels(rule("clmfm.apps.ai-models"), home: h.path)) }

@Test func recordingsAndMeetingsAreNotReadForModels() {
    let h = Home()
    h.file("Library/Application Support/hex/recordings/models/a.gguf", bytes: bigModel)
    h.file("Library/Application Support/hex/meetings/models/b.gguf", bytes: bigModel)
    #expect(models(h) == [])
}

@Test func aCompiledModelOutsideAModelsFolderIsNotOffered() {
    let h = Home()
    h.file("Library/Application Support/Foo/data/a.mlmodelc/weight.bin", bytes: bigModel)
    #expect(models(h) == [])
}

@Test func linkedModelsAreNotOffered() throws {
    let h = Home()
    let fm = FileManager.default
    let support = h.path + "/Library/Application Support"
    h.file("real/models/a.gguf", bytes: bigModel)
    h.file("real/models/b.mlmodelc/weight.bin", bytes: bigModel)
    h.file("Library/Application Support/Foo/models/keep")
    h.file(".y/keep")
    try fm.createSymbolicLink(atPath: support + "/Foo/models/a.gguf", withDestinationPath: h.path + "/real/models/a.gguf")
    try fm.createSymbolicLink(atPath: support + "/Foo/models/b.mlmodelc", withDestinationPath: h.path + "/real/models/b.mlmodelc")
    try fm.createSymbolicLink(atPath: support + "/Foo/models/sub", withDestinationPath: h.path + "/real/models")
    try fm.createSymbolicLink(atPath: support + "/Linked", withDestinationPath: h.path + "/real")
    try fm.createSymbolicLink(atPath: h.path + "/.y/models", withDestinationPath: h.path + "/real/models")
    #expect(models(h) == [])
}
