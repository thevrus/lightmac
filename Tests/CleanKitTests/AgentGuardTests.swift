import Foundation
import Testing

@testable import CleanKit

private let temp = ["/tmp", "/private/tmp"]

private func says(_ command: String, cwd: String? = "/Users/x/proj") -> AgentGuard.Verdict {
    AgentGuard.verdict(command: command, cwd: cwd, tempRoots: temp, home: "/Users/x")
}

/// Does not simply run: stopped, or left to the person.
private func stops(_ command: String, cwd: String? = "/Users/x/proj") -> Bool { says(command, cwd: cwd) != .allow }

private func asks(_ command: String, cwd: String? = "/Users/x/proj") -> Bool {
    if case .ask = says(command, cwd: cwd) { return true }
    return false
}

/// The hook only reads the text: no command here runs.
@Test(arguments: [
    "rm a.txt", "rm -rf node_modules", "/bin/rm -rf build", "sudo rm -rf /opt/x", "command rm x", "\\rm x", "FOO=1 rm x",
    "cd /tmp && rm -rf x", "true; rm x", "ls || rm x", "echo hi | xargs rm", "find . -name '*.o' -print0 | xargs -0 rm -f",
    "bash -c 'rm -rf dist'", "zsh -lc \"cd app && rm -rf dist\"", "bash -o pipefail -c 'rm x'", "eval 'rm x'",
    "if true; then rm x; fi", "out=$(rm x)", "echo \"$(rm x)\"", "echo `rm x`", "rm x # tidy", "rm -- -weird", "unlink a",
    "rm ~/notes.txt", "rm \"$FILE\"", "rm /tmp/../Users/x/a", "rm /tmp/a ~/b", "rm x \\\n  y", "env -u A rm x", "nice -n 5 rm x",
    "time rm x", "{ rm x; }", "(rm x)", "rm x >/dev/null 2>&1", "bash <<'EOF'\nrm -rf x\nEOF", "find . -name '*.log' -delete",
    "find . -type f -exec rm {} \\;", "find . -exec /bin/rm -f {} +", "git clean -fd", "git clean -fdx", "git -C app clean --force",
    "timeout 5 rm x", "timeout -s KILL 5 rm -rf x", "time -p rm x", "noglob rm *.o", "find . -exec sh -c 'rm \"$1\"' _ {} \\;",
    "find . /tmp/x -delete", "find -delete",
])
func aDeleteForGoodIsStopped(_ command: String) {
    #expect(stops(command), "\(command)")
}

@Test(arguments: [
    "ls -la", "git status", "echo rm -rf /", "git commit -m 'rm old files'", "grep -rn \"rm -rf\" .", "rm /tmp/x.log",
    "rm -rf /private/tmp/build /tmp/y", "rm --help", "git clean -n", "git clean -nfd", "git clean", "git clean -i", "git rm old.txt",
    "find . -name '*.log'", "cat > clean.sh <<'EOF'\nrm -rf build\nEOF", "clm trash -rf dist", "find . -print0 | xargs -0 clm trash",
    "ssh host 'rm -rf x'", "npm run clean", "$RM x", "echo done > rm.txt", "ls # rm x", "rmdir empty", "echo 'a; rm x'",
    "printf 'rm %s' x", "swift build 2>&1 | tail -5", "", "timeout 5 ls", "time -p ls", "find . -exec grep -l rm {} +",
    // All of where it looks is temporary: `clm trash` would not take it, so the advice would lead nowhere.
    "find /tmp/x -delete", "find /tmp/x /private/tmp/y -name '*.o' -exec rm {} +",
])
func whatDeletesNothingForGoodRuns(_ command: String) {
    #expect(!stops(command), "\(command)")
}

@Test func aRelativePathIsTemporaryOnlyWhereTheCommandStarts() {
    #expect(!stops("rm scratch.txt", cwd: "/tmp/work"))
    #expect(!stops("rm -rf ./out sub/dir", cwd: "/private/tmp/work"))
    #expect(stops("rm ../../Users/x/a", cwd: "/tmp/work"))
    #expect(stops("rm scratch.txt", cwd: nil))
    // After a cd nothing says where a relative path is.
    #expect(stops("cd ~/proj && rm scratch.txt", cwd: "/tmp/work"))
    // The temporary folder itself is not "inside" it.
    #expect(stops("rm -rf /tmp"))
    // A cd anywhere in the command, or a flag that starts a program in another folder.
    let elsewhere = [
        "if cd ~/proj; then rm -rf build; fi", "{ cd ~/proj; rm -rf build; }", "builtin cd ~/proj && rm x", "env -C ~/proj rm x",
    ]
    for moved in elsewhere {
        #expect(stops(moved, cwd: "/tmp/work"), "\(moved)")
    }
}

