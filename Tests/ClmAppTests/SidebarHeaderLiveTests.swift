import AppKit
import CleanKit
import SwiftUI
import Testing

@testable import ClmApp

/// The panel dragged as narrow and as wide as it goes: the shell clamps both.
private let panelWidths: [CGFloat] = [1, 999]

/// A page whose handlers hold plain values of the render that made them, as Tools' did.
@MainActor @Observable final class TurningModel {
    var turn = 0
    var submitted: [Int] = []
    var arrowed: [Int] = []
    var pressed: [Int] = []
    var barred: [Int] = []
}

private struct Turning: View {
    var model: TurningModel

    var body: some View {
        let turn = model.turn
        Text("page")
            .page("Turn \(turn)") { Button("Run \(model.turn)") { model.pressed.append(model.turn) } }
            .selectionBar(summary: "Picked", primaryTitle: "Go") { model.barred.append(turn) }
            .pageSearch(
                .constant(""), prompt: "Find", takesKeys: true, onSubmit: { model.submitted.append(turn) },
                onArrowKey: { _ in
                    model.arrowed.append(turn)
                    return .handled
                })
    }
}

/// The main window's header as it is drawn and as it answers keys: the whole window hosted at its smallest width
/// with fakes behind it, never shown, read through accessibility and pressed with real key events.
@Suite(.serialized) @MainActor struct SidebarHeaderLiveTests {
    // MARK: Every control in reach

    /// "Add folder…" and "Review one by one" stand only on this page, and the second only once copies were found.
    private static let duplicates = ["Add folder…", "Review one by one", "Check again"]
    private static let uninstall = ["Installed", "Left Behind", "Sort", "Check again"]

    @Test(arguments: panelWidths, [true, false]) func duplicatesKeepsEveryControl(panel: CGFloat, access: Bool) async throws {
        let stage = Stage(.tab(.duplicates), panel: panel, access: access)
        defer { stage.close() }
        try await stage.settle()
        stage.expectReachable(Self.duplicates)
        if panel > 1 { stage.expectPanelAsWideAsTheHeaderAllows() }
    }

    /// Looking again takes "Review one by one" away and brings it back. The folded header measured in between is
    /// narrower, and must not stand for the one after it.
    @Test(arguments: [true, false]) func duplicatesMakesRoomForTheButtonThatComesBack(access: Bool) async throws {
        let gate = Gate()
        let stage = Stage(.tab(.duplicates), panel: 999, access: access) { services in
            services.duplicates = { _, _ in
                await gate.wait()
                return FakeDuplicates.report
            }
        }
        defer { stage.close() }
        gate.open()
        try await stage.until("the copies are read") { stage.control("Review one by one") != nil }
        try await stage.settle()
        gate.close()
        stage.control("Check again")?.perform()
        try await stage.until("looking again") { stage.control("Review one by one") == nil }
        try await stage.settle()
        gate.open()
        try await stage.until("the copies are read again") { stage.control("Review one by one") != nil }
        try await stage.settle()
        stage.expectReachable(Self.duplicates)
        stage.expectPanelAsWideAsTheHeaderAllows()
    }

    @Test(arguments: panelWidths, [true, false]) func uninstallKeepsEveryControlSearchClosedAndOpen(
        panel: CGFloat, access: Bool
    ) async throws {
        let stage = Stage(.tab(.uninstall), panel: panel, access: access)
        defer { stage.close() }
        let wanted = Self.uninstall
        try await stage.settle()
        stage.expectReachable(wanted)
        stage.expectSortHasItsRoom()

        stage.pressFind()
        try await stage.until("Command F gives the field the keys") { stage.typing }
        try await stage.settle()
        stage.expectReachable(wanted + ["Search Apps"], titled: false)
        stage.expectSortHasItsRoom()

        try stage.type("ob")
        try await stage.until("the words reach the page") { stage.app.batch.search == "ob" }
        try await stage.settle()
        stage.expectReachable(wanted + ["Search Apps"], titled: false)
        stage.expectSortHasItsRoom()
        let field = try #require(stage.control("Search Apps"))
        #expect(field.frame.width >= 30, "room to read what was typed: \(field.frame.width)")
    }

    @Test(arguments: panelWidths, [true, false]) func toolsKeepsItsSearch(panel: CGFloat, access: Bool) async throws {
        let stage = Stage(.tab(.toolkit), panel: panel, access: access)
        defer { stage.close() }
        try await stage.until("the field takes the keys as the page opens") { stage.typing }
        try await stage.settle()
        stage.expectReachable(["Search tools"])
    }

