import Foundation
import Testing

@testable import CleanKit

@Suite struct AppListAskTests {
    private static func app(_ name: String) -> InstalledApp {
        InstalledApp(bundleID: "test." + name, name: name, path: "/Applications/\(name).app", version: nil, bytes: 1, cask: nil)
    }
    private static let apps = ["Slack", "Figma", "CleanMyMac", "DaisyDisk"].map(app)
    private func read(_ q: String) -> AppListAsk? { AppListAsk.read(q, apps: Self.apps) }

    @Test(arguments: [
        ("delete apps that do Mac cleaning", "cleaning"), ("hey, delete all apps for designers like Figma or something", "design"),
        ("delete all apps for designers", "design"), ("remove my design apps", "design"), ("delete all games", "games"),
        ("uninstall every browser app", "browsers"), ("which design apps do I have?", "design"), ("delete all music apps", "music"),
        ("can you remove the coding apps please", "developer"), ("delete all cleaners", "cleaning"),
        ("delete apps for designers like Sketch", "design"),
    ])
    func aKindOfAppIsRead(_ q: String, _ id: String) {
        guard case .kind(let kind)? = read(q) else { return #expect(Bool(false), "\(q): \(String(describing: read(q)))") }
        #expect(kind.id == id)
        #expect(AppAsk.read(q, apps: Self.apps) == .list(.kind(kind)), "\(q)")
    }

    @Test func oneAppIsANameAndManyAreAKind() {
        let apps = Self.apps + ["Clean", "YouTube Music"].map(Self.app)
        guard case .named(let one)? = AppAsk.read("delete the clean app", apps: apps) else { return #expect(Bool(false)) }
        #expect(one.apps.map(\.name) == ["Clean"])
        guard case .list(.kind(let kind))? = AppAsk.read("remove my music apps", apps: apps) else { return #expect(Bool(false)) }
        #expect(kind.id == "music")
        #expect(AppAsk.read("clean my Mac", apps: apps) == nil && AppAsk.read("what can I delete safely?", apps: apps) == nil)
    }

    @Test func anExampleAloneAsksForItsKind() {
        #expect(read("delete apps like Figma") == .like(Self.apps[1]))
        #expect(read("delete all apps for astronauts") == .unknownKind)
    }

    @Test(arguments: [
        ("what apps do I use the most", true, false), ("what apps I barely use", false, true), ("Which apps don't I use?", false, true),
        ("hey, what apps do I use the most and what apps I barely use?", true, true), ("delete apps I never use", false, true),
        ("show my most used apps", true, false), ("uninstall unused apps", false, true),
    ])
    func usageIsRead(_ q: String, _ most: Bool, _ least: Bool) { #expect(read(q) == .usage(most: most, least: least), "\(q)") }

    @Test(arguments: [
        "which apps use the most memory", "what apps use the most battery", "clean my Mac", "delete my music", "delete photos",
        "what can I delete safely?", "delete Slack", "delete video files", "why is my mac slow", "delete design files",
        "which apps are running", "delete app caches", "what is taking the most space?", "don't delete games", "delete my game saves",
        "Do I have Slack installed", "delete everything except games", "Application Support files I never use",
    ])
    func anythingElseGoesOn(_ q: String) { #expect(read(q) == nil, "\(q): \(String(describing: read(q)))") }

    @Test func anAppIsPlacedByItsListsOrItsName() throws {
        let kinds = Dictionary(uniqueKeysWithValues: AppKind.all.map { ($0.id, $0) })
        let design = try #require(kinds["design"]), cleaning = try #require(kinds["cleaning"])
        #expect(
            design.holds(Self.apps[1], category: "design", type: nil) && design.holds(Self.apps[1], category: nil, type: "graphics-design"))
        #expect(!design.holds(Self.apps[0], category: "communication", type: "business"))
        #expect(cleaning.holds(Self.apps[2], category: "utilities", type: nil) && cleaning.holds(Self.apps[3], category: nil, type: nil))
        #expect(!cleaning.holds(Self.apps[1], category: "design", type: nil))
    }
}
