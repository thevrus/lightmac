import AppKit
import SwiftUI

/// Pointing at a Status chart: a thin upright line and a dot on the reading under the pointer, as Raster draws it
/// (github.com/izadoesdev/raster, MIT; the idea only). The card says who made the chart rise at that moment.
/// Only the pointer moves anything; leaving the chart puts the card back as it was. Option-click holds the busiest
/// reading until a plain click or the pointer leaving lets go, as Raster's Option-click does.
struct ChartPointer<Chart: View>: View {
    /// The readings the chart draws, oldest first, right-aligned the way `sparkPoints` lays them.
    var values: [Double]
    /// The chart's top edge, as the chart itself scales.
    var peak: Double
    /// Readings back from the newest, so a still pointer stays on the same second while the minute fills.
    @Binding var pointed: Int?
    @ViewBuilder var chart: Chart

    var body: some View {
        chart
            .overlay {
                Canvas { context, size in
                    guard let back = pointed, values.count > 1, values.indices.contains(values.count - 1 - back) else { return }
                    let index = values.count - 1 - back
                    let points = sparkPoints(values: values, peak: max(peak, 0.000_001), size: size, span: values.count - 1)
                    let point = points[index]
                    var line = Path()
                    line.move(to: CGPoint(x: point.x, y: 1))
                    line.addLine(to: CGPoint(x: point.x, y: size.height - 1))
                    context.stroke(line, with: .color(Look.warmInk.opacity(0.35)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
                    let dot = CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6)
                    context.fill(Path(ellipseIn: dot), with: .color(Look.warmInk))
                }
                .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    if !held { pointed = back(at: location.x) }
                case .ended:
                    held = false
                    pointed = nil
                }
            }
            .gesture(
                TapGesture().modifiers(.option).onEnded {
                    guard let peak = peakBack(values) else { return }
                    held = true
                    pointed = peak
                }
            )
            // A plain click lets go; the Option-click above fires this one too, so it checks the key itself.
            .simultaneousGesture(
                TapGesture().onEnded {
                    if !NSEvent.modifierFlags.contains(.option) { held = false }
                }
            )
            // Held on the peak, it stays on the peak as new readings arrive and the minute slides left.
            .onChange(of: values) {
                if held { pointed = peakBack(values) }
            }
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: {
                width = $0
            }
    }

    @State private var width: CGFloat = 0
    /// Holding the busiest reading after an Option-click: the pointer's moves leave it in place.
    @State private var held = false

    /// The reading nearest the pointer, counted back from the newest at the right edge, one slot per reading.
    private func back(at x: CGFloat) -> Int? {
        guard values.count > 1, width > 0 else { return values.isEmpty ? nil : 0 }
        let step = width / CGFloat(values.count - 1)
        return max(0, min(values.count - 1, Int(((width - x) / step).rounded())))
    }
}

/// The busiest reading, counted back from the newest; the first of equal peaks, so the rise before it shows. Nil with
/// no readings.
func peakBack(_ values: [Double]) -> Int? {
    guard let top = values.max(), let first = values.firstIndex(of: top) else { return nil }
    return values.count - 1 - first
}
