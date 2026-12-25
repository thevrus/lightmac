import AppKit
import SwiftUI

// The menu bar panel's parts, as Raycast lays out a menu bar extra: one sheet of glass, no boxes on it. Sections are
// rows under a small muted header, split by a hairline; a row lights white at 5% under the pointer; the foot is an
// action bar with key caps. Values are Raycast 2.18's.

extension Look {
    /// A panel row: Raycast's compact list row.
    static let panelRow: CGFloat = 28
    /// The symbol or app picture at a panel row's start.
    static let panelIcon: CGFloat = 16
    /// A reading's small chart, and its value's column.
    static let panelSpark = CGSize(width: 64, height: 14)
    static let panelReading: CGFloat = 72
    /// A panel meter: thinner than a page's, so it sits in a 28 pt row as a line, not a bar.
    static let panelMeter: CGFloat = 4
    /// The action bar at the foot.
    static let panelBar: CGFloat = 40
    /// From a row band's edge to the panel's: Raycast's list padding. The bands sit this far in, their words twice this.
    static let panelEdge = Space.pair
}

extension View {
    /// The menu bar panel as one sheet of Liquid Glass, as macOS draws its own menus (macOS 26): the desktop bends through
    /// the whole panel. The glass carries its own tint (a breath of black in dark, none in light); the window's near-opaque
    /// page colour would turn it to paper. Before macOS 26: the floating card as it was.
    @ViewBuilder func menuGlass() -> some View {
        if #available(macOS 26, *) {
            let shape = RoundedRectangle(cornerRadius: Look.cardRadius, style: .continuous)
            background(PanelWindowClear())
                .glassEffect(.regular.tint(Look.menuTint), in: shape)
        } else {
            floatingCard()
        }
    }
}

extension Look {
    /// The panel's glass tint: black at 10% in dark, none in light.
    static let menuTint = Color(
        nsColor: NSColor(name: nil) {
            $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor.black.withAlphaComponent(0.10) : .clear
        })
}

/// The panel's window goes clear, so nothing paints behind the glass. Applied on every update: SwiftUI may repaint it.
private struct PanelWindowClear: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { [weak view] in Self.clear(view?.window) }
        return view
    }
    func updateNSView(_ view: NSView, context: Context) { Self.clear(view.window) }
    private static func clear(_ window: NSWindow?) {
        window?.isOpaque = false
        window?.backgroundColor = .clear
    }
}

/// A section of the panel: its rows under a small muted header (none for the first), the hairline above it.
struct PanelSection<Content: View, Trailing: View>: View {
    var title: String?
    @ViewBuilder var content: Content
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelRule().padding(.bottom, Space.pair)
            if let title {
                SectionHeader(title: title) { trailing() }
                    .frame(height: Look.panelRow - Space.line)
                    .padding(.horizontal, Space.pair)
            }
            content
        }
    }
}

extension PanelSection where Trailing == EmptyView {
    init(title: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, content: content) { EmptyView() }
    }
}

/// The hairline between sections: Raycast's separator, white at 10%, the panel's full width.
struct PanelRule: View {
    var body: some View {
        Rectangle().fill(Look.inkHairline).frame(height: 1).padding(.horizontal, -Look.panelEdge).accessibilityHidden(true)
    }
}

/// One row: symbol or picture, words, what is at its end. White at 5% under the pointer, 8 pt corners, as a Raycast row.
/// With an action the whole row is the button.
struct PanelRow<Leading: View, Trailing: View>: View {
    var title: String
    var action: (() -> Void)?
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: (_ hovered: Bool) -> Trailing
    @State private var hovered = false

    var body: some View {
        let row = HStack(spacing: Space.pair) {
            leading.frame(width: Look.panelIcon, height: Look.panelIcon).foregroundStyle(Look.warmMuted)
            Text(title).foregroundStyle(Look.warmInk).lineLimit(1)
            Spacer(minLength: Space.pair)
            // What is at the end stays whole; a long title truncates instead.
            trailing(hovered).fixedSize()
        }
        .panelBand(hovered: $hovered)

        if let action {
            Button(action: action) { row }.buttonStyle(.plain).accessibilityLabel(title)
        } else {
            row
        }
    }
}

extension PanelRow where Leading == PanelSymbol {
    /// `hue`: the colour of what a reading measures, as on Status; nil keeps the row's own grey.
    init(
        _ title: String, symbol: String, hue: Color? = nil, action: (() -> Void)? = nil,
        @ViewBuilder trailing: @escaping (_ hovered: Bool) -> Trailing
    ) {
        self.init(title: title, action: action, leading: { PanelSymbol(name: symbol, hue: hue) }, trailing: trailing)
    }
}

extension PanelRow where Leading == PanelSymbol, Trailing == EmptyView {
    init(_ title: String, symbol: String, action: (() -> Void)? = nil) {
        self.init(title: title, action: action, leading: { PanelSymbol(name: symbol) }, trailing: { _ in EmptyView() })
    }
}

