import AppKit
import SwiftUI

/// A mascot's shape, drawn as a soft outline that breathes and wobbles. The circle is the buddy everywhere;
/// the others stay one menu away (Change Mascot cycles circle, star, drop, pill, flower, and back).
enum MascotKind: String, CaseIterable {
    case circle, drop, pill, flower, star

    /// The next buddy in the cycle Change Mascot walks: circle, then star, drop, pill, flower, and back.
    var next: MascotKind {
        switch self {
        case .circle: .star
        case .star: .drop
        case .drop: .pill
        case .pill: .flower
        case .flower: .circle
        }
    }

    /// White on the one black theme, every buddy the same: the shapes carry the difference.
    var body: Color { Look.mascotWhite }
}

/// What a mascot is doing: waiting, thinking, working, cleaning, pleased, or winding down.
enum MascotMood {
    case idle, thinking, working, cleaning, happy, sleepy
}

/// One appearance of a color: a value for light mode and one for dark.
struct MascotColor {
    var light: (CGFloat, CGFloat, CGFloat)
    var dark: (CGFloat, CGFloat, CGFloat)
    var color: Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let dark: (CGFloat, CGFloat, CGFloat) =
                    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? self.dark : light
                return NSColor(red: dark.0, green: dark.1, blue: dark.2, alpha: 1)
            })
    }
}

/// How a mood moves: wobble and breathing rates, gaze and blinking, and how open and cheery the eyes are.
struct MascotParams {
    var wobble: CGFloat
    var breathRate: CGFloat
    var breath: CGFloat
    var gazeRate: CGFloat
    var gaze: CGFloat
    var blinkEvery: CGFloat
    var eyeOpen: CGFloat
    var cheer: CGFloat
    /// Thinking: the eyes drift up and aside, as if working something out. 0 for every other mood.
    var ponder: CGFloat = 0
    /// Pleased: the eye tops tip toward each other, a soft smile in the same capsule eyes. 0 for every other mood.
    var splay: CGFloat = 0
    /// Scanning: the eyes read across, dwelling at each end, instead of wandering. 0 for every other mood.
    var sweep: CGFloat = 0
    /// Cleaning: small sparkles pop and fade around the ball. 0 for every other mood.
    var sparkle: CGFloat = 0
    /// Thinking: three dots chase round the ball, a spinner of its own. 0 for every other mood.
    var orbit: CGFloat = 0
    /// How far each rhythm has run, carried frame to frame by a living buddy. Nil reads them off `time`, which
    /// is exact while the rates hold; a moving rate times the clock's 10⁸ seconds would spin the waves through
    /// millions of turns in one mood change, and the ball would shake.
    var clocks: MascotClocks?

    /// How long the eyes hold one spot before they jump: shorter as the mood quickens.
    var hold: Double { max(0.22, 0.7 / Double(max(gazeRate, 0.1))) }

    func clocks(at time: Double) -> MascotClocks {
        clocks
            ?? MascotClocks(
                breath: time * Double(breathRate), gaze: time * Double(gazeRate), holds: time / hold,
                blinks: time / Double(max(blinkEvery, 0.1)))
    }

    /// Waiting, and already smiling: happy is the resting face, a grown-up's quiet smile rather than a toy's grin.
    static let idle = MascotParams(
        wobble: 0.2, breathRate: 1.4, breath: 0.010,
        gazeRate: 0.4, gaze: 0.10, blinkEvery: 5.2, eyeOpen: 1, cheer: 0.45
    )
    /// Working something out: calm and slow, eyes held up and to the side.
    static let thinking = MascotParams(
        wobble: 0.3, breathRate: 1.4, breath: 0.012,
        gazeRate: 0.35, gaze: 0.05, blinkEvery: 4.5, eyeOpen: 1, cheer: 0.3, ponder: 1, orbit: 1
    )
    static let working = MascotParams(
        wobble: 0.3, breathRate: 1.8, breath: 0.014,
        gazeRate: 3.4, gaze: 0.30, blinkEvery: 2.6, eyeOpen: 1, cheer: 0.3, sweep: 1
    )
    /// Cleaning itself: busy and content, round and upright.
    static let cleaning = MascotParams(
        wobble: 0.3, breathRate: 1.8, breath: 0.014,
        gazeRate: 3.4, gaze: 0.30, blinkEvery: 2.6, eyeOpen: 1, cheer: 0.55
    )
    static let happy = MascotParams(
        wobble: 0.3, breathRate: 1.6, breath: 0.012,
        gazeRate: 0.6, gaze: 0.10, blinkEvery: 3.8, eyeOpen: 1, cheer: 1, splay: 4
    )
    static let sleepy = MascotParams(
        wobble: 0.2, breathRate: 1.2, breath: 0.012,
        gazeRate: 0.3, gaze: 0.06, blinkEvery: 5.5, eyeOpen: 1, cheer: 0.15, ponder: -0.8
    )

