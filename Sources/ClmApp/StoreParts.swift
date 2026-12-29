import SwiftUI

// The Store's own parts: a shelf, its grids, app cells and cards, an app's header and its facts. Layout only: every
// size is a token in Design/Tokens.swift.

struct ShelfView<Content: View>: View {
    var title: String
    var note = ""
    var more: (() -> Void)?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.group) {
            // A shelf's name is a section header like every page's: it never outranks the rows under it.
            VStack(alignment: .leading, spacing: Space.line) {
                SectionHeader(title: title) {
                    if let more {
                        Button("See all", action: more).inlineLink()
                            .accessibilityLabel("See all of \(title)")
                    }
                }
                if !note.isEmpty { Text(note).detail() }
            }
            content()
        }
    }
}

struct CellGrid<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: Look.shelfCell), spacing: Space.section, alignment: .top)], alignment: .leading,
            spacing: Space.group, content: content)
    }
}

struct LinkGrid<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: Look.linkCell), spacing: Space.section, alignment: .top)], alignment: .leading,
            spacing: 0, content: content)
    }
}

/// A category's symbol, by its id in `Catalog/categories.json`. One style for all, as the App Store's list: outline
/// symbols at one weight, each in a hue of its own. Never `.fill`.
enum CategoryLook {
    static let known: [String: String] = [
        "ai": "brain",
        "browsers": "safari",
        "cloud": "cloud",
        "communication": "bubble.left.and.bubble.right",
        "developer-tools": "hammer",
        "education": "graduationcap",
        "finance": "creditcard",
        "games": "gamecontroller",
        "design": "paintbrush.pointed",
        "menu-bar": "menubar.rectangle",
        "music": "music.note",
        "office": "briefcase",
        "productivity": "paperplane",
        "security": "lock",
        "utilities": "wrench.and.screwdriver",
        "video": "film",
        "wallpapers": "photo",
    ]

    static func of(_ id: String) -> String { known[id] ?? "square.grid.2x2" }

    static func hue(_ id: String) -> Color {
        switch id {
        case "browsers", "cloud", "menu-bar": Hue.sky
        case "communication", "finance": Hue.green
        case "developer-tools", "utilities": Hue.lime
        case "ai", "games": Hue.purple
        case "music", "design": Hue.pink
        case "education", "security": Hue.indigo
        case "office", "productivity": Hue.blue
        case "video", "wallpapers": Hue.teal
        default: Look.muted
        }
    }
}

struct LinkCell: View {
    var id: String
    var title: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.item) {
                Image(systemName: CategoryLook.of(id)).font(Type.symbol).symbolVariant(.none).foregroundStyle(CategoryLook.hue(id))
                    .frame(width: Look.linkSymbol)
                    .accessibilityHidden(true)
                Text(title).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(height: Look.linkRow)
        }
        .buttonStyle(RowButtonStyle())
    }
}

struct CardRow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        // The cards take as many columns as the page column holds: no card cut off at the edge.
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: Look.appCardMin), spacing: Space.item, alignment: .top)],
            alignment: .leading, spacing: Space.item
        ) { content }
    }
}

struct AppCell<Control: View>: View {
    var icon: AppFace
    var name: String
    var line: String
    /// Takes the place of the line, after something went wrong.
    var problem: String?
    var open: (() -> Void)?
    @ViewBuilder var control: () -> Control

    var body: some View {
        HStack(spacing: Space.item) {
            if let open {
                Button(action: open) { face }.buttonStyle(RowButtonStyle())
            } else {
                face.frame(maxWidth: .infinity, alignment: .leading)
            }
            control().environment(\.appPlace, .cell)
        }
        .frame(minHeight: Look.appCellHeight)
        .accessibilityElement(children: .contain)
    }

    private var face: some View {
        HStack(spacing: Space.item) {
            AppPicture(icon: icon, size: Look.appCellIcon)
            VStack(alignment: .leading, spacing: Space.line) {
                Text(name).font(Type.heading).lineLimit(1)
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Look.bad).font(Type.small).lineLimit(3)
                        .help(problem)
                } else if !line.isEmpty {
                    Text(line).detail().lineLimit(3)
                }
            }
            .multilineTextAlignment(.leading)
        }
    }
}

struct AppCard<Control: View>: View {
    var icon: AppFace
    var name: String
    var line: String
    var open: () -> Void
    @ViewBuilder var control: () -> Control

    var body: some View {
        VStack(alignment: .leading, spacing: Space.item) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: Space.item) {
                    AppPicture(icon: icon, size: Look.appCardIcon).marginOutside([.top, .leading])
                    VStack(alignment: .leading, spacing: Space.line) {
                        Text(name).font(Type.heading).lineLimit(1)
                        // Room for two lines, or the buttons of one row stand uneven. `reservesSpace` forgets the leading.
                        ZStack(alignment: .topLeading) {
                            Text(verbatim: " \n ").detail().hidden()
                            Text(line).detail().lineLimit(2)
                        }
                    }
                    .multilineTextAlignment(.leading)
                }
            }
            .buttonStyle(RowButtonStyle())
            control().frame(height: Look.appCardControl).environment(\.appPlace, .card)
        }
        // As wide as its column: a width of its own plus the inset ran over the gap and off the page's edge.
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(Space.group)
    }
}

extension AppPicture {
    /// An icon file is clear around its tile. Where text stands under the icon, that margin hangs outside, so the tile
    /// lines up with the words.
    fileprivate func marginOutside(_ edges: Edge.Set) -> some View { padding(edges, -size * (1 - SquareIcons.tile) / 2) }
}

struct AppHeader<Control: View>: View {
    var icon: AppFace
    var name: String
    var line: String
    @ViewBuilder var control: () -> Control

    var body: some View {
        HStack(spacing: Space.group) {
            AppPicture(icon: icon, size: Look.appHeaderIcon).marginOutside(.leading)
            VStack(alignment: .leading, spacing: Space.line) {
                Text(name).font(Type.display).lineLimit(2).accessibilityAddTraits(.isHeader)
                if !line.isEmpty { Text(line).foregroundStyle(Look.muted) }
                control().padding(.top, Space.line).environment(\.appPlace, .header)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, Space.pair)
    }
}

struct FactRow<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        // Grouped at the start with even gaps, as the App Store does; never spread over the width.
        HStack(alignment: .top, spacing: Space.section, content: content).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Fact: View {
    var title: String
    var value: String
    var note = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Space.line) {
            Text(title).font(Type.caption).foregroundStyle(Look.muted)
            Text(value).font(Type.fact).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).truncationMode(.middle).help(value)
            // Holds its line when empty, so the facts beside it stay level.
            Text(note.isEmpty ? " " : note).font(Type.caption).foregroundStyle(Look.muted).lineLimit(1)
        }
        .help(value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(note.isEmpty ? value : "\(value) \(note)")
    }
}

/// Rows with room between them and no box around them: a list that is the page, as Updates is.
struct FlatStack<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.section) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .rowActions()
    }
}
