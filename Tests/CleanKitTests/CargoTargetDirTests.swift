import Foundation
import Testing

@testable import CleanKit

/// A fake home in the temp folder: nothing here reads the real one, the real environment or launchd.
private final class Home {
    let path: String
    init() {
        let p = NSTemporaryDirectory() + "clm-cargo-" + UUID().uuidString
        try! FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true)
        path = Paths.real(p)!
    }
    deinit { try? FileManager.default.removeItem(atPath: path) }

    @discardableResult func file(_ rel: String, _ text: String = "x", daysOld: Int = 60) -> String {
        let p = path + "/" + rel
        try! FileManager.default.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: p, contents: Data(text.utf8))
        let date = Date().addingTimeInterval(-Double(daysOld) * 86400)
        try! FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: p)
        return p
    }

    /// A target folder as Cargo leaves it.
    func target(_ rel: String) {
        file(rel + "/CACHEDIR.TAG", Providers.cacheDirSignature + "\n# This file is a cache directory tag created by cargo.\n")
        file(rel + "/.rustc_info.json", "{}")
        file(rel + "/debug/.cargo-lock", "")
        file(rel + "/debug/deps/libfoo.rlib")
        file(rel + "/aarch64-apple-darwin/release/.fingerprint/foo/x")
        file(rel + "/doc/index.html")
    }

    func config(_ text: String, name: String = "config.toml") { file(".cargo/" + name, text) }
}

private func rule() -> Rule {
    let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Rules/clmfm").standardized
    let catalog = Catalog.load(from: dir)
    #expect(catalog.problems.isEmpty)
    return catalog.rules.first { $0.id == "clmfm.rust.shared-target-dir" }!
}

private func found(_ h: Home, env: [String: String] = [:]) -> [String] {
    Providers.cargoTargetDir(rule(), home: h.path, env: { env[$0] }).filter { $0.verdict?.floor == .review }
        .map { String($0.path.dropFirst(h.path.count + 1)) }
}

@Test func aSharedTargetFromCargosConfigIsOfferedForReviewOnly() {
    let h = Home()
    h.target("cargo-target")
    h.config("[build]\ntarget-dir = \"\(h.path)/cargo-target\"\n")
    let r = rule()
    #expect(Providers.implemented.contains("cargo-target-dir"))
    let c = Providers.cargoTargetDir(r, home: h.path, env: { _ in nil })
    #expect(c.map(\.path) == [h.path + "/cargo-target"])
    #expect(c.first?.verdict?.floor == .review)
    #expect(c.first?.verdict?.reasons.first?.contains("from scratch") == true)
    // Old enough to be `cold` by age, still never one click.
    var o = ScanOptions()
    o.home = h.path
    let scanner = CleanKit.Scanner(catalog: Catalog(rules: [r]), options: o)
    let item = scanner.item(for: c[0], measure: Walker.measure(c[0].path), running: [])
    #expect(item.tier == .review && !item.tier.autoCleanable)
    let busy = scanner.item(for: c[0], measure: Walker.measure(c[0].path), running: ["cargo"])
    // `review` ranks above `hot`: a running cargo keeps it where it is.
    #expect(busy.tier == .review && !busy.tier.autoCleanable)
}

@Test func cargosOrderIsFollowedAndASetVariableWinsEvenWhenUnusable() {
    let h = Home()
    h.target("a")
    h.target("b")
    h.target("c")
    h.config("[build]\ntarget-dir = \"\(h.path)/c\"\n")
    #expect(found(h) == ["c"])
    #expect(found(h, env: ["CARGO_BUILD_TARGET_DIR": h.path + "/b"]) == ["b"])
    #expect(found(h, env: ["CARGO_TARGET_DIR": h.path + "/a", "CARGO_BUILD_TARGET_DIR": h.path + "/b"]) == ["a"])
    // Relative: depends on where cargo runs. Cargo would use it, so the config is not asked either.
    #expect(found(h, env: ["CARGO_TARGET_DIR": "a"]).isEmpty)
    #expect(found(h, env: ["CARGO_TARGET_DIR": h.path + "/x/../a"]).isEmpty)
    // CARGO_HOME moves the config.
    h.file("ch/config.toml", "[build]\ntarget-dir = \"\(h.path)/b\"\n")
    #expect(found(h, env: ["CARGO_HOME": h.path + "/ch"]) == ["b"])
    #expect(found(h, env: ["CARGO_HOME": "ch"]).isEmpty)
}

