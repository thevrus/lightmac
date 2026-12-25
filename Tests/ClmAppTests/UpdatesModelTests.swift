// Apps > Updates against a pretend engine. Nothing here touches Homebrew, the network or an app.
import BrewKit
import Foundation
import Testing

@testable import CleanKit
@testable import ClmApp

/// Waits where a test tells it to, so Stop can be pressed in the middle of an update.
private actor Hold {
    private var open = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func wait() async { if !open { await withCheckedContinuation { waiters.append($0) } } }
    func release() {
        open = true
        for w in waiters { w.resume() }
        waiters = []
    }
}

@MainActor private func model(_ control: UpdateControl) async -> UpdatesModel {
    let m = UpdatesModel(services: .fakes(updates: control))
    await m.load()
    return m
}

@MainActor @Test func updatesListsWhatIsBehindAndUpdatesNothingByItself() async {
    let m = await model(.fake())
    #expect(m.title == "2 updates" && m.subtitle == "2 up to date, 3 not checked")
    #expect(m.buttonTitle == "Update 2 Apps")
    #expect(m.status.isEmpty && !m.running)
    #expect(m.unchecked.map(\.title) == ["Updated by the App Store or Setapp", "Not available to update here"])
    #expect(m.unchecked.first?.names == "Xcode, Keynote")
}

@MainActor @Test func neverSaysAllUpToDateWhenSomethingWasNotChecked() async {
    let current = [AppUpdateReport.Current(app: "A", bundleID: "a", path: "/A.app", installed: "1")]
    #expect(await model(.fake(AppUpdateReport(upToDate: current))).title == "All apps are up to date")
    let unchecked = AppUpdateReport(upToDate: current, unchecked: [.init(app: "B", path: "/B.app", reason: .notInCatalog)])
    #expect(await model(.fake(unchecked)).title == "No updates found")
    #expect(await model(.fake(AppUpdateReport(upToDate: current, problems: ["No network"]))).title == "No updates found")
}

@MainActor @Test func anOpenAppIsANormalStateAndUpdateAllLeavesIt() async {
    let mac = FakeApps(open: ["/Applications/Obsidian.app"])
    let m = await model(.fake(mac: mac))
    let obsidian = m.updates[1]
    #expect(m.line(obsidian) == "Open now" && m.buttonTitle(obsidian) == "Quit and Update")
    #expect(m.openLine?.contains("Obsidian") == true && m.buttonTitle == "Update 1 App")
    await m.updateAll()
    #expect(m.queue == ["ghostty"] && m.status["ghostty"] == .done(nil) && m.status["obsidian"] == nil, "no red, no failure")
    #expect(m.pending.map(\.token) == ["obsidian"] && m.canUpdate && !m.canUpdateAll)
    // Quit by the person: the row turns back into a plain Update.
    _ = mac.quit("/Applications/Obsidian.app")
    m.refreshOpen()
    #expect(m.line(obsidian) == nil && m.buttonTitle(obsidian) == "Update" && m.openLine == nil && m.canUpdateAll)
}

@MainActor @Test func quitAndUpdateQuitsUpdatesAndOpensItAgain() async {
    let mac = FakeApps(open: ["/Applications/Obsidian.app"])
    let m = await model(.fake(mac: mac))
    await m.quitAndUpdate(m.updates[1])
    #expect(m.status["obsidian"] == .done(nil) && mac.reopened == ["/Applications/Obsidian.app"])
}

@MainActor @Test func anAppThatWillNotQuitIsLeftOpenAndSaysSo() async {
    let mac = FakeApps(open: ["/Applications/Obsidian.app"], stubborn: ["/Applications/Obsidian.app"])
    let m = await model(.fake(mac: mac))
    let obsidian = m.updates[1]
    await m.quitAndUpdate(obsidian)
    #expect(m.status["obsidian"] == nil && m.queue.isEmpty && mac.reopened.isEmpty, "nothing ran")
    #expect(m.line(obsidian) != nil && m.line(obsidian) != "Open now", "a note of its own, not the plain open one")
    // Quit by hand: back to Update, and the note is gone.
    mac.unstick("/Applications/Obsidian.app")
    _ = mac.quit("/Applications/Obsidian.app")
    m.refreshOpen()
    #expect(m.line(obsidian) == nil && m.buttonTitle(obsidian) == "Update")
}

