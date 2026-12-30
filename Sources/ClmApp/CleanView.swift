import CleanKit
import AppKit
import SwiftUI

struct CleanView: View {
    @Environment(AppModel.self) private var app
    /// Moves on every 30 seconds, so "Scanned 2 minutes ago" stays true.
    @State private var now = Date()
    /// A finished Clean, Deep Clean or Undo, confirmed at the foot of the page. Set only when a result lands.
    @State private var success: SuccessNotice?

    var body: some View {
        @Bindable var model = app.clean
        @Bindable var ignore = app.ignore
        @Bindable var deep = app.deep
        // Clean: a centred column on the maroon page, flat and uncarded. The hero first, then what is
        // behind the number, one click away and never in the Scan → Clean path.
        // Centred in the window's height while it fits; a longer page scrolls from the top.
        GeometryReader { window in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.section) {
                    cleanFirst(model)
                }
                .heroPage(centred: true)
                .frame(minHeight: window.size.height)
            }
            .topFade(margin: 0)
        }
        .toast(shown: deep.working && deep.record == nil, text: L10n.t("Checking each one again, then moving"))
        .successToast($success)
        // The confirmation lands with the result, never with the press: a press changes no bytes.
        .onChange(of: model.result) { _, result in confirm(result, model) }
        .onChange(of: deep.record?.id) { old, id in confirmDeep(old: old, id: id, deep) }
        .rows()
        .rowActions()
        // A result arriving moves the page; a press does not, so it answers at once.
        .moves(with: model.result, Motion.settle)
        // Yes or No to keeping an eye: the question fades and the card closes over it.
        .moves(with: app.keep.askingLogin)
        .page(L10n.t("Clean"), subtitle: model.canShowDetails ? scanAge(model.report?.scannedAt, now: now) : "")
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                now = Date()
            }
        }
        .alert(
            L10n.t("Couldn’t update the hidden items"),
            isPresented: Binding(get: { ignore.failure != nil }, set: { if !$0 { ignore.failure = nil } })
        ) {
            Button(L10n.t("OK")) {}
        } message: {
            Text(ignore.failure ?? "")
        }
        // Here and not on the row: a scan behind the question takes the row away, and the question has to stay.
        .sheet(item: $deep.question) { ConfirmSheet(question: $0) }
        .alert(
            L10n.t("Deep Clean did not finish"), isPresented: Binding(get: { deep.failure != nil }, set: { if !$0 { deep.failure = nil } })
        ) {
            Button(L10n.t("OK")) {}
        } message: {
            Text(deep.failure ?? "")
        }
        .task {
            await model.refreshUndoable()
            await deep.refresh()
            await app.homebrew.checkOnce()
        }
    }

    /// The toast for a result that just landed: what came back, and how much.
    private func confirm(_ result: CleanResult, _ model: CleanModel) {
        switch result {
        // A clean's own page already says what moved, with its Undo under it: a toast would say it twice.
        case .undone:
            guard case .undone(_, let outcome) = model.phase, !outcome.restored.isEmpty else { return }
            let back =
                recordBytes(in: outcome.restored, from: model) ?? 0
            success = SuccessNotice(
                text: L10n.t("Put back %@ (%@)", itemCount(outcome.restored.count), back.bytesText)
            )
        default:
            break
        }
    }

    private func recordBytes(in paths: [String], from model: CleanModel) -> UInt64? {
        guard case .undone(let record, _) = model.phase else { return nil }
        let wanted = Set(paths)
        return record.moved.filter { wanted.contains($0.original) }.reduce(UInt64(0)) { $0 + $1.bytes }
    }

    /// Deep Clean's own finish, with its own Undo: the same words Clean's result uses, found by its record.
    private func confirmDeep(old: String?, id: String?, _ deep: DeepCleanModel) {
        guard let id, id != old, let record = deep.record, !record.moved.isEmpty else { return }
        let undo: (@MainActor () -> Void)? =
            deep.canUndo ? { @MainActor in _ = Task { await deep.undo() } } : nil
        success = SuccessNotice(text: L10n.t("%@ more in the Trash", record.bytes.bytesText), undo: undo)
    }

    @ViewBuilder private func cleanFirst(_ model: CleanModel) -> some View {
        CleanHero(mood: model.mascotMood) {
            SafeNumber()
            CleanStatus()
        } action: {
            VStack(spacing: Space.item) {
                if case .found = model.phase { CleanLinks() }
                // The button is what a press touched: it never fades along with the page.
                CleanButton().answersAtOnce(to: model.result)
                if case .found = model.phase {
                    MoreToRemove()
                    WhatGrew()
                }
                if model.canRetryUndo { UndoAgain() }
                // The caption under the button: quiet, centred, on the page; no pinned footer.
                VStack(spacing: Space.line) { SafetyNote() }
            }
        }
        if app.keep.askingLogin, case .cleaned = model.phase { KeepAnEyeAsk().fades() }
        if case .cleaned(let record) = model.phase, !record.refused.isEmpty {
            Stayed(refusals: record.refused, title: L10n.t("Left alone"))
        }
        if case .undone(_, let result) = model.phase, !result.failed.isEmpty {
            Stayed(refusals: result.failed, title: L10n.t("Couldn’t Put Back"))
        }
        DeepCleanRow()
    }

}

