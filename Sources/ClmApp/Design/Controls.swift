import SwiftUI

// What can be pressed. Alerts, menus, the search field, text fields and the toolbar's buttons are macOS's own.
//
// One look per place, so a redesign is an edit here:
// - a row of a list (Update, Open, Get, Keep, Remove…): `RowActionStyle`, the App Store's capsule. Lists, forms, cards
//   and the menu bar panel set it for every button in them; a screen never does.
// - the page's one button (Scan, Clean, Uninstall…, Update All): `PrimaryButton`, `RemoveButton` or `RunButton`.
// - a link in a line of words or a list's header (Select All, See All, Change in Settings): `InlineLinkStyle`.
// - buttons side by side (a sheet's, the bottom bar's, the actions under a row): `buttonGroup()`, one height and shape,
//   only the main one filled. Sheets and the bottom bar set it; a plain `Button` there needs nothing of its own.
// - the toolbar: macOS's own, with `Type.toolbar` for what we draw there.

struct RowButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.5 : isEnabled ? 1 : 0.4)
    }
}

/// A button in a row of a list, as the App Store draws Get, Open and Update: one capsule, one size, one font, whatever
/// the list. Its words are in the accent color; a `.destructive` button's in red, a `.cancel` one's in the text color.
/// Lists set it for the buttons in them (`cards()`, `table()`, `panel()`, `RowStack`, `AppLine`, `SheetList`).
struct RowActionStyle: PrimitiveButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role, action: configuration.trigger) {
            configuration.label.font(Type.rowAction)
                .foregroundStyle(Self.color(configuration.role))
                .padding(.horizontal, Space.group)
                .padding(.vertical, Space.line)
                .frame(minWidth: Look.rowActionWidth)
                .background(Self.fill(configuration.role), in: Capsule())
                .opacity(isEnabled ? 1 : 0.45)
        }
        .buttonStyle(Pressed())
    }

    private struct Pressed: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.presses(configuration.isPressed)
        }
    }

    static func color(_ role: ButtonRole?) -> Color {
        // White words on the one secondary pill, a removal's too: the question it opens says what goes.
        switch role {
        case .cancel?: Look.warmMuted
        default: Look.warmAccent
        }
    }

    static func fill(_ role: ButtonRole?) -> Color {
        switch role {
        case .cancel?: Look.warmTrack
        default: Look.warmAccentFill
        }
    }
}

/// Words that act, in a line of words or at the end of a list's header: Select All, See All, Undo after a reply,
/// Change in Settings. Accent words, no box; dimmed while pressed or unusable.
struct InlineLinkStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Type.link)
            .foregroundStyle(isEnabled ? Look.warmAccent : Look.faint)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

/// A link in a hero's quiet line: small, muted, white under the pointer.
struct HeroLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HeroLink(configuration: configuration)
    }

    private struct HeroLink: View {
        var configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @State private var hovered = false

        var body: some View {
            configuration.label
                .font(Type.small)
                .foregroundStyle(hovered && isEnabled ? Look.warmPrimary : Look.warmPillMuted)
                .opacity(configuration.isPressed ? 0.6 : isEnabled ? 1 : 0.5)
                .contentShape(Rectangle())
                .onHover { hovered = $0 }
                .moves(with: hovered, Motion.quick)
        }
    }
}

/// A quiet page action: words only, no fill, as the top-right actions hang (History, Scan Again). Dimmed while pressed.
struct QuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Type.body)
            .foregroundStyle(isEnabled ? Look.ink : Look.warmMuted)
            .padding(.horizontal, Space.item)
            .padding(.vertical, Space.line)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// The second capsule under a page's one button, as Deep Clean sits under Clean: the track's fill, as every row's
/// verb, white words, quieter than the white primary and never what Return presses.
extension ButtonStyle where Self == GhostCapsuleStyle {
    /// The quiet capsule beside the one filled button: see `GhostCapsuleStyle`.
    static var ghost: Self { GhostCapsuleStyle() }
}

struct GhostCapsuleStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.pillHeight) private var height

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Type.rowAction)
            .foregroundStyle(Look.warmPrimary)
            .padding(.horizontal, height < Look.primaryPillHeight ? Space.group : Space.section)
            .frame(minHeight: height < Look.primaryPillHeight ? height : Look.cleanButtonHeight)
            // The one secondary pill, the rows' verbs too: Liquid Glass on macOS 26, the track before it.
            .liquidCapsule(fallback: Look.track, edge: .clear)
            .opacity(isEnabled ? 1 : 0.45)
            .presses(configuration.isPressed)
    }
}

