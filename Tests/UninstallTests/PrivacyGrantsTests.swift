import CleanKit
import Foundation
import Testing

@testable import Uninstall

/// Every command the grants would run, never run.
private final class Calls: @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [[String]] = []
    var all: [[String]] { lock.withLock { seen } }
    /// Resets are recorded; `list -b` answers `held` (0: it holds some, 1: none, 64: no such command).
    func runner(status: Int32 = 0, held: Int32 = 0) -> CommandRunner {
        CommandRunner { argv, _ in
            if argv.dropFirst().first == "list" { return CommandResult(status: held, output: held == 0 ? "granted:\nCamera\n" : "") }
            self.lock.withLock { self.seen.append(argv) }
            return CommandResult(status: status, output: "")
        }
    }
}

private func app(_ id: String, _ path: String = "/Applications/Ant.app") -> InstalledApp {
    InstalledApp(bundleID: id, name: "Ant", path: path, version: "1", bytes: 1, cask: nil)
}

@Test func resettingRunsTccutilForAllOfTheAppsPermissions() {
    let calls = Calls()
    let grants = PrivacyGrants(runner: calls.runner(), registered: { _ in ["/Applications/Ant.app"] }, own: "dev.lightmac")
    #expect(grants.reset(app("x.ant")) == .reset)
    #expect(calls.all == [["/usr/bin/tccutil", "reset", "All", "x.ant"]])
}

@Test func aFailedResetSaysSo() {
    let grants = PrivacyGrants(runner: Calls().runner(status: 64), registered: { _ in [] }, own: nil)
    #expect(grants.reset(app("x.ant")) == .failed)
}

@Test func appleLightMacOddIDsAndTrashedAppsAreNeverReset() {
    let calls = Calls()
    let grants = PrivacyGrants(runner: calls.runner(), registered: { _ in [] }, own: "dev.lightmac")
    for id in ["com.apple.Safari", "dev.LightMac", "-h", "", "a b", "x;y"] {
        #expect(grants.reset(app(id)) != .reset, "\(id)")
    }
    #expect(grants.reset(app("x.ant", NSHomeDirectory() + "/.Trash/Ant.app")) == .kept("the app is in the Trash already"))
    #expect(calls.all.isEmpty)
}

/// tccutil cannot tell copies apart: a second copy that stays keeps every permission.
@Test func anotherCopyThatStaysKeepsThePermissions() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("privacy-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: root) }
    let target = root + "/Applications/Ant.app", other = root + "/Other/Ant.app", trashed = root + "/.Trash/Ant.app"
    let otherVolume = root + "/Volumes/X/.Trashes/501/Ant.app"
    for p in [target, other, trashed, otherVolume] { try FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true) }
    let calls = Calls()

    let both = PrivacyGrants(runner: calls.runner(), registered: { _ in [target, other] }, own: nil)
    #expect(both.reset(app("x.ant", target)) == .kept(PrivacyGrants.anotherCopy))

    // Itself under another spelling, a copy in the Trash, one in another volume's Trash and one that is gone do not hold.
    let alone = PrivacyGrants(
        runner: calls.runner(), registered: { _ in [target + "/", trashed, otherVolume, root + "/Gone/Ant.app"] }, own: nil)
    #expect(alone.reset(app("x.ant", target)) == .reset)
    #expect(calls.all.count == 1)
}

/// The move refuses an open app: its permissions stay with it.
@Test func anOpenAppKeepsItsPermissions() {
    let calls = Calls()
    let grants = PrivacyGrants(
        runner: calls.runner(), registered: { _ in [] }, running: { ["/sbin/launchd", "/Applications/Ant.app/Contents/MacOS/Ant"] },
        own: nil)
    // The refusal itself says so, so the question never promises a reset for an open app.
    #expect(grants.refusal(app("x.ant")) == PrivacyGrants.running)
    #expect(grants.reset(app("x.ant")) == .kept(PrivacyGrants.running))
    // A process of an app whose name only starts the same does not hold.
    let other = PrivacyGrants(
        runner: calls.runner(), registered: { _ in [] }, running: { ["/Applications/Ant.app2/Contents/MacOS/Ant"] }, own: nil)
    #expect(other.reset(app("x.ant")) == .reset)
    #expect(calls.all.count == 1)
}

/// Nothing to remove: the question does not promise it and tccutil is not asked to reset.
@Test func anAppWithNoPermissionsIsLeftAlone() {
    let calls = Calls()
    let none = PrivacyGrants(runner: calls.runner(held: 1), registered: { _ in [] }, own: nil)
    #expect(none.refusal(app("x.ant")) == PrivacyGrants.nothingHeld)
    #expect(none.reset(app("x.ant")) == .kept(PrivacyGrants.nothingHeld))
    // A macOS without `tccutil list` cannot say: the reset is still tried.
    let older = PrivacyGrants(runner: calls.runner(held: 64), registered: { _ in [] }, own: nil)
    #expect(older.reset(app("x.ant")) == .reset)
    #expect(calls.all.count == 1)
}

/// The question asks `list` with a short leash: it may run once per ticked app, on the way to a click.
@Test func listingPermissionsUsesTwoSecondsOnly() {
    let seen = PrivacyCalls()
    let grants = PrivacyGrants(
        runner: CommandRunner { argv, timeout in
            seen.add(argv + ["\(timeout)"])
            return CommandResult(status: 0, output: "granted:\nCamera\n")
        }, registered: { _ in [] }, own: nil)
    #expect(grants.refusal(app("x.ant")) == nil)
    #expect(seen.all == [["/usr/bin/tccutil", "list", "-b", "x.ant", "2.0"]])
}

/// A reset that never answers is not a failure that is known: the words say it may not have happened.
@Test func aResetThatTimesOutIsNotSaidToHaveFailed() {
    let grants = PrivacyGrants(
        runner: CommandRunner { argv, _ in
            argv.dropFirst().first == "list" ? CommandResult(status: 0, output: "granted:\nCamera\n") : nil
        }, registered: { _ in [] }, own: nil)
    #expect(grants.reset(app("x.ant")) == .timedOut)
    let words = UninstallWords.permissionsAfter(app: "Ant", reset: false, failed: false, appWent: true, timedOut: true)
    #expect(words?.contains("may not have been removed") == true)
    #expect(words?.contains("couldn't be removed") == false)
}

private final class PrivacyCalls: @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [[String]] = []
    var all: [[String]] { lock.withLock { seen } }
    func add(_ argv: [String]) { lock.withLock { seen.append(argv) } }
}
