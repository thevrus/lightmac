import AppKit
import CleanKit
import SwiftUI

/// The command bar's entries: every place and the safe commands, in plain words. It reaches every feature in
/// three steps (Command K, a few letters, Return) and changes nothing on the Mac: it never removes, installs
/// or updates. Like the menu bar, it only opens the page where the button is, so the one-button rule, the
/// questions and Undo stay exactly where they are. A test holds it to that.
enum PaletteEntries {
    @MainActor static func make(_ app: AppModel, openReport: @escaping () -> Void) -> [PaletteEntry] {
        var out: [PaletteEntry] = []
        var group = ""
        func add(_ id: String, _ title: String, _ hint: String = "", _ action: @escaping () -> Void) {
            out.append(PaletteEntry(id: id, title: title, hint: hint, group: group, icon: icon(id), action: action))
        }
        // The file row under the pointer as the bar opened: Raycast's actions on the chosen item. Looking only; Hide
        // (it changes what Clean takes) and every removal stay on the row and its page.
        if let item = app.paletteItem {
            group = item.name
            defer { for index in out.indices { out[index].kind = .item } }
            let full = (item.path as NSString).expandingTildeInPath
            add("item-finder", "Show in Finder") { Finder.reveal(full) }
            add("item-look", "Quick Look", "Space") { app.previewURL = URL(fileURLWithPath: full) }
            add("item-why", "Why Is This Here?", "Ask") {
                app.ask.draft = "Why is \(item.name) (\(Paths.tilde(item.path))) here, and is it safe to clean?"
                app.spot = Spot(place: .ask)
                app.openMainWindow()
            }
        }
        // Every page in the bar's order, so ⌥1 to ⌥9 match it: the top bar, then the Tools page's Ask, its pages and History. Then the
        // sections' pills beyond the first.
        group = "Go to"
        func section(_ area: Area) {
            add("go-\(area.rawValue)", area.title, "⌘\(area.key)") {
                app.choose(area)
                app.openMainWindow()
            }
        }
        Area.topBar.forEach(section)
        add("ask", "Ask AI", "⌘\(Area.askKey)") {
            app.spot = Spot(place: .ask)
            app.openMainWindow()
        }
        Area.onTools.forEach(section)
        add("history", "History", "⌘Y") { app.showHistory() }
        // Opens History on the last clean, where its Undo is: the bar itself puts nothing back.
        if let last = app.clean.undoable {
            add("undo-last", "Undo Last Clean…", last.bytes.bytesText) { app.showHistory() }
        }
        for area in Area.allCases {
            for tab in app.tabs(of: area) where tab != area.first {
                add("tab-\(tab.rawValue)", tab.title, area.title) {
                    app.go(tab)
                    app.openMainWindow()
                }
            }
        }
        // The safe commands: read, scan, open a page. Maintenance itself still runs from its own button.
        group = "Commands"
        add("scan", "Scan", "Clean") {
            app.go(.clean)
            app.openMainWindow()
            Task { await app.clean.scan() }
        }
        // Raycast's argument: Tab, then an app's name. Return opens Uninstall on it, found and ticked; the removal
        // itself is still Uninstall's button and its question.
        out.append(
            PaletteEntry(
                id: "uninstall-app", title: "Uninstall an App", hint: "Apps", group: group, icon: "trash",
                prompt: "Search apps to uninstall",
                children: { uninstallEntries(app, matching: $0) }))
        out.append(
            PaletteEntry(
                id: "install-app", title: "Install an App", hint: "Apps", group: group, icon: "arrow.down.app",
                prompt: "Search Homebrew’s apps", children: { installEntries(app, matching: $0) }))
        out.append(
            PaletteEntry(
                id: "clean-places", title: "Clean Up", hint: "Clean", group: group, icon: "eraser",
                prompt: "Search what Clean found", children: { cleanEntries(app, matching: $0) }))
        add("maintenance", "Run maintenance", Area.speedUp.title) {
            app.go(.speedUp)
            app.openMainWindow()
        }
        // The Tools page's tiles and the app's own menu rows, in their words.
        if app.showsAITools {
            add("ai", "AI Tools", "Clean") {
                app.go(.clean, route: [.page(.ai)])
                app.openMainWindow()
            }
        }
        add("checkmac", "Check This Mac", Area.speedUp.title) {
            app.go(.speedUp)
            app.openMainWindow()
        }
        add("safety", "What LightMac May Clean") { NSWorkspace.shared.open(SafetyNote.url) }
        add("report", "Report a Problem") { openReport() }
        add("settings", "Settings…", "⌘,") { app.openSettings() }
        #if canImport(Sparkle)
            add("updatesNow", "Check for Updates…") { ReleaseUpdates.shared.check() }
        #endif
        add("aboutApp", "About LightMac") { NSApp.orderFrontStandardAboutPanel(nil) }
        // The quick tools.
        group = "Tools"
        add("awake", "Keep Screen On", KeepAwake.shared.isOn ? "On" : "Off") { KeepAwake.shared.toggle() }
        add("wipe", "Clean Screen") { ScreenWipe.shared.start() }
        add("icons", "Hide Desktop Icons", app.tools.desktopHidden ? "On" : "Off") {
            app.openMainWindow()
            app.tools.askDesktop()
        }
        add("eject", "Eject All Disks") {
            // The toast that says it is safe to unplug, or names the disk in use, is on the Tools page.
            app.go(.toolkit)
            app.openMainWindow()
            app.tools.ejectDisks()
        }
        add("speed", "Internet Speed") {
            app.go(.toolkit)
            app.openMainWindow()
            app.tools.testSpeed()
        }
        add("mascot", "Change Mascot") { app.settings.cycleMascot() }
        // Every Settings page.
        group = "Settings"
        let pages: [(SettingsPage, String)] = [
            (.general, "General"), (.notifications, "Notifications"), (.privacy, "Privacy"), (.trash, "Trash"),
            (.ignored, "Hidden"), (.updates, "Updates"), (.about, "About"),
        ]
        for (page, title) in pages where SettingsView.pages.contains(page) {
            add("settings-\(page.rawValue)", title, "Settings") {
                app.openSettings(page)
            }
        }
        // Ask's slash commands, run as picking one in Ask runs it.
        group = "Ask"
        // Not /uninstall: it needs a name after it, and the bar only opens places.
        for command in AskCommand.all where command.kind != .uninstall {
            let row = command.row
            add("ask-\(command.name)", "/\(command.name)", command.detail) {
                app.spot = Spot(place: .ask)
                app.openMainWindow()
                Task { await app.ask.run(row) }
            }
        }
        for index in out.indices { out[index].keywords = keywords[out[index].id] ?? "" }
        return out
    }