    /// Folders' two lists are switched in the header only: without its pills nobody reaches Biggest files.
    @Test(arguments: panelWidths) func foldersReachesBiggestFiles(panel: CGFloat) async throws {
        let stage = Stage(.tab(.folders), panel: panel, access: true)
        defer { stage.close() }
        try await stage.settle()
        stage.expectReachable(["Folders", "Biggest files"])
        stage.control("Biggest files")?.perform()
        try await stage.until("the other list is on show") { stage.app.analyze.pill == .biggest }
        await stage.app.biggest.look()
        try await stage.until("a list can be looked for again") { stage.control("Check again") != nil }
        try await stage.settle()
        stage.expectReachable(["Folders", "Biggest files", "Check again"], titled: false)
        stage.control("Folders")?.perform()
        try await stage.until("and back") { stage.app.analyze.pill == .folders }
    }

    /// What the app asks of the person stands at the sidebar's foot, whole, and never among the page's controls.
    @Test(arguments: [true, false]) func diskAccessStandsAtTheSidebarsFoot(access: Bool) async throws {
        let stage = Stage(.tab(.uninstall), panel: 1, access: access)
        defer { stage.close() }
        try await stage.settle()
        #expect(stage.control("Disk Access Off") == nil, "not in the header")
        let row = stage.elements().first { $0.name == "Disk Access Off" && $0.role == .button }
        #expect((row != nil) == !access)
        if let row {
            let back = try #require(stage.control("Back"))
            #expect(row.frame.maxX < back.frame.minX && row.frame.minY > Look.window.height / 2, "in the panel, at its foot")
        }
    }

