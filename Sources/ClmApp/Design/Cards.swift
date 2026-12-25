import SwiftUI

// How a page's content looks: macOS's grouped form or list, and the few rows it has no part for. A screen writes a
// plain `Form` of `Section`s with `LabeledContent`, `Toggle`, `OpenRow` and `Fold` in them, and ends with `.cards()`.
// What can be long is a `List` of the same parts, and ends with `.table()`.

extension View {
    func cards() -> some View { formStyle(.grouped).rows().rowActions() }

    /// A `List` that can be any length: macOS's form builds every row at once, a list only those on screen.
    func table() -> some View {
        listStyle(.plain).listRowSeparator(.hidden).environment(\.defaultMinListRowHeight, 1).environment(\.inTable, true).rows()
            .rowActions()
            // A plain list insets its rows by `Look.listRowInset` each side, in the table view itself: neither
            // `listRowInsets` nor content margins reach it (measured: rows stay at 79). Give it back here, so a
            // list's rows start on the page column's edge. Rows draw no rule, so nothing overshoots.
            .padding(.horizontal, -Look.listRowInset)
            // Content margins do not reach a List either, so its first row sat under the fade. Inset it here.
            .safeAreaPadding(.top, Space.group)
            .topFade()
    }

    /// A list's content without the rules macOS draws under its rows and section heads: rows are told apart by
    /// space alone. On the List's content, not the List: there it reaches no row.
    /// Prose on a page: a reading line at most, from the leading edge. Rows and tables never take this.
    func reading() -> some View {
        frame(maxWidth: Look.readingWidth, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A hero's sub-line: a reading line at most, centred under its headline.
    func heroLine() -> some View { frame(maxWidth: Look.readingWidth) }

    /// A scroll's top edge fades while scrolled, so rows slide under the header softly. Every scroll on a page takes it.
    /// `margin: 0` for a page centred in the window's height: a margin there would make it scroll by the margin.
    func topFade(margin: CGFloat = Space.group, edges: Edge.Set = [.top]) -> some View {
        modifier(TopFade(margin: margin, edges: edges))
    }

    func noRules() -> some View { listSectionSeparator(.hidden).listRowSeparator(.hidden) }

    /// Settings: every on-or-off is a switch, never a checkbox.
    func switches() -> some View { toggleStyle(.switch) }

    func rows() -> some View { labeledContentStyle(RowLabel()) }

    /// The one panel container, for sheets and the menu bar panel alike: the same rows at the same inset.
    /// Parts that have a shorter form take it by themselves. Width is the sheet's or panel's own, not the
    /// container's: a sheet sizes from `Look.sheetWidth`, the menu bar panel from `Look.panelWidth`.
    /// New surfaces write `Panel { ... }`; this modifier is its shim for screens not yet on the type.
    func panel() -> some View { Panel { self } }

    /// Words that explain the ones before them.
    /// Leading opened to about 1.4 of the size, so a caption that wraps to three lines still reads as lines.
    func detail() -> some View { font(Type.detail).foregroundStyle(Look.muted).lineSpacing(Look.detailLeading) }

    func code() -> some View { font(Type.code).textSelection(.enabled) }

    func fine() -> some View { font(Type.caption).foregroundStyle(Look.muted).fixedSize() }

    func column(_ column: Column) -> some View { frame(width: column.rawValue, alignment: .trailing) }

    /// A block of its own, for what is not a form: the one surface grey, told from the page by tone, no shadow.
    func card(_ padding: CGFloat = Look.inset) -> some View {
        self.padding(padding)
            .cardSurface(Look.cardFill, radius: Look.cardRadius)
    }
}

extension View {
    /// A card's fill in its corners, with its edge where the look needs one.
    func cardSurface(_ fill: Color, radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(fill, in: shape).overlay { shape.strokeBorder(Look.cardEdge, lineWidth: 1).allowsHitTesting(false) }
    }

    /// A row as a tile of its own. Its hue runs behind it as far as its share goes: which row is large shows before a
    /// number is read.
    func rowTile(share: Double, tone: Color) -> some View {
        padding(.horizontal, Space.item)
            .background {
                GeometryReader { box in
                    RoundedRectangle(cornerRadius: Look.tileRowRadius, style: .continuous).fill(tone.opacity(Look.shareTint))
                        .frame(width: max(2 * Look.tileRowRadius, box.size.width * min(1, max(0, share))))
                }
                .accessibilityHidden(true)
            }
            .cardSurface(Look.cardFill, radius: Look.tileRowRadius)
    }
}

extension EnvironmentValues {
    @Entry var inPanel = false
    @Entry var inTable = false
}

enum Column: CGFloat {
    case memory = 76, cpu = 64, energy = 52, menu = 68, network = 84, gpu = 54, threads = 62, quit = 66, pid = 58, bar = 48, size = 72
}

struct RowLabel: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View { RowBody(configuration: configuration) }
}

private struct RowBody: View {
    var configuration: LabeledContentStyleConfiguration
    @Environment(\.inTable) private var inTable

