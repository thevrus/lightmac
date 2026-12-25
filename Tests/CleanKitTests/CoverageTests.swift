import Foundation
import Testing

@testable import CleanKit

// Stream J: simulators, broken launch items, installers in Downloads, older device backups and
// the ignore list. Every test runs in a temp fixture tree; nothing reads the real home folder.

private func rule(_ provider: String, _ extra: String = "cost = \"none\"\n") -> Rule {
    Rule.make("id = \"r.\(provider)\"\nkind = \"provider\"\nprovider = \"\(provider)\"\n" + extra)
}

private func writePlist(_ value: [String: Any], _ path: String) {
    try! FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try! PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0).write(to: URL(fileURLWithPath: path))
}

/// The tier a candidate ends up with in a report.
private func tier(_ c: CleanKit.Scanner.Candidate) -> Tier {
    Scanner(catalog: Catalog(rules: [c.rule])).item(for: c, measure: Measure(), running: []).tier
}

private let cleanable: Set<Tier> = [.junk, .cold, .idle]

// MARK: - Simulators

@Test func simulatorWithoutItsRuntimeIsColdAndEveryOtherOneIsYourCall() {
    let t = Tree()
    let devices = "Library/Developer/CoreSimulator/Devices"
    let old = "com.apple.CoreSimulator.SimRuntime.iOS-16-4", new = "com.apple.CoreSimulator.SimRuntime.iOS-17-5"
    // GONE: runtime removed. LIVE: fine. OTHER: unavailable to this Xcode, but its runtime is installed. BOOT: booted.
    for (id, runtime, state) in [("GONE", old, 1), ("LIVE", new, 1), ("OTHER", new, 1), ("BOOT", new, 3)] {
        writePlist(
            ["UDID": id, "name": "iPhone \(id)", "runtime": runtime, "state": state, "lastBootedAt": Date(timeIntervalSince1970: 1000)],
            "\(t.root)/\(devices)/\(id)/device.plist")
    }
    t.dir("\(devices)/NOPLIST/data")
    writePlist(["UDID": "SOMEONE-ELSE", "name": "x", "runtime": old], "\(t.root)/\(devices)/MISMATCH/device.plist")
    func dev(_ id: String, _ available: Bool) -> String {
        "{\"udid\": \"\(id)\", \"name\": \"iPhone \(id)\", \"isAvailable\": \(available), \"dataPath\": \"\(t.root)/\(devices)/\(id)/data\"}"
    }
    let list =
        "{\"devices\": {\"\(old)\": [\(dev("GONE", false))], \"\(new)\": [\(dev("LIVE", true)), \(dev("OTHER", false)), \(dev("BOOT", true))]}}"
    let runtimes = "{\"A\": {\"runtimeIdentifier\": \"\(new)\"}}"
    func found(_ answers: [String: String]) -> [String: CleanKit.Scanner.Candidate] {
        let runner = CommandRunner { argv, _ in answers[argv.dropFirst(2).first ?? ""].map { CommandResult(status: 0, output: $0) } }
        let out = Providers.simulatorDevices(rule("simulator-devices", "cost = \"rebuild\"\n"), runner: runner, home: t.root, now: 90000)
        return Dictionary(uniqueKeysWithValues: out.map { (($0.path as NSString).lastPathComponent, $0) })
    }
    let all = found(["list": list, "runtime": runtimes])
    #expect(Set(all.keys) == ["GONE", "LIVE", "OTHER", "BOOT"], "a folder that is not a device is never listed")
    #expect(tier(all["GONE"]!) == .cold)
    #expect(all["GONE"]!.verdict!.reasons[0].hasPrefix("runtime removed: iOS 16.4"))
    #expect(tier(all["LIVE"]!) == .review && tier(all["OTHER"]!) == .review && tier(all["BOOT"]!) == .hot)
    #expect(all["LIVE"]!.verdict!.reasons == ["simulator iPhone LIVE, last booted 1 d ago"])
    // Anything simctl did not say for sure leaves every device to the user.
    let unsure: [String?] = [nil, "not json", "{\"A\": {}}", "{}"]
    for answers in [[:]] + unsure.map({ r in r.map { ["list": list, "runtime": $0] } ?? ["list": list] }) {
        #expect(found(answers).values.allSatisfy { !cleanable.contains(tier($0)) }, "\(answers.keys)")
    }
    let both = "{\"A\": {\"runtimeIdentifier\": \"\(new)\"}, \"B\": {\"runtimeIdentifier\": \"\(old)\"}}"
    #expect(tier(found(["list": list, "runtime": both])["GONE"]!) == .review, "the runtime is installed: not gone")
}

// MARK: - Broken launch items

@Test func launchAgentPointingNowhereIsForReview() {
    let t = Tree()
    let agents = t.root + "/Library/LaunchAgents"
    writePlist(["Label": "com.gone.agent", "Program": "/nonexistent-clmfm/Gone.app/Contents/MacOS/Gone"], agents + "/com.gone.agent.plist")
    writePlist(["Label": "com.live.agent", "ProgramArguments": ["/bin/ls"]], agents + "/com.live.agent.plist")
    writePlist(
        ["Label": "com.unclear", "ProgramArguments": ["python3", "-W", "x", "/nonexistent-clmfm/a.py"]], agents + "/com.unclear.plist")
    t.file("Library/LaunchAgents/broken.plist", "not a plist")
    let r = rule("launch-items", "cost = \"none\"\ntier = \"review\"\nmin_bytes = 0\n")
    let found = Providers.launchItems(r, home: t.root, isolated: true, now: Int64(Date().timeIntervalSince1970))
    #expect(found.map(\.path) == [agents + "/com.gone.agent.plist"])
    #expect(tier(found[0]) == .review)
    #expect(found[0].verdict!.reasons[0].hasPrefix("points to a missing app: launch agent runs /nonexistent-clmfm/Gone.app"))
    // A plist is far below the size filter: the rule asks to be listed anyway, and can never hide more.
    var o = ScanOptions()
    #expect(Scanner.minBytes(r, o) == 0 && Scanner.minBytes(rule("x"), o) == o.minBytes)
    o.minBytes = 0
    #expect(Scanner.minBytes(rule("x", "cost = \"none\"\nmin_bytes = 5000000\n"), o) == 0)
}

