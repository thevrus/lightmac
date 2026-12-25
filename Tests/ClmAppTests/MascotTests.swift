@testable import ClmApp
import AppKit
import Foundation
import Testing

/// The buddies' outline math: every shape stays in its box, keeps its lobes, and blinks on cue.
@Test func mascotOutlinesStayInTheirBox() {
    let kinds: [MascotKind] = [.circle, .drop, .pill, .flower, .star]
    for kind in kinds {
        for mood in [MascotMood.idle, .working, .cleaning, .happy, .sleepy] {
            for time in [0.0, 1.3, 4.7, 11.1] {
                let points = MascotGeometry.outline(kind: kind, params: MascotParams.of(mood), time: time)
                #expect(!points.isEmpty, "\(kind) has an outline")
                for p in points {
                    #expect(p.x.isFinite && p.y.isFinite, "\(kind) stays finite")
                    #expect(p.x >= 0 && p.x <= 100 && p.y >= 0 && p.y <= 100, "\(kind) at \(time) leaves its box: \(p)")
                }
            }
        }
    }
}

@Test func starHasFivePuffyTips() {
    let idle = MascotParams.of(.idle)
    let peaks = (0..<5).map {
        MascotGeometry.radius(kind: .star, angle: -CGFloat.pi / 2 + CGFloat($0) * 2 * .pi / 5, params: idle, time: 0)
    }
    let valleys = (0..<5).map {
        MascotGeometry.radius(kind: .star, angle: -CGFloat.pi / 2 + CGFloat($0) * 2 * .pi / 5 + .pi / 5, params: idle, time: 0)
    }
    #expect(peaks.allSatisfy { $0 > 40 }, "five tips reach out: \(peaks)")
    #expect(valleys.allSatisfy { $0 < 34 }, "five valleys sit in: \(valleys)")
}

@Test func mascotCycleWrapsAndPersists() {
    #expect(MascotKind.circle.next == .star && MascotKind.star.next == .drop, "the cycle walks circle to star to drop")
    #expect(MascotKind.drop.next == .pill && MascotKind.pill.next == .flower, "then on through pill and flower")
    #expect(MascotKind.flower.next == .circle, "and wraps back to the circle")
}

@Test func circleStaysRound() {
    let center = CGPoint(x: 50, y: 50)
    for time in [0.0, 1.7, 5.3] {
        let disc = MascotGeometry.outline(kind: .circle, params: .idle, time: time)
        let radii = disc.map { hypot($0.x - center.x, $0.y - center.y) }
        let mean = radii.reduce(0, +) / CGFloat(radii.count)
        #expect(
            radii.allSatisfy { abs($0 - mean) < mean * 0.08 },
            "the fluffy disc stays near-round at \(time): \(radii.min() ?? 0)...\(radii.max() ?? 0)")
        #expect(mean > 35 && mean < 41, "the disc sits at its measured radius: \(mean)")
    }
}

@MainActor @Test func mascotChoicePersistsInSettings() {
    let suite = UserDefaults(suiteName: testSuite("mascot"))!
    let settings = AppSettings(defaults: suite)
    #expect(settings.mascotKind == .circle, "the circle until swapped")
    settings.cycleMascot()
    #expect(settings.mascotKind == .star, "one cycle lands on the star")
    #expect(AppSettings(defaults: suite).mascotKind == .star, "the choice is saved for the next launch")
    settings.cycleMascot()
    settings.cycleMascot()
    settings.cycleMascot()
    settings.cycleMascot()
    #expect(settings.mascotKind == .circle, "five cycles come back to the circle")
}

