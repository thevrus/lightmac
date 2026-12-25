// Force Quit on Status's table, and its rows: who may be ended, what the question says, how loose processes group.
// Against fakes, except one test that ends a `/bin/sleep` it started itself. Nothing else real is ended.
import CleanKit
import Darwin
import Foundation
import Testing

@testable import ClmApp

private let me = getuid()
private let own = "/Applications/LightMac.app"

private func refusal(_ pid: Int32, owner: uid_t?, _ name: String, _ path: String? = nil) -> ProcessEnding.Refusal? {
    ProcessEnding.refusal(pid: pid, owner: owner, name: name, path: path, me: me, ownPid: 4242, ownBundle: own)
}

@Test func onlyThePersonsOwnOrdinaryProcessesMayBeEnded() {
    #expect(refusal(900, owner: me, "node", "/opt/homebrew/bin/node") == nil)
    #expect(refusal(900, owner: 0, "jumpcloud-agent", "/opt/jc/bin/jumpcloud-agent") == .system, "run by root")
    #expect(refusal(900, owner: me + 1, "node", "/usr/local/bin/node") == .system, "another user's")
    #expect(refusal(900, owner: nil, "node") == .system, "owner unknown: refused, not guessed")
    #expect(refusal(1, owner: me, "launchd", "/sbin/launchd") == .system)
    #expect(refusal(0, owner: me, "kernel_task") == .system)
    #expect(refusal(-1, owner: me, "x") == .system)
    #expect(refusal(4242, owner: me, "anything") == .lightMac, "LightMac itself")
    #expect(refusal(901, owner: me, "Helper", own + "/Contents/MacOS/Helper") == .lightMac, "inside LightMac's bundle")
    for name in ["Finder", "Dock", "loginwindow", "WindowServer", "SystemUIServer"] {
        #expect(refusal(902, owner: me, name) == .system, "\(name), by name even when it runs as the person")
        #expect(refusal(902, owner: me, "x", "/System/Library/CoreServices/\(name)") == .system, "\(name), by its file")
    }
}

private func row(_ name: String, bundle: String?, pids: [Int32], path: String? = nil, gb: Double = 0) -> ActivityApp {
    ActivityApp(name: name, bundle: bundle, pids: pids, cpu: 1, memoryBytes: UInt64(gb * 1_073_741_824), energy: 1, path: path)
}

@MainActor private func model(open: Set<String> = [], owners: [Int32: uid_t] = [:], ended: Locked<[Int32]> = Locked([]))
    -> ActivityModel
{
    var services = Services.fakes
    services.quitter = .fake(open: open, owners: owners, ended: ended)
    return ActivityModel(services: services, ownBundle: own)
}

@MainActor @Test func forceQuitIsOfferedForAppsAndOwnProcessesButNeverMacOSOrLightMac() {
    let m = model(open: ["/Applications/Slack.app"], owners: [503: 0])
    #expect(m.forceQuitPlan(row("Slack", bundle: "/Applications/Slack.app", pids: [500, 501])) == .app(bundle: "/Applications/Slack.app"))
    // Xcode's command line tools while Xcode itself is closed: not an app macOS can ask, so its own processes end.
    let tools = row("Xcode", bundle: "/Applications/Xcode.app", pids: [502, 503])
    #expect(m.forceQuitPlan(tools) == .processes([502]), "the root-owned one is left alone")
    #expect(m.forceQuitPlan(row("node", bundle: nil, pids: [510, 511], path: "/opt/homebrew/bin/node")) == .processes([510, 511]))
    #expect(m.forceQuitPlan(row("jumpcloud-agent", bundle: nil, pids: [503], path: "/opt/jc/bin/a")) == .refused(ForceQuitWords.notYours))
    #expect(
        m.forceQuitPlan(row("WindowServer", bundle: nil, pids: [520], path: "/System/Library/CoreServices/WindowServer"))
            == .refused(ForceQuitWords.partOfMacOS))
    #expect(
        m.forceQuitPlan(row("Finder", bundle: "/System/Library/CoreServices/Finder.app", pids: [521]))
            == .refused(ForceQuitWords.partOfMacOS))
    #expect(m.forceQuitPlan(row("LightMac", bundle: own, pids: [522])) == .refused(ForceQuitWords.isLightMac))
    #expect(m.forceQuitPlan(row("launchd", bundle: nil, pids: [1], path: "/sbin/launchd")) == .refused(ForceQuitWords.partOfMacOS))
    #expect(m.forceQuitPlan(row("init", bundle: nil, pids: [1], path: "/opt/init")) == .refused(ForceQuitWords.notYours), "pid 1")
    let group = StatusRows.make([row("cfprefsd", bundle: nil, pids: [530], path: "/usr/sbin/cfprefsd")])
    #expect(m.forceQuitPlan(group[0]) == .refused(ForceQuitWords.partOfMacOS), "the macOS row never gets Force Quit")
}

