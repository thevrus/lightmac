import Foundation
import Testing

@testable import CleanKit

/// `Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions` in a temp folder, with `Current`
/// pointing at `current` and each version aged in days.
private func chrome(_ t: Tree, current: String, ages: [String: Double]) -> (versions: String, rule: Rule) {
    let versions = "Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions"
    for (v, days) in ages {
        t.file("\(versions)/\(v)/Resources/blob")
        t.age("\(versions)/\(v)", days: days)
    }
    try! FileManager.default.createSymbolicLink(atPath: t.root + "/\(versions)/Current", withDestinationPath: current)
    let rule = Rule.make(
        """
        id = "browser.chrome-old-versions"
        kind = "provider"
        provider = "versions"
        cost = "none"
        params.path = "\(t.root)/\(versions)"
        params.pattern = "[0-9]*"
        params.active = ["\(t.root)/\(versions)/Current"]
        params.keep = 1
        running_apps = ["Google Chrome"]
        """)
    return (t.root + "/" + versions, rule)
}

private final class Asked: @unchecked Sendable {
    private let lock = NSLock()
    private var log: [[String]] = []
    func add(_ argv: [String]) { lock.withLock { log.append(argv) } }
    var all: [[String]] { lock.withLock { log } }
}

/// `pgrep -x` answers 1 (no such process) unless `running` names it, and records what it was asked.
private func pgrep(running: Set<String> = [], asked: Asked? = nil) -> CommandRunner {
    CommandRunner { argv, _ in
        asked?.add(argv)
        return CommandResult(status: running.contains(argv.last ?? "") ? 0 : 1, output: "")
    }
}

private func old(_ t: Tree, _ rule: Rule, runner: CommandRunner = pgrep()) -> [String] {
    Providers.versions(rule, config: config([], runner: runner), home: t.root, isolated: false).map {
        ($0.path as NSString).lastPathComponent
    }
    .sorted()
}

@Test func anOlderChromeFrameworkVersionGoesEvenWhenItIsTheOnlyOther() {
    let t = Tree()
    let (_, rule) = chrome(t, current: "158.0.8127.89", ages: ["158.0.8127.38": 20, "158.0.8127.89": 5])
    #expect(old(t, rule) == ["158.0.8127.38"], "keep is not spent on a version older than Current")
}

@Test func aNewerStagedChromeVersionStays() {
    let t = Tree()
    let (_, rule) = chrome(
        t, current: "158.0.8127.89", ages: ["157.0.1.1": 40, "158.0.8127.38": 20, "158.0.8127.89": 5, "159.0.1.2": 1])
    #expect(old(t, rule) == ["157.0.1.1", "158.0.8127.38"], "the staged 159 and Current stay")
}

@Test func aVersionFolderOutsideAnAppStillKeepsTheNewestOther() {
    let t = Tree()
    for v in ["1.0", "2.0", "3.0"] { t.file("v/\(v)/bin") }
    t.age("v/1.0", days: 30); t.age("v/2.0", days: 20); t.age("v/3.0", days: 1)
    try! FileManager.default.createSymbolicLink(atPath: t.root + "/v/Current", withDestinationPath: "3.0")
    let rule = Rule.make(
        "id = \"x\"\nkind = \"provider\"\nprovider = \"versions\"\ncost = \"none\"\nparams.path = \"\(t.root)/v\"\n"
            + "params.pattern = \"[0-9]*\"\nparams.active = [\"\(t.root)/v/Current\"]\nparams.keep = 1\n")
    #expect(old(t, rule) == ["1.0"], "poo's keep = 1 is unchanged elsewhere")
}

@Test func anOldChromeVersionInApplicationsIsNotHeldAsOutsideHome() {
    let rule = Rule.make("id = \"browser.chrome-old-versions\"\nkind = \"provider\"\nprovider = \"versions\"\ncost = \"none\"\n")
    let path = "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/158.0.8127.38"
    var proved = Verdict(reasons: ["older than the version in use, 158.0.8127.89"])
    proved.olderThanInUse = true
    let older = Scanner.Candidate(path: path, rule: rule, fromEach: false, verdict: proved)
    #expect(KeepSafe.check([older], home: "/Users/x").first?.verdict?.floor == nil)
    let staged = Scanner.Candidate(
        path: path, rule: rule, fromEach: false, verdict: Verdict(reasons: ["older than the version in use, said in words only"]))
    #expect(KeepSafe.check([staged], home: "/Users/x").first?.verdict?.floor == .review, "anything else there stays review")
}

@Test func aChromeAnotherUserRunsKeepsItsOldVersions() {
    let t = Tree()
    let (_, rule) = chrome(t, current: "158.0.8127.89", ages: ["158.0.8127.38": 20, "158.0.8127.89": 5])
    let asked = Asked()
    #expect(old(t, rule, runner: pgrep(running: ["Google Chrome"], asked: asked)).isEmpty)
    #expect(asked.all == [["/usr/bin/pgrep", "-x", "Google Chrome"]], "every user's processes, by exact name")
    #expect(old(t, rule, runner: .none).isEmpty, "no answer counts as running")
}