/// A broken agent of your own goes in one click only when nothing about it is unsure (scorecard `broken-agent`).
@Test func brokenAgentIsJunkOnlyWhenItsProgramIsSurelyGone() {
    let t = Tree()
    let agents = t.root + "/Library/LaunchAgents"
    let gone = t.root + "/Applications/OldApp.app/Contents/MacOS/helper"
    writePlist(["Label": "a", "ProgramArguments": [gone, "--x"]], agents + "/a.gone-args.plist")
    writePlist(["Label": "b", "Program": gone], agents + "/b.gone-program.plist")
    // Not sure: a disk that may be unplugged, a script run through an interpreter, a dot in the path.
    writePlist(["Label": "c", "Program": "/Volumes/Ext/Tool.app/Contents/MacOS/Tool"], agents + "/c.volume.plist")
    writePlist(["Label": "d", "ProgramArguments": ["/bin/sh", gone]], agents + "/d.script.plist")
    writePlist(["Label": "e", "Program": t.root + "/Applications/../x/helper"], agents + "/e.dots.plist")
    writePlist(["Label": "f", "Program": "/bin/ls"], agents + "/f.live.plist")
    // A relative program: launchd's own search, never ours to judge.
    writePlist(["Label": "g", "ProgramArguments": ["helper"]], agents + "/g.relative.plist")
    // Outside the places that are always on this disk, or mid-upgrade in Homebrew.
    writePlist(["Label": "h", "Program": "/nix/store/0abc-tool/bin/tool"], agents + "/h.nix.plist")
    writePlist(["Label": "i", "Program": "/opt/homebrew/opt/clmfm-nonexistent/bin/tool"], agents + "/i.brew.plist")
    // Through a link that points nowhere (an unplugged disk), and a program inside an app's bundle.
    try! FileManager.default.createSymbolicLink(atPath: t.root + "/Ext", withDestinationPath: "/nonexistent-clmfm/disk")
    writePlist(["Label": "j", "Program": t.root + "/Ext/Tool.app/Contents/MacOS/Tool"], agents + "/j.link.plist")
    writePlist(["Label": "k", "Program": gone, "BundleProgram": "Contents/MacOS/helper"], agents + "/k.bundle.plist")
    // The program itself a link to an unplugged disk, and Homebrew's own links in /usr/local/bin.
    t.dir("bin")
    try! FileManager.default.createSymbolicLink(atPath: t.root + "/bin/tool", withDestinationPath: "/nonexistent-clmfm/x")
    writePlist(["Label": "l", "Program": t.root + "/bin/tool"], agents + "/l.program-link.plist")
    writePlist(["Label": "m", "Program": "/usr/local/bin/clmfm-nonexistent"], agents + "/m.usr-local-bin.plist")
    let r = rule("launch-items", "cost = \"none\"\ntier = \"review\"\nmin_bytes = 0\n")
    let now = Int64(Date().timeIntervalSince1970)
    func tiers(_ at: Int64) -> [String: Tier] {
        Dictionary(
            uniqueKeysWithValues: Providers.launchItems(r, home: t.root, isolated: true, now: at).map {
                (($0.path as NSString).lastPathComponent, tier($0))
            })
    }
    let later = tiers(now + 8 * 86400)
    #expect(later["a.gone-args.plist"] == .junk && later["b.gone-program.plist"] == .junk)
    #expect(later["c.volume.plist"] == nil, "a path on /Volumes is never called missing")
    #expect(later["d.script.plist"] == .review && later["e.dots.plist"] == .review)
    #expect(later["f.live.plist"] == nil && later["g.relative.plist"] == nil)
    #expect(later["h.nix.plist"] == .review && later["i.brew.plist"] == .review)
    #expect(later["j.link.plist"] == .review && later["k.bundle.plist"] == .review)
    #expect(later["l.program-link.plist"] == .review && later["m.usr-local-bin.plist"] == .review)
    // Written this week: maybe an app halfway through installing. It waits.
    #expect(tiers(now).values.allSatisfy { $0 == .review })
    // A plist reached through a linked LaunchAgents folder is never taken.
    let other = Tree()
    writePlist(["Label": "a", "Program": other.root + "/Applications/Gone.app/Contents/MacOS/Gone"], other.root + "/real/a.plist")
    try! FileManager.default.createDirectory(atPath: other.root + "/Library", withIntermediateDirectories: true)
    try! FileManager.default.createSymbolicLink(atPath: other.root + "/Library/LaunchAgents", withDestinationPath: other.root + "/real")
    #expect(Providers.goneForSure(other.root + "/Library/LaunchAgents/a.plist", home: other.root, now: now + 8 * 86400) == nil)
}

// MARK: - Device backups

@Test func onlyBackupsOlderThanTheNewestFinishedOneAreOffered() {
    let t = Tree()
    let root = t.root + "/Library/Application Support/MobileSync/Backup"
    func backup(_ folder: String, device: String, day: Int, state: String? = "finished", name: String = "Ann's iPhone") {
        let date = Date(timeIntervalSince1970: 1_700_000_000 + Double(day) * 86400)
        writePlist(["Target Identifier": device, "Device Name": name, "Last Backup Date": date], "\(root)/\(folder)/Info.plist")
        if let state { writePlist(["SnapshotState": state], "\(root)/\(folder)/Status.plist") }
    }
    backup("AAA-20230101-000000", device: "AAA", day: 0)
    backup("AAA", device: "AAA", day: 30)
    backup("BBB", device: "BBB", day: 5)  // the only backup of its device
    backup("CCC-old", device: "CCC", day: 1)
    backup("CCC", device: "CCC", day: 9, state: "uploading")  // newest is unfinished: the finished one is the keeper
    backup("DDD-old", device: "DDD", day: 1, state: nil)
    backup("DDD", device: "DDD", day: 9, state: nil)  // no finished backup at all
    t.file("Library/Application Support/MobileSync/Backup/EEE/Info.plist", "unreadable")
    let r = rule("ios-backups", "cost = \"data\"\n")
    let found = Providers.iosBackups(r, home: t.root)
    #expect(found.map(\.path) == [root + "/AAA-20230101-000000"])
    #expect(tier(found[0]) == .review)
    #expect(found[0].verdict!.label!.hasPrefix("Ann's iPhone backup from 2023-11-1"))
    #expect(found[0].verdict!.reasons[0].contains("the newest, from 2023-12-1"))
    // Without the provider's verdict a backup is data: protected.
    #expect(tier(CleanKit.Scanner.Candidate(path: root + "/AAA", rule: r, fromEach: false)) == .protected)
}

// MARK: - Installers in Downloads

private func app(_ t: Tree, _ name: String, id: String, in folder: String = "Applications") {
    writePlist(["CFBundleIdentifier": id, "CFBundleName": name], "\(t.root)/\(folder)/\(name).app/Contents/Info.plist")
}

private func download(_ t: Tree, _ name: String, _ data: Data, days: Double, fromWeb: Bool = true) {
    let path = t.root + "/Downloads/" + name
    try! FileManager.default.createDirectory(atPath: t.root + "/Downloads", withIntermediateDirectories: true)
    try! data.write(to: URL(fileURLWithPath: path))
    if fromWeb { #expect(setxattr(path, "com.apple.metadata:kMDItemWhereFroms", "x", 1, 0, 0) == 0) }
    t.age("Downloads/" + name, days: days)
}

private let diskImage = Data(repeating: 0, count: 600) + Data("koly".utf8) + Data(repeating: 0, count: 508)
private let package = Data("xar!".utf8) + Data(repeating: 0, count: 100)

/// A zip of `folder` (inside the tree), made with the system's `ditto`.
private func zipped(_ t: Tree, _ folder: String) -> Data {
    let out = t.root + "/" + UUID().uuidString + ".zip"
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    p.arguments = ["-c", "-k", "--keepParent", t.root + "/" + folder, out]
    try! p.run()
    p.waitUntilExit()
    defer { try? FileManager.default.removeItem(atPath: out) }
    return try! Data(contentsOf: URL(fileURLWithPath: out))
}

/// A zip of what is in `folder`, without the folder itself: several items at the top.
private func zippedContents(_ t: Tree, _ folder: String) -> Data {
    let out = t.root + "/" + UUID().uuidString + ".zip"
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    p.arguments = ["-c", "-k", t.root + "/" + folder, out]
    try! p.run()
    p.waitUntilExit()
    defer { try? FileManager.default.removeItem(atPath: out) }
    return try! Data(contentsOf: URL(fileURLWithPath: out))
}

@Test func onlyAZippedAppMatchedByBundleIDIsEverCold() {
    let t = Tree()
    app(t, "Foo", id: "com.example.foo")
    app(t, "Documents", id: "com.example.documents")
    app(t, "Zipped", id: "com.example.zipped", in: "stage")
    app(t, "Zipped", id: "com.example.zipped")
    app(t, "Absent", id: "com.example.absent", in: "stage")
    t.file("stage/papers/taxes.txt", bytes: 4000)
    download(t, "Foo-1.2.0-arm64.dmg", diskImage, days: 30)
    download(t, "Foo.pkg", package, days: 30)
    download(t, "Zipped-mac.zip", zipped(t, "stage/Zipped.app"), days: 30)
    download(t, "Foo (1).dmg", diskImage, days: 1)
    download(t, "Zipped-new.zip", zipped(t, "stage/Zipped.app"), days: 1)  // perhaps an update about to be installed
    download(t, "Zipped-copied.zip", zipped(t, "stage/Zipped.app"), days: 30, fromWeb: false)  // not from the web: not sure enough
    download(t, "Bar.dmg", diskImage, days: 100)
    download(t, "Bar-new.dmg", diskImage, days: 10)
    download(t, "Absent.zip", zipped(t, "stage/Absent.app"), days: 200)
    // Never installers, whatever their name or age.
    download(t, "Documents.dmg", diskImage, days: 30)  // shares a name with an app, but it is what people call their own images
    download(t, "Foo.dmg", Data(repeating: 7, count: 2000), days: 400)  // no disk image inside (or an encrypted one)
    download(t, "Foo-fake.pkg", Data(repeating: 7, count: 2000), days: 400)
    download(t, "papers.zip", zipped(t, "stage/papers"), days: 400)
    download(t, "thesis.pdf", Data(repeating: 7, count: 2000), days: 400)
    t.dir("Downloads/Foo.app")
    try! FileManager.default.createSymbolicLink(
        atPath: t.root + "/Downloads/Foo-link.dmg", withDestinationPath: t.root + "/Downloads/Bar.dmg")

    let r = rule("installers", "cost = \"redownload\"\ntier = \"review\"\n")
    let now = Int64(Date().timeIntervalSince1970)
    let found = Dictionary(
        uniqueKeysWithValues: Providers.installers(r, home: t.root, isolated: true, now: now).map {
            (($0.path as NSString).lastPathComponent, $0)
        })
    let tiers = found.mapValues(tier)
    #expect(
        tiers == [
            "Foo-1.2.0-arm64.dmg": .review, "Foo.pkg": .review, "Foo (1).dmg": .review, "Zipped-mac.zip": .cold,
            "Zipped-new.zip": .warm, "Bar.dmg": .review,
            "Absent.zip": .review,
        ])
    // Only a zip matched by the bundle id inside it is ever cleaned without the user.
    #expect(tiers.filter { cleanable.contains($0.value) }.keys.allSatisfy { $0.hasSuffix(".zip") })
    #expect(found["Foo.pkg"]!.verdict!.reasons == ["installed: Foo in ~/Applications, you probably don't need this installer"])
    #expect(found["Zipped-mac.zip"]!.verdict!.reasons[0] == "installed: Zipped in ~/Applications")
}