/// The fake's Homebrew with a chosen end: fails, or waits for Stop.
@MainActor private func quitting(
    _ mac: FakeApps, update: @escaping @Sendable ([AppUpdate], @escaping @Sendable (InstallEvent) -> Void) async throws -> Void
) -> UpdateControl {
    var control = UpdateControl.fake(mac: mac)
    control.update = update
    return control
}

@MainActor @Test func anAppLightMacQuitIsOpenedAgainWhenTheUpdateFailsOrIsStopped() async {
    let path = "/Applications/Obsidian.app"
    let failing = FakeApps(open: [path])
    let m = await model(
        quitting(failing) { updates, events in
            events(.started(token: updates[0].token))
            events(.finished(token: updates[0].token, ok: false, message: "Could not update."))
        })
    await m.quitAndUpdate(m.updates[1])
    #expect(m.status["obsidian"] == .failed("Could not update.") && failing.reopened == [path])

    let hold = Hold()
    let stopped = FakeApps(open: [path])
    let s = await model(
        quitting(stopped) { updates, events in
            events(.started(token: updates[0].token))
            await hold.wait()
            try Task.checkCancellation()
        })
    let run = Task { await s.quitAndUpdate(s.updates[1]) }
    await until { s.running }
    #expect(s.busy && !s.canUpdateAll, "the Store and Update All wait")
    s.stop()
    await hold.release()
    await run.value
    #expect(stopped.reopened == [path] && !s.busy)
}

@MainActor @Test func nothingElseStartsWhileAnAppIsBeingQuit() async {
    let hold = Hold()
    let mac = FakeApps(open: ["/Applications/Obsidian.app"])
    var control = UpdateControl.fake(mac: mac)
    control.quit = { path in
        await hold.wait()
        return mac.quit(path)
    }
    let m = await model(control)
    let run = Task { await m.quitAndUpdate(m.updates[1]) }
    await until { m.busy }
    await m.updateAll()
    #expect(m.queue == ["obsidian"] && m.status == ["obsidian": .waiting], "Update All waits for the quit")
    await hold.release()
    await run.value
    #expect(m.queue == ["obsidian"])
}

@MainActor @Test func anAppOpenThroughALinkIsSeenAsOpen() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clm-link-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir.appendingPathComponent("Real/Obsidian.app"), withIntermediateDirectories: true)
    let link = dir.appendingPathComponent("Obsidian.app")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: dir.appendingPathComponent("Real/Obsidian.app"))
    var report = AppUpdateReport.sample
    report.updates[1].path = link.path
    let m = await model(.fake(report, mac: FakeApps(open: [link.resolvingSymlinksInPath().path])))
    #expect(m.isOpen(m.updates[1]) && m.line(m.updates[1]) == "Open now")
}

@MainActor @Test func onlyTheOpenRefusalIsClearedOtherFailuresStay() async {
    let mac = FakeApps()
    var control = UpdateControl.fake(mac: mac)
    control.update = { updates, events in
        for u in updates {
            events(.started(token: u.token))
            events(.finished(token: u.token, ok: false, message: "Download failed."))
        }
    }
    let m = await model(control)
    await m.update([m.updates[1]])
    mac.launch("/Applications/Obsidian.app")
    m.refreshOpen()
    #expect(m.status["obsidian"] == .failed("Download failed."))
}

@MainActor @Test func anAppThatQuitsLateIsJustUpdatableAgain() async {
    let mac = FakeApps(open: ["/Applications/Obsidian.app"], stubborn: ["/Applications/Obsidian.app"])
    let m = await model(.fake(mac: mac))
    await m.quitAndUpdate(m.updates[1])
    mac.unstick("/Applications/Obsidian.app")
    _ = mac.quit("/Applications/Obsidian.app")
    m.refreshOpen()
    #expect(m.line(m.updates[1]) == nil && m.queue.isEmpty && m.status["obsidian"] == nil, "nothing starts by itself")
}

