import Foundation
import Testing

@testable import CleanKit

@Suite struct AppRemovalAskTests {
    private static func app(_ name: String) -> InstalledApp {
        InstalledApp(bundleID: "test." + name, name: name, path: "/Applications/\(name).app", version: nil, bytes: 1, cask: nil)
    }
    private static let apps = [
        "Slack", "Slack Beta", "Zoom", "Google Chrome", "Adobe Photoshop", "Adobe Illustrator", "Adobe Bridge", "Black and White", "Xcode",
        "Visual Studio Code", "Clean", "Trash", "Photos", "LightMac", "Cache Cleaner",
    ].map(app)

    private func read(_ q: String, names: Bool = false) -> AppRemovalAsk.Request? {
        AppRemovalAsk.read(q, apps: Self.apps, names: names, own: "test.LightMac")
    }

    @Test(arguments: [
        ("delete Slack and Zoom", ["Slack", "Zoom"]), ("uninstall slack, zoom", ["Slack", "Zoom"]), ("get rid of Zoom", ["Zoom"]),
        ("delete Slack", ["Slack"]), ("delete slack beta", ["Slack Beta"]), ("Please remove the Zoom app from my Mac!", ["Zoom"]),
        ("can you delete Slack?", ["Slack"]), ("delete Slack with all leftovers", ["Slack"]),
        ("delete slack, zoom and all their leftovers", ["Slack", "Zoom"]), ("remove chrome", ["Google Chrome"]),
        ("delete Black and White", ["Black and White"]), ("delete Zoom.app", ["Zoom"]), ("delete slack zoom", ["Slack", "Zoom"]),
        ("delete visual studio code", ["Visual Studio Code"]), ("i wanna delete Slack\nZoom", ["Slack", "Zoom"]),
        ("uninstall photos", ["Photos"]), ("delete the clean app", ["Clean"]),
    ])
    func aClearRequestNamesItsApps(_ q: String, _ names: [String]) {
        let request = read(q)
        #expect(request?.apps.map(\.name) == names && request?.isClear == true, "\(q): \(String(describing: request))")
    }

    @Test(arguments: ["can I delete Slack?", "how do I uninstall Slack", "delete Slack?", "should i remove slack"])
    func aQuestionOrABareNameNeverOpensTheSheet(_ q: String) {
        #expect(read(q)?.apps.map(\.name) == ["Slack"] && read(q)?.isClear == false && read(q)?.isAsked == false, "\(q)")
    }

    @Test func bareNamesAreAList() {
        #expect(read("Slack, Zoom")?.apps.map(\.name) == ["Slack", "Zoom"] && read("Slack, Zoom")?.isClear == false)
        #expect(read("Slack, Zoom")?.isAsked == false && read("Slack") == nil && read("Xcode") == nil)
        #expect(read("Slack, what is eating my disk") == nil && read("chrome and safari") == nil)
    }

    @Test(arguments: [
        "delete Slack cache", "remove Xcode derived data", "delete Slack leftovers", "delete slack data", "don't delete Slack",
        "delete everything except Slack", "clean my Mac", "delete trash", "delete photos", "delete my old photos", "Photos", "Clean",
        "what can I delete safely?", "what is taking the most space?", "delete gradle", "delete files", "delete", "uninstall", "",
        "delete Slack and downloads", "delete Slack cache and Zoom", "delete slack and empty the trash", "I need 20 GB",
        "why is Slack slow", "how big is Slack", "delete all apps", "keep Slack, delete Zoom", "undo delete Slack",
        "remove duplicates and Slack caches", "delete only Slack's cache",
        "delete all apps besides Slack and Zoom", "delete all apps other than Slack and Zoom", "delete everything excluding Slack and Zoom",
        "leave Slack and delete Zoom", "delete Slack bookmarks and Zoom", "delete zoom recordings and Slack",
        "delete node modules and Zoom",
    ])
    func anythingElseGoesOnAsAQuestion(_ q: String) { #expect(read(q) == nil, "\(q): \(String(describing: read(q)))") }

    @Test func severalMatchesAndGuessesAreNeverClear() {
        for q in ["delete adobe", "delete all adobe apps", "uninstall adobe and zoom"] {
            let several = read(q)
            #expect(several?.isClear == false, "\(q)")
            #expect(several?.matches.contains { if case .several(_, let apps) = $0 { apps.count == 3 } else { false } } == true, "\(q)")
        }
        for q in ["delete slakc", "delete zoon", "uninstall slak"] {
            let guess = read(q)
            #expect(
                guess?.isClear == false && guess?.apps.isEmpty == true && guess?.offered.count == 1, "\(q): \(String(describing: guess))")
        }
    }

    @Test func wordsItDoesNotUnderstandLeaveTheRestToThePerson() {
        let request = read("uninstall slack bookmarks thing and Zoom")
        #expect(request == nil || (request?.isClear == false && request?.isAsked == false), "\(String(describing: request))")
        // A typo never offers what macOS keeps.
        let safari = InstalledApp(
            bundleID: "com.apple.Safari", name: "Safari", path: "/Applications/Safari.app", version: nil, bytes: 1, cask: nil)
        #expect(AppRemovalAsk.read("uninstall safarii", apps: [safari])?.offered.isEmpty == true)
    }

    @Test func aMissingNameDoesNotStopTheOthers() {
        let request = read("delete Slack and Fooble")
        #expect(request?.apps.map(\.name) == ["Slack"] && request?.matches.contains(.missing("fooble")) == true && request?.isClear == true)
        #expect(read("uninstall fooble")?.matches == [.missing("fooble")] && read("uninstall fooble")?.isClear == false)
    }

    @Test func macOSAndLightMacStay() {
        #expect(read("delete Safari")?.matches == [.macOS("Safari")] && read("delete Safari")?.isClear == false)
        #expect(read("delete the mail app")?.matches == [.macOS("Mail")])
        #expect(read("delete my mail") == nil)
        #expect(read("delete LightMac")?.matches == [.own("LightMac")] && read("delete LightMac")?.isClear == false)
        #expect(read("delete LightMac and Zoom")?.apps.map(\.name) == ["Zoom"])
    }

    @Test func theCommandTakesNamesWithSpacesBetween() {
        #expect(read("slack zoom", names: true)?.apps.map(\.name) == ["Slack", "Zoom"])
        #expect(read("chrome zoom", names: true)?.apps.map(\.name) == ["Google Chrome", "Zoom"])
        #expect(read("chrome zoom", names: true)?.isClear == true)
    }

    @Test(arguments: [("all but slack", true), ("everything except slack", true), ("not slack", true), ("delete slack or zoom", false)])
    func whatIsNotSaidForCertainIsNeitherClearNorTicked(_ words: String, _ names: Bool) {
        let request = read(words, names: names)
        #expect(request?.isClear != true && request?.isAsked != true, "\(words): \(String(describing: request))")
    }

    @Test func theListIsReadOnlyWhenItMayBeNeeded() {
        #expect(AppRemovalAsk.mayAsk("delete Slack") && AppRemovalAsk.mayAsk("Slack, Zoom"))
        for q in ["what can I delete?", "how is my battery", "Slack", "don't delete Slack"] { #expect(!AppRemovalAsk.mayAsk(q), "\(q)") }
    }
}