    /// The name starts after Back and Forward and stays there, whatever stands at the far edge.
    @Test func theTitleStartsAtTheSamePlaceOnEveryPage() async throws {
        let stage = Stage(.tab(.uninstall), panel: 1, access: true)
        defer { stage.close() }
        for tab in [Tab.uninstall, .duplicates, .startup, .activity] {
            stage.app.go(tab)
            try await stage.settle()
            let forward = try #require(stage.control("Forward"))
            let title = try #require(
                stage.elements().first { $0.name == tab.title && $0.frame.midY < Look.settingsHeader && $0.frame.minX > forward.frame.maxX }
            )
            #expect(abs(title.frame.minX - forward.frame.maxX - Space.item) <= 1, "\(tab.title) at \(title.frame.minX)")
        }
    }

    /// Pressed as VoiceOver presses them: SwiftUI takes no mouse events in a window that is never shown.
    @Test func theHeadersControlsDoWhatTheySay() async throws {
        let stage = Stage(.tab(.uninstall), panel: 1, access: true)
        defer { stage.close() }
        try await stage.settle()
        stage.pressFind()
        try await stage.until("the field has the keys") { stage.typing }
        try stage.type("ob")
        try await stage.until("typed") { stage.app.batch.search == "ob" }
        try await stage.settle()
        try #require(stage.control("Clear search")).perform()
        try await stage.until("Clear empties the field") { stage.app.batch.search.isEmpty }
        try await stage.settle()
        try #require(stage.control("Left Behind")).perform()
        try await stage.until("the other list shows") { stage.app.tab == .leftovers }
        try await stage.settle()
        try #require(stage.control("Back")).perform()
        try await stage.until("and Back returns") { stage.app.tab == .uninstall }
    }

    // MARK: Tools runs the tool on show

    @Test func toolsWalksEveryRowAndRunsTheOneReached() async throws {
        let stage = Stage(.tab(.toolkit), panel: 1, access: true)
        defer { stage.close() }
        try await stage.until("the field has the keys") { stage.typing }
        try await stage.settle()
        try stage.press(.down)
        try await stage.settle()
        try stage.press(.down)
        try await stage.settle()
        try stage.press(.return)
        try await stage.settle()
        // Two tiles in a row at this width: two rows under Keep Screen On stands Hide Desktop Icons.
        #expect(stage.app.tools.question?.title == "Hide Desktop Icons?", "the third row's first tile ran")
    }

    @Test func toolsRunsTheToolTheWordsLeave() async throws {
        let awake = KeepAwake.shared.isOn
        let stage = Stage(.tab(.toolkit), panel: 1, access: true)
        defer {
            stage.close()
            if KeepAwake.shared.isOn != awake { KeepAwake.shared.toggle() }
        }
        let wanted = ToolsView.shown(ToolsView.groups(stage.app), matching: "speed").first?.tools.first?.id
        #expect(wanted == "speed", "the first tile the words leave")
        try await stage.until("the field has the keys") { stage.typing }
        try await stage.settle()
        try stage.press(.down)
        try await stage.settle()
        try stage.press(.down)
        try await stage.settle()
        try stage.type("speed")
        try stage.press(.return)
        try await stage.settle()
        #expect(stage.app.tools.speed != nil, "Internet Speed ran")
        #expect(KeepAwake.shared.isOn == awake, "the first tile of the whole list did not")
        #expect(stage.app.tools.question == nil, "nor the tile chosen before the words")
    }

    // MARK: What a page registered stays current

    @Test func whatAPageRegisteredFollowsThePage() async throws {
        let model = TurningModel()
        let state = PageState()
        let page = Hosted(Turning(model: model).environment(state))
        defer { page.close() }
        try await page.until("the page registered") { state.search != nil && !state.trailing.isEmpty }
        model.turn = 7
        try await page.until("the header's title follows the page's") { state.title == "Turn 7" }

        let header = Hosted(
            HStack {
                state.search
                ForEach(Array(state.trailing.enumerated()), id: \.offset) { $0.element }
            }.environment(state))
        defer { header.close() }
        try await header.until("the field has the keys") { header.typing }
        model.turn = 8
        try await header.until("the header's button says what the page says now") {
            header.elements().contains { $0.name == "Run 8" }
        }
        try header.press(.down)
        try header.press(.return)
        try await header.until("both keys arrived") { !model.arrowed.isEmpty && !model.submitted.isEmpty }
        #expect(model.arrowed == [8] && model.submitted == [8], "the keys see the page as it is now")
        header.elements().first { $0.name == "Run 8" }?.perform()
        #expect(model.pressed == [8])
        state.bar?.primary?.action()
        #expect(model.barred == [8], "and so does the bar's button")
    }

    // MARK: The field keeps the keys

    /// Folded, a page that wants the keys has only an icon to give them to: it opens by itself, once.
    @Test func aFoldedSearchOpensWhereThePageWantsTheKeys() async throws {
        let model = TurningModel()
        let state = PageState()
        let page = Hosted(Turning(model: model).environment(state))
        defer { page.close() }
        try await page.until("the page registered") { state.search != nil }
        let header = Hosted(HStack { state.search }.environment(\.headerFolded, true).environment(state))
        defer { header.close() }
        try await header.until("it opened and took the keys") { header.typing }
        // Left empty and without the keys, it folds and stays folded.
        header.window.makeFirstResponder(nil)
        try await header.until("it folds when left") { !header.elements().contains { $0.role == .textField } }
        try await Task.sleep(for: .milliseconds(200))
        #expect(!header.typing, "and does not take the keys back")
    }

    /// The first letter typed on an app's page goes to Install's front page. The header must not fold on a guess in
    /// between: the field would be built again under the word being typed.
    @Test(arguments: panelWidths, [true, false]) func typingOnAnAppPageKeepsTheKeys(panel: CGFloat, access: Bool) async throws {
        let stage = Stage(.tab(.install), panel: panel, access: access)
        defer { stage.close() }
        await stage.app.store.load()
        stage.app.go(.install, route: [.store(.app("obsidian"))])
        try await stage.settle()
        stage.pressFind()
        try await stage.until("the field has the keys") { stage.typing }
        try await stage.settle()
        let field = try #require(stage.field)
        for letter in ["o", "b", "s"] {
            try stage.type(letter)
            try await stage.settle()
            #expect(stage.field === field, "the same field after \(letter)")
        }
        #expect(stage.app.store.search == "obs", "every letter landed")
        #expect(stage.app.spot.route.isEmpty, "on the front page")
    }

    @Test(arguments: panelWidths) func installedAndLeftBehindShareTheKeys(panel: CGFloat) async throws {
        let stage = Stage(.tab(.uninstall), panel: panel, access: true)
        defer { stage.close() }
        try await stage.settle()
        stage.pressFind()
        try await stage.until("the field has the keys") { stage.typing }
        try stage.type("a")
        try await stage.until("typed on Installed") { stage.app.batch.search == "a" }
        stage.app.go(.leftovers)
        try await stage.settle()
        #expect(stage.typing, "the field kept the keys")
        try stage.type("b")
        try await stage.settle()
        #expect(stage.app.orphans.search == "b", "and types into the list on show")
        #expect(stage.app.batch.search == "a", "never into the one behind it")
        stage.app.go(.updates)
        try await stage.settle()
        #expect(!stage.typing, "another row's page does not take them")
    }
}

// MARK: - The window

private struct Element {
    var name: String
    var role: NSAccessibility.Role?
    /// In the window, from its top left.
    var frame: CGRect
    var perform: () -> Void
}

