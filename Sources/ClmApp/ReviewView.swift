import CleanKit
import SwiftUI

/// Results: the three lists behind Clean's number, and More — the side features, old projects and the Trash —
/// one page with pills. Unticking only ever takes something out of Clean. `filter` is the pill the page was
/// opened on; the pill it remembers between visits is the model's (`CleanModel.resultsPill`).
struct ReviewView: View {
    var filter: DetailsFilter
    @Environment(AppModel.self) private var app
    @State private var deck: ReviewDeck?
    @State private var going: [String]?
    @State private var question: ListedQuestion?
    /// The apps running when this page opened or the scan changed: Left alone names the one to quit.
    @State private var openApps: [String: String] = [:]

    var body: some View {
        let model = app.clean
        let pill = model.resultsPill
        Group {
            if pill == .more {
                moreList(model)
            } else {
                filterList(model, pill.filter ?? .clean)
            }
        }
        // The pills ride on this pushed page itself: the shell hides its own tabs while a page is pushed.
        .sectionTabs(ResultsPill.allCases, selection: Binding(get: { model.resultsPill }, set: { model.resultsPill = $0 })) { $0.title }
        // Optional has its one button, Move to Trash…, at the foot of its list: no second one up here.
        .page(pill.title, subtitle: pill == .more ? "" : itemCount(model.shownItems(pill.filter ?? .clean).count))
        .sheet(item: $deck, onDismiss: { ask(model) }) { deck in
            ReviewDeckView(deck: deck, title: DetailsFilter.review.title) { going = $0 }
        }
        .sheet(item: $question) { ConfirmSheet(question: $0) }
        .task(id: model.report?.scannedAt) { openApps = model.runningApps() }
        .onChange(of: filter) { _, opened in model.resultsPill = ResultsPill(filter: opened) }
        .onChange(of: model.opensDeck) { _, opens in
            guard opens else { return }
            model.opensDeck = false
            deck = ReviewDeck(model.deckCards)
        }
    }

