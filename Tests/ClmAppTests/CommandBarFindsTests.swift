@testable import CleanKit
import Foundation
import Testing

@testable import ClmApp

/// What people say instead of a page's name finds the page: "disk full" is Clean, "delete app" is Apps.
@MainActor @Test func theBarUnderstandsPlainWords() {
    let app = layoutApp(.fakes)
    let entries = PaletteEntries.make(app) {}
    #expect(PaletteSearch.rank(entries, by: "disk full").first?.id == "go-clean")
    #expect(PaletteSearch.rank(entries, by: "delete app").first?.id == "go-apps")
    #expect(PaletteSearch.rank(entries, by: "login items").first?.id == "go-startup")
    #expect(PaletteSearch.rank(entries, by: "battery").first?.id == "go-activity")
    // Keywords find; they are never shown.
    #expect(entries.allSatisfy { !$0.trailing.contains("junk") })
}

/// Typing an app's name finds the app and what Clean found of it, under the places. Picking one opens its page,
/// narrowed to what was typed: nothing is removed.
@MainActor @Test func theBarFindsThingsOnTheMac() async {
    let app = layoutApp(.fakes)
    await app.uninstall.load()
    await app.clean.scan()
    let before = app.uninstall.apps.map(\.path)
    #expect(PaletteEntries.found(app, matching: "slack").contains { $0.group == "Apps" && $0.title == "Slack" }, "an app, by name")
    // An app's caches, by the folder they sit in.
    guard let cleanHit = PaletteEntries.found(app, matching: "gradle").first(where: { $0.group == "Clean found" }) else {
        Issue.record("what Clean found of Gradle is offered")
        return
    }
    cleanHit.action()
    #expect(app.clean.listSearch == "gradle", "the list opens narrowed to it")
    #expect(app.uninstall.apps.map(\.path) == before, "no app was removed")
    #expect(PaletteEntries.found(app, matching: "s").isEmpty, "one letter is too little to search the Mac")
}

/// The row under the pointer as the bar opens leads it, with looking and hiding only.
@MainActor @Test func theBarOffersThePointedItemFirst() {
    let app = layoutApp(.fakes)
    app.pointed = PointedFile(path: "~/Library/Caches/com.example", name: "Example cache")
    app.paletteOpen = true
    app.pointed = nil  // the bar covers the row a moment later
    let entries = PaletteEntries.make(app) {}
    #expect(entries.prefix(3).map(\.id) == ["item-finder", "item-look", "item-why"])
    #expect(!entries.contains { $0.id.hasPrefix("item-hide") }, "Hide changes what Clean takes: it stays on the row")
    #expect(entries.first?.group == "Example cache")
    entries.first { $0.id == "item-look" }?.action()
    #expect(app.previewURL?.path.hasSuffix("Library/Caches/com.example") == true)
}

/// A search narrows what Clean's lists show by name, folder or kind; empty shows everything.
@Test func cleanListsNarrowBySearch() {
    let items = [
        Fakes.item("Slack old data", "~/Library/Application Support/Slack", 0.6, .review, "leftovers", "app is gone"),
        Fakes.item("npm cache", "~/.npm", 1.0, .junk, "dev", "made again"),
    ]
    #expect(CleanModel.matching(items, "").count == 2)
    #expect(CleanModel.matching(items, " slack ").map(\.name) == ["Slack old data"])
    #expect(CleanModel.matching(items, ".npm").map(\.name) == ["npm cache"])
}
