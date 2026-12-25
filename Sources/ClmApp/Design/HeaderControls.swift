import SwiftUI

// The header's controls, one set over every page: a capsule of glass, one height, the toolbar's words in ink. Words stand
// in a capsule of their own; symbols that belong together share one, as Back and Forward do.

extension EnvironmentValues {
    /// This button shows its symbol only, so it is as wide as Back and Forward and not padded as words are.
    @Entry var headerIcon = false
    /// Inside a `HeaderGroup`, whose glass is drawn once for all of them.
    @Entry var headerGrouped = false
}

/// A button in the header. The pointer lights a capsule inside the glass; nothing moves.
struct HeaderButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.headerIcon) private var icon
        @Environment(\.headerGrouped) private var grouped
        @State private var hovered = false

        var body: some View {
            if grouped { face } else { face.liquidCapsule(fallback: Look.inkTrack) }
        }

        private var face: some View {
            configuration.label
                .font(Type.toolbar)
                .lineLimit(1)
                .foregroundStyle(!isEnabled ? Look.faint : hovered ? Look.warmInk : Look.ink)
                .opacity(configuration.isPressed ? 0.5 : 1)
                .padding(.horizontal, icon ? 0 : Space.item)
                // Alone, a symbol's capsule is a circle.
                .frame(width: icon ? (grouped ? Look.settingsStep : Look.subNavTrackHeight) : nil, height: Look.subNavTrackHeight)
                .background {
                    if isEnabled && hovered { Capsule().fill(Look.warmHoverRow).padding(Space.line / 2) }
                }
                .contentShape(Rectangle())
                .onHover { hovered = $0 }
                // Going off under the pointer: it may leave unheard, and must not come back lit.
                .onChange(of: isEnabled) { if !isEnabled { hovered = false } }
        }
    }
}

/// Symbols that belong together, in one capsule: Back and Forward, Sort and Refresh.
struct HeaderGroup: ViewModifier {
    func body(content: Content) -> some View {
        HStack(spacing: 0) { content }
            .environment(\.headerGrouped, true)
            .background { StillGround() }
            .liquidCapsule(fallback: Look.inkTrack)
    }
}