    var body: some View {
        HStack(spacing: Space.item) {
            VStack(alignment: .leading, spacing: Space.line) {
                Group(subviews: configuration.label) { lines in
                    ForEach(lines) { line in
                        if line.id == lines.first?.id { line } else { line.detail() }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.item)
            configuration.content.foregroundStyle(Look.muted).monospacedDigit()
        }
        .frame(minHeight: inTable ? 26 : nil)
        .accessibilityElement(children: .contain)
    }
}

// MARK: Rows

/// What stands before a row's name: a symbol, or an app's picture.
struct RowIcon: View {
    private enum Picture { case symbol(String, Color), app(AppFace), file(String, isFolder: Bool?) }
    private var picture: Picture

    /// `tone`: the hue of the kind it stands for (`Hue`); muted where the row is no kind of its own.
    init(_ symbol: String, tone: Color = Look.muted) { picture = .symbol(symbol, tone) }
    init(_ app: AppFace) { picture = .app(app) }
    /// Finder's picture of what is at `path`.
    init(file path: String, isFolder: Bool? = nil) { picture = .file(path, isFolder: isFolder) }

    var body: some View {
        Group {
            switch picture {
            case .symbol(let name, let tone): Image(systemName: name).foregroundStyle(tone)
            case .app, .file: face(22)
            }
        }
        .frame(width: Look.iconSlot)
        .accessibilityHidden(true)
    }

    @ViewBuilder func face(_ size: CGFloat) -> some View {
        switch picture {
        case .symbol(let name, _): Image(systemName: name)
        case .app(let app): AppPicture(icon: app, size: size)
        case .file(let path, let isFolder): FileIcon(path: path, isFolder: isFolder, size: size)
        }
    }
}

/// The panel container as a type: the same rows at the same inset, for sheets and the menu bar panel.
/// Width is the surface's own (`Look.sheetWidth`, `Look.panelWidth`), never the page column's.
struct Panel<Content: View>: View {
    var content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        content.rows().rowActions().padding(Look.inset).environment(\.inPanel, true)
    }
}

/// A sheet with no surface of its own: what scrolls shows the window's backdrop through it, so the
/// glass is painted once per window and never doubled under a sheet. A window that keeps its own page
/// colour asks for it beside this, as Settings does.
struct PlainSheet<Content: View>: View {
    var content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        content.scrollContentBackground(.hidden)
    }
}

struct OpenRow: View {
    var title: String
    var note = ""
    var value = ""
    var icon: RowIcon?
    var action: () -> Void

    var body: some View { PressRow(title: title, note: note, value: value, icon: icon, mark: "chevron.right", action: action) }
}

/// A row that leaves the app: for System Settings, Finder or a website.
struct LeaveRow: View {
    var title: String
    var note = ""
    var value = ""
    var icon: RowIcon?
    var action: () -> Void

    var body: some View { PressRow(title: title, note: note, value: value, icon: icon, mark: "arrow.up.right", action: action) }
}

/// A `LeaveRow` whose right side says what a click does, "Open Settings", not what is there. It is as bright as the
/// name, so it never reads as switched off.
struct LeaveActionRow: View {
    var title: String
    var note = ""
    var doing: String
    var action: () -> Void