/// What LightMac never removes, one muted line pinned at the bottom of Clean, with the page that lists every place it may
/// clean.
/// Nothing here is in the way of Scan or Clean.
struct SafetyNote: View {
    @Environment(AppModel.self) private var app
    /// The site's address is `site` in `website/astro.config.mjs`; the page is generated from `Rules/` (`clm safety-data`).
    static let url = URL(string: "https://lightmac.app/safety/")!
    /// The same words as the page's "What LightMac never removes" (`SafetyPage.never`): `SafetyNoteTests` checks each.
    static let line = L10n.t("LightMac never touches your photos, mail, passwords or documents.")

    var body: some View {
        // The hero page places it: centred in the page's column.
        Text(Self.line).font(Type.small).foregroundStyle(Look.cleanMuted).multilineTextAlignment(.center)
            .heroLine().frame(maxWidth: .infinity)
        // Every place it may clean is in the Help menu and Command K: the hero keeps one caption.
    }
}

/// One link over the button: the list behind the number. Details one click away, never in the Scan \u{2192} Clean
/// path; scanning again is the refresh at the top right (`ScanAgainButton`).
struct CleanLinks: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        // The quiet line: small muted words, brightening under the pointer.
        HStack(spacing: Space.pair) {
            Button(L10n.t("See what's included")) { app.open(.list(.clean)) }
            // Kept here for now: a refresh in the header row adds a row that pushes Clean below the smallest window.
            ScanAgainButton().labelStyle(.titleOnly)
        }
        .heroLinks()
    }
}

/// Under the Clean button, quiet: what the one click leaves for the person, with its size. Opens the Optional list.
struct MoreToRemove: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let model = app.clean
        let left = model.shownItems(.review) + model.oldInstallers
        if !left.isEmpty {
            let size = left.reduce(UInt64(0)) { $0 + $1.bytes }.bytesText
            Button(
                left.count == 1
                    ? L10n.t("1 more thing you could remove (%@)", size)
                    : L10n.t("%lld more things you could remove (%@)", left.count, size)
            ) { app.open(.list(.review)) }
            .heroLinks()
        }
    }
}

/// Under that, quiet: what took the most new space since the scan before. Opens the list that holds it.
struct WhatGrew: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let grew = app.clean.grewLine {
            Button(grew.text) {
                app.clean.listSearch = grew.search
                app.open(.list(grew.list))
            }
            .heroLinks()
        }
    }
}

/// Under Scan again, quiet, when an undo left something behind: tries those again.
struct UndoAgain: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Button(L10n.t("Try Undo again")) { Task { await app.clean.undo() } }
            .modifier(KeyMark(key: KeyboardShortcut("z", modifiers: .command)))
            .heroLinks()
    }
}

