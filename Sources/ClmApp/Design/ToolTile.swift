import SwiftUI

/// One tool on the Tools page, as an item in Raycast's grid: the bare symbol at the top left, its state or its shortcut
/// at the top right, then the name and one plain line. The whole tile is the button. The tile under the pointer or the
/// arrow keys is the chosen one: a step lighter, with Raycast's focus ring, and Return runs it.
/// A switch's state reads in words ("On" with a green dot, "Off" quiet), never in colour alone.
struct ToolTile: View {
    var symbol: String
    /// The symbol's colour, one per tool (`Hue`), so a tile is found by eye before its name is read.
    var hue: Color
    var title: String
    var line: String
    /// A switch's state; nil for a tool that is not a switch.
    var on: Bool?
    /// The shortcut that already opens it anywhere in the app, as a key cap: ⌘6.
    var keys: String?
    var busy = false
    var isChosen = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Space.line) {
                HStack(spacing: Space.line) {
                    Image(systemName: symbol)
                        .font(Type.symbol)
                        .foregroundStyle(hue)
                        .frame(width: Look.toolTileTopRow, height: Look.toolTileTopRow, alignment: .leading)
                        .accessibilityHidden(true)
                    Spacer(minLength: Space.line)
                    accessory
                }
                // One height whatever the symbol or the accessory, so every tile's name starts on the same line.
                .frame(height: Look.toolTileTopRow)
                Text(title).font(Type.point).foregroundStyle(Look.warmPrimary).lineLimit(1).padding(.top, Space.pair)
                Text(line).font(Type.small).foregroundStyle(Look.statusLabelTone).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(Space.item)
            .frame(maxWidth: .infinity, minHeight: Look.toolTileHeight, alignment: .topLeading)
        }
        .buttonStyle(ToolTileStyle(isChosen: isChosen))
        .disabled(busy)
        .accessibilityLabel(on.map { "\(title), \(stateWords($0))" } ?? title)
        .accessibilityHint(line)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    @ViewBuilder private var accessory: some View {
        if busy {
            Spinner(L10n.t("Working"))
        } else if let on {
            // On reads at a glance in green with a dot; Off stays quiet, as the tile's other words.
            HStack(spacing: Space.line) {
                if on { Circle().fill(Look.good).frame(width: Look.toolStateDot, height: Look.toolStateDot) }
                Text(stateWords(on)).font(Type.caption)
            }
            .foregroundStyle(on ? Look.good : Look.statusLabelTone)
        } else if let keys {
            KeyCap(keys: keys)
        }
    }

    private func stateWords(_ on: Bool) -> String { on ? L10n.t("On") : L10n.t("Off") }
}

/// The tile's surface, Raycast's ladder: white at 5% at rest, 10% when chosen, with the focus ring inside its edge,
/// macOS's pressed fill while held. No resting outline and no shadow: the fill alone sets the tile off the glass.
private struct ToolTileStyle: ButtonStyle {
    var isChosen: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Look.cardRadius, style: .continuous)
        return configuration.label
            .background(configuration.isPressed ? Look.press : isChosen ? Look.inkTrack : Look.inkSurface, in: shape)
            .overlay {
                shape.strokeBorder(isChosen ? Look.toolFocusRing : Look.cardEdge, lineWidth: isChosen ? Look.toolFocusWidth : 1)
            }
            .contentShape(shape)
            .animation(Motion.quick, value: isChosen)
    }
}

extension Look {
    /// A Tools tile's height: room for the symbol line, the name and two lines of words.
    static let toolTileHeight: CGFloat = 104
    /// The narrowest a Tools tile gets before the grid drops a column.
    static let toolTileMinWidth: CGFloat = 180
    /// The symbol-and-state line at a tile's top.
    static let toolTileTopRow: CGFloat = 22
    /// The dot beside a switch's "On".
    static let toolStateDot: CGFloat = 6
    /// Raycast's focus ring: the foreground at 30%, inside the isChosen tile's edge.
    static let toolFocusRing = fg(0.30)
    static let toolFocusWidth: CGFloat = 1.5
}
