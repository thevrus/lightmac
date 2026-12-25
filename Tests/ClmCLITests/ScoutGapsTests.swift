import Foundation
import Testing

@testable import CleanKit

/// The scout rules (`Rules/clmfm/scout.toml`) and `[rule.verification]`.
/// Every CLI run uses a fixture home under the temp folder (`CLIFixture`), never the real one.
@Suite struct ScoutGapsTests {
    let files = FileManager.default

    /// A folder with one file of this size, its file and folders last changed `age` seconds ago.
    @discardableResult
    private func put(_ fx: CLIFixture, _ rel: String, megabytes: Int, age: TimeInterval) throws -> String {
        let dir = fx.home.appendingPathComponent(rel)
        try files.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("blob")
        try Data(count: megabytes << 20).write(to: file)
        let when = Date().addingTimeInterval(-age)
        for p in [file.path, dir.path] { try files.setAttributes([.modificationDate: when], ofItemAtPath: p) }
        return dir.path
    }

    private let day: TimeInterval = 86400

    private func items(_ r: CLIRun) -> [[String: Any]] { (r.json as? [String: Any])?["items"] as? [[String: Any]] ?? [] }

    // MARK: rules

    @Test func theThreeScoutRulesMatchTheirPaths() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let dotslash = try put(fx, "Library/Caches/dotslash", megabytes: 1, age: 40 * day)
        let driver = try put(fx, "Library/Caches/ms-playwright-go/1.52.0", megabytes: 1, age: 40 * day)
        let pyinstaller = try put(fx, "Library/Application Support/pyinstaller", megabytes: 1, age: 40 * day)
        let r = try fx.run(["scan", "--json", "--min-mb", "0"])
        #expect(r.status == 0, "\(r.err)")
        let byPath = Dictionary(items(r).map { ($0["path"] as? String ?? "", $0) }, uniquingKeysWith: { a, _ in a })
        for (path, rule) in [
            (dotslash, "clmfm.dotslash.cache"), (driver, "clmfm.playwright-go.driver"), (pyinstaller, "clmfm.pyinstaller.cache"),
        ] {
            #expect(byPath[path]?["rule"] as? String == rule, "\(path)")
            #expect(byPath[path]?["tier"] as? String == "cold", "\(path): 40 days unused, warm_days 30")
        }
    }

    // MARK: verification

    @Test func verificationIsReadAndBadEvidenceIsALoadProblem() throws {
        let dir = files.temporaryDirectory.appendingPathComponent("clm-verify-\(UUID().uuidString)")
        try files.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: dir) }
        func rule(_ id: String, _ table: String) -> String {
            "[[rule]]\nid = \"\(id)\"\nname = \"n\"\nbucket = \"caches\"\nkind = \"path\"\npaths = [\"~/x\"]\ncost = \"none\"\n"
                + (table.isEmpty ? "" : "\n[rule.verification]\n\(table)\n") + "\n"
        }
        let text =
            rule("good", "evidence = \"The docs say so.\"\nchecked = \"2026-12-11\"\nreference = \"https://example.org/doc\"")
            + rule("plain", "")
            + rule("no-link", "evidence = \"Read the source.\"\nchecked = \"2026-01-31\"")
            + rule("empty", "evidence = \"  \"\nchecked = \"2026-12-11\"")
            + rule("bad-day", "evidence = \"e\"\nchecked = \"2026-02-30\"")
            + rule("bad-link", "evidence = \"e\"\nchecked = \"2026-12-11\"\nreference = \"http://example.org\"")
            + rule("no-checked", "evidence = \"e\"")
            + rule("no-evidence", "checked = \"2026-12-11\"")
            + rule("typed", "evidence = 5\nchecked = 2026-12-11")
            + rule("after", "")
        try Data(text.utf8).write(to: dir.appendingPathComponent("a.toml"))
        let cat = Catalog.load(from: dir)
        let byID = Dictionary(uniqueKeysWithValues: cat.rules.map { ($0.id, $0) })
        #expect(
            byID["good"]?.verification
                == Verification(evidence: "The docs say so.", checked: "2026-12-11", reference: "https://example.org/doc"))
        #expect(byID["plain"] != nil && byID["plain"]?.verification == nil)
        #expect(byID["no-link"]?.verification?.reference == nil)
        // A bad table costs that rule its evidence, never the rule or the rest of the file.
        let all: Set = ["good", "plain", "no-link", "empty", "bad-day", "bad-link", "no-checked", "no-evidence", "typed", "after"]
        #expect(Set(byID.keys) == all)
        for id in ["empty", "bad-day", "bad-link", "no-checked", "no-evidence", "typed"] { #expect(byID[id]?.verification == nil, "\(id)") }
        #expect(cat.problems.count == 6, "\(cat.problems)")
        #expect(cat.problems.contains { $0.contains("no-checked") && $0.contains("YYYY-MM-DD") })
        #expect(cat.problems.contains { $0.contains("no-evidence") && $0.contains("no evidence") })
        #expect(cat.problems.contains { $0.contains("empty") && $0.contains("no evidence") })
        #expect(cat.problems.contains { $0.contains("bad-day") && $0.contains("YYYY-MM-DD") })
        #expect(cat.problems.contains { $0.contains("bad-link") && $0.contains("https") })
    }

    @Test func ourOwnRulesCarryEvidence() {
        let cat = Catalog.load(from: CLIFixture.repo.appendingPathComponent("Rules/clmfm"))
        #expect(cat.problems.isEmpty, "\(cat.problems)")
        let verified = cat.rules.filter { $0.verification != nil }
        #expect(verified.count >= 8)
        for id in ["clmfm.pyinstaller.cache", "clmfm.playwright-go.driver", "clmfm.dotslash.cache"] {
            #expect(cat.rules.first { $0.id == id }?.verification?.reference?.hasPrefix("https://") == true, "\(id)")
        }
    }
}