/// Scan again, as the refresh at the top right of Clean. Read in its own body, so it follows the scan: only where
/// the main button is not a scan already (never before the first scan, during one, or twice).
struct ScanAgainButton: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let model = app.clean
        if model.scanInToolbar() {
            RefreshButton(title: L10n.t("Scan again"), busy: model.isBusy) { await model.scan() }
        }
    }
}

/// "Old projects: 2.1 GB, rebuilt with one command": dependency folders of projects nobody touched for months, each
/// with Keep, which hides its folders from every scan (the Hidden list in Settings takes it back).
struct OldProjectsSection: View {
    var line: String
    /// Open where the fold is the destination (Results \u{2192} More), closed where it is a detail under others.
    var startsOpen = false
    @Environment(AppModel.self) private var app
    @State private var isOpen = false

    init(line: String, startsOpen: Bool = false) {
        self.line = line
        self.startsOpen = startsOpen
        _isOpen = State(initialValue: startsOpen)
    }

    var body: some View {
        let model = app.clean
        VStack(alignment: .leading, spacing: Space.item) {
            Fold(isOpen: $isOpen) {
                ForEach(model.oldProjects.filter { model.oldBytes($0) > 0 }) { project in
                    LabeledContent {
                        Button(L10n.t("Keep")) { for folder in project.folders { app.ignore.ignore(path: folder) } }
                            .help(L10n.t("Leave its dependencies where they are, now and in later scans"))
                            .disabled(!model.canTick)
                    } label: {
                        Text(L10n.t("%@, %@", project.name, model.oldBytes(project).bytesText)).lineLimit(1).truncationMode(.middle)
                        Text(L10n.t("Untouched for %lld days. Back with: %@", project.ageDays, project.restore))
                            .lineLimit(1).truncationMode(.middle).help(project.restore)
                    }
                }
            } label: {
                LabeledContent {
                } label: {
                    Text(line)
                    Text(L10n.t("Projects nobody opened for months"))
                }
            }
        }
    }
}

struct SafeNumber: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        // One view for every phase: a number drawn in another branch is another view, and would not roll.
        let shown = app.clean.headline
        CleanHeadline(bytes: shown.bytes, words: shown.words, lands: !app.clean.isScanning)
    }
}

struct CleanStatus: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let model = app.clean
        Group {
            switch model.phase {
            case .idle:
                if let date = model.previousDate {
                    Text(L10n.t("From the scan %@.", date.formatted(.relative(presentation: .named))))
                } else {
                    Text(L10n.t("Finds files your apps make again. Nothing moves until you click Clean."))
                }
            case .scanning, .planning:
                // A bar only while projects are counted, where the end is known. After that the line says the stage and
                // a count that grows, and the button spins: a bar with no end to fill would sit at 0 %.
                if let fraction = model.scanFraction {
                    ProgressView(value: fraction).progressViewStyle(.linear).frame(maxWidth: Look.bar)
                }
                Text(model.scanLine)
            case .found, .cleaning:
                if model.plan?.items.isEmpty ?? true {
                    Text(L10n.t("Nothing else can go."))
                } else if app.settings.emptyTrashWhenCleaning {
                    Text(L10n.t("Files your apps make again. %@", app.settings.trashNote)).help(model.foundLine)
                } else {
                    // What and how many is one click away (See what's included); the line says what they are.
                    Text(L10n.t("Files your apps make again. You can undo.")).help(model.foundLine)
                }
            case .cleaned(let record) where record.moved.isEmpty:
                Text(L10n.t("Everything is where it was."))
                if let hint = model.quitHint { Text(hint.line) }
            case .cleaned(let record):
                if let freed = model.trashFreed {
                    Text(L10n.t("Freed %@. The Trash is empty.", freed.bytesText))
                } else if !model.trashEmptied, let day = app.settings.leavesTrash(record) {
                    Text(
                        L10n.t(
                            "The space is free once this leaves the Trash on %@, or when you empty it. Until then, Undo puts everything back.",
                            day.formatted(.dateTime.month(.wide).day())))
                } else {
                    Text(
                        L10n.t(
                            model.trashEmptied
                                ? "The Trash was emptied." : "Empty the Trash to free the space. Until then, Undo puts everything back."))
                }
                if let hint = model.quitHint { Text(hint.line) }
            case .undoing: Text(L10n.t("From the Trash to where it was."))
            case .undone(_, let result):
                Text(L10n.t("%@ back in place", itemCount(result.restored.count)))
                if !result.failed.isEmpty { Text(L10n.t("%@ couldn’t go back", itemCount(result.failed.count))) }
            }
        }
        .monospacedDigit()
        .foregroundStyle(Look.cleanMuted)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .heroLine()
    }
}

