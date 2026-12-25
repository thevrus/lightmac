import AppKit
import SwiftUI

// The window itself is glass, as in Raycast and Linear: one smoked backdrop behind everything (`GlassBackdrop`
// below, painted once by the shell), the desktop blurred through it. Content still sits flat and solid on it:
// lists, form cards and sheets are opaque, and glass is only where a piece floats over the page: the pill nav
// capsule, the bar under a page and the screen's one button (drawn here); popovers, sheets and menus are
// macOS's own glass. Floating glass is tinted subtly to the section's pill track, never the neutral grey of a
// clear pane. macOS itself makes glass opaque for Reduce Transparency and outlines it for Increase Contrast,
// so neither look needs a switch of its own; the backdrop's smoked tint keeps it dark either way. One glass
// surface per piece of chrome: buttons inside a glass bar are filled, never glass on glass. Glass pieces side
// by side (the header's Back pill and tabs) share one `glassGroup`, so they are drawn as one set; the bottom
// bar sits in a group of its own so its glass can form out of the page (`.materialize`) as it comes.

extension EnvironmentValues {
    /// Inside a glass bar a button is filled, not glass: glass never lies on glass.
    @Entry var onGlass = false
    /// How tall the filled and ghost capsules stand: tall for a hero's or a bar's one action, compact beside a list,
    /// a title or in a sheet (`compactButtons()`).
    @Entry var pillHeight = Look.primaryPillHeight
}

extension View {
    /// A capsule of glass around what floats: the pill nav. Liquid Glass tinted to the section's pill track on
    /// macOS 26, the thin material under the same tint and its hairline before it, as `Floats` in Chat.swift draws
    /// the same idea for a shape.
    func glassCapsule() -> some View { modifier(GlassCapsule()) }

    /// A small floating control in Liquid Glass on macOS 26 (the status chip, the sub-tab track, a toast); before it,
    /// the given fill and one hairline. For controls over the page only, never for content (cards, rows).
    func liquidCapsule(fallback: Color, edge: Color = Look.inkHairline) -> some View {
        modifier(LiquidSurface(shape: Capsule(), fallback: fallback, edge: edge))
    }

    /// A round control over the page (a close button) in Liquid Glass; before macOS 26, the fill and one hairline.
    func liquidCircle(fallback: Color, edge: Color = Look.inkHairline) -> some View {
        modifier(LiquidSurface(shape: Circle(), fallback: fallback, edge: edge))
    }

    /// The command bar's glass: clear, so the page bends through it, with a lit lip along its edge.
    func paletteGlass(radius: CGFloat) -> some View { modifier(PaletteGlass(radius: radius)) }

    /// One small button over moving words (Go to Latest): Liquid Glass with a breath of light in it and a lit rim, so
    /// it reads as glass over an empty stretch of page too, where plain glass has nothing to bend.
    func litCapsule() -> some View { modifier(LitCapsule()) }

    /// A floating panel (a sheet, the command palette): Liquid Glass under the window's black, so words read as on
    /// the page; before macOS 26, the given fill and one hairline.
    func liquidPanel(radius: CGFloat, fallback: Color, tint: Color = Look.pageTint) -> some View {
        modifier(LiquidPanel(shape: RoundedRectangle(cornerRadius: radius, style: .continuous), fallback: fallback, tint: tint))
    }

    /// Glass pieces side by side, drawn as one set (`GlassEffectContainer` on macOS 26): they read the page under
    /// them together, so neighbours match. Two pieces blend only when nearer than `spacing`; keep it under the gap
    /// between them so each stays its own capsule.
    func glassGroup(spacing: CGFloat? = nil) -> some View { modifier(GlassGroup(spacing: spacing)) }

    /// What is chosen and the one button, floating over the end of the page. Use `shown` rather than an `if` around the
    /// page: the page keeps its scroll position when the bar comes and goes.
    func bottomBar<Bar: View>(shown: Bool = true, @ViewBuilder _ bar: () -> Bar) -> some View {
        modifier(FloatingBarChrome(shown: shown, bar: bar()))
    }

    /// The quiet big button beside the main one: `bigButton()` is the main weight, this is the other.
    func quietBigButton() -> some View { bigButton(.quiet) }

    func bigButton(_ weight: ButtonWeight = .main) -> some View { modifier(BigButton(weight: weight)) }

    /// Buttons side by side: a sheet's, a bar's, the actions under a row. Every one is the same height and shape, and
    /// only the main one is filled, whichever way each was made. A plain `Button` here needs nothing of its own.
    func buttonGroup() -> some View { quietBigButton().modifier(GroupButtons()).environment(\.onGlass, true) }

    /// The capsules inside at the compact height: an action beside a title or a list, a sheet's buttons. The page's
    /// one action in a hero and a bar's action keep the tall capsule.
    func compactButtons() -> some View { environment(\.pillHeight, Look.compactPillHeight) }
}

enum ButtonWeight { case main, quiet }

