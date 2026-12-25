import AppKit
import SwiftUI

/// One row of the command bar: plain words. What pressing it does lives in `CommandBar.swift`, never here:
/// the bar only opens pages, places and questions, so this part knows no action but the three it is given.
/// Best match first: a title that starts with the whole query wins; otherwise every word must land,
/// at the start of a title word (3), inside the title (2) or in the hint (1). Equal scores keep their order.
/// Ported from MarkLayer's `search.ts` (same author, Apache-2.0, see NOTICE).
enum PaletteSearch {
    static func score(_ query: String, title: String, hint: String, keywords: String = "") -> Int {
        let fold = { (text: String) in text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'") }
        let needle = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !needle.isEmpty else { return 1 }
        let name = fold(title)
        if name.hasPrefix(needle) { return 100 }
        let words = name.split { !$0.isLetter && !$0.isNumber }
        // Plain words people say for a place ("disk full", "delete app") count as the hint does.
        let rest = fold(hint + " " + keywords)
        var total = 0
        for token in needle.split(separator: " ") {
            let points =
                words.contains { $0.hasPrefix(token) } ? 3 : name.contains(token) ? 2 : rest.contains(token) ? 1 : 0
            if points == 0 { return 0 }
            total += points
        }
        return total
    }

    /// The matches, best first, under one heading that counts them: a ranking split by groups would not read.
    static func rank(_ entries: [PaletteEntry], by query: String) -> [PaletteEntry] {
        typealias Scored = (entry: PaletteEntry, order: Int, score: Int)
        var scored: [Scored] = []
        for (order, entry) in entries.enumerated() {
            let points = score(query, title: entry.title, hint: entry.hint, keywords: entry.keywords)
            if points > 0 { scored.append((entry, order, points)) }
        }
        let ranked = scored.sorted { (a: Scored, b: Scored) -> Bool in
            a.score != b.score ? a.score > b.score : a.order < b.order
        }
        let heading = ranked.count == 1 ? "1 result" : "\(ranked.count) results"
        return ranked.map {
            var entry = $0.entry
            entry.group = heading
            return entry
        }
    }
}

struct PaletteEntry: Identifiable {
    var id: String
    var title: String
    var hint = ""
    /// The heading it sits under, as shadcn's command menu groups its items: a section, Commands, Settings.
    var group = ""
    /// An SF Symbol before the words.
    var icon = ""
    /// A file whose Finder icon stands before the words instead of the symbol: an app's.
    var file = ""
    /// A Homebrew app's name, so its shipped icon stands before the words: Install an App's rows.
    var token = ""
    /// A place or command, which Command K, Return repeats next time; or a row for one file, which is not a place to
    /// come back to.
    enum Kind { case place, item }
    var kind = Kind.place
    /// Other words for it, searched but never shown: what a person might type instead of its name.
    var keywords = ""
    /// Words for the field while this entry's list is open: "Search apps to uninstall".
    var prompt = ""
    /// A list of its own (Raycast's arguments): Tab or Return opens it in the bar instead of running `action`.
    /// It is handed what is typed and answers with its matches, so a long list (Homebrew's) searches its own way.
    var children: ((String) -> [PaletteEntry])?
    var action: () -> Void = {}

    /// What the row shows on its right: a shortcut or a state, never the heading it already sits under.
    var trailing: String { hint == group || hint == "Section" ? "" : hint }
}

/// Raycast's shape: a field over the window and the places that match what is typed in it. Type a few letters,
/// Return. Text that matches nothing is a question: Return hands it to Ask (`onAsk`).
struct Palette: View {
    @Binding var text: String
    var entries: [PaletteEntry]
    var onAsk: (String) -> Void
    var onClose: () -> Void
    /// An entry whose list opens with the bar: Uninstall an App straight from the menu or a shortcut.
    var opening: String?
    @FocusState private var field: Bool
    @State private var picked = 0
    /// The entry whose own list is open, its title in a chip before the field. Delete on an empty field closes it.
    @State private var scope: PaletteEntry?
    @State private var listHeight = Look.paletteListHeight
    /// Held ⌥ swaps the first nine rows' hints for the digit that opens each one.
    @State private var optionDown = false
    @State private var keys: Any?