/// Names what did not move, and opens the whole list with the reasons.
struct Stayed: View {
    var refusals: [Refusal]
    var title: String
    @State private var question: ListedQuestion?

    var body: some View {
        LabeledContent {
            Button(L10n.t("Why?")) { question = .stayed(refusals, title) }
                .help(L10n.t("What LightMac left alone, and why"))
        } label: {
            Text(title)
            Text(refusals.stayedLine).lineLimit(1).truncationMode(.middle).help(refusals.stayedLine)
        }
        .sheet(item: $question) { ConfirmSheet(question: $0) }
    }
}

/// The one button, the same on Clean, its review and the AI tools: Scan, Clean, Undo. It owns the two dialogs a
/// press can raise.
struct CleanButton: View {
    var only: [Item]?
    var showsSize = false
    /// False where another button on the page is the one Return presses.
    var takesReturn = true
    /// Command Delete, where the button stands in a list's bar.
    var trashKey = false
    /// After a clean started from a list, go back to the number.
    var onCleaned: () -> Void = {}
    @Environment(AppModel.self) private var app
    @State private var question: ListedQuestion?
    /// Why Empty Trash did not empty everything, in plain words.
    @State private var trashProblem: String?

    var body: some View {
        @Bindable var model = app.clean
        button(model)
            .alert(
                L10n.t("Couldn’t finish cleaning"),
                isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } })
            ) {
                Button(L10n.t("OK")) {}
            } message: {
                Text(model.failure ?? "")
            }
            .sheet(item: $question) { ConfirmSheet(question: $0) }
            .alert(
                L10n.t("Couldn’t empty the Trash"),
                isPresented: Binding(get: { trashProblem != nil }, set: { if !$0 { trashProblem = nil } })
            ) {
                Button(L10n.t("OK")) {}
            } message: {
                Text(trashProblem ?? "")
            }
    }

    /// Names all that Clean moves. A yes covers these paths only: a scan that ends behind the question adds nothing.
    private func askEmpty(_ model: CleanModel) -> ListedQuestion {
        let items = going(model)
        let paths = Set(items.map(\.path))
        return .cleanAndEmpty(items) { Task { await clean(model, paths, emptyTrash: true) } }
    }

    private func going(_ model: CleanModel) -> [Item] {
        guard let only else { return model.chosen }
        let paths = Set(only.map(\.path))
        return model.chosen.filter { paths.contains($0.path) }
    }

    private func title(_ model: CleanModel) -> String {
        let items = going(model)
        return showsSize && !items.isEmpty ? L10n.t("Clean %@", items.reduce(UInt64(0)) { $0 + $1.bytes }.bytesText) : L10n.t("Clean")
    }

    private func clean(_ model: CleanModel, _ paths: Set<String>, emptyTrash: Bool) async {
        await model.clean(emptyTrashConfirmed: emptyTrash, only: paths, showsDay: true)
        if case .cleaned = model.phase { onCleaned() }
    }

    @ViewBuilder private func button(_ model: CleanModel) -> some View {
        switch model.phase {
        case .idle:
            CleanPrimaryButton(title: L10n.t("Scan your Mac")) { await model.scan() }
        case .scanning, .planning:
            // No disabled capsule while it reads: a small spinner and the word, where the button will be.
            Spinner(L10n.t("Scanning")).frame(height: Look.primaryPillHeight)
        case .found:
            if model.plan?.items.isEmpty ?? true {
                CleanPrimaryButton(title: L10n.t("Scan again")) { await model.scan() }
            } else {
                Group {
                    if app.settings.emptyTrashWhenCleaning {
                        // Emptying the Trash is asked first, and Return must not open that question.
                        if takesReturn {
                            CleanRemoveButton(title: title(model), trashKey: trashKey) { question = askEmpty(model) }
                        } else {
                            Button(title(model)) { question = askEmpty(model) }
                                .modifier(KeyMark(key: trashKey ? KeyboardShortcut(.delete, modifiers: .command) : nil))
                        }
                    } else if takesReturn {
                        CleanPrimaryButton(title: title(model), trashKey: trashKey) {
                            await clean(model, Set(going(model).map(\.path)), emptyTrash: false)
                        }
                    } else {
                        // Under another number: a plain button, and Return stays with the main one.
                        Button(title(model)) { Task { await clean(model, Set(going(model).map(\.path)), emptyTrash: false) } }
                            .modifier(KeyMark(key: trashKey ? KeyboardShortcut(.delete, modifiers: .command) : nil))
                    }
                }
                .disabled(going(model).isEmpty)
            }
        case .cleaning:
            CleanPrimaryButton(title: L10n.t("Cleaning"), busy: true, progress: model.cleanProgress ?? .checking) {}
        case .undoing:
            QuietButton(title: L10n.t("Putting back"), busy: true) {}
        case .cleaned:
            if model.trashEmptied {
                CleanPrimaryButton(title: L10n.t("Scan again")) { await model.scan() }
            } else {
                HStack(spacing: Space.item) {
                    QuietButton(title: L10n.t("Undo"), undoKey: true) { await model.undo() }
                        .disabled(model.emptyingTrash)
                    // Quiet, with no Return key: Return never leads to deleting for good. The sheet asks first.
                    QuietButton(title: L10n.t("Empty Trash"), busy: model.emptyingTrash) {
                        question = .emptyTrash(recent: model.trashRecent) {
                            Task { trashProblem = await model.emptyTrash(confirmed: true).problem }
                        }
                    }
                    .disabled(model.emptyingTrash)
                }
            }
        case .undone:
            // Always a way on: what could not go back may never go back (an app made a new copy in its place), so
            // Undo again is the quiet link under this (`UndoAgain`), never the only button.
            CleanPrimaryButton(title: L10n.t("Scan again")) { await model.scan() }
        }
    }
}

