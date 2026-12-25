import SwiftUI

/// The colours that say what kind of thing something is, on a page that is otherwise black, white and grey. One flat
/// hue per kind, the same everywhere it shows: apps are blue on Status and in Space alike. A kind's symbol, chart and
/// share of a bar take its hue; its words, its number and its card never do.
/// `Look.warn` and `Look.bad` outrank a hue: what needs a look drops its own colour and takes theirs. So no kind is
/// yellow, orange or red: `amber` is only for what waits on a decision.
enum Hue {
    static let blue = pair((0.082, 0.365, 0.988), (0.200, 0.573, 1.000))
    static let sky = pair((0.000, 0.518, 0.820), (0.000, 0.737, 1.000))
    static let teal = pair((0.000, 0.588, 0.537), (0.000, 0.835, 0.745))
    static let green = pair((0.000, 0.580, 0.220), (0.020, 0.875, 0.447))
    static let lime = pair((0.330, 0.580, 0.000), (0.604, 0.902, 0.000))
    static let amber = pair((0.750, 0.440, 0.000), (1.000, 0.725, 0.000))
    static let indigo = pair((0.310, 0.270, 0.900), (0.545, 0.561, 1.000))
    static let pink = pair((0.902, 0.000, 0.463), (0.984, 0.392, 0.714))
    static let purple = pair((0.596, 0.063, 0.980), (0.761, 0.478, 1.000))

    /// The empty part of a ring or a bar: its own hue, dimmed, so the whole shape belongs to its card.
    static func track(_ hue: Color) -> Color { hue.opacity(0.20) }

    /// The map's fills, by rank and not by kind (any folder can be any size): largest first, neighbours far apart in
    /// hue. Flat pastels under ink words, the same in light and dark (the owner's picture, 2026-12-24). `huesRead`
    /// holds the words at 4.5:1.
    static let map: [Color] = [
        Color(.sRGB, red: 0.957, green: 0.737, blue: 0.663),  // peach
        Color(.sRGB, red: 0.976, green: 0.855, blue: 0.600),  // butter
        Color(.sRGB, red: 0.682, green: 0.898, blue: 0.761),  // mint
        Color(.sRGB, red: 0.816, green: 0.773, blue: 0.976),  // lavender
        Color(.sRGB, red: 0.659, green: 0.843, blue: 0.957),  // sky
        Color(.sRGB, red: 0.957, green: 0.733, blue: 0.835),  // rose
        Color(.sRGB, red: 0.835, green: 0.902, blue: 0.616),  // lime
        Color(.sRGB, red: 0.620, green: 0.878, blue: 0.867),  // aqua
        Color(.sRGB, red: 0.918, green: 0.800, blue: 0.690),  // sand
    ]

    private typealias RGB = (CGFloat, CGFloat, CGFloat)
    private static func pair(_ light: RGB, _ dark: RGB) -> Color { AppearancePair(light: light, dark: dark).color }
}