    static func of(_ mood: MascotMood) -> MascotParams {
        switch mood {
        case .idle: idle
        case .thinking: thinking
        case .working: working
        case .cleaning: cleaning
        case .happy: happy
        case .sleepy: sleepy
        }
    }

    /// Partway from one mood to another, eased: no step when the mood changes.
    static func blend(_ a: MascotParams, _ b: MascotParams, _ f: CGFloat) -> MascotParams {
        let t = min(1, max(0, f))
        let e = t * t * (3 - 2 * t)
        func mix(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * e }
        return MascotParams(
            wobble: mix(a.wobble, b.wobble), breathRate: mix(a.breathRate, b.breathRate),
            breath: mix(a.breath, b.breath),
            gazeRate: mix(a.gazeRate, b.gazeRate), gaze: mix(a.gaze, b.gaze),
            blinkEvery: mix(a.blinkEvery, b.blinkEvery), eyeOpen: mix(a.eyeOpen, b.eyeOpen),
            cheer: mix(a.cheer, b.cheer), ponder: mix(a.ponder, b.ponder),
            splay: mix(a.splay, b.splay), sweep: mix(a.sweep, b.sweep),
            sparkle: mix(a.sparkle, b.sparkle), orbit: mix(a.orbit, b.orbit)
        )
    }
}

/// The rhythms' progress: breathing and gaze in radians, eye holds and blinks in whole cycles.
struct MascotClocks {
    var breath: Double
    var gaze: Double
    var holds: Double
    var blinks: Double

    /// Runs each rhythm on by `seconds` at the given rates: a rate change bends the wave, never jumps it.
    mutating func advance(by seconds: Double, at params: MascotParams) {
        breath += seconds * Double(params.breathRate)
        gaze += seconds * Double(params.gazeRate)
        holds += seconds / params.hold
        blinks += seconds / Double(max(params.blinkEvery, 0.1))
    }
}

/// The outline math, kept apart from the drawing so a test can hold it still.
enum MascotGeometry {
    static let box: CGFloat = 100
    static let samples = 72