    /// What people type instead of a page's name. Searched, never shown; every word of the query must land somewhere.
    static let keywords: [String: String] = [
        "go-clean": "junk cache caches free up space disk full storage slow clean up",
        "go-apps": "delete app remove app programs software uninstall applications",
        "go-toolkit": "tools extras keep awake screen wipe desktop icons utilities eject usb internet speed test wifi network",
        "go-storage": "disk full storage big files large folders what takes space",
        "go-speedUp": "slow speed up fast maintenance fix problems repair",
        "go-activity": "battery memory ram cpu health temperature performance",
        "go-startup": "login items open at login boot background launch agents",
        "history": "undo restore put back trash moved",
        "undo-last": "restore put back undo trash",
        "uninstall-app": "delete app remove app get rid of",
        "install-app": "download get new app homebrew brew",
        "scan": "check find junk",
        "tab-updates": "update upgrade outdated new version",
        "tab-leftovers": "deleted apps remains orphans left behind",
        "tab-duplicates": "copies same files twice",
        "tab-systemData": "system data other storage purgeable",
        "tab-developer": "node_modules xcode build caches projects",
    ]

    /// Things on the Mac that match what is typed, under the places and commands: apps by name, what Clean found by
    /// name or folder, Homebrew's apps once Install has read them. Each opens its page on it; nothing is removed or
    /// installed from here. Only what is already loaded is searched, so typing stays instant.
    @MainActor static func found(_ app: AppModel, matching needle: String) -> [PaletteEntry] {
        guard needle.count >= 2 else { return [] }
        var out: [PaletteEntry] = []
        if app.uninstall.loaded {
            let apps = app.uninstall.apps.filter { Search.hit(needle, $0.name) }.sorted { $0.bytes > $1.bytes }.prefix(4)
            out += apps.map { installed in
                PaletteEntry(
                    id: "found-app-\(installed.path)", title: installed.name, hint: installed.bytes.bytesText, group: "Apps",
                    file: installed.path, action: { app.paletteUninstall(installed) })
            }
        }
        if app.clean.report != nil {
            for filter in [DetailsFilter.clean, .review] {
                // The same match the list's search makes, so the count here is the count there.
                let items = CleanModel.matching(app.clean.shownItems(filter), needle)
                guard !items.isEmpty else { continue }
                let bytes = items.reduce(UInt64(0)) { $0 + $1.bytes }
                let title = items.count == 1 ? items[0].name : "\(items.count) items matching “\(needle)”"
                out.append(
                    PaletteEntry(
                        id: "found-clean-\(filter.rawValue)", title: title, hint: "\(filter.title) · \(bytes.bytesText)",
                        group: "Clean found", icon: filter == .clean ? "checkmark.circle" : "questionmark.circle",
                        action: {
                            app.clean.listSearch = needle
                            app.clean.resultsPill = ResultsPill(filter: filter)
                            app.go(.clean, route: [.list(filter)])
                            app.openMainWindow()
                        }))
            }
        }
        if app.store.loaded, needle.count >= 3 {
            out += installEntries(app, matching: needle).prefix(3).map { row in
                var entry = row
                entry.id = "found-" + row.id
                entry.group = "Homebrew"
                return entry
            }
        }
        return out
    }

