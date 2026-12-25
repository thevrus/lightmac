import SwiftUI

/// The one row of a list page, in a `ListGroup`: a checkbox where the page is for choosing, a 32 pt picture, a name with one
/// grey line under it, a value, then one control or a chevron. A click anywhere but on the checkbox and the control is `press`.
///
///     ListRow(app.name, note: app.note, value: .text(app.size), tick: tick, press: .unfolds($open)) {
///         ItemIcon(app.face)
///     } details: {
///         ForEach(app.files) { ... }
///     }
///
/// with `let tick = RowTick.choice(held: app.whyItStays, state: .on) { model.flip(app) }`. Every view in `details` is a line;
/// a hundred show at first.
///
/// A row with a button of its own: `ListRow(...) { ItemIcon(...) } control: { Button("Update") { ... } }`.
struct ListRow<Icon: View, Control: View, Details: View>: View {
    var name: String
    var note: String
    var value: Reading?
    var tick: RowTick?
    var press: RowPress?
    var icon: Icon
    var control: Control
    var details: Details
    @Environment(\.rowEnd) private var end
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    init(
        _ name: String, note: String = "", value: Reading? = nil, tick: RowTick? = nil, press: RowPress? = nil,
        @ViewBuilder icon: () -> Icon, @ViewBuilder control: () -> Control = { EmptyView() },
        @ViewBuilder details: () -> Details = { EmptyView() }
    ) {
        self.name = name
        self.note = note
        self.value = value
        self.tick = tick
        self.press = press
        self.icon = icon()
        self.control = control()
        self.details = details()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.item) {
                box
                if case .ticks = press, let click {
                    // The checkbox is the one stop for the keyboard and VoiceOver, with its state; these are words beside it.
                    Button(action: click) { words }
                        .buttonStyle(RowButtonStyle()).focusable(false)
                        .accessibilityRepresentation { Text(sentence) }
                        .accessibilityHidden(spoken.isEmpty)
                } else if let click {
                    Button(action: click) { words }
                        .buttonStyle(RowButtonStyle())
                        .accessibilityLabel(name)
                        .accessibilityValue(spoken)
                } else {
                    // Plain words have no value to VoiceOver, so all of it is the label.
                    words.accessibilityElement(children: .ignore).accessibilityAddTraits(.isStaticText)
                        .accessibilityLabel(sentence)
                }
                if Control.self != EmptyView.self {
                    control.lineLimit(1).fixedSize()
                        // "Update, Notes": a list of ten Updates says which is which.
                        .accessibilityLabel { label in
                            label
                            Text(name)
                        }
                        .frame(minWidth: end?.rawValue, alignment: .trailing)
                }
            }
            .padding(.horizontal, Look.rowInset)
            .background {
                // All that lights up answers, the gaps between the parts too. The checkbox and the control take their own clicks;
                // the keyboard and VoiceOver have the words.
                if let click {
                    Button(action: click) { hovered && enabled ? Look.warmHoverRow : .clear }
                        .buttonStyle(RowButtonStyle()).focusable(false).accessibilityHidden(true)
                }
            }
            .onHover { hovered = $0 }
            if isUnfolded {
                RowDetails(content: details)
                    .padding(.leading, Look.rowInset + FoldColumns(tick: tick != nil, icon: true).words)
                    .padding(.trailing, Look.rowInset)
                    .padding(.bottom, Space.item)
                    .fades()
            }
        }
        .moves(with: isUnfolded)
    }

    @ViewBuilder private var box: some View {
        switch tick?.kind {
        case .box(let state, let flip): Tick(state: state, label: name, action: flip).frame(width: FoldColumns.tickWidth)
        case .locked:
            Image(systemName: "lock.fill").font(Type.mark).foregroundStyle(Look.faint).frame(width: FoldColumns.tickWidth)
                .accessibilityHidden(true)
        case nil: EmptyView()
        }
    }

    private var words: some View {
        HStack(spacing: Space.item) {
            icon.frame(width: FoldColumns.iconWidth, height: FoldColumns.iconWidth).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                // Cut in the middle, so a file keeps its ending.
                Text(name).foregroundStyle(Look.ink).truncationMode(.middle)
                if !line.isEmpty { Text(line).font(Type.detail).foregroundStyle(Look.muted) }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let value { Text(value.shown).foregroundStyle(Look.muted).monospacedDigit().lineLimit(1).fixedSize() }
            if Control.self == EmptyView.self {
                // A stack, not a group: it keeps its room in a row that opens nothing.
                ZStack {
                    if let mark = press?.mark { Mark(mark).rotationEffect(.degrees(isUnfolded ? 90 : 0)) }
                }
                .frame(width: end?.rawValue, alignment: .trailing)
            }
        }
        .frame(minHeight: Look.rowHeight)
        .help(([name] + notes).joined(separator: "\n"))
    }

    /// The grey line: the page's own note, else why the row stays.
    private var line: String { notes.first ?? "" }

    private var notes: [String] { [note, tick?.held ?? ""].filter { !$0.isEmpty } }

    /// What a click does, or nil where it does nothing.
    private var click: (() -> Void)? {
        if case .ticks = press { return tick?.flip }
        return press?.act
    }

    private var isUnfolded: Bool { press?.open?.wrappedValue ?? false }

    /// All of the row as plain words.
    private var sentence: String { [name, spoken].filter { !$0.isEmpty }.joined(separator: ", ") }

    /// What VoiceOver says after the name. Not private: a test reads it.
    var spoken: String {
        var parts = (tick?.held == nil ? [] : [L10n.t("Stays where it is")]) + notes + [value?.spoken ?? ""]
        if let open = press?.open { parts.append(open.wrappedValue ? L10n.t("Expanded") : L10n.t("Collapsed")) }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// A row's details, a hundred lines at a time: they are one row of the list, so they are built all at once.
private struct RowDetails<Content: View>: View {
    var content: Content
    @State private var shown = 100

    var body: some View {
        Group(subviews: content) { all in
            VStack(alignment: .leading, spacing: Space.line) {
                ForEach(all.prefix(shown)) { $0 }
                if all.count > shown {
                    Button(L10n.t("and %lld more", all.count - shown)) { shown += 100 }.inlineLink()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What stands in the checkbox's place: a checkbox, or a lock on what stays. There is one way to make one, and it asks why
/// the item is held, so a held item cannot show a tick.
struct RowTick {
    fileprivate enum Kind {
        case box(Tick.State, () -> Void)
        case locked(why: String)
    }
    fileprivate let kind: Kind

    private init(_ kind: Kind) { self.kind = kind }

    /// `held`: why the item stays, in words, from the one rule (`DeepClean`), or nil when it may go. The row shows it when it
    /// has no note of its own.
    static func choice(held: String?, state: Tick.State, flip: @escaping () -> Void) -> RowTick {
        if let held { RowTick(.locked(why: held)) } else { RowTick(.box(state, flip)) }
    }

    var held: String? { if case .locked(let why) = kind { why } else { nil } }
    /// Nil on a held item: it is not on, off or mixed.
    var state: Tick.State? { if case .box(let state, _) = kind { state } else { nil } }
    /// Nil on a held item, so no click can tick it.
    var flip: (() -> Void)? { if case .box(_, let flip) = kind { flip } else { nil } }
}

/// What a click on a row does.
enum RowPress {
    /// Shows the row's `details` under it.
    case unfolds(Binding<Bool>)
    /// Goes to another page.
    case opens(() -> Void)
    /// Flips the row's checkbox. Nothing on a held row.
    case ticks
    /// Anything else, with no mark: plays a preview. Never a tick: that is `ticks`.
    case acts(() -> Void)

    @MainActor func act() {
        switch self {
        case .unfolds(let open): open.wrappedValue.toggle()
        case .opens(let action), .acts(let action): action()
        case .ticks: break  // The row knows its checkbox.
        }
    }

    var open: Binding<Bool>? { if case .unfolds(let open) = self { open } else { nil } }
    var mark: String? {
        switch self {
        case .unfolds, .opens: "chevron.right"
        case .ticks, .acts: nil
        }
    }
}

/// A row's value. What was not read is never a 0.
enum Reading: Equatable {
    /// Still being read.
    case waiting
    /// Could not be read.
    case unknown
    /// A size, a count or a date, in words: "57.2 GB".
    case text(String)

    var shown: String {
        switch self {
        case .waiting: "…"
        case .unknown: "–"
        case .text(let words): words
        }
    }

    /// What VoiceOver says: a dash and dots are words too.
    var spoken: String {
        switch self {
        case .waiting: L10n.t("Checking…")
        case .unknown: L10n.t("Not known yet")
        case .text(let words): words
        }
    }
}