@Test func installerNamesMatchOnlyAWholeAppName() {
    func a(_ name: String, _ id: String) -> InstalledApp {
        InstalledApp(bundleID: id, name: name, path: "/Applications/\(name).app", version: nil, bytes: 0, cask: nil)
    }
    let apps = [a("Slack", "com.tinyspeck.slackmacgap"), a("Google Chrome", "com.google.Chrome"), a("Notes", "com.example.notes")]
    #expect(Providers.named("Slack-4.41.105-macOS.dmg", among: apps)?.name == "Slack")
    #expect(Providers.named("googlechrome.dmg", among: apps)?.name == "Google Chrome")
    #expect(Providers.named("Slack Backup.dmg", among: apps) == nil)
    #expect(Providers.named("Chrome.dmg", among: apps) == nil)
    #expect(Providers.named("Notes.dmg", among: apps) == nil, "a name people give their own disk images")
    #expect(Providers.named("1.2.3.dmg", among: apps) == nil)
    let more = apps + [a("Signal", "org.whispersystems.signal-desktop"), a("Lightroom", "com.example.lr"), a("Figma", "com.figma.Desktop")]
    for own in ["Signal 2023 archive.dmg", "Lightroom 2021 catalog.dmg", "Figma-mac-design-files.dmg"] {
        #expect(Providers.named(own, among: more) == nil, "\(own): words after the version name something else")
    }
    #expect(Providers.named("Signal-7.2.0-mac-universal (1).dmg", among: more)?.name == "Signal")
}

@Test func installerNamesSkipVersionAndBuildWords() {
    func a(_ name: String) -> InstalledApp {
        InstalledApp(bundleID: "com.example." + name, name: name, path: "/Applications/\(name).app", version: nil, bytes: 0, cask: nil)
    }
    let apps = [a("Foo"), a("Slack"), a("2FAS"), a("Signal")]
    for file in [
        "Install Foo-2.0-rc1.dmg", "Setup-Slack-beta3.pkg", "Foo-build45-universal.dmg", "Foo-1.0-a1b2c3d.dmg", "Foo 2024a.dmg",
        "Slack-4.41-b12-signed.dmg", "Foo_x86_64.dmg",
    ] {
        #expect(Providers.named(file, among: apps) != nil, "\(file)")
    }
    #expect(Providers.named("2FAS-5.1.dmg", among: apps)?.name == "2FAS", "a name that starts with a number is still a name")
    // Still no match: other words after the version, or only lead words.
    #expect(Providers.named("Signal 2023 archive.dmg", among: apps) == nil)
    #expect(Providers.named("Foo-rc1-backup.dmg", among: apps) == nil)
    #expect(Providers.named("Install.dmg", among: apps) == nil)
    #expect(Providers.named("Setup-1.0.pkg", among: apps) == nil)
}

/// What the installers provider offers in a tree, by file name.
private func offered(_ t: Tree, now: Int64 = Int64(Date().timeIntervalSince1970)) -> [String: CleanKit.Scanner.Candidate] {
    let r = rule("installers", "cost = \"redownload\"\ntier = \"review\"\n")
    return Dictionary(
        uniqueKeysWithValues: Providers.installers(r, home: t.root, isolated: true, now: now).map {
            (($0.path as NSString).lastPathComponent, $0)
        })
}

private let sameSize = "every file in it is in"

@Test func zipUnpackedNextToItselfIsOfferedForReviewOnly() {
    let t = Tree()
    t.file("stage/papers/taxes.txt", bytes: 4000)
    t.file("stage/papers/scans/1.txt", bytes: 300)
    t.file("Downloads/papers/taxes.txt", bytes: 4000)
    t.file("Downloads/papers/scans/1.txt", bytes: 300)
    t.file("Downloads/papers/added by me.txt", bytes: 10)  // files the user added do not matter
    download(t, "papers.zip", zipped(t, "stage/papers"), days: 400)
    // A zip of several items unpacks into a folder named like the zip: `Second (1).zip` is `Second`.
    t.file("stage/loose/a.txt", bytes: 100)
    t.file("stage/loose/b.txt", bytes: 200)
    t.file("Downloads/Second/a.txt", bytes: 100)
    t.file("Downloads/Second/b.txt", bytes: 200)
    download(t, "Second (1).zip", zippedContents(t, "stage/loose"), days: 2, fromWeb: false)
    // Not offered: an empty folder, or no folder at all.
    t.dir("Downloads/empty")
    t.file("stage/empty/x.txt", bytes: 50)
    download(t, "empty.zip", zipped(t, "stage/empty"), days: 400)
    download(t, "alone.zip", zipped(t, "stage/loose"), days: 400)

    let found = offered(t)
    #expect(Set(found.keys) == ["papers.zip", "Second (1).zip"])
    for (name, c) in found {
        #expect(tier(c) == .review, "\(name): unpacked is never cleaned without the user")
        #expect(c.verdict!.label == "\(name), unpacked next to itself")
        #expect(c.verdict!.reasons.contains { $0.hasPrefix(sameSize) }, "\(name): every file matches")
        #expect(c.verdict!.group == nil, "only the zip is offered, the folder is the user's")
    }
    #expect(found["Second (1).zip"]!.verdict!.reasons.first == "unpacked into \u{201C}Second\u{201D} next to it")
}

