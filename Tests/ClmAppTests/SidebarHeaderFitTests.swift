import AppKit
import Testing
@testable import ClmApp

/// At the smallest window the fullest headers fit beside the panel at its measured narrowest, in the longest
/// language shipped: Uninstall's lists and symbols, Clean's four result pills, and Duplicates' two worded buttons.
private func longest(_ key: String, _ weight: NSFont.Weight, size: CGFloat = 13) -> CGFloat {
    sidebarLocalizations()
        .map { measuredWordWidth(NSLocalizedString(key, bundle: $0, value: key, comment: ""), size: size, weight: weight) }
        .max() ?? 0
}

private func fits(title: String, trailing: CGFloat) -> Bool {
    let need = sidebarHeaderNeed(titleWidth: longest(title, .semibold, size: 15), trailingWidth: trailing)
    return sidebarMinWidth() + Look.settingsPanelInset + need <= Look.window.width
}

/// A row of sub-tabs as the folded header draws it: each word with its padding, the gaps and the track's own padding.
private func tabs(_ words: [String]) -> CGFloat {
    words.reduce(CGFloat(words.count + 1) * Space.line) { $0 + longest($1, .medium, size: 11) + 2 * Space.item }
}

@Test func uninstallHeaderFitsAtTheSmallestWindow() {
    let trailing =
        tabs(["Installed", "Left Behind"]) + Space.pair + 2 * Look.settingsStep + Space.pair + Look.subNavTrackHeight
    #expect(fits(title: "Uninstall", trailing: trailing))
}

@Test func cleanResultsHeaderFitsAtTheSmallestWindow() {
    #expect(fits(title: "Ready to clean", trailing: tabs(ResultsPill.allCases.map(\.title)) + Space.pair + Look.subNavTrackHeight))
}

@Test func duplicatesHeaderFitsAtTheSmallestWindow() {
    // Two worded buttons and refresh; nothing folds here, so the folded form is the full edge.
    let words = ["Add folder…", "Review one by one"].reduce(CGFloat(0)) { $0 + longest($1, .medium) + 2 * Space.item + Space.pair }
    #expect(fits(title: "Duplicates", trailing: words + Look.subNavTrackHeight))
}

/// Each measure counts alone: the full width as measured, the folded from the estimate, and the
/// other way round — never both-or-nothing.
@Test func eachMeasureCountsAlone() {
    let estimate: (full: CGFloat, folded: CGFloat) = (full: 500, folded: 300)
    let fullOnly = sidebarHeaderBudget(titleWidth: 80, measuredFull: 400, measuredFolded: nil, estimate: estimate)
    #expect(fullOnly.full == sidebarHeaderNeed(titleWidth: 80, trailingWidth: 400))
    #expect(fullOnly.folded == estimate.folded)
    let foldedOnly = sidebarHeaderBudget(titleWidth: 80, measuredFull: nil, measuredFolded: 200, estimate: estimate)
    #expect(foldedOnly.full == estimate.full)
    #expect(foldedOnly.folded == sidebarHeaderNeed(titleWidth: 80, trailingWidth: 200))
}