/// `clm trash` keeps these whatever the file, so "use clm trash" would lead nowhere: the person decides.
@Test func aDeleteWhereTrashNeverReachesIsThePersonsCall() {
    let places = [
        "rm ~/notes.txt", "rm -rf ~/Documents/proj/build", "sudo rm -rf /opt/x", "rm /Volumes/Disk/a.mov", "rm -f ~/.ssh/old_key",
    ]
    for kept in places {
        #expect(asks(kept), "\(kept)")
    }
    #expect(asks("rm -rf build node_modules", cwd: "/Users/x/Documents/proj"))
    // A place clm trash takes, a mix, a pattern, the home itself or what holds it: still a plain no.
    let plain = [
        "rm -rf dist", "rm ~/Documents/a.txt ~/Developer/b.txt", "rm ~/Documents/*.txt", "rm -rf ~", "rm -rf ~/", "rm -rf /",
        "rm -rf /Users", "rm -rf /Users/x", "find . -exec rm ~/Documents/a.txt \\;", "echo a | xargs rm ~/Documents/a.txt",
    ]
    for no in plain {
        guard case .deny = says(no) else {
            Issue.record("\(no): \(says(no))")
            continue
        }
    }
}

@Test func theSameDiskUnderItsOtherNameIsStillAPlainNo() {
    let data = "/System/Volumes/Data"
    for no in ["rm -rf \(data)/Users/x", "rm -rf \(data)/Users", "rm -rf \(data)", "rm -rf /System", "rm -rf /System/Volumes"] {
        guard case .deny = says(no) else {
            Issue.record("\(no): \(says(no))")
            continue
        }
    }
    // Through that name a kept place is still a kept place, and a place clm trash takes still one it takes.
    #expect(asks("rm \(data)/Users/x/Documents/a.txt"))
    guard case .deny = says("rm -rf \(data)/Users/x/Developer/app/dist") else {
        Issue.record("not a plain no")
        return
    }
    // What is in this account's own cache folder goes through clm trash, so the notice would be untrue.
    if let cache = Paths.perUserFolders.first(where: { $0.hasSuffix("/C") }) {
        guard case .deny = says("rm -rf \(cache)/clm-guard-test-nothing-here") else {
            Issue.record("asked for a cache path")
            return
        }
    }
}

