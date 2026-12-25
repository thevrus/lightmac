import Foundation
import Testing

@testable import CleanKit

private let home = "/Users/alice"

private func report(_ item: ProblemReport.ItemFacts, sharesPath: Bool = false, note: String = "") -> ProblemReport.Facts {
    ProblemReport.Facts(
        version: "1.0", build: "42", operatingSystem: "15.2", model: "Mac14,5", diskAccess: .granted, home: home, note: note,
        item: item, sharesPath: sharesPath)
}

@Test func pathShapeHidesHomeAndEveryNameTheRuleDoesNotSpellOut() {
    let shape = ProblemReport.pathShape(
        "/Users/alice/Library/Caches/com.alice.secret/Tax Return 2025.db", home: home, patterns: ["~/Library/Caches/*"])
    #expect(shape == "~/Library/Caches/<name>/<name>")
}

@Test func pathShapeKeepsTheRulesOwnPlainParts() {
    #expect(ProblemReport.pathShape("/Users/alice/.npm/_cacache", home: home, patterns: ["~/.npm/_cacache"]) == "~/.npm/_cacache")
    // A rule's wildcard part matches the name but never keeps it.
    #expect(ProblemReport.pathShape("/Users/alice/.pnpm-store/v3", home: home, patterns: ["~/.pnpm-store/v*"]) == "~/.pnpm-store/<name>")
    // A rule followed past a part that does not match keeps nothing more from it.
    #expect(
        ProblemReport.pathShape("/Users/alice/Projects/.npm/_cacache", home: home, patterns: ["~/.npm/_cacache"])
            == "~/<name>/<name>/<name>")
}

@Test func pathShapeKeepsAnArtifactNameAtAnyDepthAndHidesTheProject() {
    let shape = ProblemReport.pathShape(
        "/Users/alice/Clients/Acme Secret/web/node_modules", home: home, patterns: ["node_modules"])
    #expect(shape == "~/<name>/<name>/<name>/node_modules")
}

@Test func pathShapeHidesAnotherAccountAndVolumeNames() {
    #expect(ProblemReport.pathShape("/Users/bob/Library/Logs/x.log", home: home, patterns: []) == "/Users/<name>/Library/Logs/<name>")
    #expect(ProblemReport.pathShape("/Volumes/Alice Backup/Library", home: home, patterns: []) == "/Volumes/<name>/Library")
    // A home that only starts with the same letters is not home.
    #expect(ProblemReport.pathShape("/Users/alice2/Documents", home: home, patterns: []) == "/Users/<name>/Documents")
}

@Test func itemReportNamesRuleTierAndShapeButNotThePathByDefault() {
    let item = ProblemReport.ItemFacts(
        rule: "app-caches", tier: .junk, path: "/Users/alice/Library/Caches/com.alice.secret",
        patterns: ["~/Library/Caches/*"])
    let text = ProblemReport.text(report(item))
    #expect(text.contains("Rule: app-caches"))
    #expect(text.contains("Tier: junk"))
    #expect(text.contains("Path shape: ~/Library/Caches/<name>"))
    #expect(!text.contains("Full path"))
    for leaked in ["alice", "secret", "/Users"] { #expect(!text.contains(leaked), "\(leaked) leaked") }
    #expect(text.hasSuffix("Why it should not be here:\n(not filled in)"))
    #expect(ProblemReport.title(report(item)) == "Should not be here: app-caches")
    let link = ProblemReport.issueURL(title: ProblemReport.title(report(item)), body: text)
    for leaked in ["alice", "secret", "%2FUsers"] { #expect(!link.url.contains(leaked), "\(leaked) leaked into the link") }
}

@Test func theFullPathIsWrittenOnlyWhenTheUserAsks() {
    let item = ProblemReport.ItemFacts(
        rule: "app-caches", tier: .junk, path: "/Users/alice/Library/Caches/com.alice.secret", patterns: ["~/Library/Caches/*"])
    let text = ProblemReport.text(report(item, sharesPath: true))
    #expect(text.contains("Path shape: ~/Library/Caches/<name>"))
    #expect(text.contains("Full path: ~/Library/Caches/com.alice.secret"))
    #expect(!text.contains("/Users/alice"))
}

@Test func anItemReportWithAHugePathStaysUnderGitHubsLinkLimit() {
    let deep = (0..<400).map { "folder number \($0)" }.joined(separator: "/")
    let item = ProblemReport.ItemFacts(
        rule: "app-caches", tier: .cold, path: "/Users/alice/Library/Caches/" + deep, patterns: ["~/Library/Caches/*"])
    let facts = report(item, sharesPath: true, note: "Mine.")
    let text = ProblemReport.text(facts)
    #expect(text.utf8.count > ProblemReport.issueURLByteLimit)
    let link = ProblemReport.issueURL(title: ProblemReport.title(facts), body: text)
    #expect(link.truncated)
    #expect(link.url.utf8.count < ProblemReport.issueURLByteLimit)
    #expect(link.url.contains("Rule%3A%20app-caches"))
    #expect(URL(string: link.url) != nil)
}

@Test func itemPatternsComeFromTheRulesPathsNamesAndPathSettings() throws {
    let catalog = Catalog.load(from: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Rules"))
    let rule = try #require(catalog.rules.first { ($0.names ?? []).contains("node_modules") })
    #expect(ProblemReport.patterns(of: rule).contains("node_modules"))
}
