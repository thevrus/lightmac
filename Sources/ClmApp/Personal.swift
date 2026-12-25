import AppKit
import BrewKit
import SwiftUI

/// The app's icon, Settings > General: the one it ships with, or the mascot winking on a colour. The pictures are
/// `Catalog/app-icons`, which `design/mascot/alternates.sh` writes. macOS keeps an app's own icon wherever the app is
/// not running, so the pick shows in the Dock and the app switcher while LightMac is open.
enum AppIconChoice: String, CaseIterable {
    case original, blue, orange, black

    var title: String {
        switch self {
        case .original: L10n.t("Original")
        case .blue: L10n.t("Blue")
        case .orange: L10n.t("Orange")
        case .black: L10n.t("Black")
        }
    }

    /// The shipped file, or `nil` for the original, which is the app's own.
    var file: URL? { self == .original ? nil : CatalogFiles.sibling("app-icons/\(rawValue).heic") }

    @MainActor private static var read: [AppIconChoice: NSImage] = [:]

    /// Its picture, read once. A file that is missing shows the original.
    @MainActor var picture: NSImage {
        if let known = Self.read[self] { return known }
        let picture = file.flatMap(NSImage.init(contentsOf:)) ?? Plush.icon
        Self.read[self] = picture
        return picture
    }

    /// `nil` hands the Dock back to the app's own icon, which follows the system's dark, clear and tinted looks.
    @MainActor func apply() { NSApp.applicationIconImage = file == nil ? nil : picture }
}

/// An icon to pick, or the picked one on Settings' own rows. Its art is zoomed past the margin the Dock wants.
struct AppIconPicture: View {
    var icon: AppIconChoice
    var side: CGFloat = Look.settingsAppIcon

    var body: some View {
        Image(nsImage: icon.picture).resizable().interpolation(.high)
            .scaleEffect(Look.settingsIconZoom)
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}
