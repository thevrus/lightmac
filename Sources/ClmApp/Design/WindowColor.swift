import SwiftUI

/// A colour over the window's glass, page and sidebar alike, Settings > General. None is the app's own look.
enum WindowColor: String, CaseIterable {
    case none, blue, green, purple, red, orange, graphite

    var title: String {
        switch self {
        case .none: L10n.t("None")
        case .blue: L10n.t("Blue")
        case .green: L10n.t("Green")
        case .purple: L10n.t("Purple")
        case .red: L10n.t("Red")
        case .orange: L10n.t("Orange")
        case .graphite: L10n.t("Graphite")
        }
    }
}

/// The window colour, between the page's ground and what stands on it. Deep in dark and pale in light, so every word
/// keeps its contrast (`ContrastTests`).
struct WindowWash: View {
    @Environment(AppModel.self) private var app: AppModel?

    var body: some View {
        if let wash = Look.tint(app?.settings.windowColor ?? .none)?.wash {
            LinearGradient(colors: [wash.from, wash.to], startPoint: .top, endPoint: .bottom)
                .accessibilityHidden(true)
        }
    }
}

/// One colour to pick: a disc of it, or a struck-out one for none.
private struct ColorDisc: View {
    var color: WindowColor

    var body: some View {
        ZStack {
            if let disc = Look.tint(color)?.disc {
                Circle().fill(LinearGradient(colors: [disc.from, disc.to], startPoint: .topLeading, endPoint: .bottomTrailing))
            } else {
                Circle().fill(Look.inkTrack)
                Image(systemName: "line.diagonal").font(Type.tile).foregroundStyle(Look.warmMuted)
            }
        }
        .overlay { Circle().strokeBorder(Look.inkHairline, lineWidth: 1) }
        .frame(width: Look.settingsDisc, height: Look.settingsDisc)
    }
}

/// The colours in a row of a Settings card, the chosen one ringed. A disc says it all, so its name is a tooltip.
struct WindowColorPicker: View {
    var title: String
    var detail: String
    @Binding var selection: WindowColor

    var body: some View {
        HStack(spacing: Space.line) {
            PickerTitle(title: title, detail: detail)
            Spacer(minLength: Space.item)
            ForEach(WindowColor.allCases, id: \.self) { color in
                PictureButton(name: color.title, isChosen: color == selection, ring: Circle()) {
                    selection = color
                } picture: {
                    ColorDisc(color: color)
                }
                .help(color.title)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}
