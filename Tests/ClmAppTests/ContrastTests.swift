import AppKit
import SwiftUI
import Testing

@testable import ClmApp

/// Words read at WCAG AA on every surface they sit on, light and dark, and at 7:1 when the Mac asks for more contrast.
/// A symbol that means something needs 3:1. See docs/design.md. A test cannot make macOS's high-contrast appearance, so
/// the colors are worked out for each `Lighting` from the same parts the tokens use.
@Test(arguments: [(false, false), (true, false), (false, true), (true, true)])
func textReadsOnEverySurface(dark: Bool, high: Bool) throws {
    let look = Lighting(dark: dark, high: high)
    let system = try #require(NSAppearance(named: dark ? .darkAqua : .aqua))
    func grey(_ shade: Shade) -> NSColor { NSColor(white: shade.white(look), alpha: 1) }
    func colored(_ base: NSColor) -> NSColor { Look.readable(resolved(Color(nsColor: base), system), in: look) }
    let page = grey(.page)
    let grounds: [(String, NSColor)] = [
        ("page", page), ("chosen", grey(.chosen)), ("field", grey(.field)),
        ("block", over(resolved(Look.block, system), page)),
        // A colored word may also sit on a button's fill.
        ("press", over(resolved(Look.press, system), page)),
    ]
    let words: [(String, NSColor, CGFloat)] = [
        ("ink", resolved(Look.ink, system), 4.5), ("muted", grey(.muted), high ? 7 : 4.5), ("faint", grey(.faint), 3),
        ("link", colored(.controlAccentColor), high ? 7 : 4.5), ("warn", colored(.systemOrange), high ? 7 : 4.5),
        ("bad", colored(.systemRed), high ? 7 : 4.5),
    ]
    let colored: Set = ["link", "warn", "bad"]
    for (word, ink, least) in words {
        for (ground, back) in grounds where ground != "press" || colored.contains(word) {
            let ratio = Contrast.ratio(over(ink, back), back)
            #expect(ratio >= least, "\(word) on \(ground), dark \(dark), more contrast \(high): \(String(format: "%.2f", ratio)):1")
        }
    }
}

/// The theme's own words and marks, in light (macOS's light look) and dark: each reads on what it sits on. Grounds
/// are worked out over the page's opaque color, as the window shows them over a plain desktop.
@Test(arguments: [false, true])
func themeWordsRead(dark: Bool) throws {
    let system = try #require(NSAppearance(named: dark ? .darkAqua : .aqua))
    func c(_ color: Color) -> NSColor { resolved(color, system) }
    let page = c(Look.black)
    let card = over(c(Look.cardFill), page)
    let track = over(c(Look.inkTrack), page)
    let pairs: [(String, NSColor, NSColor, CGFloat)] = [
        ("ink on page", c(Look.warmInk), page, 7), ("ink on card", c(Look.warmInk), card, 7),
        ("muted on page", c(Look.warmMuted), page, 4.5), ("muted on card", c(Look.warmMuted), card, 4.5),
        ("pill words on track", c(Look.warmPillMuted), track, 4.5),
        ("primary words", c(Look.onPrimary), c(Look.primaryFill), 7),
        ("primary words on moved fill", c(Look.onPrimary), over(c(Look.primaryMoved), c(Look.primaryFill)), 4.5),
        ("tick mark", c(Look.onTick), c(Look.tickFill), 4.5), ("tick on page", c(Look.tickFill), page, 3),
        ("chosen pill words", c(Look.onNavChosen), over(c(Look.navChosen), track), 7),
        ("checkbox edge", over(c(Look.tickEdge), page), page, 3),
        ("disabled primary words", c(Look.primaryOffInk), over(c(Look.primaryOffFill), page), 3),
    ]
    for (name, ink, back, least) in pairs {
        let ratio = Contrast.ratio(over(ink, back), back)
        #expect(ratio >= least, "\(name), dark \(dark): \(String(format: "%.2f", ratio)):1")
    }
}

/// The kinds' hues are symbols, lines and bars, so each reads at 3:1 on the page and on a card; the map's fills carry
/// words, so theirs read at 4.5:1.
@Test(arguments: [false, true])
func huesRead(dark: Bool) throws {
    let system = try #require(NSAppearance(named: dark ? .darkAqua : .aqua))
    let page = resolved(Look.black, system)
    let card = over(resolved(Look.cardFill, system), page)
    let hues = [Hue.blue, Hue.sky, Hue.teal, Hue.green, Hue.lime, Hue.amber, Hue.indigo, Hue.pink, Hue.purple]
    for (n, hue) in hues.enumerated() {
        let tone = resolved(hue, system)
        #expect(Contrast.ratio(over(tone, page), page) >= 3 && Contrast.ratio(over(tone, card), card) >= 3, "hue \(n), dark \(dark)")
    }
    // A row's words stand on its hue where its share runs behind them (`rowTile`).
    for (n, hue) in hues.enumerated() {
        let ground = over(resolved(hue.opacity(Look.shareTint), system), card)
        for (name, word) in [("name", Look.warmInk), ("words", Look.muted)] {
            let ratio = Contrast.ratio(resolved(word, system), ground)
            #expect(ratio >= 4.5, "\(name) on hue \(n), dark \(dark): \(String(format: "%.2f", ratio)):1")
        }
    }
    // The disk's bar: its two parts read on the page, a card and the bar's empty track.
    for (name, part) in [("used", Hue.blue), ("purgeable", Look.barPurgeable)] {
        let tone = resolved(part, system)
        for back in [page, card, over(resolved(Look.meterTrack, system), page), over(resolved(Look.meterTrack, system), card)] {
            let ratio = Contrast.ratio(over(tone, back), back)
            #expect(ratio >= 3, "\(name), dark \(dark): \(String(format: "%.2f", ratio)):1")
        }
    }
    for (n, tone) in (MapTone.tones + [.rest]).enumerated() {
        let ratio = Contrast.ratio(resolved(tone.label, system), resolved(tone.fill, system))
        #expect(ratio >= 4.5, "map tile \(n), dark \(dark): \(String(format: "%.2f", ratio)):1")
    }
}

