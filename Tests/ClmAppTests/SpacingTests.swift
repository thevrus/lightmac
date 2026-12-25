import Foundation
import Testing

@testable import ClmApp

/// Every space is a whole number of 4 pt steps, and the tiers run from tightest to loosest.
@Test func spacesSitOnTheFourPointGrid() {
    #expect(Space.unit == 4)
    for value in Space.ladder { #expect(value.truncatingRemainder(dividingBy: Space.unit) == 0, "\(value) is off the grid") }
    #expect(Space.ladder == Space.ladder.sorted() && Set(Space.ladder).count == Space.ladder.count, "each tier holds the one before")
    let layout: [CGFloat] = [
        Look.margin, Look.listRowInset, Look.inset, Look.rowInset, Look.navTop, Look.contentTop,
        Look.pageBottom, Look.heroTop, Look.rowGap, Look.gridGap, Look.barBottom, Look.sheetPadding, Look.paletteTop,
        Look.bubbleIndent, Look.rowPad, Look.underRowPad, Look.sectionGap,
    ]
    for value in layout { #expect(value.truncatingRemainder(dividingBy: Space.unit) == 0, "\(value) is off the grid") }
}

/// Nesting: a container's inset holds what is inside it, and the page's lines hold the containers.
@Test func containersHoldTheirInsides() {
    #expect(Look.inset >= Space.item, "a card’s inset is at least the space between its parts")
    #expect(Look.sheetPadding >= Look.inset, "a sheet holds its cards")
    #expect(Look.contentTop >= Space.group, "the header stands apart from the groups under it")
    #expect(Look.heroTop > Space.region, "a hero leads the page")
    #expect(Look.rowGap < Look.rowInset, "rows of one list sit closer than their words sit to their band’s edge")
    #expect(Look.underRowPad < Look.rowPad, "rows under a row sit closer than the rows of the list, so the block reads as one")
    #expect(Look.sectionGap > Look.rowPad, "a group stands further from the one before than any row from the next")
}

/// No number of its own: a space is a tier of `Space`, or 0. Design included, as parts carry most of the spaces.
@Test func noSpaceOfItsOwn() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ClmApp").standardized
    let own = #/\.padding\(([^)]*, )?-?[1-9][0-9.]*\)|[sS]pacing: ?-?[1-9]|minLength: ?[1-9]|Space\.\w+ ?[-+] ?[0-9]/#
    for path in try FileManager.default.subpathsOfDirectory(atPath: app.path) where path.hasSuffix(".swift") {
        let lines = try String(contentsOf: app.appendingPathComponent(path), encoding: .utf8).components(separatedBy: "\n")
        for (n, line) in lines.enumerated() where line.contains(own) {
            Issue.record("\(path):\(n + 1) has a space of its own: use a tier of Space")
        }
    }
}