/// Every path the engine would not touch, with its reason. Refusals are never silent.
struct RefusalList: View {
    var refusals: [Refusal]
    var limit = 6

    var body: some View {
        if !refusals.isEmpty {
            VStack(alignment: .leading, spacing: Space.line) {
                Text(L10n.t("%@ left alone:", itemCount(refusals.count)))
                ForEach(refusals.prefix(limit), id: \.path) { r in
                    HStack(alignment: .firstTextBaseline, spacing: Space.pair) {
                        Text((r.path as NSString).lastPathComponent).foregroundStyle(Look.ink)
                        Text(r.plainReason).lineLimit(1).truncationMode(.tail)
                    }
                    .help(r.path)
                    .contextMenu { FileActions(path: r.path) }
                }
                if refusals.count > limit {
                    Text(L10n.t("and %lld more", refusals.count - limit))
                }
            }
            .font(Type.small)
            .foregroundStyle(Look.muted)
        }
    }
}

/// Asked once, after the first clean that moved something. Yes: open at login with the menu bar item.
/// No: never asked again.
struct KeepAnEyeAsk: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        LabeledContent {
            HStack(spacing: Space.pair) {
                Button(L10n.t("No thanks")) { app.keep.answerLogin(false) }
                Button(L10n.t("Turn on")) { app.keep.answerLogin(true) }
            }
        } label: {
            Text(L10n.t("Open LightMac at login?"))
            Text(L10n.t("It waits in the menu bar, where you can see what can go. It never cleans by itself."))
        }
    }
}