private struct GlassCapsule: ViewModifier {
    func body(content: Content) -> some View {
        // macOS 26: the nav is Liquid Glass, as the system's own toolbars are; it bends and lights what scrolls under
        // it and answers the pointer. Before it: a lift on the black page, white at a few percent and one hairline.
        // Held at its ideal size so a row never stretches it.
        if #available(macOS 26, *) {
            content
                .glassEffect(.regular.interactive(), in: .capsule)
                .fixedSize(horizontal: true, vertical: true)
        } else {
            content
                .background(Look.cardFill, in: Capsule())
                .overlay { Capsule().strokeBorder(Look.inkHairline, lineWidth: 1) }
                .fixedSize(horizontal: true, vertical: true)
        }
    }
}

private struct LiquidSurface<S: InsettableShape>: ViewModifier {
    var shape: S
    var fallback: Color
    var edge: Color
    /// On a glass panel the fill stands in: glass never lies on glass.
    @Environment(\.onGlass) private var onGlass

    func body(content: Content) -> some View {
        if #available(macOS 26, *), !onGlass {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content.background(fallback, in: shape).overlay { shape.strokeBorder(edge, lineWidth: 1) }
        }
    }
}

private struct LiquidPanel<S: InsettableShape>: ViewModifier {
    var shape: S
    var fallback: Color
    var tint: Color

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.background(tint, in: shape).glassEffect(.regular, in: shape)
        } else {
            content.background(fallback, in: shape).overlay { shape.strokeBorder(Look.inkHairline, lineWidth: 1) }
        }
    }
}

private struct PaletteGlass: ViewModifier {
    var radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if #available(macOS 26, *) {
            content
                .glassEffect(.clear.tint(Look.paletteTint), in: shape)
                .overlay { shape.strokeBorder(Look.paletteLip, lineWidth: 1).allowsHitTesting(false) }
        } else {
            content.background(Look.surface, in: shape).overlay { shape.strokeBorder(Look.inkHairline, lineWidth: 1) }
        }
    }
}

private struct LitCapsule: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content
                .glassEffect(.regular.tint(Look.litTint).interactive(), in: .capsule)
                .overlay { Capsule().strokeBorder(Look.litRim, lineWidth: 1).allowsHitTesting(false) }
        } else {
            content.background(Look.surface, in: Capsule()).overlay { Capsule().strokeBorder(Look.inkHairline, lineWidth: 1) }
        }
    }
}

private struct FloatingBarChrome<Bar: View>: ViewModifier {
    var shown: Bool
    var bar: Bar

    func body(content: Content) -> some View {
        // No edge effect behind it: a list runs on under the glass and fades toward the window's foot (`TopFade`).
        content.safeAreaInset(edge: .bottom, spacing: 0) { placed }
    }

    /// The bar's one geometry: the capsule's height and padding, the narrow column, its gap above the window's edge.
    /// Only the surface differs by system (`BarSurface`). The `if` sits in a stack that stays, so the bar can fade in
    /// and out instead of popping.
    private var placed: some View {
        VStack(spacing: 0) {
            if shown {
                row.padding(.leading, Space.group).padding(.trailing, Look.barInset)
                    .frame(height: Look.barHeight)
                    .modifier(BarSurface(tint: Look.warmTrack.opacity(0.70)))
                    .frame(maxWidth: Look.narrowWidth).frame(maxWidth: .infinity).padding(.horizontal, Look.margin)
                    .padding(.bottom, Look.barBottom)
                    .modifier(BarArrival())
            }
        }
        .glassGroup()
        .moves(with: shown)
        // A bar on its way out takes no click: its buttons can ask about a removal.
        .allowsHitTesting(shown)
    }

    private var row: some View {
        HStack(spacing: Space.pair) { bar }
            .frame(minHeight: Look.rowHeightCompact)
            .labeledContentStyle(RowLabel())
            .buttonGroup()
            .environment(\.pillHeight, Look.barPillHeight)
    }
}

private struct GlassGroup: ViewModifier {
    var spacing: CGFloat?

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// How the bar comes and goes. macOS 26: its glass forms out of the page and its words fade with it, as the chat's
/// floating capsule does; the bar's own `moves(with: shown)` gives the timing. Before it, or with less motion: it rises
/// from the window's edge (`rises`), only fading when the Mac asks for less motion.
private struct BarArrival: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        if #available(macOS 26, *), !still {
            content.glassEffectTransition(.materialize).transition(.opacity)
        } else {
            content.rises()
        }
    }
}

/// The bar capsule's surface: tinted glass on macOS 26, the thin material with a hairline edge before it.
private struct BarSurface: ViewModifier {
    var tint: Color

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular.tint(tint), in: .capsule)
        } else {
            content.background(Look.surface, in: Capsule()).overlay { Capsule().strokeBorder(Look.glassEdge, lineWidth: 1) }
        }
    }
}

private struct GroupButtons: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.buttonBorderShape(.capsule).controlSize(.large)
        } else {
            content.controlSize(.large)
        }
    }
}

