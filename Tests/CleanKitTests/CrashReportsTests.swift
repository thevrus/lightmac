import Foundation
import Testing

@testable import CleanKit

/// The imported `junk.crash-reports` names ~/Library/Logs/DiagnosticReports itself. The folder must stay (macOS writes the next
/// report there, and anything else in it is not a report): only `clmfm.crash-reports` takes reports, file by file.
@Test func crashReportFolderIsNeverTakenWhole() {
    let t = Tree()
    let rules = Catalog.load(from: rulesRoot).rules.filter { ["junk.crash-reports", "clmfm.crash-reports"].contains($0.id) }
        .map { r -> Rule in
            var r = r
            r.paths = r.paths?.map { $0.hasPrefix("~/") ? t.root + $0.dropFirst() : $0 }
            return r
        }
    #expect(rules.count == 2)
    let dir = "Library/Logs/DiagnosticReports"
    t.file(dir + "/Thing-2025-01-01.ips", bytes: 4096)
    t.file(dir + "/must-remain.txt", bytes: 16)
    t.file(dir + "/Retired/old.ips", bytes: 16)
    t.file(dir + "/bundle.diag/inner", bytes: 16)
    let picked = Set(Scanner.pathCandidates(rules, home: t.root).map(\.path))
    #expect(picked == [t.root + "/" + dir + "/Thing-2025-01-01.ips"])
    #expect(KeepSafe.onlyFileByFile(t.root + "/library/logs/diagnosticreports", home: t.root))
    #expect(!KeepSafe.onlyFileByFile(t.root + "/" + dir + "/Thing-2025-01-01.ips", home: t.root))
    #expect(KeepSafe.folderInOnlyFileByFile(t.root + "/" + dir + "/bundle.diag", home: t.root))
}

/// `clmfm.crashpad-pending`: old dumps of any app go, one file at a time, and only the app that wrote them holds them.
@Test func unsentCrashDumpsGoFileByFileUnlessTheirAppRuns() throws {
    let t = Tree()
    let rule = try #require(Catalog.load(from: rulesRoot).rules.first { $0.id == "clmfm.crashpad-pending" })
    let support = "Library/Application Support/"
    let slack = support + "Slack/Crashpad/pending/a.dmp"
    let discord = support + "discord/Crashpad/pending/b.dmp"
    let maestro = support + "maestro-studio/Crashpad/pending/c.dmp"
    let figma = support + "Figma/DesktopProfile/v45/Crashpad/pending/d.dmp"
    let dumps = [slack, discord, maestro, figma]
    let stay = [
        support + "Slack/Crashpad/pending/notes.txt", support + "Slack/Crashpad/settings.dat",
        support + "Slack/Crashpad/new/f.dmp", support + "Codex/Crashpad/pending/g.dmp", "elsewhere/h.dmp",
        support + "Google/Chrome/Crashpad/pending/e.dmp", support + "Arc/User Data/Crashpad/pending/i.dmp",
        support + "Comet/Crashpad/pending/j.dmp", support + "Naver/Whale/Crashpad/pending/k.dmp",
    ]
    for f in dumps + stay {
        t.file(f, bytes: 4096)
        t.age(f, days: 8)
    }
    let young = support + "Slack/Crashpad/pending/young.dmp"
    t.file(young, bytes: 4096)
    t.age(young, days: 6)
    // Links are never followed, a folder's or a file's.
    let files = FileManager.default
    t.dir(support + "Linked/Crashpad")
    try files.createSymbolicLink(
        atPath: t.root + "/" + support + "Linked/Crashpad/pending", withDestinationPath: t.root + "/elsewhere")
    try files.createSymbolicLink(
        atPath: t.root + "/" + support + "Slack/Crashpad/pending/link.dmp", withDestinationPath: t.root + "/elsewhere/h.dmp")

    let found = Providers.crashpadPending(rule, home: t.root, isolated: true)
    #expect(Set(found.map(\.path)) == Set((dumps + [young]).map { t.root + "/" + $0 }))

    func tiers(running: Set<String>?) -> [String: Tier] {
        var o = ScanOptions()
        o.minBytes = 0; o.index = .off; o.ignore = IgnoreList(); o.home = t.root
        o.runningApps = { running }
        let items = CleanKit.Scanner(catalog: Catalog(rules: [rule]), options: o).scan().items
        return Dictionary(uniqueKeysWithValues: items.map { (String($0.path.dropFirst(t.root.count + 1)), $0.tier) })
    }
    #expect(tiers(running: []) == Dictionary(uniqueKeysWithValues: dumps.map { ($0, Tier.junk) }), "six days is too young")
    for (app, held) in [("Slack", slack), ("Discord", discord), ("Maestro Studio", maestro), ("Figma", figma)] {
        let now = tiers(running: [app])
        #expect(now[held] == .hot, "\(app) is open")
        #expect(dumps.filter { $0 != held }.allSatisfy { now[$0] == .junk }, "\(app) holds only its own")
    }
    #expect(tiers(running: nil).values.allSatisfy { $0 == .review }, "no list of open apps: nothing goes by itself")
}

/// An app whose folder is named otherwise (Beeper keeps its data in `BeeperTexts`) is known by its installed bundle or by
/// the lock its open profile holds.
@Test func unsentCrashDumpsAreHeldWhenTheProcessHasAnotherName() throws {
    let t = Tree()
    let rule = try #require(Catalog.load(from: rulesRoot).rules.first { $0.id == "clmfm.crashpad-pending" })
    let support = "Library/Application Support/"
    t.file(support + "BeeperTexts/Crashpad/pending/a.dmp")
    t.file(support + "com.acme.notes/Crashpad/pending/b.dmp")
    t.file(
        "Applications/Notes.app/Contents/Info.plist",
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.acme.notes</string>
        <key>CFBundleName</key><string>Acme Notes</string><key>CFBundleExecutable</key><string>AcmeMain</string></dict></plist>
        """)
    func found(_ name: String) throws -> CleanKit.Scanner.Candidate {
        try #require(Providers.crashpadPending(rule, home: t.root, isolated: true).first { $0.path.hasSuffix(name) })
    }
    let names = try #require(try found("b.dmp").rule.running_apps)
    #expect(names.contains("AcmeMain") && names.contains("Acme Notes"))

    #expect(try found("a.dmp").verdict?.floor == nil)
    let lock = t.root + "/" + support + "BeeperTexts/SingletonLock"
    try FileManager.default.createSymbolicLink(atPath: lock, withDestinationPath: "my-mac-\(getpid())")
    #expect(try found("a.dmp").verdict?.floor == .hot)
    #expect(try found("b.dmp").verdict?.floor == nil, "only its own")
}