@Test func homebrewsLinesBecomeAFewPlainWords() {
    // As `brew fetch` and `brew upgrade --cask google-chrome` print them.
    let run = [
        "==> Fetching downloads for: google-chrome",
        "==> Downloading https://dl.google.com/chrome/mac/universal/stable/GGRO/googlechrome.dmg",
        "######################################################################## 100.0%",
        "Already downloaded: /Users/me/Library/Caches/Homebrew/downloads/0b1c--googlechrome.dmg",
        "==> Upgrading 1 outdated package:",
        "google-chrome 141.0.7390.66 -> 141.0.7390.108",
        "==> Upgrading google-chrome",
        "==> Backing App 'Google Chrome.app' up to '/opt/homebrew/Caskroom/google-chrome/141.0.7390.66/Google Chrome.app'",
        "==> Removing App '/Applications/Google Chrome.app'",
        "==> Moving App 'Google Chrome.app' to '/Applications/Google Chrome.app'",
        "Warning: some note from the cask",
        "==> Purging files for version 141.0.7390.66 of Cask google-chrome",
        "🍺  google-chrome was successfully upgraded!",
    ]
    let stages = (0...run.count).map { UpdatesModel.stage(Array(run.prefix($0))) }
    #expect(Set(stages) == ["Downloading", "Installing", "Finishing"])
    #expect(stages[1] == "Downloading" && stages[7] == "Installing" && stages[11] == "Installing", "a warning keeps the stage")
    #expect(stages[13] == "Finishing" && !stages.contains { $0.contains("==>") || $0.contains("google-ch") })
}

@MainActor @Test func anInstallingRowRepeatsNoStageWordsAndHomebrewsWordsShowOnlyWhenItFailed() async {
    let hold = Hold()
    var control = UpdateControl.fake()
    control.update = { updates, events in
        let token = updates[0].token
        events(.started(token: token))
        guard token == "obsidian" else {
            events(.output(token: token, line: "==> Moving App 'Ghostty.app' to '/Applications/Ghostty.app'"))
            await hold.wait()
            events(.finished(token: token, ok: true, message: nil))
            return
        }
        events(.output(token: token, line: "==> Fetching obsidian"))
        events(.finished(token: token, ok: false, message: "Could not update."))
    }
    let m = await model(control)
    let run = Task { await m.update([m.updates[0]]) }
    await until { UpdatesModel.stage(m.log[m.updates[0].key] ?? []) == "Installing" }
    // The ring shows the work; the line repeats no stage words, and a download being replaced cannot stop.
    #expect(m.line(m.updates[0]) == m.updates[0].note && !m.canStop(m.updates[0]), "Homebrew must finish now")
    await hold.release()
    await run.value
    await m.update([m.updates[1]])
    #expect(m.status["obsidian"] == .failed("Could not update.") && m.log["obsidian"] == ["==> Fetching obsidian"])
}

@MainActor @Test func anAppPressedDuringARunJoinsItAndCanLeaveBeforeItsTurn() async {
    let hold = Hold()
    var report = AppUpdateReport.sample
    report.updates.append(
        AppUpdate(
            app: "Figma", bundleID: "demo.figma", path: "/Applications/Figma.app", installed: "1", available: "2", source: .homebrew,
            how: .brew, token: "figma"))
    var control = UpdateControl.fake(report)
    control.update = { updates, events in
        for u in updates {
            events(.started(token: u.token))
            if u.token == "ghostty" { await hold.wait() }
            events(.finished(token: u.token, ok: true, message: nil))
        }
    }
    let m = await model(control)
    let run = Task { await m.update([m.updates[0]]) }
    await until { m.status["ghostty"] == .updating(nil) }
    #expect(m.canUpdate && !m.canUpdateAll)
    await m.update([m.updates[1]])
    await m.update([m.updates[2]])
    #expect(m.queue == ["ghostty", "obsidian", "figma"] && m.status["obsidian"] == .waiting)
    #expect(m.footerLine == "Updating 1 of 3" && m.line(m.updates[1]) == "Waiting")
    m.cancel("figma")
    #expect(m.queue == ["ghostty", "obsidian"] && m.status["figma"] == nil)
    await hold.release()
    await run.value
    #expect(m.status == ["ghostty": .done(nil), "obsidian": .done(nil)], "one at a time, in order")
}

