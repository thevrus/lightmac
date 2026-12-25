import AppKit
import BrewKit
import CleanKit
import SwiftUI

/// Apps > Install: a front page of collections and categories, a page per collection and per app, and a search over
/// Homebrew's whole list. Get installs one app; choosing several installs them together.
struct StoreView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var model = app.store
        let page = app.storePath.last
        ZStack {
            // Stays under the page that covers it, so Back finds it scrolled where it was.
            front(model).opacity(page == nil ? 1 : 0).disabled(page != nil).accessibilityHidden(page != nil)
            switch page {
            case .collection(let id): whole(model.shelf(id: id), model)
            case .category(let id): whole(model.category(id: id), model)
            case .app(let token): AppPage(token: token).id(token)
            case nil: EmptyView()
            }
        }
        .dashboardPage(shown: picking) { bar(model) }
        .page(title(model, page), subtitle: subtitle(model, page)) {
            // The same toolbar on the first run and after: the search field. Cancel only while choosing.
            if !app.firstRun, picking {
                Button("Cancel") { model.stopPicking() }.help("Goes back to one app at a time.")
            }
            if !app.firstRun, !picking {
                Button("Select Apps") { model.selecting = true }
                    .help("Choose several apps and install them together.")
                    .disabled(!model.loaded || model.installing)
            }
            RefreshButton(busy: !model.loaded || model.installing) { await model.load() }
        }
        .pageSearch($model.search, prompt: "Search Apps")
        .onPage { page, active in
            page.onChange(of: model.search) { _, text in
                // Results are the front page's: a search from inside a page goes there.
                if active, !text.isEmpty, !app.storePath.isEmpty { app.go(.install) }
            }
        }
        .environment(\.pricedShelves, true)
        .task { await model.load() }
        // A kept page coming back on screen: apps come and go while another page is open.
        .onPage { page, active in page.onChange(of: active) { _, on in if on { Task { await model.load() } } } }
        .onPage { page, active in
            page.sheet(isPresented: $model.showProgress.onScreen(active)) { InstallProgressView() }
        }
    }

    private var picking: Bool { app.firstRun || app.store.picking }

    private func title(_ model: StoreModel, _ page: StorePage?) -> String {
        switch page {
        case .collection(let id): model.shelf(id: id)?.title ?? "Install"
        case .category(let id): model.category(id: id)?.title ?? "Install"
        case .app(let token): model.name(token)
        case nil: "Install"
        }
    }

    private func subtitle(_ model: StoreModel, _ page: StorePage?) -> String {
        switch page {
        case .collection(let id): model.shelf(id: id).map { StoreModel.apps($0.rows.count) } ?? ""
        case .category(let id): model.category(id: id).map { StoreModel.apps($0.rows.count) } ?? ""
        // The query stays in sight even when the toolbar folds its field away.
        case nil: model.search.isEmpty ? "" : "Results for \u{201C}\(model.search)\u{201D}"
        default: ""
        }
    }

    @ViewBuilder private func bar(_ model: StoreModel) -> some View {
        if picking {
            Text(model.pickedTokens.isEmpty ? "Select the apps you want." : model.footerLine).foregroundStyle(Look.muted).lineLimit(2)
            Spacer()
            if app.firstRun {
                Button("Skip") {
                    model.stopPicking()
                    app.finishFirstRun(skipped: true)
                }
                .help("Goes to Clean.")
            }
            PrimaryPillButton(title: model.installTitle) { await model.install() }
                .disabled(!model.canInstall)
        }
    }

    // MARK: The front page

    private func front(_ model: StoreModel) -> some View {
        Shelves {
            if !model.search.isEmpty {
                results(model)
            } else {
                notices(model)
                if !model.loaded {
                    // A notice above takes room, so the whole-page wait would scroll off centre.
                    if hasNotice(model) { Waiting("Reading the list of apps") } else { PageWaiting("Reading the list of apps") }
                } else if model.shelves.isEmpty {
                    Caution("The list of apps is missing from this copy of LightMac.")
                } else {
                    shelves(model)
                }
            }
        }
    }

    private func hasNotice(_ model: StoreModel) -> Bool {
        app.firstRun || model.showsHomebrewPanel || model.homebrew.readyNote != nil || model.catalogNote != nil
    }

    @ViewBuilder private func notices(_ model: StoreModel) -> some View {
        if app.firstRun {
            VStack(alignment: .leading, spacing: Space.line) {
                HeroTitle(app.firstRunTitle)
                Text(app.firstRunLine).foregroundStyle(Look.muted)
            }
        }
        if model.showsHomebrewPanel {
            HomebrewCard(model: model.homebrew)
        } else if let note = model.homebrew.readyNote {
            HomebrewNote(text: note)
        }
        if let note = model.catalogNote { Caution(note) }
    }

    @ViewBuilder private func shelves(_ model: StoreModel) -> some View {
        if !app.firstRun, !model.picks.isEmpty {
            ShelfView(title: "Our picks") {
                CardRow {
                    ForEach(model.picks) { row in
                        AppCard(icon: AppIcons.face(path: row.path, token: row.token, name: row.name), name: row.name, line: row.why) {
                            press(row, model)
                        } control: {
                            control(row)
                        }
                    }
                }
            }
        }
        if !app.firstRun, !model.categories.isEmpty {
            ShelfView(title: "Categories", note: model.ranked ? "The most downloaded apps in each are below." : "") {
                LinkGrid {
                    ForEach(model.categories) { category in
                        LinkCell(id: category.id, title: category.title) { app.open(.store(.category(category.id))) }
                    }
                }
            }
        }
        // A new Mac picks from our collections only. After that the essentials come first, then every category with
        // its most downloaded apps, then the other collections.
        let first = app.firstRun ? model.shelves.count : 1
        ForEach(model.shelves.prefix(first)) { shelf($0, .collection($0.id), model) }
        if !app.firstRun { ForEach(model.categories) { shelf($0, .category($0.id), model) } }
        ForEach(model.shelves.dropFirst(first)) { shelf($0, .collection($0.id), model) }
    }

    private func shelf(_ shelf: StoreModel.Shelf, _ page: StorePage, _ model: StoreModel) -> some View {
        ShelfPreview(shelf: shelf, picked: model.pickedCount(in: shelf), seeAll: { app.open(.store(page)) }) {
            cells($0, model)
        }
    }

    private func cells(_ rows: [StoreModel.Row], _ model: StoreModel) -> some View {
        CellGrid {
            ForEach(rows) { row in
                AppCell(
                    icon: AppIcons.face(path: row.path, token: row.token, name: row.name), name: row.name, line: model.line(row),
                    problem: model.problem(row.token)
                ) {
                    press(row, model)
                } control: {
                    control(row)
                }
            }
        }
    }

    @ViewBuilder private func control(_ row: StoreModel.Row) -> some View {
        if picking { AppPick(row: row) } else { AppControl(row: row) }
    }

    private func press(_ row: StoreModel.Row, _ model: StoreModel) {
        if picking { model.set(row, ticked: !model.isTicked(row)) } else { app.open(.store(.app(row.token))) }
    }

    @ViewBuilder private func results(_ model: StoreModel) -> some View {
        if !model.loaded {
            PageWaiting("Reading the list of apps")
        } else if model.results.isEmpty {
            Text("No app matches \u{201C}\(model.search)\u{201D}.").foregroundStyle(Look.muted)
        } else {
            ShelfView(title: "Results for \u{201C}\(model.search)\u{201D}") { cells(model.results, model) }
            if model.results.count == StoreModel.mostResults {
                Text("Showing the first \(StoreModel.mostResults). Type more to narrow them.").detail()
            }
        }
    }

    // MARK: All of one shelf

    @ViewBuilder private func whole(_ shelf: StoreModel.Shelf?, _ model: StoreModel) -> some View {
        if let shelf {
            Shelves {
                if !shelf.audience.isEmpty { Text(shelf.audience).foregroundStyle(Look.muted) }
                cells(shelf.rows, model)
            }
        } else {
            Shelves { PageWaiting("Reading the list of apps") }
        }
    }
}