@MainActor @Test func forceQuitAsksFirstThenEndsOnlyTheAllowedProcesses() async throws {
    let ended = Locked<[Int32]>([])
    let m = model(owners: [503: 0], ended: ended)
    let tools = row("Xcode", bundle: "/Applications/Xcode.app", pids: [502, 503])
    m.askToForceQuit(row("WindowServer", bundle: nil, pids: [520], path: "/System/Library/CoreServices/WindowServer"))
    #expect(m.forceQuitting == nil, "nothing to ask about")
    m.askToForceQuit(tools)
    #expect(m.forceQuitting == tools)
    #expect(ended.get.isEmpty, "only asked so far")
    #expect(m.forceQuit(tools))
    #expect(m.forceQuitting == nil)
    for _ in 0..<50 where ended.get.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
    #expect(ended.get == [502])
    #expect(m.forceQuitFailure == nil)
}

@Test func theQuestionSaysWhatIsLostInPlainWords() {
    #expect(ForceQuitWords.title("Xcode") == "Force Quit Xcode?")
    #expect(ForceQuitWords.message(.app(bundle: "/Applications/Xcode.app")) == "It closes at once, without asking. Unsaved work is lost.")
    #expect(ForceQuitWords.message(.processes([5])) == "It closes at once, without asking. Unsaved work is lost.")
    #expect(
        ForceQuitWords.message(.processes([5, 6, 7])) == "3 processes end at once, without asking. Anything not saved in them is lost.")
    for words in [
        ForceQuitWords.message(.processes([5, 6])), ForceQuitWords.notYours, ForceQuitWords.partOfMacOS, ForceQuitWords.failed("node"),
    ] {
        for jargon in ["SIG", "PID", "pid", "kill", "root", "uid"] { #expect(!words.contains(jargon), "\(words) says \(jargon)") }
    }
}

@Test func endsAProcessItStartedAndLeavesOneWhoseFileChanged() async throws {
    func sleeper() throws -> Process {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sleep")
        p.arguments = ["60"]
        try p.run()
        return p
    }
    let first = try sleeper()
    let pid = first.processIdentifier
    #expect(ProcessEnding.owner(of: pid) == getuid())
    let path = try #require(ProcessEnding.path(of: pid))
    let left = await ProcessEnding.end([(pid: pid, path: path)], grace: .seconds(2))
    first.waitUntilExit()
    #expect(left.isEmpty)
    #expect(!first.isRunning)

    // The table read another file for this number: a new process may have it now, so it is left running.
    let second = try sleeper()
    defer { second.terminate() }
    let kept = await ProcessEnding.end([(pid: second.processIdentifier, path: "/opt/other/thing")], grace: .milliseconds(100))
    #expect(kept == [second.processIdentifier])
    #expect(second.isRunning)
}

// MARK: Rows

@Test func macOSLooseProcessesFoldIntoOneRowAndOthersKeepTheirOwn() {
    let apps = [
        row("Google Chrome", bundle: "/Applications/Google Chrome.app", pids: [10, 11], gb: 4),
        row(
            "WindowServer", bundle: nil, pids: [20], path: "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer",
            gb: 1),
        row("cfprefsd", bundle: nil, pids: [30, 31], path: "/usr/sbin/cfprefsd", gb: 0.5),
        row("node", bundle: nil, pids: [40, 41, 42], path: "/opt/homebrew/bin/node", gb: 2),
        row(
            "MTLCompilerService", bundle: nil, pids: [50], path: "/System/Library/Frameworks/Metal.framework/Versions/A/XPCServices/x",
            gb: 0.25),
        row("jumpcloud-agent", bundle: nil, pids: [60], path: "/opt/jc/bin/jumpcloud-agent", gb: 0.1),
        row("kernel_task", bundle: nil, pids: [0], gb: 3),
    ]
    let rows = StatusRows.make(apps)
    #expect(rows.map(\.name) == ["Google Chrome", "WindowServer", "macOS", "node", "jumpcloud-agent", "kernel_task"])
    let macOS = rows.first { $0.isMacOSGroup }
    #expect(macOS?.pids == [30, 31, 50])
    #expect(macOS?.memoryBytes == UInt64(0.75 * 1_073_741_824))
    #expect(macOS?.cpu == 2)
    #expect(macOS?.energy == 2)
    #expect(macOS?.isMacOS == true)
    #expect(StatusRows.make(apps.filter { $0.bundle != nil }).allSatisfy { !$0.isMacOSGroup }, "no macOS row with nothing in it")
}

@Test func partOfMacOSIsDecidedByWhereItRunsFromNotByLackingAnApp() {
    #expect(row("node", bundle: nil, pids: [40], path: "/opt/homebrew/bin/node").isMacOS == false)
    #expect(row("jumpcloud-agent", bundle: nil, pids: [60], path: "/opt/jc/bin/jumpcloud-agent").isMacOS == false)
    #expect(row("mystery", bundle: nil, pids: [70]).isMacOS == false, "nothing known: no claim")
    #expect(row("coreaudiod", bundle: nil, pids: [80], path: "/usr/sbin/coreaudiod").isMacOS)
    #expect(row("MTLCompilerService", bundle: nil, pids: [81], path: "/System/Library/Frameworks/Metal.framework/x").isMacOS)
    #expect(row("sleep", bundle: nil, pids: [82], path: "/bin/sleep").isMacOS)
    #expect(row("WindowServer", bundle: nil, pids: [83]).isMacOS, "no path to check: a name macOS ships")
    #expect(row("WindowServer", bundle: nil, pids: [84], path: "/tmp/WindowServer").isMacOS == false, "a look-alike")
    #expect(row("kernel_task", bundle: nil, pids: [0]).isMacOS)
}
