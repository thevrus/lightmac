import AppKit
import SwiftUI

/// The plush look of the circle buddy: a white fur ball with glass eyes and a quiet smile seated in the fur, all one
/// render of our own (design/mascot/live.py, put together by atlas.py). The face never changes: no blink, no wider grin
/// (owner, 2026-12-29). The outline, breathing, wobble and gaze stay live. Small buddies (chat avatars) keep the lit
/// ball: fur turns to grey mush under `MascotGeometry.detailScale`.
enum Plush {
    /// The ball with its face, decoded once.
    static let ball: CGImage? = {
        guard let file = NSBitmapImageRep(data: Data(PackageResources.PlushFur_png))?.cgImage,
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let page = CGContext(
                data: nil, width: file.width, height: file.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        // Drawn out here: the file itself would be unpacked again on every frame.
        page.draw(file, in: CGRect(x: 0, y: 0, width: file.width, height: file.height))
        return page.makeImage()
    }()
    /// The app icon as built in (the plush buddy), for the helper's Settings page: the same picture in every build, where
    /// `NSApp.applicationIconImage` is the generic app icon when run outside the .app.
    static let icon: NSImage = NSImage(data: Data(PackageResources.AppIcon_png)) ?? NSImage()

    /// The ball's picture, and the body inside it: the rest is the stray hairs round the edge.
    static let ballSide: CGFloat = 512
    static let bodySide: CGFloat = 460
}

/// The fur ball sized to the breathing outline: its body fills the outline's box and the stray hairs spill past it.
struct PlushBody: View {
    var picture: CGImage
    var points: [CGPoint]
    var scale: CGFloat

    var body: some View {
        if let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
            let minY = points.map(\.y).min(), let maxY = points.map(\.y).max()
        {
            let span = Plush.ballSide / Plush.bodySide * scale
            Image(decorative: picture, scale: 1)
                .resizable()
                .interpolation(.high)
                .frame(width: (maxX - minX) * span, height: (maxY - minY) * span)
                .position(x: (minX + maxX) / 2 * scale, y: (minY + maxY) / 2 * scale)
        }
    }
}