@Test func onlyAConfigReadForSureCounts() {
    let h = Home()
    h.target("t")
    h.config("[build]\ntarget-dir = \"t\"\n")
    #expect(found(h).isEmpty, "relative in the config")
    h.config("include = \"more.toml\"\n[build]\ntarget-dir = \"\(h.path)/t\"\n")
    #expect(found(h).isEmpty, "an include may set it elsewhere")
    h.config("[build\ntarget-dir = ")
    #expect(found(h).isEmpty, "does not parse")
    h.config("build.target-dir = \"\(h.path)/t\"\n")
    #expect(found(h) == ["t"], "a dotted key is the same setting")
    // The old name wins when both are there, as in Cargo.
    h.config("[build]\njobs = 4\n", name: "config")
    #expect(found(h).isEmpty)
}

@Test func aFolderWithAnythingCargoDoesNotWriteIsRefused() {
    let h = Home()
    h.config("[build]\ntarget-dir = \"\(h.path)/t\"\n")
    h.target("t")
    #expect(found(h) == ["t"])
    h.file("t/notes.txt")
    #expect(found(h).isEmpty, "a file of the user's at the top")
    try? FileManager.default.removeItem(atPath: h.path + "/t/notes.txt")
    h.file("t/criterion/foo/base/estimates.json")
    #expect(found(h).isEmpty, "benchmark baselines are not Cargo's")
    try? FileManager.default.removeItem(atPath: h.path + "/t/criterion")
    #expect(found(h) == ["t"])
    h.file("t/CACHEDIR.TAG", "Signature: 8a477f597d28d172789f06886806bc55\n# made by another tool\n")
    #expect(found(h).isEmpty, "the tag is not Cargo's")
    try? FileManager.default.removeItem(atPath: h.path + "/t/CACHEDIR.TAG")
    #expect(found(h).isEmpty, "no tag")
}

@Test func placesASharedTargetMustNotBeAreRefused() throws {
    let h = Home()
    // A project's own target set as the shared one is shared all the same: review, never `rust.target`'s age call.
    h.file("proj/Cargo.toml")
    h.target("proj/target")
    h.config("[build]\ntarget-dir = \"\(h.path)/proj/target\"\n")
    #expect(found(h) == ["proj/target"])
    // Home itself, outside home, a cloud folder, through a link.
    h.target("real")
    for p in [h.path, "/private/tmp", h.path + "/Library/Mobile Documents/t"] {
        #expect(found(h, env: ["CARGO_TARGET_DIR": p]).isEmpty, "\(p)")
    }
    h.target("Library/Mobile Documents/t")
    #expect(found(h, env: ["CARGO_TARGET_DIR": h.path + "/Library/Mobile Documents/t"]).isEmpty)
    try FileManager.default.createSymbolicLink(atPath: h.path + "/link", withDestinationPath: h.path + "/real")
    #expect(found(h, env: ["CARGO_TARGET_DIR": h.path + "/link"]).isEmpty)
    #expect(found(h, env: ["CARGO_TARGET_DIR": h.path + "/real/"]) == ["real"])
}

@Test func aSetFolderThatFailsTheChecksIsKeptEvenWhenAnotherRuleFindsIt() {
    let h = Home()
    h.target("Developer/shared")
    h.file("Developer/shared/criterion/foo/base/estimates.json")
    h.config("[build]\ntarget-dir = \"\(h.path)/Developer/shared\"\n")
    let r = rule()
    let mine = Providers.cargoTargetDir(r, home: h.path, env: { _ in nil })
    #expect(mine.count == 1 && mine.first?.verdict?.floor == .protected)
    // The imported shape rule finds the same folder under a project root, with no verdict of its own.
    let pooDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Rules/poo")
    let poo = Catalog.load(from: pooDir.standardized)
    let custom = poo.rules.first { $0.id == "rust.target-custom" }!
    let shape = CleanKit.Scanner.Candidate(path: h.path + "/Developer/shared", rule: custom, fromEach: false, verdict: nil)
    var o = ScanOptions()
    o.home = h.path
    let scanner = CleanKit.Scanner(catalog: Catalog(rules: [r, custom]), options: o)
    for found in [[shape] + mine, mine + [shape]] {
        let one = CleanKit.Scanner.dedupe(found)
        #expect(one.count == 1)
        let item = scanner.item(for: one[0], measure: Walker.measure(one[0].path), running: [])
        #expect(item.tier == .protected, "\(one[0].rule.id) kept")
    }
    // The clean one is `review` whichever rule is kept.
    try? FileManager.default.removeItem(atPath: h.path + "/Developer/shared/criterion")
    let clean = Providers.cargoTargetDir(r, home: h.path, env: { _ in nil })
    for found in [[shape] + clean, clean + [shape]] {
        let one = CleanKit.Scanner.dedupe(found)
        let item = scanner.item(for: one[0], measure: Walker.measure(one[0].path), running: [])
        #expect(item.tier == .review, "\(one[0].rule.id) for review")
    }
}