@MainActor @Test func theToastNamesOneAppWithItsPictureAndCountsOnlyThisRun() async {
    let m = await model(.fake())
    #expect(m.updatedNotice == nil)
    for app in m.updates {
        await m.update([app])
        #expect(m.updatedNotice?.text == "Updated \(app.app)" && m.updatedNotice?.icon != nil, "one press, one app, whatever ran before")
    }
    let both = await model(.fake())
    await both.updateAll()
    #expect(both.updatedNotice?.text == "Updated 2 apps" && both.updatedNotice?.icon == nil)
}

/// Counts brew runs at the same time.
private actor InFlight {
    private var now = 0
    private(set) var most = 0
    func begin() {
        now += 1
        most = max(most, now)
    }
    func end() { now -= 1 }
}

@MainActor @Test func neverTwoHomebrewRunsAtOnceHoweverManyArePressed() async {
    let flight = InFlight()
    var control = UpdateControl.fake()
    control.update = { updates, events in
        await flight.begin()
        for u in updates { events(.started(token: u.token)) }
        try? await Task.sleep(for: .milliseconds(20))
        for u in updates { events(.finished(token: u.token, ok: true, message: nil)) }
        await flight.end()
    }
    let m = await model(control)
    let run = Task { await m.update([m.updates[0]]) }
    await until { m.running }
    await m.update([m.updates[1]])
    await run.value
    #expect(await flight.most == 1 && m.status == ["ghostty": .done(nil), "obsidian": .done(nil)])
}

@MainActor @Test func pressedAgainAfterItFailedGoesToTheEnd() async {
    let hold = Hold()
    var control = UpdateControl.fake()
    control.update = { updates, events in
        for u in updates {
            events(.started(token: u.token))
            if u.token == "ghostty" {
                events(.finished(token: u.token, ok: false, message: "Could not update."))
                continue
            }
            await hold.wait()
            events(.finished(token: u.token, ok: true, message: nil))
        }
    }
    let m = await model(control)
    let run = Task { await m.updateAll() }
    await until { m.status["obsidian"] == .updating(nil) }
    await m.update([m.updates[0]])
    #expect(m.queue == ["obsidian", "ghostty"], "not ahead of the one running")
    await hold.release()
    await run.value
}

@MainActor @Test func quitAndUpdateDuringARunQuitsOnlyAtItsTurn() async {
    let hold = Hold()
    let mac = FakeApps(open: ["/Applications/Obsidian.app"])
    var control = UpdateControl.fake(mac: mac)
    control.update = { updates, events in
        for u in updates {
            events(.started(token: u.token))
            if u.token == "ghostty" { await hold.wait() }
            events(.finished(token: u.token, ok: true, message: nil))
        }
    }
    let m = await model(control)
    let run = Task { await m.update([m.updates[0]]) }
    await until { m.status["ghostty"] == .updating(nil) }
    await m.quitAndUpdate(m.updates[1])
    #expect(m.status["obsidian"] == .waiting && mac.isOpen("/Applications/Obsidian.app"), "open while Ghostty downloads")

    // Cancelled before its turn: never quit, so nothing to open.
    m.cancel("obsidian")
    #expect(mac.isOpen("/Applications/Obsidian.app") && mac.reopened.isEmpty)
    await m.quitAndUpdate(m.updates[1])
    await hold.release()
    await run.value
    #expect(m.status["obsidian"] == .done(nil) && mac.reopened == ["/Applications/Obsidian.app"])
}