@Test func flowerKeepsItsPetals() {
    let idle = MascotParams.of(.idle)
    let peaks = (0..<6).map { MascotGeometry.radius(kind: .flower, angle: -CGFloat.pi / 2 + CGFloat($0) * .pi / 3, params: idle, time: 0) }
    let valleys = (0..<6).map {
        MascotGeometry.radius(kind: .flower, angle: -CGFloat.pi / 2 + CGFloat($0) * .pi / 3 + .pi / 6, params: idle, time: 0)
    }
    #expect(peaks.allSatisfy { $0 > 36 }, "six petals reach out: \(peaks)")
    #expect(valleys.allSatisfy { $0 < 36 }, "six valleys sit in: \(valleys)")
}

@Test func pillIsWiderThanItIsTallAndDropPointsUp() {
    let pill = MascotGeometry.outline(kind: .pill, params: .idle, time: 0.8)
    let wide = (pill.map(\.x).max() ?? 0) - (pill.map(\.x).min() ?? 0)
    let tall = (pill.map(\.y).max() ?? 0) - (pill.map(\.y).min() ?? 0)
    #expect(wide > tall + 20, "the pill streaks sideways: \(wide) by \(tall)")

    let drop = MascotGeometry.outline(kind: .drop, params: .idle, time: 0)
    let topmost = drop.map(\.y).min() ?? 999
    let widest = drop.filter { abs($0.y - 62) < 6 }.map(\.x)
    let widthThere = (widest.max() ?? 0) - (widest.min() ?? 0)
    #expect(topmost < 16, "the drop reaches up to its point: \(topmost)")
    #expect(widthThere > 55, "the drop is round through its middle: \(widthThere)")
}

@Test func circleEyesWanderWithoutLeavingTheDisc() {
    // The eyes hold a spot and then jump, so two moments can share a spot: over ten seconds they cover ground.
    let looks = stride(from: 0.0, through: 10.0, by: 0.5).map {
        MascotGeometry.gazeOffset(kind: .circle, params: .idle, time: $0, still: false)
    }
    let spread = looks.flatMap { a in looks.map { b in hypot(a.x - b.x, a.y - b.y) } }.max() ?? 0
    #expect(spread > 1, "the circle’s eyes move between moments: \(spread)")
    for mood in [MascotMood.idle, .working, .cleaning, .happy, .sleepy] {
        for time in stride(from: 0.0, through: 6.0, by: 1.0 / 120) {
            let g = MascotGeometry.gazeOffset(kind: .circle, params: MascotParams.of(mood), time: time, still: false)
            #expect(hypot(g.x, g.y) <= 7.4, "the gaze stays inside the disc at \(time) in \(mood): \(g)")
        }
    }
    let cleaningTravel =
        (0...24)
        .map { MascotGeometry.gazeOffset(kind: .circle, params: .cleaning, time: Double($0) * 0.5, still: false) }
        .map { hypot($0.x, $0.y) }.max() ?? 0
    #expect(cleaningTravel <= 7.4, "cleaning eyes stay inside while the disc shrinks hardest: \(cleaningTravel)")
    #expect(MascotGeometry.gazeOffset(kind: .circle, params: .idle, time: 0.8, still: true) == .zero, "a held pose never looks away")
    let star = MascotGeometry.gazeOffset(kind: .star, params: .idle, time: 0.8, still: false)
    #expect(star != .zero, "every buddy’s eyes move, not only the circle’s")
}

/// The owner, 2026-12-24: "make mascot less moving". The fur ball sits still, and only a scan turns it, slowly and a
/// little; breathing stays under two in a hundred, and nothing hops or rocks.
@Test func theFurBallSitsStillAndOnlyAScanTurnsIt() {
    func degrees(_ mood: MascotMood) -> [CGFloat] {
        stride(from: 0.0, through: 30.0, by: 0.1).map { MascotGeometry.lean(params: .of(mood), time: $0, still: false).degrees }
    }
    for mood in [MascotMood.idle, .thinking, .cleaning, .happy, .sleepy] {
        #expect(degrees(mood).allSatisfy { $0 == 0 }, "\(mood) sits still")
    }
    let scan = degrees(.working)
    #expect((scan.max() ?? 0) > 1.5 && (scan.min() ?? 0) < -1.5, "a scan still turns from side to side: \(scan)")
    #expect(scan.allSatisfy { abs($0) < 3 }, "but only a little")
    #expect(MascotGeometry.lean(params: .working, time: 1.3, still: true).degrees == 0, "Reduce Motion holds it upright")
    for mood in [MascotMood.idle, .thinking, .working, .cleaning, .happy, .sleepy] {
        let params = MascotParams.of(mood)
        #expect(params.breath < 0.02 && params.wobble <= 0.3, "\(mood) is calm")
    }
}

