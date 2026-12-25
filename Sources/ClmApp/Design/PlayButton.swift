import SwiftUI

/// Plays a sound, beside the row's other controls: the speaker alone, as every volume control draws it, in the quiet
/// capsule of the buttons around it. Its words are in the help and for VoiceOver.
struct PlayButton: View {
    var action: () -> Void

    var body: some View {
        Button(L10n.t("Play the sound"), systemImage: "speaker.wave.2", action: action)
            .labelStyle(.iconOnly)
            .ghostCapsule()
            .help(L10n.t("Play the sound"))
    }
}
