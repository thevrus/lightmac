// Apps > Tools: reading `brew info --json=v2 --installed`, what a removal takes with it, and the exact commands given to
// brew. brew never runs here: a scripted brew answers. The JSON shape is Homebrew 7.0.21's, checked on a Mac 2026-12-20.
import Foundation
import Testing

@testable import BrewKit

private let info = Data(
    """
    {"formulae":[
      {"name":"actionlint","full_name":"actionlint","desc":"Static checker for GitHub Actions workflow files",
       "homepage":"https://rhysd.github.io/actionlint/","outdated":false,"pinned":false,"deprecated":false,"disabled":false,
       "service":null,
       "installed":[{"version":"1.7.12","time":1793511832,"installed_on_request":true,
         "runtime_dependencies":[{"full_name":"gmp","version":"6.3.0","declared_directly":false},
                                 {"full_name":"shellcheck","version":"0.11.0","declared_directly":true}]}]},
      {"name":"shellcheck","full_name":"shellcheck","desc":"Static analysis and lint tool, for (ba)sh scripts","outdated":true,
       "pinned":false,"deprecated":false,"disabled":false,"service":null,
       "installed":[{"version":"0.11.0","time":1793511800,"installed_on_request":false,
         "runtime_dependencies":[{"full_name":"gmp","version":"6.3.0"}]}]},
      {"name":"gmp","full_name":"gmp","desc":"GNU multiple precision arithmetic library","outdated":false,"pinned":false,
       "deprecated":false,"disabled":false,"service":null,
       "installed":[{"version":"6.2.1","time":1770000000,"installed_on_request":false,"runtime_dependencies":[]},
                    {"version":"6.3.0","time":1780000000,"installed_on_request":false,"runtime_dependencies":[]}]},
      {"name":"nettle","full_name":"nettle","desc":"Low-level cryptographic library","outdated":false,"pinned":false,
       "deprecated":true,"disabled":false,"service":null,
       "installed":[{"version":"3.10","time":1780000000,"installed_on_request":true,
         "runtime_dependencies":[{"full_name":"gmp","version":"6.3.0"}]}]},
      {"name":"postgresql@16","full_name":"postgresql@16","desc":"Object-relational database system","outdated":false,
       "pinned":false,"deprecated":false,"disabled":false,"service":{"run":["x"]},
       "installed":[{"version":"16.11","time":1780000000,"installed_on_request":true}]},
      {"name":"yardmaster","full_name":"someone/tap/yardmaster","desc":"","outdated":false,"pinned":false,
       "deprecated":false,"disabled":false,"service":null,
       "installed":[{"version":"1.0","time":1780000000,"installed_on_request":true,"runtime_dependencies":null}]}
    ],"casks":[]}
    """.utf8)

@Test func theInstalledListParses() throws {
    let tools = try HomebrewTools.parse(info)
    #expect(tools.map(\.name) == ["actionlint", "shellcheck", "gmp", "nettle", "postgresql@16", "someone/tap/yardmaster"])
    let a = try #require(tools.first)
    #expect(a.onRequest && a.version == "1.7.12" && a.dependencies == ["gmp", "shellcheck"])
    #expect(a.installedAt == Date(timeIntervalSince1970: 1_793_511_832))
    #expect(tools[1].outdated && !tools[1].onRequest)
    #expect(tools[3].retired == .deprecated)
    // Two versions of gmp: the newest is read, both are counted.
    #expect(tools[2].version == "6.3.0" && tools[2].versions == 2 && a.versions == 1)
    #expect(tools[4].hasService && !a.hasService)
    // A tap's formula lives under its plain name in the Cellar.
    #expect(tools[5].short == "yardmaster" && tools[5].dependencies.isEmpty)
}

@Test func progressLinesBeforeTheJSONAreSkipped() throws {
    let noisy = Data("==> Auto-updated Homebrew!\n".utf8) + info
    #expect(try HomebrewTools.parse(noisy).count == 6)
}

@Test func whatNeedsAToolIsNamed() throws {
    let tools = try HomebrewTools.parse(info)
    #expect(HomebrewTools.usedBy("gmp", in: tools) == ["actionlint", "nettle", "shellcheck"])
    #expect(HomebrewTools.usedBy("actionlint", in: tools).isEmpty)
}

