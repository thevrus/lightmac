import Foundation
import Testing

@testable import CleanKit

/// Attacks on `clm clean --yes` and `undo`, each on a home of its own under the temp folder (`CLIFixture.checkHome`).
@Suite struct CLISafetyTests {
    let files = FileManager.default

    /// A folder under the temp folder but outside the fixture's home.
    private func outside() throws -> URL {
        let url = files.temporaryDirectory.appendingPathComponent("clm-outside-\(UUID().uuidString)")
        try files.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Every file under the home's log folders.
    private func logs(_ fx: CLIFixture) -> Set<String> {
        Set((files.enumerator(atPath: fx.home.path + "/Library/Logs")?.allObjects as? [String]) ?? [])
    }

    // MARK: a test run never moves anything in the real home

    @Test(arguments: ["", "some/folder"]) func aHomeThatNamesNoFolderStopsEveryCommand(_ value: String) throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let r = try fx.run(["completion", "zsh"], env: ["CLM_HOME": value])
        #expect(r.failedCleanly(1, "error"))
        #expect(r.err.contains("CLM_HOME"))
        #expect(r.out.isEmpty)
    }

    @Test func aTestVariableWithTheRealHomeRefusesToMove() throws {
        let account = try outside()
        defer { try? files.removeItem(at: account) }
        let inside = account.appendingPathComponent("test-home"), link = account.appendingPathComponent("link")
        try files.createDirectory(at: inside, withIntermediateDirectories: true)
        try files.createSymbolicLink(at: link, withDestinationURL: account)
        func problem(_ name: String?, _ home: String, account known: String?) -> String? {
            Paths.moveProblem(env: name.map { [$0: "1"] } ?? ["HOME": home], home: home, account: known)
        }
        for name in ["CLM_HOME", "CLM_ISOLATED", "CLM_NO_INDEX"] {
            for home in [account.path, account.path + "/", link.path, account.path.uppercased(), account.deletingLastPathComponent().path] {
                #expect(problem(name, home, account: account.path) != nil, "\(name) \(home)")
            }
            #expect(problem(name, inside.path, account: account.path) == nil)
            #expect(problem(name, inside.path, account: nil) != nil)
        }
        // The app and a plain `clm` set none of them.
        #expect(problem(nil, account.path, account: account.path) == nil)
        #expect(problem(nil, account.path, account: nil) == nil)
        #expect(Paths.accountHome?.hasPrefix("/") == true)
    }

