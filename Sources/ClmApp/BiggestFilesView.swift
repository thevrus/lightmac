import CleanKit
import SwiftUI

/// Biggest files, the second list of Folders: one row per file with where it is and when it was last opened. A file in
/// a folder LightMac never touches (Documents, Movies) opens in Finder instead of offering the Trash.
struct BiggestFilesView: View {
    var model: BiggestFilesModel

    var body: some View {
        @Bindable var mover = model.mover
        Group {
            if model.phase == .idle { front } else { list }
        }
        .listPage(shown: mover.moved != nil) {
            if let moved = mover.moved {
                BarNote(L10n.t("Moved %@ to the Trash", moved.bytes.bytesText)).settles()
                Spacer()
                QuietButton(title: L10n.t("Undo"), busy: mover.moving, undoKey: true) { await mover.undo() }
            }
        }
        .page(L10n.t("Biggest files")) {
            if model.phase != .idle {
                RefreshButton(title: L10n.t("Check again"), busy: model.phase == .looking || mover.moving) { await model.look() }
            }
        }
        .sheet(item: $mover.question) { ConfirmSheet(question: $0) }
        .failureAlert($mover.failure)
    }

    private var front: some View {
        VStack(spacing: Space.item) {
            Text(L10n.t("Find your biggest files")).font(Type.hero).foregroundStyle(Look.warmInk)
                .accessibilityAddTraits(.isHeader)
            Text(BiggestFilesModel.scope).foregroundStyle(Look.cleanMuted)
                .fixedSize(horizontal: false, vertical: true).heroLine()
            CleanPrimaryButton(title: L10n.t("Find files")) { await model.look() }.padding(.top, Space.line)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private var list: some View {
        List {
            Group {
                if model.phase == .loaded {
                    Section {
                        Text(model.headline).lineLimit(1).help(BiggestFilesModel.scope)
                        ForEach(model.limits, id: \.self) { Text($0).detail() }
                    }
                    Section {
                        ForEach(model.files.prefix(BiggestFilesModel.shown)) { BigFileRow(file: $0, model: model) }
                    }
                }
            }
            .noRules()
        }
        .table()
        .moves(with: model.files.count)
        .pageWaits(model.phase == .looking ? L10n.t("Looking for big files") : nil) {
            QuietButton(title: L10n.t("Stop")) { model.stop() }
        }
    }
}

private struct BigFileRow: View {
    var file: BigFile
    var model: BiggestFilesModel

    var body: some View {
        HStack(spacing: Space.item) {
            FileIcon(path: file.path, isFolder: false, size: Look.fileIcon)
            FileWords(
                name: file.name, place: BiggestFilesModel.place(file),
                note: BiggestFilesModel.note(file), size: file.bytes.bytesText, path: file.path)
            button.rowActions()
        }
    }

    @ViewBuilder private var button: some View {
        if file.movable {
            Button(L10n.t("Move to Trash…")) { model.ask(file) }.disabled(model.mover.moving)
        } else {
            Button(L10n.t("Show in Finder")) { Finder.reveal(file.path) }
                .help(L10n.t("LightMac never moves files from this folder. You can remove it in Finder."))
        }
    }
}