extension View {
    /// A panel row's band: its height and inset, white at 5% while `hovered`, which the band itself keeps.
    func panelBand(hovered: Binding<Bool>) -> some View { modifier(PanelBand(hovered: hovered)) }

    /// A line of facts in the panel: Raycast's secondary words at 11 pt. `detail()` grew to 12 pt for pages; the panel's
    /// one-line facts keep the tight size so the Mac's facts and its uptime fit the 340 pt width.
    func panelNote() -> some View { font(Type.small).foregroundStyle(Look.warmMuted) }

    /// A row that opens its menu of actions when clicked, as a Raycast row opens its action panel: no capsule, no arrow.
    func panelMenu() -> some View { menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden) }
}

private struct PanelBand: ViewModifier {
    @Binding var hovered: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Look.rowRadius, style: .continuous)
        content
            .padding(.horizontal, Space.pair)
            .frame(maxWidth: .infinity, minHeight: Look.panelRow, maxHeight: Look.panelRow)
            .background(hovered ? Look.warmHoverRow : .clear, in: shape)
            .contentShape(shape)
            .onHover { hovered = $0 }
            .moves(with: hovered, Motion.quick)
    }
}

/// A switch at a panel row's end: macOS's own, at the row's size.
struct PanelSwitch: View {
    var title: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.mini)
    }
}

struct PanelSymbol: View {
    var name: String
    var hue: Color?

    var body: some View {
        let symbol = Image(systemName: name).font(Type.small).accessibilityHidden(true)
        if let hue { symbol.foregroundStyle(hue) } else { symbol }
    }
}

/// A reading's trailing part: its chart, then its value, in the reading's tone (white, `Look.bad` when it warns).
struct PanelReading<Chart: View>: View {
    var value: String
    var tone = Look.warmInk
    @ViewBuilder var chart: Chart

    var body: some View {
        HStack(spacing: Space.item) {
            chart.frame(width: Look.panelSpark.width, height: Look.panelSpark.height)
            Text(value).foregroundStyle(tone).monospacedDigit().lineLimit(1)
                .frame(width: Look.panelReading, alignment: .trailing)
        }
    }
}

/// The last readings as a bare line: no plate and no wash under it, as Raycast draws a sparkline on glass. The readings
/// so far fill the width, so a panel just opened shows a line, not a hook at the right edge.
struct PanelSpark: View {
    var values: [Double]
    var top: Double?
    var tone: Color

    var body: some View {
        Canvas { context, size in
            guard !values.isEmpty else { return }
            let peak = max(top ?? (values.max() ?? 0) * 1.25, 0.000_001)
            // A single reading is a level: drawn the width across.
            let shown = values.count == 1 ? [values[0], values[0]] : values
            // The stroke's half width at top and bottom, so a peak is never shaved.
            let inset = Look.chartStroke
            let box = CGSize(width: size.width, height: size.height - 2 * inset)
            let points = sparkPoints(values: shown, peak: peak, size: box, span: shown.count - 1).map { CGPoint(x: $0.x, y: $0.y + inset) }
            var line = Path()
            line.addLines(points)
            context.stroke(line, with: .color(tone), style: StrokeStyle(lineWidth: Look.chartStroke, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

/// How full, as a thin line in the reading's hue on the same hue dimmed, round ends that stay round.
struct PanelMeter: View {
    var value: Double
    var tone: Color

    var body: some View {
        GeometryReader { box in
            ZStack(alignment: .leading) {
                Capsule().fill(Hue.track(tone))
                Capsule().fill(tone).frame(width: max(Look.panelMeter, box.size.width * min(1, max(0, value))))
            }
            .frame(height: Look.panelMeter)
            .frame(maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }
}

/// The foot: Raycast's action bar. White at 5% under a hairline, the way into the app at the left, the panel's
/// commands at the right, each with its key cap.
struct PanelActionBar<Leading: View, Trailing: View>: View {
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: Space.group) {
            leading
            Spacer(minLength: Space.line)
            trailing
        }
        // The words start where the rows' words start, 16 pt in.
        .padding(.horizontal, Look.inset)
        .frame(height: Look.panelBar)
        // A breath of ink, not the opaque lift: the glass shows through the foot too.
        .background(Look.warmHoverRow)
        .overlay(alignment: .top) { Rectangle().fill(Look.inkHairline).frame(height: 1) }
    }
}

/// A command in the action bar: its words, then its key cap. Words brighten under the pointer.
struct PanelCommand: View {
    var title: String
    var keys: String?
    var action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.line + Space.line / 2) {
                Text(title).font(Type.subNav).lineLimit(1)
                    .foregroundStyle(hovered ? Look.warmInk : Look.warmMuted)
                if let keys { KeyCap(keys: keys) }
            }
            .fixedSize()
            .frame(height: Look.panelRow)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .moves(with: hovered, Motion.quick)
        .accessibilityLabel(title)
    }
}