    var body: some View {
        PressRow(title: title, note: note, value: doing, valueColor: Look.ink, mark: "arrow.up.right", action: action)
    }
}

private struct PressRow: View {
    var title: String
    var note: String
    var value: String
    var icon: RowIcon?
    var valueColor = Look.muted
    var mark: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.pair) {
                icon
                LabeledContent {
                    if !value.isEmpty { Text(value).foregroundStyle(valueColor) }
                } label: {
                    Text(title)
                    if !note.isEmpty { Text(note) }
                }
                Mark(mark)
            }
        }
        .buttonStyle(RowButtonStyle())
    }
}

/// What an empty page is for, with the one button that fills it: the hero, as Clean's idle screen draws it. One
/// centred headline, one muted line, the one white capsule, no card, no mascot (Clean only), centred in the space the
/// page has. Every idle or empty screen uses this one part.
struct IntroRow<Action: View>: View {
    var title: String
    var text: String
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: Space.item) {
            Text(title).font(Type.hero).foregroundStyle(Look.warmInk).accessibilityAddTraits(.isHeader)
            Text(text).foregroundStyle(Look.cleanMuted).fixedSize(horizontal: false, vertical: true).heroLine()
            // The button is the next group: `group` from the words, as `item` + `line`.
            action.padding(.top, Space.line)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}

struct HeroTitle: View {
    var text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(Type.display).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
    }
}

/// "19.4 GB can go safely". The number rolls once into place when a result lands; the words change in place.
struct Headline: View {
    /// The amount, already in words: "19.4 GB".
    var amount: String?
    var words: String
    /// False while a scan runs: a number then changes in place, and is never drawn half-rolled.
    var lands = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.pair) {
            if let amount {
                Text(amount).monospacedDigit().contentTransition(lands ? .numericText() : .identity)
                    .layoutPriority(1)
            }
            Text(words).contentTransition(.opacity)
        }
        .font(Type.display)
        .moves(with: lands ? amount : nil, Motion.settle)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .combine)
    }
}

struct HeroRow<Words: View, Action: View>: View {
    @ViewBuilder var words: Words
    @ViewBuilder var action: Action

    var body: some View {
        // The button stands level with the large title, and the title starts at the top whatever is under it.
        HStack(alignment: .firstTextBaseline, spacing: Space.group) {
            VStack(alignment: .leading, spacing: Space.line) { words }
            Spacer(minLength: 0)
            action
        }
    }
}

extension View {
    /// A page's top row keeps the height it has with a result while it scans, so nothing under it moves when the
    /// scan ends. Its words start at the top, so the large title stays at one height in every state.
    func steadyHero() -> some View { frame(minHeight: Look.hero, alignment: .top).padding(.vertical, Space.pair) }
}

// MARK: Rows that fold open

/// The columns a folding row and everything under it share: ticks in one column, then icons, then words. The rows under
/// it step in by `indent`, their pictures the same size as the row's. Sizes end at one edge, before the chevron. Lines
/// start where the row's words do.
struct FoldColumns: Equatable {
    var tick = false
    var icon = false
    static let tickWidth = Space.group
    static let iconWidth: CGFloat = 32
    static let indent = Space.section
    /// How far the rows under it step in. Under a tile it is the tile's own inset, so pictures and words keep the row's columns.
    var step = Self.indent
    var words: CGFloat { (tick ? Self.tickWidth + Space.item : 0) + (icon ? Self.iconWidth + Space.item : 0) }
}

extension EnvironmentValues {
    /// Set by a `Fold` for its rows. A list that has ticks but no folds sets it itself.
    @Entry var foldColumns = FoldColumns()
}

/// A row with more rows under it. The rows are the list's own, so a long list is only drawn where it shows: write each as
/// an `UnderRow`. A checkbox goes in `tick`: it sits before the row as its own control, never a button inside a button.
struct Fold<Label: View, Box: View, Icon: View, Content: View>: View {
    @Binding var isOpen: Bool
    var label: Label
    var tick: Box
    var icon: Icon
    var content: Content

