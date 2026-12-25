import SwiftUI

// Clean's layout: a centred column on the page, our drop at the top, one
// rounded headline, quiet words under it, and the one white capsule button. Lists under the hero are flat and
// uncarded; what acts on a whole list floats in the glass bar under it (`bottomBar`).

/// Clean's top: the drop centred over the words, the words centred, and the one button under them.
/// While a scan runs there is no button at all: the status line says the stage.
struct CleanHero<Words: View, Action: View>: View {
    var mood: MascotMood
    @ViewBuilder var words: () -> Words
    @ViewBuilder var action: () -> Action
    @Environment(AppModel.self) private var app: AppModel?
    /// The height of the page the hero sits in, so a short window gets a smaller mascot.
    @State private var page: CGFloat = .infinity

    var body: some View {
        VStack(alignment: .center, spacing: Space.item) {
            MascotView(
                kind: app?.settings.mascotKind ?? .circle, mood: mood,
                width: page < Look.heroShortPage ? Look.heroMascotCompact : Look.heroMascotWidth)
            words()
            action().environment(\.inHero, true)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, Space.group)
        .background {
            Color.clear.containerRelativeFrame(.vertical)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    page = $0
                }
        }
    }
}

/// "116.99 GB found": the number and its words in one rounded bold line, centred. The number rolls
/// once into place when a result lands; while a scan runs it changes in place and is never half-rolled.
struct CleanHeadline: View {
    var bytes: UInt64?
    var words: String
    var lands = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.pair) {
            if let bytes {
                Text(bytes.bytesText).monospacedDigit().contentTransition(lands ? .numericText() : .identity)
                    .layoutPriority(1)
            }
            Text(words).contentTransition(.opacity)
        }
        .font(Type.hero)
        .foregroundStyle(Look.warmInk)
        .multilineTextAlignment(.center)
        .moves(with: lands ? bytes : nil, Motion.settle)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The screen's one button: a white capsule, black words, sized by its words. Return presses it.
struct CleanPrimaryButton: View {
    var title: String
    var busy = false
    /// While Clean runs: the capsule fills as the bytes move, and says how far it has got.
    var progress: CleanModel.CleanProgress?
    /// Command Delete, where the button stands in a list's bar: it still only opens its question or cleans
    /// what is ticked, exactly as a press does.
    var trashKey = false
    var action: @MainActor () async -> Void

    var body: some View {
        CleanCapsule(title: title, busy: busy, progress: progress, trashKey: trashKey) { await action() }
            .keyboardShortcut(.defaultAction)
    }
}

/// Looks the same and asks before anything moves, so Return never presses it: a held key could answer a
/// question nobody read.
struct CleanRemoveButton: View {
    var title: String
    var busy = false
    var trashKey = false
    var action: @MainActor () async -> Void

    var body: some View {
        CleanCapsule(title: title, busy: busy, trashKey: trashKey) { await action() }
    }
}

/// What the two share: a title, and while the work runs the same white capsule, never faded. With progress it fills
/// from the left as the bytes move; before the first byte, an arc turns. A press answers in the same frame.
private struct CleanCapsule: View {
    var title: String
    var busy: Bool
    var progress: CleanModel.CleanProgress?
    var trashKey = false
    var action: @MainActor () async -> Void
    /// Shorter in the floating bar, whose height it must leave a gap in.
    @Environment(\.pillHeight) private var height

    var body: some View {
        Button {
            // Busy, a press does nothing; the button is not disabled, since a plain disabled button greys its white.
            guard !busy else { return }
            Task { await action() }
        } label: {
            HStack(spacing: Space.pair) {
                if busy, !moving { Spinner() }
                Text(words).monospacedDigit()
            }
            .font(Type.rowAction)
            .foregroundStyle(Look.onPrimary)
            .padding(.horizontal, Space.section)
            // Busy, it holds one width from "Checking" to the last byte, so the words never make it jump.
            .frame(
                minWidth: progress == nil ? Look.cleanButtonMinWidth : Look.cleanProgressMinWidth,
                minHeight: min(height, Look.cleanButtonHeight)
            )
            // Under the words, so the part already moved never dims them.
            .background(alignment: .leading) { fill }
            .background(Look.primaryFill, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!busy)
        .modifier(KeyMark(key: trashKey ? KeyboardShortcut(.delete, modifiers: .command) : nil))
        .answersAtOnce(to: busy)
        .accessibilityValue(fraction.map { Text($0, format: .percent.precision(.fractionLength(0))) } ?? Text(""))
    }

    private var moving: Bool { if case .moving = progress { true } else { false } }

    private var words: String {
        switch progress {
        case nil: title
        case .checking: L10n.t("Checking…")
        case .moving(let moved, let total): L10n.t("Moving %@", Self.movedText(moved, of: total))
        }
    }

    private var fraction: Double? {
        guard case .moving(let moved, let total) = progress, total > 0 else { return nil }
        return min(1, Double(moved) / Double(total))
    }

    /// The part already moved: the page's ink over the white, inside the capsule's own edge.
    private var fill: some View {
        GeometryReader { box in
            Rectangle()
                .fill(Look.primaryMoved)
                .frame(width: box.size.width * (fraction ?? 0))
                .moves(with: fraction, Motion.standard)
        }
        .clipShape(Capsule())
        .allowsHitTesting(false)
    }

    /// "4.2 of 22.0 GB": both in the total's unit, so only the first number changes as it goes.
    static func movedText(_ moved: UInt64, of total: UInt64) -> String {
        var scale = 1.0, unit = 0
        while Double(total) / scale >= 999.5, unit < 4 {
            scale *= 1000
            unit += 1
        }
        let digits = unit < 2 || Double(total) / scale >= 99.95 ? 0 : 1
        let part = (Double(min(moved, total)) / scale).formatted(.number.precision(.fractionLength(digits)))
        return L10n.t("%@ of %@", part, total.bytesText)
    }
}
