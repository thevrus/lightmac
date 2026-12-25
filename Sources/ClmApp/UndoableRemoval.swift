import CleanExec
import CleanKit
import SwiftUI

/// A page that moves what was ticked to the Trash and can put it back: the same words and the same Undo on every one.
@MainActor protocol UndoableRemoval: AnyObject {
    /// The last press of the page's button, until the page looks again.
    var removed: RemovalRecord? { get }
    /// What its Undo put back.
    var undone: UndoResult? { get }
    /// What Undo would put back now.
    var undoable: RemovalRecord? { get }
    var working: Bool { get }
    func undo() async
    /// "3 items", or what this page calls them.
    func putBackCount(_ count: Int) -> String
}

extension UndoableRemoval {
    func putBackCount(_ count: Int) -> String { itemCount(count) }

    var canUndo: Bool { undoable != nil && !working }

    /// The toast after the button. Nil when nothing moved: the list then says what stayed.
    var movedLine: String? {
        guard let removed, !removed.moved.isEmpty else { return nil }
        return "Moved \(removed.bytes.bytesText) to the Trash"
    }

    /// The toast after Undo. Nil when nothing came back.
    var undoneLine: String? {
        guard let undone, !undone.restored.isEmpty else { return nil }
        return undone.failed.isEmpty ? "Put back \(putBackCount(undone.restored.count))" : Removals.undoneTitle(undone)
    }

    /// What the last press could not move, or could not put back: one line over the list, with its reasons a click away.
    var stayed: [Refusal] { undone?.failed ?? removed?.refused ?? [] }
    var stayedTitle: String { undone == nil ? L10n.t("Left alone") : L10n.t("Couldn’t Put Back") }
}

extension View {
    /// The toast at the foot of the page for a removal that just landed, or its undo, and Command Z. The list stays.
    /// `keyOn`: false while a search is typed, where Command Z is the text's.
    func undoToast(_ model: some UndoableRemoval, overBar: Bool, keyOn: Bool = true) -> some View {
        modifier(UndoToast(model: model, overBar: overBar, keyOn: keyOn))
    }
}

private struct UndoToast<Model: UndoableRemoval>: ViewModifier {
    var model: Model
    var overBar: Bool
    var keyOn: Bool
    @State private var success: SuccessNotice?

    func body(content: Content) -> some View {
        content
            .successToast($success, overBar: overBar)
            .onChange(of: model.removed?.id) { old, id in
                // Looked again: nothing here to undo any more.
                if id == nil { success = nil }
                guard id != nil, id != old, let line = model.movedLine else { return }
                success = SuccessNotice(text: line, undo: { @MainActor in _ = Task { await model.undo() } })
            }
            .onChange(of: model.undone == nil) {
                if let line = model.undoneLine { success = SuccessNotice(text: line) }
            }
            .undoKey(when: model.canUndo && keyOn) { await model.undo() }
    }
}