    init(
        isOpen: Binding<Bool>, @ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label,
        @ViewBuilder tick: () -> Box = { EmptyView() }, @ViewBuilder icon: () -> Icon = { EmptyView() }
    ) {
        _isOpen = isOpen
        self.label = label()
        self.tick = tick()
        self.icon = icon()
        self.content = content()
    }

    @Environment(\.inTable) private var inTable
    private var columns: FoldColumns { FoldColumns(tick: Box.self != EmptyView.self, icon: Icon.self != EmptyView.self) }

    var body: some View {
        HStack(spacing: Space.item) {
            if columns.tick { tick.frame(width: FoldColumns.tickWidth) }
            Button {
                isOpen.toggle()
            } label: {
                HStack(spacing: Space.item) {
                    if columns.icon { icon.frame(width: FoldColumns.iconWidth) }
                    HStack(spacing: Space.pair) {
                        label
                        Mark("chevron.right").rotationEffect(.degrees(isOpen ? 90 : 0)).moves(with: isOpen, Motion.quick)
                    }
                }
            }
            .buttonStyle(RowButtonStyle())
            .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
        }
        .padding(.vertical, columns.icon ? Look.rowPad : 0)
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + columns.words }
        // No rule under a row: rows are told apart by space, and a hovered one by its band.
        .listRowSeparator(.hidden)
        if isOpen {
            content.environment(\.foldColumns, columns)
            // The block ends with a little room and a line, so the next row is not read as part of it.
            if inTable {
                Color.clear.frame(height: Look.underRowPad).listRowSeparator(.hidden, edges: .top)
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + columns.words }
                    .accessibilityHidden(true)
            }
        }
    }
}

/// A `Fold` with a picture and a button of its own at the end: the button sits outside the part that opens the row, in a
/// column every such row keeps, so names, words and buttons line up whether a row has a button or not.
struct ActionFold<Label: View, Icon: View, Action: View, Content: View>: View {
    @Binding var isOpen: Bool
    var label: Label
    var icon: Icon
    var action: Action
    var content: Content

    init(
        isOpen: Binding<Bool>, @ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label, @ViewBuilder icon: () -> Icon,
        @ViewBuilder action: () -> Action
    ) {
        _isOpen = isOpen
        self.label = label()
        self.icon = icon()
        self.action = action()
        self.content = content()
    }

    static var actionWidth: CGFloat { 160 }
    private var columns: FoldColumns { FoldColumns(icon: true) }

    var body: some View {
        HStack(spacing: Space.item) {
            Button {
                isOpen.toggle()
            } label: {
                HStack(spacing: Space.item) {
                    icon.frame(width: FoldColumns.iconWidth)
                    label
                }
            }
            .buttonStyle(RowButtonStyle())
            .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
            action.frame(width: Self.actionWidth, alignment: .trailing)
            Button {
                isOpen.toggle()
            } label: {
                Mark("chevron.right").rotationEffect(.degrees(isOpen ? 90 : 0)).moves(with: isOpen).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isOpen ? "Hide Details" : "Show Details")
        }
        .padding(.vertical, Look.rowPad)
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + columns.words }
        // No rule under a row: rows are told apart by space, and a hovered one by its band.
        .listRowSeparator(.hidden)
        if isOpen {
            content.environment(\.foldColumns, columns)
        }
    }
}

/// A row under a `Fold`, in its columns. There is no line between such rows: they are one block that belongs to the row
/// above. A column with nothing in it keeps its room.
struct UnderRow<Content: View, Box: View, Icon: View>: View {
    var content: Content
    var tick: Box
    var icon: Icon
    @Environment(\.foldColumns) private var columns

    init(
        @ViewBuilder content: () -> Content, @ViewBuilder tick: () -> Box = { Color.clear },
        @ViewBuilder icon: () -> Icon = { Color.clear }
    ) {
        self.content = content()
        self.tick = tick()
        self.icon = icon()
    }

