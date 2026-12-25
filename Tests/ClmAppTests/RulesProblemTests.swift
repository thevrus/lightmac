// A copy of the app with missing or damaged rules must say so, never scan and look clean.
import Foundation
import Testing

@testable import CleanKit
@testable import ClmApp

private let packs = Resources.packs

/// A `Rules` folder with one small rule per pack.
private func rulesFolder(_ names: [String] = packs) throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clm-rules-\(UUID().uuidString)")
    for name in names {
        let pack = dir.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: pack, withIntermediateDirectories: true)
        let rule = """
            [[rule]]
            id = "\(name).cache"
            name = "\(name)"
            bucket = "caches"
            kind = "path"
            cost = "redownload"
            paths = ["~/.\(name)"]
            """
        try Data(rule.utf8).write(to: pack.appendingPathComponent("a.toml"))
    }
    return dir
}

private func problem(_ dir: URL) -> String? { Resources.rulesProblem(Catalog.load(from: dir), packs: packs) }

@Test func rulesThatAllLoadAreNoProblem() throws {
    let dir = try rulesFolder()
    defer { try? FileManager.default.removeItem(at: dir) }
    #expect(Catalog.load(from: dir).rules.count == 3)
    #expect(problem(dir) == nil)
}

@Test func theRulesInThisRepositoryAreNoProblem() throws {
    let rules = try #require(SourceTree.root).appendingPathComponent("Rules")
    #expect(problem(rules) == nil)
}

@Test func aMissingRulesFolderIsAProblem() {
    #expect(problem(URL(fileURLWithPath: "/nonexistent/Rules"))?.contains("Download LightMac again") == true)
}

@Test func aMissingPackIsAProblem() throws {
    let dir = try rulesFolder(["poo", "clmfm"])
    defer { try? FileManager.default.removeItem(at: dir) }
    #expect(problem(dir)?.contains("no rules from ported") == true)
}

@Test func aDamagedRuleFileIsAProblem() throws {
    let dir = try rulesFolder()
    defer { try? FileManager.default.removeItem(at: dir) }
    try Data("[[rule".utf8).write(to: dir.appendingPathComponent("poo/b.toml"))
    #expect(problem(dir)?.contains("poo/b.toml") == true)
}

@Test func aPackFolderThatCannotBeReadIsAProblem() throws {
    let dir = try rulesFolder()
    let pack = dir.appendingPathComponent("ported").path
    defer {
        chmod(pack, 0o755)
        try? FileManager.default.removeItem(at: dir)
    }
    chmod(pack, 0)
    #expect(Catalog.load(from: dir).problems.contains { $0.contains("cannot read") })
}

@MainActor @Test func aScanWithBrokenRulesFailsAndShowsNoNumber() async {
    let defaults = UserDefaults(suiteName: testSuite("clmfm-tests"))!
    let model = CleanModel(
        services: .fakes(rulesProblem: "rules are missing"), removals: Removals(), settings: AppSettings(defaults: defaults))
    var scanned = false
    model.onScanned = { _ in scanned = true }
    await model.scan()
    #expect(model.failure == "rules are missing")
    #expect(model.report == nil)
    #expect(model.plan == nil)
    #expect(!scanned)
    #expect(!model.isBusy)
}

@MainActor @Test func freshMacIsUnavailableWithBrokenRules() async {
    let model = FreshModel(services: .fakes(rulesProblem: "rules are missing"))
    await model.load()
    #expect(model.phase == .unavailable)
    #expect(model.score == nil)
}

@MainActor @Test func freshMacIsUnavailableWithoutItsBaseline() async {
    let model = FreshModel(services: .fakes(fresh: nil))
    await model.load()
    #expect(model.phase == .unavailable)
}

@MainActor @Test func theStoreHasNoShelvesWithoutItsCatalog() async {
    let model = StoreModel(services: .fakes(collections: nil))
    await model.load()
    #expect(model.loaded)
    #expect(model.shelves.isEmpty)
}