/// A view in a window that is never shown.
@MainActor private class Hosted {
    enum Key: UInt16 {
        case down = 125, `return` = 36
        var characters: String { self == .down ? "\u{F701}" : "\r" }
    }

    let window: NSWindow

    init(_ view: some View, size: CGSize = CGSize(width: 600, height: 200)) {
        window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .fullSizeContentView], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        window.setContentSize(size)
        // SwiftUI builds its accessibility tree only once someone listens, as VoiceOver does.
        Self.listen(true)
        window.layoutIfNeeded()
        window.makeKey()
    }

    static func listen(again: Bool) {
        if again { listen(false) }
        listen(true)
    }

    private static func listen(_ on: Bool) {
        _ = NSApplication.shared.perform(
            Selector(("accessibilitySetValue:forAttribute:")), with: on as NSNumber, with: "AXEnhancedUserInterface")
    }

    func close() {
        window.contentView = nil
        window.close()
    }

    /// The text field that holds the keys.
    var field: AnyObject? { (window.firstResponder as? NSTextView)?.delegate }
    var typing: Bool { field != nil }

    func until(_ what: Comment, _ done: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(10)
        while !done(), ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(20)) }
        try #require(done(), what)
    }

    func press(_ key: Key) throws { try send(key.characters, code: key.rawValue) }
    func type(_ text: String) throws { for letter in text { try send(String(letter), code: 0) } }

    private func send(_ characters: String, code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) throws {
        window.sendEvent(try #require(event(characters, code: code, modifiers)))
    }

    func event(_ characters: String, code: UInt16, _ modifiers: NSEvent.ModifierFlags) -> NSEvent? {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
    }

    func elements() -> [Element] {
        guard let root = window.contentView else { return [] }
        var out: [Element] = []
        // SwiftUI's own nodes answer the accessibility methods without declaring the protocol, so they are asked by name.
        func walk(_ node: NSObject) {
            func ask(_ key: String) -> Any? { node.responds(to: Selector(key)) ? node.value(forKey: key) : nil }
            var frame = window.convertFromScreen((ask("accessibilityFrame") as? NSValue)?.rectValue ?? .zero)
            frame.origin.y = root.frame.height - frame.maxY
            let name = ["accessibilityLabel", "accessibilityTitle"].compactMap { ask($0) as? String }.first { !$0.isEmpty }
            let role = (ask("accessibilityRole") as? String).map(NSAccessibility.Role.init(rawValue:))
            out.append(
                Element(name: name ?? "", role: role, frame: frame) {
                    _ = node.perform(Selector(("accessibilityPerformPress")))
                })
            ((ask("accessibilityChildren") as? [Any]) ?? []).forEach { ($0 as? NSObject).map(walk) }
        }
        walk(root)
        return out
    }
}

/// The main window at its smallest, with fakes behind it.
@MainActor private final class Stage: Hosted {
    let app: AppModel

    init(_ row: Place, panel: CGFloat, access: Bool, services change: (inout Services) -> Void = { _ in }) {
        var services = Services.fakes(fullDiskAccess: access)
        change(&services)
        let settings = layoutSettings()
        settings.duplicatesAsked = true
        app = AppModel(
            services: services, settings: settings,
            helperSettings: HelperSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-header-h"))!),
            helper: .fakes(services: services))
        app.watchesRealTrash = false
        app.checkAccess()
        sidebarChoose(row, app)
        let defaults = UserDefaults(suiteName: testSuite("clmfm-header"))!
        defaults.set(Double(panel), forKey: "sidebarWidth")
        super.init(RootView().environment(app).defaultAppStorage(defaults), size: Look.window)
    }

    /// The header's controls: what can be pressed or typed in, in the band over the page.
    var controls: [Element] {
        let pressed: Set<NSAccessibility.Role> = [.button, .radioButton, .textField, .popUpButton, .checkBox, .menuButton]
        return elements().filter {
            guard let role = $0.role, pressed.contains(role) else { return false }
            return $0.frame.height > 0 && $0.frame.midY > 0 && $0.frame.midY < Look.settingsHeader
        }
    }

    func control(_ name: String) -> Element? { controls.first { $0.name == name } }

