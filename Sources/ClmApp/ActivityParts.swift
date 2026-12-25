import CleanKit
import SwiftUI

// Activity's own parts: a card per reading, the cards' grid, and an app's row in a card. Layout only: every size is a
// token in Design/Tokens.swift.

/// One app's part of a reading, inside a `StatCard`: its picture and name, a bar, the amount. The bar is the share of the
/// first app in the card, so a glance down the card compares them.
struct UsageRow: View {
    var icon: RowIcon
    var title: String
    var note = ""
    var value: String
    /// 0...1.
    var share: Double

    var body: some View {
        HStack(spacing: Space.pair) {
            icon
            VStack(alignment: .leading, spacing: Space.line) {
                Text(title).lineLimit(1)
                if !note.isEmpty { Text(note).font(Type.small).foregroundStyle(Look.statusMuted).lineLimit(1) }
            }
            Spacer(minLength: Space.pair)
            Meter(value: share, tone: Look.ink).frame(width: Look.usageMeter)
            Text(value).foregroundStyle(Look.statusMuted).monospacedDigit().lineLimit(1).frame(width: Look.usageValue, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A reading of the whole Mac as a small card: its name, a word at the top right, one big number with its unit, a small
/// chart and a line under it. `more` goes under all of that: who uses it, and the top apps.
struct StatCard<Chart: View, More: View>: View {
    var symbol: String
    var title: String
    var badge = ""
    var number: String
    var unit = ""
    var note = ""
    var tone = Look.ink
    @ViewBuilder var chart: Chart
    @ViewBuilder var more: More

    var body: some View {
        VStack(alignment: .leading, spacing: Space.pair) {
            HStack(spacing: Space.pair) {
                Image(systemName: symbol).foregroundStyle(Look.muted).accessibilityHidden(true)
                Text(title).font(Type.heading)
                Spacer(minLength: Space.pair)
                Text(badge).detail().lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: Space.line) {
                Text(number).font(Type.reading).foregroundStyle(tone).monospacedDigit()
                Text(unit).detail()
            }
            Group { chart }.frame(height: Look.chartHeight)
            Text(note.isEmpty ? " " : note).detail().lineLimit(1)
            more
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card()
        .accessibilityElement(children: .contain)
    }
}

extension StatCard where More == EmptyView {
    init(
        symbol: String, title: String, badge: String = "", number: String, unit: String = "", note: String = "", tone: Color = Look.ink,
        @ViewBuilder chart: () -> Chart
    ) {
        self.init(symbol: symbol, title: title, badge: badge, number: number, unit: unit, note: note, tone: tone, chart: chart) {
            EmptyView()
        }
    }
}

struct CardGrid<Item: Identifiable, Cell: View>: View {
    var items: [Item]
    @ViewBuilder var cell: (Item) -> Cell
    @State private var width: CGFloat = 0
    @Environment(\.inPanel) private var inPanel

    var body: some View {
        // Two side by side in the menu bar panel, as many as fit in a window.
        let narrowest: CGFloat = inPanel ? 130 : Look.tileMin
        let gap: CGFloat = inPanel ? Space.item : Look.gridGap
        let columns = max(1, Int((width + gap) / (narrowest + gap)))
        let rows = stride(from: 0, to: items.count, by: columns).map { Array(items[$0..<min($0 + columns, items.count)]) }
        Grid(horizontalSpacing: gap, verticalSpacing: gap) {
            ForEach(rows.indices, id: \.self) { r in
                GridRow(alignment: .top) {
                    // Every tile fills its column, so the grid meets the page column's edges.
                    ForEach(rows[r]) { cell($0).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
                    ForEach(rows[r].count..<columns, id: \.self) { _ in Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]) }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            width = $0
        }
    }
}
