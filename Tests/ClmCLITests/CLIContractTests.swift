import Foundation
import Testing

@testable import CleanKit

/// Runs the built `clm` binary against a fixture home (never the real one) and checks the contract agents rely on:
/// exit codes, JSON shape and key order, completion output, and that the skill file names only real commands.
final class CLIAnchor {}

struct CLIRun {
    var status: Int32
    var out: String
    var err: String
    var json: Any? { try? JSONSerialization.jsonObject(with: Data(out.utf8)) }
    /// Paths in one of the result's lists: `moved`, `failed`, `skipped`, `items` or `refused`.
    func paths(_ key: String) -> [String] {
        ((json as? [String: Any])?[key] as? [[String: Any]] ?? []).compactMap { ($0["path"] ?? $0["original"]) as? String }
    }
    /// The whole of stderr is one error object with this exit code.
    func failedCleanly(_ code: Int32, _ kind: String) -> Bool {
        let body = errJSON?["error"] as? [String: Any]
        return status == code && body?["exitCode"] as? Int == Int(code) && body?["kind"] as? String == kind
    }
    var errJSON: [String: Any]? { (try? JSONSerialization.jsonObject(with: Data(err.utf8))) as? [String: Any] }
}

struct CLIFixture {
    let home: URL
    let junk: URL

