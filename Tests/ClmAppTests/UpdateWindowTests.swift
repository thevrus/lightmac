import AppKit
import SwiftUI
import Testing

@testable import ClmApp

/// Sparkle takes the window down as soon as it is told the end was read, so that must wait for the person.
@MainActor @Test(.clicksAlone) func howAnUpdateEndedStaysUntilItIsClosed() async throws {
    let panel = UpdateWindow()
    var closes = 0
    panel.onClose = { closes += 1 }
    var read = false
    let end = Task {
        await panel.showEnd(title: "LightMac is up to date", detail: "")
        read = true
    }
    try await Task.sleep(for: .milliseconds(100))
    #expect(!read)
    panel.model.close()
    await end.value
    #expect(read)
    #expect(closes == 0, "reading how it ended cancels nothing")
}

@MainActor @Test(.clicksAlone) func cancellingACheckIsToldOnceAndTakingTheWindowDownIsNot() {
    let panel = UpdateWindow()
    var closes = 0
    panel.onClose = { closes += 1 }
    panel.show(.checking)
    panel.closeQuietly()
    #expect(closes == 0)
    panel.show(.checking)
    panel.model.close()
    #expect(closes == 1)
    #expect(panel.window?.isVisible == false)
}

/// "Installieren und neu starten" has no room beside "Später": the buttons stack, as macOS's own do, and no word is cut.
@MainActor @Test func alertButtonsStackWhenTheirWordsNeedTheRoom() {
    func height(_ main: String, _ other: String) -> CGFloat {
        let buttons = AlertButtons(main: .init(title: main) {}, other: .init(title: other) {})
        let width = Look.updateWidth - 2 * Look.sheetPadding
        return NSHostingController(rootView: buttons.frame(width: width)).sizeThatFits(in: CGSize(width: width, height: 1000)).height
    }
    #expect(height("Install and relaunch", "Later") == Look.alertButton)
    #expect(height("Installieren und ganz neu starten", "Später erinnern") == 2 * Look.alertButton + Space.pair)
}

/// Dragged low, then found an update with long notes: it grew off the screen, and its buttons with it.
@MainActor @Test(.clicksAlone) func aWindowNearTheFootOfTheScreenKeepsItsButtonsOnIt() async throws {
    let panel = UpdateWindow()
    panel.show(.checking)
    let window = try #require(panel.window)
    let screen = try #require(window.screen).visibleFrame
    window.setFrameOrigin(CGPoint(x: screen.minX + 100, y: screen.minY))
    panel.show(.found(version: "2", notes: String(repeating: "A line of notes.\n", count: 40), canInstall: true))
    // Until it has stopped growing, however busy the Mac is.
    var last = CGRect.zero
    for _ in 0..<100 where last != window.frame || window.frame.height < 300 {
        last = window.frame
        try await Task.sleep(for: .milliseconds(200))
    }
    #expect(window.frame.minY >= screen.minY)
    #expect(window.frame.minX == screen.minX + 100)

    // Put away and brought back, it opens where it was left.
    let left = window.frame
    panel.model.close()
    panel.orderFront()
    #expect(window.frame == left)
    panel.closeQuietly()
}
