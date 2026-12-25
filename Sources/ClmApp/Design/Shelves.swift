import SwiftUI

// A page of apps, as a store front lays them out: the page of shelves, app pictures, titles, lines and controls.
// Install and Updates use it. The Store's own parts (shelves, cells, cards, an app's header) are in StoreParts.swift.

extension EnvironmentValues {
    /// How many cells a shelf shows before See All: whole rows at the window's width.
    @Entry var shelfCells = 6
    @Entry var appPlace = AppPlace.cell
    @Entry var pricedShelves = false
}

enum AppPlace { case cell, card, header }

struct Shelves<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @State private var columns = 2

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.region) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                // A row's button is the dark pill, never macOS's grey rectangle.
                .rowActions()
        }
        .topFade()
        .onGeometryChange(for: Int.self) {
            max(1, Int(($0.size.width - 2 * Look.margin + Space.section) / (Look.shelfCell + Space.section)))
        } action: {
            columns = $0
        }
        .environment(\.shelfCells, columns == 1 ? 4 : columns == 2 ? 6 : columns * 2)
        .rows()
    }
}

/// Rows with a line between them, on a page that is not a form.
struct RowStack<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        // No card around the group and no rule between rows, only space.
        VStack(spacing: Space.item) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .rowActions()
    }
}

/// How an app or tool is pictured: its own icon, one we ship in a file, the Terminal's picture for a
/// command-line tool or a cask with no icon, or the system's app picture for any other app. Never a letter tile.
enum AppFace {
    case image(NSImage)
    /// A shipped icon's file, read away from the main thread.
    case file(URL)
    /// The Terminal app's icon: a command-line tool, or a cask we have no icon for.
    case terminal
    /// The system's own picture of an app, a blank grid: only for an installed app Homebrew does not know.
    case generic
    /// Not looked up yet: `ItemIcon` shows the system's app picture and resolves it away from the main thread
    /// (`AppIcons.face`). A page's first draw never waits on the disk for a row's icon.
    case pending(path: String?, token: String?, name: String, tool: Bool)
}

/// The one shared icon view: every row that shows an app or a tool draws through here, at the size the
/// row asks for (the row icon by default, `FoldColumns.iconWidth`). The request form resolves the face
/// away from the main thread through `AppIcons`' cache and shows the system's app picture until it lands.
struct ItemIcon: View {
    var size: CGFloat = FoldColumns.iconWidth
    private enum Source {
        case face(AppFace)
        case request(path: String?, token: String?, name: String, tool: Bool)
    }

    private var source: Source
    /// The face the last request found, with the request it answered: a view reused for another app ignores it.
    @State private var resolved: (key: String, face: AppFace)?

    init(_ face: AppFace, size: CGFloat = FoldColumns.iconWidth) {
        if case .pending(let path, let token, let name, let tool) = face {
            source = .request(path: path, token: token, name: name, tool: tool)
        } else {
            source = .face(face)
        }
        self.size = size
    }

    init(path: String? = nil, token: String? = nil, name: String, tool: Bool = false, size: CGFloat = FoldColumns.iconWidth) {
        source = .request(path: path, token: token, name: name, tool: tool)
        self.size = size
    }

    var body: some View {
        Group {
            switch source {
            case .face(let face): faceView(face)
            case .request(let path, let token, let name, let tool):
                // A face already in the cache shows on the first draw, without a frame of the placeholder.
                faceView(
                    resolved.flatMap { $0.key == requestKey ? $0.face : nil }
                        ?? AppIcons.known(path: path, token: token, name: name, tool: tool) ?? .generic)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: requestKey) {
            guard case .request(let path, let token, let name, let tool) = source else { return }
            let key = requestKey
            resolved = (key, await AppIcons.resolve(path: path, token: token, name: name, tool: tool))
        }
    }

    private var requestKey: String {
        switch source {
        case .face: ""
        case .request(let path, let token, let name, let tool): "\(path ?? "")|\(token ?? "")|\(name)|\(tool)"
        }
    }

    @ViewBuilder private func faceView(_ face: AppFace) -> some View {
        switch face {
        case .image(let image): Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
        case .file(let url): FilePicture(url: url) { genericView }
        case .terminal: Image(nsImage: Self.terminal).resizable().interpolation(.high).scaledToFit()
        case .generic, .pending: genericView
        }
    }

    private var genericView: some View {
        Image(nsImage: Self.generic).resizable().interpolation(.high).scaledToFit()
    }

    @MainActor private static let generic = AppIcons.genericApp

    /// The Terminal's own picture; where Terminal is not found (it always is, on a Mac), the unix-executable kind's.
    @MainActor private static let terminal: NSImage = {
        let terminal = "/System/Applications/Utilities/Terminal.app"
        if FileManager.default.fileExists(atPath: terminal) {
            return NSWorkspace.shared.icon(forFile: terminal)
        }
        return AppIcons.genericApp
    }()
}

/// A collapsed group row's leading stack: the first few items' icons, overlapping.
/// Decorative beside the row's words, so hidden from VoiceOver.
struct IconStack: View {
    var faces: [AppFace]
    var size: CGFloat = Look.iconStack

    var body: some View {
        HStack(spacing: -size * 0.45) {
            ForEach(Array(faces.prefix(4).enumerated()), id: \.offset) { _, face in
                ItemIcon(face, size: size)
            }
        }
        .accessibilityHidden(true)
    }
}

/// An app's picture at a size: `ItemIcon`, kept for the rows that already ask for a picture by face.
struct AppPicture: View {
    var icon: AppFace
    var size: CGFloat

