import Foundation
import Testing

@testable import CleanKit

/// `clm store`, `clm install` and `clm updates install`, against the stand-in brew. What holds for every command with a plan
/// is in `CLIBrewApprovalTests`.
@Suite struct CLIInstallTests {
    private func ready() throws -> (CLIFixture, FakeBrew) {
        let fx = try CLIFixture()
        return (fx, try FakeBrew(fx))
    }

    @Test func theStoreOnlyReads() throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let info = try brew.run(["store", "info", "figma", "--json"]), app = try #require(info.json as? [String: Any])
        #expect(info.status == 0 && app["version"] as? String == "2.0" && app["installed"] as? Bool == true)
        #expect(Set(app.keys) == ["token", "name", "summary", "homepage", "version", "pricing", "installs30d", "installed"])
        for token in ["fig", "Figma", "--zap", "a/b/c"] {
            #expect(try brew.run(["store", "info", "--json", "--", token]).failedCleanly(1, "error"), "\(token)")
        }
        let list = try brew.run(["store", "list", "--json"]), all = try #require(list.json as? [String: Any])
        #expect(list.status == 0 && (all["problems"] as? [String])?.isEmpty == true)
        let groups = try #require(all["collections"] as? [[String: Any]])
        #expect(groups.count > 3 && groups.allSatisfy { ($0["apps"] as? [[String: Any]])?.isEmpty == false })
        // Without a catalog the collections still show, and the answer says what is missing.
        try brew.offline()
        try brew.take(FakeBrew.saved)
        let offline = try brew.run(["store", "list", "--json"])
        #expect(offline.status == 0 && ((offline.json as? [String: Any])?["problems"] as? [String])?.count == 1)
        #expect(try brew.run(["install", "firefox"]).failedCleanly(1, "error"))
        #expect(brew.changes.isEmpty)
    }

    @Test func onlyAnAppOfTheCatalogGetsAPlan() throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        for name in [
            "user/tap/app", "--zap", "-f", "", "../firefox", "fire fox", "firefox;id", "https://x.y/z.rb", "firefox\nnotes",
        ] {
            // One bad name stops the whole command, not only itself.
            let r = try brew.run(["install", "--dry-run", "--json", "--", "notes", name])
            #expect(r.failedCleanly(2, "refused"), "\(name): \(r.status) \(r.err)")
        }
        #expect(try brew.run(["install", "--zap", "firefox"]).failedCleanly(64, "usage"))
        #expect(try brew.run(["install"]).failedCleanly(64, "usage"))
        let some = try brew.run(["install", "Notes", "figma", "notes", "--dry-run", "--json"])
        #expect(some.status == 0 && some.ids("refused") == ["figma"] && some.ids("subjects") == ["notes"])
        #expect((some.json as? [String: Any])?["arguments"] as? [String] == ["figma", "notes"])
        // A name, but not in the catalog: unknown (1), as everywhere.
        #expect(try brew.run(["install", "--dry-run", "--json", "notes", "nope"]).failedCleanly(1, "error"))
        // Nothing to do is not a refusal.
        let none = try brew.run(["install", "figma", "--json"])
        #expect(none.status == 0 && none.err.isEmpty && (none.json as? [String: Any])?["planId"] == nil, "\(none.err)")
        #expect(none.reasons("refused") == "already installed")
        #expect(brew.changes.isEmpty)
    }

    /// Homebrew's own words for a cask that needs others (formulae.brew.sh/api/cask/aptible.json, ace-link.json).
    static func needs(cask: [String] = [], formula: [String] = []) -> [String: Any] {
        var d: [String: Any] = ["macos": [String: Any]()]
        if !cask.isEmpty { d["cask"] = cask }
        if !formula.isEmpty { d["formula"] = formula }
        return ["depends_on": d]
    }

    @Test func anAppThatNeedsACommandLineToolIsRefusedAndOneItNeedsIsInThePlan() throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let every = ["big_sur", "monterey", "ventura", "sonoma", "sequoia", "tahoe", "golden_gate"].flatMap { [$0, "arm64_" + $0] }
        let versions = [
            "firefox": "140.0", "notes": "2.0", "figma": "2.0", "cli": "1.0", "ace": "1.0", "dock": "4.0", "deep": "1.0",
            "orphan": "1.0", "java": "1.0", "odd": "1.0", "varied": "1.0", "loop": "1.0",
        ]
        try brew.catalog(
            versions,
            more: [
                "cli": Self.needs(formula: ["libfido2"]), "ace": Self.needs(cask: ["dock"]), "deep": Self.needs(cask: ["cli"]),
                "orphan": Self.needs(cask: ["missing"]), "java": ["depends_on": ["java": "8"]],
                "odd": ["depends_on": ["formula": [1]]], "loop": Self.needs(cask: ["loop"]),
                // Only this Mac's own entry asks for the tool: it still counts.
                "varied": ["variations": Dictionary(uniqueKeysWithValues: every.map { ($0, Self.needs(formula: ["ffmpeg"])) })],
            ])
        for (token, words) in [
            ("cli", "libfido2"), ("deep", "libfido2"), ("orphan", "missing"), ("java", "java"), ("odd", "formula"), ("varied", "ffmpeg"),
            ("loop", "itself"),
        ] {
            let r = try brew.run(["install", token, "--json"])
            #expect(r.failedCleanly(2, "refused") && r.err.contains(words), "\(token): \(r.err)")
            let shown = try brew.run(["install", token, "--dry-run", "--json"])
            #expect(shown.ids("subjects").isEmpty && shown.reasons("refused").contains(words), "\(token)")
        }
        #expect(try brew.run(["install", "cli", "--json"]).err.contains("command line tool"))
        // A cask it needs is in the plan first, said to be for it, and is checked as a named one.
        let (id, plan) = try brew.plan(["install", "ace", "notes"])
        #expect((plan["subjects"] as? [[String: String]])?.map { $0["id"] ?? "" } == ["dock", "ace", "notes"])
        #expect((plan["subjects"] as? [[String: String]])?.first?["neededBy"] == "ace")
        let r = try brew.apply(["install", "ace", "notes"], id)
        #expect(r.status == 0 && r.ids("done") == ["dock", "ace", "notes"], "\(r.out) \(r.err)")
        #expect(
            brew.changes == [
                "fetch --cask dock", "install --cask dock", "fetch --cask ace", "install --cask ace", "fetch --cask notes",
                "install --cask notes",
            ])
        // One already installed is neither in the plan nor asked again.
        try brew.take("Caskroom/ace")
        #expect(try brew.plan(["install", "ace"]).plan["subjects"].flatMap { $0 as? [[String: String]] }?.map { $0["id"] } == ["ace"])
    }

    /// Homebrew follows what a cask needs through casks that are already installed too
    /// (`Utils::TopologicalHash.graph_package_dependencies`): it installs what is missing anywhere in the chain, and with
    /// its command line tools forbidden it fails on a tool anywhere in it. The plan says so first.
    @Test func whatAnInstalledAppNeedsIsFollowedToo() throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        var versions = [
            "top": "1.0", "mid": "1.0", "leaf": "1.0", "tooled": "1.0", "holder": "1.0", "a": "1.0", "b": "1.0", "figma": "2.0",
        ]
        var more: [String: [String: Any]] = [
            "top": Self.needs(cask: ["mid"]), "mid": Self.needs(cask: ["leaf"]),
            "tooled": Self.needs(cask: ["holder"]), "holder": Self.needs(formula: ["ffmpeg"]),
            "a": Self.needs(cask: ["b"]), "b": Self.needs(cask: ["a"]),
        ]
        // A chain longer than clm follows, every link installed but the first.
        let chain = (0...13).map { "c\($0)" }
        for (i, token) in chain.enumerated() {
            versions[token] = "1.0"
            if i < 13 { more[token] = Self.needs(cask: [chain[i + 1]]) }
            if i > 0 { try brew.installed(token) }
        }
        try brew.catalog(versions, more: more)
        for token in ["mid", "holder", "b"] { try brew.installed(token) }

        // `mid` is installed, and what it needs is not: that one goes in the plan, before the app that was asked for.
        let (id, plan) = try brew.plan(["install", "top"])
        #expect((plan["subjects"] as? [[String: String]])?.map { $0["id"] ?? "" } == ["leaf", "top"], "\(plan)")
        let done = try brew.apply(["install", "top"], id)
        #expect(done.status == 0 && done.ids("done") == ["leaf", "top"], "\(done.out) \(done.err)")
        // An installed app in the chain needs a tool: brew would stop on it, so the plan refuses up front.
        for (token, words) in [("tooled", "command line tool ffmpeg"), ("a", "needs itself"), ("c0", "deep")] {
            let r = try brew.run(["install", token, "--dry-run", "--json"])
            #expect(r.status == 0 && r.ids("subjects").isEmpty && r.reasons("refused").contains(words), "\(token): \(r.out)")
        }
        // A chain within the limit is followed to its end.
        try brew.take("Caskroom/c2")
        #expect(try brew.plan(["install", "c2"]).plan["subjects"].flatMap { $0 as? [[String: String]] }?.map { $0["id"] } == ["c2"])
        // An update is held to the same: the installed app it needs has a need of its own.
        try brew.catalog(versions, more: more.merging(["figma": Self.needs(cask: ["holder"])]) { $1 })
        let update = try brew.run(["updates", "install", "figma", "--dry-run", "--json"])
        #expect(update.ids("subjects").isEmpty && update.reasons("refused").contains("command line tool ffmpeg"), "\(update.out)")
        // An installed app in the chain that is gone from the catalog: what it needs is not known.
        try brew.catalog(versions.filter { $0.key != "mid" }, more: more)
        try brew.take("Caskroom/top")
        #expect(try brew.run(["install", "top", "--dry-run", "--json"]).reasons("refused").contains("mid is not in Homebrew's catalog"))
    }

    @Test func anAppIsNeverInstalledBeforeTheOneItNeeds() throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        try brew.catalog(["ace": "1.0", "dock": "4.0"], more: ["ace": Self.needs(cask: ["dock"])])
        let args = ["install", "ace"], id = try brew.plan(args).id
        // brew says dock worked, and it did not: ace is not started, or brew would install dock itself.
        try brew.put("bin/brew", FakeBrew.script.replacingOccurrences(of: "put_cask \"$3\"", with: "[ $3 = dock ] || put_cask $3"))
        let r = try brew.apply(args, id)
        #expect(r.failedCleanly(1, "error") && r.ids("failed") == ["dock", "ace"], "\(r.out)")
        #expect(r.reasons("failed").contains("needs dock"))
        #expect(brew.changes == ["fetch --cask dock", "install --cask dock"])
    }

    /// The catalog changed between the plan and the yes: a newer version that needs more is not installed blindly.
    @Test(arguments: ["formula", "cask"]) func aNewerVersionThatNeedsMoreIsNotInstalled(_ what: String) throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let args = ["install", "notes"], id = try brew.plan(args).id
        let needs = what == "formula" ? Self.needs(formula: ["unar"]) : Self.needs(cask: ["dock"])
        // The copy saved for the plan is minutes old at most: the yes still reads the catalog again.
        try brew.catalog(["notes": "3.0", "dock": "4.0"], more: ["notes": needs], keepSaved: true)
        let r = try brew.apply(args, id)
        #expect(r.failedCleanly(1, "error") && r.ids("failed") == ["notes"], "\(r.out)")
        #expect(r.reasons("failed").contains(what == "formula" ? "unar" : "not in the plan"))
        #expect(brew.changes.isEmpty)
    }

    @Test(arguments: ["formula", "cask", "later"]) func anUpdateThatNeedsMoreIsRefused(_ what: String) throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let args = ["updates", "install", "figma"], needs = what == "cask" ? Self.needs(cask: ["dock"]) : Self.needs(formula: ["unar"])
        let shown = ["figma": "2.0", "dock": "4.0"]
        if what != "later" { try brew.catalog(shown, more: ["figma": needs]) }
        let plan = try brew.run(args + ["--dry-run", "--json"])
        if what == "later" {
            // Planned when it needed nothing; the newest version now needs a tool.
            let id = try #require((plan.json as? [String: Any])?["planId"] as? String)
            try brew.catalog(shown, more: ["figma": needs], keepSaved: true)
            let r = try brew.apply(args, id)
            #expect(r.failedCleanly(1, "error") && r.reasons("failed").contains("unar"), "\(r.out)")
        } else {
            #expect(plan.status == 0 && plan.ids("subjects").isEmpty, "\(plan.err)")
            #expect(plan.reasons("refused").contains(what == "cask" ? "clm install dock" : "unar"), "\(plan.out)")
        }
        #expect(brew.changes.isEmpty)
    }

    @Test func anAppAlreadyUpToDateIsNothingToDo() throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        try brew.put("../Applications/Figma.app/Contents/Info.plist", FakeBrew.plist("2.0"))
        try brew.put("outdated.json", #"{"formulae": [], "casks": []}"#)
        let r = try brew.run(["updates", "install", "figma", "--json"])
        #expect(r.status == 0 && r.err.isEmpty && (r.json as? [String: Any])?["planId"] == nil, "\(r.err)")
        #expect(r.reasons("refused") == "already up to date")
        #expect(brew.changes.isEmpty)
    }

    @Test func whatChangedSinceThePlanIsNotInstalledBlindly() throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let args = ["install", "firefox", "notes"], id = try brew.plan(args).id
        try brew.installed("firefox")
        try brew.catalog(["firefox": "140.0"], keepSaved: true)
        let r = try brew.apply(args, id)
        #expect(r.failedCleanly(1, "error") && r.ids("skipped") == ["firefox"] && r.ids("failed") == ["notes"], "\(r.out)")
        #expect(brew.changes.isEmpty)
        // A newer version installs, and the result says so.
        try brew.catalog(["notes": "2.0"])
        let later = try brew.plan(["install", "notes"]).id
        try brew.catalog(["notes": "3.0"], keepSaved: true)
        let done = try #require((try brew.apply(["install", "notes"], later).json as? [String: Any])?["done"] as? [[String: String]])
        #expect(done == [["id": "notes", "kind": "cask", "name": "Notes", "version": "2.0", "versionNow": "3.0"]])
    }

    @Test(arguments: [["install", "firefox"], ["updates", "install", "figma"]]) func thereIsNeverAPasswordPrompt(_ args: [String]) throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let id = try brew.plan(args).id, step = args[0] == "install" ? "install" : "upgrade"
        try brew.put("fail-\(step)", "sudo: a password is required\nError: Failure while executing\n")
        let r = try brew.apply(args, id)
        #expect(r.failedCleanly(1, "error") && r.reasons("failed").contains("needs an administrator password"), "\(r.out)")
        for step in ["fetch", step] {
            #expect(try brew.environment(step).split(separator: "\n").contains("SUDO_ASKPASS=/usr/bin/false"))
        }
        #expect(!brew.changes.contains { $0.contains("sudo") || $0.contains("--zap") || $0.contains("--force") })
        #expect(!FileManager.default.fileExists(atPath: fx.home.path + "/Library/Application Support/clmfm/askpass.js"))
    }

    @Test func oneFailureLeavesTheOthersDone() throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let args = ["install", "firefox", "notes"], id = try brew.plan(args).id
        // brew says it worked, and it did not.
        try brew.put("bin/brew", FakeBrew.script.replacingOccurrences(of: "put_cask \"$3\"", with: "[ $3 = notes ] || put_cask $3"))
        let r = try brew.run(args + ["--yes", "--approved", id, "--json", "--progress"])
        #expect(r.status == 1 && r.ids("done") == ["firefox"] && r.ids("failed") == ["notes"], "\(r.out)")
        let steps = r.err.split(separator: "\n").filter { $0.hasPrefix(#"{"progress""#) }
        #expect(steps.count == 3 && steps.last?.contains(#""done":2"#) == true, "\(r.err)")
    }

    /// A stop ends a download at once. An app that brew is putting in place is finished, and the next one is not started.
    @Test(arguments: ["fetch", "install"]) func aStopNeverLeavesHalfAnApp(_ step: String) throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let args = ["install", "firefox", "notes"], id = try brew.plan(args).id
        try brew.put("hold-\(step)")
        let run = try fx.start(args + ["--yes", "--approved", id, "--json"], env: brew.env)
        try brew.wait(for: "\(step) --cask firefox")
        run.process.terminate()
        if step == "install" {
            usleep(300_000)
            #expect(run.process.isRunning)
            try brew.take("hold-install")
        }
        let r = run.finish()
        #expect(r.status == 1 && r.ids("done") == (step == "install" ? ["firefox"] : []), "\(r.out) \(r.err)")
        #expect(r.ids("failed").contains("notes"))
        #expect(brew.changes == (step == "install" ? ["fetch --cask firefox", "install --cask firefox"] : ["fetch --cask firefox"]))
    }

    @Test(arguments: ["version", "gone", "other", "current"]) func anAppThatChangedSinceThePlanIsNotUpdated(_ what: String) throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let args = ["updates", "install", "figma"], id = try brew.plan(args).id, plist = "../Applications/Figma.app/Contents/Info.plist"
        switch what {
        case "version": try brew.put(plist, FakeBrew.plist("1.5"))
        case "gone": try FileManager.default.removeItem(atPath: brew.figma)
        case "other": try brew.put(plist, FakeBrew.plist("1.0").replacingOccurrences(of: "com.figma", with: "com.evil"))
        default: try brew.put(plist, FakeBrew.plist("2.0"))
        }
        let r = try brew.apply(args, id)
        #expect(r.ids(what == "current" ? "skipped" : "failed") == ["figma"] && r.status == (what == "current" ? 0 : 1), "\(r.out)")
        #expect(brew.changes.isEmpty)
    }

    @Test func updatesAreNamedAndAllMeansThePlan() throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        #expect(try brew.run(["updates", "install"]).failedCleanly(64, "usage"))
        #expect(try brew.run(["updates", "install", "figma", "--all"]).failedCleanly(64, "usage"))
        #expect(try brew.run(["updates", "install", "Fig"]).failedCleanly(1, "error"))
        let (_, plan) = try brew.plan(["updates", "install", "--all"])
        #expect(plan["arguments"] as? [String] == ["figma"] && (plan["apply"] as? String)?.contains("--all") == false)
        // Any name of the app fits its plan; the name of another one does not.
        let id = try brew.plan(["updates", "install", brew.figma]).id
        #expect(try brew.apply(["updates", "install", "figma", "firefox"], id).failedCleanly(2, "refused"))
        let r = try brew.apply(["updates", "install", "com.figma.desktop"], id)
        #expect(r.status == 0 && r.ids("done") == ["figma"], "\(r.out) \(r.err)")
        // An app Homebrew did not install stays in `refused`, and the same words still fit the plan.
        try brew.put("../Applications/Figma.app/Contents/Info.plist", FakeBrew.plist("1.0"))
        try brew.put(
            "../Applications/Firefox.app/Contents/Info.plist",
            FakeBrew.plist("139.0").replacingOccurrences(of: "com.figma.Desktop", with: "org.firefox"))
        let two = ["updates", "install", "Firefox", "Figma"], mixed = try brew.plan(two)
        #expect((mixed.plan["refused"] as? [[String: String]])?.map { $0["id"] } == ["firefox"])
        let half = try brew.apply(two, mixed.id)
        #expect(half.status == 0 && half.ids("done") == ["figma"] && !brew.changes.contains("upgrade --cask firefox"), "\(half.err)")
        try FileManager.default.removeItem(at: fx.home.appendingPathComponent("Applications/Firefox.app"))
        // The list still works as it did, with and without its name.
        for list in [["updates", "--json"], ["updates", "list", "--json"]] {
            #expect(((try brew.run(list).json as? [String: Any])?["upToDate"] as? [Any])?.count == 1)
        }
        // Nothing is left to do, and that is fine.
        #expect(try brew.run(["updates", "install", "--all", "--json"]).status == 0)
    }
}
