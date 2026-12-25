import AppKit
import SwiftUI

/// The plush look of the circle buddy: a white fur ball with glass eyes and a smile seated in the fur. All of it is
/// our own render (design/mascot/live.py). The face is rendered in the fur at every step of a blink and of a smile,
/// and cut out as patches that fade into the ball's own fur, so a strand still lies over an eye wherever it looks.
/// The outline, breathing, wobble, gaze and blinks stay live. Small buddies (chat avatars) keep the lit ball: fur
/// turns to grey mush under `MascotGeometry.detailScale`.
enum Plush {
    /// The ball and its patches, decoded once and cut up once. design/mascot/atlas.py lays the picture out.
    struct Pictures {
        var ball: CGImage
        /// By blink step, then left eye and right eye.
        var eyes: [[CGImage]]
        var smiles: [CGImage]

        init?(_ data: Data) {
            guard let file = NSBitmapImageRep(data: data)?.cgImage,
                let space = CGColorSpace(name: CGColorSpace.sRGB),
                let page = CGContext(
                    data: nil, width: file.width, height: file.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            // Drawn out here: a cut of the file itself would unpack the whole picture again on every frame.
            page.draw(file, in: CGRect(x: 0, y: 0, width: file.width, height: file.height))
            guard let sheet = page.makeImage() else { return nil }
            func cut(_ x: Int, _ y: Int, _ size: CGSize) -> CGImage? {
                sheet.cropping(to: CGRect(origin: CGPoint(x: x, y: y), size: size))
            }
            let side = Int(Plush.ballSide)
            guard let ball = cut(0, 0, CGSize(width: side, height: side)) else { return nil }
            self.ball = ball
            let eyes = (0..<Plush.steps * 2).compactMap { slot in
                cut(side + slot % 6 * Int(Plush.eyePatch.width), slot / 6 * Int(Plush.eyePatch.height), Plush.eyePatch)
            }
            smiles = (0..<Plush.steps).compactMap { cut($0 * Int(Plush.smilePatch.width), side, Plush.smilePatch) }
            guard eyes.count == Plush.steps * 2, smiles.count == Plush.steps else { return nil }
            self.eyes = (0..<Plush.steps).map { [eyes[$0 * 2], eyes[$0 * 2 + 1]] }
        }
    }

    static let pictures = Pictures(Data(PackageResources.PlushFur_png))
    /// The app icon as built in (the plush buddy), for the helper's Settings page: the same picture in every build, where
    /// `NSApp.applicationIconImage` is the generic app icon when run outside the .app.
    static let icon: NSImage = NSImage(data: Data(PackageResources.AppIcon_png)) ?? NSImage()

    /// The ball's picture, and the body inside it: the rest is the stray hairs round the edge.
    static let ballSide: CGFloat = 512
    static let bodySide: CGFloat = 460
    /// Picture pixels in one part of the 100-part box.
    static let part = bodySide / (2 * MascotGeometry.circleRadius)
    static let steps = 8
    static let eyePatch = CGSize(width: 88, height: 136)
    static let smilePatch = CGSize(width: 132, height: 60)
    /// How far the middle of a smile patch sits under the smile's corners, in box parts.
    static let smileDrop: CGFloat = 1.4

    /// The blink step for how open an eye is: 0 open, the last one shut.
    static func blinkStep(open: CGFloat) -> Int { step((1 - open) / 0.9) }

    /// The smile step for how cheery a mood is. From 0.62 on the smile hangs no lower, it only widens.
    static func smileStep(cheer: CGFloat) -> Int { step((cheer - 0.3) / 0.32) }

    /// How cheery the mood of a smile step was when it was rendered.
    static func cheer(smileStep: Int) -> CGFloat { 0.3 + 0.32 * CGFloat(smileStep) / CGFloat(steps - 1) }

    private static func step(_ part: CGFloat) -> Int { Int((min(1, max(0, part)) * CGFloat(steps - 1)).rounded()) }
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

/// One patch of the face at its true size in the box, stretched by `stretch`.
struct PlushPatch: View {
    var picture: CGImage
    var scale: CGFloat
    var stretch: CGSize

    var body: some View {
        Image(decorative: picture, scale: 1)
            .resizable()
            .interpolation(.high)
            .frame(
                width: CGFloat(picture.width) / Plush.part * scale * stretch.width,
                height: CGFloat(picture.height) / Plush.part * scale * stretch.height)
    }
}
