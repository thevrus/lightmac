import AppKit
import Sparkle
import Testing

@testable import ClmApp

// Drives the callbacks Sparkle makes, never Sparkle itself: nothing here checks, downloads or installs.

@MainActor private func upToDate() -> NSError {
    NSError(domain: SUSparkleErrorDomain, code: 1001, userInfo: [SPUNoUpdateFoundReasonKey: NSNumber(value: 1)])
}

@MainActor @Test(.clicksAlone) func aCheckAndADownloadAreCancelledOnce() {
    let updates = ReleaseUpdater()
    var checks = 0
    var downloads = 0
    updates.showUserInitiatedUpdateCheck { checks += 1 }
    updates.panel.model.close()
    updates.panel.model.close()
    #expect(checks == 1)

    updates.found(version: "2", notes: "", canInstall: true, asked: true) { _ in }
    updates.panel.model.install()
    updates.showDownloadInitiated { downloads += 1 }
    updates.panel.model.close()
    updates.panel.model.close()
    #expect(downloads == 1)
    #expect(checks == 1, "the check before it is over")

    // Hidden once it is unpacking: the download is over, and the yes still stands.
    var ready: [SPUUserUpdateChoice] = []
    updates.found(version: "2", notes: "", canInstall: true, asked: true) { _ in }
    updates.panel.model.install()
    updates.showDownloadInitiated { downloads += 1 }
    updates.showDownloadDidStartExtractingUpdate()
    updates.panel.model.close()
    #expect(downloads == 1, "hiding cancels nothing")
    #expect(updates.panel.window?.isVisible == false)
    updates.showReady { ready.append($0) }
    #expect(ready == [.install])
}

@MainActor @Test(.clicksAlone) func laterAndInstallEachAnswerOnce() {
    let updates = ReleaseUpdater()
    var answers: [SPUUserUpdateChoice] = []
    updates.found(version: "2", notes: "", canInstall: true, asked: true) { answers.append($0) }
    updates.panel.model.close()
    updates.panel.model.close()
    #expect(answers == [.dismiss])
    updates.dismissUpdateInstallation()

    answers = []
    updates.found(version: "2", notes: "", canInstall: true, asked: true) { answers.append($0) }
    updates.panel.model.install()
    updates.panel.model.install()
    updates.panel.model.close()
    #expect(answers == [.install], "a yes is not taken back by closing the window")
    // The yes was for the whole update: ready, it is not asked again.
    updates.showReady { answers.append($0) }
    #expect(answers == [.install, .install])
}

/// The app refuses to quit while Homebrew runs. The window then stood there with no button.
@MainActor @Test(.clicksAlone) func aRefusedQuitCanBeTriedAgainOrPutOff() {
    let updates = ReleaseUpdater()
    var quits = 0
    var answers: [SPUUserUpdateChoice] = []
    updates.found(version: "2", notes: "", canInstall: true, asked: true) { answers.append($0) }
    updates.panel.model.install()
    updates.showReady { answers.append($0) }
    updates.showInstallingUpdate(withApplicationTerminated: false) { quits += 1 }
    #expect(updates.panel.model.stage == .quitting)
    updates.panel.model.quit()
    updates.panel.model.quit()
    #expect(quits == 2)
    updates.panel.model.close()
    #expect(updates.panel.window?.isVisible == false)
    #expect(answers == [.install, .install], "Later only hides the window")
    // Check for Updates brings it back, still able to quit.
    updates.showUpdateInFocus()
    #expect(updates.panel.window?.isVisible == true)
    updates.panel.model.quit()
    #expect(quits == 3)
    updates.dismissUpdateInstallation()
    updates.panel.model.quit()
    #expect(quits == 3, "nothing is left to quit for")
}

@MainActor @Test(.clicksAlone) func aSecondCheckStartsClean() async throws {
    let updates = ReleaseUpdater()
    var first: [SPUUserUpdateChoice] = []
    updates.found(version: "2", notes: "", canInstall: true, asked: true) { first.append($0) }
    updates.panel.model.install()
    updates.dismissUpdateInstallation()

    updates.showUserInitiatedUpdateCheck {}
    #expect(updates.panel.model.stage == .checking)
    var ends = 0
    let end = Task {
        await updates.showUpdateNotFoundWithError(upToDate())
        ends += 1
    }
    for _ in 0..<50 where updates.panel.model.stage == .checking { try await Task.sleep(for: .milliseconds(20)) }
    #expect(ends == 0)
    updates.panel.model.close()
    await end.value
    updates.panel.model.close()
    #expect(ends == 1)

    // The yes to the first update does not answer for the next.
    var second: [SPUUserUpdateChoice] = []
    updates.showReady { second.append($0) }
    #expect(first == [.install])
    #expect(second.isEmpty)
    updates.dismissUpdateInstallation()
}

/// Escape on a window with only an OK, and a find of a check nobody asked for.
@MainActor @Test(.clicksAlone) func escapeIsOKAndABackgroundFindTakesNoKeys() async throws {
    let updates = ReleaseUpdater()
    updates.found(version: "2", notes: "", canInstall: true, asked: false) { _ in }
    let window = try #require(updates.panel.window)
    #expect(window.isVisible)
    #expect(!window.isKeyWindow)

    updates.panel.show(.ended(title: "LightMac is up to date", detail: ""))
    try await Task.sleep(for: .milliseconds(300))
    let escape = try #require(
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
    #expect(window.performKeyEquivalent(with: escape))
    #expect(!window.isVisible)
}