    var body: some View {
        HStack(spacing: Space.item) {
            if columns.tick { tick.frame(width: FoldColumns.tickWidth).frame(maxHeight: FoldColumns.tickWidth) }
            // Ticks stay in one column; the picture and words step in, so the block reads as part of the row above.
            HStack(spacing: Space.item) {
                if columns.icon { icon.frame(width: FoldColumns.iconWidth).frame(maxHeight: FoldColumns.iconWidth) }
                content.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, columns.step)
        }
        .padding(.trailing, Space.pair + Look.mark)
        // Rows under a row keep a rhythm of their own: less room than a row's, so the block reads as one.
        .padding(.vertical, Look.underRowPad)
        .listRowSeparator(.hidden)
    }
}

/// A folding row whose thing was just put in the Trash. It keeps the columns of the rows around it: an empty tick that
/// cannot be used, the same picture dimmed, its words, its size at the size edge, and Undo before the size. The
/// chevron's room stays empty, so every row's right edge lines up. Write the second line as "In the Trash".
struct GoneRow<Label: View, Size: View, Icon: View>: View {
    var name: String
    var label: Label
    var size: Size
    var icon: Icon
    /// Nil while the bottom bar has the Undo for it: one Undo on screen.
    var undo: (() -> Void)?

    init(
        _ name: String, undo: (() -> Void)?, @ViewBuilder label: () -> Label, @ViewBuilder size: () -> Size,
        @ViewBuilder icon: () -> Icon
    ) {
        self.name = name
        self.undo = undo
        self.label = label()
        self.size = size()
        self.icon = icon()
    }

    var body: some View {
        HStack(spacing: Space.item) {
            Tick(state: .off, label: "\(name) is in the Trash") {}.disabled(true).frame(width: FoldColumns.tickWidth)
            HStack(spacing: Space.item) {
                icon.frame(width: FoldColumns.iconWidth).opacity(0.5).accessibilityHidden(true)
                HStack(spacing: Space.pair) {
                    LabeledContent {
                        HStack(spacing: Space.item) {
                            if let undo {
                                Button("Undo", action: undo).rowActions().accessibilityLabel("Undo removing \(name)")
                            }
                            size
                        }
                    } label: {
                        label
                    }
                    Color.clear.frame(width: Look.mark, height: 1).accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Look.rowPad)
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + FoldColumns(tick: true, icon: true).words }
        // No rule under a row: rows are told apart by space, and a hovered one by its band.
        .listRowSeparator(.hidden)
    }
}

/// What to know about the row above, before its details: the worst first, the rest quieter under it.
struct UnderNote<Action: View>: View {
    var lines: [String]
    @ViewBuilder var action: Action

    var body: some View {
        UnderRow {
            HStack(spacing: Space.item) {
                VStack(alignment: .leading, spacing: Space.line) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                        if i == 0 { Text(line) } else { Text(line).detail() }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                action
            }
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Look.warn).accessibilityLabel("Caution")
        }
    }
}

extension UnderNote where Action == EmptyView {
    init(_ lines: [String]) { self.init(lines: lines) { EmptyView() } }
}

struct Mark: View {
    var symbol: String
    init(_ symbol: String) { self.symbol = symbol }
    var body: some View {
        Image(systemName: symbol).font(Type.mark).foregroundStyle(Look.faint).frame(width: Look.mark).accessibilityHidden(true)
    }
}

struct FileRow: View {
    var name: String
    var place = ""
    var note = ""
    var size = ""
    var path: String

    var body: some View {
        HStack(spacing: Space.item) {
            FileIcon(path: path, size: Look.fileIcon)
            FileWords(name: name, place: place, note: note, size: size, path: path)
        }
    }
}

struct UnderFile<Box: View>: View {
    var name: String
    var place = ""
    var note = ""
    var size = ""
    var path: String
    var isFolder: Bool?
    @ViewBuilder var tick: Box

    var body: some View {
        UnderRow {
            FileWords(name: name, place: place, note: note, size: size, path: path)
        } tick: {
            tick
        } icon: {
            FileIcon(path: path, isFolder: isFolder, size: Look.underIcon)
        }
    }
}

/// A file that belongs to the row above, one step in: its picture starts where the row's words start, so the list reads
/// as a tree. The tick stays in the tick column.
struct NestedFile<Box: View>: View {
    var name: String
    var place = ""
    var note = ""
    var size = ""
    var path: String
    @ViewBuilder var tick: Box

