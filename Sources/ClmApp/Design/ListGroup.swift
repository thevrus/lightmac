import SwiftUI

/// A titled card of rows on a list page, drawn as Settings draws its own (`SettingsGroup`): the title over it, a hairline
/// between rows, an optional line of words under it. Every view inside is one row: a `ListRow`, or anything with
/// `.settingsRow()`. Only the rows on screen are built, so a group may be any length inside the page's `ScrollView`, as long
/// as its `ForEach` makes a row for every item: filter the items first. An `if` with no `else` in there builds every row.
///
///     ListGroup("Ready to go", count: 3, total: "57.2 GB", end: .chevron) {
///         ForEach(items) { item in ListRow(item.name, ...) { ItemIcon(item.face) } }
///     }
struct ListGroup<Trailing: View, Rows: View>: View {
    var title: String?
    var count: Int?
    /// The size of the whole group, in words.
    var total: String?
    var footer: String?
    var end: RowEnd?
    var trailing: Trailing
    var rows: Rows

    /// `end`: what the rows end with, so values stand on one line also in a row that has none of it. `trailing`: a quiet
    /// button for the whole group, such as Update All.
    init(
        _ title: String? = nil, count: Int? = nil, total: String? = nil, footer: String? = nil, end: RowEnd? = nil,
        @ViewBuilder rows: () -> Rows, @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.count = count
        self.total = total
        self.footer = footer
        self.end = end
        self.rows = rows()
        self.trailing = trailing()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.pair) {
            if let title {
                HStack(spacing: Space.pair) {
                    // One heading to VoiceOver: "Installed, 3, 310 MB". A long title is cut, never a number.
                    HStack(spacing: Space.pair) {
                        Text(title).font(Type.toolbar).foregroundStyle(Look.ink).layoutPriority(1)
                        if let count { Text(count.formatted()).foregroundStyle(Look.muted).fixedSize() }
                        Spacer(minLength: Space.item)
                        if let total { Text(total).foregroundStyle(Look.muted).fixedSize() }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    trailing.rowActions().fixedSize()
                }
                .monospacedDigit()
                .lineLimit(1)
                .padding(.horizontal, Look.rowInset)
            }
            card
            if let footer { SettingsFootnote(footer).padding(.horizontal, Look.rowInset) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var card: some View {
        let shape = RoundedRectangle(cornerRadius: Look.cardRadius, style: .continuous)
        return Group(subviews: rows) { all in
            LazyVStack(spacing: 0) {
                ForEach(all) { row in
                    row.overlay(alignment: .bottom) {
                        if row.id != all.last?.id {
                            Rectangle().fill(Look.settingsRule).frame(height: 1).padding(.horizontal, Look.rowInset)
                        }
                    }
                }
            }
        }
        .rowActions()
        .tint(Look.statusToggleOn)
        .environment(\.rowEnd, end)
        .background(Look.cardFill, in: shape)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Look.settingsRule, lineWidth: 1).allowsHitTesting(false) }
    }
}

/// What stands at the end of a group's rows, and the least room it takes. A longer word in another language takes more.
enum RowEnd: CGFloat {
    case chevron = 12, toggle = 40, button = 84
}

extension EnvironmentValues {
    /// Set by a `ListGroup` for its rows.
    @Entry var rowEnd: RowEnd?
}
