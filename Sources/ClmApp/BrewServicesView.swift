import BrewKit
import SwiftUI

/// Homebrew services: the last group of the Startup list. One plain group of rows; Stop, Start and Restart ask
/// first (the alert is Startup's, over the model); services started as admin have no buttons.
struct BrewServicesGroup: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let model = app.brewServices
        VStack(alignment: .leading, spacing: Space.item) {
            HStack(spacing: Space.pair) {
                SectionHeader(title: "Homebrew services")
                Spacer(minLength: Space.item)
                // Read again by the page's one refresh, in its header.
                if model.loading { Spinner() }
            }
            Text(model.intro).detail().reading()
            if model.loading && model.state == nil { Waiting("Reading") }
            if let line = model.failure { Text(line) }
            if let line = model.emptyLine { Text(line) }
            if let line = model.message { Caution(line).textSelection(.enabled) }
            ForEach(model.rows) { row in
                LabeledContent {
                    HStack(spacing: Space.pair) {
                        if model.acting == row.name { Spinner() }
                        ForEach(row.actions, id: \.self) { action in
                            Button(action.title) { model.ask(action, row.name) }.disabled(model.acting != nil)
                        }
                    }
                } label: {
                    Text(row.name)
                    Text(row.detail)
                    if let note = row.adminNote { Text(note) }
                }
            }
        }
    }
}