@Test func eyesJumpPastTheSpotAndSettle() {
    let path = stride(from: 0.0, through: 0.45, by: 0.005).map { MascotGeometry.jumpProgress($0) }
    #expect(path.first == 0 && path.last == 1, "a jump starts at the old spot and ends on the new one")
    #expect((path.max() ?? 0) > 1.03 && (path.max() ?? 0) < 1.15, "it overshoots a hair: \(path.max() ?? 0)")
    #expect(MascotGeometry.jumpProgress(0.06) > 0.8, "and gets there fast: \(MascotGeometry.jumpProgress(0.06))")
    // Fixations last from 0.4 to 1.6 holds, never a fixed beat.
    var begun: [Double] = []
    for h in stride(from: 0.0, to: 40.0, by: 0.01) {
        let f = MascotGeometry.fixation(holds: h, hold: 1)
        if f.since < 0.01 { begun.append(h) }
    }
    let gaps = zip(begun, begun.dropFirst()).map { $1 - $0 }.filter { $0 > 0.05 }
    #expect((gaps.min() ?? 0) >= 0.39 && (gaps.max() ?? 9) <= 1.61, "looks last 0.4 to 1.6 holds: \(gaps.min() ?? 0)...\(gaps.max() ?? 0)")
    #expect((gaps.max() ?? 0) - (gaps.min() ?? 0) > 0.5, "and vary")
    let homes = (0..<200).filter { MascotGeometry.spot(Double($0), kind: .circle, params: .idle) == .zero }.count
    #expect(homes > 25 && homes < 80, "some looks come home to the middle: \(homes) of 200")
}

@Test func aHalfBlinkNeverSnapsOpen() {
    // Sixty seconds at 120 frames a second, every mood: the lid moves smoothly from frame to frame.
    for mood in [MascotMood.idle, .thinking, .working, .cleaning, .happy, .sleepy] {
        let params = MascotParams.of(mood)
        let lids = stride(from: 0.0, through: 60.0, by: 1.0 / 120).map {
            MascotGeometry.jumpLid(kind: .circle, params: params, time: $0, still: false)
        }
        let step = zip(lids, lids.dropFirst()).map { abs($1 - $0) }.max() ?? 0
        #expect(step < 0.15, "the half-blink in \(mood) moves \(step) in a frame")
    }
    #expect(MascotGeometry.lidDip(0.03) > 0.5 && MascotGeometry.lidDip(0.12) > 0.4, "the lid drops fast and lifts slower")
}

@Test func circleEyesRideTheBreathing() {
    // The right eye's far tip in box units: it is the tip's angle the ride follows, not the centre's.
    let ride = MascotGeometry.rideFactor(kind: .circle, params: .cleaning, boxX: 62.8, boxY: 23, time: 1.3)
    let atAngle = MascotGeometry.circleFactor(params: .cleaning, angle: atan2(23 - 50, 62.8 - 50), time: 1.3)
    #expect(ride == atAngle, "the eye tip rides the outline at its own angle")
    let starRide = MascotGeometry.rideFactor(kind: .star, params: .cleaning, boxX: 72, boxY: 28.8, time: 1.3)
    #expect(starRide == 1, "other buddies' eyes do not ride")
}

