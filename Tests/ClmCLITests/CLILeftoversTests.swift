import CryptoKit
import Foundation
import Testing

@testable import CleanKit

/// `clm leftovers clean`: the same two steps as `clm clean`, on fixture homes only. Plan, then the yes with that plan's id; every item checked again before it moves.
extension CLIFixture {
    /// Shows the plan and returns its id and JSON, as an agent does before it asks the user.
    func plan(_ args: [String]) throws -> (id: String, json: [String: Any]) {
        let r = try run(args + ["--dry-run", "--json"])
        let json = try #require(r.json as? [String: Any], "\(args): \(r.err)")
        return (try #require(json["planId"] as? String, "\(args): \(r.out) \(r.err)"), json)
    }

    func yes(_ args: [String], _ id: String) throws -> CLIRun { try run(args + ["--yes", "--approved", id, "--json"]) }

    func path(_ rel: String) -> String { home.appendingPathComponent(rel).path }

    /// A file with some bytes, its folders made.
    @discardableResult func write(_ rel: String, bytes: Int = 4096) throws -> String {
        let url = home.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = Data(count: bytes)
        data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, bytes) }
        try data.write(to: url)
        return url.path
    }

    func exists(_ path: String) -> Bool { Paths.exists(path) }

    /// Rewrites the newest saved plan and returns the id its new text has: what someone who can write the file could make.
    func rewritePlan(_ edit: (inout [String: Any]) -> Void) throws -> String {
        let file = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: plans)) as? [String: [String]])
        let newest = try #require(file["plans"]?.last)
        var plan = try #require(try JSONSerialization.jsonObject(with: Data(newest.utf8)) as? [String: Any])
        edit(&plan)
        let text = String(decoding: try JSONSerialization.data(withJSONObject: plan), as: UTF8.self)
        try JSONSerialization.data(withJSONObject: ["plans": [text]]).write(to: plans)
        return SHA256.hash(data: Data(text.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }
}

private func paths(_ json: [String: Any], _ key: String) -> [String] {
    (json[key] as? [[String: Any]] ?? []).compactMap { ($0["path"] ?? $0["original"]) as? String }
}

private func refused(_ r: CLIRun, _ words: String) -> Bool {
    r.failedCleanly(2, "refused") && ((r.errJSON?["error"] as? [String: Any])?["message"] as? String ?? "").contains(words)
}

@Suite struct CLILeftoversCleanTests {
    /// What an app no longer here left, two of them; and a container with documents, which stays.
    @discardableResult private func gone(_ fx: CLIFixture) throws -> (caches: String, prefs: String, container: String) {
        try fx.write("Library/Caches/com.clmtest.gone/a")
        try fx.write("Library/Preferences/com.clmtest.gone.plist")
        try fx.write("Library/Containers/com.clmtest.gone/Data/Documents/r.txt")
        return (
            fx.path("Library/Caches/com.clmtest.gone"), fx.path("Library/Preferences/com.clmtest.gone.plist"),
            fx.path("Library/Containers/com.clmtest.gone")
        )
    }

    /// The plan is what the app selects by itself: a folder only apps make. A name alone is no strong proof.
    @Test func whatTheAppSelectsGoesAfterTheYesAndUndoPutsItBack() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let g = try gone(fx)
        try fx.write("Library/Saved Application State/com.clmtest.gone.savedState/a")
        let state = fx.path("Library/Saved Application State/com.clmtest.gone.savedState")
        let args = ["leftovers", "clean"]
        let (id, plan) = try fx.plan(args)
        #expect(paths(plan, "items") == [state])
        #expect(plan["apply"] as? String == "clm leftovers clean --yes --approved \(id)")
        #expect(refused(try fx.run(args + ["--json"]), "Nothing moved"))
        #expect(refused(try fx.run(args + ["--yes", "--json"]), "--yes needs the plan"))
        #expect(fx.exists(state), "a plan moves nothing")

