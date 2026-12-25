import SwiftUI

/// The Status cards' charts: neutral lines and bars on the card, a faint wash under a line, status colours
/// only where the card warns. Every chart draws its newest reading at the right edge, `statusCardChartHeight`
/// tall unless a caller says otherwise.

/// Points for a sparkline: values right-aligned in `span` slots, scaled 0...peak. The one scale every
/// sparkline here and in `Trend` shares.
func sparkPoints(values: [Double], peak: Double, size: CGSize, span: Int) -> [CGPoint] {
    let step = size.width / Double(max(1, span))
    return values.enumerated().map { i, v in
        CGPoint(
            x: size.width - step * Double(values.count - 1 - i),
            y: 1.5 + (size.height - 3) * (1 - min(1, max(0, v / peak))))
    }
}

/// The wash under a sparkline: the line closed down to the bottom edge from `startX`.
func sparkAreaPath(_ line: Path, startX: CGFloat, size: CGSize) -> Path {
    var area = line
    area.addLine(to: CGPoint(x: size.width, y: size.height))
    area.addLine(to: CGPoint(x: startX, y: size.height))
    area.closeSubpath()
    return area
}

/// The last readings as a line with a faint fill under it. `top` pins the scale (1 for a share); nil scales to
/// a little above the largest value shown.
struct Sparkline: View {
    var values: [Double]
    var top: Double?
    var tone = Look.warmInk
    var fillOpacity = 0.05
    var height: CGFloat = Look.statusCardChartHeight

