import SwiftUI

// Status: cards told from the page by tone alone, every one the same shape: what it is and how it is doing on the
// left, its number on the right, a chart with no box around it, then what the number is made of in three rows
// (docs/design.md, Parts).
// The page gradient is the Shell's; these are only the cards and their charts that sit on it.

/// One metric card. `subtitle` is the grey line under the name, `number` and `unit` stand at its right, `rows` are the
/// names and amounts at the foot (`StatusCardRows`), so every card on the page reads the same way.
struct StatusCard<Chart: View, Rows: View>: View {
    var symbol: String
    var title: String
    var subtitle = ""
    var number: String
    var unit = ""
    var tone = Look.warmInk
    /// The symbol's colour: the hue of what the card measures.
    var hue = Look.statusLabelTone
    /// What the title opens when the pointer rests on it or it is clicked: the readings behind the card's number.
    var details: [StatusDetail] = []
    /// One small action after the subtitle: Clean what the disk can lose.
    var link: StatusLink?
    /// Before the first reading: quiet blocks stand where the number and the rows will be (a subtitle given still shows:
    /// "Measuring…"). The caller draws its chart's own stand-in. A dash is kept for a reading this Mac does not have.
    var busy = false
    @ViewBuilder var chart: Chart
    @ViewBuilder var rows: Rows

    /// The number as drawn: the reading, or a quiet dash where there is none yet. Never empty, never cut.
    private var shownNumber: String { number.isEmpty ? "\u{2013}" : number }

    /// Whether the unit belongs beside the number: only when there is a number for it to belong to.
    private var showsUnit: Bool { !unit.isEmpty && shownNumber != "\u{2014}" && shownNumber != "\u{2013}" }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.item) {
            header
            chart.frame(height: Look.statusCardChartHeight, alignment: .center)
            VStack(spacing: 0) {
                if busy { StatusSkeletonRows() } else { rows }
            }
            // The rows keep their room when there are fewer, so cards side by side stay in step.
            .frame(maxWidth: .infinity, minHeight: Look.statusRowHeight * 3, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(Space.group)
        .cardSurface(Look.inkSurface, radius: Look.cardRadius)
        // The token is the card's height, not a suggestion: content taller than it must not stretch the
        // card past its row-mates' edges.
        .frame(maxHeight: Look.statusCardHeight)
        .clipped()
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: Space.pair) {
            Image(systemName: symbol).font(Type.statusSymbol).foregroundStyle(hue)
                .frame(width: Look.statusSymbolSlot).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                StatusDetailsButton(details: details, card: title) { _ in
                    Text(title).statusLabel().foregroundStyle(Look.warmInk).lineLimit(1)
                }
                HStack(spacing: Space.pair) {
                    // The words give way first; the action after them never does.
                    Text(subtitle.isEmpty ? " " : subtitle).font(Type.small).foregroundStyle(Look.statusLabelTone)
                        .monospacedDigit().lineLimit(1).help(subtitle)
                    if let link, !busy { StatusLinkButton(link: link) }
                }
            }
            Spacer(minLength: Space.pair)
            if busy {
                SkeletonBar(size: Look.skeletonNumber)
                    .accessibilityHidden(false)
                    .accessibilityElement()
                    .accessibilityLabel(L10n.t("Measuring…"))
            } else {
                HStack(alignment: .firstTextBaseline, spacing: Space.line) {
                    Text(shownNumber).font(Type.statusNumber).foregroundStyle(tone)
                    // A unit never stands alone: until a reading earns one, the dash is the whole number.
                    if showsUnit { Text(unit).font(Type.small).foregroundStyle(Look.statusLabelTone) }
                }
                .monospacedDigit().lineLimit(1).fixedSize()
                .layoutPriority(1)
            }
        }
        .frame(height: Look.statusHeaderHeight)
    }
}

/// One row at a card's foot: a small picture, a name that gives way first, an action on what the row names, its amount.
struct StatusRowLine<Mark: View>: View {
    var name: String
    var value: String
    var help = ""
    var tone = Look.warmInk
    var link: StatusLink?
    @ViewBuilder var mark: Mark

    var body: some View {
        HStack(spacing: Space.pair) {
            mark.font(Type.small).foregroundStyle(Look.statusLabelTone)
                .frame(width: Look.statusSymbolSlot).accessibilityHidden(true)
            Text(name).foregroundStyle(Look.statusLabelTone).truncationMode(.middle)
            Spacer(minLength: Space.pair)
            if let link { StatusLinkButton(link: link) }
            Text(value).foregroundStyle(tone).monospacedDigit().fixedSize()
        }
        .font(Type.small)
        .lineLimit(1)
        .frame(height: Look.statusRowHeight)
        .help(help.isEmpty ? name : help)
        .accessibilityHint(help)
        .accessibilityElement(children: .contain)
    }
}

/// Three rows' worth of blocks. Names differ in length, so their blocks do too.
struct StatusSkeletonRows: View {
    var body: some View {
        ForEach(0..<3, id: \.self) { row in
            HStack {
                SkeletonBar(width: Look.skeletonLine.width - CGFloat(row * 37 % 60), height: Look.skeletonLine.height)
                Spacer(minLength: Space.pair)
                SkeletonBar(width: Look.skeletonLine.width / 3, height: Look.skeletonLine.height)
            }
            .frame(height: Look.statusRowHeight)
        }
        .accessibilityHidden(true)
    }
}

/// A block where words or a chart will be once they are read. One soft light crosses every block on the page in step,
/// so the page reads as loading and not as empty. Still when the Mac asks for less motion.
struct SkeletonBar: View {
    /// Nil fills the width it is given.
    var width: CGFloat?
    var height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still