@Test func editedOrNewerFolderNeverGetsTheSameFilesEvidence() {
    let t = Tree()
    // Unpacked, then the user changed a file: the zip is no longer a copy of the folder.
    t.file("stage/thesis/thesis.tex", bytes: 4000)
    t.file("Downloads/thesis/thesis.tex", bytes: 4100)
    download(t, "thesis.zip", zipped(t, "stage/thesis"), days: 400)
    // The user's work, with an old backup zip of it: files since deleted, renamed or grown.
    t.file("stage/Project/main.swift", bytes: 900)
    t.file("stage/Project/old.swift", bytes: 300)
    t.file("Downloads/Project/main.swift", bytes: 1500)
    t.file("Downloads/Project/new.swift", bytes: 300)
    download(t, "Project (1).zip", zipped(t, "stage/Project"), days: 400, fromWeb: false)

    let found = offered(t)
    #expect(Set(found.keys) == ["thesis.zip", "Project (1).zip"])
    for (name, c) in found {
        #expect(tier(c) == .review, "\(name)")
        #expect(!c.verdict!.reasons.contains { $0.hasPrefix(sameSize) }, "\(name): the folder is not the zip")
    }
    #expect(found["Project (1).zip"]!.verdict!.reasons == ["unpacked into \u{201C}Project\u{201D} next to it"])
}

@Test func installedAppUnpackedNextToItsZipIsOneGroup() {
    let t = Tree()
    app(t, "Zipped", id: "com.example.zipped", in: "stage")
    app(t, "Zipped", id: "com.example.zipped")
    download(t, "Zipped-mac.zip", zipped(t, "stage/Zipped.app"), days: 30)
    try! FileManager.default.copyItem(atPath: t.root + "/stage/Zipped.app", toPath: t.root + "/Downloads/Zipped.app")
    // The same app unpacked, then changed: only the zip is offered.
    app(t, "Other", id: "com.example.other", in: "stage")
    app(t, "Other", id: "com.example.other")
    download(t, "Other.zip", zipped(t, "stage/Other.app"), days: 30)
    writePlist(
        ["CFBundleIdentifier": "com.example.other", "CFBundleName": "Other", "Edited": true],
        t.root + "/Downloads/Other.app/Contents/Info.plist")

    let found = offered(t)
    #expect(Set(found.keys) == ["Zipped-mac.zip", "Zipped.app", "Other.zip"])
    #expect(tier(found["Zipped-mac.zip"]!) == .cold, "the bundle id rule is unchanged")
    #expect(tier(found["Zipped.app"]!) == .review, "the unpacked copy is never cleaned without the user")
    #expect(found["Zipped-mac.zip"]!.verdict!.group == "Zipped-mac.zip")
    #expect(found["Zipped.app"]!.verdict!.group == "Zipped-mac.zip")
    #expect(found["Zipped.app"]!.verdict!.label == "Zipped.app, unpacked from Zipped-mac.zip")
    #expect(found["Other.zip"]!.verdict!.group == nil)
    #expect(!found["Other.zip"]!.verdict!.reasons.contains { $0.hasPrefix(sameSize) })
}

/// The parts of a raw zip a test may break: the central directory, bytes between it and the end
/// record, the end record's two entry counts, and bytes after it.
private struct ZipParts {
    var dir = Data()
    var gap = Data()
    var onDisk = 0
    var count = 0
    var trailer = Data()
}

/// A stored (uncompressed) zip with exactly these entry names, which `ditto` would never write.
/// `claim` gives a size the central directory states for an entry instead of its real one.
private func rawZip(
    _ files: [(String, Data)], flags: Int = 0, zip64: Bool = false, claim: [String: Int] = [:],
    tamper: (inout ZipParts) -> Void = { _ in }
) -> Data {
    func le(_ v: Int, _ n: Int) -> Data { Data((0..<n).map { UInt8((v >> (8 * $0)) & 0xFF) }) }
    var local = Data(), p = ZipParts(onDisk: files.count, count: files.count)
    for (name, body) in files {
        let n = Data(name.utf8), at = local.count
        func common(_ size: Int) -> Data {
            le(20, 2) + le(flags, 2) + le(0, 2) + le(0, 2) + le(0, 2) + le(0, 4) + le(body.count, 4) + le(size, 4) + le(n.count, 2)
                + le(0, 2)
        }
        local += le(0x0403_4b50, 4) + common(body.count) + n + body
        p.dir +=
            le(0x0201_4b50, 4) + le(20, 2) + common(claim[name] ?? body.count) + le(0, 2) + le(0, 2) + le(0, 2) + le(0, 4) + le(at, 4) + n
    }
    tamper(&p)
    // A zip64 end locator, which a zip64 writer puts just before the plain end record.
    let locator = zip64 ? le(0x0706_4b50, 4) + le(0, 4) + le(local.count + p.dir.count, 8) + le(1, 4) : Data()
    let head: Data = local + p.dir + p.gap + locator
    return head + le(0x0605_4b50, 4) + le(0, 2) + le(0, 2) + le(p.onDisk, 2) + le(p.count, 2) + le(p.dir.count, 4)
        + le(local.count, 4) + le(0, 2) + p.trailer
}

/// Every candidate the provider returns, in order (a path offered twice shows twice).
private func offeredList(_ t: Tree, apps: [InstalledApp]? = nil) -> [CleanKit.Scanner.Candidate] {
    let r = rule("installers", "cost = \"redownload\"\ntier = \"review\"\n")
    let now = Int64(Date().timeIntervalSince1970)
    if let apps { return Providers.installers(r, home: t.root, apps: apps, now: now) }
    return Providers.installers(r, home: t.root, isolated: true, now: now)
}

@Test func zipThatEscapesItsFolderIsNeverOffered() {
    let t = Tree()
    t.file("Downloads/evil/a.txt", bytes: 3)
    t.file("Downloads/abs/a.txt", bytes: 3)
    download(t, "evil.zip", rawZip([("evil/a.txt", Data("abc".utf8)), ("../a.txt", Data("abc".utf8))]), days: 400)
    download(t, "abs.zip", rawZip([("abs/a.txt", Data("abc".utf8)), ("/etc/a.txt", Data("abc".utf8))]), days: 400)
    #expect(Zip.entries(t.root + "/Downloads/evil.zip")?.count == 2, "the fixture is a zip we read")
    #expect(offeredList(t).isEmpty)
}

@Test func symlinkedFolderNextToAZipIsNeverOffered() {
    let t = Tree()
    t.file("stage/papers/taxes.txt", bytes: 4000)
    download(t, "papers.zip", zipped(t, "stage/papers"), days: 400)
    try! FileManager.default.createSymbolicLink(atPath: t.root + "/Downloads/papers", withDestinationPath: t.root + "/stage/papers")
    #expect(offeredList(t).isEmpty)
}

@Test func appUnpackedFromTwoZipsIsOfferedOnce() {
    let t = Tree()
    app(t, "Twin", id: "com.example.twin", in: "stage")
    app(t, "Twin", id: "com.example.twin")
    download(t, "Twin.zip", zipped(t, "stage/Twin.app"), days: 30)
    download(t, "Twin (1).zip", zipped(t, "stage/Twin.app"), days: 30)
    try! FileManager.default.copyItem(atPath: t.root + "/stage/Twin.app", toPath: t.root + "/Downloads/Twin.app")
    let found = offeredList(t)
    let apps = found.filter { $0.path.hasSuffix("/Twin.app") }
    #expect(apps.count == 1)
    #expect(Set(found.map { ($0.path as NSString).lastPathComponent }) == ["Twin.zip", "Twin (1).zip", "Twin.app"])
    #expect(apps.first?.verdict?.group == found.first { $0.path.hasSuffix(".zip") }?.verdict?.group)
}

@Test func appRunFromDownloadsIsNeverOfferedNorMakesItsZipCold() {
    let t = Tree()
    app(t, "Solo", id: "com.example.solo", in: "stage")
    download(t, "Solo.zip", zipped(t, "stage/Solo.app"), days: 30)
    try! FileManager.default.copyItem(atPath: t.root + "/stage/Solo.app", toPath: t.root + "/Downloads/Solo.app")
    // The app index finds the copy in Downloads: the only one, perhaps running.
    let solo = InstalledApp(
        bundleID: "com.example.solo", name: "Solo", path: t.root + "/Downloads/Solo.app", version: nil, bytes: 0, cask: nil)
    let found = offeredList(t, apps: [solo])
    #expect(found.map { ($0.path as NSString).lastPathComponent } == ["Solo.zip"])
    #expect(tier(found[0]) == .review, "an app in Downloads is not installed elsewhere")
    #expect(found[0].verdict?.group == nil)
}