private struct ShelfPreview<Cells: View>: View {
    var shelf: StoreModel.Shelf
    var picked: Int
    var seeAll: () -> Void
    @ViewBuilder var cells: ([StoreModel.Row]) -> Cells
    @Environment(\.shelfCells) private var count

    var body: some View {
        ShelfView(
            title: shelf.title, note: picked > 0 ? "\(StoreModel.apps(picked)) selected" : shelf.audience,
            more: shelf.rows.count > count ? seeAll : nil
        ) {
            cells(Array(shelf.rows.prefix(count)))
        }
    }
}

private struct AppPick: View {
    var row: StoreModel.Row
    @Environment(AppModel.self) private var app

    var body: some View {
        let model = app.store
        HStack(alignment: .center, spacing: Space.pair) {
            if let note = row.installed ? "Installed" : model.priceNote(row) { Text(note).fine() }
            Tick(state: model.isTicked(row) ? .on : .off, label: row.name) { model.set(row, ticked: !model.isTicked(row)) }
                .disabled(row.installed)
        }
    }
}

private struct AppControl: View {
    var row: StoreModel.Row
    @Environment(AppModel.self) private var app

    var body: some View { AppControls(price: app.store.priceNote(row)) { control(app.store) } }

    @ViewBuilder private func control(_ model: StoreModel) -> some View {
        let updates = app.updates
        if let update = updates.updates.first(where: { $0.token == row.token && $0.how == .brew }), !updates.settled(update) {
            switch updates.status[row.token] {
            case .waiting: Text("Waiting").foregroundStyle(Look.muted)
            case .updating:
                ProgressRing(
                    fraction: updates.progress[row.token], label: "Updating \(row.name)",
                    stop: updates.canStop(update) ? { updates.stopDownload(update) } : nil)
            default:
                AppButton("Update", app: row.name) { await updates.update([update]) }.disabled(!updates.canUpdate)
            }
        } else {
            switch model.action(row.token) {
            case .get: AppButton("Get", app: row.name) { await model.get(row.token) }.disabled(!model.canGet(row.token)).help(help(model))
            case .waiting: Text("Waiting").foregroundStyle(Look.muted)
            case .installing:
                ProgressRing(
                    fraction: model.progress[row.token], label: "Installing \(row.name)",
                    stop: model.canStop(row.token) ? { model.stopDownload(row.token) } : nil)
            // The same shape and size as Get: what the page is about is the app either way.
            case .open(let path): AppButton("Open", app: opens(model)) { model.openApp(path) }.settles().help("Opens \(opens(model)).")
            case .installed: Text("Installed").foregroundStyle(Look.muted).settles()
            }
        }
    }