private struct BigButton: ViewModifier {
    var weight: ButtonWeight
    @Environment(\.onGlass) private var onGlass
    @Environment(\.pillHeight) private var height

    func body(content: Content) -> some View {
        let prominent = weight == .main
        if onGlass {
            // A sheet's or a bar's main button is the same white capsule as the page's, never a grey system box.
            if prominent {
                content.buttonStyle(.primaryCapsule)
            } else {
                content.buttonStyle(QuietButtonStyle())
            }
        } else {
            // One shape and one height for both, so Undo in Clean's place does not make the row jump: the white
            // capsule with black words for the main button, the dark ghost capsule beside it. Never a grey rectangle.
            if prominent {
                content.buttonStyle(.primaryCapsule).frame(height: height)
            } else {
                content.buttonStyle(.ghost).frame(height: height)
            }
        }
    }
}

/// The words in a bottom bar: what is chosen, or what is going on. Every bar's words are the same color and end without
/// a period, like a label.
struct BarNote: View {
    var text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(Self.label(text)).foregroundStyle(Look.ink).monospacedDigit().lineLimit(2).fixedSize(horizontal: false, vertical: true)
    }

    static func label(_ text: String) -> String { text.hasSuffix(".") && !text.hasSuffix("...") ? String(text.dropLast()) : text }
}

/// One quiet action in a bottom bar: its words, and what pressing it does.
struct BarAction {
    var title: String
    var enabled = true
    var action: () -> Void
}

/// The bar's one filled action: its words, whether it can be pressed, and whether the work is running.
struct BarPrimaryAction {
    var title: String
    var enabled = true
    var busy = false
    var action: () -> Void
}

/// What a page on screen has picked, as its bottom bar shows it: the words for what is picked beside
/// any quiet actions, and the one filled action. Registered in `PageState` by `selectionBar`, read by
/// `BottomBar`; a bar with states of its own (Uninstall's undo, its checking) stays a template slot.
struct BarSelection {
    var summary: String?
    var secondary: [BarAction] = []
    var primary: BarPrimaryAction?
}

/// The bottom bar a template floats over its page when the screen registers a selection (CONTAINERS.md
/// section 2.2's composition shape): the summary, any quiet actions, and the one filled action, all read
/// from `PageState`. The glass capsule itself is the template's chrome.
struct BottomBar: View {
    @Environment(PageState.self) private var state: PageState?

    var body: some View {
        if let bar = state?.bar {
            HStack(spacing: Space.pair) {
                if let summary = bar.summary {
                    BarNote(summary)
                    Spacer()
                } else {
                    Spacer()
                }
                ForEach(Array(bar.secondary.enumerated()), id: \.offset) { _, action in
                    Button(action.title) { action.action() }
                        .disabled(!action.enabled)
                }
                if let primary = bar.primary {
                    Button {
                        primary.action()
                    } label: {
                        HStack(spacing: Space.pair) {
                            if primary.busy { Spinner() }
                            Text(primary.title)
                        }
                        .opacity(primary.busy ? 0.7 : 1)
                    }
                    .buttonStyle(.primaryCapsule)
                    .disabled(!primary.enabled || primary.busy)
                }
            }
        }
    }
}

// MARK: - The window's own glass

/// The one backdrop behind a window's content: the desktop through the system's window
/// blur, smoked with black at 40% (`Look.pageTint`), and the window made clear so the desktop can show. Not
/// `NSGlassEffectView`: its blur is narrower, has no setting, and left shapes behind the window readable. Painted
/// once per window, by the shell; pages never paint it again, or the tint would double where they sit. Reduced
/// Transparency makes the blur opaque and the tint keeps it dark.
struct GlassBackdrop: View {
    var body: some View {
        ZStack {
            BackdropEffect().ignoresSafeArea()
            Rectangle().fill(Look.pageTint).ignoresSafeArea()
            ClearWindow()
        }
        .accessibilityHidden(true)
    }
}

/// The desktop, blurred: a behind-window vibrancy view is what lets the wallpaper through, so the window must
/// be clear (`ClearWindow`) and this is all it draws. Follows the window's active state, as macOS chrome does.
private struct BackdropEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        // The window-background material: a plain blur of the desktop, in the app's appearance. HUD adds a grey veil
        // of its own, which turns the page grey once the tint is light enough to see through.
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        // Always on: the page stays the same black whether or not the window is in front.
        view.state = .active
        view.isEmphasized = false
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// Nothing drawn, one job: the window behind the glass goes clear, or the blur above never reaches the screen.
/// SwiftUI may not have given this view its window yet at make time, so the check runs again on the next pass
/// and once more after it, by which time the window is there; applied again on every update, so a window
/// SwiftUI repainted opaque goes clear again.
private struct ClearWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        clear(view.window)
        DispatchQueue.main.async { [weak view] in clear(view?.window) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { clear(view.window) }

    private func clear(_ window: NSWindow?) {
        window?.isOpaque = false
        window?.backgroundColor = .clear
    }
}