/// The storage bar's parts mean something, so each reads at 3:1 (WCAG 1.4.11) on what it touches: the gap of page between
/// parts, the free piece (`Look.meterTrack`), and the surfaces the bar sits on. Measured in light and dark, as Settings offers both.
@Test(arguments: [false, true])
func storageBarPartsStandOut(dark: Bool) throws {
    let look = Lighting(dark: dark, high: false)
    let system = try #require(NSAppearance(named: dark ? .darkAqua : .aqua))
    let page = NSColor(white: Shade.page.white(look), alpha: 1)
    let grounds: [(String, NSColor)] = [
        ("page", page), ("field", NSColor(white: Shade.field.white(look), alpha: 1)),
        ("chosen", NSColor(white: Shade.chosen.white(look), alpha: 1)), ("track", over(resolved(Look.meterTrack, system), page)),
    ]
    let parts = Overview(canGo: 1, notChosen: 1, decide: 1, kept: 1, free: 1, total: 6).parts
    #expect(parts.count == 5)
    for part in parts {
        let tone = over(resolved(part.tone, system), page)
        for (ground, back) in grounds {
            let ratio = Contrast.ratio(tone, back)
            #expect(ratio >= 3, "\(part.name ?? "other") on \(ground), dark \(dark): \(String(format: "%.2f", ratio)):1")
        }
    }
}

/// No faded words: a word a person must read is never a grey made by `.opacity`, `.tertiary` or `.quaternary`.
@Test func noWordIsFadedByHand() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ClmApp").standardized
    // An answer's newest words while they are written; they settle to ink.
    let allowed: Set = ["AskParts.swift text[start..<end].foregroundColor = Look.ink.opacity(strength)"]
    for file in try FileManager.default.subpathsOfDirectory(atPath: app.path) where file.hasSuffix(".swift") {
        let lines = try String(contentsOf: app.appendingPathComponent(file), encoding: .utf8).components(separatedBy: "\n")
        for (n, line) in lines.enumerated() {
            let code = line.trimmingCharacters(in: .whitespaces)
            let faded =
                code.range(of: #"(Text\(|foreground(Style|Color)).*\.opacity\("#, options: .regularExpression) != nil
                || code.range(of: #"\.(tertiary|quaternary)\b|(tertiary|quaternary)LabelColor"#, options: .regularExpression)
                    != nil
            if faded, !allowed.contains("\(file) \(code)") {
                Issue.record("\(file):\(n + 1) fades a word by hand: use Look.muted or Look.faint")
            }
        }
    }
}

/// Words keep their contrast on every window colour, at both ends of it: on the page, on a card and on the sidebar.
@Test(arguments: WindowColor.allCases, [false, true])
func wordsReadOnEveryWindowColor(color: WindowColor, dark: Bool) throws {
    guard let tint = Look.tint(color) else { return }
    let system = try #require(NSAppearance(named: dark ? .darkAqua : .aqua))
    func c(_ color: Color) -> NSColor { resolved(color, system) }
    for end in [tint.wash.from, tint.wash.to] {
        let page = over(c(end), c(Look.black))
        for ground in [page, over(c(Look.cardFill), page), over(c(tint.sidebar), page)] {
            #expect(Contrast.ratio(over(c(Look.warmInk), ground), ground) >= 7, "ink on \(color), dark \(dark)")
            let muted = Contrast.ratio(over(c(Look.warmMuted), ground), ground)
            // The sidebar's own grey is a shade deeper in light, with or without a colour.
            #expect(muted >= (dark ? 4.5 : 3.9), "muted on \(color), dark \(dark): \(muted)")
        }
    }
}

private func resolved(_ color: Color, _ appearance: NSAppearance) -> NSColor {
    var out = NSColor.gray
    appearance.performAsCurrentDrawingAppearance { out = NSColor(color).usingColorSpace(.sRGB) ?? .gray }
    return out
}

/// A see-through color as it shows over an opaque one.
private func over(_ top: NSColor, _ back: NSColor) -> NSColor {
    let (t, b) = (top.usingColorSpace(.sRGB)!, back.usingColorSpace(.sRGB)!)
    let a = t.alphaComponent
    return NSColor(
        srgbRed: t.redComponent * a + b.redComponent * (1 - a), green: t.greenComponent * a + b.greenComponent * (1 - a),
        blue: t.blueComponent * a + b.blueComponent * (1 - a), alpha: 1)
}

/// The owner's look (2026-12-16): the page is black glass, as Raycast's and Linear's are. The one tint over the
/// blurred desktop is pure black; since 2026-12-17 light enough that the wallpaper shows through, as Raycast's does,
/// and lighter still later that day so the desktop reads through the blur.
@Test func thePageTintIsBlack() throws {
    // Dark: light has its own tint, a pale page (docs/light-theme.md).
    var resolved: NSColor?
    NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance { resolved = NSColor(Look.pageTint).usingColorSpace(.sRGB) }
    let tint = try #require(resolved)
    #expect(tint.redComponent == 0 && tint.greenComponent == 0 && tint.blueComponent == 0, "the page tint is black, never grey")
    #expect((0.35...0.50).contains(tint.alphaComponent), "the page tint is see-through black, 35-50%")
}
