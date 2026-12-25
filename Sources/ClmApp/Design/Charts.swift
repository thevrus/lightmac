import SwiftUI

// What draws a number: a reading with its small chart, and a tile of the map. Each repeats what the words beside it say.

struct GaugeRow<Chart: View>: View {
    var symbol: String
    var title: String
    var note: String
    var value: String
    var tone = Look.ink
    @ViewBuilder var chart: Chart

    var body: some View {
        HStack(spacing: Space.pair) {
            RowIcon(symbol)
            LabeledContent {
                HStack(spacing: Space.group) {
                    Group { chart }.frame(minWidth: Look.panelChartMin, maxWidth: Look.panelChart)
                    Text(value).foregroundStyle(tone).fixedSize().frame(width: Look.panelValue, alignment: .trailing)
                }
            } label: {
                // A name is short and always whole ("Free Space", not "Fre…pace"): the chart beside it gives way.
                Text(title).lineLimit(1).fixedSize()
            }
        }
        .help(note)
        .accessibilityElement(children: .combine)
    }
}

private struct ChartBox<Drawing: View>: View {
    @ViewBuilder var drawing: Drawing

    var body: some View {
        drawing
            .frame(height: Look.chartHeight)
            .background(Look.block)
            .clipShape(RoundedRectangle(cornerRadius: Look.rowRadius, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// The last readings as a filled line. The newest is at the right edge; what is not known yet stays empty at the left.
struct Trend: View {
    var values: [Double]
    var room: Int
    var top: Double?
    var tone: Color

    var body: some View {
        ChartBox {
            Canvas { context, size in
                let shown = Array(values.suffix(room))
                guard !shown.isEmpty else { return }
                let peak = max(top ?? (shown.max() ?? 0) * 1.25, 0.000_001)
                let points = sparkPoints(values: shown, peak: peak, size: size, span: max(1, room - 1))
                // One reading is a step wide, so the first second already shows its level.
                let step = size.width / Double(max(1, room - 1))
                let start = points.count == 1 ? CGPoint(x: size.width - step, y: points[0].y) : points[0]
                var line = Path()
                line.addLines([start] + points)
                context.fill(sparkAreaPath(line, startX: start.x, size: size), with: .color(tone.opacity(0.22)))
                context.stroke(line, with: .color(tone), style: StrokeStyle(lineWidth: Look.chartStroke, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

struct Meter: View {
    var value: Double
    var tone: Color

    /// Two tones: a faint track the full width and the filled part in the tone, 6 pt, round ends.
    var body: some View {
        GeometryReader { box in
            ZStack(alignment: .leading) {
                Capsule().fill(Look.meterTrack)
                Capsule().fill(tone).frame(width: max(Look.meterHeight, box.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: Look.meterHeight)
        .accessibilityHidden(true)
    }
}

/// How the disk is used, as About This Mac draws it: the parts from the left, free space empty at the right. One
/// line under it names each part that has a name, and what is free.
struct StorageBar: View {
    struct Part: Identifiable {
        /// Nil: drawn, not named in the line under the bar.
        var name: String?
        var bytes: UInt64
        var tone: Color
        var chosen = true
        var id: String { name ?? "other" }
    }

    var parts: [Part]
    /// Nil where the card already says what is free (Status's Storage tile, at its top right).
    var free: UInt64?
    var total: UInt64

    var body: some View {
        let shown = parts.filter { $0.bytes > 0 }
        VStack(alignment: .leading, spacing: Space.line) {
            StorageStrip(parts: shown, total: total)
            // One line when it fits, else the parts on one line and what is free under them: the colors keep their names.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.item) {
                    keys(shown); if let freeLine { Text(freeLine).monospacedDigit() }
                }
                VStack(alignment: .leading, spacing: Space.line) {
                    HStack(spacing: Space.item) { keys(shown) }; if let freeLine { Text(freeLine).monospacedDigit() }
                }
                VStack(alignment: .leading, spacing: Space.line) {
                    ForEach(shown.filter { $0.name != nil }) { key($0) }; if let freeLine { Text(freeLine) }
                }
            }
            .font(Type.small)
            .foregroundStyle(Look.muted)
            .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            (shown.compactMap { p in p.name.map { "\($0) \(p.bytes.bytesText)" } } + [freeLine].compactMap { $0 })
                .joined(separator: ", "))
    }

    private var freeLine: String? { free.map { "\($0.bytesText) free of \(total.bytesText)" } }

    private func keys(_ shown: [Part]) -> some View {
        ForEach(shown.filter { $0.name != nil }) { key($0) }
    }

    private func key(_ part: Part) -> some View {
        HStack(spacing: Space.line) {
            Group {
                if part.chosen { Circle().fill(part.tone) } else { Circle().strokeBorder(part.tone, lineWidth: Look.chartStroke) }
            }
            .frame(width: Look.legendDot, height: Look.legendDot)
            Text("\(part.name ?? "") \(part.bytes.bytesText)").monospacedDigit()
        }
    }
}

/// The pieces of a `StorageBar` with no words under them, for a card whose own rows name the parts (Status's Storage).
struct StorageStrip: View {
    var parts: [StorageBar.Part]
    var total: UInt64

    var body: some View {
        let shown = parts.filter { $0.bytes > 0 }
        GeometryReader { box in
            // Each part is a piece of its own with a gap after it, and free space is the last piece.
            let room = max(0, box.size.width - CGFloat(shown.count) * Look.storageGap)
            HStack(spacing: Look.storageGap) {
                ForEach(shown) { part in
                    Self.fill(part).frame(width: max(Look.storageGap, room * CGFloat(Double(part.bytes) / Double(max(total, 1)))))
                }
                Self.piece.fill(Look.meterTrack)
            }
        }
        .frame(height: Look.storageBar)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(shown.compactMap { p in p.name.map { "\($0) \(p.bytes.bytesText)" } }.joined(separator: ", "))
    }

    /// A chosen part is filled; one left out is its own color as an outline, so it stays in its kind and still reads at 3:1.
    @ViewBuilder private static func fill(_ part: StorageBar.Part) -> some View {
        if part.chosen { piece.fill(part.tone) } else { piece.strokeBorder(part.tone, lineWidth: Look.chartStroke) }
    }

    private static let piece = RoundedRectangle(cornerRadius: Look.storagePartRadius, style: .continuous)
}

/// One tile of the map: its name and size at the bottom left, no picture (the list beside it has them). A tile with no
/// room for both shows its name alone; one too small for its whole name shows nothing, and the list and the tooltip
/// say it. Its tone's label is the words' color, so they read on the fill in light and dark.
struct MapTile: View {
    var name: String
    var value: String
    var tone = MapTone.rest
    var size: CGSize

    var body: some View {
        let fit = Self.fit(name, value, in: size)
        RoundedRectangle(cornerRadius: min(Look.mapRadius, min(size.width, size.height) / 4), style: .continuous).fill(tone.fill)
            .overlay(alignment: .bottomLeading) {
                if fit != .nothing {
                    VStack(alignment: .leading, spacing: Space.line) {
                        // It only breaks between words: `fit` turned away a tile where one word is too wide.
                        Text(name).lineLimit(2)
                        if fit == .both { Text(value).lineLimit(1) }
                    }
                    .font(Type.point)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(tone.label)
                    .padding(Self.inset)
                }
            }
            .help("\(name), \(value)")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(name), \(value)")
    }

    /// What a tile shows; neither word is ever cut off.
    enum Fit { case both, name, nothing }

    /// One inset for every tile, so the names in a column of tiles start on one line.
    static let inset = Space.item

    static func fit(_ name: String, _ value: String, in size: CGSize) -> Fit {
        let font = NSFont.systemFont(ofSize: NSFont.preferredFont(forTextStyle: .body).pointSize, weight: .medium)
        func width(_ text: String) -> CGFloat { measuredWordWidth(text, size: font.pointSize, weight: .medium) }
        let line = ceil(font.ascender - font.descender + font.leading) + 1
        let wide = size.width - 2 * inset
        let high = size.height - 2 * inset
        guard wide > 0, name.split(separator: " ").allSatisfy({ width(String($0)) <= wide }) else { return .nothing }
        var lines: CGFloat = 1
        var row = ""
        for word in name.split(separator: " ") {
            let next = row.isEmpty ? String(word) : row + " " + word
            if width(next) <= wide {
                row = next
            } else {
                lines += 1
                row = String(word)
            }
        }
        guard lines <= 2, lines * line <= high else { return .nothing }
        return width(value) <= wide && (lines + 1) * line + Space.line <= high ? .both : .name
    }
}