extension View {
    func rowActions() -> some View { buttonStyle(RowActionStyle()) }

    /// A hero's line of links: see `HeroLinkStyle`.
    func heroLinks() -> some View { buttonStyle(HeroLinkStyle()) }

    func inlineLink() -> some View { buttonStyle(InlineLinkStyle()) }

    /// The quiet second capsule: see `GhostCapsuleStyle`.
    func ghostCapsule() -> some View { buttonStyle(GhostCapsuleStyle()) }

    /// A guide's one filled button, on a page rather than in a hero (Install Homebrew): see `PrimaryCapsuleStyle`.
    func primaryCapsule() -> some View { buttonStyle(PrimaryCapsuleStyle()) }

    /// A guide's other ways, side by side under its one button: quiet capsules at the compact height.
    func quietCapsules() -> some View { buttonStyle(GhostCapsuleStyle()).compactButtons() }

    /// A button that is only what it shows: a tile of the map, a folder in a path, a line that opens a list. No box.
    func bare() -> some View { buttonStyle(.plain) }

    /// A row's own words as its button, full width and leading, dimmed while pressed: a list line that opens its group.
    func rowButton() -> some View { buttonStyle(RowButtonStyle()) }

}

/// The buttons at the foot of an alert of our own, as macOS lays its own out: side by side, sharing the width, and one
/// over the other when a language's words need more room. The main one is last in the row, first in the stack.
struct AlertButtons: View {
    struct Choice {
        var title: String
        var action: @MainActor () -> Void
    }

    /// Return presses it.
    var main: Choice?
    /// Escape presses it. With no other choice there is only an OK, and Escape presses that.
    var other: Choice?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.pair) {
                otherButton
                mainButton
            }
            VStack(spacing: Space.pair) {
                mainButton
                otherButton
            }
        }
        .background {
            // A button has one key, and the OK's is Return.
            if other == nil, let main {
                Button(main.title, action: main.action).keyboardShortcut(.cancelAction)
                    .opacity(0).focusable(false).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder private var mainButton: some View {
        if let main {
            Button(action: main.action) { Text(main.title) }
                .buttonStyle(AlertButtonStyle(ink: Look.onPrimary, fill: Look.primaryFill)).keyboardShortcut(.defaultAction)
        }
    }

    @ViewBuilder private var otherButton: some View {
        if let other {
            Button(action: other.action) { Text(other.title) }
                .buttonStyle(AlertButtonStyle(ink: Look.warmInk, fill: Look.inkTrack)).keyboardShortcut(.cancelAction)
        }
    }
}

private struct AlertButtonStyle: ButtonStyle {
    var ink: Color
    var fill: Color

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, ink: ink, fill: fill) }

    private struct Face: View {
        var configuration: ButtonStyleConfiguration
        var ink: Color
        var fill: Color
        @State private var hovered = false

        var body: some View {
            configuration.label
                .font(Type.point).foregroundStyle(ink).lineLimit(1).fixedSize()
                // Tight, so two buttons are the same width for as long as their words allow it.
                .padding(.horizontal, Space.pair)
                .frame(maxWidth: .infinity)
                .frame(height: Look.alertButton)
                // Under the pointer the fill takes a little of its words' colour: darker on white, lighter on dark.
                .background(ink.opacity(hovered ? 0.1 : 0), in: Capsule())
                .background(fill, in: Capsule())
                .contentShape(.focusEffect, Capsule())
                .presses(configuration.isPressed)
                .onHover { hovered = $0 }
                .moves(with: hovered, Motion.quick)
        }
    }
}

struct PrimaryButton: View {
    var title: String
    var busy = false
    var action: @MainActor () async -> Void

    var body: some View { WorkButton(title: title, busy: busy, weight: .main, action: action).keyboardShortcut(.defaultAction) }
}

/// Asks about a removal, or answers yes to one. It looks like the one button, but Return never presses it: a held or
/// doubled key could answer a question nobody read. There is no switch for that on purpose.
struct RemoveButton: View {
    var title: String
    var busy = false
    var action: @MainActor () async -> Void

    var body: some View { WorkButton(title: title, busy: busy, weight: .main, action: action) }
}

/// Starts a run of installs or updates. It looks like the one button, but Return never presses it: a held key could start
/// the next run by itself.
struct RunButton: View {
    var title: String
    var action: @MainActor () async -> Void

    var body: some View { WorkButton(title: title, busy: false, weight: .main, action: action) }
}