    /// Until the header stands still: the same controls at the same places for a while. It gives up after ten seconds
    /// and a hundred looks, both: with the whole suite on the main thread, ten seconds can hold only a few looks.
    func settle() async throws {
        var last: [CGRect] = []
        var still = 0
        var looks = 0
        let end = ContinuousClock.now + .seconds(10)
        while still < 8, looks < 100 || ContinuousClock.now < end {
            looks += 1
            try await Task.sleep(for: .milliseconds(25))
            // The process's first window can miss that someone listens, and then shows no tree at all: say it again.
            if elements().count <= 1 { Self.listen(again: true) }
            let now = controls.map(\.frame)
            still = now == last && !now.isEmpty ? still + 1 : 0
            last = now
        }
        try #require(still >= 8, "the header came to rest")
    }

    func pressFind() {
        if let find = event("f", code: 3, .command) { _ = window.performKeyEquivalent(with: find) }
    }

    /// Every wanted control is there, wholly between Forward and the window's edge, and none lies on another.
    /// The title stands whole before them, unless an opened search took its place (`titled`): a control pushed past it is
    /// cut by the header's edge, though it still answers with its whole frame.
    func expectReachable(_ wanted: [String], titled: Bool = true, sourceLocation: SourceLocation = #_sourceLocation) {
        let all = controls
        let drawn = all.map { "\($0.name) [\($0.role?.rawValue ?? "")] \($0.frame)" }.joined(separator: "\n")
        for name in wanted {
            #expect(all.contains { $0.name == name }, "\(name) is in the header:\n\(drawn)", sourceLocation: sourceLocation)
        }
        guard let forward = all.first(where: { $0.name == "Forward" }) else {
            Issue.record("no Forward:\n\(drawn)", sourceLocation: sourceLocation)
            return
        }
        let page = all.filter { $0.name != "Back" && $0.name != "Forward" }
        let title = titled ? headerTitleWidth(app.tab?.title ?? "") + 2 * Space.item : 0
        for one in page {
            #expect(
                one.frame.minX >= forward.frame.maxX + title && one.frame.maxX <= Look.window.width - Space.item + 0.5,
                "\(one.name) is cut off:\n\(drawn)", sourceLocation: sourceLocation)
        }
        // A dropdown answers through a stand-in picker, whose frame is not the drawn capsule's: `expectSortHasItsRoom` asks for it.
        let drawnParts = page.filter { $0.role != .popUpButton }
        for (i, a) in drawnParts.enumerated() {
            // On glass the field answers with its whole capsule, and Clear stands inside that: pressing it is tested apart.
            for b in drawnParts[(i + 1)...] where !(a.role == .textField && b.name == "Clear search") {
                #expect(
                    a.frame.insetBy(dx: 0.5, dy: 0).intersection(b.frame).width <= 0.5, "\(a.name) lies on \(b.name):\n\(drawn)",
                    sourceLocation: sourceLocation)
            }
        }
    }

    /// A panel dragged past the end stops where the folded header just fits: no sooner (a width counted twice) and no
    /// later (a width from before a button came).
    func expectPanelAsWideAsTheHeaderAllows(sourceLocation: SourceLocation = #_sourceLocation) {
        let page = controls.filter { $0.name != "Back" && $0.name != "Forward" }.map(\.frame)
        guard let back = control("Back"), let first = page.map(\.minX).min(), let last = page.map(\.maxX).max() else {
            Issue.record("the header is empty", sourceLocation: sourceLocation)
            return
        }
        let need = sidebarHeaderNeed(
            titleWidth: headerTitleWidth(app.tab?.title ?? ""), trailingWidth: last - first)
        let panel = clampedSidebarWidth(999, windowWidth: Look.window.width, minWidth: sidebarMinWidth(), headerNeed: need)
        let drawn = back.frame.minX - Look.settingsPanelInset - Space.item
        #expect(abs(drawn - panel) <= 1.5, "the panel is \(drawn), the header allows \(panel)", sourceLocation: sourceLocation)
    }

    /// Sort is a symbol beside Refresh, in the capsule after Left Behind's.
    func expectSortHasItsRoom(sourceLocation: SourceLocation = #_sourceLocation) {
        guard let segment = control("Left Behind"), let refresh = control("Check again") else {
            Issue.record("Left Behind or Refresh is gone", sourceLocation: sourceLocation)
            return
        }
        let room = refresh.frame.minX - segment.frame.maxX - Space.pair
        #expect(room >= Look.settingsStep - 0.5, "Sort is squeezed to \(room)", sourceLocation: sourceLocation)
    }
}

/// Holds a look for duplicates until the test lets it land.
private final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    func open() { lock.withLock { isOpen = true } }
    func close() { lock.withLock { isOpen = false } }
    func wait() async {
        while !lock.withLock({ isOpen }), !Task.isCancelled { try? await Task.sleep(for: .milliseconds(10)) }
    }
}
