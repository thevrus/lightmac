// The one row of a list page: its columns line up, a value that arrives moves nothing, and a click does what it says.
import AppKit
import SwiftUI
import Testing

@testable import ClmApp

/// Where two parts of a row land, in the window.
@MainActor final class Places { var at: [String: CGRect] = [:] }

extension View {
    func placed(_ name: String, _ places: Places) -> some View {
        onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { places.at[name] = $0 }
    }
}

/// Pictures stand in one column whatever is before them, and two-line and one-line rows are one height.
@MainActor @Test func rowsShareTheirColumns() async throws {
    let places = Places()
    func row(_ name: String, note: String = "", tick: RowTick) -> some View {
        ListRow(name, note: note, value: .text("1 GB"), tick: tick, press: .acts {}) {
            Color.clear.placed(name + " icon", places)
        } control: {
            Button(name) {}.placed(name + " button", places)
        }
        .placed(name, places)
    }
    let host = hosted(
        ListGroup("Apps", end: .button) {
            row("One", note: "A line under it", tick: .choice(held: nil, state: .on) {})
            row("Three", tick: .choice(held: "It stays", state: .off) {})
        }
        .frame(width: 556), CGSize(width: 556, height: 300))
    for _ in 0..<50 where places.at.count < 6 { try await Task.sleep(for: .milliseconds(20)) }
    let at = places.at
    let (one, three) = (try #require(at["One icon"]), try #require(at["Three icon"]))
    #expect(one.minX == three.minX && one.size == CGSize(width: 32, height: 32) && one.size == three.size)
    #expect(at["One"]?.height == Look.rowHeight && at["Three"]?.height == Look.rowHeight)
    #expect(at["One button"]?.maxX == at["Three button"]?.maxX)
    #expect(host.fittingSize.width == 556)
}

/// A row that opens nothing, or has a shorter button, keeps the room of the group's others: the values end on one line.
@MainActor @Test func aRowWithoutAChevronKeepsItsRoom() {
    func width(_ row: some View, _ end: RowEnd) -> CGFloat {
        NSHostingView(rootView: row.rowActions().environment(\.rowEnd, end).fixedSize()).fittingSize.width
    }
    func row(_ press: RowPress?) -> some View { ListRow("A", value: .text("1 GB"), press: press) { Color.clear } }
    #expect(width(row(nil), .chevron) == width(row(.opens {}), .chevron))
    func row(_ word: String) -> some View {
        ListRow("A", value: .text("1 GB")) {
            Color.clear
        } control: {
            Button(word) {}
        }
    }
    #expect(width(row("Get"), .button) == width(row("Update"), .button))
}

/// A size that arrives, or never does, moves no row.
@MainActor @Test func aValueThatArrivesMovesNoRow() {
    func size(_ value: Reading) -> CGSize {
        NSHostingView(rootView: ListGroupExample(size: value).frame(width: 556)).fittingSize
    }
    #expect(size(.waiting) == size(.text("233 MB")) && size(.unknown) == size(.text("233 MB")))
}

/// Details show under an open row only.
@MainActor @Test func detailsUnfoldUnderTheRow() {
    func height(_ open: Bool) -> CGFloat {
        let row = ListRow("Notes", press: .unfolds(.constant(open))) {
            Color.clear
        } details: {
            Color.clear.frame(height: 100)
        }
        return NSHostingView(rootView: row.frame(width: 500)).fittingSize.height
    }
    #expect(height(false) == Look.rowHeight)
    #expect(height(true) == Look.rowHeight + 100 + Space.item)
}

@MainActor @Test func aClickDoesWhatTheRowSays() {
    var open = false
    var pressed = 0
    let unfolds = RowPress.unfolds(
        Binding {
            open
        } set: {
            open = $0
        })
    unfolds.act()
    #expect(open && unfolds.open != nil && unfolds.mark != nil)
    unfolds.act()
    #expect(!open, "the same click closes it")
    RowPress.opens { pressed += 1 }.act()
    RowPress.acts { pressed += 1 }.act()
    #expect(pressed == 2)
    #expect(RowPress.acts {}.mark == nil && RowPress.opens {}.open == nil, "a chevron only where something opens")
}

/// What was not read never reads as nothing found.
@Test func anUnreadValueIsNeverZero() {
    #expect(Reading.unknown.shown == "–" && Reading.unknown.spoken == L10n.t("Not known yet"))
    #expect(Reading.waiting.shown == "…" && Reading.waiting.spoken == L10n.t("Checking…"))
    #expect(Reading.text("0 KB").shown == "0 KB")
}

/// Why an item stays wins over whatever tick the page asks for, and leaves nothing for a click to flip.
@MainActor @Test(arguments: [Tick.State.on, .some, .off]) func aHeldItemNeverShowsATick(state: Tick.State) {
    var flips = 0
    let held = RowTick.choice(held: "A project has it open", state: state) { flips += 1 }
    #expect(held.state == nil && held.flip == nil && held.held == "A project has it open")
    // A reason with no words still holds.
    #expect(RowTick.choice(held: "", state: state) {}.state == nil)
    let free = RowTick.choice(held: nil, state: state) { flips += 1 }
    #expect(free.state == state && free.held == nil)
    #expect(flips == 0)
    free.flip?()
    #expect(flips == 1)
}

/// The row says a lock, a value and an open row in words, and shows why it stays when it has no other line.
@MainActor @Test func aRowSaysAllItShows() {
    func spoken(_ note: String, _ value: Reading?, _ tick: RowTick?, _ press: RowPress?) -> String {
        ListRow("Notes", note: note, value: value, tick: tick, press: press) { Color.clear }.spoken
    }
    let held = RowTick.choice(held: "Still open", state: .on) {}
    let stays = L10n.t("Stays where it is")
    #expect(spoken("", .waiting, held, nil) == "\(stays), Still open, \(L10n.t("Checking…"))")
    #expect(spoken("Used today", nil, held, nil) == "\(stays), Used today, Still open")
    #expect(spoken("", .unknown, nil, .unfolds(.constant(true))) == "\(L10n.t("Not known yet")), \(L10n.t("Expanded"))")
    #expect(spoken("", nil, nil, .unfolds(.constant(false))) == L10n.t("Collapsed"))
    #expect(spoken("", nil, nil, .opens {}).isEmpty)
}

/// What VoiceOver finds: each control says whose it is, a mixed checkbox says so, a held row has no checkbox at all, and a
/// heading is one piece.
@MainActor @Test func voiceOverHearsWholeRows() async throws {
    let page = ListGroup("Apps", count: 3, total: "3 GB") {
        ListRow("Notes", value: .text("1 GB"), tick: .choice(held: nil, state: .some) {}, press: .opens {}) { Color.clear }
        ListRow("Photos", tick: .choice(held: "Still open", state: .on) {}, press: .ticks) { Color.clear }
        ListRow("Mail") {
            Color.clear
        } control: {
            Button("Update") {}
        }
        // Rows that only tick: one checkbox with its state, then the rest as words, if there is any.
        ListRow("Files", value: .text("2 GB"), tick: .choice(held: nil, state: .off) {}, press: .ticks) { Color.clear }
        ListRow("Music", tick: .choice(held: nil, state: .on) {}, press: .ticks) { Color.clear }
        ListRow("Maps", note: "Version 2") {
            Color.clear
        } control: {
            Toggle("Open at login", isOn: .constant(true)).labelsHidden().toggleStyle(.switch)
        }
    }
    let host = offscreen(page.frame(width: 556), CGSize(width: 556, height: 440))
    // SwiftUI makes its accessibility tree only once something asks to read it. AppKit has no newer call for this one.
    func reading(_ on: Bool) {
        let set = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        _ = NSApplication.shared.perform(set, with: NSNumber(value: on), with: "AXEnhancedUserInterface")
    }
    reading(true)
    defer { reading(false) }
    var found: [String] = []
    for _ in 0..<100 where found.count < 11 {
        try await Task.sleep(for: .milliseconds(20))
        found = heard(host)
    }
    #expect(
        found == [
            "AXHeading Apps, 3, 3 GB", "AXCheckBox Notes Some", "AXButton Notes 1 GB",
            "AXStaticText Photos, \(L10n.t("Stays where it is")), Still open", "AXStaticText Mail", "AXButton Update, Mail",
            "AXCheckBox Files Off", "AXStaticText Files, 2 GB", "AXCheckBox Music On",
            "AXStaticText Maps, Version 2", "AXCheckBox Open at login, Maps 1",
        ])
}

