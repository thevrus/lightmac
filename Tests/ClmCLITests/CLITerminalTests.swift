import Foundation
import Testing

/// What a person at a terminal gets: a short table, one question before a clean, and a word on what could not be read.
@Suite struct CLITerminalTests {
    /// Runs `clm` on a pseudo-terminal and types `answer` once the question is on the screen.
    /// `before` is typed while the scan still runs; `meanwhile` happens while the question waits.
    private func answer(
        _ fx: CLIFixture, _ answer: String?, _ args: [String] = ["clean"], before: String? = nil, meanwhile: () throws -> Void = {}
    ) throws -> CLIRun {
        let keys = Pipe()
        let started = try fx.start(args, terminal: true, keys: keys)
        if let before { try keys.fileHandleForWriting.write(contentsOf: Data(before.utf8)) }
        let end = Date().addingTimeInterval(60)
        while Date() < end, started.process.isRunning {
            if (try? String(contentsOf: started.out, encoding: .utf8))?.contains("[y/N]") == true { break }
            Thread.sleep(forTimeInterval: 0.02)
        }
        // The question is printed right before what was typed too early is thrown away.
        Thread.sleep(forTimeInterval: 0.3)
        try meanwhile()
        if let answer { try? keys.fileHandleForWriting.write(contentsOf: Data(answer.utf8)) }
        // `script` can send end of input ahead of what was typed just before its input closed, so the keyboard stays open until `clm` is done.
        if answer == nil { try? keys.fileHandleForWriting.close() }
        defer { try? keys.fileHandleForWriting.close() }
        return started.finish()
    }

    @Test func aYesMovesWhatWasListedAndUndoBringsItBack() throws {
        for yes in ["y\n", "YES\n"] {
            let fx = try CLIFixture()
            defer { fx.remove() }
            let r = try answer(fx, yes)
            #expect(r.status == 0, "\(r.out)")
            #expect(r.out.contains("to the Trash? [y/N]") && r.out.contains("Moved "))
            #expect(!fx.exists(fx.junk))
            let id = try #require(r.out.split(separator: "clm undo ").last?.split(whereSeparator: \.isWhitespace).first)
            #expect(try fx.run(["undo", String(id)]).status == 0)
            #expect(fx.exists(fx.junk))
        }
    }

    @Test func anythingButAYesMovesNothing() throws {
        for no in ["\n", "n\n", "yep\n", "\u{4}", nil] as [String?] {
            let fx = try CLIFixture()
            defer { fx.remove() }
            let r = try answer(fx, no)
            #expect(r.status == 0 && r.out.contains("Nothing moved."), "\(r.out)")
            #expect(fx.exists(fx.junk))
        }
    }

    @Test func controlCMovesNothing() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        // The terminal turns the key into an interrupt; a "y" after it finds nobody.
        let r = try answer(fx, "\u{3}y\n")
        #expect(!r.out.contains("Moved ") && !r.out.contains("Checking each item"), "\(r.out)")
        #expect(fx.exists(fx.junk))
    }

    @Test func aHalfTerminalACIJobAndAnAgentAreNotAsked() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let into = fx.home.appendingPathComponent("piped-out").path
        for redirect in ["< /dev/null", "> '\(into)'", "| cat"] {
            let r = try fx.start(["clean"], terminal: true, redirect: redirect).finish()
            let text = r.out + ((try? String(contentsOfFile: into, encoding: .utf8)) ?? "")
            #expect(text.contains("--approved") && !text.contains("[y/N]"), "\(redirect): \(text)")
        }
        for name in CLIFixture.machines {
            let shown = try fx.run(["clean"], env: [name: "1"], terminal: true).out
            #expect(shown.contains("--approved") && !shown.contains("[y/N]"), "\(name): \(shown)")
            #expect(try fx.run(["clean", "--yes"], env: [name: "1"], terminal: true).out.contains("--yes needs the plan"))
        }
        #expect(fx.exists(fx.junk))
    }

    @Test func aYesTypedBeforeTheQuestionDoesNotCount() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let r = try answer(fx, "n\n", before: "y\n")
        #expect(r.out.contains("Nothing moved."), "\(r.out)")
        #expect(fx.exists(fx.junk))
    }

    @Test func aYesDoesNotCoverWhatIsNewOrChangedSinceTheList() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let changed = try fx.addLogs("Changed")
        var late: URL?
        let r = try answer(fx, "y\n") {
            try Data(count: 4 << 20).write(to: changed.appendingPathComponent("a.log"))
            late = try fx.addLogs("Late")
        }
        #expect(r.status == 1, "\(r.out)")
        #expect(!fx.exists(fx.junk))
        #expect(fx.exists(changed.appendingPathComponent("a.log")))
        #expect(fx.exists(try #require(late).appendingPathComponent("a.log")))
    }

    @Test func aDryRunAndAPipeAreNeverAsked() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        #expect(try !fx.run(["clean", "--dry-run"], terminal: true).out.contains("[y/N]"))
        let piped = try fx.run(["clean"], stdin: "y\n")
        #expect(piped.failedCleanly(2, "refused") && !piped.out.contains("[y/N]"))
        #expect(fx.exists(fx.junk))
    }

    @Test func theScanIsATableWhoseTotalIsWhatCleanAsksAbout() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        try fx.addLogs("App")
        // For the user to decide: it counts in the size, not in what a clean takes.
        try fx.write(".paseo/models/b.gguf", bytes: 101_000_000)

        let out = try fx.run(["scan"], terminal: true).out
        let rows = out.split(whereSeparator: \.isNewline).map { String($0) }
        #expect(rows.first?.contains("CATEGORY") == true && rows.first?.contains("CLEAN TAKES") == true, "\(out)")
        #expect(rows.first { $0.hasPrefix("AI tools and models") }?.trimmingCharacters(in: .whitespaces).hasSuffix("–") == true, "\(out)")
        let plan = try #require(try fx.plan(["clean"]).json["totalBytes"] as? Int64)
        let size = ByteCountFormatter.string(fromByteCount: plan, countStyle: .file)
        #expect(rows.first { $0.hasPrefix("Total") }?.trimmingCharacters(in: .whitespaces).hasSuffix(size) == true, "\(size) in \(out)")
        #expect(out.contains("`clm clean` moves \(size) to the Trash"))
        #expect(!out.contains("b.gguf"))
        #expect(try fx.run(["scan", "--items"], terminal: true).out.contains("b.gguf"))
    }

    @Test func aFolderMacOSKeepsClosedIsSaid() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        func said() throws -> [Bool?] {
            try [["scan", "--json"], ["clean", "--dry-run", "--json"]].map {
                (try fx.run($0).json as? [String: Any])?["fullDiskAccess"] as? Bool
            }
        }
        #expect(try said() == [nil, nil])
        let safari = fx.home.appendingPathComponent("Library/Safari")
        try FileManager.default.createDirectory(at: safari, withIntermediateDirectories: true)
        #expect(try said() == [nil, nil])
        #expect(try !fx.run(["scan"], terminal: true).out.contains("Full Disk Access"))
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: safari.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: safari.path) }
        #expect(try said() == [false, false])
        for args in [["scan"], ["scan", "--items"], ["clean", "--dry-run"]] {
            #expect(try fx.run(args, terminal: true).out.contains("Full Disk Access"), "\(args)")
        }
    }
}