/// Happy in every mood, childish in none: always a smile, wide rather than deep, over small slim eyes.
@Test func theBuddySmilesLikeAGrownUp() {
    for mood in [MascotMood.idle, .thinking, .working, .cleaning, .happy, .sleepy] {
        let params = MascotParams.of(mood)
        let smile = MascotGeometry.smile(cheer: params.cheer)
        #expect(smile.curve >= 3, "\(mood) smiles: \(smile.curve)")
        #expect(smile.curve < smile.half, "\(mood) smiles wide, not deep: \(smile)")
        #expect(params.splay <= 5, "\(mood) keeps its eyes level")
    }
    #expect(MascotGeometry.smile(cheer: MascotParams.happy.cheer).curve > MascotGeometry.smile(cheer: MascotParams.idle.cheer).curve)
    let eye = MascotGeometry.eyeSize(detailed: true)
    #expect(eye.height / (2 * MascotGeometry.circleRadius) < 0.2, "the eyes take under a fifth of the face: \(eye)")
}

@Test func cleaningIsCalmAndRound() {
    let cleaning = MascotParams.of(.cleaning)
    #expect(
        cleaning.sparkle == 0, "cleaning draws no sparkles")
    #expect(cleaning.cheer > MascotParams.working.cheer, "cleaning reads content, a touch happier than working")
}

@Test func eyesBlinkAndMoodsMelt() {
    // Over twelve cycles the eyes shut in every one, stay open most of the time, and the gaps between blinks vary.
    let samples = stride(from: 0.0, to: 3.7 * 12, by: 0.005).map {
        ($0, MascotGeometry.blinkEyeOpen(at: $0, every: 3.7, base: 1, still: false))
    }
    let open = Double(samples.filter { $0.1 > 0.9 }.count) / Double(samples.count)
    #expect(open > 0.9, "eyes are open between blinks: \(open)")
    for cycle in 0..<12 {
        let lowest = samples.filter { Int($0.0 / 3.7) == cycle }.map(\.1).min() ?? 1
        #expect(lowest < 0.3, "eyes dip shut in cycle \(cycle): \(lowest)")
    }
    let starts = zip(samples, samples.dropFirst()).filter { $0.1 >= 0.5 && $1.1 < 0.5 }.map(\.1.0)
    let gaps = zip(starts, starts.dropFirst()).map { $1 - $0 }.filter { $0 > 0.5 }
    #expect((gaps.max() ?? 0) - (gaps.min() ?? 0) > 0.6, "blinks never keep time: gaps \(gaps)")
    #expect(MascotGeometry.blinkEyeOpen(at: 0.07, every: 3.7, base: 0.45, still: true) == 0.45, "a held pose never blinks")

    let from = MascotParams.blend(.idle, .happy, 0)
    let to = MascotParams.blend(.idle, .happy, 1)
    #expect(from.cheer == MascotParams.idle.cheer, "a melt starts at the old mood")
    #expect(to.cheer == MascotParams.happy.cheer, "a melt ends at the new mood")
    let mid = MascotParams.blend(.idle, .happy, 0.5)
    #expect(mid.cheer > from.cheer && mid.cheer < to.cheer, "a melt passes through the middle")
}

/// A mood change at today's clock (10⁸ seconds since 2001) bends the rhythms, it never shakes the ball: frame to
/// frame the outline moves no more than breathing does, and the eyes jump at most once per hold.
@Test func aMoodChangeNeverShakesTheBall() {
    let start = Date().timeIntervalSinceReferenceDate
    let clock = MascotClock()
    var radii: [CGFloat] = []
    var holds: [Double] = []
    var leans: [CGFloat] = []
    for frame in 0..<30 {
        let t = Double(frame) / 30
        let params = MascotParams.blend(.of(.sleepy), .of(.working), CGFloat(t * 2.5))
        var live = params
        live.clocks = clock.tick(to: Date(timeIntervalSinceReferenceDate: start + t), at: params)
        radii.append(MascotGeometry.radius(kind: .circle, angle: 0, params: live, time: start + t))
        holds.append(live.clocks?.holds ?? 0)
        let lean = MascotGeometry.lean(params: live, time: start * MascotClock.tempo + t * MascotClock.tempo, still: false)
        leans.append(lean.degrees)
    }
    let steps = zip(radii, radii.dropFirst()).map { abs($1 - $0) }
    #expect(steps.max() ?? 0 < 0.3, "the disc's edge moves smoothly, not \(steps.max() ?? 0) in a frame")
    let sways = zip(leans, leans.dropFirst()).map { abs($1 - $0) }
    #expect(sways.max() ?? 0 < 1.2, "the ball leans smoothly, not \(sways.max() ?? 0) degrees in a frame")
    let jumps = Int(floor(holds.last ?? 0) - floor(holds.first ?? 0))
    #expect(jumps <= 5, "the eyes jump \(jumps) times in a second")
}