@Test func unpackedPrefersTheCandidateThatMatches() {
    let t = Tree()
    app(t, "Foo", id: "com.example.foo", in: "stage")
    download(t, "Foo.zip", zipped(t, "stage/Foo.app"), days: 30)
    t.file("Downloads/Foo/notes.txt", bytes: 10)  // the user's own folder, tried first by name
    try! FileManager.default.copyItem(atPath: t.root + "/stage/Foo.app", toPath: t.root + "/Downloads/Foo.app")
    let root = t.root + "/Downloads"
    let got = Providers.unpacked("Foo.zip", entries: Zip.entries(root + "/Foo.zip")!, in: root, folders: ["Foo", "Foo.app"])
    #expect(got == Providers.Unpacked(folder: root + "/Foo.app", same: true, strip: "Foo.app"))
    // With no match, the first folder that exists is still named.
    let none = Providers.unpacked("Foo.zip", entries: Zip.entries(root + "/Foo.zip")!, in: root, folders: ["Foo"])
    #expect(none == Providers.Unpacked(folder: root + "/Foo", same: false))
}

@Test func unpackedFolderMatchesOnlyByPlaceAndSize() {
    let e = { (name: String, size: Int) in Zip.Entry(name: name, method: 0, packed: size, size: size, header: 0) }
    let t = Tree()
    t.file("out/a.txt", bytes: 10)
    t.file("out/sub/b.txt", bytes: 20)
    let folder = t.root + "/out"
    #expect(Providers.matches([e("a.txt", 10), e("sub/", 0), e("sub/b.txt", 20)], folder: folder, strip: nil))
    #expect(Providers.matches([e("top/", 0), e("top/a.txt", 10), e("top/._a.txt", 99)], folder: folder, strip: "top"))
    #expect(!Providers.matches([e("a.txt", 11)], folder: folder, strip: nil), "another size")
    #expect(!Providers.matches([e("a.txt", 10), e("gone.txt", 1)], folder: folder, strip: nil), "a file missing")
    #expect(!Providers.matches([e("a.txt/", 0)], folder: folder, strip: nil), "a file where a folder was")
    #expect(!Providers.matches([e("sub/", 0)], folder: folder, strip: nil), "no file at all")
    #expect(Providers.baseStem("Foo (1)") == "Foo")
    #expect(Providers.baseStem("Foo (draft)") == "Foo (draft)")
    #expect(Providers.baseStem("(1)") == "(1)")
}

// MARK: - An opened zip proven a spare copy (owner's decision 2026-12-13)

/// Sets every date in `rel` (the folder and all inside it, links not followed) to `days` ago.
/// Setting a date before a file's creation date moves its creation date back too.
private func ageAll(_ t: Tree, _ rel: String, days: Double) {
    let root = t.root + "/" + rel
    let at = time(nil) - Int(days * 86400)
    var times = [timeval(tv_sec: at, tv_usec: 0), timeval(tv_sec: at, tv_usec: 0)]
    for p in (FileManager.default.subpaths(atPath: root) ?? []).sorted().reversed() { lutimes(root + "/" + p, &times) }
    lutimes(root, &times)
}

/// Sets only the modified date of `path` (a link itself, not followed) to `days` ago; a later date
/// leaves the creation date as it was.
private func setModified(_ path: String, days: Double) {
    let at = time(nil) - Int(days * 86400)
    var times = [timeval(tv_sec: at, tv_usec: 0), timeval(tv_sec: at, tv_usec: 0)]
    #expect(lutimes(path, &times) == 0)
}

private func setBirth(_ path: String, days: Double) {
    var list = attrlist(
        bitmapcount: u_short(ATTR_BIT_MAP_COUNT), reserved: 0, commonattr: attrgroup_t(ATTR_CMN_CRTIME), volattr: 0, dirattr: 0,
        fileattr: 0, forkattr: 0)
    var at = timespec(tv_sec: time(nil) - Int(days * 86400), tv_nsec: 0)
    #expect(setattrlist(path, &list, &at, MemoryLayout<timespec>.size, 0) == 0)
}

/// `notes.zip`, downloaded `days` ago, unpacked into `Downloads/notes` a month before that (as
/// Archive Utility does: the unpacked files keep the dates in the zip). `change` runs on the folder
/// before it is dated, `after` once it is.
private func spareZip(
    days: Double = 10, fromWeb: Bool = true, dirs: [String] = [], change: (Tree) -> Void = { _ in },
    after: (Tree) -> Void = { _ in }
) -> (Tree, [String: CleanKit.Scanner.Candidate]) {
    let t = Tree()
    for (rel, bytes) in [("a.txt", 4000), ("sub/b.txt", 300)] {
        t.file("stage/notes/" + rel, bytes: bytes)
        t.file("Downloads/notes/" + rel, bytes: bytes)
    }
    for rel in dirs {
        t.dir("stage/notes/" + rel)
        t.dir("Downloads/notes/" + rel)
    }
    let zip = zipped(t, "stage/notes")
    change(t)
    ageAll(t, "Downloads/notes", days: days + 30)
    download(t, "notes.zip", zip, days: days, fromWeb: fromWeb)
    after(t)
    return (t, offered(t))
}

@Test func openedZipProvenASpareCopyIsColdAndTheFolderIsNeverOffered() {
    let (t, found) = spareZip()
    #expect(Set(found.keys) == ["notes.zip"], "the folder is never offered by this rule")
    let zip = found["notes.zip"]!
    #expect(tier(zip) == .cold)
    #expect(zip.verdict!.label == "notes.zip, already unpacked")
    #expect(zip.verdict!.reasons.first == "downloaded zip; its files are already unpacked in \u{201C}notes\u{201D}, unchanged")
    // The one-click clean takes the zip and nothing else: the folder is the user's.
    let r = rule("installers", "cost = \"redownload\"\ntier = \"review\"\n")
    let scanner = Scanner(catalog: Catalog(rules: [r]))
    let items = found.values.map { scanner.item(for: $0, measure: Measure(), running: []) }
    #expect(items.filter(\.tier.autoCleanable).map(\.path) == [t.root + "/Downloads/notes.zip"])
}

@Test func openedZipStaysForReviewWhenAnyConditionFails() {
    let cases: [(String, (Tree, [String: CleanKit.Scanner.Candidate]))] = [
        ("not downloaded from the web", spareZip(fromWeb: false)),
        ("6 days old", spareZip(days: 6)),
        ("created 3 days ago, modified long ago", spareZip(days: 40, after: { setBirth($0.root + "/Downloads/notes.zip", days: 3) })),
        ("a file of another size", spareZip(change: { $0.file("Downloads/notes/a.txt", bytes: 4001) })),
        ("a file edited after the zip, same size", spareZip(after: { $0.file("Downloads/notes/sub/b.txt", "y", bytes: 300) })),
        ("a file the user added", spareZip(after: { $0.file("Downloads/notes/mine.txt", bytes: 10) })),
        (
            "a file replaced after the zip, its folder left dated",
            spareZip(after: { t in
                t.file("Downloads/notes/sub/b.txt", bytes: 300)
                ageAll(t, "Downloads/notes", days: 40)
                t.file("Downloads/notes/a.txt", bytes: 4000)
            })
        ),
        ("modified 3 days ago, created long ago", spareZip(days: 40, after: { setModified($0.root + "/Downloads/notes.zip", days: 3) })),
        (
            "a file added, every date set back",  // only the walk limit is left to catch it
            spareZip(after: { t in
                t.file("Downloads/notes/sub/extra.txt", bytes: 10)
                ageAll(t, "Downloads/notes", days: 40)
            })
        ),
        (
            "a subfolder dated after the zip, its files left old",
            spareZip(after: { setModified($0.root + "/Downloads/notes/sub", days: 2) })
        ),
    ]
    for (why, (_, found)) in cases {
        #expect(found["notes.zip"].map(tier) == .review, "\(why)")
        #expect(found.values.allSatisfy { !cleanable.contains(tier($0)) }, "\(why)")
    }
}