    /// One of the three lists: flat one-line rows, the list's name and total over them, no card around any of
    /// it. A group's items are one click away, in its (i) popover.
    @ViewBuilder private func filterList(_ model: CleanModel, _ filter: DetailsFilter) -> some View {
        let installers = filter == .review ? model.oldInstallers : []
        // `all` is what the bar counts and Clean takes; `items` what the search leaves on screen.
        let all = model.shownItems(filter)
        let items = CleanModel.matching(all, model.listSearch)
        let list = List {
            Group {
                FromQuestion()
                if filter == .review { ReviewedLine() }
                if let words = guide(model, filter, hasItems: !items.isEmpty, hasInstallers: !installers.isEmpty) {
                    Section {
                        VStack(alignment: .leading, spacing: Space.pair) {
                            GuideLine(words)
                            if filter == .kept { onward(model) }
                        }
                    }
                }
                if !installers.isEmpty { OldInstallers(installers: installers) }
                if !items.isEmpty {
                    Section {
                        // Ready to clean and Left alone have no heading: the pill names them, and a count of items here
                        // would not match the rows, which are groups of them. Optional's holds Select all.
                        if filter == .review {
                            SectionHeader(
                                title: filter.title, count: items.count,
                                bytes: items.reduce(UInt64(0)) { $0 + $1.bytes }
                            ) {
                                // Optional starts with nothing selected; Select all is the user's own act, never a default.
                                let all = items.allSatisfy(model.isPicked)
                                SelectAllButton(allSelected: all) { model.pick(items, !all) }.disabled(!model.canTick)
                            }
                        }
                        ForEach(ItemGroup.of(items)) { group in
                            GroupRow(
                                group: group, ticks: filter == .clean ? .clean : filter == .review ? .optional : .none,
                                kept: filter == .kept, openApps: openApps
                            )
                            .padding(.vertical, Space.pair)
                        }
                    }
                } else if !all.isEmpty {
                    NoMatch(search: model.listSearch, tone: Look.cleanMuted)
                } else if model.shown.isEmpty {
                    Section { Text(filter.empty).foregroundStyle(Look.cleanMuted) }
                }
            }
            // No rules: rows and sections are told apart by space.
            .noRules()
        }
        .table()
        // Command A ticks every group on screen, as clicking each tick would.
        .onKeyPress("a", phases: .down) { press in
            guard press.modifiers.contains(.command) else { return .ignored }
            if filter == .clean, model.canTick {
                for group in ItemGroup.of(items) { model.tick(group.items, true) }
            }
            return .handled
        }
        .pageSearch(Bindable(model).listSearch, prompt: L10n.t("Search"))
        .listPage()
        if filter == .clean, !all.isEmpty {
            list.bottomBar {
                // Counted by the groups, the same count as the checkboxes, and all of them: a search narrows the
                // screen, never what Clean takes. The button says how much goes; the note says where, and whether Undo works.
                let groups = ItemGroup.of(all)
                let picked = groups.filter { $0.items.allSatisfy(model.isTicked) }
                BarNote(model.chosen.isEmpty ? L10n.t("Nothing is selected") : app.settings.trashNote)
                    .help(L10n.t("%lld of %lld. %@", picked.count, groups.count, app.settings.trashNote))
                Spacer()
                CleanButton(showsSize: true, trashKey: true) { model.details = nil }
            }
        } else if filter == .review, !(all + installers).isEmpty {
            // What the user ticked, and its own button: never Clean's, which takes only junk, cold and idle. The
            // button asks first, naming each item. The deck stays one quiet click away for those who want it.
            list.bottomBar {
                let picked = model.pickedOptional
                BarNote(
                    picked.isEmpty
                        ? L10n.t("Nothing is selected")
                        : L10n.t("%lld selected · %@", picked.count, picked.reduce(UInt64(0)) { $0 + $1.bytes }.bytesText))
                Spacer()
                Button(L10n.t("Review one by one…")) { deck = ReviewDeck(model.deckCards) }
                    .quietButton()
                    .help(L10n.t("Keep or Trash each item in turn."))
                    .disabled(model.isBusy || model.movingReviewed || model.movingInstallers)
                RemoveButton(title: L10n.t("Move to Trash…"), busy: model.movingReviewed) {
                    question = model.reviewQuestion(picked.map(\.path))
                }
                // Only while a scan's findings are on screen: after a Clean the picks would move nothing.
                .disabled(picked.isEmpty || model.isBusy || model.movingInstallers || !model.canTick)
            }
        } else {
            list
        }
    }

    /// What to do on this list, in a sentence over it. Nil where it could not be done: an empty list, or ticks that are off.
    private func guide(_ model: CleanModel, _ filter: DetailsFilter, hasItems: Bool, hasInstallers: Bool) -> String? {
        guard hasItems || hasInstallers else { return nil }
        switch filter {
        case .clean:
            return model.canTick
                ? L10n.t("Safe to clean: apps make most of this again when they need it. Click Clean, or deselect what you want to keep.")
                : nil
        case .review:
            // After a clean the picks would move nothing until the next scan.
            guard model.canTick else { return model.isBusy ? nil : L10n.t("Scan again to choose from this list.") }
            // The old installers are the one thing here that starts selected.
            return hasInstallers
                ? L10n.t(
                    "These are yours. Select what you no longer need, then click Move to Trash. Only the old macOS installers start selected."
                )
                : L10n.t("These are yours, so nothing is selected for you. Select what you no longer need, then click Move to Trash.")
        case .kept: return L10n.t("You do not need to do anything here. Open a group to see why LightMac leaves it alone.")
        }
    }

    /// Left alone's one way on: to the list that has something to do. Nothing when neither has.
    @ViewBuilder private func onward(_ model: CleanModel) -> some View {
        if !model.shownItems(.clean).isEmpty {
            Button(L10n.t("Go to Ready to clean")) { model.resultsPill = .clean }.inlineLink()
        } else if !model.shownItems(.review).isEmpty || !model.oldInstallers.isEmpty {
            Button(L10n.t("Go to Optional")) { model.resultsPill = .review }.inlineLink()
        }
    }

