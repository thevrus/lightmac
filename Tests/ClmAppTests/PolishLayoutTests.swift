import AppKit
@testable import CleanKit
import SwiftUI
import Testing
@testable import ClmApp

@MainActor private func fitting(_ view: some View) -> CGSize { NSHostingView(rootView: view).fittingSize }

/// Undo takes Clean's place in the hero: the same height, so the row does not jump when the state changes.
@MainActor @Test func quietAndMainButtonsAreOneHeight() {
    let main = fitting(PrimaryButton(title: "Clean") {}).height
    #expect(fitting(QuietButton(title: "Undo") {}).height == main)
    #expect(fitting(RemoveButton(title: "Clean") {}).height == main)
}

/// A long list in a confirm sheet scrolls inside the sheet: the sheet fits the smallest window (520 pt high, less the
/// title bar).
@MainActor @Test func aConfirmSheetWithManyRowsFitsTheSmallestWindow() {
    let rows = (0..<40).map {
        ListedQuestion.Row(
            path: "/h/cache\($0)", note: "A cache, last used 1 day ago\nDownloads again", size: "1.0 GB", bytes: 1, ticked: true)
    }
    let question = ListedQuestion(
        title: "Move recently used caches to the Trash?",
        message:
            "Selected ones come back by themselves, rebuilt or downloaded again, and that is slower once. Empty the Trash to get the space.",
        rows: rows, button: "Move to Trash"
    ) { _ in }
    // The smallest window, less its title bar and toolbar.
    let titleAndToolbar: CGFloat = 60
    #expect(fitting(ConfirmSheet(question: question)).height <= Look.window.height - titleAndToolbar)
}

/// The large title of a page's top stays at one height whatever is under it, so it does not move between states.
@MainActor @Test func theHeroTitleStaysAtOneHeight() async throws {
    final class Box { var y: [CGFloat] = [] }
    let box = Box()
    func hero(_ lines: Int) -> some View {
        HeroRow {
            HeroTitle("57.2 GB can go safely").onGeometryChange(for: CGFloat.self) {
                $0.frame(in: .global).minY
            } action: {
                box.y.append($0)
            }
            ForEach(0..<lines, id: \.self) { Text("Line \($0)") }
        } action: {
            PrimaryButton(title: "Clean") {}
        }
        .steadyHero()
        .frame(width: 600, height: 200, alignment: .top)
    }
    for lines in [0, 3] {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 200), styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: hero(lines))
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
    }
    #expect(box.y.count >= 2)
    #expect(Set(box.y).count == 1, "title at \(box.y)")
}