@Test func openedZipWithALinkInItsFolderStaysForReview() {
    // The zip holds a 5-byte file; the folder holds a link of the same size in its place.
    let t = Tree()
    for (rel, bytes) in [("a.txt", 4000), ("c.txt", 5)] { t.file("stage/notes/" + rel, bytes: bytes) }
    t.file("Downloads/notes/a.txt", bytes: 4000)
    try! FileManager.default.createSymbolicLink(atPath: t.root + "/Downloads/notes/c.txt", withDestinationPath: "a.txt")
    let zip = zipped(t, "stage/notes")
    ageAll(t, "Downloads/notes", days: 40)
    download(t, "notes.zip", zip, days: 10)
    let got = offered(t)
    #expect(got["notes.zip"]!.verdict!.reasons.contains { $0.hasPrefix(sameSize) }, "same place, same size")
    #expect(tier(got["notes.zip"]!) == .review, "a link in the folder is never followed nor trusted")
}

@Test func encryptedOrZip64ZipIsNeverCold() {
    for (name, data) in [
        ("locked.zip", rawZip([("locked/a.txt", Data("abc".utf8))], flags: 1)),
        ("big.zip", rawZip([("big/a.txt", Data("abc".utf8))], zip64: true)),
    ] {
        let t = Tree()
        let stem = (name as NSString).deletingPathExtension
        t.file("Downloads/\(stem)/a.txt", "abc")
        ageAll(t, "Downloads/" + stem, days: 40)
        download(t, name, data, days: 10)
        #expect(Zip.entries(t.root + "/Downloads/" + name) == nil, "\(name): not a zip we read")
        #expect(offeredList(t).allSatisfy { !cleanable.contains(tier($0)) }, "\(name)")
    }
    // The same plain zip is read, and is a spare copy.
    let t = Tree()
    t.file("Downloads/plain/a.txt", "abc")
    ageAll(t, "Downloads/plain", days: 40)
    download(t, "plain.zip", rawZip([("plain/a.txt", Data("abc".utf8))]), days: 10)
    #expect(offeredList(t).map(tier) == [.cold], "the fixture differs only in the flag or the locator")
    let huge = Zip.Entry(name: "a", method: 0, packed: 0xFFFF_FFFF, size: 0xFFFF_FFFF, header: 0)
    #expect(!Zip.plain([huge]), "sizes that point to a zip64 record")
}

@Test func openedZipWithAnUnreadableFolderInsideStaysForReview() {
    // The zip holds the empty folder `locked/`; on disk it cannot be listed. (A file only in iCloud
    // cannot be made in a test: that guard is not tested here.)
    var locked = ""
    let (_, found) = spareZip(
        dirs: ["locked"],
        after: { t in
            locked = t.root + "/Downloads/notes/locked"
            #expect(chmod(locked, 0) == 0)
        })
    defer { chmod(locked, 0o755) }
    #expect(found["notes.zip"]!.verdict!.reasons.contains { $0.hasPrefix(sameSize) }, "same place, same size")
    #expect(tier(found["notes.zip"]!) == .review)
    // The same zip and folder, readable: a spare copy.
    #expect(chmod(locked, 0o755) == 0)
    #expect(spareZip(dirs: ["locked"]).1["notes.zip"].map(tier) == .cold)
}

/// `repo-main/` unpacked now, with the dates of a year ago copied onto it as Archive Utility does,
/// and `repo-main (1).zip`, with the same files, created `born` days from now and judged ten days
/// after that.
private func reDownloaded(born: Double) -> [String: CleanKit.Scanner.Candidate] {
    let t = Tree()
    for (rel, bytes) in [("a.txt", 4000), ("sub/b.txt", 300)] {
        t.file("stage/repo-main/" + rel, bytes: bytes)
        t.file("Downloads/repo-main/" + rel, bytes: bytes)
    }
    let zip = zipped(t, "stage/repo-main")
    ageAll(t, "Downloads/repo-main", days: 365)
    download(t, "repo-main (1).zip", zip, days: -born)
    setBirth(t.root + "/Downloads/repo-main (1).zip", days: -born)
    return offered(t, now: Int64(time(nil)) + Int64((born + 10) * 86400))
}

@Test func folderUnpackedFromAnOlderDownloadNeverProvesANewerZip() {
    // Downloaded 20 days ago, unpacked since: a spare copy.
    #expect(reDownloaded(born: -20)["repo-main (1).zip"].map(tier) == .cold)
    // Downloaded again after the folder was unpacked (from the first download): the names, sizes and
    // dates all match, but no file of the folder can have come from this zip.
    let found = reDownloaded(born: 20)
    #expect(found["repo-main (1).zip"]!.verdict!.reasons.contains { $0.hasPrefix(sameSize) })
    #expect(tier(found["repo-main (1).zip"]!) == .review)
}

@Test func twoEntriesNeverMatchOneFile() {
    for (why, names) in [
        ("names that differ only in case", ["n/Notes.txt", "n/notes.txt"]),
        ("the same name in two Unicode forms", ["n/caf\u{E9}.txt", "n/cafe\u{301}.txt"]),
        ("the same name twice", ["n/notes.txt", "n/notes.txt"]),
    ] {
        let t = Tree()
        t.file("Downloads/" + names[1], "abc")
        ageAll(t, "Downloads/n", days: 40)
        download(t, "n.zip", rawZip(names.map { ($0, Data("abc".utf8)) }), days: 10)
        #expect(Zip.entries(t.root + "/Downloads/n.zip")?.count == 2, "\(why): the fixture is a zip we read")
        let found = offered(t)
        #expect(found["n.zip"].map(tier) == .review, "\(why)")
        #expect(!(found["n.zip"]?.verdict?.reasons.contains { $0.hasPrefix(sameSize) } ?? true), "\(why): one file is not two")
    }
}

/// `n.zip` beside a folder `n` holding `a.txt` ("abc") and `hidden.txt`, unpacked long before the
/// zip was downloaded: everything a spare copy needs, except what the zip itself breaks.
private func beside(_ zip: Data) -> (Tree, [CleanKit.Scanner.Candidate]) {
    let t = Tree()
    t.file("Downloads/n/a.txt", "abc")
    t.file("Downloads/n/hidden.txt", "abc")
    ageAll(t, "Downloads/n", days: 40)
    download(t, "n.zip", zip, days: 10)
    return (t, offeredList(t))
}