    @Test func cleanAndUndoRefuseWhenTheTestHomeIsTheRealOne() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        // Says this test's own folder is the real home. It adds to the account's real one, never replaces it.
        let real = ["CLM_TEST_REAL_HOME": fx.home.path]
        let id = try fx.approve()
        let r = try fx.run(["clean", "--yes", "--approved", id], env: real)
        #expect(r.failedCleanly(2, "refused"))
        #expect(r.err.contains("real one"))
        #expect(fx.exists(fx.junk))
        let done = try fx.clean(id)
        #expect(done.status == 0)
        let removal = try #require((done.json as? [String: Any])?["id"] as? String)
        #expect(try fx.run(["undo", removal], env: real).failedCleanly(2, "refused"))
        #expect(!fx.exists(fx.junk))
        #expect(try fx.run(["undo", removal]).status == 0)
    }

    // MARK: rules

    @Test(arguments: ["missing", "empty", "broken"]) func withoutItsRulesNothingLooksClean(_ kind: String) throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let id = try fx.approve(), rules = fx.home.appendingPathComponent("rules")
        if kind != "missing" { try files.createDirectory(at: rules, withIntermediateDirectories: true) }
        if kind == "broken" { try Data("[[rule]\nid =".utf8).write(to: rules.appendingPathComponent("a.toml")) }
        for args in [
            ["scan"], ["clean"], ["clean", "--dry-run"], ["clean", "--yes", "--approved", id], ["ask", "what can I delete?"],
        ] {
            let r = try fx.run(args, env: ["CLM_RULES": rules.path])
            #expect(r.failedCleanly(1, "error"), "clm \(args.joined(separator: " ")) exited \(r.status)")
            #expect(r.err.contains("rules are missing or damaged"))
            #expect(r.out.isEmpty)
        }
        #expect(fx.exists(fx.junk))
    }

    // MARK: what a person sees

    @Test func theTerminalSaysHowMuchIsNotListed() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        try fx.addLogs("Small", megabytes: 2)
        let some = try fx.run(["clean", "--dry-run", "--min-mb", "3"], terminal: true).out
        #expect(some.contains("and 1 smaller item, 2.1 MB, not listed"))
        #expect(some.contains("To move these 2 items, with the 1 smaller item, 2.1 MB, not listed above: clm clean --yes --approved"))
        let all = try fx.run(["clean", "--dry-run", "--min-mb", "0"], terminal: true).out
        #expect(all.contains("To move only what is listed here: clm clean --yes --approved"))
    }

    // MARK: attacks on an approved plan

    @Test func aPlanFileEditedToAddAnItemOrFullOfRubbishIsRefused() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let late = try fx.addLogs("Late"), id = try fx.approve()
        let text = try String(contentsOf: fx.plans, encoding: .utf8)
        try Data(text.replacingOccurrences(of: "_logs", with: "_cacache").utf8).write(to: fx.plans)
        #expect(try fx.clean(id).failedCleanly(2, "refused"))
        for rubbish in ["", "{}", "{\"plans\":[\"x\"]}", "not json"] {
            try Data(rubbish.utf8).write(to: fx.plans)
            #expect(try fx.clean(id).failedCleanly(2, "refused"))
        }
        for id in ["", "../ignore", "*"] { #expect(try fx.clean(id).failedCleanly(2, "refused")) }
        #expect(fx.exists(fx.junk) && fx.exists(late))
        // A new plan starts the file again.
        #expect(try fx.clean(fx.approve()).status == 0)
    }

    @Test func plansMadeAtOnceAllKeepTheirIds() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let runs = try (0..<8).map { _ in try fx.start(["clean", "--dry-run", "--json"]) }.map { $0.finish() }
        let ids = Set(runs.compactMap { ($0.json as? [String: Any])?["planId"] as? String })
        #expect(ids.count == 8)
        // All were saved: two used at once move the item once, and the other run says it did not.
        let pair = try ids.prefix(2).map { try fx.start(["clean", "--yes", "--approved", $0, "--json"]) }.map { $0.finish() }
        #expect(pair.map(\.status).sorted() == [0, 1], "\(pair.map(\.err))")
        #expect(pair.flatMap { $0.paths("moved") }.count == 1)
        for id in ids.dropFirst(2) { #expect(try fx.clean(id).failedCleanly(1, "error"), "its plan was not saved") }
    }

    @Test func oneIdWorksForOneOfTwoRunsAtOnce() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        for _ in 0..<5 {
            let id = try fx.approve()
            let runs = try (0..<2).map { _ in try fx.start(["clean", "--yes", "--approved", id, "--json"]) }.map { $0.finish() }
            #expect(runs.map(\.status).sorted() == [0, 2], "\(runs.map(\.err))")
            let winner = try #require(runs.first { $0.status == 0 }?.json as? [String: Any])
            #expect(try fx.run(["undo", #require(winner["id"] as? String)]).status == 0)
            #expect(fx.exists(fx.junk))
        }
    }

    @Test(arguments: ["folder", "parent", "parent in the home"]) func anApprovedFolderSwappedForALinkStays(_ what: String) throws {
        let fx = try CLIFixture(), away = try outside()
        defer {
            fx.remove()
            try? files.removeItem(at: away)
        }
        let app = try fx.addLogs("App"), id = try fx.approve()
        let swapped = what == "folder" ? app : app.deletingLastPathComponent()
        let target = (what == "parent in the home" ? fx.home : away).appendingPathComponent("moved-away")
        try files.moveItem(at: swapped, to: target)
        try files.createSymbolicLink(at: swapped, withDestinationURL: target)
        let r = try fx.clean(id)
        #expect(r.failedCleanly(1, "error"))
        #expect(r.paths("failed") == [app.path])
        #expect(fx.exists(target.appendingPathComponent(what == "folder" ? "a.log" : "App/a.log")))
        #expect(try files.destinationOfSymbolicLink(atPath: swapped.path) == target.path)
    }

    @Test(arguments: ["file", "empty folder", "link"]) func aNewChildInAnApprovedFolderKeepsItThere(_ kind: String) throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let app = try fx.addLogs("App"), id = try fx.approve()
        let before = try files.attributesOfItem(atPath: app.path)[.modificationDate] as Any
        let child = app.appendingPathComponent("new")
        switch kind {
        case "file": try Data().write(to: child)
        case "link": try files.createSymbolicLink(at: child, withDestinationURL: fx.home)
        default: try files.createDirectory(at: child, withIntermediateDirectories: false)
        }
        // As quiet as it can be: no bytes, and every date as old as before.
        if kind != "link" {
            try files.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000_000)], ofItemAtPath: child.path)
        }
        try files.setAttributes([.modificationDate: before], ofItemAtPath: app.path)
        let r = try fx.clean(id)
        #expect(r.failedCleanly(1, "error"))
        #expect(r.paths("failed") == [app.path])
        #expect(fx.exists(app))
    }

    @Test func picksOfReviewHotAndProtectedItems() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        var items = ["review": ".claude/projects/one", "hot": ".npm/_cacache"]
            .mapValues { fx.home.appendingPathComponent($0) }
        for url in items.values {
            try files.createDirectory(at: url, withIntermediateDirectories: true)
            try Data(count: 2 << 20).write(to: url.appendingPathComponent("data"))
        }
        let kept = fx.home.appendingPathComponent(".codex/state.sqlite")
        try files.createDirectory(at: kept.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(count: 2 << 20).write(to: kept)
        items["protected"] = kept
        let found = try #require((try fx.run(["scan"]).json as? [String: Any])?["items"] as? [[String: Any]])
        for (tier, url) in items { #expect(found.first { $0["path"] as? String == url.path }?["tier"] as? String == tier) }

        // Not picked: all stay.
        #expect(try fx.clean(fx.approve(["--plan", "deep"]), ["--plan", "deep"]).status == 0)
        #expect(items.values.allSatisfy(fx.exists))

        let picks = items.values.flatMap { ["--pick", $0.path] }
        let shown = try fx.run(["clean", "--dry-run"] + picks)
        let review = try #require(items["review"]), hot = try #require(items["hot"])
        #expect(Set(shown.paths("items")) == [review.path, hot.path])
        #expect(shown.paths("refused").contains(kept.path))
        let r = try fx.clean(#require((shown.json as? [String: Any])?["planId"] as? String))
        #expect(r.status == 0)
        #expect(Set(r.paths("moved")) == [review.path, hot.path])
        #expect(fx.exists(kept) && !fx.exists(review) && !fx.exists(hot))
    }

    /// The process is killed for real, as soon as the id is spent or as soon as something moved.
    @Test(arguments: ["spent", "moving"]) func aCrashAfterTheIdIsSpentCanBeUndone(_ when: String) throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        for i in 0..<40 { try fx.addLogs("App\(i)", megabytes: 1) }
        let before = logs(fx), id = try fx.approve()
        let journal = fx.plans.deletingLastPathComponent().appendingPathComponent("journal")
        func records() -> [String] { ((try? files.contentsOfDirectory(atPath: journal.path)) ?? []).filter { $0.hasSuffix(".jsonl") } }
        func reached() -> Bool {
            if when == "spent" { return (try? String(contentsOf: fx.plans, encoding: .utf8)) == "{\"plans\":[]}" }
            return records().contains {
                (try? String(contentsOf: journal.appendingPathComponent($0), encoding: .utf8))?.contains("\"t\":\"moved\"") == true
            }
        }
        let run = try fx.start(["clean", "--yes", "--approved", id, "--json"])
        while run.process.isRunning, !reached() { usleep(200) }
        kill(run.process.processIdentifier, SIGKILL)
        #expect(run.finish().status == SIGKILL, "it ended before it could be killed")
        if when == "moving" { #expect(logs(fx) != before || !fx.exists(fx.junk)) }

        #expect(try fx.clean(id).failedCleanly(2, "refused"))
        for record in records() { #expect(try fx.run(["undo", String(record.dropLast(6))]).status == 0) }
        #expect(logs(fx) == before)
        #expect(fx.exists(fx.junk))
        #expect(try fx.clean(fx.approve()).status == 0)
    }
}