@MainActor @Test func stopWhileItQuitsOpensItAgainAndRunsNothing() async {
    let hold = Hold()
    let mac = FakeApps(open: ["/Applications/Obsidian.app"])
    var control = UpdateControl.fake(mac: mac)
    control.quit = { path in
        await hold.wait()
        return mac.quit(path)
    }
    let m = await model(control)
    let run = Task { await m.quitAndUpdate(m.updates[1]) }
    await until { !m.quitting.isEmpty }
    m.stop()
    await hold.release()
    await run.value
    #expect(m.status["obsidian"] == nil && mac.reopened == ["/Applications/Obsidian.app"] && !m.busy)
}

@MainActor @Test func anAppHomebrewRefusesIsOpenedAgain() async {
    let mac = FakeApps(open: ["/Applications/Obsidian.app"])
    var control = UpdateControl.fake(mac: mac)
    control.update = { updates, events in
        for u in updates { events(.finished(token: u.token, ok: false, message: "Homebrew has no installed app called obsidian.")) }
    }
    let m = await model(control)
    await m.quitAndUpdate(m.updates[1])
    #expect(m.status["obsidian"] == .failed("Homebrew has no installed app called obsidian."))
    #expect(mac.reopened == ["/Applications/Obsidian.app"])
}

@MainActor @Test func anUpdateShowsItsDownloadAndItsRingStopsOnlyThatOne() async {
    var control = UpdateControl.fake()
    control.update = { updates, events in
        for u in updates {
            events(.started(token: u.token))
            events(.output(token: u.token, line: "==> Fetching downloads for: \(u.token)"))
            if u.token == "ghostty" {
                events(.progress(token: u.token, fraction: 0.42))
                while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
                events(.finished(token: u.token, ok: false, message: "Stopped."))
                throw CancellationError()
            }
            events(.finished(token: u.token, ok: true, message: nil))
        }
    }
    let m = await model(control)
    let run = Task { await m.updateAll() }
    await until { m.progress["ghostty"] != nil }
    // The ring shows how far the download is; the row's line does not repeat it.
    #expect(m.line(m.updates[0]) == m.updates[0].note && m.canStop(m.updates[0]))
    m.stopDownload(m.updates[0])
    await run.value
    #expect(m.status == ["obsidian": .done(nil)], "Ghostty is as before, not failed; Obsidian still ran")
}

@MainActor @Test func homebrewRefusingAnAppOpenedMeanwhileIsNotAFailure() async {
    let mac = FakeApps()
    let m = await model(.fake(mac: mac))
    mac.launch("/Applications/Obsidian.app")
    await m.update([m.updates[1]])
    #expect(m.status["obsidian"] == nil && m.line(m.updates[1]) == "Open now")
}

@MainActor @Test func openAppUpdateIsNeverSentToHomebrew() async {
    let m = await model(.fake())
    await m.update(AppUpdateReport.sample.updates.filter { $0.how == .openApp })
    #expect(m.status.isEmpty && m.queue.isEmpty)
}

@MainActor @Test func onlyWhatLightMacCanUpdateIsCountedShownAndUpdated() async {
    let m = await model(.fake())
    #expect(m.updates.map(\.app) == ["Ghostty", "Obsidian"] && m.pending == m.updates)
    #expect(m.title == "2 updates" && m.buttonTitle == "Update 2 Apps")
    #expect(
        m.others.map { "\($0.app): \(UpdatesModel.source($0))" } == ["Zed: Updates itself", "Telegram: App Store"],
        "who updates them, and no button of ours")
    await m.updateAll()
    #expect(m.queue == ["ghostty", "obsidian"] && m.status["zed"] == nil && m.status["telegram"] == nil)
    #expect(m.title == "Updated 2 apps" && m.others.count == 2)
}

