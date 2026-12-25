import Foundation
import Testing

@testable import CleanKit

private let rule = Rule.make(
    "id = \"clmfm.macos-installers\"\nkind = \"provider\"\nprovider = \"macos-installers\"\ncost = \"redownload\"\ntier = \"review\"\n")

private func installer(_ t: Tree, _ name: String, platform: String, id: String = "com.apple.InstallAssistant") {
    let info: [String: Any] = ["CFBundleIdentifier": id, "DTPlatformVersion": platform]
    let data = try! PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
    t.dir("Applications/\(name).app/Contents")
    FileManager.default.createFile(atPath: t.root + "/Applications/\(name).app/Contents/Info.plist", contents: data)
}

private func checks(signed: Bool = true, running: Set<String> = [], major: Int? = 27) -> Providers.InstallerChecks {
    Providers.InstallerChecks(
        runningMajor: { major }, appleSigned: { _ in signed }, running: { app in running.contains((app as NSString).lastPathComponent) })
}

private func found(_ t: Tree, _ c: Providers.InstallerChecks) -> [String] {
    Providers.macInstallers(rule, home: t.root, isolated: true, checks: c).map { ($0.path as NSString).lastPathComponent }.sorted()
}

@Test func anOlderAppleInstallerIsOfferedForReview() {
    let t = Tree()
    installer(t, "Install macOS Sonoma", platform: "14.6")
    let c = Providers.macInstallers(rule, home: t.root, isolated: true, checks: checks())
    #expect(c.map(\.path) == [t.root + "/Applications/Install macOS Sonoma.app"])
    #expect(c.first?.verdict?.tier == .review, "never one-click")
}

@Test func anInstallerForANewerOrTheSameMacOSStays() {
    let t = Tree()
    installer(t, "Install macOS Future", platform: "28.0")
    installer(t, "Install macOS Current", platform: "27.1")
    #expect(found(t, checks()).isEmpty)
}

@Test func anInstallerThatIsOpenUnsignedOrNotApplesStays() {
    let t = Tree()
    installer(t, "Install macOS Ventura", platform: "13.0")
    installer(t, "Install macOS Fake", platform: "13.0", id: "com.example.fake")
    installer(t, "Install macOS Broken", platform: "")
    #expect(found(t, checks(signed: false)).isEmpty)
    #expect(found(t, checks(running: ["Install macOS Ventura.app"])).isEmpty)
    #expect(found(t, checks()) == ["Install macOS Ventura.app"], "a foreign bundle id or no version is never offered")
    #expect(found(t, checks(major: nil)).isEmpty, "no running version, nothing offered")
}

@Test func theInstallerCheckBeatsThePlainPathRuleForTheSamePath() {
    let path = "/Applications/Install macOS Sonoma.app"
    let plain = Rule.make(
        "id = \"junk.macos-installers\"\nkind = \"path\"\npaths = [\"/Applications/Install macOS*.app\"]\ncost = \"redownload\"\n")
    let kept = Scanner.dedupe([
        Scanner.Candidate(path: path, rule: plain, fromEach: false), Scanner.Candidate(path: path, rule: rule, fromEach: false),
    ])
    #expect(kept.map(\.rule.id) == ["clmfm.macos-installers"])
    let reasons = KeepSafe.check(kept, home: "/Users/x").first?.verdict?.reasons ?? []
    #expect(!reasons.contains { $0.contains("never touches") }, "Details offers it, so it must not say Clean never touches it")
}

@Test func aCopyWithParenthesesIsCheckedForItsOwnPathOnly() {
    let t = Tree()
    installer(t, "Install macOS Sonoma (1)", platform: "14.6")
    installer(t, "Install macOSX Old", platform: "10.0")
    #expect(found(t, checks()) == ["Install macOS Sonoma (1).app"], "the name needs the space after macOS")
    let app = t.root + "/Applications/Install macOS Sonoma (1).app"
    let pattern = Providers.pgrepPattern(app)
    let regex = try! NSRegularExpression(pattern: pattern)
    let hit = { (s: String) in regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    #expect(hit(app + "/Contents/MacOS/InstallAssistant"))
    #expect(!hit(t.root + "/Applications/Install macOS Sonoma 1.app/Contents/MacOS/InstallAssistant"), "( ) match themselves")
    nonisolated(unsafe) var asked: [String] = []
    let live = Providers.InstallerChecks.live(
        CommandRunner { argv, _ in
            asked = argv; return CommandResult(status: 1, output: "")
        })
    #expect(!live.running(app))
    #expect(asked == ["/usr/bin/pgrep", "-f", pattern])
}
