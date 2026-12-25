import Foundation
import Testing

@testable import CleanKit

/// The public safety page is generated from `Rules/`, the providers' tier declarations and the remover's never list; the
/// committed data file must be what the generator prints now.
/// To refresh it: `swift run clm safety-data > website/src/data/safety.json`.
@Suite struct SafetyPageTests {
    /// The shipped rules, from this source file's own checkout.
    static let shipped = Catalog.load(
        from: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Rules").standardized)

    /// Rule files loaded the way the app loads them: from a temporary folder.
    private func load(_ files: [String: String]) throws -> Catalog {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("safety-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for (name, text) in files { try text.write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        return Catalog.load(from: dir)
    }

    private func rule(_ extra: String, paths: String = "[\"~/x\"]") throws -> Rule {
        let toml = "[[rule]]\nid = \"t.one\"\nname = \"One\"\nbucket = \"caches\"\nkind = \"path\"\npaths = \(paths)\n" + extra
        return try #require(try load(["t.toml": toml]).rules.first)
    }

    @Test(.enabled(if: SourceTree.root != nil)) func committedFileMatchesTheRules() throws {
        let root = try #require(SourceTree.root)
        let committed = try String(contentsOf: root.appendingPathComponent("website/src/data/safety.json"), encoding: .utf8)
        let catalog = Catalog.load(from: root.appendingPathComponent("Rules"))
        #expect(catalog.problems.isEmpty)
        #expect(
            try SafetyPage.json(catalog) == committed,
            "website/src/data/safety.json is stale: run `swift run clm safety-data > website/src/data/safety.json`")
    }

    @Test func tiersFollowTheRule() throws {
        let junk = SafetyPage.row(try rule("cost = \"none\"\nmin_age_days = 30\n"))
        #expect(junk.tier == "junk" && junk.autoClean && junk.minAgeDays == 30)
        let data = SafetyPage.row(try rule("cost = \"data\"\n"))
        #expect(data.tier == "protected" && !data.autoClean)
        let review = SafetyPage.row(try rule("cost = \"rebuild\"\ntier = \"review\"\nrebuild = \"Built again\"\n"))
        #expect(review.tier == "review" && !review.autoClean && review.comesBack == "Built again")
        let aged = SafetyPage.row(try rule("cost = \"redownload\"\nwarm_days = 30\n"))
        #expect(aged.tier == "by-age" && aged.autoClean && aged.afterDays == ScanOptions().defaultIdleDays)
        let only = SafetyPage.row(try rule("cost = \"none\"\nreport_only = true\n"))
        #expect(only.tier == "protected" && !only.autoClean)
    }

    @Test func rowsAreSortedByCategoryThenPath() throws {
        let a = try rule("cost = \"none\"\n"), b = try rule("cost = \"none\"\n")
        var x = a, y = b
        x.id = "t.b"
        x.bucket = "logs"
        y.id = "t.a"
        y.bucket = "caches"
        y.paths = ["~/z"]
        #expect(SafetyPage.rows(Catalog(rules: [x, y])).map(\.id) == ["t.a", "t.b"])
    }

    // MARK: Report-only buckets

    /// The imported `report_only` sits on the bucket; every rule in it is report-only, whichever file declares either.
    @Test func aReportOnlyBucketMakesItsRulesReportOnly() throws {
        let catalog = try load([
            "a.toml": "[[bucket]]\nid = \"aside\"\nname = \"Aside\"\nreport_only = true\n\n[[bucket]]\nid = \"caches\"\nname = \"C\"\n",
            "b.toml":
                "[[rule]]\nid = \"t.aside\"\nname = \"A\"\nbucket = \"aside\"\nkind = \"path\"\npaths = [\"~/a\"]\ncost = \"none\"\n"
                + "[[rule]]\nid = \"t.cache\"\nname = \"C\"\nbucket = \"caches\"\nkind = \"path\"\npaths = [\"~/c\"]\ncost = \"none\"\n",
        ])
        #expect(catalog.problems.isEmpty)
        let byID = Dictionary(uniqueKeysWithValues: catalog.rules.map { ($0.id, $0) })
        #expect(byID["t.aside"]?.report_only == true)
        #expect(byID["t.cache"]?.report_only == nil)
    }

    @Test func shippedElsewhereRulesAreReportOnly() {
        for id in ["aware.music-libraries", "aware.podcasts-downloads", "aware.tv-downloads", "aware.staged-macos-update"] {
            let r = Self.shipped.rules.first { $0.id == id }
            #expect(r?.report_only == true, "\(id)")
            #expect(r?.floor == .protected, "\(id)")
        }
    }

    /// A scan of a fixture: a report-only junk folder is listed, sized, and never one-click; its folder above is held.
    @Test func aReportOnlyItemIsShownButNeverOneClick() throws {
        let t = Tree()
        t.file("Media/Cache/episode.mp3", bytes: 4096)
        var only = try rule("cost = \"none\"\nreport_only = true\n", paths: "[\"\(t.root)/Media/Cache\"]")
        only.id = "t.only"
        var outer = try rule("cost = \"none\"\n", paths: "[\"\(t.root)/Media\"]")
        outer.id = "t.outer"
        var options = ScanOptions()
        options.index = .off
        options.ignore = IgnoreList()
        options.minBytes = 0
        options.home = t.root
        options.processCommands = { [] }
        options.openByProcesses = { [] }
        let items = Scanner(catalog: Catalog(rules: [only, outer]), options: options).runAll(progress: nil).all.items
        let got = Dictionary(uniqueKeysWithValues: items.map { ($0.rule, $0) })
        #expect(got["t.only"]?.tier == .protected)
        #expect(got["t.only"]?.bytes ?? 0 > 0)
        #expect(got["t.outer"].map { !$0.tier.autoCleanable } == true, "cleaning the folder would move the report-only one")
    }

    // MARK: Providers and the scan's floor

    /// A rule whose page row says "never" may not reach one-click Clean, whatever a provider or a later pass gave it.
    @Test func theScanHoldsEveryItemAtItsRulesFloor() throws {
        let review = try rule("cost = \"rebuild\"\ntier = \"review\"\n")
        let aged = try rule("cost = \"rebuild\"\n")
        var other = aged
        other.id = "t.two"
        let m = Measure()
        var items = [
            Item(path: "/a", rule: review.id, name: "a", group: "", bucket: "b", cost: .rebuild, tier: .idle, reasons: [], measure: m)
        ]
        items.append(
            Item(path: "/b", rule: other.id, name: "b", group: "", bucket: "b", cost: .rebuild, tier: .idle, reasons: [], measure: m))
        Scanner.holdAtFloor(&items, rules: [review, other])
        #expect(items[0].tier == .review)
        #expect(items[1].tier == .idle)
    }

    /// No row the page shows as never taken has a rule or provider that can give an item a one-click tier.
    @Test func neverRowsHaveNoOneClickTier() {
        let rules = Dictionary(uniqueKeysWithValues: Self.shipped.enabled.map { ($0.id, $0) })
        for row in SafetyPage.rows(Self.shipped) where !row.autoClean {
            let r = rules[row.id]!
            let blocked = (row.neverPlaces?.count ?? 0) == row.places.count
            #expect(blocked || r.floor != nil, "\(row.id): shown as never, but its items can be one-click")
        }
        // The installers provider gives `cold` under a `review` rule: the page says so.
        let installers = SafetyPage.rows(Self.shipped).first { $0.id == "clmfm.downloads.installers" }
        #expect(installers?.tier == "cold" && installers?.autoClean == true && installers?.when != nil)
    }

    /// Places the remover refuses never count towards one click.
    @Test func noOneClickPlaceIsOnTheNeverList() {
        for row in SafetyPage.rows(Self.shipped) where row.autoClean {
            let free = row.places.filter { !(row.neverPlaces ?? []).contains($0) }
            #expect(!free.isEmpty, "\(row.id)")
            for p in free { #expect(SafetyPage.neverReason(p) == nil, "\(row.id): \(p)") }
        }
        let comfy = SafetyPage.rows(Self.shipped).first { $0.id == "comfyui.venv" }
        #expect(comfy?.neverPlaces == ["~/Documents/ComfyUI/.venv"])
        let tv = SafetyPage.rows(Self.shipped).first { $0.id == "aware.tv-downloads" }
        #expect(tv?.autoClean == false)
    }

    /// The mailbox is never removed; copies of opened attachments may be, after 30 days, and the page says so.
    @Test func mailWordsAreTrue() throws {
        let labels = SafetyPage.never.map(\.label)
        #expect(labels.contains("Your mailboxes"))
        let mail = try #require(Self.shipped.rules.first { $0.id == "system.mail-downloads" })
        #expect(SafetyPage.neverReason(mail.paths![0]) == nil)
        let note = SafetyPage.exceptions(Self.shipped).joined()
        #expect(note.contains("Mail Downloads") && note.contains("\(mail.min_age_days!) days"))
    }
}