/// The page's one button as a white pill: Uninstall at the foot of its list. Like
/// `RemoveButton`, Return never presses it.
/// The one filled capsule: black words on white, at the primary height. A bar's filled action and the
/// screen's `PrimaryPillButton` wear the same style, so the two never drift apart.
struct PrimaryCapsuleStyle: ButtonStyle {
    @Environment(\.pillHeight) private var height
    /// A disabled pill fades to `primaryOffFill`: a full one would read as ready to press.
    @Environment(\.isEnabled) private var isEnabled
    /// Busy is not off: the work is the button's own, so it stays full white.
    @Environment(\.capsuleBusy) private var busy

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Type.rowAction)
            .foregroundStyle(isEnabled || busy ? Look.onPrimary : Look.primaryOffInk)
            .padding(.horizontal, height < Look.primaryPillHeight ? Space.group : Space.section)
            .frame(height: height)
            .frame(minWidth: 48)
            .background(isEnabled || busy ? Look.primaryFill : Look.primaryOffFill, in: Capsule())
            .presses(configuration.isPressed)
    }
}

extension EnvironmentValues {
    /// The filled capsule's work is running: it stays white and turns a dark arc, never fades as if off.
    @Entry var capsuleBusy = false
}

extension ButtonStyle where Self == PrimaryCapsuleStyle {
    /// The one filled capsule: see `PrimaryCapsuleStyle`.
    static var primaryCapsule: Self { PrimaryCapsuleStyle() }
}

struct PrimaryPillButton: View {
    var title: String
    var busy = false
    /// Command Delete: the list's move, asked first as always. The button still only opens its question.
    var trashKey = false
    var action: @MainActor () async -> Void

    var body: some View {
        Button {
            Task { await action() }
        } label: {
            HStack(spacing: Space.pair) {
                if busy { Spinner() }
                Text(title)
            }
        }
        .buttonStyle(.primaryCapsule)
        .environment(\.capsuleBusy, busy)
        .disabled(busy)
        .modifier(KeyMark(key: trashKey ? KeyboardShortcut(.delete, modifiers: .command) : nil))
        .answersAtOnce(to: busy)
    }
}

/// Draws a button's key inside its maker, so a screen never sets a button's look for a shortcut.
struct KeyMark: ViewModifier {
    var key: KeyboardShortcut?

    func body(content: Content) -> some View {
        if let key {
            content.keyboardShortcut(key)
        } else {
            content
        }
    }
}

/// Takes the one button's place with less weight: Undo, Stop. Return never presses it.
struct QuietButton: View {
    var title: String
    var busy = false
    /// Command Z: this page's one Undo, as every page's Undo has it.
    var undoKey = false
    var action: @MainActor () async -> Void

    var body: some View { WorkButton(title: title, busy: busy, weight: .quiet, undoKey: undoKey, action: action) }
}

private struct WorkButton: View {
    var title: String
    var busy: Bool
    var weight: ButtonWeight
    var undoKey = false
    var action: @MainActor () async -> Void
    /// In a hero, in the filled capsule's place (Clean's Undo): as wide as that capsule, so nothing jumps.
    @Environment(\.inHero) private var wide

    var body: some View {
        Button {
            Task { await action() }
        } label: {
            HStack(spacing: Space.pair) {
                if busy { Spinner() }
                Text(title)
            }
            // The capsule pads its words by `Space.section` each side: wide, it ends as wide as the filled one.
            .frame(minWidth: wide ? Look.cleanButtonMinWidth - 2 * Space.section : Look.rowActionWidth)
        }
        .bigButton(weight)
        .environment(\.capsuleBusy, busy)
        .disabled(busy)
        .modifier(KeyMark(key: undoKey ? KeyboardShortcut("z", modifiers: .command) : nil))
        // A press answers in the same frame: the spinner and the new words never slide or fade in, also on a page that moves.
        .answersAtOnce(to: busy)
    }
}

/// The app's one loader for work whose length is not known: a faint ring and a quarter arc turning once a second,
/// both in the words' colour, so it is black on the white capsule and light on dark. Still when the Mac asks for less
/// motion. `label` is read aloud where no words stand beside it.
struct Spinner: View {
    var label: String?
    var size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var turned = false

    init(_ label: String? = nil, size: CGFloat = Look.spinner) {
        self.label = label
        self.size = size
    }

    var body: some View {
        // One view whether it has a label or not: two would share `turned`, and a label that comes later would stop it.
        ring.accessibilityElement().accessibilityLabel(label ?? "").accessibilityHidden(label?.isEmpty ?? true)
    }

