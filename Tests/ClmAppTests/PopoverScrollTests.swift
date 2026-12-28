import AppKit
import SwiftUI
import Testing

@testable import ClmApp

@MainActor private final class LaidOut { var height = 0.0 }

/// The height a view takes in a window with room to spare, once it has settled.
@MainActor private func laidOutHeight(_ view: some View) async throws -> Double {
    let box = LaidOut()
    let host = NSHostingView(
        rootView: view.frame(width: Look.sheetWidth)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                box.height = $0
            }
            .frame(maxHeight: .infinity, alignment: .top))
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: Look.sheetWidth, height: 1200), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(300))
    host.layoutSubtreeIfNeeded()
    return box.height
}

@MainActor private func lines(_ count: Int) -> some View {
    VStack(spacing: 0) { ForEach(0..<count, id: \.self) { _ in Color.red.frame(height: 20) } }
}

/// An app with many leftovers made its popover taller than the screen, with the title and the button cut off.
@MainActor @Test(arguments: [(rows: 40, height: 300.0), (rows: 3, height: 60.0)])
func aPopoversListScrollsPastItsMostAndElseFits(rows: Int, height: Double) async throws {
    let laid = try await laidOutHeight(PopoverScroll(most: 300) { lines(rows) })
    #expect(laid == height)
}

/// With its title and button, a popover with a long list is no taller than the smallest window.
@MainActor @Test func aLongPopoverFitsTheSmallestWindow() async throws {
    let laid = try await laidOutHeight(
        VStack(alignment: .leading, spacing: Space.item) {
            Text("Raycast").font(Type.heading)
            PopoverScroll(most: Look.window.height - Look.popoverChrome) { lines(60) }
            PrimaryPillButton(title: "Quit Raycast") {}
        }
        .panel())
    #expect(laid > Look.window.height - Look.popoverChrome, "the title and the button are laid out too")
    #expect(laid <= Look.window.height)
}
