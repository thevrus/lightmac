// Apps > Tools on a scripted brew. Nothing here runs brew.
import BrewKit
import Foundation
import Testing

@testable import ClmApp

@MainActor private func model(_ tools: [BrewTool] = FakeBrewTools.list()) -> (BrewToolsModel, ScriptedToolsBrew) {
    let brew = ScriptedToolsBrew(tools: tools)
    let m = BrewToolsModel(
        tools: HomebrewTools(brew: brew, prefix: "/opt/homebrew") { t, _ in
            let o = tools.first { $0.name == t.name }
            return (o?.bytes, o?.lastRun)
        })
    return (m, brew)
}

@MainActor @Test func toolsAreGroupedByLastRunAndPartsAreFolded() async {
    let (m, _) = model()
    await m.load()
    #expect(m.sections.map(\.title) == ["Not used in 3 months", "Used lately", "No command to run"])
    #expect(m.sections[0].tools.map(\.name) == ["ffmpeg", "imagemagick"])
    #expect(m.sections[1].tools.map(\.name) == ["postgresql@16", "ripgrep"])
    #expect(m.sections[2].tools.map(\.name) == ["openssl@3"])
    #expect(m.partsLine == "2 more came along as parts of these")
    m.search = "grep"
    #expect(m.sections.flatMap(\.tools).map(\.name) == ["ripgrep"])
}

@MainActor @Test func aRowSaysUpdateAvailableOnlyWithoutAnUpdateButton() async throws {
    let (m, _) = model()
    await m.load()
    let old = try #require(m.all.first { $0.outdated && $0.retired == nil })
    #expect(m.bits(old).last?.text == "Update available")
    #expect(!m.bits(old, offersUpdate: true).contains { $0.text == "Update available" })
    #expect(!m.size(old).isEmpty && !m.bits(old).contains { $0.text == m.size(old) }, "the size has its own column")
}

@MainActor @Test func removeAsksNamingEverythingThatGoesThenRunsOnlyThat() async throws {
    let (m, brew) = model()
    await m.load()
    let ffmpeg = try #require(m.all.first { $0.name == "ffmpeg" })
    await m.ask(ffmpeg)
    let q = try #require(m.question)
    // lame stays: imagemagick needs it.
    #expect(q.rows.map(\.path) == ["ffmpeg", "x264"])
    #expect(q.message.contains("for good"))
    #expect(brew.calls.allSatisfy { $0.first == "info" })
    await m.remove(q.rows.map(\.path))
    #expect(brew.calls.filter { $0.first != "info" } == [["uninstall", "--formula", "--force", "ffmpeg", "x264"]])
    #expect(!m.all.contains { $0.name == "ffmpeg" || $0.name == "x264" })
    #expect(m.all.contains { $0.name == "lame" })
    let toast = try #require(m.success)
    #expect(toast.text.hasPrefix("Removed ffmpeg and 1 part"))
    // Undo in the toast reinstalls.
    await m.reinstall("ffmpeg")
    #expect(brew.calls.filter { $0.first != "info" }.last == ["install", "--formula", "ffmpeg"])
    #expect(m.all.contains { $0.name == "ffmpeg" })
}

@MainActor @Test func aToolOthersNeedIsNeverOffered() async throws {
    var tools = FakeBrewTools.list()
    tools[2].onRequest = true  // lame, needed by ffmpeg and imagemagick
    let (m, brew) = model(tools)
    await m.load()
    let lame = try #require(m.all.first { $0.name == "lame" })
    #expect(m.usedBy(lame) == ["ffmpeg", "imagemagick"])
    await m.ask(lame)
    #expect(m.question == nil)
    #expect(m.failure?.contains("ffmpeg and imagemagick need it") == true)
    #expect(!brew.calls.contains { $0.first == "uninstall" })
}

