import CleanKit
import SwiftUI
import Testing

@testable import ClmApp

@MainActor @Test func onlyTheTabsOfTheSectionOnScreenAreKept() {
    let app = AppModel(services: .fakes())
    app.go(.uninstall)
    app.go(.install)
    app.pick(.install)
    #expect(app.kept == [.uninstall, .install])
    app.go(.clean)
    #expect(app.kept.isEmpty)
    app.go(.startup)
    #expect(app.kept.isEmpty, "Startup is a More page, outside Apps")
    app.go(.updates)
    #expect(app.kept == [.updates])
}

/// What a page would present, as its model holds it.
private final class Asked: @unchecked Sendable {
    var sheet = true
    var question: String? = "Move it to the Trash?"
}

@MainActor @Test func aKeptPageOutOfSightCannotPresentItsSheet() {
    let asked = Asked()
    let sheet = Binding(get: { asked.sheet }, set: { asked.sheet = $0 })
    let question = Binding(get: { asked.question }, set: { asked.question = $0 })
    #expect(!sheet.onScreen(false).wrappedValue)
    #expect(question.onScreen(false).wrappedValue == nil)
    // It waits, and shows once the page is on screen again.
    #expect(asked.sheet && asked.question != nil)
    #expect(sheet.onScreen(true).wrappedValue && question.onScreen(true).wrappedValue == "Move it to the Trash?")
    // Closing it on screen clears it in the model.
    question.onScreen(true).wrappedValue = nil
    #expect(asked.question == nil)
}