    /// More: one row per side feature, then the old-projects fold and the Trash — the old "More to Look At"
    /// fold from the hero, with its rows hidden when their feature found nothing (`besideClean` decides).
    private func moreList(_ model: CleanModel) -> some View {
        let links = app.besideClean
        // What Clean last came to has its own Undo, here among the details.
        let earlierUndo = model.offersEarlierUndo && model.undoable?.id != app.deep.record?.id
        let isEmpty = links.isEmpty && !earlierUndo && model.oldProjectsLine == nil && model.trashBytes == 0
        return List {
            Group {
                if !isEmpty { Section { GuideLine(L10n.t("Open one to look. Nothing moves until you say so.")) } }
                if !links.isEmpty {
                    Section {
                        ForEach(links, id: \.text) { beside in
                            OpenRow(title: beside.text, note: beside.note) { app.spot = beside.spot }
                                .padding(.vertical, Space.pair)
                        }
                    }
                }
                if earlierUndo, let earlier = model.undoable {
                    Section {
                        LabeledContent {
                            Button(L10n.t("Undo")) { Task { await model.undo() } }.keyboardShortcut("z", modifiers: .command)
                        } label: {
                            Text("\(earlier.title), \(earlier.bytes.bytesText)").lineLimit(1).truncationMode(.middle).help(
                                "\(earlier.title), \(earlier.bytes.bytesText)")
                            Text(L10n.t("Undo puts it back from the Trash"))
                        }
                    }
                }
                if let line = model.oldProjectsLine { OldProjectsSection(line: line, startsOpen: true) }
                if model.trashBytes > 0 { Section { TrashRow(bytes: model.trashBytes).padding(.vertical, Space.pair) } }
                if isEmpty {
                    Section { Text(L10n.t("Nothing else to look at.")).foregroundStyle(Look.cleanMuted) }
                }
            }
            // No rules: rows and sections are told apart by space.
            .noRules()
        }
        .table()
        .listPage()
    }
}

extension ReviewView {
    /// After the deck closes with paths marked Trash: the same kind of question the installers' button asks, naming
    /// every path, and only then the hand-pick move.
    fileprivate func ask(_ model: CleanModel) {
        guard let paths = going, !paths.isEmpty else { return }
        going = nil
        // A rescan or a move while the deck was open can leave nothing it named: no question about nothing.
        question = model.reviewQuestion(paths)
    }
}

/// One muted sentence over a list: what to do with it.
private struct GuideLine: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).foregroundStyle(Look.cleanMuted).fixedSize(horizontal: false, vertical: true).reading() }
}

/// What the deck moved, with its Undo. Gone after Undo or the next scan.
private struct ReviewedLine: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let model = app.clean
        if let record = model.reviewed {
            Section {
                LabeledContent {
                    QuietButton(title: L10n.t("Undo"), busy: model.movingReviewed, undoKey: true) { await model.undoReviewed() }
                } label: {
                    Text(L10n.t("Moved %@ to the Trash, %@", itemCount(record.moved.count), record.bytes.bytesText))
                }
            }
        }
    }
}

extension DetailsFilter {
    var note: String {
        switch self {
        case .clean: L10n.t("Apps make these again")
        case .review: L10n.t("These are yours, so LightMac never removes them for you")
        case .kept: L10n.t("In use or your files")
        }
    }
    var empty: String {
        switch self {
        case .clean: L10n.t("Nothing can go right now.")
        case .review: L10n.t("Nothing needs your decision.")
        case .kept: L10n.t("Nothing was kept back.")
        }
    }
}

struct ItemGroup: Identifiable {
    var id: String
    var title: String
    var items: [Item]
    var bytes: UInt64 { items.reduce(0) { $0 + $1.bytes } }

    static func of(_ items: [Item]) -> [ItemGroup] {
        Dictionary(grouping: items, by: \.bucket)
            .map { ItemGroup(id: $0.key, title: Bucket.title($0.key), items: $0.value.sorted { $0.bytes > $1.bytes }) }
            .sorted { $0.bytes > $1.bytes }
    }