    var body: some View {
        UnderRow {
            HStack(spacing: Space.item) {
                FileIcon(path: path, size: Look.fileIcon)
                FileWords(name: name, place: place, note: note, size: size, path: path)
            }
        } tick: {
            tick
        }
    }
}

extension UnderFile where Box == Color {
    init(name: String, place: String = "", note: String = "", size: String = "", path: String) {
        self.init(name: name, place: place, note: note, size: size, path: path) { Color.clear }
    }
}

/// A file's words without its picture, for where the picture has a column of its own.
struct FileWords: View {
    var name: String
    var place = ""
    var note = ""
    var size = ""
    var path: String

    var body: some View {
        LabeledContent {
            Text(size)
        } label: {
            Text(name).lineLimit(1).truncationMode(.middle).help(name)
            if !place.isEmpty { Text(place).lineLimit(1).truncationMode(.middle).help(place) }
            if !note.isEmpty { Text(note).lineLimit(3) }
        }
        // Every file row shows its words here: Space previews it and Command K offers it.
        .pointsAt(path: path, name: name)
        .contentShape(Rectangle())
        .help(path)
        .contextMenu { FileActions(path: path) }
    }
}

struct FileActions: View {
    var path: String
    private var full: String { (path as NSString).expandingTildeInPath }
    var body: some View {
        Button("Show in Finder") { Finder.reveal(full) }
        Button("Copy Path") { Pasteboard.copy(full) }
    }
}

@MainActor enum Pasteboard {
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

struct TextBox: View {
    enum Room: CGFloat { case note = 72, list = 120 }
    @Binding var text: String
    /// Read aloud: the box itself shows no words.
    var label: String
    var room: Room

    var body: some View {
        TextEditor(text: $text).scrollContentBackground(.hidden).frame(height: room.rawValue).accessibilityLabel(label)
    }
}

/// Something to know before going on. The symbol carries the color, so the words stay readable.
struct Caution: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.pair) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Look.warn).accessibilityLabel("Caution")
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The words under a card. Before macOS 26 a form sets its footers to the right, in the size of its rows.
struct Footnote: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        // Starts where the section's header and the rows' words start, not at the card's edge.
        Text(text).detail().multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Look.rowInset)
    }
}

struct Waiting: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        HStack(spacing: Space.pair) {
            Spinner()
            Text(text).foregroundStyle(Look.muted)
        }
    }
}

/// The whole page is waiting: the large spinner over the words, in the middle of what is on screen, as Mail and
/// the App Store wait. `Waiting` stays for a row or a section that waits inside a page that has other things on it.
/// Only as the sole child of `Shelves`: the height math subtracts the `Look.margin` padding `Shelves` adds.
/// A page that is a `List` takes `.pageWaits` instead.
struct PageWaiting: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        WaitingStack(text: text)
            .frame(maxWidth: .infinity)
            // The scroll view's height less the page's margins above and below, so nothing scrolls.
            .containerRelativeFrame(.vertical) { height, _ in max(0, height - 2 * Look.margin) }
    }
}

