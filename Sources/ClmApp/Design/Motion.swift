import SwiftUI

// How the app moves: few motions, short and plain. Springs without bounce, as nothing here follows a flick. Every
// animation in the app names one of these, and `DesignSystemTests` fails on a curve or a duration written anywhere else.
// Nothing moves on a timer while work runs, and the sidebar, Back, Forward and search never move.

enum Motion {
    static let quick = Animation.snappy(duration: 0.2)
    static let standard = Animation.smooth(duration: 0.3)
    /// The Clean number landing, and its page settling with it. Longer on purpose: it is what the app is about.
    static let settle = Animation.smooth(duration: 0.35)
    /// All that is left when the Mac asks for less motion: opacity only, with a strong ease-out.
    static let fade = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.2)
    /// Waiting with nothing to show yet: a slow breath, over and over. Never when the Mac asks for less motion.
    static let breath = Animation.easeInOut(duration: 0.8)
    /// A ring turning while its fraction is unknown: one even turn a second, repeated by the caller.
    static let turning = Animation.linear(duration: 1)
    /// The light crossing a page of stand-ins until its first reading, repeated by the caller. Never with less motion.
    static let sweep = Animation.easeInOut(duration: 1.6)
    /// An AppKit window growing or shrinking to its new content, in step with `standard` inside it.
    static let window: TimeInterval = 0.3
}

extension View {
    /// Motion that shows cause and effect, and none of it when the Mac asks for less. `value` is what changed: key it
    /// on a result, never on a reading that changes while work runs.
    func moves<V: Equatable>(with value: V, _ motion: Animation = Motion.standard) -> some View {
        modifier(Moves(value: value, motion: motion))
    }

    /// A filled or glass capsule under a press: it shrinks to 0.97 and dims. With less motion, the dimming alone
    /// answers. For what has a shape; bare words and tabs only dim.
    func presses(_ pressed: Bool) -> some View { modifier(Presses(pressed: pressed)) }

    /// Comes and goes with a fade. A fade moves nothing, so it stays, shorter, when the Mac asks for less motion.
    func fades() -> some View { modifier(Fades { .opacity.animation($0) }) }

    /// Rises from the window's bottom edge and leaves back to it, fading as it goes; only the fade when the Mac asks
    /// for less motion. For what floats over a page's foot: the bottom bar.
    func rises() -> some View { modifier(Rises()) }

    /// The end of some work: it fades in where the spinner was, which is gone at once, so the two are never drawn
    /// over each other. Never on what answers a press.
    func settles() -> some View { modifier(Fades { .asymmetric(insertion: .opacity.animation($0), removal: .identity) }) }

    func answersAtOnce<V: Equatable>(to value: V) -> some View { transaction(value: value) { $0.animation = nil } }
}

private struct Moves<V: Equatable>: ViewModifier {
    var value: V
    var motion: Animation
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View { content.animation(still ? nil : motion, value: value) }
}

private struct Fades: ViewModifier {
    var transition: (Animation) -> AnyTransition
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View { content.transition(transition(still ? Motion.fade : Motion.standard)) }
}

private struct Rises: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        content.transition(
            still ? .opacity.animation(Motion.fade) : .move(edge: .bottom).combined(with: .opacity).animation(Motion.standard))
    }
}

private struct Presses: ViewModifier {
    var pressed: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        content
            .scaleEffect(pressed && !still ? 0.97 : 1)
            .opacity(pressed ? 0.7 : 1)
            .moves(with: pressed, Motion.quick)
            // Outside the scale: the capsule keeps its full size to the pointer while it looks smaller.
            .contentShape(Capsule())
    }
}