    /// Why Left alone keeps this group, from its items' holds: "Kept: in use right now".
    var keptBecause: String? {
        var seen = Set<String>()
        let why = items.map(Self.hold).filter { seen.insert($0).inserted }
        return why.isEmpty ? nil : L10n.t("Kept: %@", why.prefix(2).joined(separator: L10n.t(" and ")))
    }

    private static func hold(_ item: Item) -> String {
        if item.isProjectDependency { return L10n.t("part of a project you work on") }
        switch item.tier {
        case .hot: return L10n.t("in use right now")
        case .warm: return L10n.t("used this week")
        case .review, .protected: return L10n.t("your files")
        case .junk, .cold, .idle: return L10n.t("could not be moved")
        }
    }

    /// "npm cache, Docker build cache and 3 more".
    var names: String {
        var seen = Set<String>()
        let all = items.map(\.name).filter { seen.insert($0).inserted }
        let first = all.prefix(3).joined(separator: ", ")
        if all == [title] { return items.count == 1 ? Paths.tilde(items[0].path) : L10n.t("%lld places", items.count) }
        return all.count > 3 ? L10n.t("%@ and %lld more", first, all.count - 3) : first
    }
}

/// Rows of "Used recently" that are the same thing many times over, as the entries of one package cache: one line, one
/// tick. Only the list folds: Clean still holds, checks and moves every path by itself.
struct ItemFold: Identifiable {
    var items: [Item]
    /// The first path, which no other fold has.
    var id: String { items[0].path }
    var bytes: UInt64 { items.reduce(0) { $0 + $1.bytes } }
    var folder: String { Self.folder(of: items[0].path) }
    /// The scanner calls each one "Bun install cache, entry"; together they are the cache.
    var name: String { items[0].name.hasSuffix(", entry") ? String(items[0].name.dropLast(", entry".count)) : items[0].name }
    /// How many, then only what is true of every one.
    var why: String {
        let shared = items[0].reasons.filter { reason in items.allSatisfy { $0.reasons.contains(reason) } }
        return ([L10n.t("%lld places", items.count), SafetyWords.of(items[0].tier)] + shared).joined(separator: ", ")
    }

    /// The folder an item is in. Bun keeps `@scope/name` one level down: such an entry is in the cache like the others.
    private static func folder(of path: String) -> String {
        let up = path as NSString, parent = up.deletingLastPathComponent as NSString
        let last = parent.lastPathComponent
        return last.hasPrefix("@") && !last.dropFirst().contains("@") ? parent.deletingLastPathComponent : parent as String
    }

    /// Same rule, same name, same folder. The name is asked too, so one rule's different things keep their own lines.
    /// Largest first, by what the line adds up to.
    static func of(_ group: ItemGroup) -> [ItemFold] {
        guard group.id == CleanModel.recentBucket else { return group.items.map { ItemFold(items: [$0]) } }
        return Dictionary(grouping: group.items) { [$0.rule, $0.name, folder(of: $0.path)] }.values
            .map { ItemFold(items: $0) }
            .sorted { $0.bytes == $1.bytes ? $0.id < $1.id : $0.bytes > $1.bytes }
    }
}

/// One kind of item on one line: its checkbox, what is in it, its size. The items themselves are one click
/// away, in the popover the (i) opens, with their ticks there.
/// Which ticks a list's rows carry: none, Clean's (opt-out, `CleanModel.tick`), or Optional's (opt-in, `CleanModel.pick`,
/// which Clean never reads).
enum RowTicks { case none, clean, optional }

extension CleanModel {
    func isOn(_ item: Item, _ ticks: RowTicks) -> Bool {
        switch ticks {
        case .none: false
        case .clean: isTicked(item)
        case .optional: isPicked(item)
        }
    }

    func set(_ items: [Item], _ on: Bool, _ ticks: RowTicks) {
        switch ticks {
        case .none: break
        case .clean: tick(items, on)
        case .optional: pick(items, on)
        }
    }
}