@MainActor @Test func onlyAppsThatUpdateThemselvesLeftMeansNothingToDo() async {
    var report = AppUpdateReport.sample
    report.updates.removeAll { $0.how == .brew }
    report.unchecked = []
    report.otherCasks = []
    report.formulae = nil
    let m = await model(.fake(report))
    #expect(m.title == "No updates here" && m.updates.isEmpty && !m.canUpdate, "they are behind, just not ours to update")
    #expect(m.others.count == 2)
    // Saved before keepers existed: the note says who.
    report.updates = report.updates.map {
        var u = $0
        u.keeper = nil
        return u
    }
    #expect(await model(.fake(report)).others.map(UpdatesModel.source) == ["Updates itself", "App Store"])
    report.updates = []
    #expect(await model(.fake(report)).title == "All apps are up to date")
    // One that only its website updates does not update itself, and is not said to.
    report.updates = [
        AppUpdate(
            app: "Old", bundleID: "old", path: "/Applications/Old.app", installed: "1", available: "2", source: .catalog, how: .openApp,
            token: "old", note: "Homebrew did not install it, so get the new version from the app or its website.", keeper: .website)
    ]
    let old = await model(.fake(report))
    #expect(old.title == "No updates here")
    #expect(UpdatesModel.source(old.others[0]) == "From its website")
}

@MainActor @Test func twoCopiesOfOneAppAreOneUpdate() async {
    var report = AppUpdateReport.sample
    var copy = report.updates[0]
    copy.path = "/Users/me/Applications/Ghostty.app"
    report.updates.append(copy)
    let m = await model(.fake(report))
    #expect(m.title == "2 updates" && m.buttonTitle == "Update 2 Apps")
    await m.updateAll()
    #expect(m.queue == ["ghostty", "obsidian"] && m.title == "Updated 2 apps")
}

@MainActor @Test func stopFinishesTheAppInHandAndLeavesTheRest() async {
    let hold = Hold(), replacing = Hold()
    var control = UpdateControl.fake()
    control.update = { updates, events in
        for u in updates {
            try Task.checkCancellation()
            events(.started(token: u.token))
            // The engine says when the app is already being replaced and has to be finished.
            await replacing.wait()
            events(.output(token: u.token, line: AppUpdater.finishingLine(for: u.app)))
            await hold.wait()
            events(.finished(token: u.token, ok: true, message: nil))
        }
    }
    let m = await model(control)
    let run = Task { await m.updateAll() }
    await until { m.status["ghostty"] == .updating(nil) }
    #expect(m.footerLine == "Updating 1 of 2" && !m.canUpdateAll && m.canUpdate, "a row can still join")
    m.stop()
    #expect(m.stopping && m.line(m.updates[0]) == "Stopping", "still downloading: the engine stops it")
    await replacing.release()
    await until { m.line(m.updates[0]) != "Stopping" }
    #expect(m.line(m.updates[0])?.contains("Ghostty") == true, "the running one finishes")
    #expect(m.line(m.updates[1]) == "Will not be updated")
    await hold.release()
    await run.value
    #expect(m.status == ["ghostty": .done(nil)] && !m.running && !m.stopping)
    #expect(m.pending.map(\.token) == ["obsidian"])
}

@MainActor @Test func aBrokenRunSaysSoOnEveryAppItDidNotReach() async {
    var control = UpdateControl.fake()
    control.update = { _, _ in throw BrewError.homebrewMissing }
    let m = await model(control)
    await m.updateAll()
    #expect(m.status["ghostty"] == .failed(BrewError.homebrewMissing.description) && m.status["obsidian"] == m.status["ghostty"])
}

@MainActor @Test func updatesAndInstallsWaitForEachOther() async {
    let hold = Hold()
    var control = UpdateControl.fake()
    control.update = { _, _ in await hold.wait() }
    let app = layoutApp(.fakes(updates: control))
    await app.updates.load()
    let run = Task { await app.updates.updateAll() }
    await until { app.updates.running }
    #expect(app.store.isUpdating() && !app.store.canInstall)
    await hold.release()
    await run.value
    #expect(!app.store.isUpdating())
    app.updates.isInstalling = { true }
    #expect(!app.updates.canUpdate)
    await app.updates.updateAll()
    #expect(!app.updates.running)
}

// MARK: - One list: tools in a line, then the apps on this Mac

