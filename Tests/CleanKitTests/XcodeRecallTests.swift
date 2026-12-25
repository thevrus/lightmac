import Foundation
import Testing

@testable import CleanKit

/// A fake home in the temp folder: nothing here reads the real one.
private final class Home {
    let path: String
    init() {
        let p = NSTemporaryDirectory() + "clm-xcode-recall-" + UUID().uuidString
        try! FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true)
        path = Paths.real(p)!
    }
    deinit { try? FileManager.default.removeItem(atPath: path) }

    func file(_ rel: String, daysOld: Int) {
        let p = path + "/" + rel
        try! FileManager.default.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: p, contents: Data(repeating: 1, count: 4096))
        let date = Date().addingTimeInterval(-Double(daysOld) * 86400)
        // The file and every folder up to the platform folder: what Xcode left untouched that long.
        var q = p
        while q.count > path.count + "Library/Developer/Xcode/".count + 1 {
            try! FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: q)
            q = (q as NSString).deletingLastPathComponent
        }
    }
}

private func rule(_ id: String) -> Rule {
    let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Rules").standardized
    let catalog = Catalog.load(from: dir)
    #expect(catalog.problems.isEmpty)
    return catalog.rules.first { $0.id == id }!
}

private let ours = "clmfm.xcode.device-support-older"
private let ios = "Library/Developer/Xcode/iOS DeviceSupport"

private func scan(_ rules: [Rule], _ h: Home) -> [Item] {
    let rules = rules.map { r in
        var r = r
        r.params?["path"] = .list([h.path + "/Library/Developer/Xcode/*DeviceSupport"])
        return r
    }
    var options = ScanOptions()
    options.index = .off
    options.ignore = IgnoreList()
    options.minBytes = 0
    options.home = h.path
    return CleanKit.Scanner(catalog: Catalog(rules: rules), options: options).runAll(progress: nil).all.items
}

private func scan(_ r: Rule, _ h: Home) -> [Item] { scan([r], h) }

private func offered(_ h: Home, _ rules: [Rule] = [rule(ours)]) -> [String] {
    scan(rules, h).map { ($0.path as NSString).lastPathComponent }.sorted()
}

/// Only the newest OS version per platform is kept: an old second one goes in the one-click clean, a recent second
/// one waits, and a platform with a single version (however old) is never offered.
@Test func deviceSupportKeepsOnlyTheNewestVersionPerPlatform() {
    let h = Home()
    h.file("\(ios)/iPhone15,2 16.1 (20B82)/Symbols/dyld", daysOld: 120)
    h.file("\(ios)/iPhone15,2 17.5 (21F79)/Symbols/dyld", daysOld: 120)
    h.file("Library/Developer/Xcode/watchOS DeviceSupport/Watch6,1 9.0 (20R362)/Symbols/dyld", daysOld: 400)
    let tvos = "Library/Developer/Xcode/tvOS DeviceSupport"
    h.file("\(tvos)/AppleTV14,1 17.0 (21J354)/Symbols/dyld", daysOld: 5)
    h.file("\(tvos)/AppleTV14,1 18.0 (22J356)/Symbols/dyld", daysOld: 5)

    let items = scan(rule(ours), h)
    let byName = Dictionary(uniqueKeysWithValues: items.map { (($0.path as NSString).lastPathComponent, $0) })
    #expect(Set(byName.keys) == ["iPhone15,2 16.1 (20B82)", "AppleTV14,1 17.0 (21J354)"])
    #expect(byName["iPhone15,2 16.1 (20B82)"]?.tier.autoCleanable == true)
    #expect(byName["AppleTV14,1 17.0 (21J354)"]?.tier.autoCleanable == false)
}

/// A folder name with no version cannot be ordered, so nothing in that platform is offered.
@Test func deviceSupportWithAnUnorderedNameKeepsEverything() {
    let h = Home()
    h.file("\(ios)/iPhone15,2 16.1 (20B82)/Symbols/dyld", daysOld: 120)
    h.file("\(ios)/iPhone15,2 17.5 (21F79)/Symbols/dyld", daysOld: 120)
    h.file("\(ios)/Unknown/Symbols/dyld", daysOld: 120)
    #expect(scan(rule(ours), h).isEmpty)
}

/// Two device models on the newest OS version are one version: both stay, and only the older version is offered.
@Test func deviceSupportKeepsEveryModelOfTheNewestVersion() {
    let h = Home()
    h.file("\(ios)/iPhone15,2 16.1 (20B82)/Symbols/dyld", daysOld: 120)
    h.file("\(ios)/iPhone15,2 17.5 (21F79)/Symbols/dyld", daysOld: 120)
    h.file("\(ios)/iPad13,4 17.5 (21F79)/Symbols/dyld", daysOld: 120)
    #expect(offered(h) == ["iPhone15,2 16.1 (20B82)"])
}

/// A beta and a release of the newest OS version are the same version: the build string decides nothing.
@Test func deviceSupportKeepsABetaAndAReleaseOfTheNewestVersion() {
    let h = Home()
    h.file("\(ios)/iPhone15,2 17.5 (21F79)/Symbols/dyld", daysOld: 120)
    h.file("\(ios)/iPhone15,2 18.0 (22A5282m)/Symbols/dyld", daysOld: 120)
    h.file("\(ios)/iPhone15,2 18.0 (22A3354)/Symbols/dyld", daysOld: 120)
    #expect(offered(h) == ["iPhone15,2 17.5 (21F79)"])
}

/// Plain version names and model-prefixed ones order together; a bare model name with no version keeps the platform.
@Test func deviceSupportOrdersPlainAndModelNamesAndKeepsABareModel() {
    let h = Home()
    h.file("\(ios)/16.1 (20B82)/Symbols/dyld", daysOld: 120)
    h.file("\(ios)/iPhone15,2 17.5 (21F79)/Symbols/dyld", daysOld: 120)
    #expect(offered(h) == ["16.1 (20B82)"])
    h.file("\(ios)/iPhone15,2/Symbols/dyld", daysOld: 120)
    #expect(Providers.versionKey("iPhone15,2") == nil)
    #expect(offered(h).isEmpty)
}

/// The imported rule and ours find the same folders: one item per path, and the newest version never appears.
@Test func deviceSupportWithBothRulesHasOneItemPerPath() {
    let h = Home()
    h.file("\(ios)/iPhone15,2 16.1 (20B82)/Symbols/dyld", daysOld: 120)
    h.file("\(ios)/iPhone15,2 17.0 (21A329)/Symbols/dyld", daysOld: 120)
    h.file("\(ios)/iPhone15,2 17.5 (21F79)/Symbols/dyld", daysOld: 120)
    let paths = scan([rule("xcode.device-support"), rule(ours)], h).map(\.path)
    #expect(paths.count == Set(paths).count)
    #expect(paths.map { ($0 as NSString).lastPathComponent }.sorted() == ["iPhone15,2 16.1 (20B82)", "iPhone15,2 17.0 (21A329)"])
}
