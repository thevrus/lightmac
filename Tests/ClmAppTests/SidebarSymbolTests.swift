import AppKit
import Testing
@testable import ClmApp

/// Every symbol the sidebar prototype draws must exist on this macOS: a name that does not
/// (`harddrive`, for one) would leave its row iconless on screen instead of failing here.
@Test func everySidebarSymbolResolvesOnThisMac() {
    for tab in Tab.allCases {
        let symbol = sidebarSymbol(for: tab)
        #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(tab.rawValue): \(symbol)")
    }
    for area in Area.topBar {
        #expect(NSImage(systemSymbolName: area.symbol, accessibilityDescription: nil) != nil, "\(area.rawValue): \(area.symbol)")
    }
}