/// The spinner over its words, shared by `PageWaiting` and `.pageWaits`.
private struct WaitingStack: View {
    var text: String
    var body: some View {
        VStack(spacing: Space.item) {
            Spinner(size: Look.pageSpinner)
            Text(text).foregroundStyle(Look.muted)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// `PageWaiting` for a `List` page with nothing on it yet: the same spinner over `text`, centred over the list
    /// while there is a text. `below` is what can be done meanwhile, such as Stop.
    func pageWaits(_ text: String?, @ViewBuilder below: () -> some View = { EmptyView() }) -> some View {
        let below = below()
        return overlay {
            if let text {
                VStack(spacing: Space.item) {
                    WaitingStack(text: text)
                    below
                }
                .padding(.horizontal, Look.margin)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

/// Work running over a page that has other things on it: a small capsule at the foot of the screen, centred on it,
/// gone as soon as the work lands. One surface grey with a hairline edge, like every other capsule here: no shadow.
struct Toast: View {
    var text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        HStack(spacing: Space.pair) {
            Spinner()
            Text(text)
        }
        .foregroundStyle(Look.warmInk)
        .padding(.horizontal, Space.section)
        .padding(.vertical, Space.pair)
        .liquidCapsule(fallback: Look.track)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// `Toast(text)` floating at the foot of this view while `shown`: centred across it, over whatever is on screen,
    /// and never part of its layout, so nothing underneath moves or scrolls when it comes or goes.
    func toast(shown: Bool, text: String) -> some View {
        modifier(ToastModifier(shown: shown, text: text))
    }
}

private struct ToastModifier: ViewModifier {
    var shown: Bool
    var text: String

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if shown {
                    Toast(text)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.bottom, Look.barBottom)
                        .rises()
                        .allowsHitTesting(false)
                }
            }
            .moves(with: shown)
    }
}

/// What a finished action confirms, in one line: what was done, plainly, with its amount, and Undo where the
/// screen already offers it. Set it when the work lands; the toast below shows it and clears it itself.
struct SuccessNotice: Identifiable {
    var id = UUID()
    var text: String
    /// The one app this is about: its picture stands where the tick would. Nil for several, or for no app.
    var icon: AppFace?
    /// Pressing Undo in the toast, the same undo the screen already has. Nil where there is nothing to put back.
    var undo: (@MainActor () -> Void)?
}

/// A finished action's confirmation: the checking toast's capsule, with a tick instead of the spinner, the
/// amount in the words, and Undo as a plain link inside the capsule. Centred at the foot, over the page,
/// gone after a few seconds whether pressed or not; never part of the layout, so nothing under it moves.
struct SuccessToast: View {
    var notice: SuccessNotice
    /// Clears the toast. Pressing Undo dismisses first, then runs the screen's undo, so the capsule never
    /// sits announcing a move that has just been put back.
    var dismiss: () -> Void

    var body: some View {
        HStack(spacing: Space.pair) {
            if let icon = notice.icon {
                ItemIcon(icon, size: Look.fileIcon).accessibilityHidden(true)
            } else {
                Image(systemName: "checkmark").font(Type.stepMark).foregroundStyle(Look.warmInk).accessibilityHidden(true)
            }
            Text(notice.text)
            if let undo = notice.undo {
                Button("Undo") {
                    dismiss()
                    undo()
                }
                .inlineLink()
            }
        }
        .foregroundStyle(Look.warmInk)
        .monospacedDigit()
        .padding(.horizontal, Space.section)
        .padding(.vertical, Space.pair)
        .liquidCapsule(fallback: Look.track)
        .accessibilityElement(children: .contain)
    }
}

extension View {
    /// `SuccessToast` floating at the foot of this view while `notice` stands: centred across it, over whatever
    /// is on screen, gone five seconds after it lands (a fresh notice restarts the count), and gone at once
    /// when its Undo is pressed. Writes itself back to nil; a screen only sets it. `overBar`: the page's bar is up,
    /// so the toast stands above it, never on it.
    func successToast(_ notice: Binding<SuccessNotice?>, overBar: Bool = false) -> some View {
        modifier(SuccessToastModifier(notice: notice, overBar: overBar))
    }

    /// Command Z for a page whose Undo is only in its toast: the toast goes after a few seconds, the key stays.
    func undoKey(when on: Bool, _ undo: @escaping @MainActor () async -> Void) -> some View {
        background {
            HiddenKey(title: "Undo", key: "z") { Task { await undo() } }.disabled(!on)
        }
    }
}

/// A Command key with no button to see: put in a view's background, unseen and unread.
struct HiddenKey: View {
    var title: String
    var key: KeyEquivalent
    var action: () -> Void

    var body: some View {
        Button(title, action: action).keyboardShortcut(key, modifiers: .command).opacity(0).accessibilityHidden(true)
    }
}

private struct SuccessToastModifier: ViewModifier {
    @Binding var notice: SuccessNotice?
    var overBar: Bool
    @State private var shownID: UUID?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let notice {
                    SuccessToast(notice: notice) {
                        if shownID == notice.id { self.notice = nil }
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.bottom, Look.barBottom + (overBar ? Look.barHeight + Space.item : 0))
                    .rises()
                    .task(id: notice.id) {
                        shownID = notice.id
                        AccessibilityNotification.Announcement(notice.text).post()
                        // With VoiceOver, long enough to hear it and reach Undo.
                        try? await Task.sleep(for: .seconds(voiceOver ? 30 : 5))
                        if shownID == notice.id { self.notice = nil }
                    }
                    .onTapGesture {
                        // A tap anywhere on the capsule but Undo clears it: it has been read.
                        if shownID == notice.id { self.notice = nil }
                    }
                }
            }
            .moves(with: notice != nil)
    }
}

// MARK: Choices

struct Choice<Value: Hashable>: View {
    var title: String
    @Binding var selection: Value
    var values: [Value]
    var name: (Value) -> String
    var symbol: (Value) -> String?