    var body: some View {
        Canvas { context, size in
            guard !values.isEmpty else { return }
            let peak = max(top ?? (values.max() ?? 0) * 1.25, 0.000_001)
            let points = sparkPoints(values: values, peak: peak, size: size, span: max(1, values.count - 1))
            var line = Path()
            let startX: CGFloat = values.count == 1 ? 0 : points[0].x
            if values.count == 1 {
                line.move(to: CGPoint(x: 0, y: points[0].y))
            } else {
                line.move(to: points[0])
            }
            for point in points.dropFirst() { line.addLine(to: point) }
            if fillOpacity > 0 {
                context.fill(sparkAreaPath(line, startX: startX, size: size), with: .color(tone.opacity(fillOpacity)))
            }
            context.stroke(line, with: .color(tone), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// The last readings as a line whose wash fades from the line to nothing at the bottom, both in the card's hue.
struct FadingSparkline: View {
    var values: [Double]
    var top: Double?
    var tone: Color
    var fillOpacity = 0.28
    var height: CGFloat = Look.statusCardChartHeight

    var body: some View {
        Canvas { context, size in
            guard let line = sparkLine(values, top: top, size: size) else { return }
            context.fill(
                line.area,
                with: .linearGradient(
                    Gradient(colors: [tone.opacity(fillOpacity), tone.opacity(0)]),
                    startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: size.height)))
            context.stroke(line.path, with: .color(tone), style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// A sparkline's line and the area under it, or nil with no readings. One reading is drawn from the left edge.
private func sparkLine(_ values: [Double], top: Double?, size: CGSize) -> (path: Path, area: Path)? {
    guard !values.isEmpty else { return nil }
    let peak = max(top ?? (values.max() ?? 0) * 1.25, 0.000_001)
    let points = sparkPoints(values: values, peak: peak, size: size, span: max(1, values.count - 1))
    var line = Path()
    let startX: CGFloat = values.count == 1 ? 0 : points[0].x
    line.move(to: values.count == 1 ? CGPoint(x: 0, y: points[0].y) : points[0])
    for point in points.dropFirst() { line.addLine(to: point) }
    return (line, sparkAreaPath(line, startX: startX, size: size))
}

/// Down and up together, in two tones so the pair reads apart: download in the card's hue, upload the muted grey,
/// both on one scale. The card's footer legends them with arrows.
struct DualSparkline: View {
    var tone: Color
    var down: [Double]
    var up: [Double]
    /// The shared top edge, worked out by the model that cached the series; nil computes it here.
    var peak: Double?
    var height: CGFloat = Look.statusCardChartHeight

    var body: some View {
        Canvas { context, size in
            let top = max(peak ?? (down + up).max() ?? 0, 1)
            func draw(_ values: [Double], _ color: Color) {
                guard !values.isEmpty else { return }
                let points = sparkPoints(values: values, peak: top, size: size, span: max(1, values.count - 1))
                var line = Path()
                line.move(to: points[0])
                for point in points.dropFirst() { line.addLine(to: point) }
                context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
            draw(up, Look.statusMuted)
            draw(down, tone)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// One column per core: a quiet track the chart's whole height, and in it the bar in the card's hue, rising with how
/// busy the core is. `efficiency` (the first bars) is kept for callers.
struct CoreBars: View {
    var values: [Double]
    var efficiency: Int
    var tone: Color
    var height: CGFloat = Look.statusCardChartHeight

    var body: some View {
        Canvas { context, size in
            for column in Self.columns(values, in: size) {
                for (rect, color) in [(column.track, Look.meterTrack), (column.bar, tone)] {
                    let radius = min(Look.columnRadius, rect.width / 2, rect.height / 2)
                    context.fill(Path(roundedRect: rect, cornerRadius: radius), with: .color(color))
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    /// Each core's column and the bar standing in it. The first column starts on the card's left line and the last ends
    /// on its right one. A bar's height is its load alone: only a core doing almost nothing is drawn taller than it is,
    /// to be seen at all.
    nonisolated static func columns(_ values: [Double], in size: CGSize) -> [(track: CGRect, bar: CGRect)] {
        guard !values.isEmpty else { return [] }
        let count = CGFloat(values.count)
        let width = min(Look.columnMost, max(2, size.width / (count + (count - 1) * (1 / Look.columnShare - 1))))
        let step = values.count > 1 ? (size.width - width) / (count - 1) : 0
        return values.enumerated().map { i, v in
            let x = CGFloat(i) * step
            let h = v > 0 ? max(Look.columnLeast, size.height * min(1, v)) : 0
            return (CGRect(x: x, y: 0, width: width, height: size.height), CGRect(x: x, y: size.height - h, width: width, height: h))
        }
    }
}

/// How full something is, as a row of ticks: each part takes its ticks from the left, the rest stay quiet. Parts are
/// shares of the whole, in order.
struct TickMeter: View {
    var parts: [(value: Double, tone: Color)]
    var height: CGFloat = Look.statusMeterHeight

    var body: some View {
        Canvas { context, size in
            let count = Self.count(size.width)
            // The ticks span the width exactly: what is left over goes between them.
            let step = count > 1 ? (size.width - Look.meterTick) / CGFloat(count - 1) : 0
            let tones = Self.tones(parts, count: count)
            for i in 0..<count {
                let tick = CGRect(x: CGFloat(i) * step, y: 0, width: Look.meterTick, height: size.height)
                context.fill(Path(roundedRect: tick, cornerRadius: Look.meterTick / 2), with: .color(tones[i] ?? Look.meterTrack))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    static func count(_ width: CGFloat) -> Int {
        max(1, Int((width + Look.meterTickGap) / (Look.meterTick + Look.meterTickGap)))
    }

    /// Each tick's tone, nil where nothing fills it. A part that is there always shows one tick, however small, and a
    /// meter that is not full keeps its last tick empty.
    nonisolated static func tones(_ parts: [(value: Double, tone: Color)], count: Int) -> [Color?] {
        let live = parts.filter { $0.value > 0 }
        let room = live.reduce(0) { $0 + $1.value } >= 1 ? count : max(1, count - 1)
        var out: [Color?] = []
        var sum = 0.0
        for (i, part) in live.enumerated() {
            sum += part.value
            // The parts still to come keep a tick each.
            let share = min(room - (live.count - 1 - i), Int((min(1, sum) * Double(count)).rounded()))
            let end = min(room, max(out.count + 1, share))
            while out.count < end { out.append(part.tone) }
        }
        return out + Array(repeating: nil, count: max(0, count - out.count))
    }
}

/// The one arc: a share filling clockwise from the top on a faint track. Health's gauge, a Bluetooth
/// device's charge, and the store's progress ring all draw it.
struct StatusArc: View {
    /// 0...1, clamped.
    var value: Double
    var tone: Color
    var lineWidth: CGFloat
    var track: Color

    /// A stroke straddles its circle: stepped in by half, it stays inside the size given and off its neighbours.
    private var circle: some InsettableShape { Circle().inset(by: lineWidth / 2) }

    var body: some View {
        ZStack {
            circle.stroke(track, lineWidth: lineWidth)
            circle
                .trim(from: 0, to: min(1, max(0, value)))
                .stroke(tone, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .accessibilityHidden(true)
    }
}

/// The colour of a connected Bluetooth device's charge, in the menu bar panel.
enum AccessoryRingBadge {
    /// Charging draws the ring in battery green. Otherwise it is sky until the charge is
    /// low, then red; the arc's length shows the charge either way.
    static func tone(for ring: AccessoryRing) -> Color {
        if ring.charging { return Look.statusBatteryGreen }
        return charge(ring.percent)
    }

    /// A device running on its battery. Low is where the Battery card warns too.
    static func charge(_ percent: Int) -> Color { percent < 15 ? Look.bad : Hue.sky }
}