    init() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("clm-cli-\(UUID().uuidString)")
        junk = home.appendingPathComponent(".npm/_logs/debug.log")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try checkHome()
        let logs = home.appendingPathComponent(".npm/_logs")
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        try Data(count: 3 << 20).write(to: junk)
    }

    func remove() { try? FileManager.default.removeItem(at: home) }

    /// A second item the default plan takes, in a folder of its own.
    @discardableResult func addLogs(_ name: String, megabytes: Int = 2) throws -> URL {
        let dir = home.appendingPathComponent("Library/Logs/\(name)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(count: megabytes << 20).write(to: dir.appendingPathComponent("a.log"))
        return dir
    }

    func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    var plans: URL { home.appendingPathComponent("Library/Application Support/clmfm/clean-plans.json") }

    /// Shows the plan and returns its id, as an agent does before it asks the user.
    func approve(_ args: [String] = []) throws -> String {
        let r = try run(["clean", "--dry-run", "--json"] + args)
        return try #require((r.json as? [String: Any])?["planId"] as? String, "\(r.err)")
    }

    func clean(_ id: String, _ args: [String] = []) throws -> CLIRun { try run(["clean", "--yes", "--approved", id, "--json"] + args) }

    /// What tells `clm` that a CI job or a coding agent holds the terminal.
    static let machines = ["CI", "CLAUDECODE", "CODEX_SANDBOX", "CODEX_CI", "CURSOR_AGENT", "GEMINI_CLI"]

    static var repo: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    static func binary() throws -> URL {
        // The test target depends on `clm`, so the build puts a fresh one beside the test bundle. No fallback to
        // `.build/debug/clm`: that copy can be stale and would test old code.
        let beside = Bundle(for: CLIAnchor.self).bundleURL.deletingLastPathComponent().appendingPathComponent("clm")
        guard FileManager.default.isExecutableFile(atPath: beside.path) else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "no `clm` beside the test bundle at \(beside.path)"])
        }
        return beside
    }

    /// Throws unless the home is this test's own folder under the temp folder, and outside the account's real home.
    func checkHome() throws {
        func real(_ p: String) throws -> String { try #require(Paths.real(p), "\(p) does not exist") }
        let here = try real(home.path), temp = try real(FileManager.default.temporaryDirectory.path)
        let account = try real(#require(Paths.accountHome))
        try #require(here.hasPrefix(temp + "/clm-cli-") && !(here + "/").hasPrefix(account + "/"), "not a test home: \(here)")
    }

    /// A started `clm`, and where its output goes.
    struct Started {
        var process: Process, out: URL, err: URL
        func finish() -> CLIRun {
            process.waitUntilExit()
            let outData = (try? Data(contentsOf: out)) ?? Data(), errData = (try? Data(contentsOf: err)) ?? Data()
            return CLIRun(
                status: process.terminationStatus, out: String(decoding: outData, as: UTF8.self),
                err: String(decoding: errData, as: UTF8.self))
        }
    }

    func run(_ args: [String], env extra: [String: String] = [:], terminal: Bool = false, stdin: String? = nil) throws -> CLIRun {
        try start(args, env: extra, terminal: terminal, stdin: stdin).finish()
    }

    /// `terminal` runs it on a pseudo-terminal, to see what a person sees.
    /// `stdin` is what the command reads, for a hook call; without it the command reads nothing.
    /// `keys` is typed while it runs.
    func start(
        _ args: [String], env extra: [String: String] = [:], terminal: Bool = false, stdin: String? = nil, keys: Pipe? = nil,
        redirect: String = ""
    ) throws -> Started {
        // The one gate every run passes: no `clm` starts here with a home that is not this test's own.
        try checkHome()
        try #require(extra["CLM_HOME"] == nil || args.first == "completion", "only a command that reads no home may run without one")
        let p = Process(), clm = try Self.binary()
        p.executableURL = terminal ? URL(fileURLWithPath: "/usr/bin/script") : clm
        // A shell in between can close one end of the terminal and leave the other.
        let command = redirect.isEmpty ? [clm.path] : ["/bin/sh", "-c", "\"$0\" \"$@\" \(redirect)", clm.path]
        p.arguments = terminal ? ["-q", "/dev/null"] + command + args : args
        var env = ProcessInfo.processInfo.environment
        env["HOME"] = home.path
        env["CLM_HOME"] = home.path
        env["CLM_ISOLATED"] = "1"
        env["CLM_NO_INDEX"] = "1"
        // The tests may run inside a CI job or an agent; the `clm` they start is a person's unless a test says otherwise.
        for name in Self.machines { env[name] = nil }
        p.environment = env.merging(extra) { $1 }
        // Files, not pipes: no reader threads to starve the test pool, and a large output cannot stall the child.
        let outURL = home.appendingPathComponent("stdout-\(UUID().uuidString)")
        let errURL = home.appendingPathComponent("stderr-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: outURL.path, contents: nil)
        FileManager.default.createFile(atPath: errURL.path, contents: nil)
        let out = try FileHandle(forWritingTo: outURL), err = try FileHandle(forWritingTo: errURL)
        defer {
            try? out.close()
            try? err.close()
        }
        p.standardOutput = out
        p.standardError = err
        if let keys {
            p.standardInput = keys
        } else if let stdin {
            let inURL = home.appendingPathComponent("stdin-\(UUID().uuidString)")
            try Data(stdin.utf8).write(to: inURL)
            p.standardInput = try FileHandle(forReadingFrom: inURL)
        } else {
            p.standardInput = FileHandle.nullDevice
        }
        try p.run()
        return Started(process: p, out: outURL, err: errURL)
    }
}

/// True when every object's keys appear in ascending order in pretty-printed JSON text.
private func keysAreSorted(_ text: String) -> Bool {
    var last: [Int: String] = [:]
    for line in text.split(separator: "\n") {
        let indent = line.prefix { $0 == " " }.count
        for k in last.keys where k > indent { last[k] = nil }
        let trimmed = line.dropFirst(indent)
        guard trimmed.hasPrefix("\""), let end = trimmed.dropFirst().firstIndex(of: "\""),
            trimmed[trimmed.index(after: end)...].hasPrefix(" :")
        else { continue }
        let key = String(trimmed[trimmed.index(after: trimmed.startIndex)..<end])
        if let prev = last[indent], key < prev { return false }
        last[indent] = key
    }
    return true
}

@Suite struct CLIContractTests {
    @Test func pipedCleanWithoutYesShowsThePlanMovesNothingAndExits2() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let r = try fx.run(["clean"])
        #expect(r.status == 2)
        let plan = try #require(r.json as? [String: Any])
        #expect((plan["items"] as? [Any])?.isEmpty == false)
        #expect(FileManager.default.fileExists(atPath: fx.junk.path))
    }

    @Test func explicitDryRunExits0AndMovesNothing() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let r = try fx.run(["clean", "--dry-run", "--json"])
        #expect(r.status == 0)
        #expect(r.json is [String: Any])
        #expect(FileManager.default.fileExists(atPath: fx.junk.path))
    }

    @Test func yesMovesToTheTrashExits0AndUndoPutsItBack() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let done = try fx.clean(fx.approve())
        #expect(done.status == 0)
        #expect(done.err.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: fx.junk.path))
        let record = try #require(done.json as? [String: Any])
        let id = try #require(record["id"] as? String)
        let back = try fx.run(["undo", id, "--json"])
        #expect(back.status == 0)
        #expect(FileManager.default.fileExists(atPath: fx.junk.path))
    }

    @Test func anItemThatAppearsAfterApprovalDoesNotMove() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let id = try fx.approve()
        let late = try fx.addLogs("Late")
        let r = try fx.clean(id)
        #expect(r.status == 0)
        #expect(fx.exists(late))
        #expect(!fx.exists(fx.junk))
        #expect(r.paths("skipped") == [late.path])
    }

    @Test func pipedYesWithoutAnApprovedPlanIsRefused() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        for args in [["clean", "--yes"], ["clean", "--yes", "--json"], ["clean", "--yes", "--pick", fx.junk.path]] {
            let r = try fx.run(args)
            #expect(r.failedCleanly(2, "refused"))
            #expect(r.err.contains("--approved"))
            #expect(r.out.isEmpty)
        }
        #expect(fx.exists(fx.junk))
        #expect(try fx.run(["clean", "--approved", "x", "--json"]).failedCleanly(64, "usage"))
    }

    @Test(arguments: ["grown", "newer", "replaced"]) func anItemThatChangedAfterApprovalStaysAndIsReported(_ change: String) throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let logs = try fx.addLogs("App"), file = logs.appendingPathComponent("a.log")
        let old = Date(timeIntervalSince1970: 1_735_700_000)
        for url in [file, logs] { try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: url.path) }
        let id = try fx.approve()
        switch change {
        case "grown":
            try Data(count: 5 << 20).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: file.path)
        case "newer": try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
        default:
            // Another folder under the same name, with the same size and dates inside.
            try FileManager.default.moveItem(at: logs, to: fx.home.appendingPathComponent("kept"))
            try fx.addLogs("App")
            for url in [file, logs] { try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: url.path) }
        }
        let r = try fx.clean(id)
        #expect(r.failedCleanly(1, "error"))
        #expect(fx.exists(file))
        #expect(r.paths("failed") == [logs.path])
        #expect(r.paths("moved").count == 1)
    }

    @Test func anUnknownUsedAlteredOrOldPlanIsRefused() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let late = try fx.addLogs("Late")
        func refused(_ id: String) throws { #expect(try fx.clean(id).failedCleanly(2, "refused")) }
        try refused("0123456789abcdef0123456789abcdef")

        let shown = try fx.approve()
        _ = try fx.rewritePlan { $0["plan"] = "deep" }
        try refused(shown)

        _ = try fx.approve()
        let old = try fx.rewritePlan { $0["created"] = (($0["created"] as? Double) ?? 0) - 3700 }
        let r = try fx.clean(old)
        #expect(r.failedCleanly(2, "refused"))
        #expect(r.err.contains("an hour old"))
        #expect(fx.exists(fx.junk) && fx.exists(late))

        // Used once, it does not answer again, even after an undo put everything back.
        let id = try fx.approve()
        let done = try fx.clean(id)
        #expect(done.status == 0)
        #expect(try fx.run(["undo", #require((done.json as? [String: Any])?["id"] as? String)]).status == 0)
        try refused(id)
        #expect(fx.exists(fx.junk))
    }

    @Test func theSavedPlanIsOwnerOnly() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        _ = try fx.approve()
        let mode = try FileManager.default.attributesOfItem(atPath: fx.plans.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test func picksAndThePlanNameAreBoundToTheApprovedPlan() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        // Fresh cache: in use, so only a pick takes it.
        let cache = fx.home.appendingPathComponent(".npm/_cacache")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try Data(count: 2 << 20).write(to: cache.appendingPathComponent("blob"))
        let plain = try fx.approve()
        #expect(try fx.clean(plain, ["--pick", cache.path]).failedCleanly(2, "refused"))
        #expect(try fx.clean(plain, ["--plan", "deep"]).failedCleanly(2, "refused"))
        #expect(fx.exists(cache) && fx.exists(fx.junk))

        let picked = try fx.approve(["--pick", cache.path + "/"])
        let r = try fx.clean(picked, ["--pick", cache.path, "--plan", "stale"])
        #expect(r.status == 0)
        #expect(!fx.exists(cache))
    }

    /// A pick lets a `review` item through; what the user ignored inside it must still stay.
    @Test func aPickThatHoldsSomethingIgnoredStays() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let cache = fx.home.appendingPathComponent(".npm/_cacache")
        try FileManager.default.createDirectory(at: cache.appendingPathComponent("keep"), withIntermediateDirectories: true)
        try Data(count: 2 << 20).write(to: cache.appendingPathComponent("blob"))
        let approved = try fx.approve(["--pick", cache.path])
        try FileIgnoreStore(home: fx.home.path).add(cache.path + "/keep")
        // Ignored after the plan was approved, and before a new one.
        _ = try fx.clean(approved)
        #expect(fx.exists(cache))
        let r = try fx.run(["clean", "--dry-run", "--json", "--pick", cache.path])
        let plan = try #require(r.json as? [String: Any])
        #expect((plan["items"] as? [[String: Any]])?.contains { $0["path"] as? String == cache.path } == false)
        #expect(
            (plan["refused"] as? [[String: Any]])?.contains {
                $0["path"] as? String == cache.path && ($0["reason"] as? String)?.contains("which you chose to hide") == true
            } == true)
    }

    @Test func aPickTheScanDoesNotKnowIsAnError() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let r = try fx.run(["clean", "--dry-run", "--json", "--pick", fx.home.path + "/no-such-cache"])
        #expect(r.failedCleanly(1, "error"))
        #expect(r.err.contains("no-such-cache"))
        #expect(r.out.isEmpty)
    }

    // MARK: exit codes of a clean and an undo that did only part

    @Test func aFailedMoveExits1AndIsListedApart() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let logs = try fx.addLogs("App"), id = try fx.approve()
        // Its folder cannot be written to, so the move itself fails.
        let npm = fx.home.appendingPathComponent(".npm").path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: npm)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: npm) }
        let part = try fx.clean(id)
        #expect(part.failedCleanly(1, "error"))
        #expect(part.paths("moved") == [logs.path])
        #expect(part.paths("failed") == [npm + "/_logs"])
        #expect(part.paths("refused").isEmpty)
        let none = try fx.clean(fx.approve())
        #expect(none.failedCleanly(1, "error"))
        #expect(none.paths("moved").isEmpty)
        #expect((none.json as? [String: Any])?["id"] == nil)
    }

    @Test func anEmptyPlanExits0() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        try FileManager.default.removeItem(at: fx.home.appendingPathComponent(".npm"))
        let r = try fx.clean(fx.approve())
        #expect(r.status == 0)
        #expect((r.json as? [String: Any])?["count"] as? Int == 0)
    }

    @Test func aPartialUndoPrintsTheResultAndTheError() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let logs = try fx.addLogs("App")
        let done = try fx.clean(fx.approve())
        let id = try #require((done.json as? [String: Any])?["id"] as? String)
        try fx.addLogs("App")
        let r = try fx.run(["undo", id, "--json"])
        #expect(r.failedCleanly(1, "error"))
        #expect(r.paths("failed") == [logs.path])
        #expect((r.json as? [String: Any])?["restored"] as? [String] == [fx.junk.deletingLastPathComponent().path])
    }

    // MARK: every failure, every date

    @Test func everyFailureKeepsItsExitCodeAndPrintsOnlyJSONOnStderr() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let cases: [([String], Int32, String, [String: String])] = [
            (["updates", "Foo"], 2, "refused", [:]), (["updates", "--dry-run"], 64, "usage", [:]),
            (["updates", "Foo", "--dry-run", "--homebrew"], 64, "usage", [:]), (["uninstall", "Foo"], 2, "refused", [:]),
            (["uninstall"], 64, "usage", [:]), (["ask", "what can I delete?"], 1, "error", [:]),
            (["undo", "nope"], 1, "error", [:]), (["completion", "tcsh"], 64, "usage", [:]),
            (["clean"], 2, "refused", [:]),
            // The same failures with an explicit --json: still one error object on stderr, nothing on stdout.
            (["undo", "no-such-removal", "--json"], 1, "error", [:]), (["uninstall", "Anything", "--json"], 2, "refused", [:]),
        ]
        for (args, code, kind, env) in cases {
            let r = try fx.run(args, env: env)
            #expect(r.failedCleanly(code, kind), "clm \(args.joined(separator: " ")) exited \(r.status): \(r.err)")
            #expect(r.out.isEmpty || args == ["clean"], "clm \(args.joined(separator: " ")) printed \(r.out)")
            let message = (r.errJSON?["error"] as? [String: Any])?["message"] as? String ?? ""
            #expect(!message.isEmpty, "clm \(args.joined(separator: " ")) said nothing")
        }
    }

    /// Caches used this week that come back by themselves: named by their size, taken only when asked for, and the
    /// approved plan judges them again.
    @Test func recentCachesGoOnlyWithTheFlag() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let cache = fx.home.appendingPathComponent(".gradle/caches/8.1/files")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try Data(count: 0).write(to: cache.appendingPathComponent("a"))
        var noise = Data(count: 12 << 20)
        noise.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, $0.count) }
        try noise.write(to: cache.appendingPathComponent("a"))
        // Two days old: warm.
        let all =
            [fx.home.appendingPathComponent(".gradle")]
            + (FileManager.default.enumerator(at: fx.home.appendingPathComponent(".gradle"), includingPropertiesForKeys: nil)?.compactMap {
                $0 as? URL
            } ?? [])
        for url in all.reversed() {
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-2 * 86_400)], ofItemAtPath: url.path)
        }
        let plain = try #require(try fx.run(["clean", "--dry-run", "--json"]).json as? [String: Any])
        #expect((plain["recentBytes"] as? Int ?? 0) >= 12 << 20, "\(plain)")
        func paths(_ plan: [String: Any]) -> [String] { (plan["items"] as? [[String: Any]] ?? []).compactMap { $0["path"] as? String } }
        #expect(!paths(plain).contains { $0.contains("/.gradle") })
        let recent = try #require(try fx.run(["clean", "--recent", "--dry-run", "--json"]).json as? [String: Any])
        #expect(recent["recentBytes"] == nil && paths(recent).contains { $0.contains("/.gradle") }, "\(paths(recent))")
        let id = try #require(recent["planId"] as? String)
        #expect(try fx.clean(id).status == 0)
        #expect(!fx.exists(cache))
    }

    @Test func plansCarryTotalsAndEveryDateIsISO8601InUTC() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let shown = try fx.run(["clean", "--dry-run", "--json"])
        let plan = try #require(shown.json as? [String: Any])
        let items = try #require(plan["items"] as? [[String: Any]])
        #expect(plan["plan"] as? String == "stale")
        #expect(plan["kind"] as? String == "clean")
        #expect(plan["apply"] as? String == "clm clean --yes --approved \(plan["planId"] as? String ?? "?")")
        #expect(plan["count"] as? Int == items.count)
        #expect(plan["totalBytes"] as? Int == items.compactMap { ($0["measure"] as? [String: Any])?["bytes"] as? Int }.reduce(0, +))
        func isDate(_ v: Any?) -> Bool { (v as? String)?.wholeMatch(of: /\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ/) != nil }
        #expect(isDate(plan["approveBefore"]))
        #expect(isDate((items.first?["measure"] as? [String: Any])?["newest"]))
        #expect(isDate((try fx.run(["scan"]).json as? [String: Any])?["scannedAt"]))
        #expect(isDate((try fx.clean(#require(plan["planId"] as? String)).json as? [String: Any])?["date"]))
    }

    @Test func usageErrorsExit64AndAreTagged() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let r = try fx.run(["clean", "--no-such-flag", "--json"])
        #expect(r.status == 64)
        #expect(r.out.isEmpty)
        let body = try #require(r.errJSON?["error"] as? [String: Any])
        #expect(body["kind"] as? String == "usage")
        #expect(body["exitCode"] as? Int == 64)
        // Without JSON the usage error stays plain text with the same code.
        let plain = try fx.run(["clean", "--no-such-flag"])
        #expect(plain.status == 64)
    }

    @Test func listingCommandsPrintValidSortedJSONAndNothingElseOnStdout() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let commands: [[String]] = [
            ["scan", "--json"], ["clean", "--dry-run", "--json"],
        ]
        for args in commands {
            let r = try fx.run(args)
            #expect(r.status == 0, "clm \(args.joined(separator: " ")) exited \(r.status): \(r.err)")
            #expect(r.json != nil, "clm \(args.joined(separator: " ")) printed no valid JSON")
            #expect(keysAreSorted(r.out), "clm \(args.joined(separator: " ")) keys are not sorted")
        }
    }

    @Test func completionPrintsAScriptForEachShellAndRefusesOthers() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let zsh = try fx.run(["completion", "zsh"])
        #expect(zsh.status == 0)
        #expect(zsh.out.hasPrefix("#compdef clm"))
        let bash = try fx.run(["completion", "bash"])
        #expect(bash.status == 0)
        #expect(bash.out.hasPrefix("#!/bin/bash"))
        #expect(bash.out.contains("_clm"))
        let fish = try fx.run(["completion", "fish"])
        #expect(fish.status == 0)
        #expect(fish.out.contains("complete -c 'clm'"))
        #expect(try fx.run(["completion", "tcsh"]).status == 64)
    }

    @Test func everyCommandAndFlagInTheSkillExists() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let skill = try String(contentsOf: CLIFixture.repo.appendingPathComponent("skills/lightmac/SKILL.md"), encoding: .utf8)
        #expect(skill.hasPrefix("---\nname: lightmac\ndescription: "))
        let spans = skill.split(separator: "`", omittingEmptySubsequences: false).enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
        var checked = 0
        for span in spans where span.hasPrefix("clm ") {
            let tokens = span.split(separator: " ").map(String.init).dropFirst()
            guard let name = tokens.first else { continue }
            // `clm ignore add <x>`: a second word that is itself a command takes the help of that command.
            var path = [name]
            if tokens.count > 1, let second = tokens.dropFirst().first, !second.hasPrefix("-"), !second.hasPrefix("<"),
                !second.hasPrefix("\""),
                try fx.run(path + [second, "--help"]).status == 0,
                try fx.run(path + [second, "--help"]).out.contains("USAGE: clm \(name) \(second)")
            {
                path.append(second)
            }
            let help = try fx.run(path + ["--help"])
            #expect(help.status == 0, "`\(span)`: no such command")
            for flag in tokens where flag.hasPrefix("--") {
                #expect(help.out.contains(flag), "`\(span)`: \(flag) is not a flag of clm \(path.joined(separator: " "))")
            }
            checked += 1
        }
        #expect(checked >= 20)
    }
}

