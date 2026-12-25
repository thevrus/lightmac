// Uninstall's "last used": the newest of Spotlight, the app's own files and Screen Time, and running beats them all.
// Every file lives in a temp fixture home; the real home is never read.
import Foundation
import SQLite3
import Testing

@testable import CleanKit
@testable import ClmApp

private let day: TimeInterval = 86_400

/// A fake home in the system temp folder. Files get the modification dates a test gives them.
private final class FixtureHome {
    let root = NSTemporaryDirectory() + "clm-lastused-" + UUID().uuidString
    let app = InstalledApp(
        bundleID: "com.example.player", name: "Player", path: "/Applications/Player.app", version: nil, bytes: 1, cask: nil)
    init() { try? FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(atPath: root) }

    func make(_ relative: String, folder: Bool = false, at date: Date) throws {
        let path = root + "/Library/" + relative
        let fm = FileManager.default
        try fm.createDirectory(atPath: folder ? path : (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        if !folder { #expect(fm.createFile(atPath: path, contents: Data("x".utf8))) }
        try fm.setAttributes([.modificationDate: date], ofItemAtPath: path)
    }

    func dates(spotlight: Date?, screenTime: [String: Date] = [:]) -> AppDates {
        AppLastUse.read(apps: [app], home: root, screenTime: screenTime, spotlight: { _ in spotlight })[app.path]!
    }
}

@Test func spotlightAloneIsTheLastUse() {
    let home = FixtureHome()
    let opened = Date(timeIntervalSinceNow: -30 * day)
    let d = home.dates(spotlight: opened)
    #expect(d.lastUsed == opened && d.lastUse?.source == .spotlight)
}

@Test func theAppsOwnFileNewerThanSpotlightWins() throws {
    let home = FixtureHome()
    let saved = Date(timeIntervalSinceNow: -2 * day)
    try home.make("Preferences/com.example.player.plist", at: Date(timeIntervalSinceNow: -300 * day))
    try home.make("Containers/com.example.player", folder: true, at: saved)
    let d = home.dates(spotlight: Date(timeIntervalSinceNow: -200 * day))
    #expect(abs(d.lastUsed!.timeIntervalSince(saved)) < 1 && d.lastUse?.source == .ownFiles)
}

@Test func onlyExactNamesCountAndNothingIsWalked() throws {
    let home = FixtureHome()
    // A neighbour whose name only starts with the bundle ID, and a newer file deep inside an exact folder.
    try home.make("Caches/com.example.player.helper", folder: true, at: Date())
    try home.make("Application Support/Player/deep/state.json", at: Date())
    let support = Date(timeIntervalSinceNow: -400 * day)
    try home.make("Application Support/Player", folder: true, at: support)
    let d = home.dates(spotlight: nil)
    #expect(abs(d.lastUsed!.timeIntervalSince(support)) < 1 && d.lastUse?.source == .ownFiles)
}

@Test func screenTimeCountsWhenItIsNewest() {
    let home = FixtureHome()
    let front = Date(timeIntervalSinceNow: -day)
    let d = home.dates(spotlight: Date(timeIntervalSinceNow: -90 * day), screenTime: ["com.example.player": front, "other": Date()])
    #expect(d.lastUsed == front && d.lastUse?.source == .screenTime)
}

@Test func noEvidenceIsNeverOpened() {
    let d = FixtureHome().dates(spotlight: nil)
    #expect(d.lastUse == nil)
    #expect(UninstallBatch.Use(running: false, d) == .never)
}

@Test func runningWinsOverEveryDateAndIsNeverOfferedAsUnused() {
    let old = AppDates(
        lastUse: AppLastUse(date: Date(timeIntervalSinceNow: -900 * day), source: .spotlight),
        added: Date(timeIntervalSinceNow: -1000 * day))
    let use = UninstallBatch.Use(running: true, old)
    #expect(use == .now)
    #expect(!use.unused(added: old.added, before: AppLastUse.Use.cutoff()))
    #expect(AppLastUse.Use(running: false, old).unused(added: old.added, before: AppLastUse.Use.cutoff()))
}

@Test func sixMonthsNeedsADateOlderThanTheCutoff() {
    let now = Date()
    let cutoff = AppLastUse.Use.cutoff(now)
    let recent = AppLastUse.Use.on(now.addingTimeInterval(-30 * day), .ownFiles)
    #expect(!recent.unused(added: nil, before: cutoff))
    // Never opened: its install date decides; with none, it is not offered.
    #expect(AppLastUse.Use.never.unused(added: now.addingTimeInterval(-365 * day), before: cutoff))
    #expect(!AppLastUse.Use.never.unused(added: now.addingTimeInterval(-10 * day), before: cutoff))
    #expect(!AppLastUse.Use.never.unused(added: nil, before: cutoff))
}

@Test func lastUsedSortPutsNeverOpenedFirstAndInUseLast() {
    let now = Date()
    let uses: [(String, UninstallBatch.Use, Date?)] = [
        ("open", .now, nil), ("week", .on(now.addingTimeInterval(-7 * day), .spotlight), nil),
        ("year", .on(now.addingTimeInterval(-365 * day), .ownFiles), nil), ("never", .never, now),
        ("neverOld", .never, now.addingTimeInterval(-500 * day)),
    ]
    let sorted = uses.sorted { UninstallBatch.unusedLonger($0.1, $0.2, than: $1.1, $1.2) }.map(\.0)
    #expect(sorted == ["neverOld", "never", "year", "week", "open"])
}

@Test func aMissingScreenTimeDatabaseIsAnEmptyAnswer() {
    #expect(AppLastUse.screenTime(database: NSTemporaryDirectory() + "clm-no-such-" + UUID().uuidString + ".db").isEmpty)
}

@Test func screenTimeReadsTheNewestEndPerApp() throws {
    let path = NSTemporaryDirectory() + "clm-knowledge-" + UUID().uuidString + ".db"
    defer { try? FileManager.default.removeItem(atPath: path) }
    var db: OpaquePointer?
    #expect(sqlite3_open(path, &db) == SQLITE_OK)
    let sql = """
        CREATE TABLE ZOBJECT (ZSTREAMNAME TEXT, ZVALUESTRING TEXT, ZENDDATE REAL);
        INSERT INTO ZOBJECT VALUES ('/app/usage', 'com.example.player', 100), ('/app/usage', 'com.example.player', 5000),
            ('/app/inFocus', 'com.example.player', 9000), ('/app/usage', 'com.example.other', 42);
        """
    #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
    sqlite3_close(db)
    let read = AppLastUse.screenTime(database: path)
    #expect(
        read == [
            "com.example.player": Date(timeIntervalSinceReferenceDate: 5000), "com.example.other": Date(timeIntervalSinceReferenceDate: 42),
        ])
}

@MainActor @Test func notUsedInSixMonthsWaitsForTheDatesThenListsOnlyTheUnused() {
    let now = Date()
    func app(_ name: String) -> InstalledApp {
        InstalledApp(bundleID: "com.example.\(name)", name: name, path: "/Applications/\(name).app", version: nil, bytes: 1, cask: nil)
    }
    let apps = ["Old", "Recent", "Open", "Never"].map(app)
    let batch = UninstallBatch(services: .fakes, removals: Removals())
    batch.show = .unused
    // Nothing read yet: the page waits rather than saying every app was used.
    #expect(batch.waitsForDates)
    batch.show = .all
    #expect(!batch.waitsForDates)
    batch.show = .unused

    let long = now.addingTimeInterval(-400 * day)
    batch.note(
        [
            apps[0].id: .init(lastUse: .init(date: long, source: .spotlight), added: long),
            apps[1].id: .init(lastUse: .init(date: now.addingTimeInterval(-3 * day), source: .ownFiles), added: long),
            apps[2].id: .init(lastUse: .init(date: long, source: .spotlight), added: long),
            apps[3].id: .init(lastUse: nil, added: long),
        ], running: [apps[2].id])
    #expect(!batch.waitsForDates)
    #expect(batch.list(apps, now: now).map(\.name) == ["Never", "Old"])
    #expect(batch.use(apps[2]) == .now)
}

@Test func runningIsMatchedByResolvedPath() throws {
    let dir = NSTemporaryDirectory() + "clm-running-" + UUID().uuidString
    defer { try? FileManager.default.removeItem(atPath: dir) }
    try FileManager.default.createDirectory(atPath: dir + "/real/Linked.app", withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(atPath: dir + "/link", withDestinationPath: dir + "/real")
    let apps = ["/link/Linked.app", "/real/Other.app"].map {
        InstalledApp(bundleID: "b", name: "x", path: dir + $0, version: nil, bytes: 1, cask: nil)
    }
    #expect(AppLastUse.runningPaths(in: apps, running: [dir + "/real/Linked.app/"]) == [dir + "/link/Linked.app"])
}