@Test func hostileZipIsNeverCold() {
    let both = [("n/a.txt", Data("abc".utf8)), ("n/hidden.txt", Data("abc".utf8))]
    // The control: an honest zip of the folder, with sidecars in both places they are written, is a spare copy.
    let honest = rawZip(both + [("n/._a.txt", Data("12345".utf8)), ("__MACOSX/", Data()), ("__MACOSX/n/._a.txt", Data("12".utf8))])
    #expect(beside(honest).1.map(tier) == [.cold])
    let unread: [(String, Data)] = [
        (
            "the end record counts one entry of two",
            rawZip(
                both,
                tamper: {
                    $0.count = 1; $0.onDisk = 1
                })
        ),
        ("entries on this disk differ from the total", rawZip(both, tamper: { $0.onDisk = 1 })),
        ("bytes between the directory and the end record", rawZip(both, tamper: { $0.gap = Data(repeating: 0, count: 4) })),
        ("bytes after the end record", rawZip(both, tamper: { $0.trailer = Data(repeating: 0, count: 4) })),
        ("a directory cut short", rawZip(both, tamper: { $0.dir = Data($0.dir.dropLast(10)) })),
        (
            "a name longer than the directory",
            rawZip(
                both,
                tamper: {
                    $0.dir[$0.dir.startIndex + 28] = 0xFF; $0.dir[$0.dir.startIndex + 29] = 0xFF
                })
        ),
    ]
    for (why, data) in unread {
        let (t, found) = beside(data)
        #expect(Zip.entries(t.root + "/Downloads/n.zip") == nil, "\(why): not a zip we read")
        #expect(found.allSatisfy { !cleanable.contains(tier($0)) }, "\(why)")
    }
    let read: [(String, Data)] = [
        ("a `._` file with no file of that name", rawZip(both + [("n/._b.txt", Data("12345".utf8))])),
        ("a file of its own in __MACOSX", rawZip(both + [("__MACOSX/evil.txt", Data("abc".utf8))])),
        ("a sidecar in __MACOSX that climbs out of it", rawZip(both + [("__MACOSX/../._a.txt", Data("abc".utf8))])),
    ]
    for (why, data) in read {
        let (t, found) = beside(data)
        #expect(Zip.entries(t.root + "/Downloads/n.zip")?.isEmpty == false, "\(why): the fixture is a zip we read")
        #expect(found.map(tier) == [.review], "\(why)")
    }
}

@Test func zipWhoseSizesPointToZip64IsNeverCold() {
    // A size of 0xFFFFFFFF with no zip64 record: the real size is elsewhere, so the listing is not whole.
    let t = Tree()
    let big = t.file("Downloads/big/a.txt", "abc")
    let f = FileHandle(forWritingAtPath: big)!
    try! f.truncate(atOffset: 0xFFFF_FFFF)  // sparse: no disk space used
    try! f.close()
    ageAll(t, "Downloads/big", days: 40)
    download(t, "big.zip", rawZip([("big/a.txt", Data("abc".utf8))], claim: ["big/a.txt": 0xFFFF_FFFF]), days: 10)
    let found = offered(t)
    #expect(found["big.zip"]!.verdict!.reasons.contains { $0.hasPrefix(sameSize) }, "same place, same size")
    #expect(tier(found["big.zip"]!) == .review)
}

@Test func unchangedWalksNoFurtherThanTheZipCouldMake() {
    let t = Tree()
    for i in 0..<5 { t.file("f/\(i).txt") }
    ageAll(t, "f", days: 40)
    let now = timespec(tv_sec: time(nil), tv_nsec: 0)
    #expect(Providers.unchanged(t.root + "/f", since: now, limit: 5))
    #expect(!Providers.unchanged(t.root + "/f", since: now, limit: 4))
    #expect(!Providers.unchanged(t.root + "/f", since: timespec(tv_sec: time(nil) - 50 * 86400, tv_nsec: 0), limit: 5))
    // Dates at the ends of the range are compared, never multiplied: no overflow, and never a yes.
    #expect(!Providers.unchanged(t.root + "/f", since: timespec(tv_sec: .max, tv_nsec: 999_999_999), limit: 5))
    #expect(!Providers.unchanged(t.root + "/f", since: timespec(tv_sec: .min, tv_nsec: 0), limit: 5))
    let e = { (name: String) in Zip.Entry(name: name, method: 0, packed: 1, size: 1, header: 0) }
    #expect(Providers.places([e("top/a/b.txt"), e("top/c.txt"), e("__MACOSX/x"), e("top/._c.txt")]) == 4)
    #expect(Providers.places([e("top/a/b.txt"), e("top/c.txt"), e("top/._c.txt")], strip: "top") == 3, "top is the folder itself")
    #expect(Providers.places([e("top/c.txt"), e("top/._d.txt")]) == 3, "a `._` file with no file of that name counts")
}

@Test func zipIsAnAppOnlyWhenItHoldsOneAppAndNothingElse() throws {
    let t = Tree()
    app(t, "One", id: "com.example.one", in: "a")
    app(t, "One", id: "com.example.one", in: "b/both")
    app(t, "Two", id: "com.example.two", in: "b/both")
    t.file("c/One.app/readme.txt")
    func id(_ folder: String) throws -> String? {
        let path = t.root + "/test.zip"
        try zipped(t, folder).write(to: URL(fileURLWithPath: path))
        return Zip.appBundleID(path)
    }
    #expect(try id("a/One.app") == "com.example.one")
    #expect(try id("b/both") == nil, "a folder of apps is not an installer of one app")
    #expect(try id("c/One.app") == nil, "no Info.plist")
    try Data("PK not a zip at all, just some bytes".utf8).write(to: URL(fileURLWithPath: t.root + "/bad.zip"))
    #expect(Zip.appBundleID(t.root + "/bad.zip") == nil)
}

// MARK: - Ignore list

private func item(_ path: String, rule: String = "r", tier: Tier = .junk) -> Item {
    Item(
        path: path, rule: rule, name: "n", group: "", bucket: "b", cost: .none, tier: tier, reasons: ["why"], rebuild: nil,
        measure: Measure())
}

@Test func ignoredItemsLeaveEveryReport() {
    let list = IgnoreList(paths: ["/h/Library/Caches/Keep", "/h/big/inner"], rules: ["npm.cache"])
    let out = list.apply([
        item("/h/Library/Caches/Keep"), item("/h/library/caches/keep/sub"), item("/h/Library/Caches/Keeper"),
        item("/h/.npm", rule: "npm.cache"), item("/h/big"), item("/h/big", tier: .protected),
    ])
    #expect(out.map(\.path) == ["/h/Library/Caches/Keeper", "/h/big", "/h/big"])
    #expect(out[0].tier == .junk && out[0].reasons == ["why"])
    #expect(out[1].tier == .review, "it holds an ignored path: cleaning it would move that too")
    #expect(out[1].reasons[0].contains("/h/big/inner"))
    #expect(out[2].tier == .protected)
    func finding(_ p: String) -> FreshFinding {
        FreshFinding(path: p, bytes: 1, kind: .other, owner: .none, confidence: .likely, reason: "")
    }
    #expect(list.apply([finding("/h/Library/Caches/Keep/x"), finding("/h/big"), finding("/h/other")]).map(\.path) == ["/h/other"])
}

/// Even an empty one: its size cannot give it away, so the folder around it must not be cleaned.
@Test func aFolderAroundAnItemIgnoredByRuleNeedsADecision() {
    let out = IgnoreList(rules: ["t.kept"]).apply([
        item("/h/Library/Caches/Foo"), item("/h/Library/Caches/Foo/deep/keep", rule: "t.kept"), item("/h/Library/Caches/Foobar"),
        item("/h/Library", tier: .protected),
    ])
    #expect(out.map(\.path) == ["/h/Library/Caches/Foo", "/h/Library/Caches/Foobar", "/h/Library"])
    #expect(out.map(\.tier) == [.review, .junk, .protected])
    #expect(out[0].reasons[0].contains("/h/Library/Caches/Foo/deep/keep"))
}

@Test func ignoreStoreKeepsPathsAndRulesAndNeverWritesOverAFileItCannotRead() throws {
    let t = Tree()
    let store = FileIgnoreStore(home: t.root)
    #expect(store.list() == IgnoreList())
    try store.add(t.root + "/Library/Caches/Keep/")
    try store.add(t.root + "/Library/./Caches/x/../Keep")
    try store.add("npm.cache")
    #expect(IgnoreList.entry("/private/tmp/a/").path == "/private/tmp/a", "kept as the scanner sees it, not rewritten to /tmp")
    #expect(store.list() == IgnoreList(paths: [t.root + "/Library/Caches/Keep"], rules: ["npm.cache"]))
    #expect(Paths.exists(t.root + "/Library/Application Support/clmfm/ignore.json"))
    try store.remove("npm.cache")
    try store.remove(t.root + "/Library/Caches/Keep")
    #expect(store.list() == IgnoreList())

    t.file("Library/Application Support/clmfm/ignore.json", "{ not json")
    #expect(store.list().damaged)
    #expect(throws: IgnoreError.self) { try store.add("npm.cache") }
    #expect(try String(contentsOfFile: t.root + "/Library/Application Support/clmfm/ignore.json", encoding: .utf8) == "{ not json")
    // What the user hid is unknown, so nothing may be cleaned without them.
    let out = store.list().apply([item("/h/a"), item("/h/b", tier: .warm), item("/h/c", tier: .protected)])
    #expect(out.map(\.tier) == [.review, .review, .protected])
}

