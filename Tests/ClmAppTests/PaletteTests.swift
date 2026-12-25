import Foundation
import Testing

@testable import ClmApp

/// The command bar reaches every place and the safe commands, and nothing else: no entry's words are the
/// words of a removal or an install, so Command K can never move a file. The actions are never run here.
/// A place may share a verb's name (the Uninstall page), but then its hint names its section: it goes there.
@MainActor @Test func theCommandBarOnlyOpensPages() {
    let app = layoutApp(.fakes)
    let entries = PaletteEntries.make(app) {}
    #expect(!entries.isEmpty, "the bar has places to go")
    let actions = ["move to", "to trash", "update all", "quit and", "stop starting", "delete", "remove"]
    for entry in entries {
        for phrase in actions {
            #expect(!entry.title.lowercased().contains(phrase), "\(entry.title) reads like an action")
        }
        if ["uninstall", "install"].contains(where: { entry.title.lowercased().contains($0) }) {
            #expect(
                ["Apps", "Clean", "Space", "Tidy Up", "Status", "Startup"].contains(entry.hint),
                "\(entry.title) is a place (its section is its hint), not the action")
        }
    }
    // Every section, Ask, History and the one safe doing are there.
    for title in ["Clean", "Apps", "Space", "Tidy Up", "Status", "Startup", "Ask AI", "History", "Scan"] {
        #expect(entries.contains { $0.title == title }, "\(title) is in the bar")
    }
    // Ids are stable, so the last thing used can come first next time.
    #expect(Set(entries.map(\.id)).count == entries.count, "every entry has its own id")
}

/// Uninstall an App lists the apps, and picking one only opens Uninstall on it: found, ticked, nothing removed.
@MainActor @Test func uninstallAnAppOnlyOpensItsPage() async {
    let app = layoutApp(.fakes)
    await app.uninstall.load()
    let before = app.uninstall.apps.map(\.path)
    guard let entry = PaletteEntries.make(app, openReport: {}).first(where: { $0.id == "uninstall-app" }),
        let children = entry.children?(""), let first = children.first
    else {
        Issue.record("Uninstall an App lists the apps")
        return
    }
    #expect(children.count == before.count)
    first.action()
    #expect(app.uninstall.apps.map(\.path) == before, "no app was removed")
    #expect(app.batch.ticked.contains(first.file), "the picked app is ticked, one press from its question")
}

@Test func theBarRanksAPrefixFirstAndNeedsEveryWord() {
    let entries = ["Startup", "Clean Up", "Updates", "What a fresh Mac wouldn’t have"].map {
        PaletteEntry(id: $0, title: $0, group: "Go to")
    }
    let up = PaletteSearch.rank(entries, by: "up")
    #expect(up.map(\.title) == ["Updates", "Clean Up", "Startup"], "whole prefix, then a word start, then inside a word")
    #expect(up.allSatisfy { $0.group == "3 results" })
    #expect(PaletteSearch.rank(entries, by: "fresh wouldn't").map(\.title) == ["What a fresh Mac wouldn’t have"])
    #expect(PaletteSearch.rank(entries, by: "clean zzz").isEmpty, "every word must match")
}
