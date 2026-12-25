// Tools as modules: the registry, not the switches, gives a module's tab its section, title, page and Ask words, and
// a module left out of it is gone everywhere. Each test sets the registry it needs, so it holds with any default list.
// Fakes only.
import Foundation
import Testing

@testable import CleanKit
@testable import ClmApp

private let withDuplicates: [any LightModule] = [DuplicatesModule(), ToolsModule()]

@Test func theRegistryGivesDuplicatesItsSectionAndTitle() throws {
    try Modules.$all.withValue(withDuplicates) {
        let module = try #require(Tab.duplicates.module)
        #expect(module is DuplicatesModule)
        #expect(Tab.duplicates.area == .storage && Tab.duplicates.title == "Duplicates")
        #expect(Area.storage.tabs == [.folders, .duplicates, .systemData, .developer], "its place follows Tab’s case order")
    }
}

@Test func everyTabHasASectionAndEachModuleItsOwnTab() {
    Modules.$all.withValue(withDuplicates) {
        let tabs = Modules.all.map(\.tab)
        #expect(Set(tabs).count == tabs.count, "one module per tab")
        for tab in Tab.allCases { #expect(tab.area != nil, "\(tab)") }
    }
}

@Test func asksWordsForDuplicatesAreTheModules() {
    Modules.$all.withValue(withDuplicates) {
        #expect(AskModel.status(.duplicates) == "Comparing your files")
        let button = AskModel.button(.duplicates)
        #expect(button?.title == "Review Duplicates…")
        #expect(button?.help == "Opens Duplicate files and asks about the copies selected there.")
    }
}

@MainActor @Test func openingDuplicatesFromAnAnswerOpensItsQuestion() {
    Modules.$all.withValue(withDuplicates) {
        let app = layoutApp(.fakes)
        app.place = .ask
        app.open(.duplicates)
        #expect(app.tab == .duplicates && app.duplicates.proposing)
        #expect(app.tabs.contains(.duplicates))
    }
}

@MainActor @Test func duplicatesLineBesideCleanComesFromItsModuleInItsPlace() {
    Modules.$all.withValue(withDuplicates) {
        let rows = layoutApp(.fakes()).besideClean
        let at = rows.firstIndex { $0.spot == Spot(place: .tab(.duplicates)) }
        let orphans = rows.firstIndex { $0.text == "Left behind by deleted apps" }
        let fresh = rows.firstIndex { $0.text == "What a fresh Mac wouldn’t have" }
        #expect(at != nil && orphans != nil && fresh != nil)
        if let at, let orphans, let fresh { #expect(orphans < at && at < fresh, "after deleted apps, before a fresh Mac") }
    }
}

@MainActor @Test func aModuleLeftOutOfTheRegistryIsGoneEverywhere() async {
    await Modules.$all.withValue([]) {
        #expect(Tab.duplicates.module == nil && Tab.duplicates.area == nil)
        #expect(!Area.allCases.flatMap(\.tabs).contains(.duplicates))
        #expect(Area.storage.tabs == [.folders, .systemData, .developer])
        #expect(AskModel.button(.duplicates) == nil, "no button")

        let app = layoutApp(.fakes())
        app.go(.folders)
        app.go(.duplicates)
        #expect(app.tab == .folders, "go refuses it")
        app.place = .ask
        app.open(.duplicates)
        #expect(app.place == .ask, "an answer’s step opens nothing")
        #expect(!app.besideClean.contains { $0.spot == Spot(place: .tab(.duplicates)) }, "no line beside Clean")

        await app.ask.ask("do I have duplicate files?")
        let turn = app.ask.turns.last
        #expect(turn?.next != .duplicates, "never suggested")
        #expect(turn?.status != "Comparing your files")
    }
}

/// A tripwire, not a guarantee: modules may not delete files themselves, removal goes through CleanExec (Trash,
/// journal, Undo). The sources outside CleanExec are read for the usual deletion and move calls and for `rm` launched as
/// a process. A route this misses (another API, a built string) is still possible; review is the backstop. The few
/// allowed call sites remove our own caches or temp copies and are listed one by one.
@Test func deletionCallsOutsideCleanExecTripTheWire() throws {
    let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources")
    let calls = [
        "removeItem(", "trashItem(", "moveItem(", "recycle(", "unlink(", "unlinkSync(", "rmdir(", "removefile(",
        "\"/bin/rm\"", "[\"rm\"", "\"/usr/bin/env\", \"rm\"",
    ]
    // File, and the call as written on its line.
    let allowed: Set<String> = [
        "BrewKit/APICache.swift: removeItem(at: tag)",  // its own etag file in its cache folder
        "BrewKit/HomebrewPkg.swift: removeItem(at: folder)",  // its own temp folder of downloads
        "ClmApp/AgentTools.swift: isOurs(ownLink, part) && unlink(ownLink)",  // its own link to clm or the skill
        "CleanKit/ToolConfigs.swift: unlink(temp)",  // its own temp copy, never the user's file
    ]
    var found: [String] = []
    let files = FileManager.default.enumerator(atPath: sources.path)?.compactMap { $0 as? String } ?? []
    for file in files.sorted() where file.hasSuffix(".swift") && !file.hasPrefix("CleanExec/") {
        let text = try String(contentsOf: sources.appendingPathComponent(file), encoding: .utf8)
        for line in text.split(separator: "\n") where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
            for call in calls where line.contains(call) {
                if allowed.contains(where: { $0.hasPrefix(file + ": ") && line.contains($0.dropFirst(file.count + 2)) }) { continue }
                found.append("\(file): \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
    }
    #expect(found.isEmpty, "delete through CleanExec instead: \(found)")
}

/// A tripwire like the one above: LightMac quits an app by asking it (Not used lately, Quit and Update). The one force
/// quit is Status's, behind its confirmation in ActivityServices; no source reads IOReport, and `kill` is allowed only
/// where we stop a child process we launched ourselves.
@Test func noSourceForcesAnAppToQuit() throws {
    let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources")
    let calls = ["forceTerminate(", "IOReport", "kill(", "SIGKILL"]
    // Files that signal only the processes they started (a command, brew, an unpacker), and the calls they may use.
    let ownChildren: Set = ["CleanKit/CommandRunner.swift", "BrewKit/BrewRunner.swift", "BrewKit/Unpackers.swift"]
    let mayUse: Set = ["kill(", "SIGKILL"]
    // Status's Force Quit: the quitter's one forced close, reached only after the user confirms. Its count and its
    // path are held by `forceQuitLivesOnlyBehindConfirmation` in ActivityModelTests.
    let confirmed = (file: "ClmApp/ActivityServices.swift", call: "forceTerminate(")
    // Status's Force Quit for a row that is not an app: ends only the person's own processes, also only after the
    // user confirms. Its rules and its one caller are held by ForceQuitTests and `forceQuitLivesOnlyBehindConfirmation`.
    let ending = (file: "ClmApp/ProcessEnding.swift", calls: Set(["kill(", "SIGKILL"]))
    var found: [String] = []
    let files = FileManager.default.enumerator(atPath: sources.path)?.compactMap { $0 as? String } ?? []
    #expect(files.count > 50, "the sources are where this test looks")
    for file in files.sorted() where file.hasSuffix(".swift") {
        let text = try String(contentsOf: sources.appendingPathComponent(file), encoding: .utf8)
        for line in text.split(separator: "\n") where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
            for call in calls
            where line.contains(call) && !(ownChildren.contains(file) && mayUse.contains(call))
                && !(file == confirmed.file && call == confirmed.call)
                && !(file == ending.file && ending.calls.contains(call))
            {
                found.append("\(file): \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
    }
    #expect(found.isEmpty, "ask the app to quit instead: \(found)")
}