struct GroupRow: View {
    var group: ItemGroup
    var ticks: RowTicks
    var kept = false
    /// For Left alone: the running apps `KeptWords` may name.
    var openApps: [String: String] = [:]
    @State private var showing = false
    @Environment(AppModel.self) private var app

    var body: some View {
        let model = app.clean
        let on = group.items.filter { model.isOn($0, ticks) }.count
        HStack(spacing: Space.pair) {
            if ticks != .none {
                Tick(state: on == group.items.count ? .on : on == 0 ? .off : .some, label: group.title) {
                    model.set(group.items, on != group.items.count, ticks)
                }
                .disabled(!model.canTick)
            }
            icon
            // The row's own words open the same popover as the (i): tapping the row does something.
            Button {
                showing = true
            } label: {
                label
            }
            .bare()
            .help(L10n.t("See what is in %@", group.title))
            Button {
                showing = true
            } label: {
                Text("ⓘ").font(Type.heading).foregroundStyle(Look.muted)
            }
            .bare()
            .help(L10n.t("See what is in %@", group.title))
        }
        .popover(isPresented: $showing) {
            GroupList(group: group, ticks: ticks, kept: kept, openApps: openApps)
                .panel()
                .frame(width: Look.sheetWidth)
        }
        #if DEBUG
            .onAppear { if group.id == CleanModel.recentBucket, DemoSettings.current.step == .recentGroup { showing = true } }
        #endif
    }

    private var icon: some View { FileIcon(path: group.items.first?.path ?? "", size: FoldColumns.iconWidth) }

    private var label: some View {
        LabeledContent {
            Text(group.bytes.bytesText)
        } label: {
            Text(group.title)
            // The reason in plain words; the tools' names and paths are in the (i) and this line's help.
            // Left alone says what to do, or why the row stays; what it is would read as a reason to clean it. Optional's rows
            // name what is in them: a kind's "made again" reason would not hold for what needs a decision.
            // Where the sentence over Ready to clean says it (it shows while rows can be selected), the row has no second line.
            if !(ticks == .clean && app.clean.canTick && Bucket.saidOnce(group.id)) {
                Text(
                    (kept ? KeptWords.next(group.items, apps: openApps) ?? group.keptBecause : nil)
                        ?? (ticks == .optional ? nil : Bucket.reason(group.id)) ?? group.names
                ).lineLimit(1)
                    .help(group.names)
            }
        }
    }
}

/// What the (i) opens: every item of a group with its own tick, a cache's many entries on one line, scrolling past a point.
struct GroupList: View {
    var group: ItemGroup
    var ticks: RowTicks
    var kept = false
    var openApps: [String: String] = [:]
    @State private var listHeight = Look.reviewListHeight

    var body: some View {
        VStack(alignment: .leading, spacing: Space.item) {
            VStack(alignment: .leading, spacing: Space.line) {
                Text(group.title).font(Type.heading).foregroundStyle(Look.warmInk)
                if kept {
                    Text(KeptWords.next(group.items, apps: openApps) ?? L10n.t("There is nothing you need to do here.")).detail()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.item) {
                    ForEach(ItemFold.of(group)) { fold in
                        if fold.items.count == 1 {
                            ReviewItemRow(
                                item: fold.items[0], ticks: ticks, keptWhy: kept ? KeptWords.why(fold.items[0], apps: openApps) : nil)
                        } else {
                            FoldedItemsRow(fold: fold, ticks: ticks)
                        }
                    }
                }
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    listHeight = $0
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .fadesWhereMoreHides()
            .frame(height: min(listHeight, Look.reviewListHeight))
            // Without a `Fold` around them the rows leave their ticks and pictures out.
            .environment(\.foldColumns, FoldColumns(tick: ticks != .none, icon: true))
        }
    }
}

/// Many of the same thing on one line: how many, where, their size together, and one tick for all of them.
struct FoldedItemsRow: View {
    var fold: ItemFold
    var ticks: RowTicks
    @Environment(AppModel.self) private var app

