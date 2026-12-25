// Settings > Developers: links to `clm` and the skill. Temporary folders only.
import Foundation
import Testing

@testable import ClmApp

private struct Mac {
    let root: String
    let app: String
    var tools: AgentTools
    private let files = FileManager.default

    init(bin: Bool = true, app place: String = "Applications") throws {
        root = NSTemporaryDirectory() + "clmfm-agenttools-\(UUID().uuidString)"
        app = root + "/\(place)/LightMac.app"
        let skill = root + "/\(place)/" + AgentTools.skillEnd
        try files.createDirectory(atPath: app + "/Contents/MacOS", withIntermediateDirectories: true)
        try files.createDirectory(atPath: skill, withIntermediateDirectories: true)
        try "clm".write(toFile: app + "/Contents/MacOS/clm", atomically: true, encoding: .utf8)
        try "skill".write(toFile: skill + "/SKILL.md", atomically: true, encoding: .utf8)
        if bin { try files.createDirectory(atPath: root + "/bin", withIntermediateDirectories: true) }
        tools = AgentTools(home: root + "/home", command: app + "/Contents/MacOS/clm", skill: skill, folders: [root + "/bin"])
    }

    func put(_ text: String, at path: String) throws {
        try files.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try text.write(toFile: path, atomically: true, encoding: .utf8)
    }
    func link(_ path: String, to: String) throws {
        try files.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try files.createSymbolicLink(atPath: path, withDestinationPath: to)
    }
    func text(_ path: String) -> String? { try? String(contentsOfFile: path, encoding: .utf8) }
    func done() { try? files.removeItem(atPath: root) }
}

@Test func addingASkillBringsTheCommandAndRemovingTakesOnlyTheLinks() throws {
    let mac = try Mac()
    defer { mac.done() }
    #expect(AgentTools.Part.allCases.allSatisfy { mac.tools.state($0) == .missing })
    try mac.tools.add(.claude)
    let skill = mac.root + "/home/.claude/skills/lightmac"
    #expect(mac.tools.state(.claude) == .added(skill) && mac.text(skill + "/SKILL.md") == "skill")
    #expect(mac.tools.state(.command) == .added(mac.root + "/bin/clm") && !mac.tools.needsPath(mac.tools.state(.command)))
    #expect(mac.tools.state(.agents) == .missing)
    try mac.tools.add(.claude)

    try mac.tools.remove(.claude)
    try mac.tools.remove(.command)
    #expect(mac.tools.state(.claude) == .missing && mac.tools.state(.command) == .missing)
    #expect(mac.text(mac.app + "/Contents/MacOS/clm") == "clm", "the app's own files stay")
    #expect(mac.text(mac.tools.skill! + "/SKILL.md") == "skill")
}

@Test func withNoFolderTerminalKnowsItGoesInTheHomeAndSaysSo() throws {
    let mac = try Mac(bin: false)
    defer { mac.done() }
    try mac.tools.add(.command)
    #expect(mac.tools.state(.command) == .added(mac.root + "/home/.local/bin/clm") && mac.tools.needsPath(mac.tools.state(.command)))
}

@Test func whatThePersonHasThereIsNeverReplacedOrRemoved() throws {
    let mac = try Mac()
    defer { mac.done() }
    let command = mac.root + "/bin/clm", skill = mac.root + "/home/.agents/skills/lightmac"
    try mac.put("mine", at: command)
    try mac.put("mine", at: skill + "/SKILL.md")
    #expect(mac.tools.state(.command) == .taken(command) && mac.tools.state(.agents) == .taken(skill))
    #expect(throws: AgentTools.Problem.self) { try mac.tools.add(.command) }
    #expect(throws: AgentTools.Problem.self) { try mac.tools.add(.agents) }
    // With someone else's `clm` there, a skill would send agents to it.
    #expect(throws: AgentTools.Problem.self) { try mac.tools.add(.claude) }
    #expect(mac.tools.state(.claude) == .missing)
    try mac.tools.remove(.command)
    try mac.tools.remove(.agents)
    #expect(mac.text(command) == "mine" && mac.text(skill + "/SKILL.md") == "mine")

    // A link of theirs to something else is theirs too.
    let other = mac.root + "/home/.claude/skills/lightmac"
    try mac.link(other, to: mac.root + "/elsewhere")
    #expect(mac.tools.state(.claude) == .taken(other))
    try mac.tools.remove(.claude)
    #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: other)) == mac.root + "/elsewhere")
}

@Test func aLinkFromWhereTheAppWasBeforeIsMadeAgain() throws {
    let mac = try Mac()
    defer { mac.done() }
    try mac.link(mac.root + "/bin/clm", to: "/Users/x/Downloads/" + AgentTools.commandEnd)
    #expect(mac.tools.state(.command) == .missing)
    try mac.tools.add(.command)
    #expect(mac.text(mac.root + "/bin/clm") == "clm")
}

@Test func anAppNotYetInApplicationsLinksNothing() throws {
    let mac = try Mac(app: "AppTranslocation/1")
    defer { mac.done() }
    #expect(throws: AgentTools.Problem.self) { try mac.tools.add(.claude) }
    #expect(mac.tools.state(.claude) == .missing && mac.tools.state(.command) == .missing)
}

@Test func aCopyWithoutThemOffersNothing() throws {
    var mac = try Mac()
    defer { mac.done() }
    mac.tools.command = nil
    mac.tools.skill = nil
    #expect(AgentTools.Part.allCases.allSatisfy { mac.tools.state($0) == .unavailable })
    #expect(throws: AgentTools.Problem.self) { try mac.tools.add(.command) }
}

@Test func paths_in_the_words_are_short_and_say_where_a_part_goes() {
    let tools = AgentTools(home: "/Users/someone", command: "/x/clm", skill: "/x/lightmac", folders: [])
    #expect(tools.short(tools.folder(.claude)) == "~/.claude/skills")
    #expect(tools.short(tools.folder(.agents)) == "~/.agents/skills")
    #expect(tools.taken("/Users/someone/.local/bin/clm").contains("~/.local/bin/clm"))
    #expect(tools.short("/Users/someone-else/bin") == "/Users/someone-else/bin")
}