    /// Every app Uninstall lists, biggest first, each opening Uninstall on itself.
    @MainActor static func uninstallEntries(_ app: AppModel, matching needle: String = "") -> [PaletteEntry] {
        if !app.uninstall.loaded { Task { await app.uninstall.load() } }
        let apps = app.uninstall.apps.filter { needle.isEmpty || $0.name.lowercased().contains(needle) }
        return apps.sorted { $0.bytes > $1.bytes }.map { installed in
            PaletteEntry(
                id: "uninstall-\(installed.path)", title: installed.name, hint: installed.bytes.bytesText, file: installed.path,
                action: { app.paletteUninstall(installed) })
        }
    }

    /// Homebrew's apps, as Install's own search ranks them; our picks before anything is typed. Return opens the app's
    /// page, where Get is: the bar never installs.
    @MainActor static func installEntries(_ app: AppModel, matching needle: String = "") -> [PaletteEntry] {
        let store = app.store
        if !store.loaded { Task { await store.load() } }
        let rows = needle.isEmpty ? store.picks : store.matches(needle)
        return rows.prefix(40).map { row in
            PaletteEntry(
                id: "install-\(row.token)", title: row.name, hint: row.installed ? "Installed" : row.price,
                icon: "shippingbox", file: row.path ?? "", token: row.token,
                action: {
                    app.go(.install, route: [.store(.app(row.token))])
                    app.openMainWindow()
                })
        }
    }

    /// Clean's lists and pages, with what each holds once a scan has run. Each opens its page; cleaning itself stays
    /// on Clean's button.
    @MainActor static func cleanEntries(_ app: AppModel, matching needle: String = "") -> [PaletteEntry] {
        let clean = app.clean
        var out: [PaletteEntry] = []
        func add(_ id: String, _ title: String, _ hint: String, _ icon: String, _ route: [Route]) {
            out.append(
                PaletteEntry(
                    id: "clean-\(id)", title: title, hint: hint, icon: icon,
                    action: {
                        app.go(.clean, route: route)
                        app.openMainWindow()
                    }))
        }
        let ready = clean.chosenBytes
        add("scan", clean.report == nil ? "Scan this Mac" : "Scan again", "", "magnifyingglass", [])
        add("ready", DetailsFilter.clean.title, ready > 0 ? ready.bytesText : "", "checkmark.circle", [.list(.clean)])
        add("review", DetailsFilter.review.title, "", "questionmark.circle", [.list(.review)])
        add("kept", DetailsFilter.kept.title, "", "lock", [.list(.kept)])
        if app.showsAITools { add("ai", "AI Tools", "", "brain", [.page(.ai)]) }
        add("orphans", "Leftovers of deleted apps", "", "puzzlepiece", [.page(.orphans)])
        add("fresh", "What a fresh Mac wouldn’t have", "", "laptopcomputer", [.page(.fresh)])
        add("history", "History", "", "clock.arrow.circlepath", [.page(.history)])
        // Scan runs only when it is the one picked: its action starts it.
        if let scan = out.firstIndex(where: { $0.id == "clean-scan" }) {
            let open = out[scan].action
            out[scan].action = {
                open()
                Task { await clean.scan() }
            }
        }
        // After a scan, what it found comes first and Scan Again last: Return opens the result, it does not rescan.
        if clean.report != nil { out.append(out.removeFirst()) }
        return needle.isEmpty ? out : PaletteSearch.rank(out, by: needle)
    }

