import AppKit
import Observation
import SwiftUI
import Testing

@testable import ClmApp

@MainActor @Observable private final class Row {
    var installing = false
    var stops = 0
}

private struct Control: View {
    var row: Row

    var body: some View {
        Group {
            if row.installing {
                ProgressRing(label: "Installing App") { row.stops += 1 }
            } else {
                AppButton("Get", app: "App") { row.installing = true }
            }
        }
        .environment(\.appPlace, .cell)
        .frame(width: 120, height: 60)
    }
}

/// Get becomes the ring under the pointer, and a click on the ring stops the download: the second click of a double
/// click took the install back without a word.
@MainActor @Test(.clicksAlone) func aSecondClickOnGetDoesNotStopTheInstallItStarted() async throws {
    let row = Row()
    let window = try #require(offscreen(Control(row: row), CGSize(width: 120, height: 60)).window)
    defer { window.close() }
    try await Task.sleep(for: .milliseconds(100))
    let ring = NSPoint(x: 60, y: 30)
    try await click(window, at: ring)
    #expect(row.installing)
    try await Task.sleep(for: .milliseconds(100))
    try await click(window, at: ring, count: 2)
    #expect(row.stops == 0, "the second click was meant for Get")

    // After that the ring stops the download, as before. Waited for with room: the suite runs many tests at once.
    for _ in 0..<50 where row.stops == 0 {
        try await Task.sleep(for: .milliseconds(200))
        try await click(window, at: ring)
    }
    #expect(row.stops == 1)
}