    /// The buddy's outline in the 100-point box at a moment in time.
    static func outline(kind: MascotKind, params: MascotParams, time: Double) -> [CGPoint] {
        let center = CGPoint(x: 50, y: kind == .drop ? 54 : kind == .circle ? 50 : 52)
        if kind == .pill { return pillOutline(center: center, params: params, time: time) }
        return (0..<samples).map { i in
            let angle = -CGFloat.pi / 2 + CGFloat(i) * 2 * .pi / CGFloat(samples)
            let r = radius(kind: kind, angle: angle, params: params, time: time)
            var point = CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle))
            if kind == .drop {
                // Pinched at the top and leaning a touch, like a drop just landed.
                let tip = pow(0.5 - 0.5 * sin(angle), 2.0)
                point.x = center.x + (point.x - center.x) * (1 - 0.38 * tip) + tip * 7
            }
            return point
        }
    }

    static func radius(kind: MascotKind, angle: CGFloat, params: MascotParams, time: Double) -> CGFloat {
        let breath = 1 + params.breath * CGFloat(sin(params.clocks(at: time).breath))
        switch kind {
        case .circle:
            // A plain disc, near-perfect: breathing and a whisper of wobble keep it alive without unrounding it.
            return circleRadius * circleFactor(params: params, angle: angle, time: time)
        case .drop:
            // Round at the bottom, drawn up to a soft point at the top.
            let tip = pow(0.5 - 0.5 * sin(angle), 3.2)
            let w = sin(3 * angle + time * 1.6) * 0.018
            return 36 * breath * (0.86 + 0.34 * tip) * (1 + w * params.wobble)
        case .flower:
            let w = 0.11 * cos(6 * (angle + .pi / 2) + 0.12 * sin(time * 0.8))
            return 40 * breath * (0.88 + w * params.wobble)
        case .pill:
            // A rounded streak: wide, low, corners soft.
            let n: CGFloat = 3.2
            let a: CGFloat = 46
            let b: CGFloat = 29
            let r = pow(pow(abs(cos(angle) / a), n) + pow(abs(sin(angle) / b), n), -1 / n)
            return r * breath * (1 + 0.02 * params.wobble * sin(time * 2.0 + 2 * angle))
        case .star:
            // A puffy five-point star: fat sides between soft tips, the reference star's rounded points.
            let u = cos(5 * (angle + .pi / 2))
            let puff = u >= 0 ? pow(u, 0.65) : -pow(-u, 0.65)
            let w = sin(3 * angle + time * 1.7) * 0.015
            return 44 * breath * (0.84 + 0.16 * puff) * (1 + w * params.wobble)
        }
    }

    /// The circle's disc in the 100-point box: a plain white ball, no ring.
    static let circleRadius: CGFloat = 38
    /// Below half size (the Ask avatars) the mouth, eye glints and shine turn to noise: only the eyes and shading stay.
    static let detailScale: CGFloat = 0.5

    /// The circle's eyes, in box units. Tall, wide, shiny eyes read as a baby's; these are small and slim. An
    /// avatar's are a touch bigger, so they still read at a few points.
    static func eyeSize(detailed: Bool) -> CGSize {
        detailed ? CGSize(width: 7, height: 14.5) : CGSize(width: 8, height: 17)
    }

    /// The mouth for how cheery a mood is, in box units: half its width, and how far its middle bends down. Always
    /// a smile, wide and shallow; a small deep one reads as a toddler's. The website draws the same one.
    static func smile(cheer: CGFloat) -> (half: CGFloat, curve: CGFloat) {
        (6.4 + 1.4 * cheer, max(3, min(6.2, 10.2 * cheer)))
    }

    /// How much a point rides the circle's breathing: the outline's factor at that point's angle, and 1 for
    /// every other buddy, whose eyes sit still on their shapes.
    static func rideFactor(kind: MascotKind, params: MascotParams, boxX: CGFloat, boxY: CGFloat, time: Double) -> CGFloat {
        guard kind == .circle else { return 1 }
        return circleFactor(params: params, angle: atan2(boxY - 50, boxX - 50), time: time)
    }

    static func circleFactor(params: MascotParams, angle: CGFloat, time: Double) -> CGFloat {
        let breath = 1 + params.breath * CGFloat(sin(params.clocks(at: time).breath))
        return breath * (1 + 0.012 * params.wobble * sin(2 * angle + time * 1.4))
    }

    /// A stadium walked by its perimeter: two round caps joined by straight runs, breathing as one.
    static func pillOutline(center: CGPoint, params: MascotParams, time: Double) -> [CGPoint] {
        let breath = 1 + params.breath * CGFloat(sin(params.clocks(at: time).breath))
        let cap: CGFloat = 31 * breath
        let halfRun: CGFloat = 13 * breath
        let per = 18
        var points: [CGPoint] = []
        for i in 0..<per {
            let f = CGFloat(i) / CGFloat(per)
            points.append(CGPoint(x: center.x - halfRun + 2 * halfRun * f, y: center.y - cap))
        }
        for i in 0..<per {
            let a = -CGFloat.pi / 2 + CGFloat(i) / CGFloat(per) * .pi
            points.append(CGPoint(x: center.x + halfRun + cap * cos(a), y: center.y + cap * sin(a)))
        }
        for i in 0..<per {
            let f = CGFloat(i) / CGFloat(per)
            points.append(CGPoint(x: center.x + halfRun - 2 * halfRun * f, y: center.y + cap))
        }
        for i in 0..<per {
            let a = CGFloat.pi / 2 + CGFloat(i) / CGFloat(per) * .pi
            points.append(CGPoint(x: center.x - halfRun + cap * cos(a), y: center.y + cap * sin(a)))
        }
        return points
    }

    /// How open the eyes are at a moment. Blinks never keep time: each one lands somewhere in the first half of its
    /// cycle, so the gaps run long and short. The lid drops fast and lifts slower, as a real one does, and about one
    /// blink in three is a quick double.
    static func blinkEyeOpen(at time: Double, every: CGFloat, base: CGFloat, still: Bool, cycles: Double? = nil) -> CGFloat {
        if still { return base }
        let period = Double(max(every, 0.1))
        let count = cycles ?? time / period
        let cycle = floor(count)
        let start = 0.45 * hash(cycle, 7.3)
        let phase = (count - cycle - start) * period
        var dip = lidDip(phase)
        if isDoubleBlink(cycle: cycle) { dip = max(dip, lidDip(phase - 0.24)) }
        return max(0.08, base * (1 - 0.94 * dip))
    }

    /// One blink's shape over its own time: shut in 0.045, held a beat, open again over 0.11 (clock units).
    static func lidDip(_ p: Double) -> CGFloat {
        func ease(_ x: Double) -> Double { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }
        if p < 0 || p > 0.175 { return 0 }
        if p < 0.045 { return CGFloat(ease(p / 0.045)) }
        if p < 0.065 { return 1 }
        return CGFloat(1 - ease((p - 0.065) / 0.11))
    }

    /// A steady pick of which blink cycles double: the same cycle always answers the same, so frames agree.
    static func isDoubleBlink(cycle: Double) -> Bool {
        let h = sin(cycle * 12.9898 + 4.1) * 43758.5453
        return h - floor(h) > 0.66
    }

    /// A steady 0..<1 pick for a cycle: the same cycle and salt always answer the same, so every frame agrees.
    static func hash(_ n: Double, _ salt: Double) -> Double {
        let h = sin(n * 12.9898 + salt * 78.233) * 43758.5453
        return h - floor(h)
    }

    /// When the fixation that holds at `holds` began, which one it is, and how long ago it began (clock units).
    /// Each cycle's jump lands somewhere in its first 60%, so one look lasts from 0.4 to 1.6 holds.
    static func fixation(holds: Double, hold: Double) -> (index: Double, since: Double, length: Double) {
        let k = floor(holds)
        let frac = holds - k
        let at = 0.6 * hash(k, 1.7)
        if frac >= at { return (k, (frac - at) * hold, (1 + 0.6 * hash(k + 1, 1.7) - at) * hold) }
        let began = 0.6 * hash(k - 1, 1.7)
        return (k - 1, (frac + 1 - began) * hold, (1 + at - began) * hold)
    }

    /// The spot one fixation looks at, in box units. About one look in four comes home to the middle; the rest
    /// pick a spot well out from it, so each jump reads as a jump and not a twitch.
    static func spot(_ index: Double, kind: MascotKind, params: MascotParams) -> CGPoint {
        if hash(index, 3.1) < 0.26 { return .zero }
        let travel: CGFloat = kind == .circle ? 3.2 : 1
        let angle = CGFloat(hash(index, 5.9)) * 2 * .pi
        let reach = 0.45 + 0.55 * CGFloat(sqrt(hash(index, 9.4)))
        let g = lookReach(params)
        let p = CGPoint(x: cos(angle) * reach * g * 5.5 * travel, y: sin(angle) * reach * g * 2.8 * travel)
        return clampToDisc(p, kind: kind, params: params, room: 0.9)
    }

    /// How far the looks reach: past the slow float's range, so a calm buddy's jump still reads at hero size.
    /// Thinking's held look aside takes the room instead.
    static func lookReach(_ params: MascotParams) -> CGFloat { 0.12 * (1 - min(1, max(0, params.ponder))) + params.gaze }

    /// How far a jump has gone, 0 to 1: quick off the mark, a touch past the spot, then back onto it.
    static func jumpProgress(_ since: Double) -> CGFloat {
        if since <= 0 { return 0 }
        if since > 0.4 { return 1 }
        let k = 28.0, w = 35.0
        return CGFloat(1 - exp(-k * since) * (cos(w * since) + k / w * sin(w * since)))
    }

    /// A long jump often takes a half-blink with it, as eyes do on a big look aside: 0 to 1, peaking mid-jump.
    static func jumpLid(kind: MascotKind, params: MascotParams, time: Double, still: Bool) -> CGFloat {
        if still || params.sweep > 0.5 { return 0 }
        let clocks = params.clocks(at: time)
        let f = fixation(holds: clocks.holds, hold: params.hold)
        // Only a look long enough to hold the whole half-blink gets one, so the lid never snaps open mid-dip; busy
        // moods, whose looks are short, mostly go without.
        guard f.since < 0.16, f.length >= 0.3, hash(f.index, 11.2) < 0.45 else { return 0 }
        let from = spot(f.index - 1, kind: kind, params: params)
        let to = spot(f.index, kind: kind, params: params)
        let full = lookReach(params) * 5.5 * (kind == .circle ? 3.2 : 1)
        guard full > 0, hypot(to.x - from.x, to.y - from.y) > 0.9 * full else { return 0 }
        return CGFloat(sin(.pi * f.since / 0.16)) * 0.6
    }

    /// Where the eyes look at a moment, in box units. They hold a spot, then jump to the next at an uneven moment,
    /// overshoot a hair and settle, with a slow float under the holds so a held look is never frozen.
    static func gazeOffset(kind: MascotKind, params: MascotParams, time: Double, still: Bool) -> CGPoint {
        if still { return .zero }
        let clocks = params.clocks(at: time)
        let f = fixation(holds: clocks.holds, hold: params.hold)
        let from = spot(f.index - 1, kind: kind, params: params)
        let to = spot(f.index, kind: kind, params: params)
        let e = jumpProgress(f.since)
        let held = CGPoint(x: from.x + (to.x - from.x) * e, y: from.y + (to.y - from.y) * e)
        let drift = driftGaze(kind: kind, params: params, time: time, phase: clocks.gaze)
        let look = clampToDisc(
            CGPoint(x: held.x * 0.88 + drift.x * 0.12, y: held.y * 0.88 + drift.y * 0.12), kind: kind, params: params)
        return reading(look, reach: kind == .circle ? 6 : 1.9, params: params, time: time)
    }

    /// Reading across while it scans: left to right and back, lingering at each end. Inside the disc's limit
    /// at any breath, so the mix with the wandering look stays inside too.
    private static func reading(_ look: CGPoint, reach: CGFloat, params: MascotParams, time: Double) -> CGPoint {
        guard params.sweep > 0 else { return look }
        let read = CGPoint(x: reach * CGFloat(tanh(2.2 * sin(time * 1.6)) / tanh(2.2)), y: -0.12 * reach)
        let w = min(1, params.sweep)
        return CGPoint(x: look.x + (read.x - look.x) * w, y: look.y + (read.y - look.y) * w)
    }

    /// How the fur ball turns, whole: its face is fixed in its fur, so the fur, the eyes and the smile always go
    /// together. Degrees about its foot, and a shift in box units. It sits still in every mood and turns slowly from side
    /// to side only while it scans (the owner, 2026-12-24: less moving); it never follows the pointer.
    static func lean(params: MascotParams, time: Double, still: Bool) -> (degrees: CGFloat, shift: CGSize) {
        let look = still ? .zero : reading(.zero, reach: 2, params: params, time: time)
        // Thinking lifts it a little, sleepy sinks it.
        return (look.x * 1.3, CGSize(width: look.x * 0.35, height: look.y * 0.6 - 2 * params.ponder))
    }

    /// The slow float under the holds: layered drifts at incommensurate rates, swelling and easing over ~30 seconds.
    static func driftGaze(kind: MascotKind, params: MascotParams, time: Double, phase: Double? = nil) -> CGPoint {
        let travel: Double = kind == .circle ? 3.2 : 1
        let swell = 0.82 + 0.18 * sin(time * 0.23 + 0.8)
        let rate = phase ?? time * Double(params.gazeRate)
        let x = (0.65 * sin(rate) + 0.45 * sin(rate * 1.63 + 1.7)) * swell * Double(params.gaze) * 5 * travel
        let y = (0.65 * cos(rate * 0.77) + 0.45 * cos(rate * 1.29 + 0.6)) * swell * Double(params.gaze) * 2.4 * travel
        return clampToDisc(CGPoint(x: CGFloat(x), y: CGFloat(y)), kind: kind, params: params)
    }

    /// Keeps the circle's eyes on the disc at its most-shrunk: the farthest eye point sits 29.9 from the centre on
    /// a 38 disc, leaving 8.1 of margin at factor 1, scaled by the smallest factor breathing and wobble together
    /// reach, less a little for the eye cap. `room` below 1 leaves space for a jump's overshoot. Other buddies pass.
    static func clampToDisc(_ p: CGPoint, kind: MascotKind, params: MascotParams, room: CGFloat = 1) -> CGPoint {
        guard kind == .circle else { return p }
        let shrunk = (1 - params.breath) * (1 - 0.012 * params.wobble)
        let limit = max(0.8, 8.1 * shrunk - 0.5) * room
        let magnitude = hypot(p.x, p.y)
        guard magnitude > limit else { return p }
        return CGPoint(x: p.x * limit / magnitude, y: p.y * limit / magnitude)
    }

    static func angleDiff(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
        var d = a - b
        while d > .pi { d -= 2 * .pi }
        while d < -.pi { d += 2 * .pi }
        return d
    }

    static func rotated(_ p: CGPoint, around c: CGPoint, by radians: CGFloat) -> CGPoint {
        CGPoint(
            x: c.x + (p.x - c.x) * cos(radians) - (p.y - c.y) * sin(radians),
            y: c.y + (p.x - c.x) * sin(radians) + (p.y - c.y) * cos(radians)
        )
    }
}

