// The card of rows every list page is made of: an example of it, and that a long one is only built where it shows.
import AppKit
import SwiftUI
import Testing

@testable import ClmApp

/// The example: a page for choosing, one for doing things one by one, and switches.
struct ListGroupExample: View {
    @State var open = true
    @State var on = true
    var size = Reading.text("233 MB")

    var body: some View {
        VStack(alignment: .leading, spacing: Space.section) {
            ListGroup("Installed", count: 3, total: "310 MB", footer: "Your documents always stay.", end: .chevron) {
                ListRow("Notes", note: "Used 1 hour ago", value: size, tick: .choice(held: nil, state: .on) {}, press: .unfolds($open)) {
                    icon("note.text")
                } details: {
                    Text("Settings and caches").foregroundStyle(Look.muted)
                }
                ListRow("Photos", value: .unknown, tick: .choice(held: nil, state: .off) {}, press: .unfolds(.constant(false))) {
                    icon("photo")
                }
                ListRow("System Helper", value: .waiting, tick: .choice(held: "Part of macOS, so it stays", state: .on) {}) {
                    icon("gearshape")
                }
            }
            ListGroup("Updates Available", count: 2, end: .button) {
                ListRow("Notes", note: "13.3.0 → 13.4.0", value: .text("80 MB")) {
                    icon("note.text")
                } control: {
                    Button("Update") {}
                }
                ListRow("Photos", note: "8.2.1 → 8.3", value: .text("1.2 GB")) {
                    icon("photo")
                } control: {
                    Button("Get") {}
                }
            } trailing: {
                Button("Update All") {}
            }
            ListGroup("Startup", end: .toggle) {
                ListRow("Notes", note: "Version 13.4.0") {
                    icon("note.text")
                } control: {
                    Toggle("Open at login", isOn: $on).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
            }
        }
    }

    private func icon(_ symbol: String) -> some View { Image(systemName: symbol).font(Type.symbol).foregroundStyle(Look.muted) }
}

/// A view in a window of its own, laid out.
@MainActor func hosted(_ view: some View, _ size: CGSize) -> NSHostingView<AnyView> {
    let host = NSHostingView(rootView: AnyView(view))
    let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .titled, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    return host
}

/// Thousands of files in one group build a screenful of rows, not all of them.
@MainActor @Test func aLongGroupIsBuiltWhereItShows() async throws {
    @MainActor final class Box { var shown = 0 }
    let box = Box()
    _ = hosted(
        ScrollView {
            ListGroup("Files", count: 3_000) {
                ForEach(0..<3_000, id: \.self) { n in
                    ListRow("File \(n)") { Color.clear.onAppear { box.shown += 1 } }
                }
            }
        }, Look.window)
    for _ in 0..<50 where box.shown == 0 { try await Task.sleep(for: .milliseconds(20)) }
    #expect(box.shown > 0 && box.shown < 100, "\(box.shown) rows for a window of \(Look.window.height / Look.rowHeight)")
}

/// The card is Settings' card, so the two windows are one app: the same rows make it as tall.
@MainActor @Test func aGroupIsSettingsOwnCard() {
    let rows = ForEach(0..<3, id: \.self) { Text("Row \($0)").settingsRow() }
    let list = NSHostingView(rootView: ListGroup("Title") { rows }.frame(width: 500)).fittingSize
    let settings = NSHostingView(rootView: SettingsGroup(title: "Title") { rows }.frame(width: 500)).fittingSize
    #expect(list == settings)
}

/// The example takes all of its column and no more, beside the sidebar in the smallest window and at the widest.
@MainActor @Test(arguments: [820 - Look.settingsSidebarWidth - 2 * Look.margin, 1280] as [CGFloat])
func theExampleFillsItsColumn(width: CGFloat) {
    // Offered the width, not framed to it: a group that hugged its rows, or ran over, would answer another.
    let host = NSHostingController(rootView: ListGroupExample())
    #expect(host.sizeThatFits(in: CGSize(width: width, height: 10_000)).width == width)
}

/// A long title is cut before a number is.
@MainActor @Test func aLongTitleLeavesTheNumbersWhole() async throws {
    let places = Places()
    _ = hosted(
        ListGroup(String(repeating: "Long title ", count: 12), count: 12_345, total: "123.4 GB") {
            ListRow("Notes") { Color.clear }
        } trailing: {
            Button("Update All") {}.placed("button", places)
        }
        .frame(width: 556).placed("group", places), CGSize(width: 556, height: 200))
    for _ in 0..<50 where places.at.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
    let button = try #require(places.at["button"])
    let alone = NSHostingView(rootView: Button("Update All") {}.rowActions().fixedSize()).fittingSize.width
    #expect(places.at["group"]?.width == 556)
    #expect(button.width == alone && button.maxX == 556 - Look.rowInset)
}

/// However narrow the heading, the count and the total keep the room their words take alone.
@MainActor @Test func theNumbersNeverShrink() {
    func narrowest(_ count: Int?, _ total: String?) -> CGFloat {
        let group = ListGroup("A long title", count: count, total: total) { EmptyView() }
        return NSHostingController(rootView: group).sizeThatFits(in: CGSize(width: 0, height: 100)).width
    }
    func alone(_ words: String) -> CGFloat { NSHostingView(rootView: Text(words).monospacedDigit().fixedSize()).fittingSize.width }
    let title = narrowest(nil, nil)
    #expect(abs(narrowest(12_345, nil) - title - Space.pair - alone(12_345.formatted())) <= 1)
    #expect(abs(narrowest(nil, "123.4 GB") - title - Space.pair - alone("123.4 GB")) <= 1)
}

/// Ten thousand rows are written only where they show: the row's own view is not made for the others, and the card does not
/// wait for them. That holds for items filtered before the `ForEach` and for an `if` with an `else`. SwiftUI makes them all for
/// an `if` alone, which the part's comment warns of; if that ever stops being so, the comment can go.
@MainActor @Test func aRowOutOfSightIsNotBuilt() {
    @MainActor final class Box { var made = 0 }
    func made(_ rows: (Box) -> some View) -> Int {
        let box = Box()
        hosted(ScrollView { ListGroup("Files") { rows(box) } }, Look.window).displayIfNeeded()
        return box.made
    }
    func row(_ n: Int) -> some View { ListRow("File \(n)", value: .text("1 GB")) { Color.clear } }
    let few = 1..<100
    let all = made { box in
        ForEach(0..<10_000, id: \.self) { n in
            let _ = (box.made += 1)
            row(n)
        }
    }
    let filtered = made { box in
        ForEach((0..<10_000).filter { $0.isMultiple(of: 2) }, id: \.self) { n in
            let _ = (box.made += 1)
            row(n)
        }
    }
    let either = made { box in
        ForEach(0..<10_000, id: \.self) { n in
            let _ = (box.made += 1)
            if n.isMultiple(of: 2) { row(n) } else { row(-n) }
        }
    }
    let some = made { box in
        ForEach(0..<10_000, id: \.self) { n in
            let _ = (box.made += 1)
            if n.isMultiple(of: 2) { row(n) }
        }
    }
    #expect(few.contains(all) && few.contains(filtered) && few.contains(either), "\(all), \(filtered), \(either) rows made")
    #expect(some >= 10_000, "\(some) rows made")
}
