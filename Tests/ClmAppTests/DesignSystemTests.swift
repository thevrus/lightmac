import Foundation
import Testing

/// A redesign is an edit of Sources/ClmApp/Design only while no screen brings its own values. See docs/design.md.
@Test func screensTakeTheirLookFromTheDesignSystem() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ClmApp").standardized
    let own: [(String, String)] = [
        (#"\.font\(\.|Font\.system|\.system\(size:"#, "a font of its own: use Type"),
        (
            #"\bColor\((red|white|hue|nsColor|\.s)|\bColor\.(?!clear\b)\w|(foregroundStyle|fill|tint|background)\(\.(white|black|red|green|blue|orange|yellow|gray|primary|secondary)\b"#,
            "a color of its own: use Look"
        ),
        (#"cornerRadius(: | = )\d"#, "a corner of its own: use Look.control or Look.cardRadius"),
        (#"\.padding\((\.\w+, )?-?\d+\)|[sS]pacing: ([2-9]|\d\d)"#, "a space of its own: use Space"),
        (
            #"\.frame\((min|max|ideal)?([wW]idth|[hH]eight): \d|defaultSize\(width: \d|contentRect: NSRect\(x: 0, y: 0, width: \d|\.controlSize\("#,
            "a size of its own: use the part in Design that has it"
        ),
        (#"font\(Type\.small\)\.foregroundStyle\(Look\.muted\)"#, "the grey line by hand: use .detail()"),
        (#"font\(Type\.display\)"#, "a page’s large words by hand: use HeroTitle or Headline"),
        (#"font\(Type\.code\)\.textSelection"#, "words to copy by hand: use .code()"),
        (#"\.keyboardShortcut\(\.(defaultAction|return)"#, "a Return key of its own: PrimaryButton has it, RemoveButton must not"),
        (#"DisclosureGroup\("#, "a disclosure that opens only on its chevron: use Reveal"),
        (#"LinearGradient|RadialGradient|\.shadow\(|preferredColorScheme"#, "a surface of its own: add it to Design"),
        (#":.*\b(Primitive)?(Button|Toggle|Form|LabeledContent|GroupBox|ControlGroup)Style \{"#, "a style of its own: add it to Design"),
        (#"\.(formStyle|listStyle|toggleStyle|buttonStyle)\(\.(?!plain)"#, "a stock style: the parts in Design carry the look"),
    ]
    // A screen's own parts (`*Parts.swift`) lay out only: every size they use is a token.
    let parts = (#"(width|[hH]eight|size|cornerRadius|minimum|spacing|leading): [1-9]"#, "a size of its own: use a token in Design")
    let files = try FileManager.default.subpathsOfDirectory(atPath: app.path)
        .filter { $0.hasSuffix(".swift") && !$0.hasPrefix("Design/") }.map { app.appendingPathComponent($0) }
    #expect(files.count > 20, "the screens are where this test looks")
    for file in files {
        let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
        // Parts draw what Design has no part for, an app's header among them, so its large words are theirs.
        let rules = file.lastPathComponent.hasSuffix("Parts.swift") ? own.filter { !$0.1.contains("HeroTitle") } + [parts] : own
        for (n, line) in lines.enumerated() {
            for (pattern, why) in rules where line.range(of: pattern, options: .regularExpression) != nil {
                Issue.record("\(file.lastPathComponent):\(n + 1) has \(why)")
            }
        }
    }
}

/// Two looks are two parts with two names. A switch that changes a part's look doubles what a redesign has to think of.
@Test func designPartsHaveNoLookSwitches() throws {
    let design = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ClmApp/Design")
        .standardized
    // What is going on, or what is there: never how it looks.
    // overBar is what is there: the page's bar is up, so the toast stands above it.
    // trailingFolded is what is there: the window is small beside the panel, so the header folds.
    // flexible is the same fact inside the search field: it stands in a folded header or it does not.
    // undoKey and trashKey are keys, not looks: Command Z on a page's Undo, Command Delete on a list's move.
    // takesKeys is a key too: the header field takes the keys on appearing, where a page walks with arrows.
    let states: Set = [
        "busy", "allSelected", "writing", "stops", "canSend", "shown", "isChosen", "tick", "icon", "hidesSidebar", "atEnd", "isFolder",
        "dark", "high", "lands", "undoKey", "trashKey", "overBar", "pushed", "pressed", "enabled", "primaryEnabled", "primaryBusy", "on",
        "trailingFolded", "flexible", "centred", "takesKeys",
    ]
    let files = try FileManager.default.contentsOfDirectory(at: design, includingPropertiesForKeys: nil).filter {
        $0.pathExtension == "swift" && $0.lastPathComponent != "Gallery.swift"
    }
    #expect(files.count > 5)
    for file in files {
        for (n, line) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").enumerated() {
            guard
                let match = line.firstMatch(
                    of: /^    (?:(?:public|private|fileprivate|internal) )?(?:var|let) (\w+)(: Bool\b(?! \{)| = (true|false)\b)/),
                !states.contains(String(match.1))
            else {
                continue
            }
            Issue.record(
                "\(file.lastPathComponent):\(n + 1) has a switch, \(match.1): make a second part, or read the place from the environment")
        }
    }
}

/// macOS gives an alert's first button to Return, and no question about a removal may have that: those are a
/// `ConfirmSheet`. A new alert with more than an OK is either one of these, which remove no file, or a sheet.
@Test func noAlertAsksAboutARemoval() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ClmApp").standardized
    let harmless: [String: Int] = [
        "OptimizeView.swift": 1,  // restart Finder or rebuild Spotlight; a backup delete is a ConfirmSheet
        "ActivityView.swift": 2,  // quit or force quit an app, each asked
        "StartupView.swift": 1,  // start or stop a Homebrew service, at the end of its list
        "UpdatesView.swift": 1,  // quit an app to update it
    ]
    var asks: [String: Int] = [:]
    for file in try FileManager.default.subpathsOfDirectory(atPath: app.path) where file.hasSuffix(".swift") {
        let text = try String(contentsOf: app.appendingPathComponent(file), encoding: .utf8)
        for part in text.split(separator: #/\.(alert|confirmationDialog)\(/#).dropFirst() {
            // What the call says up to its message: an OK alone asks nothing.
            let buttons = String(part).components(separatedBy: "message:")[0].replacingOccurrences(of: "Button(\"OK\")", with: "")
                .replacingOccurrences(of: "Button(L10n.t(\"OK\"))", with: "")
            if buttons.contains("Button(") { asks[file, default: 0] += 1 }
        }
    }
    #expect(asks == harmless)
}

/// Every button shows its words, not only a symbol. Apple's own bare symbols are the exceptions: the window's
/// buttons, the sidebar toggle, Back and Forward, a search field's Clear and a sheet's close. See docs/design.md.
@Test func everyButtonShowsItsWords() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ClmApp").standardized
    // Where a symbol alone is allowed, by file and the button's words: the search field's clear
    // circle, and Settings' Back and Forward (their words are a variable, so "?"). Both keep their words
    // for VoiceOver and their help text; to the eye they are circles. The header row's refresh is its
    // symbol only too (spec section 2.2, Leading 2): its words are a title variable, so the scan
    // reads "?" there; the help and the accessibility label carry them. The folded search field's
    // icon is the same exception in a small window: its words are its prompt, in its help.
    let bare: Set<String> = [
        "Design/Shell.swift Clear search", "Design/SettingsShell.swift ?",
        "Design/Controls.swift ?", "Design/PlayButton.swift Play the sound",
        "Design/Shell.swift Search",
    ]
    var found = 0
    for file in try FileManager.default.subpathsOfDirectory(atPath: app.path) where file.hasSuffix(".swift") {
        let text = try String(contentsOf: app.appendingPathComponent(file), encoding: .utf8)
        let lines = text.components(separatedBy: "\n")
        for (n, line) in lines.enumerated() where line.contains("labelStyle(.iconOnly)") {
            found += 1
            let near = lines[max(0, n - 2)...n].joined()
            let words = near.firstMatch(of: /(Button|Menu)\((?:L10n\.t\()?\"([^"]+)"/).map { String($0.2) } ?? "?"
            if !bare.contains("\(file) \(words)") {
                Issue.record("\(file):\(n + 1) shows only a symbol for \(words): use .titleAndIcon")
            }
        }
        for match in text.matches(of: /label:\s*\{\s*Image\((?:(?!Text\(|Label\()[\s\S])*?\n\s*\}/) {
            let n = text[..<match.range.lowerBound].components(separatedBy: "\n").count
            Issue.record("\(file):\(n) has a label that is only a picture: give it its words")
        }
        if file != "Design/Shell.swift", text.contains("ToolbarItem") {
            Issue.record("\(file) puts its own items in the toolbar: use .page(title) { actions }, which shows their words")
        }
    }
    #expect(found == bare.count, "each exception is still there")
}

/// The app moves one way, and a redesign retimes it in one file: every animation names a `Motion` token from
/// Design/Motion.swift. A curve, a spring or a duration written anywhere else fails here. See docs/design.md.
@Test func everyMotionIsAToken() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ClmApp").standardized
    let own: [(String, String)] = [
        (#"\.animation\((?!nil\b|Motion\.|still \? )"#, "an animation of its own: use .moves(with:) or a Motion token"),
        (#"withAnimation\s*(\{|\((?!nil\b|Motion\.|still \? ))"#, "an animation of its own: use a Motion token"),
        (
            #"\bAnimation\.\w|\.(easeIn|easeOut|easeInOut|linear|spring|bouncy|snappy|smooth|interactiveSpring|interpolatingSpring|timingCurve)\("#,
            "a curve of its own: use a Motion token"
        ),
        (#"duration: *\.?\d"#, "a duration of its own: use a Motion token"),
        // A number that rolls on every reading is drawn half-rolled and blurred: it rolls only when a result lands.
        (#"contentTransition\(\.numericText"#, "a number that always rolls: roll it only when a result lands"),
    ]
    // The patterns still catch what they are for.
    for bad in [
        ".animation(.easeInOut(duration: 0.3), value: x)", "withAnimation { x = 1 }", "withAnimation(.spring) {}",
        ".contentTransition(.numericText())",
    ] {
        #expect(own.contains { bad.range(of: $0.0, options: .regularExpression) != nil }, "\(bad) is caught")
    }
    var read = 0
    for file in try FileManager.default.subpathsOfDirectory(atPath: app.path)
    where file.hasSuffix(".swift") && file != "Design/Motion.swift" {
        read += 1
        let lines = try String(contentsOf: app.appendingPathComponent(file), encoding: .utf8).components(separatedBy: "\n")
        for (n, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
            for (pattern, why) in own where line.range(of: pattern, options: .regularExpression) != nil {
                Issue.record("\(file):\(n + 1) has \(why)")
            }
        }
    }
    #expect(read > 20, "the screens are where this test looks")
}

/// Select All and Deselect All are one part with one place: `SelectAllButton` in a list's `ListHeader`. A screen that
/// writes its own looks different from the next page's.
@Test func selectAllIsOneSharedPart() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ClmApp").standardized
    // Uninstall's bottom bar still has its own "Deselect All"; it is moved with the rest of that page.
    let notYet: Set = ["UninstallView.swift"]
    for file in try FileManager.default.subpathsOfDirectory(atPath: app.path) where file.hasSuffix(".swift") && !file.hasPrefix("Design/") {
        guard !notYet.contains(file) else { continue }
        let text = try String(contentsOf: app.appendingPathComponent(file), encoding: .utf8)
        for (n, line) in text.components(separatedBy: "\n").enumerated()
        where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//")
            && (line.contains("\"Select All\"") || line.contains("\"Deselect All\""))
        {
            Issue.record("\(file):\(n + 1) has its own Select All: use SelectAllButton in a ListHeader")
        }
    }
}

/// Choosing one value of a few is a `Choice` row or a `Dropdown`, both in Design: one look for every dropdown, so a new look
/// is one edit. A screen's own picker, any `Menu` that is not an action menu, a pop-up button or chevrons drawn by hand is not.
@Test func everyDropdownIsTheDesignOne() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ClmApp").standardized
    // Menus that pick an action, never a value, by file and by title (or by the view a `Menu {` is in).
    let actions: Set = ["ActivityView.swift AppRow", "MenuBarView.swift TopAppRow"]
    // The patterns still catch what they are for.
    let bad = [
        #"Menu { Button("By Name") { sort = .name } } label: { Text("By Name") }.menuStyle(.button).buttonStyle(.plain)"#,
        #"Menu("Sort By", systemImage: "arrow.up.arrow.down") { Picker("Sort By", selection: $sort) {}.pickerStyle(.inline) }"#,
        #"Picker("Sort By", selection: $sort) { Text("Name").tag(1) }.pickerStyle(.inline)"#,
        #"Picker("Sort By", selection: $sort) { Text("Name").tag(1) }"#,
        #"Menu { Text("A") } label: { Text("A") }.menuStyle(.borderlessButton)"#,
        "let control = NSPopUpButton(frame: .zero, pullsDown: false)",
        #"Image(systemName: "chevron.up.chevron.down")"#,
    ]
    for snippet in bad {
        #expect(!dropdownsByHand(in: snippet, file: "Sample.swift", actions: actions).isEmpty, "\(snippet) is caught")
    }
    for (good, file) in [
        (#"Picker("Mode", selection: $mode) { Text("A").tag(1) }.pickerStyle(.segmented)"#, "StoreView.swift"),
        (#"struct AppRow: View { var body: some View { Menu { Button("Copy") {} } } }"#, "ActivityView.swift"),
    ] {
        #expect(dropdownsByHand(in: good, file: file, actions: actions).isEmpty, "\(good) is let be")
    }
    var looked = 0
    var menus: Set<String> = []
    for file in try FileManager.default.subpathsOfDirectory(atPath: app.path) where file.hasSuffix(".swift") && !file.hasPrefix("Design/") {
        looked += 1
        let text = try String(contentsOf: app.appendingPathComponent(file), encoding: .utf8)
        for (line, why) in dropdownsByHand(in: text, file: file, actions: actions) { Issue.record("\(file):\(line) \(why)") }
        menus.formUnion(text.matches(of: /\bMenu\s*[{(]/).map { "\(file) \(menuName(in: text, at: $0.range))" })
    }
    #expect(looked > 20, "the screens are where this test looks")
    #expect(actions.isSubset(of: menus), "each action menu on the list is still there")
}

/// What `everyDropdownIsTheDesignOne` finds in one file: the line and why.
private func dropdownsByHand(in text: String, file: String, actions: Set<String>) -> [(Int, String)] {
    func line(_ index: String.Index) -> Int { text[..<index].components(separatedBy: "\n").count }
    var found: [(Int, String)] = []
    // A picker of a screen's own is a menu unless the next lines make it buttons side by side or radio buttons.
    for match in text.matches(of: /\bPicker\(/) {
        let after = text[match.range.lowerBound...].prefix(600)
        if after.firstMatch(of: /\.pickerStyle\(\.(segmented|radioGroup|palette)\)/) == nil {
            found.append((line(match.range.lowerBound), "has a picker of its own: use Choice or Dropdown"))
        }
    }
    for match in text.matches(of: /\bMenu\s*[{(]/) where !actions.contains("\(file) \(menuName(in: text, at: match.range))") {
        found.append((line(match.range.lowerBound), "has a menu that is not an action menu: use Choice or Dropdown"))
    }
    for match in text.matches(
        of: /\.pickerStyle\(\.(menu|inline|automatic)\)|NSPopUpButton|"chevron\.up\.chevron\.down"|\.menuStyle\(\.borderlessButton\)/)
    {
        found.append((line(match.range.lowerBound), "has a dropdown made by hand: use Choice or Dropdown"))
    }
    return found
}

/// A `Menu("title"` by its title; a `Menu {` by the view it is in.
private func menuName(in text: String, at range: Range<String.Index>) -> String {
    if let title = text[range.lowerBound...].prefixMatch(of: /Menu\s*\(\s*"([^"]+)"/) { return String(title.1) }
    return text[..<range.lowerBound].matches(of: /\bstruct\s+(\w+)/).last.map { String($0.1) } ?? "?"
}

/// One type scale: every heading, body and caption comes from `Type`. No size or weight of a screen's own.
@Test func everyTextStyleComesFromTheTypeScale() throws {
    // The pattern still catches what it is for.
    for bad in [
        "Text(a).font(.title2)", "Text(a).font(Font.headline)", "Text(a).fontWeight(.semibold)", "Text(a).bold()",
        "Image(b).font(.system(size: 12))", "Image(b).font(Type.body.weight(.semibold))",
    ] {
        #expect(hasOwnTextStyle(bad), "\(bad) is caught")
    }
    for good in ["Text(a).font(Type.heading)", "Image(b).font(Type.menuCheck)", "Text(a).detail()"] {
        #expect(!hasOwnTextStyle(good), "\(good) is let be")
    }
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ClmApp").standardized
    var found: [String] = []
    var looked = 0
    for file in try FileManager.default.subpathsOfDirectory(atPath: app.path)
    where file.hasSuffix(".swift") && file != "Design/Tokens.swift" {
        looked += 1
        let text = try String(contentsOf: app.appendingPathComponent(file), encoding: .utf8)
        for (n, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() where hasOwnTextStyle(String(line)) {
            found.append("\(file):\(n + 1)")
        }
    }
    #expect(looked > 50, "the screens were read")
    #expect(found.isEmpty, "\(found)")
}

/// A size, weight or text style set on a screen instead of taken from `Type`.
private func hasOwnTextStyle(_ line: String) -> Bool {
    ["fontWeight(", ".system(size", ".bold()", ".font(.", ".font(Font.", ".weight("].contains { line.contains($0) }
}

/// A button's look belongs to its place, and every place has one look in Design/Controls.swift: a row's capsule, the
/// page's one button, an inline link, macOS's own in the toolbar, the bottom bar and sheets. A screen that sets a button's
/// style, size, tint, shape or font makes a second look for the same place. See docs/design.md.
@Test func everyButtonTakesItsLookFromItsPlace() throws {
    // The patterns still catch what they are for.
    for bad in [
        #"Button("Open") { open() }.buttonStyle(.plain)"#, #"Button("Get") {}.buttonStyle(.bordered)"#,
        ".buttonStyle(RowActionStyle())", #"Button("Undo", action: undo).controlSize(.small)"#, ".tint(Look.accent)",
        ".buttonBorderShape(.capsule)", #"Button("Update all") { go() }.font(Type.heading)"#,
    ] {
        #expect(hasOwnButtonLook(bad), "\(bad) is caught")
    }
    for good in [#"Button("Open") { open() }"#, ".rowActions()", ".inlineLink()", #"Text("Open").font(Type.small)"#, ".bare()"] {
        #expect(!hasOwnButtonLook(good), "\(good) is let be")
    }
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ClmApp").standardized
    var looked = 0
    // A screen's own parts (`*Parts.swift`) are where its cells and cards get their one look, as Design's parts do.
    for file in try FileManager.default.subpathsOfDirectory(atPath: app.path)
    where file.hasSuffix(".swift") && !file.hasPrefix("Design/") && !file.hasSuffix("Parts.swift") {
        looked += 1
        let lines = try String(contentsOf: app.appendingPathComponent(file), encoding: .utf8).components(separatedBy: "\n")
        for (n, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") && hasOwnButtonLook(line) {
            Issue.record("\(file):\(n + 1) sets a button’s look of its own: use the place’s part in Design/Controls.swift")
        }
    }
    #expect(looked > 20, "the screens are where this test looks")
}

/// A style, size, tint, shape or font given to a button on a screen.
private func hasOwnButtonLook(_ line: String) -> Bool {
    line.range(of: #"\.(buttonStyle|controlSize|tint|buttonBorderShape)\(|\bButton\b.*\.font\("#, options: .regularExpression) != nil
}

/// One header over a group of rows, ranked under the rows' own titles (owner, 2026-12-16): `SectionHeader`, small semibold and muted. No second header part, and none of it white or at heading size, or a
/// header competes with the row titles under it again.
@Test func sectionHeadersSitUnderRowTitles() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ClmApp").standardized
    let controls = try String(contentsOf: app.appendingPathComponent("Design/Controls.swift"), encoding: .utf8)
    let start = try #require(controls.range(of: "struct SectionHeader<"))
    let end = try #require(controls.range(of: "\n}\n", range: start.upperBound..<controls.endIndex))
    let header = String(controls[start.lowerBound..<end.upperBound])
    #expect(header.contains("Text(title).font(Type.section).foregroundStyle(Look.warmMuted)"), "the title is small, semibold, muted")
    for loud in ["Type.heading", "Type.display", "Type.hero", "Look.warmInk", "Look.ink", "Look.warmPrimary"] {
        #expect(!header.contains(loud), "a section header never uses \(loud): it would compete with the rows' titles")
    }

    let files = try FileManager.default.subpathsOfDirectory(atPath: app.path).filter { $0.hasSuffix(".swift") }
    for file in files {
        let text = try String(contentsOf: app.appendingPathComponent(file), encoding: .utf8)
        for old in ["struct ListHeader", "struct ListHead<", "struct CleanListHead", "static let shelf ="] {
            #expect(!text.contains(old), "\(file) brings back a second section header (\(old)): use SectionHeader")
        }
    }
}

@Test func theMascotLivesOnTheHeroesOnly() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/ClmApp").standardized
    // The gallery shows every mood for review, in debug builds only. Clean and the icon keep it (owner, 2026-12-24);
    // the Analyze hero is being taken off separately.
    let homes: Set<String> = [
        "Design/Mascot.swift", "Design/Gallery.swift", "Design/CleanHero.swift", "AnalyzeView.swift",
    ]
    let files = try FileManager.default.subpathsOfDirectory(atPath: app.path).filter { $0.hasSuffix(".swift") }
    for file in files where !homes.contains(file) {
        let text = try String(contentsOf: app.appendingPathComponent(file), encoding: .utf8)
        for part in ["MascotView(", "MascotFigure("] {
            #expect(
                !text.contains(part),
                "\(file) draws the mascot (\(part)): it lives on Clean and the Analyze hero only"
            )
        }
    }
}
