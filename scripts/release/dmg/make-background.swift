// Renders the DMG window background: the home footer's path field (HomeFooter.astro,
// .path-field in global.css) at DMG size, in its light twin - a white field with real paths
// LightMac cleans (read from Rules/ at render time) in faint dark mono type, masked off at
// the top and bottom edges.
// Writes background.png (1x) and background@2x.png next to this file.
// Run: swift scripts/release/dmg/make-background.swift
//
// The only drawing over the texture is one thin arrow between the icons: no headline, no
// mascot. The window is icon-plus-labels only, so the texture carries the whole background -
// the paths are the product, as on the site. Finder
// draws its icon labels black in both appearances (checked on screen), which is why the field
// is white: on the footer's black original the labels vanish.
//
// The extraction and steady shuffle match website/src/build-data.ts (RULE_PATH_FIELD), so the
// field starts with the same paths and updates itself when rules change.
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// The window size and icon centres must match make-dmg.sh (its bounds minus the 32 pt title
// bar, and its icon positions): the arrow is centred on the icon row between the two icons.
let width = 660.0, height = 400.0
let appCentreX = 170.0, appsCentreX = 490.0, iconCentreY = 183.0  // iconCentreY from the top
let arrowWidth = 5.0, headLength = 17.0, headAngle = 40.0 * Double.pi / 180

// The footer's text treatment, colours flipped for white: mono at 11% black, line height twice the size, edges masked out.
let fontSize = 10.5, lineHeight = 21.0, sidePadding = 12.0, topPadding = 8.0
let textAlpha = 0.11

let scriptDir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let repoRoot = scriptDir.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

// Every "~/..." path in Rules/**/*.toml, in build-data.ts's steady shuffle (hash-sorted, so
// every run draws the same field). The match mirrors its /"(~\/[^"*]{6,80})"/g: a quoted path
// of 6...80 chars with no quote or star inside.
func rulePaths() -> [String] {
    var paths = Set<String>()
    let rulesDir = repoRoot.appendingPathComponent("Rules")
    let files = (try? FileManager.default.contentsOfDirectory(at: rulesDir, includingPropertiesForKeys: nil)) ?? []
    for dir in files where (try? dir.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
        let tomls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        for file in tomls where file.pathExtension == "toml" {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            var rest = text[text.startIndex...]
            while let open = rest.range(of: "\"~/") {
                var end = open.upperBound
                while end < rest.endIndex && rest[end] != "\"" && rest[end] != "*" {
                    end = rest.index(after: end)
                }
                let length = rest.distance(from: open.lowerBound, to: end)  // opening quote + path
                if end < rest.endIndex && rest[end] == "\"" && (7...81).contains(length) {
                    paths.insert(String(String(rest[open.lowerBound...rest.index(before: end)]).dropFirst()))
                }
                rest = rest[end...]
            }
        }
    }
    func hash(_ s: String) -> UInt32 {
        s.utf16.reduce(UInt32(7)) { $0 &* 31 &+ UInt32($1) }
    }
    return paths.sorted { hash($0) < hash($1) }
}

let paths = rulePaths()
precondition(!paths.isEmpty, "no rule paths under \(repoRoot.path)/Rules - the path field would be empty")

let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
let charWidth = NSAttributedString(string: "M", attributes: [.font: font]).size().width
let perLine = max(1, Int((width - 2 * sidePadding) / charWidth))
let rowCount = Int((height - 2 * topPadding) / lineHeight)
let joined = paths.joined(separator: "   ") + "   "
var fieldText = ""
while fieldText.count < perLine * rowCount {
    fieldText += joined
}
let lines: [String] = (0..<rowCount).map { row in
    let start = fieldText.index(fieldText.startIndex, offsetBy: row * perLine)
    let end = fieldText.index(start, offsetBy: perLine, limitedBy: fieldText.endIndex) ?? fieldText.endIndex
    return String(fieldText[start..<end])
}

func render(scale: Double) -> CGImage {
    let w = Int(width * scale), h = Int(height * scale)
    var pixels = [UInt8](repeating: 255, count: w * h * 4)  // white field
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.scaleBy(x: scale, y: scale)  // points, y from the bottom

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    for (row, line) in lines.enumerated() {
        let yTop = topPadding + Double(row) * lineHeight  // from the top, like the CSS mask
        let t = (yTop + fontSize / 2) / height
        let mask = min(1, t / 0.3, (1 - t) / 0.3)  // linear-gradient(to bottom, transparent, #000 30%, #000 70%, transparent)
        guard mask > 0 else { continue }
        let text = NSAttributedString(
            string: line,
            attributes: [
                .font: font,
                .foregroundColor: NSColor(white: 0, alpha: textAlpha * max(0, min(1, mask))),
            ])
        let textHeight = text.size().height
        text.draw(at: NSPoint(x: sidePadding, y: height - yTop - textHeight))
    }
    NSGraphicsContext.restoreGraphicsState()

    // The arrow: one thin shaft with an open head, centred on the icon row (y from the
    // bottom here). Plain on purpose - a straight line with round caps, nothing dotted.
    let arrowY = height - iconCentreY
    let tip = CGPoint(x: appsCentreX - 104, y: arrowY)
    let headX = tip.x - headLength * cos(headAngle)
    let headDy = headLength * sin(headAngle)
    let arrow = CGMutablePath()
    arrow.move(to: CGPoint(x: appCentreX + 102, y: arrowY))
    arrow.addLine(to: tip)
    arrow.move(to: CGPoint(x: headX, y: arrowY - headDy))
    arrow.addLine(to: tip)
    arrow.addLine(to: CGPoint(x: headX, y: arrowY + headDy))
    ctx.setStrokeColor(CGColor(srgbRed: 0.039, green: 0.039, blue: 0.043, alpha: 1))
    ctx.setLineWidth(arrowWidth)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.addPath(arrow)
    ctx.strokePath()

    return ctx.makeImage()!
}

print("path field: \(paths.count) rule paths, \(perLine) chars/line, \(rowCount) rows at alpha \(textAlpha)")

for (scale, name) in [(1.0, "background.png"), (2.0, "background@2x.png")] {
    let url = scriptDir.appendingPathComponent(name)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(
        dest, render(scale: scale), [kCGImagePropertyDPIWidth: 72 * scale, kCGImagePropertyDPIHeight: 72 * scale] as CFDictionary)
    CGImageDestinationFinalize(dest)
    print(url.path)
}