    init(
        _ title: String, selection: Binding<Value>, of values: [Value], name: @escaping (Value) -> String,
        symbol: @escaping (Value) -> String? = { _ in nil }
    ) {
        self.title = title
        _selection = selection
        self.values = values
        self.name = name
        self.symbol = symbol
    }

    var body: some View {
        // The dropdown says the name to VoiceOver, so the label on the left is said once, not twice.
        LabeledContent {
            Dropdown(title, selection: $selection, of: values, name: name, symbol: symbol)
        } label: {
            Text(title).accessibilityHidden(true)
        }
    }
}

/// Finder's picture of a file or folder, filled in once it is read. Its room is kept meanwhile, so nothing moves.
struct FileIcon: View {
    var path: String
    /// When the caller knows it. Without it a name with no known ending is a folder.
    var isFolder: Bool? = nil
    var size: CGFloat
    @State private var read: (path: String, image: CGImage)?

    var body: some View {
        let image = read?.path == path ? read?.image : FileIcons.known(path, isFolder: isFolder)
        Group {
            if let image { Image(decorative: image, scale: 2).resizable().interpolation(.high).scaledToFit() } else { Color.clear }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: path) {
            guard image == nil, let loaded = await FileIcons.load(path, isFolder: isFolder), !Task.isCancelled else { return }
            read = (path, loaded)
        }
    }
}

/// A search that left nothing on a list: one quiet line naming what was typed.
struct NoMatch: View {
    var search: String
    var tone = Look.muted

    var body: some View {
        Section { Text(L10n.t("Nothing here matches “%@”.", Search.needle(search) ?? search)).foregroundStyle(tone) }
    }
}

/// Rows scrolled up under the page's header fade out instead of being cut on a hard line. The top margin keeps
/// the first row clear of the fade at rest, so only rows that scroll up into it fade.
struct TopFade: ViewModifier {
    var margin: CGFloat
    /// Which edges fade: the top ordinarily; the bottom too where a panel foot stands in its own strip.
    var edges: Edge.Set = [.top]

    private var stops: [Gradient.Stop] {
        [
            .init(color: .clear, location: 0), .init(color: .black.opacity(0.35), location: 0.4),
            .init(color: .black.opacity(0.8), location: 0.75), .init(color: .black, location: 1),
        ]
    }

    func body(content: Content) -> some View {
        content
            .contentMargins(.top, edges.contains(.top) ? margin : 0, for: .scrollContent)
            .contentMargins(.bottom, edges.contains(.bottom) ? margin : 0, for: .scrollContent)
            .mask {
                GeometryReader { room in
                    VStack(spacing: 0) {
                        // Eased, not linear: a straight ramp reads as a soft line where it meets the solid part.
                        if edges.contains(.top) { ramp(from: .top).frame(height: Space.group) }
                        Rectangle()
                        // Below the page's end, under the bottom bar, rows go on and fade toward the window's foot.
                        ramp(from: .bottom).frame(height: edges.contains(.bottom) ? Space.group : room.safeAreaInsets.bottom)
                    }
                    .ignoresSafeArea(.container, edges: edges.contains(.bottom) ? [] : .bottom)
                }
            }
    }

    private func ramp(from edge: UnitPoint) -> some View {
        Rectangle().fill(LinearGradient(stops: stops, startPoint: edge, endPoint: edge == .top ? .bottom : .top))
    }
}