    var body: some View {
        ItemIcon(icon, size: size)
    }
}

/// A picture read from its file away from the main thread, so a long page scrolls while it fills in.
private struct FilePicture<Empty: View>: View {
    var url: URL
    @ViewBuilder var empty: () -> Empty
    @State private var read: (url: URL, image: CGImage)?

    var body: some View {
        let image = read?.url == url ? read?.image : Pictures.known(url)
        Group {
            if let image {
                Image(decorative: image, scale: 2).resizable().interpolation(.high).scaledToFit()
            } else {
                empty()
            }
        }
        .task(id: url) {
            guard image == nil, let image = await Pictures.read(url), !Task.isCancelled else { return }
            read = (url, image)
        }
    }
}

@MainActor private enum Pictures {
    private static let cache: NSCache<NSURL, CGImage> = {
        let cache = NSCache<NSURL, CGImage>()
        // About 60 MB of small pictures: more than any page shows at once.
        cache.countLimit = 400
        return cache
    }()

    static func known(_ url: URL) -> CGImage? { cache.object(forKey: url as NSURL) }

    static func read(_ url: URL) async -> CGImage? {
        let image = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
                .map(SquareIcons.shaped)
        }.value
        if let image { cache.setObject(image, forKey: url as NSURL) }
        return image
    }
}

struct AppTitle: View {
    var icon: AppFace
    var name: String
    var line = ""

    var body: some View {
        HStack(spacing: Space.item) {
            AppPicture(icon: icon, size: Look.underIcon)
            VStack(alignment: .leading, spacing: Space.line) {
                Text(name)
                if !line.isEmpty { Text(line).monospacedDigit().detail() }
            }
            .lineLimit(1)
        }
    }
}

/// What can be done with an app, and its price: under the button in a cell, beside it where there is room. In a cell all
/// are one width, so buttons line up and nothing moves when one changes.
struct AppControls<Control: View>: View {
    var price: String?
    @Environment(\.pricedShelves) private var priced
    @ViewBuilder var control: Control
    @Environment(\.appPlace) private var place

    var body: some View {
        switch place {
        case .cell:
            // The note's line is held even when empty, so every button in a column sits at the same height.
            // Centred under the button, as the App Store puts its price under Get: trailing put "Paid"
            // under the button's right edge, away from its word.
            VStack(alignment: .center, spacing: Space.line) {
                control
                if let price { Text(price).fine() } else if priced { Text(" ").fine().accessibilityHidden(true) }
            }
            .frame(width: Look.appControl, alignment: .center)
        case .card, .header:
            // The note stands on the same line as the button's title, as text beside text reads: no padding or offset.
            HStack(alignment: .firstTextBaseline, spacing: Space.pair) { parts }
        }
    }

    @ViewBuilder private var parts: some View {
        control
        if let price { Text(price).fine() }
    }
}

/// The button beside an app: Get, Open, Update. A quiet capsule in a cell or a card, a large button at the top of the
/// app's own page, where `weight` says whether it is what the page is about.
struct AppButton: View {
    var title: String
    var app: String
    var weight: ButtonWeight
    var action: @MainActor () async -> Void
    @Environment(\.appPlace) private var place

    init(_ title: String, app: String, weight: ButtonWeight = .main, action: @escaping @MainActor () async -> Void) {
        self.title = title
        self.app = app
        self.weight = weight
        self.action = action
    }

    var body: some View {
        Group {
            switch place {
            // The App Store's size: a short pill under the name, not the screen's tall one.
            case .header: Button(title) { run() }.bigButton(weight).compactButtons()
            case .cell, .card:
                // Cancel, which only takes back a wait, is quieter than what changes the Mac.
                Button(role: weight == .quiet ? .cancel : nil) {
                    run()
                } label: {
                    Text(title)
                }.rowActions()
            }
        }
        .accessibilityLabel("\(title) \(app)")
    }

    private func run() { Task { await action() } }
}

/// One fact in an app's line, in the color of what it says: a new version in the accent, "Active now" in green.
struct LineBit: Hashable {
    enum Tone { case plain, accent, good }
    var text: String
    var tone = Tone.plain
    /// Plain words just before it, in the same bit: "1.1.2 → " before a new version.
    var before = ""
}

struct AppLine<Control: View>: View {
    var icon: AppFace
    var name: String
    var bits: [LineBit]
    @ViewBuilder var control: () -> Control

    var body: some View {
        HStack(alignment: .center, spacing: Space.item) {
            AppPicture(icon: icon, size: Look.underIcon)
            VStack(alignment: .leading, spacing: Space.line) {
                Text(name).font(Type.heading).foregroundStyle(Look.warmInk).lineLimit(1)
                line.font(Type.small).monospacedDigit().foregroundStyle(Look.warmMuted).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: Space.item)
            control().rowActions()
        }
        .padding(.vertical, Look.rowPad)
    }

    private var line: Text {
        bits.enumerated().reduce(Text(verbatim: "")) { text, item in
            let (i, bit) = item
            let gap = (i == 0 ? "" : " · ") + bit.before
            switch bit.tone {
            case .plain: return Text("\(text)\(gap)\(bit.text)")
            case .accent: return Text("\(text)\(gap)\(Text(bit.text).foregroundStyle(Look.warmAccent))")
            case .good: return Text("\(text)\(gap)\(Text(bit.text).foregroundStyle(Look.good))")
            }
        }
    }
}

extension AppLine where Control == EmptyView {
    init(icon: AppFace, name: String, bits: [LineBit]) { self.init(icon: icon, name: name, bits: bits) { EmptyView() } }
}