@MainActor @Test func toolsAreOneLineWithTheirOwnUpdateAllAndNeverJoinTheApps() async {
    let m = await model(.fake())
    #expect(m.tools.map(\.app) == ["atuin", "bat", "claude-code", "cloudflared", "ffmpeg", "gh", "node"])
    #expect(m.toolsTotalText == nil, "no tool here has a known size: the cask tool is not among the installed apps")
    #expect(m.tools.first { $0.app == "claude-code" }?.tool == .cask && m.tools.first { $0.app == "bat" }?.tool == .formula)
    await m.updateAll()
    #expect(m.queue == ["ghostty", "obsidian"], "Update All is the apps' only")
    await m.updateAllTools()
    #expect(m.queue == m.tools.map(\.key) && m.pendingTools.isEmpty)

    var few = AppUpdateReport.sample
    few.otherCasks = []
    few.formulae = [OutdatedPackage(name: "bat", installed: "1", available: "2", pinned: false)]
    #expect(await model(.fake(few)).toolsTotalText == nil)
    few.formulae = nil
    let none = await model(.fake(few))
    #expect(none.tools.isEmpty && !none.canUpdateAllTools, "a report saved before tools were read")

    // A cask tool matched to its installed app counts that app's bytes in the group row's total.
    var sized = AppUpdateReport.sample
    sized.otherCasks = [OutdatedPackage(name: "slack", installed: "4.46.0", available: "4.47.0", pinned: false)]
    sized.toolCasks = ["slack"]
    sized.formulae = nil
    let withSize = UpdatesModel(services: .fakes(uninstaller: FakeUninstaller(apps: [FakeUninstaller.slack]), updates: .fake(sized)))
    await withSize.load()
    #expect(withSize.toolsTotalText == "512 MB")
}

@MainActor @Test func theAppsOnThisMacSayTheirFactsAndSortAndSearch() async {
    let apps = [
        InstalledApp(
            bundleID: "a", name: "Firefox", path: "/Applications/Firefox.app", version: "137.0", bytes: 412_000_000, cask: "firefox"),
        InstalledApp(bundleID: "b", name: "Keynote", path: "/Applications/Keynote.app", version: "14.4", bytes: 731_000_000, cask: nil),
        InstalledApp(
            bundleID: "c", name: "Ghostty", path: "/Applications/Ghostty.app", version: "1.1.2", bytes: 50_000_000, cask: "ghostty"),
        InstalledApp(bundleID: "d", name: "Odd", path: "/Applications/Odd.app", version: nil, bytes: 0, cask: nil),
    ]
    var report = AppUpdateReport.sample
    report.unchecked.append(.init(app: "Keynote", path: "/Applications/Keynote.app", reason: .store))
    var control = UpdateControl.fake(report, open: ["/Applications/Keynote.app"])
    let now = Date()
    control.dates = { apps in
        Dictionary(
            apps.map {
                (
                    $0.path,
                    $0.path.contains("Firefox")
                        ? AppDates(
                            lastUse: AppLastUse(date: now.addingTimeInterval(-2 * 86_400), source: .spotlight),
                            added: now.addingTimeInterval(-90 * 86_400))
                        : AppDates(lastUse: nil, added: now.addingTimeInterval(-5 * 86_400))
                )
            }
        ) { a, _ in a }
    }
    let m = UpdatesModel(services: .fakes(uninstaller: FakeUninstaller(apps: apps), updates: control))
    await m.load()

    #expect(m.installedApps.map(\.name) == ["Firefox", "Keynote", "Odd"], "an app with an update is listed above, not twice")
    #expect(m.bits(apps[0]).map(\.text) == ["137.0", "412 MB", "used 2 days ago", "Homebrew"])
    #expect(m.bits(apps[1]).map(\.text) == ["14.4", "731 MB", "Active now", "App Store"])
    #expect(m.bits(apps[1])[2].tone == .good && m.bits(apps[0])[2].tone == .plain)
    #expect(m.bits(apps[3]).isEmpty, "nothing guessed")

    m.sort = .size
    #expect(m.installedApps.map(\.name) == ["Keynote", "Firefox", "Odd"])
    m.sort = .lastUsed
    #expect(m.installedApps.first?.name == "Firefox", "never opened goes last")
    m.sort = .installed
    #expect(m.installedApps.first?.name == "Keynote")
    m.search = "fire"
    #expect(m.installedApps.map(\.name) == ["Firefox"] && m.found(m.updates).isEmpty)
    m.search = "ghost"
    #expect(m.found(m.updates).map(\.app) == ["Ghostty"])
}