/// Removing actionlint frees shellcheck (only actionlint needs it) but not gmp (nettle, which the user asked for, needs
/// it). Never a formula the user asked for, never one something else still needs.
@Test func aRemovalTakesOnlyThePartsNothingElseNeeds() throws {
    let tools = try HomebrewTools.parse(info)
    #expect(HomebrewTools.freedWith("actionlint", in: tools) == ["shellcheck"])
    #expect(HomebrewTools.freedWith("nettle", in: tools).isEmpty)
    // Without nettle, gmp goes too.
    let noNettle = tools.filter { $0.name != "nettle" }
    #expect(HomebrewTools.freedWith("actionlint", in: noNettle) == ["gmp", "shellcheck"])
    // A part the user asked for stays.
    var asked = noNettle
    asked[2].onRequest = true
    #expect(HomebrewTools.freedWith("actionlint", in: asked) == ["shellcheck"])
    // A pinned part stays too: brew would skip it with a success exit.
    var pinned = noNettle
    pinned[1].pinned = true
    #expect(HomebrewTools.freedWith("actionlint", in: pinned).isEmpty)
}

@Test func uninstallGivesBrewExactlyTheNamesAndNoForce() async throws {
    let tools = try HomebrewTools.parse(info)
    let brew = ScriptedToolsBrew(tools: tools)
    let control = HomebrewTools(brew: brew, prefix: "/opt/homebrew")
    #expect(await control.uninstall(["actionlint", "shellcheck"]) == .done)
    // `--force` so every installed version goes, not only the linked one.
    #expect(brew.calls == [["uninstall", "--formula", "--force", "actionlint", "shellcheck"]])
    for call in brew.calls {
        #expect(!call.contains { ["--zap", "--ignore-dependencies", "--cask"].contains($0) })
    }
    #expect(await control.reinstall(["actionlint"]) == .done)
    #expect(brew.calls.last == ["install", "--formula", "actionlint"])
}

@Test func brewsRefusalIsPassedOnAndNothingGoes() async throws {
    let brew = ScriptedToolsBrew(tools: try HomebrewTools.parse(info))
    let control = HomebrewTools(brew: brew, prefix: "/opt/homebrew")
    guard case .failed(let said) = await control.uninstall(["gmp"]) else {
        Issue.record("gmp is needed by others")
        return
    }
    #expect(said.contains("Refusing to uninstall"))
    #expect(brew.installed.contains("gmp"))
}

@Test func onlyFormulaNamesReachBrew() async {
    for good in ["ripgrep", "postgresql@16", "c++filt", "someone/tap/yardmaster", "python@3.13"] {
        #expect(HomebrewTools.isName(good), "\(good)")
    }
    for bad in ["--force", "-f", "", "../x", "a b", "a;rm", "a/b/c/d", "$(x)"] {
        #expect(!HomebrewTools.isName(bad), "\(bad)")
    }
    let brew = ScriptedToolsBrew(tools: [])
    let control = HomebrewTools(brew: brew, prefix: "/opt/homebrew")
    #expect(await control.uninstall(["--ignore-dependencies"]) != .done)
    #expect(brew.calls.isEmpty)
}

@Test func brewRunsWithoutAutoremove() {
    let env = HomebrewTools.environment(Homebrew(brew: URL(fileURLWithPath: "/opt/homebrew/bin/brew")), base: ["PATH": "/usr/bin"])
    #expect(env["HOMEBREW_NO_AUTOREMOVE"] == "1")
    #expect(env["HOMEBREW_NO_AUTO_UPDATE"] == "1")
    #expect(env["SUDO_ASKPASS"] == nil)
}

/// The probe reads a temp keg, never Homebrew's: size, and the newest access time among commands only.
@Test func theProbeReadsSizeAndLastRunOfCommands() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("tools-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let bin = root.appendingPathComponent("Cellar/tool/1.0/bin")
    let lib = root.appendingPathComponent("Cellar/tool/1.0/lib")
    try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: lib, withIntermediateDirectories: true)
    try Data(repeating: 1, count: 10_000).write(to: bin.appendingPathComponent("tool"))
    try Data(repeating: 1, count: 10_000).write(to: lib.appendingPathComponent("libtool.dylib"))
    let old = Date(timeIntervalSince1970: 1_700_000_000), newer = Date(timeIntervalSince1970: 1_750_000_000)
    func setAccess(_ url: URL, _ d: Date) {
        var times = [
            timespec(tv_sec: Int(d.timeIntervalSince1970), tv_nsec: 0), timespec(tv_sec: Int(old.timeIntervalSince1970), tv_nsec: 0),
        ]
        _ = utimensat(AT_FDCWD, url.path, &times, 0)
    }
    setAccess(bin.appendingPathComponent("tool"), old)
    setAccess(lib.appendingPathComponent("libtool.dylib"), newer)
    let tool = BrewTool(name: "tool", desc: "", version: "1.0", onRequest: true)
    let (bytes, lastRun) = HomebrewTools.diskProbe(tool, root.path)
    #expect((bytes ?? 0) >= 20_000)
    #expect(lastRun == old)
    let none = HomebrewTools.diskProbe(BrewTool(name: "lib", desc: "", version: "1.0", onRequest: true), root.path)
    #expect(none.lastRun == nil)
}
