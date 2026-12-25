import Testing
@testable import ClmApp

/// The dragged sidebar panel's sizing rules (Shell.swift): between the measured longest-row width and
/// the widest, never squeezing the page under the minimum Settings' own page keeps, remembered across
/// launches with the standard width before a first drag.
@Test func draggedWidthClampsToTheMeasuredAndWidest() {
    #expect(clampedSidebarWidth(100, windowWidth: 1200, minWidth: 190) == 190)
    #expect(clampedSidebarWidth(999, windowWidth: 1200, minWidth: 190) == 320)
    #expect(clampedSidebarWidth(250, windowWidth: 1200, minWidth: 190) == 250)
}

@Test func draggedWidthLeavesThePageItsMinimum() {
    // At the smallest window (820) the panel may take at most what leaves Settings' page minimum.
    #expect(clampedSidebarWidth(999, windowWidth: 820, minWidth: 190) == 308)
    // Below even that, the measured minimum still wins: the row must read.
    #expect(clampedSidebarWidth(999, windowWidth: 600, minWidth: 190) == 190)
}

@Test func rememberedWidthFallsBackToTheStandard() {
    #expect(resolvedSidebarWidth(stored: 0, windowWidth: 1200, minWidth: 190) == Look.settingsSidebarWidth)
    #expect(resolvedSidebarWidth(stored: 260, windowWidth: 1200, minWidth: 190) == 260)
    #expect(resolvedSidebarWidth(stored: 999, windowWidth: 1200, minWidth: 190) == 320)
}