    var body: some View {
        let model = app.clean
        let on = fold.items.filter { model.isOn($0, ticks) }.count
        UnderFile(name: fold.name, place: Paths.tilde(fold.folder), note: fold.why, size: fold.bytes.bytesText, path: fold.folder) {
            if ticks != .none {
                Tick(state: on == fold.items.count ? .on : on == 0 ? .off : .some, label: fold.name) {
                    model.set(fold.items, on != fold.items.count, ticks)
                }
                .disabled(!model.canTick)
            }
        }
    }
}

struct ReviewItemRow: View {
    var item: Item
    var ticks: RowTicks
    /// Left alone's own sentence (`KeptWords`), in place of the scan's words.
    var keptWhy: String?
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let model = app.clean
        UnderFile(name: item.name, place: Paths.tilde(item.path), note: why, size: item.bytes.bytesText, path: item.path) {
            if ticks != .none {
                Tick(state: model.isOn(item, ticks) ? .on : .off, label: item.name) { model.set([item], !model.isOn(item, ticks), ticks) }
                    .disabled(!model.canTick)
            }
        }
        .contextMenu {
            FileActions(path: item.path)
            Divider()
            Button(L10n.t("Hide")) { app.ignore.ignore(path: item.path) }
            Button(L10n.t("This Should Not Be Here…")) {
                app.report(item)
                openWindow(id: ProblemReportWindow.id)
            }
            .help(L10n.t("Opens a report for GitHub that you read first."))
        }
    }

    private var why: String {
        // Optional's header already says each one needs a decision: the row says only why it was found.
        if ticks == .optional { return Self.optionalWhy(item) }
        return keptWhy ?? ([SafetyWords.of(item.tier)] + item.reasons).joined(separator: ", ")
    }

    nonisolated static func optionalWhy(_ item: Item) -> String {
        let reasons = item.reasons.filter { !$0.isEmpty && $0 != "needs your decision" }
        return reasons.isEmpty ? item.name : reasons.joined(separator: ", ")
    }
}

/// Apple's installers for an older macOS: selected to start with, moved only by their own button, after a question.
private struct OldInstallers: View {
    var installers: [Item]
    @State private var question: ListedQuestion?
    @Environment(AppModel.self) private var app

    var body: some View {
        let model = app.clean
        Section {
            ForEach(installers, id: \.path) { item in
                UnderFile(
                    name: item.name, place: Paths.tilde(item.path), note: item.reasons.joined(separator: ", "), size: item.bytes.bytesText,
                    path: item.path
                ) {
                    Tick(state: model.installerTicked(item) ? .on : .off, label: item.name) {
                        model.tick(installer: item, !model.installerTicked(item))
                    }
                    .disabled(model.movingInstallers)
                }
            }
            LabeledContent {
                RemoveButton(title: L10n.t("Move to Trash…"), busy: model.movingInstallers) { question = model.installerQuestion() }
                    .disabled(model.chosenInstallers.isEmpty || model.isBusy)
            } label: {
                Text(L10n.t("%@ in installers for an older macOS", model.chosenInstallers.reduce(UInt64(0)) { $0 + $1.bytes }.bytesText))
            }
        } header: {
            Text(L10n.t("Old macOS Installers"))
        } footer: {
            Footnote(L10n.t("You can download them again from the App Store."))
        }
        .sheet(item: $question) { ConfirmSheet(question: $0) }
    }
}

/// What an answer in Ask pointed at. Looking only: it changes no tick.
private struct FromQuestion: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let model = app.clean
        if !model.shown.isEmpty {
            Section(L10n.t("From Your Question")) {
                ForEach(model.shown) { item in
                    LabeledContent {
                        Text(item.bytes.bytesText).monospacedDigit()
                    } label: {
                        HStack(spacing: Space.item) {
                            FileIcon(path: item.path, size: Look.fileIcon)
                            Text(item.name)
                        }
                    }
                }
            }
        }
    }
}