/// A click anywhere on the lit row is the row's; the checkbox and the control keep theirs; a held or disabled row does nothing.
@MainActor @Test(.clicksAlone) func allThatLightsUpAnswers() async throws {
    var (ticks, presses, controls) = (0, 0, 0)
    let rows = VStack(spacing: 0) {
        ListRow("One", tick: .choice(held: nil, state: .on) { ticks += 1 }, press: .acts { presses += 1 }) {
            Color.clear
        } control: {
            Button("Go") { controls += 1 }
        }
        ListRow("Held", tick: .choice(held: "Still open", state: .on) { ticks += 1 }, press: .ticks) { Color.clear }
        ListRow("Disabled", press: .acts { presses += 1 }) { Color.clear }.disabled(true)
        ListRow("Ticks", tick: .choice(held: nil, state: .off) { ticks += 1 }, press: .ticks) { Color.clear }
    }
    let height = 4 * Look.rowHeight
    let host = offscreen(rows.rowActions().frame(width: 500, height: height), CGSize(width: 500, height: height))
    let window = try #require(host.window)
    try await Task.sleep(for: .milliseconds(100))
    func click(_ x: CGFloat, row: Int) async throws {
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(
                with: kind, location: NSPoint(x: x, y: height - (CGFloat(row) + 0.5) * Look.rowHeight), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                clickCount: 1, pressure: 1)
            window.sendEvent(try #require(event))
            try await Task.sleep(for: .milliseconds(30))
        }
    }
    // The edge, the gap after the checkbox, the words, the edge past the control.
    for x in [4, 34, 200, 496] as [CGFloat] { try await click(x, row: 0) }
    #expect((ticks, presses, controls) == (0, 4, 0))
    try await click(Look.rowInset + 6, row: 0)
    try await click(460, row: 0)
    #expect((ticks, presses, controls) == (1, 4, 1))
    for x in [4, Look.rowInset + 6, 200] as [CGFloat] {
        try await click(x, row: 1)
        try await click(x, row: 2)
    }
    #expect((ticks, presses, controls) == (1, 4, 1))
    try await click(200, row: 3)
    #expect(ticks == 2)
}