    /// In a list there is no room for the page's line on editions: the button says which one it opens.
    private func opens(_ model: StoreModel) -> String { model.edition(row.token)?.name ?? row.name }

    private func help(_ model: StoreModel) -> String {
        if model.notForThisMac(row.token) { return "\(row.name) is made for the other kind of Mac chip. Homebrew can’t install it here." }
        return model.homebrewInstalled && !app.updates.running ? "Installs \(row.name) with Homebrew." : model.footerLine
    }
}

/// One app: what it is, its button, only facts Homebrew or we have on it, and the apps like it.
private struct AppPage: View {
    var token: String
    @Environment(AppModel.self) private var app
    @State private var showsDetails = false

    var body: some View {
        let model = app.store
        Shelves {
            if let about = model.about(token) {
                VStack(alignment: .leading, spacing: Space.pair) {
                    AppHeader(
                        icon: AppIcons.face(path: about.row.path, token: token, name: about.row.name), name: about.row.name,
                        line: about.row.why
                    ) {
                        AppControl(row: about.row)
                    }
                    if let other = model.edition(token) { edition(other, model) }
                    if let problem = model.problem(token) { Caution(problem) }
                    ForEach(about.warnings, id: \.self) { Caution($0) }
                    // No status line here: the ring beside the name already shows the download coming in.
                }
                facts(about)
                if let summary = about.summary { Text(summary).textSelection(.enabled) }
                information(about)
                if let category = about.category { Similar(about: about, category: category) }
                if !about.shelves.isEmpty {
                    ShelfView(title: "In our collections") {
                        FlatStack {
                            ForEach(about.shelves) { shelf in
                                OpenRow(title: shelf.title, note: shelf.audience) { app.open(.store(.collection(shelf.id))) }
                            }
                        }
                    }
                }
            } else if model.loaded {
                Text("Homebrew does not list this app.").foregroundStyle(Look.muted)
            } else {
                Waiting("Reading the list of apps")
            }
        }
    }