/// A closed smooth path through outline points: each point leans on its neighbours, so corners round off.
/// A larger tension keeps a drop's point crisper; a smaller one lets an outline slump softly.
struct MascotOutline: Shape {
    var points: [CGPoint]
    var tension: CGFloat = 6
    func path(in rect: CGRect) -> Path {
        let s = rect.width / MascotGeometry.box
        var path = Path()
        guard points.count > 2 else { return path }
        let pts = points.map { CGPoint(x: rect.minX + $0.x * s, y: rect.minY + $0.y * s) }
        path.move(to: pts[0])
        for i in 0..<pts.count {
            let p0 = pts[(i - 1 + pts.count) % pts.count]
            let p1 = pts[i]
            let p2 = pts[(i + 1) % pts.count]
            let p3 = pts[(i + 2) % pts.count]
            path.addCurve(
                to: p2,
                control1: CGPoint(x: p1.x + (p2.x - p0.x) / tension, y: p1.y + (p2.y - p0.y) / tension),
                control2: CGPoint(x: p2.x - (p3.x - p1.x) / tension, y: p2.y - (p3.y - p1.y) / tension)
            )
        }
        path.closeSubpath()
        return path
    }
}

/// Whether a buddy is living or holding a calm pose (reduced motion asks for the pose).
enum MascotMotion {
    case full, still
}