    private var ring: some View {
        let width: CGFloat = size >= Look.progressRing ? 2 : 1.75
        return ZStack {
            Circle().stroke(ForegroundStyle().opacity(0.2), lineWidth: width)
            Circle()
                .trim(from: 0, to: 0.25)
                .stroke(.foreground, style: StrokeStyle(lineWidth: width, lineCap: .round))
                // Scoped to the turn alone: a repeating animation on the whole view would loop its place as well.
                .animation(still ? nil : Motion.turning.repeatForever(autoreverses: false)) {
                    $0.rotationEffect(.degrees(turned ? 360 : 0))
                }
        }
        .frame(width: size, height: size)
        .onChange(of: still, initial: true) { turned = !still }
        .onDisappear { turned = false }
        .onAppear { turned = !still }
    }
}

/// The App Store's ring on a row that installs or updates: it fills as the download comes in, and turns while
/// Homebrew does not say how far it is. With `stop`, a click stops it, and the square says so.
///
/// The ring takes the place of the button just pressed, under the pointer. For its first second, or as long as this Mac
/// waits for a double click, it stops nothing and does not say it would, or the second click of a double click would
/// take back what the first one started.
struct ProgressRing: View {
    var fraction: Double?
    var label: String
    var stop: (() -> Void)?
    @State private var stops = false

    var body: some View {
        if let stop {
            Button {
                if stops { stop() }
            } label: {
                ring.overlay {
                    RoundedRectangle(cornerRadius: Look.stopRadius).fill(Look.accent).frame(width: Look.stopMark, height: Look.stopMark)
                        .opacity(stops ? 1 : 0)
                        .moves(with: stops, Motion.quick)
                }
                .contentShape(Circle())
            }
            .buttonStyle(.plain).help(stops ? "Stop" : "").accessibilityLabel(stops ? "Stop \(label)" : label)
            .task {
                try? await Task.sleep(for: .seconds(max(1, NSEvent.doubleClickInterval)))
                if !Task.isCancelled { stops = true }
            }
        } else {
            ring.accessibilityLabel(label)
        }
    }

    /// A known fraction is `StatusArc`, shared with Status's rings; an unknown one is the app's `Spinner`.
    @ViewBuilder private var ring: some View {
        if let fraction {
            StatusArc(value: max(0.02, min(1, fraction)), tone: Look.accent, lineWidth: 2, track: Look.muted.opacity(0.3))
                .frame(width: Look.progressRing, height: Look.progressRing)
                .animation(Motion.quick, value: fraction)
                .accessibilityValue("\(Int(fraction * 100)) percent")
        } else {
            Spinner(label, size: Look.progressRing).foregroundStyle(Look.accent)
        }
    }
}

struct StepMark: View {
    enum Step { case waiting, working, done, skipped, failed }
    var step: Step

    var body: some View {
        Group {
            switch step {
            case .waiting: Image(systemName: "circle.dotted").foregroundStyle(Look.faint).accessibilityLabel("Waiting")
            case .working: Spinner("Working")
            case .done: Image(systemName: "checkmark").foregroundStyle(Look.muted).accessibilityLabel("Done").settles()
            case .skipped: Image(systemName: "minus").foregroundStyle(Look.muted).accessibilityLabel("Skipped").settles()
            case .failed: Image(systemName: "xmark").foregroundStyle(Look.bad).accessibilityLabel("Failed").settles()
            }
        }
        .font(Type.stepMark)
        .frame(width: Look.progressRing)
    }
}

/// Selects or deselects every row of one list. One look and one place on every page: at the right end of the list's
/// header line, in a `ListHeader`.
struct SelectAllButton: View {
    var allSelected: Bool
    var action: () -> Void

    var body: some View {
        Button(allSelected ? "Deselect all" : "Select All", action: action)
            .inlineLink()
    }
}

/// The one header over a group of rows, every page's and sheet's alike ("Installed Apps 40"): the title small,
/// semibold and muted, under every row's own title in the scale; its count beside it, fainter; the group's total at the
/// right. Then whatever the group offers (Select All, Update All), at the far end.
struct SectionHeader<Trailing: View>: View {
    var title: String
    var count: Int?
    var bytes: UInt64?
    @ViewBuilder var trailing: () -> Trailing

    init(title: String, count: Int? = nil, bytes: UInt64? = nil, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.count = count
        self.bytes = bytes
        self.trailing = trailing
    }