@Test func ignoreEntriesMatchThroughSymlinks() throws {
    let t = Tree()
    let real = t.dir("real/cache")
    try FileManager.default.createSymbolicLink(atPath: t.root + "/link", withDestinationPath: t.root + "/real")
    // Typed through the link, found by its real path, and the other way round. `/tmp` is itself a link.
    #expect(IgnoreList(paths: [t.root + "/link/cache"]).hides(path: real + "/x"))
    #expect(IgnoreList(paths: [real]).hides(path: t.root + "/link/cache"))
    #expect(IgnoreList(paths: ["/tmp/clmfm-none/x"]).hides(path: "/private/tmp/clmfm-none/x/y"))
    #expect(!IgnoreList(paths: [t.root + "/link/cache"]).hides(path: t.root + "/real/other"))
    let held = IgnoreList(paths: [t.root + "/link/cache/keep"]).apply([item(real)])
    #expect(held.map(\.tier) == [.review], "it holds an ignored path, whichever way that was typed")
}

@Test func scanDropsIgnoredItems() {
    let t = Tree()
    t.file("a/blob", bytes: 5000); t.file("b/blob", bytes: 5000); t.file("c/inner/blob", bytes: 5000)
    func scan(_ ignore: IgnoreList) -> [String: Tier] {
        var rules: [Rule] = []
        for (id, path) in [("t.a", "a"), ("t.b", "b"), ("t.c", "c")] {
            var r = Rule.stub(id: id); r.cost = .none; r.paths = [t.root + "/" + path]
            rules.append(r)
        }
        var o = ScanOptions()
        o.minBytes = 0; o.index = .off; o.ignore = ignore; o.home = t.root
        let items = CleanKit.Scanner(catalog: Catalog(rules: rules), options: o).scan().items
        return Dictionary(uniqueKeysWithValues: items.map { (($0.path as NSString).lastPathComponent, $0.tier) })
    }
    #expect(scan(IgnoreList()) == ["a": .junk, "b": .junk, "c": .junk])
    #expect(scan(IgnoreList(paths: [t.root + "/a", t.root + "/c/inner"], rules: ["t.b"])) == ["c": .review])
}

// MARK: - Sandboxed app caches

/// A container's cache goes by age only when its app is neither running nor installed (scorecard `container-cache`).
@Test func containerCacheIsHeldWhileItsAppRunsOrIsInstalled() {
    let t = Tree()
    for id in [
        "com.example.reader", "com.example.viewer.share", "com.example.mail", "com.apple.news", "com.agilebits.onepassword7",
        "com.example.open", "com.example.kept",
    ] {
        t.file("Library/Containers/\(id)/Data/Library/Caches/blob", "x")
    }
    // No Caches folder, and a Caches that is a link: never listed.
    t.file("Library/Containers/com.example.docs/Data/Documents/letter.txt", "mine")
    t.dir("Library/Containers/com.example.linked/Data/Library")
    try! FileManager.default.createSymbolicLink(
        atPath: t.root + "/Library/Containers/com.example.linked/Data/Library/Caches",
        withDestinationPath: t.root + "/Library/Containers/com.example.docs")
    // The shipped rule: its ages and exclude list are what is tested.
    let r = Catalog.load(from: rulesRoot).rules.first { $0.id == "clmfm.container-caches" }!
    // Processes report open files by their real path.
    let openFile = (Paths.real(t.root)! + "/Library/Containers/com.example.open/Data/Library/Caches/blob").lowercased()
    func found(running: Set<String>?, open: [String: String]? = [:]) -> [String: CleanKit.Scanner.Candidate] {
        let out = Providers.containerCaches(
            r, home: t.root, installed: ["com.example.kept"], running: { running }, openFiles: { open })
        return Dictionary(
            uniqueKeysWithValues: out.map { (String($0.path.dropFirst(t.root.count + 20)).components(separatedBy: "/")[0], $0) })
    }
    // Months old: the age call alone would make every one of them cold.
    var old = Measure()
    old.newest = Int64(Date().timeIntervalSince1970) - 90 * 86400
    func tier(_ c: CleanKit.Scanner.Candidate) -> Tier {
        Scanner(catalog: Catalog(rules: [r])).item(for: c, measure: old, running: []).tier
    }
    let all = found(running: ["com.example.viewer", "com.example.mail.helper"], open: [openFile: "Reader"])
    #expect(
        Set(all.keys) == ["com.example.reader", "com.example.viewer.share", "com.example.mail", "com.example.open", "com.example.kept"])
    #expect(tier(all["com.example.reader"]!) == .cold)
    // Ten days unused is not a month: it waits, never idle at the 3-day default.
    var recent = Measure()
    recent.newest = Int64(Date().timeIntervalSince1970) - 10 * 86400
    #expect(Scanner(catalog: Catalog(rules: [r])).item(for: all["com.example.reader"]!, measure: recent, running: []).tier == .warm)
    #expect(all["com.example.reader"]!.path == t.root + "/Library/Containers/com.example.reader/Data/Library/Caches")
    #expect(tier(all["com.example.viewer.share"]!) == .hot, "an extension of a running app")
    #expect(tier(all["com.example.mail"]!) == .hot, "a running helper of the app")
    #expect(tier(all["com.example.open"]!) == .hot, "a file in it is open")
    #expect(tier(all["com.example.kept"]!) == .review, "its app is installed")
    // Could not tell what runs, or what is open: nothing goes.
    #expect(found(running: nil).values.allSatisfy { tier($0) == .hot })
    #expect(found(running: [], open: nil).values.allSatisfy { tier($0) == .hot })
}

@Test func anInstallerNeverOpenedInTwoWeeksIsOfferedForReview() {
    let t = Tree()
    download(t, "Unopened.dmg", diskImage, days: 20)
    download(t, "Opened.dmg", diskImage, days: 20)
    download(t, "Unknown.dmg", diskImage, days: 20)
    download(t, "Fresh.dmg", diskImage, days: 5)
    let r = rule("installers", "cost = \"redownload\"\ntier = \"review\"\n")
    let use: (String) -> Providers.InstallerUse = { path in
        switch (path as NSString).lastPathComponent {
        case "Opened.dmg": .at(Date())
        case "Unknown.dmg": .unknown
        default: .never
        }
    }
    let found = Providers.installers(r, home: t.root, apps: [], now: Int64(Date().timeIntervalSince1970), lastOpened: use)
    #expect(found.map { ($0.path as NSString).lastPathComponent } == ["Unopened.dmg"])
    #expect(found.first?.verdict?.tier == .review)
    #expect(found.first?.verdict?.reasons == ["installer downloaded 20 d ago and never opened"])
}

/// Rule ids were renamed: what someone hid under the old id stays hidden, and an id of another pack is left alone.
@Test func hiddenRulesSurviveTheirNewIds() throws {
    let saved = #"{"paths": [], "rules": ["mole.user.arc-code-cache", "npm.cache", "ported.user.arc-code-cache"]}"#
    let list = try JSONDecoder().decode(IgnoreList.self, from: Data(saved.utf8))
    #expect(list.rules == ["ported.user.arc-code-cache", "npm.cache"])
    #expect(list.hides(rule: "ported.user.arc-code-cache"))
}