/// On a real folder tree: right in the home, only a loose file is the person's call.
@Test func aFolderRightInTheHomeStaysAPlainNo() throws {
    let fm = FileManager.default
    let home = fm.temporaryDirectory.appendingPathComponent("clm-guard-home-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: home) }
    try fm.createDirectory(at: home.appendingPathComponent("Developer"), withIntermediateDirectories: true)
    try Data(count: 4).write(to: home.appendingPathComponent("notes.log"))
    func says(_ command: String) -> AgentGuard.Verdict {
        AgentGuard.verdict(command: command, cwd: home.path, tempRoots: temp, home: home.path)
    }
    for folder in ["rm -rf ~/Developer", "rm -rf Developer", "rm -rf \(home.path)/Developer/"] {
        guard case .deny = says(folder) else {
            Issue.record("\(folder): \(says(folder))")
            continue
        }
    }
    for file in ["rm ~/notes.log", "rm notes.log", "rm ~/gone.log"] {
        guard case .ask = says(file) else {
            Issue.record("\(file): \(says(file))")
            continue
        }
    }
}

@Test func eachAgentIsAskedInItsOwnWay() throws {
    let rm: [String: Any] = ["tool_name": "Bash", "cwd": "/Users/x/Documents/proj", "tool_input": ["command": "rm -rf build"]]
    let claude = try #require(try reply(.claude, rm)?["hookSpecificOutput"] as? [String: Any])
    #expect(claude["permissionDecision"] as? String == "ask")
    #expect((claude["permissionDecisionReason"] as? String)?.contains("deleted for good") == true)
    // Codex cannot ask: it is told to leave the files to the user, and never to run the command.
    let codex = try #require(try reply(.codex, rm)?["hookSpecificOutput"] as? [String: Any])
    #expect(codex["permissionDecision"] as? String == "deny")
    #expect((codex["permissionDecisionReason"] as? String)?.contains("Ask the user to remove them themselves") == true)
    let cursor = try #require(try reply(.cursor, ["command": "rm -rf build", "cwd": "/Users/x/Documents/proj"]))
    #expect(cursor["permission"] as? String == "ask")
    #expect((cursor["user_message"] as? String)?.contains("deleted for good") == true)
    // No agent is ever told the delete is fine.
    let home: [String: Any] = ["tool_name": "Bash", "command": "rm -rf ~/Documents", "tool_input": ["command": "rm -rf ~/Documents"]]
    for agent in AgentGuard.Agent.allCases {
        let input = try JSONSerialization.data(withJSONObject: home)
        let said = AgentGuard.respond(agent: agent, input: input, tempRoots: temp, home: "/Users/x")
        #expect(!said.isEmpty && !said.contains("\"allow\""), "\(agent)")
    }
}

@Test func theFolderOfTheCommandItselfCountsWhenTheAgentNamesIt() throws {
    let call: [String: Any] = ["tool_name": "Bash", "cwd": "/Users/x/proj", "tool_input": ["command": "rm x", "workdir": "/tmp/w"]]
    #expect(try reply(.codex, call) == nil)
    let other: [String: Any] = ["tool_name": "Bash", "cwd": "/tmp/w", "tool_input": ["command": "rm x", "workdir": "/Users/x/proj"]]
    #expect(try reply(.codex, other) != nil)
    // Only Codex: the others' `cwd` is already the command's.
    #expect(try reply(.claude, call) != nil)
    #expect(try reply(.cursor, ["command": "rm x", "cwd": "/Users/x/proj", "tool_input": ["workdir": "/tmp/w"]]) != nil)
}

/// On a real folder tree: a link inside a temporary folder that leads out of it.
@Test func aLinkOutOfATemporaryFolderIsFollowed() throws {
    let fm = FileManager.default
    let base = fm.temporaryDirectory.appendingPathComponent("clm-guard-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: base) }
    let tmp = base.appendingPathComponent("tmp"), home = base.appendingPathComponent("home")
    try fm.createDirectory(at: tmp.appendingPathComponent("work/real"), withIntermediateDirectories: true)
    try fm.createDirectory(at: home.appendingPathComponent("Developer/app/node_modules"), withIntermediateDirectories: true)
    try fm.createSymbolicLink(
        at: tmp.appendingPathComponent("work/node_modules"), withDestinationURL: home.appendingPathComponent("Developer/app/node_modules"))
    let roots = [tmp.path, try #require(Paths.real(tmp.path))]
    func runs(_ command: String) -> Bool {
        AgentGuard.verdict(command: command, cwd: tmp.path + "/work", tempRoots: roots, home: home.path) == .allow
    }
    let work = tmp.path + "/work"
    #expect(runs("rm -rf \(work)/real \(work)/real/ real ./real/a.o"))
    // The link itself is only a name in the temporary folder.
    #expect(runs("rm \(work)/node_modules"))
    // With a closing slash, or a path through it, the shell is in the home folder.
    #expect(!runs("rm -rf \(work)/node_modules/"))
    #expect(!runs("rm -rf node_modules/"))
    #expect(!runs("rm -rf \(work)/node_modules/left-pad"))
    #expect(!runs("find \(work)/node_modules/ -delete"))
    #expect(runs("find \(work)/real -delete"))
    // A pattern may match the link: only as the last part, and never gone through.
    let s = tmp.path
    let led = [
        "rm -rf \(work)/*/", "rm -rf \(work)/*/*", "rm -rf \(s)/*/node_modules/left-pad", "rm -rf \(work)/n*s/",
        "find \(work)/*/ -delete", "rm -rf \(work)/{real,node_modules}/", "rm -rf \(work)/node_module?/x",
        "find \(work)/node_modules/. -delete", "find \(work)/node_modules -follow -delete", "find \(work) -follow -delete",
        "find -L \(work) -delete", "find -H \(work)/node_modules -delete",
        // One more place to look, named after the flags; a pattern in brackets; GNU find; a folder changed into.
        "find \(work) -f \(home.path)/Documents -delete", "rm -rf \(work)/(node_modules|real)/",
        "gfind \(work)/node_modules/ -delete", "chdir \(work)/node_modules && rm -rf *",
    ]
    for command in led { #expect(!runs(command), "\(command)") }
    #expect(runs("rm -rf \(work)/* \(work)/real/*.o \(work)/rea?"))
    #expect(runs("gfind \(work)/real -delete"))
    // `.` is the folder the command runs in: a link there leads out as well.
    func runsIn(_ folder: String) -> Bool {
        AgentGuard.verdict(command: "find . -delete", cwd: "\(work)/\(folder)", tempRoots: roots, home: home.path) == .allow
    }
    #expect(runsIn("real"))
    #expect(!runsIn("node_modules"))
}

@Test func aPathTheShellCanLeadElsewhereIsNotTemporary() {
    // The shell turns braces into several paths, and `..` after a link leaves the folder.
    for led in ["rm -rf /tmp/{a,../../Users/x}", "rm -rf {/tmp/a,/Users/x}", "rm -rf /tmp/link/../x", "rm /tmp/a/../../etc/x"] {
        #expect(stops(led, cwd: "/tmp/work"), "\(led)")
    }
    #expect(!stops("rm -rf /tmp/a/./b /tmp/*.log"))
}

@Test func onlyARealHereDocumentHidesItsLines() {
    // Arithmetic, and a marker that never closes: the lines after it are still read.
    #expect(stops("python3 -c \"print(1 << n)\"\nrm -rf x"))
    #expect(stops("echo $((1 << 4))\nrm -rf x"))
    #expect(!stops("cat > notes.md <<'END-OF-FILE'\nrm -rf build\nEND-OF-FILE\nls"))
    #expect(stops("cat > notes.md <<'END-OF-FILE'\nsome text\nEND-OF-FILE\nrm -rf build"))
    #expect(!stops("git commit -m \"$(cat <<'EOF'\nrm the old parser\nEOF\n)\""))
}

@Test func theAdviceNamesTheCommandToRunInstead() {
    let said = AgentGuard.verdict(command: "rm -rf dist", cwd: "/Users/x/proj", tempRoots: temp, home: "/Users/x", clm: "/opt/bin/clm")
    guard case .deny(let why) = said else {
        Issue.record("not stopped")
        return
    }
    #expect(why.contains("`/opt/bin/clm trash`") && why.contains("/opt/bin/clm undo") && why.contains("without sudo"))
    guard case .deny(let find) = AgentGuard.verdict(command: "find . -delete", tempRoots: temp) else {
        Issue.record("not stopped")
        return
    }
    #expect(find.contains("xargs -0 clm trash"))
}

private func reply(_ agent: AgentGuard.Agent, _ call: [String: Any]) throws -> [String: Any]? {
    let input = try JSONSerialization.data(withJSONObject: call)
    let said = AgentGuard.respond(agent: agent, input: input, tempRoots: temp, home: "/Users/x")
    return said.isEmpty ? nil : try #require(JSONSerialization.jsonObject(with: Data(said.utf8)) as? [String: Any])
}

@Test func claudeAndCodexGetADenialInTheirHookFormat() throws {
    for agent in [AgentGuard.Agent.claude, .codex] {
        let call: [String: Any] = ["tool_name": "Bash", "cwd": "/Users/x/proj", "tool_input": ["command": "rm -rf dist"]]
        let out = try #require(try reply(agent, call)?["hookSpecificOutput"] as? [String: Any])
        #expect(out["hookEventName"] as? String == "PreToolUse")
        #expect(out["permissionDecision"] as? String == "deny")
        #expect((out["permissionDecisionReason"] as? String)?.contains("clm trash") == true)
        // Nothing printed lets the command run and leaves the agent's own permission prompt alone.
        #expect(try reply(agent, ["tool_name": "Bash", "tool_input": ["command": "ls"]]) == nil)
        #expect(try reply(agent, ["tool_name": "Write", "tool_input": ["command": "rm x"]]) == nil)
        #expect(try reply(agent, ["tool_name": "Bash", "cwd": "/tmp/w", "tool_input": ["command": "rm x"]]) == nil)
        #expect(AgentGuard.respond(agent: agent, input: Data("not json".utf8), tempRoots: temp).isEmpty)
    }
}

@Test func cursorGetsADenialAndNeverAnAllow() throws {
    let no = try #require(try reply(.cursor, ["command": "rm -rf dist", "cwd": "/Users/x/proj"]))
    #expect(no["permission"] as? String == "deny")
    #expect((no["agent_message"] as? String)?.contains("clm trash") == true)
    #expect((no["user_message"] as? String)?.isEmpty == false)
    // An "allow" could answer the person's own approval prompt for them: nothing is printed instead.
    #expect(try reply(.cursor, ["command": "ls"]) == nil)
    #expect(AgentGuard.respond(agent: .cursor, input: Data(), tempRoots: temp).isEmpty)
}

@Test func setupPrintsValidLinesForEachAgent() throws {
    for agent in AgentGuard.Agent.allCases {
        let s = AgentGuard.setup(agent: agent, binary: "/Applications/Light Mac.app/Contents/MacOS/clm")
        let json = try #require(JSONSerialization.jsonObject(with: Data(s.json.utf8)) as? [String: Any])
        #expect(json["hooks"] != nil && s.file.hasPrefix("~/."))
        #expect(s.json.contains("\"^Bash$\"") == (agent == .codex))
        // A path with a space is quoted, so the shell reads it as one word.
        #expect(s.json.contains("'/Applications/Light Mac.app/Contents/MacOS/clm' guard --agent \(agent.rawValue)"))
    }
    #expect(AgentGuard.setup(agent: .claude, binary: "/usr/local/bin/clm").json.contains("\"/usr/local/bin/clm guard --agent claude\""))
}
