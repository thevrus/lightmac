import CleanKit
import Foundation
import Testing

@testable import BrewKit

@Suite struct CollectionsTests {
    let file: Collections

    init() throws { file = try Collections.load(repoRoot.appendingPathComponent("Catalog/collections.json")) }

    /// One valid app line, so a test can build a small file without the real catalog.
    func json(_ apps: String, featured: String = "a", version: Int = 1) -> Data {
        Data(
            """
            {"version": \(version), "collections": [{"id": "x", "title": "X", "audience": "Everyone", "featured": "\(featured)",
             "apps": [\(apps)]}]}
            """.utf8)
    }

    func apps(_ n: Int) -> String {
        (0..<n).map { #"{"token": "app\#($0)", "label": "free", "why": "Does a thing"}"# }.joined(separator: ",")
    }

    @Test func brokenFilesGivePlainErrors() {
        func message(_ json: String) -> String {
            do { _ = try Collections.decode(Data(json.utf8)) } catch { return "\(error)" }
            return "no error"
        }
        #expect(message("{\"version\": 1, \"collections\": [").contains("not valid JSON"))
        #expect(message("{\"version\": 1, \"collections\": [{\"id\": \"x\"}]}").contains("missing field"))
        #expect(!message("{\"version\": 1, \"collections\": [{\"id\": \"x\"}]}").contains("DecodingError"))
    }

    @Test func shippedFileIsValidAndCoversEveryAudience() {
        #expect(file.problems == [])
        #expect(
            file.collections.map(\.id) == ["essentials", "developers", "designers", "writers", "creators", "privacy", "power", "ai"])
        for c in file.collections { #expect(Collections.allowedSize.contains(c.apps.count), "\(c.id)") }
    }

    @Test func everyTokenResolvesInTheRecordedHomebrewAPI() throws {
        let casks = try CaskCatalog.parseCasks(fixture("collections-cask.json"))
        let formulae = try CaskCatalog.parseFormulae(fixture("collections-formula.json"))
        #expect(file.unresolved(casks: casks, formulae: formulae) == [])
    }

    @Test func labelsAgreeWithGroups() throws {
        let groups = try GroupsFile.load(repoRoot.appendingPathComponent("Catalog/groups.json"))
        #expect(file.disagreements(with: groups) == [])
    }

    @Test func labelsMapToContractPricing() {
        #expect(file.labels["orbstack"] == .freemium)
        #expect(file.labels["orbstack"]?.pricing == .free)
        #expect(file.labels["claude-code"]?.pricing == .paid)
        #expect(file["developers"]?.apps.first { $0.token == "gh" }?.kind == .formula)
        #expect(file["developers"]?.apps.first { $0.token == "zed" }?.kind == .cask)
    }

    @Test func unknownTokenIsReported() throws {
        let casks = try CaskCatalog.parseCasks(fixture("collections-cask.json"))
        var bad = file
        bad.collections[0].apps[0].token = "netscape-navigator"
        bad.collections[1].apps.append(.init(token: "firefox", kind: .formula, label: .openSource, why: "Browser"))
        let u = bad.unresolved(casks: casks, formulae: [])
        #expect(u.contains("netscape-navigator (essentials) is not a Homebrew cask"))
        #expect(u.contains("gh (developers) is not a Homebrew formula"))
        #expect(u.contains("firefox (developers) is not a Homebrew formula"))
    }

    @Test func deprecatedAndDisabledAreReported() throws {
        let rows = #"[{"token": "app0", "deprecated": true}, {"token": "app1", "disabled": true}]"#
        let casks = try CaskCatalog.parseCasks(Data(rows.utf8))
        let f = try Collections.decode(json(apps(10), featured: "app0"))
        let u = f.unresolved(casks: casks, formulae: [])
        #expect(u.contains("app0 (x) is deprecated in Homebrew"))
        #expect(u.contains("app1 (x) is disabled in Homebrew"))
        #expect(u.contains("app2 (x) is not a Homebrew cask"))
    }

    @Test func duplicateTokenFailsTheLoad() {
        let dup = apps(10) + #", {"token": "app0", "label": "free", "why": "Again"}"#
        #expect(throws: CollectionsError.invalid(["app0 is in x twice"])) { try Collections.decode(json(dup, featured: "app0")) }
    }

    @Test func missingOrUnknownLabelFailsTheLoad() {
        let missing = apps(9) + #", {"token": "nolabel", "why": "No label"}"#
        #expect(throws: CollectionsError.invalid(["nolabel has no label"])) { try Collections.decode(json(missing, featured: "app0")) }
        let unknown = apps(9) + #", {"token": "odd", "label": "cheap", "why": "Odd label"}"#
        #expect(throws: CollectionsError.invalid(["odd has unknown label cheap"])) {
            try Collections.decode(json(unknown, featured: "app0"))
        }
        let kind = apps(9) + #", {"token": "odd", "kind": "tap", "label": "free", "why": "Odd kind"}"#
        #expect(throws: CollectionsError.invalid(["odd has unknown kind tap"])) {
            try Collections.decode(json(kind, featured: "app0"))
        }
    }

    @Test func otherProblemsAreReported() {
        var bad = file
        bad.version = 2
        bad.collections[0].featured = "netscape"
        bad.collections[1].apps = Array(bad.collections[1].apps.prefix(3))
        bad.collections[2].apps[0].why = " "
        bad.collections[2].apps[1].why = String(repeating: "a", count: 81)
        bad.collections[2].apps[2].token = "--force"
        bad.collections[3].apps.append(.init(token: "firefox", label: .free, why: "Browser"))
        bad.collections[4].id = "essentials"
        let p = bad.problems
        #expect(p.contains("version 2 is not supported (want 1)"))
        #expect(p.contains("collection essentials features netscape, which is not in it"))
        #expect(p.contains("collection developers has 3 apps (want 10-15)"))
        #expect(p.contains("figma in designers has no reason"))
        #expect(p.contains("sketch in designers: reason is over 80 characters"))
        #expect(p.contains("--force is not a valid Homebrew token"))
        #expect(p.contains("firefox is openSource in one collection, free in another"))
        #expect(p.contains("collection essentials appears twice"))
    }

    @Test func groupDisagreementIsReported() throws {
        var groups = try GroupsFile.load(repoRoot.appendingPathComponent("Catalog/groups.json"))
        groups.groups[0].apps[0].pricing = .paid
        #expect(file.disagreements(with: groups) == ["firefox is paid in groups.json but openSource in collections.json"])
    }

    @Test func defaultURLSitsNextToGroups() throws {
        let url = try #require(Collections.defaultURL(environment: [:]))
        #expect(url.lastPathComponent == "collections.json")
        let groups = repoRoot.appendingPathComponent("Catalog/groups.json").path
        #expect(
            Collections.defaultURL(environment: ["CLM_CATALOG": groups])?.path
                == repoRoot.appendingPathComponent("Catalog/collections.json").path)
    }
}