    init(width: CGFloat? = nil, height: CGFloat) {
        self.width = width
        self.height = height
    }

    init(size: CGSize) { self.init(width: size.width, height: size.height) }

    var body: some View {
        RoundedRectangle(cornerRadius: min(Look.control, height / 2), style: .continuous)
            .fill(Look.meterTrack)
            .overlay { if !still { SkeletonLight() } }
            .clipShape(RoundedRectangle(cornerRadius: min(Look.control, height / 2), style: .continuous))
            .frame(maxWidth: width ?? .infinity)
            .frame(height: height)
            .accessibilityHidden(true)
    }
}

/// The light on a `SkeletonBar`. Each block shows its own part of one page-wide sweep: the light's path is measured from
/// the page's leading edge, not the block's, so blocks above each other light up together. One repeating animation run
/// by the render server, as `ProgressRing` does; the block's place is a second offset, so scrolling never restarts it.
private struct SkeletonLight: View {
    @State private var crossed = false

    var body: some View {
        GeometryReader { box in
            LinearGradient(colors: [.clear, Look.skeletonLight, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: Look.skeletonLightWidth)
                .offset(x: crossed ? Look.pageWidth : -Look.skeletonLightWidth)
                .animation(Motion.sweep.repeatForever(autoreverses: false), value: crossed)
                .offset(x: -box.frame(in: .named(Look.skeletonSpace)).minX)
        }
        .onAppear { crossed = true }
    }
}

/// One row of a chip's hover panel: a name, its reading, and a quieter word after it ("93°C · Max 99°C").
struct StatusDetail: Identifiable {
    var label: String
    var value: String
    var more = ""
    var id: String { label }

    init(_ label: String, _ value: String, more: String = "") {
        self.label = label
        self.value = value
        self.more = more
    }
}

/// The title that opens a card's readings: when the pointer rests on it, and by a click, the keyboard or
/// VoiceOver. A click keeps the panel open after the pointer leaves. `label` is told when to light up. With no
/// readings it is only the label. A popover, so it can hang past the card's clipped edge.
private struct StatusDetailsButton<Label: View>: View {
    var details: [StatusDetail]
    @ViewBuilder var label: (Bool) -> Label
    /// Open from the start when `CLM_DETAILS` names this card ("CPU"), for screenshots.
    @State private var open: Bool
    @State private var kept = false
    @State private var hovered = false
    /// When a kept panel last closed. The press that closes it also reaches the button, which must not open it again.
    @State private var closed = Date.distantPast

    init(details: [StatusDetail], card: String, @ViewBuilder label: @escaping (Bool) -> Label) {
        self.details = details
        self.label = label
        _open = State(initialValue: !details.isEmpty && ProcessInfo.processInfo.environment["CLM_DETAILS"] == card)
    }

    var body: some View {
        if details.isEmpty {
            label(false)
        } else {
            Button {
                guard Date.now.timeIntervalSince(closed) > 0.5 else { return }
                kept.toggle()
                open = kept
            } label: {
                label(hovered || open).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { inside in
                hovered = inside
                if !kept { open = inside }
            }
            .onChange(of: open) { _, on in
                guard !on, kept else { return }
                kept = false
                closed = .now
            }
            .popover(isPresented: $open, arrowEdge: .bottom) {
                // Opened by the pointer, a press keeps the panel instead of closing it.
                StatusDetailsPanel(details: details).interactiveDismissDisabled(!kept)
            }
            .accessibilityHint(details.map { "\($0.label) \($0.value) \($0.more)" }.joined(separator: ", "))
        }
    }
}

/// Names on the left, readings on the right, the quieter word after a reading.
struct StatusDetailsPanel: View {
    var details: [StatusDetail]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: Space.item, verticalSpacing: Space.pair) {
            ForEach(details) { row in
                GridRow {
                    Text(row.label).foregroundStyle(Look.statusLabelTone)
                    HStack(spacing: Space.line) {
                        Text(row.value).font(Type.statusDetail).foregroundStyle(Look.warmInk)
                        if !row.more.isEmpty {
                            Text("· " + row.more).foregroundStyle(Look.statusLabelTone)
                        }
                    }
                    .monospacedDigit()
                }
            }
        }
        .font(Type.small)
        .lineLimit(1)
        .fixedSize()
        .padding(Space.item)
    }
}

/// A card's one action: a word, what it does on hover, and the work.
struct StatusLink {
    var title: String
    var help: String
    var action: () -> Void
}

/// The link after a card's subtitle or on a row: the card's ink, semibold, quiet until the pointer is on it. Only its tone
/// changes on hover; nothing moves.
private struct StatusLinkButton: View {
    var link: StatusLink
    @State private var hovered = false

    var body: some View {
        Button(link.title, action: link.action)
            .buttonStyle(.plain)
            .font(Type.statusLink)
            .foregroundStyle(hovered ? Look.warmInk : Look.statusLabelTone)
            .lineLimit(1)
            .fixedSize()
            .onHover { hovered = $0 }
            .help(link.help)
            .accessibilityHint(link.help)
    }
}

extension View {
    /// A switch on: a muted green, on Startup's switches.
    func statusToggle() -> some View { tint(Look.statusToggleOn) }

    /// A Status card's name and the process table's column heads: sentence case, medium and quiet, so the number under
    /// it leads. Every one goes through here.
    func statusLabel() -> some View {
        font(Type.statusLabel)
    }
}
