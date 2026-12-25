import AppKit
@testable import CleanKit
import SwiftUI
import Testing
@testable import ClmApp

/// Sends a real key press to a view in a window that is never shown.
@MainActor private func press(_ key: String, code: UInt16, in view: some View) async throws {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: .titled, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: view)
    window.layoutIfNeeded()
    // SwiftUI installs the key equivalents later on the main run loop, which an async test cannot spin, and no part of
    // the window says when it is done. The Scan press below fails the test if this wait ever falls short.
    try await Task.sleep(for: .milliseconds(100))
    let event = try #require(
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
    // A button's action runs inside this call: what a press does has happened when it returns.
    _ = window.performKeyEquivalent(with: event)
    try await Task.sleep(for: .milliseconds(100))
}

@MainActor @Test func returnAndEscapeNeverEmptyTheTrash() async throws {
    var m = Measure()
    m.bytes = 1_000
    let item = Item(
        path: "/h/a", rule: "r", name: "a", group: "", bucket: "caches", cost: .redownload, tier: .junk, reasons: [], rebuild: nil,
        measure: m)
    var pressed = 0
    // The press does arrive: Return works on the one button that has it.
    try await press("\r", code: 36, in: PrimaryButton(title: "Scan") { pressed += 1 })
    #expect(pressed == 1)

    var yes = 0
    let questions: [ListedQuestion] = [.cleanAndEmpty([item]) { yes += 1 }, .alwaysEmpty { yes += 1 }]
    #expect(questions[0].rows.map(\.path) == ["/h/a"])
    for question in questions {
        try await press("\r", code: 36, in: ConfirmSheet(question: question))
        try await press("\u{1b}", code: 53, in: ConfirmSheet(question: question))
    }
    #expect(yes == 0)
}

@MainActor @Test func aQuestionAboutSeveralAppsFoldsByAppAndLosesNoFile() {
    func row(_ path: String, _ owner: String?) -> ListedQuestion.Row {
        .init(path: path, note: "", bytes: 10, owner: owner.map { .init(id: $0, name: $0) })
    }
    func groups(_ rows: [ListedQuestion.Row]) -> [ListedQuestion.Group] {
        ListedQuestion(title: "", message: "", rows: rows, button: "Move").groups
    }
    let two = groups([row("/a1", "A"), row("/b1", "B"), row("/a2", "A")])
    #expect(two.map(\.id) == ["A", "B"] && two[0].rows.map(\.path) == ["/a1", "/a2"] && two[0].bytes == 20)
    #expect(groups([row("/a1", "A"), row("/a2", "A")]).isEmpty, "one app alone: its files show at once")
    #expect(groups([row("/a1", "A"), row("/b1", "B"), row("/c", nil)]).isEmpty, "a file without an app keeps the list flat")
    let ticks = ListedQuestion(title: "", message: "", rows: [row("/a1", "A"), row("/b1", "B")], button: "Move") { (_: Set<String>) in }
    #expect(ticks.groups.isEmpty)
}
