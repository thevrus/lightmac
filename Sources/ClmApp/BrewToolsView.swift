import BrewKit
import SwiftUI

/// Apps > Tools as a module: only on a developer's Mac with Homebrew.
struct ToolsModule: LightModule {
    var tab: Tab { .tools }
    var area: Area { .apps }
    var title: String { "Homebrew" }
    var symbol: String { "terminal" }

    @MainActor func isAvailable(in app: AppModel) -> Bool { app.showsDeveloper && app.brewTools.present }
    @MainActor func page() -> AnyView { AnyView(BrewToolsView()) }
}

/// The formulae the user asked Homebrew for, in three groups: not used in three months, used lately, and libraries with no
/// command. The parts they pulled in are one folded line. Each row: what it does, when it last ran, its size; Update when
/// Homebrew has a newer one, Remove… behind a question. A row another tool needs says so instead of offering Remove.
struct BrewToolsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pageActive) private var active
    @State private var partsOpen = false

    var body: some View {
        @Bindable var model = app.brewTools
        Shelves {
            if model.listing == nil {
                PageWaiting("Reading your Homebrew tools")
            } else if let line = model.failureLine {
                Caution(line)
            } else {
                if let total = model.totalLine, model.search.isEmpty { Text(total).detail() }
                if model.sections.isEmpty, !model.search.isEmpty { Text("No tool matches “\(model.search)”.").detail() }
                ForEach(model.sections) { section($0, model) }
                if let line = model.partsLine {
                    Fold(isOpen: $partsOpen) {
                        Text(model.partsNames).detail().textSelection(.enabled)
                    } label: {
                        Text(line).help("Homebrew installed these because the tools above need them. They go when nothing needs them.")
                    }
                }
            }
        }
        .moves(with: model.listing == nil)
        .listPage()
        .page("", subtitle: "") {
            RefreshButton(busy: model.loading || model.working) { await model.load() }
        }
        .pageSearch($model.search, prompt: "Search Homebrew Tools")
        .sheet(item: $model.question.onScreen(active)) { ConfirmSheet(question: $0) }
        .failureAlert($model.failure)
        .successToast($model.success)
        .task {
            await model.load()
            // The Update buttons come from the Updates list.
            await app.updates.load()
        }
    }

    private func section(_ s: BrewToolsModel.Section, _ model: BrewToolsModel) -> some View {
        VStack(alignment: .leading, spacing: Space.pair) {
            SectionHeader(title: s.title, count: s.tools.count) { EmptyView() }
            if let note = s.note { Text(note).detail() }
            RowStack {
                ForEach(s.tools) { tool in
                    AppLine(
                        icon: AppIcons.face(path: nil, token: tool.short, name: tool.name, tool: true), name: tool.name,
                        bits: model.bits(tool, offersUpdate: update(tool) != nil)
                    ) {
                        // The size, then its button, as on every list.
                        HStack(spacing: Space.item) {
                            Text(model.size(tool)).detail().monospacedDigit().lineLimit(1)
                            actions(tool, model)
                        }
                    }
                    .help(model.help(tool))
                    .contextMenu {
                        if let page = tool.homepage.flatMap(URL.init(string:)) {
                            Button("Open Website") { app.openURL(page) }
                        }
                    }
                }
            }
        }
    }

    private func update(_ tool: BrewTool) -> AppUpdate? {
        tool.outdated ? app.updates.tools.first { $0.key == "formula:" + tool.name } : nil
    }

    @ViewBuilder private func actions(_ tool: BrewTool, _ model: BrewToolsModel) -> some View {
        if model.acting.contains(tool.name) {
            Spinner(model.acting.first == tool.name ? "Working" : "")
        } else {
            if let update = update(tool) {
                AppButton("Update", app: tool.name) {
                    await app.updates.update([update])
                    await model.load()
                }
                .fixedSize(horizontal: true, vertical: false)
                .disabled(!app.updates.canUpdate || model.working)
            }
            let needers = model.usedBy(tool)
            if needers.isEmpty {
                AppButton("Remove…", app: tool.name, weight: .quiet) { await model.ask(tool) }
                    .fixedSize(horizontal: true, vertical: false)
                    .disabled(model.working)
            } else {
                Text("Needed by \(BrewToolsModel.list(needers))").detail()
                    .help("\(tool.name) stays while \(needers.joined(separator: ", ")) \(needers.count == 1 ? "is" : "are") installed.")
            }
        }
    }
}
