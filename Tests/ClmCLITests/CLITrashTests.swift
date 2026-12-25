import Foundation
import Testing

@testable import CleanKit

/// `clm trash`, what an agent runs in place of `rm`, and `clm guard`, the hook that sends it there. Every path is in the
/// test's own home (`CLIFixture`): its Trash is a folder there.
@Suite struct CLITrashTests {
    @discardableResult private func file(_ fx: CLIFixture, _ relative: String, bytes: Int = 1 << 10) throws -> URL {
        let url = fx.home.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(count: bytes).write(to: url)
        return url
    }

    private func result(_ r: CLIRun) throws -> [String: Any] { try #require(r.json as? [String: Any], "\(r.out) \(r.err)") }

    private func reasons(_ r: CLIRun) throws -> [String] {
        (try result(r)["failed"] as? [[String: Any]] ?? []).compactMap { $0["reason"] as? String }
    }

    @Test func aNamedFileGoesToTheTrashAndUndoPutsItBack() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let old = try file(fx, "Developer/app/src/old.swift")
        let r = try fx.run(["trash", old.path, "--json"])
        #expect(r.status == 0 && r.err.isEmpty, "\(r.err)")
        let out = try result(r)
        let id = try #require(out["id"] as? String)
        #expect(out["count"] as? Int == 1 && out["undo"] as? String == "clm undo \(id)" && out["note"] == nil)
        #expect(!fx.exists(old))
        let landed = try #require((out["moved"] as? [[String: Any]])?.first?["trashed"] as? String)
        #expect(landed.hasPrefix(fx.home.path + "/.Trash/") && FileManager.default.fileExists(atPath: landed))
        let back = try fx.run(["undo", id, "--json"])
        #expect(back.status == 0, "\(back.err)")
        #expect(fx.exists(old))
    }

