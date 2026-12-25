import Foundation
import Testing

@testable import CleanExec
@testable import CleanKit

/// What `clmfm.crashpad-pending` offers, the remover takes: a scan must not promise space a clean then refuses.
@Test func everyUnsentCrashDumpOfferedCanBeMovedAndNothingElseGoes() throws {
    let f = Fixture()
    let rules = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Rules").standardized
    let rule = try #require(Catalog.load(from: rules).rules.first { $0.id == "clmfm.crashpad-pending" })
    let support = "Library/Application Support/"
    let browsers = [
        "Google/Chrome", "Google/Chrome Beta", "Google/Chrome Canary", "Google/Chrome for Testing", "Chromium",
        "BraveSoftware/Brave-Browser", "Microsoft Edge", "Microsoft Edge Dev", "Arc/User Data", "Dia/User Data", "Vivaldi",
        "com.operasoftware.Opera", "com.operasoftware.OperaGX", "Yandex/YandexBrowser",
    ]
    let apps = ["Slack", "Cursor", "Code", "discord", "Aside", "Figma/DesktopProfile/v45", "Google/GoogleUpdater/160.0"]
    for app in browsers + apps {
        for rel in ["pending/a.dmp", "pending/notes.txt", "completed/b.dmp", "settings.dat"] {
            f.file(support + app + "/Crashpad/" + rel)
        }
    }
    let offered = Providers.crashpadPending(rule, home: f.home, isolated: true).map(\.path)
    #expect(Set(offered) == Set(apps.map { f.home + "/" + support + $0 + "/Crashpad/pending/a.dmp" }))

    let r = f.remover()
    let plan = r.plan(offered.map { f.item($0) }, maxTier: .junk, picked: [])
    #expect(plan.refused.isEmpty, "\(plan.refused)")
    _ = try r.executeNow(plan)
    for app in apps {
        let left = try f.fm.contentsOfDirectory(atPath: f.home + "/" + support + app + "/Crashpad/pending")
        #expect(left == ["notes.txt"], "the folder and what is not a dump stay")
    }
}