@MainActor @Test func anUpdateSaysItsVersionsInTheAccentAndNamesOnlyAnUnusualKeeper() async {
    let m = await model(.fake())
    let ghostty = m.updates[0]
    #expect(m.bits(ghostty) == [LineBit(text: "1.2.0", tone: .accent, before: "1.1.2 → ")])
    let zed = m.report!.updates.first { $0.app == "Zed" }!
    let telegram = m.report!.updates.first { $0.app == "Telegram" }!
    #expect(m.bits(zed).count == 1 && m.bits(telegram).last?.text == "App Store")
    await m.update([ghostty])
    #expect(m.bits(ghostty).last?.text == "Updated")
}

/// A formula and an app's cask with the same name are two updates: one done never marks the other.
@MainActor @Test func aToolAndAnAppWithTheSameNameKeepTheirOwnState() async {
    var report = AppUpdateReport.sample
    report.formulae = [OutdatedPackage(name: "ghostty", installed: "1", available: "2", pinned: false)]
    report.otherCasks = []
    let m = await model(.fake(report))
    let app = m.updates.first { $0.token == "ghostty" }!
    await m.update([app])
    #expect(m.settled(app))
    #expect(m.pendingTools.map(\.app) == ["ghostty"] && m.status["formula:ghostty"] == nil, "the tool was not touched")
    await m.updateAllTools()
    #expect(m.pendingTools.isEmpty && m.status["formula:ghostty"] != nil)
}

/// Only a cask that puts nothing but command-line pieces on the Mac is a tool; an installer, or an app moved or
/// deleted, is never updated from the tools list.
@MainActor @Test func onlyCasksWithNothingButCommandLinePiecesAreTools() async {
    var report = AppUpdateReport.sample
    report.formulae = []
    report.otherCasks = [
        OutdatedPackage(name: "claude-code", installed: "1", available: "2", pinned: false),
        OutdatedPackage(name: "temurin@17", installed: "17.0.1", available: "17.0.2", pinned: false),
    ]
    report.toolCasks = ["claude-code"]
    #expect(await model(.fake(report)).tools.map(\.app) == ["claude-code"])
    report.toolCasks = nil
    #expect(await model(.fake(report)).tools.isEmpty, "a report saved before casks were told apart updates none")
    report.otherCasks = []
    #expect(await model(.fake(report)).toolsTotalText == nil)
}

/// After a run only the apps it updated are read again: measuring every app would read the whole Applications folder.
@MainActor @Test func onlyTheAppsARunUpdatedAreMeasuredAgain() async {
    final class Seen: @unchecked Sendable {
        let lock = NSLock()
        var paths: [String] = []
        func add(_ p: String) { lock.withLock { paths.append(p) } }
        var all: [String] { lock.withLock { paths } }
    }
    let seen = Seen()
    var control = UpdateControl.fake()
    control.remeasure = { app in
        seen.add(app.path)
        var app = app
        app.version = "1.2.0"
        return app
    }
    let ghostty = InstalledApp(
        bundleID: "demo.ghostty", name: "Ghostty", path: "/Applications/Ghostty.app", version: "1.1.2", bytes: 1, cask: "ghostty")
    let m = UpdatesModel(services: .fakes(uninstaller: FakeUninstaller(apps: [ghostty, FakeUninstaller.slack]), updates: control))
    await m.load()
    await m.update(m.updates.filter { $0.token == "ghostty" })
    await until { m.installed?.first { $0.name == "Ghostty" }?.version == "1.2.0" }
    #expect(seen.all == ["/Applications/Ghostty.app"], "Slack did not change")
    #expect(m.installed?.first { $0.name == "Ghostty" }?.version == "1.2.0")
}