/// The CLI's one-click plan applies the app's rule for dependency folders: an old project's go, git or not; one
/// whose folder has no install marker is left out, with the reason, and goes only when picked.
@Test func cliPlanTakesOnlyOldProjectsDependencies() throws {
    let f = try CLIFixture()
    defer { f.remove() }
    let fm = FileManager.default
    let project = f.home.appendingPathComponent("Projects/nogit")
    try fm.createDirectory(at: project.appendingPathComponent("node_modules/pkg"), withIntermediateDirectories: true)
    try Data("{}".utf8).write(to: project.appendingPathComponent("package.json"))
    try Data("{}".utf8).write(to: project.appendingPathComponent("package-lock.json"))
    try Data(count: 2 << 20).write(to: project.appendingPathComponent("node_modules/pkg/index.js"))
    try Data("{}".utf8).write(to: project.appendingPathComponent("node_modules/.package-lock.json"))
    let old = Date(timeIntervalSinceNow: -400 * 86400)
    for rel in [
        "", "package.json", "package-lock.json", "node_modules", "node_modules/pkg", "node_modules/pkg/index.js",
        "node_modules/.package-lock.json",
    ] {
        try fm.setAttributes([.modificationDate: old], ofItemAtPath: project.appendingPathComponent(rel).path)
    }
    let folder = project.appendingPathComponent("node_modules").path
    #expect(try f.run(["clean", "--dry-run", "--json"]).paths("items").contains(folder))
    try fm.removeItem(at: project.appendingPathComponent("node_modules/.package-lock.json"))
    try fm.setAttributes([.modificationDate: old], ofItemAtPath: project.appendingPathComponent("node_modules").path)
    let r = try f.run(["clean", "--dry-run", "--json"])
    #expect(r.status == 0)
    #expect(!r.paths("items").contains(folder))
    let refused = ((r.json as? [String: Any])?["refused"] as? [[String: Any]] ?? []).first { $0["path"] as? String == folder }
    #expect((refused?["reason"] as? String)?.contains("taken only from an old project: it has no install marker") == true, "\(r.out)")
    #expect(try f.run(["clean", "--dry-run", "--json", "--pick", folder]).paths("items").contains(folder))
}