        #expect(refused(try fx.yes(args + ["--all"], id), "not what this command names"))
        let done = try fx.yes(args, id)
        #expect(done.status == 0, "\(done.err)")
        #expect(!fx.exists(state) && fx.exists(g.caches) && fx.exists(g.prefs) && fx.exists(g.container))
        #expect(refused(try fx.yes(args, id), "No saved plan has the id"), "an id works once")
        let record = try #require((done.json as? [String: Any])?["id"] as? String)
        #expect(try fx.run(["undo", record, "--json"]).status == 0)
        #expect(fx.exists(state))
    }

    /// One deleted app, or all of them: never what is held, and never another app's.
    @Test func anAppOrAllTakesWhatNothingHolds() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let g = try gone(fx)
        try fx.write("Library/Caches/org.othertest.away/a")
        let other = fx.path("Library/Caches/org.othertest.away")
        let one = ["leftovers", "clean", "--app", "com.clmtest.gone"]
        let (id, plan) = try fx.plan(one)
        #expect(Set(paths(plan, "items")) == [g.caches, g.prefs] && paths(plan, "refused") == [g.container])
        let done = try fx.yes(one, id)
        #expect(done.status == 0, "\(done.err)")
        #expect(!fx.exists(g.caches) && !fx.exists(g.prefs) && fx.exists(g.container) && fx.exists(other))

        try gone(fx)
        let (_, all) = try fx.plan(["leftovers", "clean", "--all"])
        #expect(Set(paths(all, "items")) == [g.caches, g.prefs, other] && paths(all, "refused") == [g.container])
        let unknown = try fx.run(["leftovers", "clean", "--app", "Nobody", "--dry-run", "--json"])
        #expect(unknown.failedCleanly(1, "error"), "\(unknown.err)")
    }

    @Test func nothingLeftBehindIsNothingToApprove() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let none = try fx.run(["leftovers", "clean", "--json"])
        let empty = try #require(none.json as? [String: Any])
        #expect(none.status == 0 && empty["planId"] == nil && paths(empty, "items").isEmpty, "\(none.err)")
    }

    /// Bare `clm leftovers` lists, as it did before `clean` came.
    @Test func leftoversAloneStillLists() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let g = try gone(fx)
        let r = try fx.run(["leftovers", "--json"])
        #expect(r.status == 0 && (r.json as? [String: Any])?["groups"] != nil, "\(r.err)")
        #expect(fx.exists(g.caches))
    }

    @Test func aRowThatStaysIsRefusedAChangedOneFailsAndANewOneStays() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let g = try gone(fx)
        #expect(refused(try fx.run(["leftovers", "clean", "--pick", g.container, "--dry-run", "--json"]), "holds documents"))
        // A plan file edited to hold it gets an id; the yes still leaves it.
        _ = try fx.plan(["leftovers", "clean", "--pick", g.prefs])
        let forged = try fx.rewritePlan { plan in
            plan["pick"] = [g.container]
            var items = plan["items"] as? [[String: Any]] ?? []
            items[0]["path"] = g.container
            plan["items"] = items
        }
        let r0 = try fx.yes(["leftovers", "clean", "--pick", g.container], forged)
        #expect(r0.failedCleanly(1, "error"), "\(r0.err)")
        let forgedResult = try #require(r0.json as? [String: Any])
        #expect(paths(forgedResult, "failed").contains(g.container) && !paths(forgedResult, "moved").contains(g.container))
        #expect(fx.exists(g.container))
        try gone(fx)
        let args = ["leftovers", "clean", "--pick", g.caches, "--pick", g.prefs]
        let (id, _) = try fx.plan(args)
        try fx.write("Library/Caches/com.clmtest.gone/b", bytes: 1 << 20)
        let late = try fx.write("Library/Caches/com.clmtest.other/a")
        let r = try fx.yes(args, id)
        #expect(r.failedCleanly(1, "error"), "\(r.err)")
        let result = try #require(r.json as? [String: Any])
        #expect(paths(result, "failed") == [g.caches] && paths(result, "moved") == [g.prefs])
        #expect(fx.exists(g.caches) && fx.exists(late) && fx.exists(g.container))
    }

    @Test func idsOfAnotherKindAndOldOnesAreRefused() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let g = try gone(fx)
        let args = ["leftovers", "clean", "--pick", g.caches]
        #expect(refused(try fx.yes(args, try fx.approve()), "This plan was made by `clm clean`"))
        let (id, _) = try fx.plan(args)
        #expect(refused(try fx.clean(id), "This plan was made by `clm leftovers clean`"))
        let old = try fx.rewritePlan { $0["created"] = Date().addingTimeInterval(-7200).timeIntervalSinceReferenceDate }
        #expect(refused(try fx.yes(args, id), "No saved plan has the id"))
        #expect(refused(try fx.yes(args, old), "more than an hour old"))
        #expect(fx.exists(g.caches))
    }
}