    /// One symbol per row, as shadcn's menu has: the section's for a place, the verb's for a command.
    static func icon(_ id: String) -> String {
        let fixed: [String: String] = [
            "go-clean": "eraser", "go-apps": "square.grid.2x2", "go-speedUp": "bolt", "go-storage": "chart.pie",
            "go-activity": "waveform.path.ecg", "go-startup": "power", "go-toolkit": "wrench.and.screwdriver",
            "scan": "magnifyingglass", "maintenance": "wrench.and.screwdriver",
            "ask": "bubble.left", "history": "clock.arrow.circlepath", "ai": "brain", "checkmac": "checkmark.shield",
            "report": "envelope", "safety": "checkmark.shield",
            "settings": "gearshape", "updatesNow": "arrow.down.circle", "aboutApp": "info.circle",
            "awake": "cup.and.saucer", "wipe": "paintbrush", "icons": "menubar.dock.rectangle", "eject": "eject",
            "speed": "speedometer", "mascot": "face.smiling",
            "undo-last": "arrow.uturn.backward", "item-finder": "folder", "item-look": "eye", "item-why": "bubble.left",

        ]
        if let symbol = fixed[id] { return symbol }
        if id.hasPrefix("settings-") { return "gearshape" }
        if id.hasPrefix("ask-") { return "slash.circle" }
        return "arrow.turn.down.right"
    }
}

/// Command K over the window: the dim, the palette, and what unmatched words become (a question in Ask,
/// typed and waiting — sent only when the person sends it there).
struct CommandBarHost: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var text = ""

    var body: some View {
        if app.paletteOpen {
            ZStack {
                Look.paletteDim
                    .onTapGesture { close() }
                    .accessibilityHidden(true)
                    .transition(.opacity.animation(Motion.fade))
                VStack(spacing: 0) {
                    Palette(text: $text, entries: entries, onAsk: ask, onClose: close, opening: app.paletteOpening)
                        .transition(arrival)
                    Spacer()
                }
                .padding(.top, Look.paletteTop)
            }
            .onAppear { text = "" }
        }
    }

    /// What the field matches, plain words against title and hint. With nothing typed, the last thing used
    /// is first, so Command K, Return repeats it.
    private var entries: [PaletteEntry] {
        let all = PaletteEntries.make(app) { [openWindow] in openWindow(id: ProblemReportWindow.id) }
            .map { entry in
                var remembered = entry
                remembered.action = { [app, entry] in
                    if entry.kind == .place { app.paletteLastID = entry.id }
                    entry.action()
                }
                return remembered
            }
        let needle = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else {
            // The item under the pointer leads; then the last thing used.
            guard app.paletteItem == nil, let last = app.paletteLastID, let found = all.first(where: { $0.id == last })
            else { return all }
            var recent = found
            recent.group = "Recent"
            return [recent] + all.filter { $0.id != last }
        }
        return PaletteSearch.rank(all, by: needle) + PaletteEntries.found(app, matching: needle)
    }

    /// Fades in from a little smaller, anchored at its top edge; only the fade when the Mac asks for less motion.
    private var arrival: AnyTransition {
        still
            ? .opacity.animation(Motion.fade)
            : .opacity.combined(with: .scale(scale: Look.paletteArrivalScale, anchor: .top)).animation(Motion.quick)
    }

    private func ask(_ question: String) {
        app.ask.draft = question
        app.spot = Spot(place: .ask)
        app.openMainWindow()
        close()
    }

    private func close() {
        app.paletteOpen = false
        app.paletteItem = nil
        app.paletteOpening = nil
        text = ""
    }
}
