import AppKit
import SwiftUI
import Testing
@testable import ClmApp

/// Where the trailing edge stands: keyed by its row's place, so a page pushed inside the row
/// (Install's shelves, Left Behind under Uninstall) keeps the same controls across it.
@MainActor @Test func theTrailingEdgeKeepsItsIdentityInsideItsRow() {
    let app = layoutApp(.fakes)
    app.go(.install, route: [.store(.app("Firefox"))])
    let pushed = sidebarHeaderID(app.spot)
    // Typing in Install's search goes to the front page: same place, route cleared.
    app.go(.install)
    #expect(sidebarHeaderID(app.spot) == pushed, "Install's sub-pages keep the search field")
    app.go(.leftovers)
    let leftBehind = sidebarHeaderID(app.spot)
    app.go(.uninstall)
    #expect(sidebarHeaderID(app.spot) == leftBehind, "the Installed | Left Behind switch keeps the field")
    app.go(.clean)
    #expect(sidebarHeaderID(app.spot) != leftBehind, "another row, another edge")
}

/// Back from a window opened on a pushed page: the place left goes to Forward, and a second Back
/// with nothing behind it stays put instead of bouncing back and forth.
@MainActor @Test func backFromAnOpenedPushedPageDoesNotBounce() {
    let app = layoutApp(.fakes)
    app.spot = Spot(place: .tab(.install), route: [.store(.app("Firefox"))])
    var forward: [Spot] = []
    var travelling = false
    sidebarGoBackFallback(
        before: app.spot, forward: &forward, travelling: &travelling,
        apply: { sidebarBackFallback(app) }, now: { app.spot })
    #expect(app.tab == .install && app.spot.route.isEmpty, "off the pushed page")
    #expect(forward == [Spot(place: .tab(.install), route: [.store(.app("Firefox"))])], "Forward returns there")
    sidebarGoBackFallback(
        before: app.spot, forward: &forward, travelling: &travelling,
        apply: { sidebarBackFallback(app) }, now: { app.spot })
    #expect(app.tab == .install && app.spot.route.isEmpty && forward.count == 1, "and stays")
}

/// Every page title is in the catalogue in all five languages' reach, and Duplicates registers
/// the name its sidebar row shows.
@MainActor @Test func everyPageTitleIsCataloguedAndMatchesItsRow() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../Sources/ClmApp").standardized
    let catalogue = try String(
        contentsOf: app.appendingPathComponent("Localization/Localizable.xcstrings"), encoding: .utf8)
    for title in ["History", "Tidy Up", "Developer", "Duplicates", "AI Tools", "Fix a problem", "Beyond a Fresh Mac"] {
        #expect(catalogue.contains("\"\(title)\""), "\(title) is in the catalogue")
    }
    let duplicates = try String(contentsOf: app.appendingPathComponent("DuplicatesView.swift"), encoding: .utf8)
    #expect(duplicates.contains(".page(\"Duplicates\")"), "the header says what the row says")
    #expect(Tab.duplicates.title == "Duplicates")
}

@MainActor private final class SearchKeyRecorder {
    var arrows: [ArrowKey] = []
    var submits = 0
    var text = ""
}

/// Sends a real key press to a window that is never shown, as ConfirmSheetTests does.
@MainActor private func sendKey(_ characters: String, code: UInt16, in window: NSWindow) throws {
    let event = try #require(
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil,
            characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: code))
    window.sendEvent(event)
}

/// The header field carries a page's keys: it takes them on appearing, arrows reach the page's
/// handler, and Return submits — the wiring Tools walks its tiles with.
@MainActor @Test func theHeaderFieldCarriesArrowsSubmitAndKeys() async throws {
    let recorder = SearchKeyRecorder()
    let registry = PageState()
    let host = Text("page")
        .pageSearch(
            Binding(get: { recorder.text }, set: { recorder.text = $0 }),
            prompt: "Search", takesKeys: true,
            onSubmit: { recorder.submits += 1 },
            onArrowKey: {
                recorder.arrows.append($0); return .handled
            }
        )
        .environment(registry)
        .environment(\.pageActive, true)
    let registering = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 600, height: 200), styleMask: .titled, backing: .buffered, defer: false)
    registering.isReleasedWhenClosed = false
    registering.contentView = NSHostingView(rootView: host)
    registering.contentView?.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(150))
    let field = try #require(registry.search, "the page registered its search in the header")

    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 600, height: 200), styleMask: .titled, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: field)
    window.contentView?.layoutSubtreeIfNeeded()
    window.makeKey()
    try await Task.sleep(for: .milliseconds(150))

    try sendKey("a", code: 0, in: window)
    try await Task.sleep(for: .milliseconds(50))
    #expect(recorder.text == "a", "the field took the keys on appearing")

    try sendKey("\u{F701}", code: 125, in: window)  // Down arrow
    try await Task.sleep(for: .milliseconds(50))
    #expect(recorder.arrows == [.down], "the arrow reached the page's handler")

    try sendKey("\r", code: 36, in: window)
    try await Task.sleep(for: .milliseconds(50))
    #expect(recorder.submits == 1, "Return submitted")
}