    private func edition(_ other: OtherEdition, _ model: StoreModel) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.item) {
            Text("You have \(other.name).").foregroundStyle(Look.muted)
            if let title = model.getBeside(token) {
                Button(title) { Task { await model.get(token) } }
                    .inlineLink()
                    .disabled(!model.canGet(token))
                    .help("Both stay on this Mac, and they may share their settings.")
            }
        }
    }

    private func facts(_ about: StoreModel.About) -> some View {
        FactRow {
            if !about.row.price.isEmpty {
                // "Free, paid extras" is a value and a word more.
                let words = about.row.price.components(separatedBy: ", ")
                Fact(title: "Price", value: words[0], note: words.dropFirst().joined(separator: ", "))
            }
            if let version = about.version { Fact(title: "Version", value: version) }
            if let oldest = about.minimumMacOS { Fact(title: "Needs", value: "macOS \(oldest)", note: "or later") }
            if let category = about.category { Fact(title: "Category", value: category.title) }
        }
    }

    private func information(_ about: StoreModel.About) -> some View {
        FlatStack {
            if let site = about.website {
                LeaveRow(title: "Website", value: site.host() ?? "") { app.openURL(site) }
            }
            if let updates = about.updates { LabeledContent("Updates") { Text(updates) } }
            if let host = about.downloadsFrom { LabeledContent("Downloads from") { Text(host).textSelection(.enabled) } }
            if let after = about.afterInstalling { LabeledContent("After installing") { Text(after).multilineTextAlignment(.trailing) } }
            if app.store.edition(token) == nil, case .open(let path) = app.store.action(token) {
                LabeledContent("Installed") { Button("Show in Finder") { Finder.reveal(path) } }
            }
            do {
                Fold(isOpen: $showsDetails) {
                    VStack(alignment: .leading, spacing: Space.pair) {
                        LabeledContent("Homebrew Name") { Text(token).textSelection(.enabled) }
                        if let installs = about.installs {
                            LabeledContent("Installs") {
                                Text("\(installs.formatted(.number.notation(.compactName))) in the last 30 days")
                            }
                        }
                        if !about.puts.isEmpty {
                            LabeledContent("What it installs") { Text(about.puts.joined(separator: ", ")).textSelection(.enabled) }
                        }
                        if let note = about.note {
                            VStack(alignment: .leading, spacing: Space.line) {
                                Text("Homebrew’s note after installing")
                                Text(note).detail().textSelection(.enabled)
                            }
                        }
                    }
                } label: {
                    Text("Details")
                }
            }
        }
    }
}

private struct Similar: View {
    var about: StoreModel.About
    var category: StoreModel.Shelf
    @Environment(AppModel.self) private var app
    @Environment(\.shelfCells) private var count

    var body: some View {
        let rows = about.similar(count)
        if !rows.isEmpty {
            ShelfView(
                title: "More in \(category.title)",
                // Always: the category is a place of its own, and every app page offers it the same way.
                more: { app.open(.store(.category(category.id))) }
            ) {
                CellGrid {
                    ForEach(rows) { row in
                        AppCell(
                            icon: AppIcons.face(path: row.path, token: row.token, name: row.name), name: row.name,
                            line: app.store.line(row),
                            problem: app.store.problem(row.token)
                        ) {
                            app.open(.store(.app(row.token)))
                        } control: {
                            AppControl(row: row)
                        }
                    }
                }
            }
        }
    }
}

private struct InstallProgressView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let model = app.store
        Sheet(title: model.progressTitle, message: model.installing ? "Installs keep going after you close this." : "") {
            SheetList(count: model.queue.count) {
                ForEach(model.queue, id: \.self) { token in
                    HStack(spacing: Space.item) {
                        StepMark(step: StepMark.Step(model.status[token] ?? .waiting))
                        LabeledContent {
                        } label: {
                            Text(model.name(token))
                            if let line = model.progressLine(token) { Text(line).lineLimit(1).truncationMode(.middle).help(line) }
                        }
                    }
                }
            }
        } buttons: {
            PrimaryButton(title: model.installing ? "Hide" : "Done") { dismiss() }
        }
    }
}

extension StepMark.Step {
    fileprivate init(_ status: StoreModel.Status) {
        switch status {
        case .waiting: self = .waiting
        case .installing: self = .working
        case .done: self = .done
        case .failed: self = .failed
        }
    }
}
