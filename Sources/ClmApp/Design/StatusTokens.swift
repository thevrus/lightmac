import SwiftUI

/// Status's own sizes, kept here in Design so the screen sets none by hand. The process table's column widths
/// live with the table (a private spec in ActivityView); what remains here is what more than one Status view
/// shares: the card height, the one chart-row height, the disk bar, and the accessory ring.
extension Look {
    /// One height for every Status card, so the rows line up: the header, the chart, three rows, the gaps between them and
    /// the card's own padding. A card whose content needs more than this grows past the token and is clipped.
    static let statusCardHeight: CGFloat =
        Space.group * 2 + statusHeaderHeight + statusCardChartHeight + statusRowHeight * 3 + Space.item * 2
    /// A card's name over its grey line, the number centered beside them.
    static let statusHeaderHeight: CGFloat = 36
    /// One of the three rows at a card's foot.
    static let statusRowHeight: CGFloat = 20
    /// The column the card's symbol and its rows' pictures share, so their words start on one line.
    static let statusSymbolSlot: CGFloat = 20
    /// An app's icon in a card's row.
    static let statusRowIcon: CGFloat = 14
    /// The one chart-row height: every Status chart is this tall.
    static let statusCardChartHeight: CGFloat = 36
    /// A card's stand-ins before its first reading: where the number will be, and a line of small words.
    static let skeletonNumber = CGSize(width: 56, height: 20)
    static let skeletonLine = CGSize(width: 96, height: 10)
    /// The light that crosses the stand-ins: its brightest point, its width, and the page it is measured on.
    static let skeletonLight = fg(0.20, light: 0.14)
    static let skeletonLightWidth: CGFloat = 360
    static let skeletonSpace = "skeleton"
    /// A tick meter's height on a card, on a page, and one tick with its gap.
    static let statusMeterHeight: CGFloat = 20
    static let pageMeterHeight: CGFloat = 24
    static let meterTick: CGFloat = 3
    static let meterTickGap: CGFloat = 3
    /// A column chart: the share of a slot its bar fills, and the most its corners round.
    static let columnShare: CGFloat = 0.68
    static let columnRadius: CGFloat = 4
    /// The widest a column gets on a wide card, and the least a bar that is not empty shows.
    static let columnMost: CGFloat = 28
    static let columnLeast: CGFloat = 3
    /// A This Mac row with no second line: the one-line pitch, as in System Settings.
    static let macRowHeight: CGFloat = 32
    /// A This Mac row with a detail line under its label.
    static let macRowDetailedHeight: CGFloat = 48
    /// A This Mac category's own row: a little taller than the rows it opens, so it is easy to hit.
    static let macFoldHeight: CGFloat = 40
    /// The hairline between This Mac rows.
    static let macHairline: CGFloat = 1
    /// Status's labels one step brighter than `statusMuted` (white 75% in dark), measured.
    static let statusLabelTone = Color(
        nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(white: 0.75, alpha: 1) : NSColor(Look.grey)
        })
}

extension Type {
    /// A Status card's symbol, a step above its name so it stands for both lines.
    static let statusSymbol = Font(NSFont.systemFont(ofSize: 15, weight: .medium))
    /// A Status card's link ("Quit", "Clean"): the note's size, semibold, so it reads as the one thing to press.
    static let statusLink = Font(NSFont.systemFont(ofSize: 11, weight: .semibold))
    /// A reading in a chip's hover panel ("3.76 GB"): the note's size, semibold, beside its muted name.
    static let statusDetail = Font(NSFont.systemFont(ofSize: 11, weight: .semibold))
    /// This Mac's hero line ("You've used this Mac for 2 years, 3 months"): 15 pt semibold.
    static let macHero = Font(NSFont.systemFont(ofSize: 15, weight: .semibold))
}