/// A name of 80 letters is cut; the size and the button beside it are whole.
@MainActor @Test func aLongNameLeavesTheValueAndControlWhole() async throws {
    func row(_ name: String, _ places: Places) -> some View {
        ListRow(name, note: name, value: .text("1,234.56 GB of 2,000 GB"), tick: .choice(held: nil, state: .on) {}) {
            Color.clear.placed("icon", places)
        } control: {
            Button("Update") {}.placed("control", places)
        }
        .rowActions()
    }
    func width(_ name: String) -> CGFloat {
        NSHostingController(rootView: row(name, Places())).sizeThatFits(in: CGSize(width: 0, height: 100)).width
    }
    let places = Places()
    let long = String(repeating: "abcdefgh", count: 10)
    let host = hosted(row(long, places).frame(width: 556), CGSize(width: 556, height: Look.rowHeight))
    for _ in 0..<50 where places.at.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
    #expect(host.fittingSize == CGSize(width: 556, height: Look.rowHeight))
    #expect(places.at["control"]?.maxX == 556 - Look.rowInset && places.at["icon"]?.width == 32)
    // At its narrowest the row still holds the whole value and button: only the name gave way.
    let value = NSHostingView(rootView: Text("1,234.56 GB of 2,000 GB").monospacedDigit().fixedSize()).fittingSize.width
    let button = NSHostingView(rootView: Button("Update") {}.rowActions().fixedSize()).fittingSize.width
    let fixed = 2 * Look.rowInset + FoldColumns(tick: true, icon: true).words + 2 * Space.item
    #expect(width(long) >= fixed + value + button && width(long) < 556)
}

/// Details come a hundred at a time, with a line that says how many more there are.
@MainActor @Test func longDetailsStartShort() {
    func height(_ lines: Int) -> CGFloat {
        let row = ListRow("Notes", press: .unfolds(.constant(true))) {
            Color.clear
        } details: {
            ForEach(0..<lines, id: \.self) { _ in Color.clear.frame(height: 10) }
        }
        return NSHostingView(rootView: row.frame(width: 500)).fittingSize.height
    }
    let hundred = height(100)
    #expect(height(101) > hundred && height(101) < hundred + 40)
    #expect(height(5_000) == height(101))
}

/// As `hosted`, in a window that is open but cannot be seen: clicks and VoiceOver reach only an open one.
@MainActor private func offscreen(_ view: some View, _ size: CGSize) -> NSHostingView<AnyView> {
    let host = hosted(view, size)
    host.window?.alphaValue = 0
    host.window?.ignoresMouseEvents = true
    host.window?.setFrameOrigin(NSPoint(x: -9_000, y: -9_000))
    host.window?.orderFrontRegardless()
    return host
}

/// Role, label and value of everything VoiceOver can stop on, in order.
@MainActor private func heard(_ element: Any) -> [String] {
    guard let element = element as? NSObject else { return [] }
    func read(_ key: String) -> String? {
        element.responds(to: NSSelectorFromString(key)) ? element.value(forKey: key).map { "\($0)" } : nil
    }
    let words = [read("accessibilityLabel"), read("accessibilityValue")].compactMap { $0 }.filter { !$0.isEmpty }
    let own = words.isEmpty ? [] : [([read("accessibilityRole") ?? ""] + words).joined(separator: " ")]
    let inside = element.responds(to: NSSelectorFromString("accessibilityChildren")) ? element.value(forKey: "accessibilityChildren") : nil
    return own + ((inside as? [Any]) ?? []).flatMap { heard($0) }
}