/// One still frame of a buddy: a flat shape and two dash eyes. The wrapper feeds it the clock.
struct MascotFigure: View {
    var kind: MascotKind
    var params: MascotParams
    var time: Double
    var motion: MascotMotion = .full
    private var still: Bool { motion == .still }

    private var ink: Color { Look.mascotEye }

    private var tension: CGFloat {
        switch kind {
        case .drop: 9
        default: 6
        }
    }

    /// Each buddy rests at its own slight angle, like the shapes in a picker.
    private var restTilt: CGFloat {
        switch kind {
        case .circle: 0
        case .drop: -6
        case .pill: -10
        case .flower: 5
        case .star: 10
        }
    }

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width / MascotGeometry.box
            let outline = MascotOutline(
                points: MascotGeometry.outline(kind: kind, params: params, time: time),
                tension: tension
            )
            let squash = CGFloat(sin(params.clocks(at: time).breath * 0.5)) * 0.018 * params.wobble
            let tilt = restTilt - 8 * params.ponder
            // The small lit circle keeps its light where it is while a mood tilts its face. Fur shows any slip, so the
            // fur ball always tilts whole.
            let furred = plush(s: s) != nil
            let lean = furred ? MascotGeometry.lean(params: params, time: time, still: still) : (degrees: 0, shift: .zero)
            let rolls = kind != .circle || furred
            let bodyTilt = (rolls ? tilt : 0) + lean.degrees
            let faceTilt = rolls ? 0 : tilt
            ZStack {
                if !still { busyMarks(s: s) }
                ZStack {
                    if let plush = plush(s: s) {
                        // Big enough to see the hairs: the white fur ball, its stray hairs past the outline.
                        PlushBody(picture: plush.ball, points: outline.points, scale: s)
                    } else if kind == .circle {
                        // A lit sphere: the light sits up and to the left, the far edge falls into a soft grey.
                        outline.fill(
                            RadialGradient(
                                colors: [Look.mascotLit, Look.mascotLit, Look.mascotShade],
                                center: UnitPoint(x: 0.36, y: 0.3), startRadius: 0, endRadius: 74 * s)
                        )
                        // The core shadow, deepest on the side turned away, before the rim light lifts the edge.
                        outline.fill(
                            RadialGradient(
                                colors: [.clear, Look.mascotCore],
                                center: UnitPoint(x: 0.3, y: 0.24), startRadius: 26 * s, endRadius: 80 * s)
                        )
                        .mask(outline)
                        // Light bouncing back onto the far rim, so the edge turns rather than ends.
                        outline.fill(
                            RadialGradient(
                                colors: [.clear, .clear, Look.mascotRim],
                                center: UnitPoint(x: 0.4, y: 0.34), startRadius: 0, endRadius: 46 * s)
                        )
                        .mask(outline)
                        // The soft shine where the light lands; too small to read on an avatar.
                        if s >= MascotGeometry.detailScale {
                            Ellipse()
                                .fill(Look.mascotSpecular)
                                .frame(width: 14 * s, height: 8 * s)
                                .rotationEffect(.degrees(-32))
                                .blur(radius: 2.2 * s)
                                .position(x: 31 * s, y: 26 * s)
                                .mask(outline)
                        }
                    } else {
                        outline.fill(kind.body)
                    }
                    if furred {
                        // The patches fade out by themselves, well inside the ball.
                        face(s: s)
                    } else {
                        face(s: s).rotationEffect(.degrees(faceTilt)).mask(outline)
                    }
                }
                .scaleEffect(x: 1 + squash, y: 1 - squash, anchor: .bottom)
                .rotationEffect(.degrees(bodyTilt), anchor: .bottom)
                .offset(x: lean.shift.width * s, y: lean.shift.height * s)
            }
        }
    }

    /// The rendered fur, for a circle big enough to see it.
    private func plush(s: CGFloat) -> Plush.Pictures? {
        kind == .circle && s >= MascotGeometry.detailScale ? Plush.pictures : nil
    }

    /// What a busy mood draws around the ball, outside its tilt and squash: sparkles
    /// while cleaning, a chasing trail of dots while thinking. Each fades with its mood's dial, so a mood change
    /// melts them in and out. A held pose (Reduce Motion) draws none of them.
    @ViewBuilder private func busyMarks(s: CGFloat) -> some View {
        let center = CGPoint(x: 50 * s, y: 50 * s)
        if params.sparkle > 0.01 {
            ForEach(0..<4, id: \.self) { k in
                let beat = time * 1.4 + Double(k) / 4
                let cycle = floor(beat)
                let phase = CGFloat(beat - cycle)
                // Each pop lands somewhere new round the ball, picked steadily from its cycle.
                let h = sin(cycle * 78.233 + Double(k) * 19.19) * 43758.5453
                let angle = CGFloat(h - floor(h)) * 2 * .pi
                let r: CGFloat = 52 + 7 * CGFloat(k % 2)
                let size = (k % 2 == 0 ? 17 : 12) * sin(.pi * phase) * s
                Sparkle()
                    .fill(Look.mascotBusy.opacity(Double(params.sparkle)))
                    .frame(width: size, height: size)
                    .rotationEffect(.degrees(Double(phase) * 40))
                    .position(x: center.x + r * cos(angle) * s, y: center.y + r * sin(angle) * s)
            }
        }
        if params.orbit > 0.01 {
            ForEach(0..<3, id: \.self) { k in
                let angle = CGFloat(time * 3.2) - CGFloat(k) * 0.42 - .pi / 2
                let r: CGFloat = 48
                // Never under a few points, so the trail still reads on the chat's small avatar.
                let dot = max((5.5 - CGFloat(k) * 1.2) * s, 3.4 - CGFloat(k) * 0.8)
                Circle()
                    .fill(Look.mascotBusy.opacity(Double(params.orbit) * (1 - Double(k) * 0.28)))
                    .frame(width: dot, height: dot)
                    .position(x: center.x + r * cos(angle) * s, y: center.y + r * sin(angle) * s)
            }
        }
    }

    /// Two upright capsule eyes, the same shape in every mood. A mood only moves them: up and aside while
    /// thinking, darting while working, lifted when pleased, low when sleepy. Blinks are the one squeeze.
    /// The fur ball's eyes and smile are rendered pictures (`Plush`) and stay where they sit in the fur: the whole
    /// ball leans instead (`MascotGeometry.lean`). A blink picks the next picture.
    @ViewBuilder private func face(s: CGFloat) -> some View {
        // The star's eyes sit left of centre and slant more, as in the reference render.
        let centerX: CGFloat = kind == .star ? 46 : 50
        let spread: CGFloat = kind == .star ? 12 : 11
        let eyeY: CGFloat = kind == .pill ? 48 : kind == .drop ? 44 : 42
        // The fur ball's face is rendered in its fur; the lit ball's stays painted.
        let plush = plush(s: s)
        let gaze = MascotGeometry.gazeOffset(kind: kind, params: params, time: time, still: still || plush != nil)
        let ponder = plush == nil ? params.ponder : 0
        // Thinking holds the look up and to the left; the blend melts it in and out with the mood.
        let gx = (gaze.x - 8 * ponder) * s
        let gy = (gaze.y - 7 * ponder) * s
        let blink = MascotGeometry.blinkEyeOpen(
            at: time, every: params.blinkEvery, base: params.eyeOpen, still: still, cycles: params.clocks(at: time).blinks)
        let jumpLid = MascotGeometry.jumpLid(kind: kind, params: params, time: time, still: still || plush != nil)
        let open = min(blink, params.eyeOpen * (1 - jumpLid))
        // The lid comes down from the top: the eye's foot stays where it was, and a shut eye squeezes a touch wider.
        let shut = 1 - open / max(params.eyeOpen, 0.01)
        let squeeze = 1 + 0.14 * shut
        // Pleased lifts the eyes a little; the shape never changes, only where the eyes sit.
        let eyeLift = max(0, params.cheer - 0.5) * 4
        let circleSway: CGFloat = still || plush != nil ? 0 : CGFloat(sin(time * 1.3)) * 2.5
        let baseLean: CGFloat = kind == .circle ? circleSway * 0.4 - 14 * ponder : kind == .star ? 20 : params.gazeRate > 2 ? 26 : 12
        ForEach([-1, 1], id: \.self) { side in
            let isCircle = kind == .circle
            let lean = baseLean - CGFloat(side) * params.splay
            let boxX: CGFloat = isCircle ? (side < 0 ? 41 : 59) : centerX + CGFloat(side) * spread
            let boxY: CGFloat = isCircle ? 41 : eyeY
            // The eye on the side the look turns to sits further round the ball, so it narrows: the face turns
            // on a sphere instead of sliding over a disc.
            let turn: CGFloat = isCircle ? 1 - 0.22 * min(1, max(0, CGFloat(side) * gaze.x / 7)) : 1
            let circleEye = MascotGeometry.eyeSize(detailed: s >= MascotGeometry.detailScale)
            let eyeWidth: CGFloat = (isCircle ? circleEye.width : 4.4) * turn
            let eyeHeight: CGFloat = isCircle ? circleEye.height : 8.5
            // The circle's eyes ride the disc as it breathes and fluffs: centre and size scale with the
            // outline at the eye tip's own angle, so the farthest point always sits at the same fraction
            // of the local outline instead of poking past it.
            let leanRad = lean * .pi / 180
            let ride = MascotGeometry.rideFactor(
                kind: kind, params: params, boxX: boxX + sin(leanRad) * eyeHeight / 2,
                boxY: boxY - cos(leanRad) * eyeHeight / 2, time: time)
            let centerY: CGFloat = isCircle ? 50 : boxY
            let cx = (50 + (boxX - 50) * ride) * s + gx
            let cy = centerY + (boxY - centerY) * ride
            Group {
                if let plush {
                    // The lid falls inside the picture, foot in place, so nothing here squeezes.
                    PlushPatch(
                        picture: plush.eyes[Plush.blinkStep(open: open)][side < 0 ? 0 : 1], scale: s,
                        stretch: CGSize(width: turn * ride, height: ride))
                } else {
                    Capsule()
                        .fill(ink)
                        .overlay(alignment: .top) {
                            if isCircle && open > 0.6 && s >= MascotGeometry.detailScale {
                                Circle()
                                    .fill(Look.mascotGlint)
                                    .frame(width: eyeWidth * 0.36 * s, height: eyeWidth * 0.36 * s)
                                    .offset(x: -eyeWidth * 0.12 * s, y: eyeWidth * 0.28 * s)
                            }
                        }
                        .frame(width: eyeWidth * ride * s * squeeze, height: eyeHeight * ride * s * open)
                        .offset(y: eyeHeight * ride * s * params.eyeOpen * shut * 0.42)
                }
            }
            .rotationEffect(.degrees(lean))
            .position(x: cx, y: (cy + gy / s - eyeLift) * s)
        }
        if kind == .circle && s >= MascotGeometry.detailScale {
            // A little mouth under the eyes, following their gaze: a quiet smile, wider when
            // pleased, smaller and pulled aside while thinking.
            let mouthX = 50 + gaze.x - 4 * ponder
            let mouthY = 55.2 + gaze.y - 7 * ponder - eyeLift * 0.6
            let smile = MascotGeometry.smile(cheer: params.cheer)
            let half = smile.half - 1.2 * max(0, params.ponder)
            if let plush {
                let step = Plush.smileStep(cheer: params.cheer)
                let rendered = MascotGeometry.smile(cheer: Plush.cheer(smileStep: step)).half
                PlushPatch(picture: plush.smiles[step], scale: s, stretch: CGSize(width: half / rendered, height: 1))
                    .position(x: mouthX * s, y: (mouthY + Plush.smileDrop) * s)
            } else {
                Path { p in
                    p.move(to: CGPoint(x: (mouthX - half) * s, y: mouthY * s))
                    p.addQuadCurve(
                        to: CGPoint(x: (mouthX + half) * s, y: mouthY * s),
                        control: CGPoint(x: mouthX * s, y: (mouthY + smile.curve) * s))
                }
                .stroke(Look.mascotMouth, style: StrokeStyle(lineWidth: 2.6 * s, lineCap: .round))
            }
        }
    }

}