    /// What the bar lists: the places and commands, or the open entry's list matched against the field.
    private var shown: [PaletteEntry] {
        guard let scope, let children = scope.children else { return entries }
        let needle = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return children(needle)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.pair) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Look.muted)
                    .accessibilityHidden(true)
                if let scope {
                    Text(scope.title)
                        .font(Type.subNav)
                        .foregroundStyle(Look.warmPrimary)
                        .padding(.horizontal, Space.pair)
                        .frame(height: Look.keyCapHeight + Space.line)
                        .background(Look.paletteSelection, in: Capsule())
                }
                TextField(scope?.prompt ?? "Search places and commands", text: $text)
                    .font(Type.paletteField)
                    .textFieldStyle(.plain)
                    .focused($field)
                    .onSubmit { submit() }
                    .onKeyPress(.tab, phases: .down) { _ in openPicked() ? .handled : .ignored }
                    .onKeyPress(.delete, phases: .down) { _ in
                        guard scope != nil, text.isEmpty else { return .ignored }
                        leaveScope()
                        return .handled
                    }
                    .accessibilityLabel("Search places and commands")
                KeyCap(keys: "⌘K")
            }
            .padding(Space.item)
            Rectangle().fill(Look.paletteDivider).frame(height: Look.paletteRule).accessibilityHidden(true)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    let list = shown
                    ForEach(Array(list.enumerated()), id: \.element.id) { index, entry in
                        if index == 0 || list[index - 1].group != entry.group, !entry.group.isEmpty {
                            Text(entry.group)
                                .font(Type.subNav)
                                .foregroundStyle(Look.warmMuted)
                                .padding(.horizontal, Space.pair)
                                .padding(.top, index == 0 ? Space.line : Space.pair)
                                .padding(.bottom, Space.line)
                                .accessibilityAddTraits(.isHeader)
                        }
                        row(entry, selected: index == picked, jump: optionDown && index < 9 ? index + 1 : nil) { pick(entry) }
                            .onHover { inside in if inside { picked = index } }
                    }
                    if list.isEmpty, !text.isEmpty, scope == nil {
                        rowAsk
                    }
                }
                .padding(Space.line)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    listHeight = $0
                }
            }
            .scrollIndicators(.hidden)
            .frame(height: min(listHeight, Look.paletteListHeight))
        }
        .frame(width: Look.paletteWidth)
        .paletteGlass(radius: Look.cardRadius)
        .defaultFocus($field, true)
        .onAppear {
            field = true
            // The field takes the keys the moment the bar is on screen: set again once the view is in the window,
            // since a focus set while it is still being inserted can be dropped.
            Task { @MainActor in field = true }
            keys = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
                quickKey(event) ? nil : event
            }
            if let opening, let entry = entries.first(where: { $0.id == opening }), entry.children != nil { enter(entry) }
        }
        .onChange(of: text) { picked = 0 }
        .onKeyPress(.downArrow, phases: .down) { _ in
            move(1); return .handled
        }
        .onKeyPress(.upArrow, phases: .down) { _ in
            move(-1); return .handled
        }
        .onDisappear {
            if let keys { NSEvent.removeMonitor(keys) }
            keys = nil
        }
        .onExitCommand { scope == nil ? onClose() : leaveScope() }
    }

    /// ⌥ shows the digits, ⌥1 to ⌥9 opens that row. ⌥, not ⌘: ⌘1 to ⌘9 already go to the app's pages.
    private func quickKey(_ event: NSEvent) -> Bool {
        let option = event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .option
        optionDown = option
        guard event.type == .keyDown, option, let digit = event.charactersIgnoringModifiers.flatMap(Int.init),
            (1...9).contains(digit)
        else { return false }
        let list = shown
        guard list.indices.contains(digit - 1) else { return true }
        optionDown = false
        pick(list[digit - 1])
        return true
    }

    private func row(_ entry: PaletteEntry, selected: Bool, jump: Int? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.pair) {
                if !entry.file.isEmpty || !entry.token.isEmpty {
                    ItemIcon(
                        path: entry.file.isEmpty ? nil : entry.file, token: entry.token.isEmpty ? nil : entry.token,
                        name: entry.title, size: Look.paletteIconWidth)
                } else if !entry.icon.isEmpty {
                    Image(systemName: entry.icon)
                        .font(Type.small)
                        .foregroundStyle(Look.warmMuted)
                        .frame(width: Look.paletteIconWidth)
                        .accessibilityHidden(true)
                }
                Text(entry.title).font(Type.body).foregroundStyle(Look.warmPrimary)
                Spacer(minLength: Space.item)
                if let jump {
                    KeyCap(keys: "⌥\(jump)")
                } else if entry.children != nil {
                    KeyCap(keys: "⇥")
                } else if entry.trailing.contains("⌘") {
                    KeyCap(keys: entry.trailing)
                } else if !entry.trailing.isEmpty {
                    Text(entry.trailing).detail().monospacedDigit().lineLimit(1)
                }
            }
            .padding(.horizontal, Space.pair)
            .frame(height: Look.paletteRowHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if selected {
                    let shape = RoundedRectangle(cornerRadius: Look.rowRadius, style: .continuous)
                    shape.fill(Look.paletteSelection).overlay { shape.strokeBorder(Look.paletteSelectionEdge, lineWidth: 1) }
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: Look.rowRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var rowAsk: some View {
        row(PaletteEntry(id: "ask", title: "Ask \(text)", hint: "↩", icon: "bubble.left"), selected: true) { onAsk(text) }
    }

    private func move(_ step: Int) {
        let list = shown
        guard !list.isEmpty else { return }
        picked = min(max(0, picked + step), list.count - 1)
    }

    private func submit() {
        let list = shown
        if list.indices.contains(picked) {
            pick(list[picked])
        } else if !text.isEmpty, scope == nil {
            onAsk(text)
        }
    }

    private func pick(_ entry: PaletteEntry) {
        if entry.children != nil {
            enter(entry)
            return
        }
        entry.action()
        onClose()
    }

    /// Tab on an entry with a list of its own opens that list; anywhere else Tab does nothing.
    private func openPicked() -> Bool {
        let list = shown
        guard scope == nil, list.indices.contains(picked), list[picked].children != nil else { return true }
        enter(list[picked])
        return true
    }

    private func enter(_ entry: PaletteEntry) {
        scope = entry
        text = ""
        picked = 0
    }

    private func leaveScope() {
        scope = nil
        text = ""
        picked = 0
    }
}