@MainActor @Test func aRunningServiceAndABusyHomebrewStopIt() async throws {
    let (m, brew) = model()
    await m.load()
    m.serviceRuns = { $0 == "postgresql@16" }
    await m.ask(try #require(m.all.first { $0.name == "postgresql@16" }))
    #expect(m.question == nil && m.failure?.contains("runs in the background") == true)
    m.failure = nil
    m.isBrewBusy = { true }
    await m.ask(try #require(m.all.first { $0.name == "ripgrep" }))
    #expect(m.question == nil && m.failure != nil)
    await m.remove(["ripgrep"])
    #expect(!brew.calls.contains { $0.first == "uninstall" })
}

@MainActor @Test func lastRunWords() {
    let (m, _) = model()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    m.now = { now }
    func t(_ installed: Double, _ ran: Double?) -> BrewTool {
        BrewTool(
            name: "x", desc: "", version: "1", installedAt: now.addingTimeInterval(-installed * 86400), onRequest: true,
            lastRun: ran.map { now.addingTimeInterval(-$0 * 86400) })
    }
    #expect(m.runText(t(10, 10))?.hasPrefix("Not run since ") == true)
    #expect(m.runText(t(10, 0.2)) == "Ran today")
    #expect(m.runText(t(100, 40)) == "Ran 40 days ago")
    #expect(m.runText(t(900, 500)) == "Ran over a year ago")
    #expect(m.runText(t(10, nil)) == nil)
}

@MainActor @Test func pinnedToolsAndPinnedPartsStay() async throws {
    var tools = FakeBrewTools.list()
    tools[0].pinned = true  // ffmpeg
    let (m, brew) = model(tools)
    await m.load()
    await m.ask(try #require(m.all.first { $0.name == "ffmpeg" }))
    #expect(m.question == nil && m.failure?.contains("pinned") == true)
    m.failure = nil
    var partPinned = FakeBrewTools.list()
    partPinned[1].pinned = true  // x264
    let (m2, _) = model(partPinned)
    await m2.load()
    await m2.ask(try #require(m2.all.first { $0.name == "ffmpeg" }))
    #expect(try #require(m2.question).rows.map(\.path) == ["ffmpeg"])
    #expect(!brew.calls.contains { $0.first == "uninstall" })
}

/// The question was answered on an old list: something installed since needs the part. Nothing runs.
@MainActor @Test func aListChangedSinceTheQuestionRunsNothing() async throws {
    let start = FakeBrewTools.list()
    let (m, brew) = model(start)
    await m.load()
    await m.ask(try #require(m.all.first { $0.name == "ffmpeg" }))
    let q = try #require(m.question)
    brew.replace(start + [BrewTool(name: "handbrake", desc: "", version: "1", onRequest: true, dependencies: ["x264"])])
    await m.remove(q.rows.map(\.path))
    #expect(!brew.calls.contains { $0.first == "uninstall" })
    #expect(m.failure?.contains("Nothing was removed") == true)
}

@MainActor @Test func servicesThatCannotBeReadOrStartAtLoginStopIt() async throws {
    var tools = FakeBrewTools.list()
    tools[1].hasService = true  // x264, a part ffmpeg would take
    let (m, brew) = model(tools)
    await m.load()
    m.serviceRuns = { _ in nil }
    await m.ask(try #require(m.all.first { $0.name == "ffmpeg" }))
    #expect(m.question == nil && m.failure?.contains("could not be read") == true)
    m.serviceRuns = { $0 == "x264" }
    await m.ask(try #require(m.all.first { $0.name == "ffmpeg" }))
    #expect(m.question == nil && m.failure?.contains("x264 runs in the background") == true)
    #expect(!brew.calls.contains { $0.first == "uninstall" })
}

@MainActor @Test func aFailedRunSaysWhatReallyWent() async throws {
    let brew = ScriptedToolsBrew(tools: FakeBrewTools.list())
    brew.actionStatus = 1
    let m = BrewToolsModel(tools: HomebrewTools(brew: brew, prefix: "/opt/homebrew"))
    await m.load()
    await m.ask(try #require(m.all.first { $0.name == "ripgrep" }))
    await m.remove(try #require(m.question).rows.map(\.path))
    #expect(m.success == nil)
    #expect(m.failure?.hasPrefix("Nothing was removed. Homebrew said:") == true)
}

@MainActor @Test func theQuestionIsHonestAboutTheWayBack() {
    #expect(BrewToolsModel.wayBack(BrewTool(name: "x", desc: "", version: "1", onRequest: true))?.contains("newest version") == true)
    #expect(
        BrewToolsModel.wayBack(BrewTool(name: "x", desc: "", version: "1", onRequest: true, retired: .disabled))?.contains("can’t") == true)
    #expect(BrewToolsModel.wayBack(BrewTool(name: "me/tap/x", desc: "", version: "1", onRequest: true))?.contains("trust") == true)
}