    @Test func aFolderGoesWholeWithTheFlagsRmTakes() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let inner = try file(fx, "Developer/app/dist/js/a.js")
        try file(fx, "Developer/app/dist/b.css")
        let dist = fx.home.appendingPathComponent("Developer/app/dist")
        let r = try fx.run(["trash", "-rf", dist.path + "/", "--json"])
        #expect(r.status == 0, "\(r.err)")
        #expect(!fx.exists(dist))
        let id = try #require(try result(r)["id"] as? String)
        #expect(try fx.run(["undo", id, "--json"]).status == 0)
        #expect(fx.exists(inner))
    }

    @Test func whatLightMacNeverCleansStaysAndTheAgentIsToldToLeaveIt() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let letter = try file(fx, "Documents/letter.txt")
        let key = try file(fx, ".ssh/id_ed25519")
        let top = try file(fx, "notes.txt")
        for kept in [letter, key, top] {
            let r = try fx.run(["trash", "-f", kept.path, "--json"])
            #expect(r.failedCleanly(2, "refused"), "\(kept.path): \(r.status) \(r.err)")
            let out = try result(r)
            #expect(out["id"] == nil && out["count"] as? Int == 0)
            #expect((out["note"] as? String)?.contains("do not remove them another way") == true)
            #expect(fx.exists(kept))
        }
        #expect(try reasons(fx.run(["trash", letter.path, "--json"])).first?.contains("Documents") == true)
    }

    @Test func aPathOutsideTheHomeStays() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent("clm-trash-outside-\(UUID().uuidString).txt")
        try Data(count: 8).write(to: outside)
        defer { try? FileManager.default.removeItem(at: outside) }
        let r = try fx.run(["trash", outside.path, "--json"])
        #expect(r.failedCleanly(2, "refused"))
        #expect(try reasons(r) == ["outside your home folder"])
        #expect(fx.exists(outside))
        // A link in the home that leads out is judged where it leads.
        let link = fx.home.appendingPathComponent("Developer/out")
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: FileManager.default.temporaryDirectory)
        let through = try fx.run(["trash", link.path + "/" + outside.lastPathComponent, "--json"])
        #expect(through.failedCleanly(2, "refused"))
        #expect(fx.exists(outside))
    }

    @Test func aMissingPathIsAnErrorUnlessForced() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let gone = fx.home.appendingPathComponent("Developer/app/gone.txt").path
        let r = try fx.run(["trash", gone, "--json"])
        #expect(r.failedCleanly(2, "refused"))
        #expect(try reasons(r) == ["no such file or folder"])
        let forced = try fx.run(["trash", "-f", gone, "--json"])
        #expect(forced.status == 0 && forced.err.isEmpty)
        #expect(try result(forced)["count"] as? Int == 0 && result(forced)["id"] == nil)
    }

    @Test func whenOnlySomeMoveItSaysSoAndTheRestCanStillBeUndone() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let old = try file(fx, "Developer/app/old.txt")
        let letter = try file(fx, "Documents/letter.txt")
        let r = try fx.run(["trash", old.path, letter.path, "--json"])
        #expect(r.failedCleanly(1, "error"), "\(r.status) \(r.err)")
        #expect(r.paths("moved") == [old.path] && r.paths("failed") == [letter.path])
        #expect(!fx.exists(old) && fx.exists(letter))
        let id = try #require(try result(r)["id"] as? String)
        #expect(try fx.run(["undo", id, "--json"]).status == 0)
        #expect(fx.exists(old))
    }

    @Test func theFolderYouAreInIsNeverNamedByADot() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        try file(fx, "Developer/app/old.txt")
        let through = fx.home.path + "/Developer/app/../app/old.txt"
        for dots in [".", "..", "./", "Developer/..", through] {
            let r = try fx.run(["trash", "-rf", dots, "--json"])
            #expect(r.failedCleanly(2, "refused"), "\(dots): \(r.status) \(r.out)")
        }
        #expect(fx.exists(fx.junk))
    }

    @Test func anAppsWholeDataAndLightMacsOwnFolderStay() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let old = try file(fx, "Developer/app/old.txt")
        let made = try fx.run(["trash", old.path, "--json"])
        let id = try #require(try result(made)["id"] as? String)
        let support = "Library/Application Support/"
        try file(fx, support + "1Password/data.sqlite")
        try file(fx, "Library/Containers/com.example.notes/Data/Documents/a.txt")
        try file(fx, "Library/Group Containers/group.example/shared.db")
        let journal = Paths.supportFolder(in: fx.home.path)
        let apps = [
            support + "1Password", "Library/Containers/com.example.notes", "Library/Containers/com.example.notes/Data",
            "Library/Containers/com.example.notes/Data/Documents", "Library/Group Containers/group.example",
            "library/application support/1password",
        ]
        let kept = apps.map { fx.home.path + "/" + $0 } + [journal, journal + "/journal", journal + "/journal/\(id).jsonl"]
        for path in kept {
            let r = try fx.run(["trash", "-rf", path, "--json"])
            #expect(r.failedCleanly(2, "refused"), "\(path): \(r.status) \(r.out)")
            #expect(FileManager.default.fileExists(atPath: path), "\(path) moved")
        }
        // What is inside an app's folder may still go, and the journal still puts the first file back.
        let inside = try file(fx, support + "1Password/Cache/blob")
        #expect(try fx.run(["trash", inside.path, "--json"]).status == 0)
        #expect(try fx.run(["undo", id, "--json"]).status == 0)
        #expect(fx.exists(old))
    }

    @Test func theHookStopsRmAndNamesTrash() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        // The test's home lies in a temporary folder, where a named path may be deleted: paths from xargs are named nowhere.
        let call = #"{"tool_name":"Bash","cwd":"/Users/x/proj","tool_input":{"command":"ls | xargs rm -rf"}}"#
        let r = try fx.run(["guard", "--agent", "claude"], stdin: call)
        #expect(r.status == 0 && r.err.isEmpty, "\(r.err)")
        let out = try #require(try result(r)["hookSpecificOutput"] as? [String: Any])
        #expect(out["permissionDecision"] as? String == "deny")
        #expect((out["permissionDecisionReason"] as? String)?.contains(" trash`") == true)
        let fine = try fx.run(["guard", "--agent", "claude"], stdin: #"{"tool_name":"Bash","tool_input":{"command":"ls"}}"#)
        #expect(fine.status == 0 && fine.out.isEmpty && fine.err.isEmpty)
        let cursor = try fx.run(["guard", "--agent", "cursor"], stdin: #"{"command":"ls","cwd":"/x"}"#)
        #expect(cursor.status == 0 && cursor.out.isEmpty && cursor.err.isEmpty)
        // It only read: nothing in the home moved.
        #expect(fx.exists(fx.junk))
        let setup = try fx.run(["guard", "--agent", "codex", "--setup"])
        #expect(setup.status == 0 && setup.out.contains("~/.codex/hooks.json") && setup.out.contains("guard --agent codex"))
    }
}