/// The mascot's picture sheet and the places Plush.swift cuts it at belong together: a sheet laid out another way
/// would show fur where an eye should be.
@Test func theMascotsFaceIsWhereItsSheetSays() throws {
    let pictures = try #require(Plush.pictures)
    /// Light and cover (0...1) at a place in a picture, each axis 0...1 from the upper left.
    func pixel(_ image: CGImage, _ x: CGFloat, _ y: CGFloat) throws -> (light: CGFloat, cover: CGFloat) {
        let color = try #require(
            NSBitmapImageRep(cgImage: image).colorAt(x: Int(x * CGFloat(image.width - 1)), y: Int(y * CGFloat(image.height - 1)))?
                .usingColorSpace(.sRGB))
        return (color.greenComponent, color.alphaComponent)
    }
    #expect(try pixel(pictures.ball, 0.5, 0.5).light > 0.5, "the ball is white fur")
    #expect(try pixel(pictures.ball, 0, 0).cover == 0, "with nothing round it")
    for side in 0...1 {
        let open = try pixel(pictures.eyes[Plush.blinkStep(open: 1)][side], 0.6, 0.5)
        #expect(open.light < 0.2 && open.cover == 1, "an open eye is dark in its middle")
        let shut = try pixel(pictures.eyes[Plush.steps - 1][side], 0.5, 0.35)
        #expect(shut.light > 0.4 || shut.cover < 0.1, "a shut one is fur there")
    }
    for side in 0...1 {
        // How much of each picture is eye: every step of the blink shows less of it than the one before.
        let dark = try pictures.eyes.map { pair in
            var count = 0
            for y in stride(from: CGFloat(0), through: 1, by: 0.05) {
                for x in stride(from: CGFloat(0), through: 1, by: 0.1) {
                    let p = try pixel(pair[side], x, y)
                    if p.cover == 1, p.light < 0.25 { count += 1 }
                }
            }
            return count
        }
        #expect(zip(dark, dark.dropFirst()).allSatisfy { $0 > $1 }, "the lid only falls: \(dark)")
    }
    for picture in pictures.eyes.flatMap({ $0 }) + pictures.smiles {
        for (x, y) in [(0.0, 0.0), (1, 0), (0, 1), (1, 1), (0.5, 0), (0.5, 1), (0, 0.5), (1, 0.5)] as [(CGFloat, CGFloat)] {
            #expect(try pixel(picture, x, y).cover < 0.02, "a patch fades out before its edge")
        }
    }
}

@Test func everyMoodHasItsSmileAndEveryBlinkItsLid() {
    #expect(Plush.blinkStep(open: 1) == 0)
    #expect(Plush.blinkStep(open: 0.06) == Plush.steps - 1)
    #expect(Plush.smileStep(cheer: MascotParams.sleepy.cheer) == 0)
    #expect(Plush.smileStep(cheer: MascotParams.happy.cheer) == Plush.steps - 1)
    #expect(Plush.smileStep(cheer: MascotParams.idle.cheer) > Plush.smileStep(cheer: MascotParams.working.cheer))
}
