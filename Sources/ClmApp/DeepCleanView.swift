import CleanKit
import SwiftUI

struct DeepCleanRow: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let model = app.deep, clean = app.clean
        if model.record != nil {
            LabeledContent {
                if model.canUndo { Button("Undo") { Task { await model.undo() } }.disabled(model.working || clean.isBusy) }
            } label: {
                Text(model.resultTitle)
                Text(model.resultNote)
            }
            if !model.notBack.isEmpty {
                Stayed(refusals: model.notBack, title: "Couldn’t Put Back")
            } else if let refused = model.record?.refused, !refused.isEmpty {
                Stayed(refusals: refused, title: "Left alone")
            }
        }
    }
}