    @Environment(\.inTable) private var inTable

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.pair) {
            Text(title).font(Type.section).foregroundStyle(Look.warmMuted).accessibilityAddTraits(.isHeader)
            if let count { Text(count.formatted()).font(Type.section).monospacedDigit().foregroundStyle(Look.faint) }
            Spacer(minLength: Space.item)
            if let bytes { Text(bytes.bytesText).font(Type.small).monospacedDigit().foregroundStyle(Look.faint) }
            trailing()
        }
        // In a list a header is a row like the others: room over it tells its group from the one before, and a line
        // under it sets it off its own rows. A page's stack spaces its own sections.
        .padding(.top, inTable ? Look.sectionGap : 0)
        .padding(.bottom, inTable ? Look.rowGap : 0)
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(title: String, count: Int? = nil, bytes: UInt64? = nil) {
        self.init(title: title, count: count, bytes: bytes) { EmptyView() }
    }
}

/// Reads the page again, from the toolbar. It changes nothing on the Mac.
struct RefreshButton: View {
    var title = "Check again"
    var busy = false
    var action: @MainActor () async -> Void

    /// In a page's header row the refresh is its symbol only; its words are in the help and for VoiceOver.
    @Environment(\.inToolbar) private var inToolbar

    var body: some View {
        if inToolbar { button.labelStyle(.iconOnly).environment(\.headerIcon, true) } else { button }
    }

    private var button: some View {
        Button(title, systemImage: "arrow.clockwise") { Task { await action() } }
            .help("\(title). Changes nothing.")
            .accessibilityLabel(title)
            .keyboardShortcut("r", modifiers: .command)
            .disabled(busy)
    }
}

/// On, off, or some of it: macOS's own checkbox. Its name is read aloud; the row beside it shows it.
struct Tick: View {
    enum State { case on, off, some }
    var state: State
    var label: String
    var action: () -> Void

    @Environment(\.isEnabled) private var enabled

    /// The one checkbox, on every list: an outline square at rest, blue with a white tick (or dash) when on.
    var body: some View {
        Button(action: action) { box }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityValue(state == .on ? "On" : state == .some ? "Some" : "Off")
            .accessibilityAddTraits(.isToggle)
    }

    private var box: some View {
        let shape = RoundedRectangle(cornerRadius: Look.tickRadius, style: .continuous)
        return ZStack {
            if state == .off {
                shape.strokeBorder(Look.tickEdge, lineWidth: 1)
            } else {
                shape.fill(Look.tickFill)
                Image(systemName: state == .on ? "checkmark" : "minus").font(Type.tickMark).foregroundStyle(Look.onTick)
            }
        }
        .frame(width: Look.tickSize, height: Look.tickSize)
        .opacity(enabled ? 1 : 0.4)
        .contentShape(Rectangle())
    }
}

/// A keyboard shortcut as a small key cap: the key glyphs in a hairline box, as Raycast and Linear hint them.
struct KeyCap: View {
    var keys: String

    var body: some View {
        Text(keys)
            .font(Type.keyCap)
            .foregroundStyle(Look.warmMuted)
            .padding(.horizontal, Space.line)
            .frame(height: Look.keyCapHeight)
            .background(Look.inkTrack, in: RoundedRectangle(cornerRadius: Look.rowRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Look.rowRadius, style: .continuous)
                    .strokeBorder(Look.inkHairline, lineWidth: 1)
            }
            .accessibilityLabel("Shortcut \(keys)")
    }
}

struct Modes<Value: Hashable>: View {
    var title: String
    @Binding var selection: Value
    var values: [Value]
    var name: (Value) -> String

    init(_ title: String, selection: Binding<Value>, of values: [Value], name: @escaping (Value) -> String) {
        self.title = title
        _selection = selection
        self.values = values
        self.name = name
    }

    var body: some View {
        // The sub-tabs' pill row itself, so every two-way choice on a page looks and moves the same.
        SubTabTrack(tabs: values, selection: $selection, title: name)
            .help(title)
            .accessibilityLabel(title)
    }
}

struct SwitchRow: View {
    var title: String
    @Binding var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        LabeledContent(title) {
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}

extension View {
    /// A quiet text or icon action beside a bar's or sheet's one button: "Review one by one…", a deck's Undo and Quick Look.
    func quietButton() -> some View { buttonStyle(QuietButtonStyle()) }

    /// One of a pair of decisions in a sheet (Trash, Keep): the app's secondary capsule, the two alike.
    func decisionPill() -> some View { buttonStyle(.ghost) }

    /// The one sheet's control size, for a sheet that lays itself out (the review deck) as `Sheet` does.
    func sheetControls() -> some View { controlSize(.large) }
}
