#if DEBUG
    import CleanKit
    import SwiftUI

    /// Every token and shared part on one page, with sample words. `CLM_DEMO=gallery swift run ClmApp` opens it:
    /// change a file of this folder, look here, and the whole app follows.
    struct Gallery: View {
        @State private var on = true
        @State private var open = true
        @State private var pick = 5
        @State private var look = "System"
        @State private var words = ""
        @State private var paletteText = ""
        @FocusState private var typing: Bool

        var body: some View {
            Form {
                Section("Toasts") {
                    Toast("Checking each one again, then moving")
                        .frame(maxWidth: .infinity, alignment: .center)
                    SuccessToast(
                        notice: SuccessNotice(
                            text: "Moved 2.9 GB to the Trash",
                            undo: { @MainActor in }),
                        dismiss: {}
                    )
                    .frame(maxWidth: .infinity, alignment: .center)
                    SuccessToast(notice: SuccessNotice(text: "Updated Chrome"), dismiss: {})
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                Section("Page Tops") {
                    HeroRow {
                        HeroTitle("57.2 GB can go safely")
                        Text("What it is made of").foregroundStyle(Look.muted)
                    } action: {
                        PrimaryButton(title: "Clean") {}
                    }
                    IntroRow(title: "What an empty page is for", text: "What its button does.") { Button("Start") {} }
                }
                Section("Mascots") {
                    HStack(spacing: Space.section) {
                        ForEach([MascotMood.idle, .working, .cleaning, .happy, .sleepy], id: \.self) { mood in
                            VStack(spacing: Space.pair) {
                                MascotFigure(kind: .circle, params: MascotParams.of(mood), time: 2.2, motion: .still)
                                    .frame(width: 72, height: 72)
                                Text("\(mood)").font(Type.small)
                            }
                        }
                    }
                    LabeledContent("The saved buddy") { Text("Command K’s Change Mascot cycles circle, star, drop, pill, flower") }
                }
                Section("Glass") {
                    HStack(spacing: Space.pair) {
                        Text("Clean").font(Type.navPill).padding(.horizontal, Space.group).padding(.vertical, Space.pair)
                        Text("Apps").font(Type.navPill).foregroundStyle(Look.muted)
                            .padding(.horizontal, Space.group).padding(.vertical, Space.pair)
                        Text("Ask").font(Type.navPill).foregroundStyle(Look.muted)
                            .padding(.horizontal, Space.group).padding(.vertical, Space.pair)
                    }
                    .padding(Space.line).glassCapsule()
                    Caution("Something to know first, on glass.")
                    LabeledContent("A row on the blurred window") { Text("6.3 GB") }
                }
                Section("Command Bar") {
                    Palette(
                        text: $paletteText,
                        entries: [
                            PaletteEntry(id: "clean", title: "Clean", hint: "Section"),
                            PaletteEntry(id: "scan", title: "Scan", hint: "Clean"),
                            PaletteEntry(id: "ask", title: "Ask", hint: "⌘6"),
                        ],
                        onAsk: { _ in }, onClose: {}
                    )
                }
                Section("Rows") {
                    SectionHeader(title: "A list") { SelectAllButton(allSelected: on) { on.toggle() } }
                    SortHeader($pick, of: [1, 5, 10], arrow: { $0 == 10 }) {
                        ["Name", "App Size", "Last Used"][$0 == 1 ? 0 : $0 == 5 ? 1 : 2]
                    }
                    LabeledContent("A row") { Text("6.3 GB") }
                    LabeledContent {
                        Button("Manage") {}
                    } label: {
                        Text("A row with a line under it")
                        Text("What it is, in a few words")
                    }
                    OpenRow(title: "Opens a page", value: "49.6 GB", icon: RowIcon("folder")) {}
                    LeaveRow(title: "Leaves the app", icon: RowIcon("hand.raised")) {}
                    LeaveActionRow(title: "Leaves the app to do something", doing: "Open Settings") {}
                    Fold(isOpen: $open) {
                        UnderNote(["Something to know about the row above.", "And something smaller."])
                        UnderFile(name: "npm cache", place: "~/.npm/_cacache", size: "6.3 GB", path: "/tmp") {
                            Tick(state: .on, label: "npm cache") {}
                        }
                    } label: {
                        LabeledContent("Has rows under it") { Text("1 item") }
                    } tick: {
                        Tick(state: .on, label: "Has rows under it") {}
                    } icon: {
                        AppPicture(icon: .terminal, size: FoldColumns.iconWidth)
                    }
                    Toggle("A switch", isOn: $on)
                    Choice("One of a few", selection: $pick, of: [1, 5, 10]) { "\($0) GB" }
                    Choice("With symbols", selection: $look, of: ["System", "Light", "Dark"]) {
                        $0
                    } symbol: {
                        ["System": "desktopcomputer", "Light": "sun.max", "Dark": "moon"][$0]
                    }
                    Caution("Something to know first.")
                    Waiting("Reading")
                }
                Section {
                    HStack(spacing: Space.pair) {
                        PrimaryButton(title: "Clean") {}
                        PrimaryButton(title: "Cleaning", busy: true) {}
                        QuietButton(title: "Undo") {}
                        PrimaryPillButton(title: "Uninstall 1") {}
                        Button("Plain") {}
                        Button("Off") {}.disabled(true)
                    }
                    HStack(spacing: Space.group) {
                        Tick(state: .on, label: "On") {}
                        Tick(state: .some, label: "Some") {}
                        Tick(state: .off, label: "Off") {}
                        Toggle("With words", isOn: $on).toggleStyle(.checkbox)
                    }
                } header: {
                    Text("Buttons and checkboxes")
                } footer: {
                    Footnote("A line under a card.")
                }
                Section("Steps") {
                    ForEach([StepMark.Step.waiting, .working, .done, .skipped, .failed], id: \.self) { step in
                        HStack(spacing: Space.item) {
                            StepMark(step: step)
                            Text("An app in a run")
                        }
                    }
                }
                Section("Apps") {
                    AppHeader(icon: icon, name: "An App", line: "At the top of its page") {
                        AppControls(price: "Free") { AppButton("Get", app: "An App") {} }
                    }
                    AppCell(icon: icon, name: "An App", line: "In a grid") {
                    } control: {
                        AppControls(price: "Paid") { AppButton("Get", app: "An App") {} }
                    }
                    AppCard(icon: icon, name: "An App", line: "One a shelf puts forward") {
                    } control: {
                        AppControls { AppButton("Open", app: "An App", weight: .quiet) {} }
                    }
                    LabeledContent {
                        Text("1.5 GB")
                    } label: {
                        AppTitle(icon: icon, name: "An App", line: "In a list")
                    }
                    LinkCell(id: "browsers", title: "A category") {}
                    FactRow {
                        Fact(title: "Version", value: "1.8.10")
                        Fact(title: "Needs", value: "macOS 14", note: "or later")
                    }
                    RowStack {
                        LabeledContent("A row", value: "Its value")
                        LeaveRow(title: "Website", value: "example.com") {}
                    }
                    FlatStack {
                        AppLine(
                            icon: icon, name: "An App",
                            bits: [.init(text: "1.2.4", tone: .accent, before: "1.2.3 \u{2192} "), .init(text: "Homebrew")]
                        ) {
                            Button("Update") {}
                        }
                    }
                }
                Section("Conversation") {
                    Bubble("What can I delete safely?")
                    WrittenText(shown: "Safe to clean: 57.2 GB in 6 items.", whole: "Safe to clean: 57.2 GB in 6 items.", writing: true)
                    Thinking("Looking through the last scan")
                    Starter(text: "A question to start with") {}
                    Composer(prompt: "Ask about your Mac", text: $words, focus: $typing, stops: false, canSend: true, send: {}, stop: {})
                    Composer(prompt: "Ask about your Mac", text: $words, focus: $typing, stops: true, canSend: false, send: {}, stop: {}) {
                        Button("New chat", systemImage: "square.and.pencil") {}
                    }
                    .commands(
                        AskCommand.all.map(\.row), chosen: 0, choose: { _ in }, run: { _ in }, close: {})
                }
                Section("Type") {
                    ForEach(Array(type.enumerated()), id: \.offset) { _, t in
                        LabeledContent(t.0) { Text("57.2 GB can go safely").font(t.1).foregroundStyle(Look.ink) }
                    }
                }
                Section("Color") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: Space.pair)], spacing: Space.item) {
                        ForEach(Array(colors.enumerated()), id: \.offset) { _, c in
                            VStack(alignment: .leading, spacing: Space.line) {
                                RoundedRectangle(cornerRadius: Look.control).fill(c.1).frame(height: 32)
                                    .overlay { RoundedRectangle(cornerRadius: Look.control).strokeBorder(Look.line) }
                                Text(c.0).detail()
                            }
                        }
                    }
                    HStack(spacing: Space.pair) {
                        ForEach([Tint.blue, .green, .orange, .purple, .red, .teal, .gray, .graphite], id: \.self) {
                            Tile(symbol: "star.fill", tint: $0)
                        }
                    }
                }
                Section("Charts") {
                    GaugeRow(symbol: "cpu", title: "A reading", note: "What is behind it", value: "60%") {
                        Trend(values: [0.2, 0.4, 0.3, 0.7, 0.5, 0.6], room: 12, top: 1, tone: Look.data)
                    }
                    GaugeRow(symbol: "internaldrive", title: "One to look at", note: "Almost full", value: "97%", tone: Look.bad) {
                        Meter(value: 0.97, tone: Look.bad)
                    }
                    StatCard(symbol: "memorychip", title: "A Card", badge: "A word", number: "72", unit: "%", note: "What is behind it") {
                        Trend(values: [0.6, 0.7, 0.72], room: 12, top: 1, tone: Look.data)
                    } more: {
                        UsageRow(icon: RowIcon("app"), title: "An app", value: "4.2 GB", share: 1)
                        UsageRow(icon: RowIcon("gearshape"), title: "A part of macOS", note: "Part of macOS", value: "1.1 GB", share: 0.26)
                    }
                    Modes("A view", selection: $pick, of: [1, 5]) { $0 == 1 ? "Basic" : "Detailed" }
                    HStack(spacing: Space.pair) {
                        MapTile(
                            name: "Library", value: "40 GB", tone: .tone(at: 0),
                            size: CGSize(width: 200, height: 80)
                        )
                        .frame(height: 80)
                        MapTile(name: "9 more", value: "9 GB", size: CGSize(width: 200, height: 80))
                            .frame(
                                height: 80)
                    }
                    StorageBar(
                        parts: [
                            .init(name: L10n.t("Can be removed"), bytes: 13_300_000_000, tone: Hue.blue),
                            .init(name: "Not selected", bytes: 4_000_000_000, tone: Hue.blue, chosen: false),
                            .init(name: "Needs your decision", bytes: 160_000_000_000, tone: Hue.amber),
                            .init(name: "Kept", bytes: 66_000_000_000, tone: Look.muted),
                            .init(name: nil, bytes: 506_000_000_000, tone: Look.faint),
                        ], free: 169_000_000_000, total: 926_000_000_000)
                }
            }
            .cards()
            .bottomBar {
                BarNote("2 of 3 selected")
                Spacer()
                RemoveButton(title: "Remove…") {}
            }
            .page("Design System") { RefreshButton {} }
        }

        private let icon = AppFace.generic
        private let type: [(String, Font)] = [
            ("display", Type.display), ("reading", Type.reading), ("heading", Type.heading), ("body", Type.body),
            ("small", Type.small),
            ("code", Type.code),
        ]
        private let colors: [(String, Color)] = [
            ("ink", Look.ink), ("muted", Look.muted), ("faint", Look.faint), ("block", Look.block), ("chip", Look.chip),
            ("press", Look.press), ("line", Look.line), ("edge", Look.edge), ("page", Look.page), ("chosen", Look.chosen),
            ("field", Look.field), ("glassEdge", Look.glassEdge),
            ("accent", Look.accent),
            ("primaryFill", Look.primaryFill), ("tickFill", Look.tickFill),
            ("blue", Hue.blue), ("sky", Hue.sky), ("teal", Hue.teal), ("green", Hue.green),
            ("lime", Hue.lime), ("amber", Hue.amber), ("indigo", Hue.indigo), ("pink", Hue.pink), ("purple", Hue.purple),
            ("link", Look.link), ("data", Look.data), ("warn", Look.warn),
            ("bad", Look.bad), ("warmPage", Look.warmPage), ("warmTrack", Look.warmTrack), ("warmAccent", Look.warmAccent),
            ("warmAccentFill", Look.warmAccentFill), ("warmMuted", Look.warmMuted), ("warmInk", Look.warmInk),
            ("warmPrimary", Look.warmPrimary),
        ]
    }
#endif