/// A four-point twinkle: the sparkle a clean thing gives off.
struct Sparkle: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        let waist = r * 0.22
        var p = Path()
        for i in 0..<8 {
            let a = CGFloat(i) * .pi / 4 - .pi / 2
            let d = i % 2 == 0 ? r : waist
            let pt = CGPoint(x: c.x + d * cos(a), y: c.y + d * sin(a))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

/// A living buddy: the clock drives its wobble, breathing, blinking, and gaze. A mood change melts over a moment
/// rather than stepping. Reduced motion holds one calm pose. Purely a companion: the words carry the meaning.
struct MascotView: View {
    var kind: MascotKind
    var mood: MascotMood
    var width: CGFloat
    var phase: Double = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var activeState
    @State private var from = Date()
    @State private var previous: MascotMood = .idle
    /// Where the last mood change started from: the blend in progress, not the old mood, so a quick
    /// second change carries on from where the buddy is.
    @State private var start: MascotParams?
    @State private var clock = MascotClock()

    var body: some View {
        // 30 fps is plenty for a slow wobble; the clock stops with Reduce Motion or when the window is in the background.
        TimelineView(AnimationTimelineSchedule(minimumInterval: 1.0 / 30, paused: reduceMotion || activeState == .inactive)) { timeline in
            MascotFigure(
                kind: kind, params: params(at: timeline.date), time: time(at: timeline.date),
                motion: reduceMotion ? .still : .full
            )
            .transition(.opacity)
        }
        .id(kind)
        // A swap springs in; with Reduce Motion there is no animation and the new buddy is simply there.
        .moves(with: kind, Motion.settle)
        .frame(width: width, height: width)
        .accessibilityHidden(true)
        .onChange(of: mood) { old, _ in
            let now = Date()
            start = blended(at: now, previous: previous)
            previous = old
            from = now
        }
    }

    private func time(at date: Date) -> Double {
        reduceMotion ? 2.2 + phase : date.timeIntervalSinceReferenceDate * MascotClock.tempo + phase
    }

    private func params(at date: Date) -> MascotParams {
        var params = blended(at: date, previous: previous)
        if !reduceMotion { params.clocks = clock.tick(to: date.addingTimeInterval(phase), at: params) }
        return params
    }

    private func blended(at date: Date, previous: MascotMood) -> MascotParams {
        if mood == previous { return MascotParams.of(mood) }
        let elapsed = date.timeIntervalSince(from) * 2.5
        return MascotParams.blend(start ?? MascotParams.of(previous), MascotParams.of(mood), CGFloat(elapsed))
    }
}

/// A buddy's rhythms, run on frame by frame. A class, so moving it on never redraws the view by itself.
final class MascotClock {
    /// How fast every mood plays: below 1 the buddy breathes, wobbles, looks and blinks slower. Calm, not busy.
    static let tempo = 0.45

    private var last: Date?
    private var clocks: MascotClocks?

    func tick(to date: Date, at params: MascotParams) -> MascotClocks {
        var now = clocks ?? params.clocks(at: date.timeIntervalSinceReferenceDate * Self.tempo)
        // A late frame or a window coming back moves the rhythms on by one frame's worth, never by the gap.
        if let last { now.advance(by: min(max(0, date.timeIntervalSince(last)), 1.0 / 15) * Self.tempo, at: params) }
        last = date
        clocks = now
        return now
    }
}
