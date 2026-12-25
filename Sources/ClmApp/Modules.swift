import CleanKit
import SwiftUI

// A tool of the app as one value: its tab, its section, its page and the few places it reaches into Ask and Review. Adding,
// swapping or turning off a tool is one line in `Modules.all`.
//
// A module never deletes files itself: removal goes through CleanExec (Trash, journal, Undo). A test reads the sources
// for direct deletion calls.

/// One tool of the app. Hooks it does not need keep their defaults.
protocol LightModule: Sendable {
    /// Its tab; the raw value is the stable link name. A module's tab has no case in `Tab`'s switches.
    var tab: Tab { get }
    /// The sidebar section whose toolbar lists it.
    var area: Area { get }
    var title: String { get }
    /// An SF Symbol, for a place that shows one. The toolbar shows titles only.
    var symbol: String { get }
    @MainActor func isAvailable(in app: AppModel) -> Bool
    @MainActor func page() -> AnyView

    var ask: ModuleAsk? { get }
    @MainActor func attach(to app: AppModel)
    /// Opens it from an Ask answer. Starts, ticks and moves nothing.
    @MainActor func open(in app: AppModel)
    @MainActor func besideClean(in app: AppModel) -> BesideClean?
}

struct ModuleAsk: Sendable {
    var route: AskRoute
    var status: String
    var step: AskNextStep
    var button: String
    var help: String
}

extension LightModule {
    @MainActor func isAvailable(in app: AppModel) -> Bool { true }
    var ask: ModuleAsk? { nil }
    @MainActor func attach(to app: AppModel) {}
    @MainActor func open(in app: AppModel) { app.go(tab) }
    @MainActor func besideClean(in app: AppModel) -> BesideClean? { nil }
}

/// The tools built as modules. The toolbar order is `Tab`'s case order. Remove a line and the tool is gone: no tab, no
/// page, no Ask button, no line beside Clean.
enum Modules {
    /// A task local, so a test can run with another list (`Modules.$all.withValue([]) { … }`) without touching others.
    @TaskLocal static var all: [any LightModule] = [
        DuplicatesModule(),
        ToolsModule(),
    ]

    static func module(for tab: Tab) -> (any LightModule)? { all.first { $0.tab == tab } }
    static func module(for route: AskRoute) -> (any LightModule)? { all.first { $0.ask?.route == route } }
    static func module(for step: AskNextStep) -> (any LightModule)? { all.first { $0.ask?.step == step } }
}
