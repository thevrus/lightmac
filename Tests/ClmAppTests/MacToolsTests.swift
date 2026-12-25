// Internet Speed and Eject All Disks: what networkQuality's output becomes, and the words each tool leaves behind.

import Foundation
import Testing

@testable import ClmApp

@Test func speedResultReadsNetworkQualityOutput() throws {
    let json = #"{"dl_throughput": 312000000, "ul_throughput": 41000000, "responsiveness": 900, "base_rtt": 18}"#
    let result = try #require(SpeedResult.parse(Data(json.utf8)))
    #expect(result == SpeedResult(down: 312_000_000, up: 41_000_000, rpm: 900))
    #expect(result.figures == "↓ 312 Mbps  ↑ 41 Mbps")
    #expect(result.verdict == "Very fast.")
}

@Test func noDownloadFigureMeansNoResult() {
    #expect(SpeedResult.parse(Data(#"{"ul_throughput": 1000}"#.utf8)) == nil)
    #expect(SpeedResult.parse(Data(#"{"dl_throughput": 0}"#.utf8)) == nil)
    #expect(SpeedResult.parse(Data("not json".utf8)) == nil)
}

@Test func theVerdictSaysWhatTheSpeedIsGoodFor() {
    #expect(SpeedResult(down: 3_000_000, up: 1_000_000, rpm: 600).verdict.hasPrefix("Slow"))
    #expect(SpeedResult(down: 3_000_000, up: 1_000_000, rpm: 600).figures == "↓ 3.0 Mbps  ↑ 1.0 Mbps")
    #expect(SpeedResult(down: 50_000_000, up: 10_000_000, rpm: 120).verdict.hasSuffix("Video calls may lag."))
}

@MainActor @Test func ejectSaysWhatHappened() {
    #expect(QuickTools.ejectWords(EjectResult(ejected: 0)) == "No disks to eject")
    #expect(QuickTools.ejectWords(EjectResult(ejected: 2)).hasPrefix("Ejected 2 disks"))
    #expect(QuickTools.ejectWords(EjectResult(ejected: 0, busy: "Backup")).contains("“Backup” is in use"))
}

@MainActor @Test func aSpeedTestKeepsItsFiguresAndToastsTheVerdict() async {
    let tools = QuickTools(desktop: .inMemory(), mac: .inMemory())
    tools.testSpeed()
    #expect(tools.testingSpeed)
    while tools.testingSpeed { await Task.yield() }
    #expect(tools.speed?.figures == "↓ 312 Mbps  ↑ 41 Mbps")
    #expect(tools.notice?.text.contains("Very fast.") == true)
}

@MainActor @Test func aFailedSpeedTestSaysSoAndKeepsNoFigures() async {
    let tools = QuickTools(desktop: .inMemory(), mac: .inMemory(speed: nil))
    tools.testSpeed()
    while tools.testingSpeed { await Task.yield() }
    #expect(tools.speed == nil && tools.failure != nil)
}

/// Up and Down keep the column, and a shorter row takes its last tile, across the gap between two groups.
@MainActor @Test func downKeepsTheColumnAcrossGroups() {
    let tool = { (id: String) in ToolsView.Tool(id: id, symbol: "", hue: Hue.blue, title: id, line: "") {} }
    let groups = [
        ToolsView.Group(title: "Quick", tools: ["a", "b", "c", "d", "e"].map(tool)),
        ToolsView.Group(title: "More", tools: ["f", "g"].map(tool)),
    ]
    let rows = ToolsView.rows(groups, columns: 4)
    #expect(rows == [["a", "b", "c", "d"], ["e"], ["f", "g"]])
    #expect(ToolsView.vertical(1, in: rows, from: "b") == "e")
    #expect(ToolsView.vertical(1, in: rows, from: "e") == "f")
    #expect(ToolsView.vertical(-1, in: rows, from: "g") == "e")
    #expect(ToolsView.vertical(1, in: rows, from: "g") == "g", "the last row stays put")
    #expect(ToolsView.vertical(1, in: rows, from: nil) == "a")
}
