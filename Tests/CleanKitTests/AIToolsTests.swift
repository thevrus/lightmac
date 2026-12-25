import Darwin
import Foundation
import Synchronization
import Testing

@testable import CleanKit

// AI tool cleanup: fixture homes only, a fake process list and a fake command runner.

private let uuid1 = "0b9a5c4e-1111-4a5b-9c1d-2e3f4a5b6c7d"
private let uuid2 = "7f6e5d4c-2222-4b3a-8c9d-0e1f2a3b4c5d"

/// Ages a file or a whole folder, everything inside included.
private func ageAll(_ t: Tree, _ rel: String, days: Double) {
    let base = t.root + "/" + rel
    for sub in (FileManager.default.subpaths(atPath: base) ?? []) { t.age(rel + "/" + sub, days: days) }
    t.age(rel, days: days)
}

// MARK: - Old versions: active_file

private func versionsRule(_ t: Tree, active: String = ".sdk-version") -> Rule {
    Rule.make(
        """
        id = "p"
        kind = "provider"
        provider = "versions"
        cost = "none"
        params.path = "\(t.root)/vm"
        params.active_file = "\(t.root)/vm/\(active)"
        params.pattern = "[0-9]*"
        params.keep = 1

        """)
}

private func oldVersions(_ t: Tree, active: String = ".sdk-version") -> [String] {
    Providers.versions(versionsRule(t, active: active), config: config([]), home: t.root, isolated: true)
        .map { ($0.path as NSString).lastPathComponent }.sorted()
}

@Test func versionFileKeepsTheNamedVersionAndTheNewestOther() {
    let t = Tree()
    for (v, d) in [("2.0.1", 90.0), ("2.0.2", 60), ("2.0.3", 30), ("2.0.4", 1)] {
        t.file("vm/\(v)/bin")
        t.age("vm/\(v)", days: d)
    }
    t.file("vm/.sdk-version", "2.0.2\n")
    #expect(oldVersions(t) == ["2.0.1", "2.0.3"], "2.0.2 is in use, 2.0.4 is the newest other")
}

@Test func versionFileMissingUnsafeOrALinkKeepsEverything() throws {
    let t = Tree()
    for v in ["2.0.1", "2.0.2", "2.0.3"] { t.file("vm/\(v)/bin") }
    #expect(oldVersions(t).isEmpty, "no .sdk-version: active unknown")
    t.file("vm/.sdk-version", "../2.0.1")
    #expect(oldVersions(t).isEmpty, "a name that leaves the folder")
    t.file("vm/.sdk-version", "latest")
    #expect(oldVersions(t).isEmpty, "not a version")
    t.file("vm/.sdk-version", "9.9.9")
    #expect(oldVersions(t).isEmpty, "names nothing there")
    try FileManager.default.createSymbolicLink(atPath: t.root + "/vm/3.0.0", withDestinationPath: t.root + "/vm/2.0.1")
    t.file("vm/.sdk-version", "3.0.0")
    #expect(oldVersions(t).isEmpty, "names a link")
}

@Test func theTwoNewVersionRulesShipAndReadTheirActiveVersion() throws {
    let rules = Catalog.load(from: rulesRoot).rules
    let cursor = try #require(rules.first { $0.id == "clmfm.cursor.bundled-agent-versions" })
    let vm = try #require(rules.first { $0.id == "clmfm.claude.desktop-code-vm-versions" })
    #expect(cursor.paramList("active").count == 1 && cursor.running_apps == ["Cursor", "cursor-agent"])
    #expect(vm.paramString("active_file")?.hasSuffix("claude-code-vm/.sdk-version") == true && vm.running_apps == ["Claude"])
    #expect(cursor.bucket == "ai" && vm.bucket == "ai")
}

// MARK: - Chats

@Test func claudeAppSessionsAreOnlySessionShapedEntries() throws {
    let t = Tree()
    let org = "Library/Application Support/Claude/local-agent-mode-sessions/\(uuid1)/\(uuid2)"
    t.file("\(org)/local_\(uuid1)/audit.jsonl", bytes: 3000)
    t.file("\(org)/local_\(uuid1).json")
    t.file("\(org)/local_\(uuid2).json")
    t.file("\(org)/cowork_plugins/p.json")
    t.file("\(org)/scheduled-tasks.json")
    t.file("Library/Application Support/Claude/local-agent-mode-sessions/skills-plugin/\(uuid1)/\(uuid2)/SKILL.md")
    ageAll(t, "Library/Application Support/Claude", days: 200)
    let app = try #require(AIChats(home: t.root).read().first { $0.source == .claudeApp })
    let base = t.root + "/" + org
    #expect(
        Set(app.units.map(\.paths)) == [
            [base + "/local_\(uuid1)", base + "/local_\(uuid1).json"], [base + "/local_\(uuid2).json"],
        ])
}

@Test func claudeCodeChatsListOnlyOldOnesAndNeverMemory() throws {
    let t = Tree()
    let p = ".claude/projects/-Users-me-app"
    t.file("\(p)/\(uuid1).jsonl", String(repeating: "a", count: 5000))
    t.file("\(p)/\(uuid1)/subagents/agent-1.jsonl")
    t.file("\(p)/\(uuid1).jsonl.superseded-1")
    t.file("\(p)/\(uuid2).jsonl")
    t.file("\(p)/memory/MEMORY.md")
    t.file("\(p)/notes.txt")
    ageAll(t, "\(p)/\(uuid1)", days: 200)
    t.age("\(p)/\(uuid1).jsonl", days: 200)
    t.age("\(p)/\(uuid1).jsonl.superseded-1", days: 200)
    ageAll(t, "\(p)/memory", days: 400)
    t.age("\(p)/notes.txt", days: 400)

    let lists = AIChats(home: t.root).read()
    let claude = try #require(lists.first { $0.source == .claudeCode })
    #expect(claude.units.count == 2 && claude.inCloud == 0 && !claude.partial)
    let now = Date()
    #expect(claude.older(than: .none, now: now).isEmpty, "Don't list: nothing")
    let old = claude.older(than: .months6, now: now)
    #expect(old.count == 1)
    #expect(
        Set(old[0].paths) == ["\(t.root)/\(p)/\(uuid1).jsonl", "\(t.root)/\(p)/\(uuid1)", "\(t.root)/\(p)/\(uuid1).jsonl.superseded-1"])
    #expect(old[0].paths[0].hasSuffix(".jsonl"))
    #expect(claude.older(than: .year, now: now).isEmpty)
    for unit in claude.units { #expect(!unit.paths.contains { $0.contains("/memory") || $0.hasSuffix("notes.txt") }) }
}

@Test func aChatWrittenJustNowIsNeverListed() throws {
    let t = Tree()
    t.file(".claude/projects/x/\(uuid1).jsonl")
    let claude = try #require(AIChats(home: t.root).read().first { $0.source == .claudeCode })
    for age in ChatAge.allCases { #expect(claude.older(than: age, now: Date()).isEmpty, "\(age)") }
    #expect(claude.newer(than: .days30, now: Date()).count == 1)
}

@Test func otherClaudeConfigFoldersAreRead() throws {
    let t = Tree()
    t.file(".claude-personal/projects/x/\(uuid1).jsonl")
    t.file(".claude-empty/settings.json")
    let chats = AIChats(home: t.root)
    #expect(chats.claudeConfigDirs() == [t.root + "/.claude", t.root + "/.claude-personal"])
    #expect(chats.read().first { $0.source == .claudeCode }?.units.count == 1)
}

@Test func codexRolloutsByAgeAndNeverItsDatabases() throws {
    let t = Tree()
    t.file(".codex/sessions/2025/01/02/rollout-2025-01-02-abc.jsonl")
    t.file(".codex/sessions/2026/12/12/rollout-2026-12-12-new.jsonl")
    t.file(".codex/archived_sessions/rollout-2025-03-01-old.jsonl")
    t.file(".codex/state_5.sqlite")
    t.file(".codex/sessions/2025/01/02/notes.json")
    t.age(".codex/sessions/2025/01/02/rollout-2025-01-02-abc.jsonl", days: 300)
    t.age(".codex/archived_sessions/rollout-2025-03-01-old.jsonl", days: 200)
    t.age(".codex/state_5.sqlite", days: 400)
    let codex = try #require(AIChats(home: t.root).read().first { $0.source == .codex })
    #expect(codex.units.count == 2 + 1)
    let old = codex.older(than: .days90, now: Date()).map { ($0.id as NSString).lastPathComponent }.sorted()
    #expect(old == ["rollout-2025-01-02-abc.jsonl", "rollout-2025-03-01-old.jsonl"])
    #expect(!codex.units.contains { $0.paths.contains { $0.hasSuffix(".sqlite") || $0.hasSuffix("notes.json") } })
}

@Test func cursorTranscriptsAreOnePerChat() throws {
    let t = Tree()
    t.file(".cursor/chats/ws1/chat-a/store.db")
    t.file(".cursor/chats/ws1/chat-b/store.db")
    t.file(".cursor/projects/Users-me-app/agent-transcripts/\(uuid1)/\(uuid1).jsonl")
    t.file(".cursor/projects/Users-me-app/agent-transcripts/old.txt")
    t.file(".cursor/mcp.json", "{}")
    let cursor = try #require(AIChats(home: t.root).read().first { $0.source == .cursor })
    #expect(Set(cursor.units.map { ($0.id as NSString).lastPathComponent }) == ["chat-a", "chat-b", "old.txt", uuid1])
}

@Test func aChatOnlyInICloudIsCountedNeverListed() throws {
    let t = Tree()
    let folder = t.file(".claude/projects/x/\(uuid1)/subagents/a.jsonl")
    t.file(".claude/projects/x/\(uuid1).jsonl")
    t.file(".claude/projects/x/\(uuid2).jsonl")
    ageAll(t, ".claude/projects/x", days: 400)
    let dir = (folder as NSString).deletingLastPathComponent.replacingOccurrences(of: "/subagents", with: "")
    var st = stat()
    lstat(dir, &st)
    #expect(chflags(dir, st.st_flags | UInt32(UF_NODUMP)) == 0)
    let claude = try Dataless.$testFlag.withValue(UInt32(UF_NODUMP)) {
        try #require(AIChats(home: t.root).read().first { $0.source == .claudeCode })
    }
    #expect(claude.inCloud == 1)
    #expect(claude.units.map(\.id) == [t.root + "/.claude/projects/x/\(uuid2).jsonl"])
}

@Test func sessionIDsAndTranscriptNames() {
    #expect(AIChats.isSessionID(uuid1) && !AIChats.isSessionID("memory") && !AIChats.isSessionID("0b9a5c4e-1111-4a5b-9c1d-2e3f4a5b6c7z"))
    #expect(AIChats.transcriptID("\(uuid1).jsonl") == uuid1)
    #expect(AIChats.transcriptID("\(uuid1).orphaned-17.jsonl") == uuid1)
    #expect(AIChats.transcriptID("\(uuid1).jsonl.superseded-3") == uuid1)
    #expect(AIChats.transcriptID("\(uuid1).txt") == nil && AIChats.transcriptID("MEMORY.md") == nil)
}

// MARK: - Ollama

private final class Calls: Sendable {
    let argv = Mutex<[[String]]>([])
    var all: [[String]] { argv.withLock { $0 } }
}

private func manifest(_ t: Tree, _ rel: String, layers: [(String, Int)], days: Double) {
    let items = layers.dropFirst().map { "{\"mediaType\":\"m\",\"digest\":\"\($0.0)\",\"size\":\($0.1)}" }.joined(separator: ",")
    let config = "{\"mediaType\":\"c\",\"digest\":\"\(layers[0].0)\",\"size\":\(layers[0].1)}"
    t.file("models/manifests/\(rel)", "{\"schemaVersion\":2,\"config\":\(config),\"layers\":[\(items)]}")
    t.age("models/manifests/\(rel)", days: days)
}

/// A fake server. `list` is what it answers to `ollama list`; by default the models on disk with their real IDs.
private func ollama(
    _ t: Tree, running: Set<String>? = ["ollama"], ps: String = "NAME ID SIZE\n", list: String? = nil, host: String? = nil,
    calls: Calls = Calls()
) -> OllamaModels {
    let ids = OllamaModels(root: t.root + "/models", runner: .none).models().map {
        "\($0.name)    \($0.digest.prefix(12))    1 GB    3 months ago"
    }
    let listed = list ?? (["NAME    ID    SIZE    MODIFIED"] + ids).joined(separator: "\n")
    return OllamaModels(
        root: t.root + "/models", binary: "ollama",
        runner: CommandRunner { argv, _ in
            calls.argv.withLock { $0.append(argv) }
            if argv == ["ollama", "ps"] { return CommandResult(status: 0, output: ps) }
            if argv == ["ollama", "list"] { return CommandResult(status: 0, output: listed) }
            if argv.count == 3, argv[1] == "rm" { return CommandResult(status: 0, output: "deleted '\(argv[2])'") }
            return nil
        }, processes: { running }, host: host)
}

@Test func ollamaModelsUsedLatelyOrLoadedStay() {
    let t = Tree()
    manifest(t, "registry.ollama.ai/library/llama3/latest", layers: [("c1", 10), ("shared", 1000), ("l1", 500)], days: 90)
    manifest(t, "registry.ollama.ai/library/qwen/7b", layers: [("c2", 10), ("shared", 1000), ("l2", 300)], days: 90)
    manifest(t, "registry.ollama.ai/me/tuned/1b", layers: [("c3", 10), ("l3", 50)], days: 1)
    manifest(t, "hf.co/org/model/q4", layers: [("c4", 10), ("l4", 70)], days: 90)
    let r = ollama(t, ps: "NAME              ID    SIZE\nqwen:7b    abc   1 GB\n").report()
    #expect(r.models.map(\.name) == ["hf.co/org/model:q4", "llama3:latest", "me/tuned:1b", "qwen:7b"])
    #expect(r.serverUp)
    #expect(r.offered.map(\.name) == ["hf.co/org/model:q4", "llama3:latest"])
    #expect(
        Dictionary(uniqueKeysWithValues: r.kept.map { ($0.path, $0.reason) }) == [
            "me/tuned:1b": "Downloaded 1 day ago", "qwen:7b": "In use now",
        ])
    // The shared layer stays while qwen keeps it; both going frees it once.
    #expect(r.freed(["llama3:latest"]) == 510)
    #expect(r.freed(["llama3:latest", "qwen:7b"]) == 10 + 10 + 1000 + 500 + 300)
}

@Test func ollamaRemovalRunsExactlyOllamaRmAndNothingWhenClosed() {
    let t = Tree()
    manifest(t, "registry.ollama.ai/library/llama3/latest", layers: [("c1", 10), ("l1", 500)], days: 90)
    manifest(t, "registry.ollama.ai/library/new/latest", layers: [("c2", 10), ("l2", 500)], days: 2)
    let calls = Calls()
    let done = ollama(t, calls: calls).remove(["llama3:latest", "new:latest"])
    #expect(done.removed == ["llama3:latest"])
    #expect(done.refused.map(\.path) == ["new:latest"])
    #expect(calls.all.filter { $0[1] == "rm" } == [["ollama", "rm", "llama3:latest"]])
    #expect(Paths.exists(t.root + "/models/manifests/registry.ollama.ai/library/llama3/latest"), "never a file by path")

    let closed = Calls()
    let r = ollama(t, running: ["Finder"], calls: closed).report()
    #expect(!r.serverUp && r.models.count == 2)
    #expect(ollama(t, running: nil, calls: closed).remove(["llama3:latest"]).removed.isEmpty)
    #expect(closed.all.isEmpty, "Ollama closed or the process list unknown: nothing runs, so nothing starts it")
}

@Test func ollamaNeverRemovesFromAnotherStore() {
    let t = Tree()
    manifest(t, "registry.ollama.ai/library/llama3/latest", layers: [("c1", 10), ("l1", 500)], days: 90)
    // The running server reads another models folder: same name, another manifest.
    let other = Calls()
    let r = ollama(t, list: "NAME ID SIZE MODIFIED\nllama3:latest 0123456789ab 4 GB 1 day ago\n", calls: other).remove(["llama3:latest"])
    #expect(r.removed.isEmpty && r.refused.map(\.reason) == ["Ollama has a different copy of it"])
    let missing = Calls()
    #expect(ollama(t, list: "NAME ID SIZE MODIFIED\n", calls: missing).remove(["llama3:latest"]).removed.isEmpty)
    #expect((other.all + missing.all).allSatisfy { $0[1] != "rm" })
    // OLLAMA_HOST on another computer: nothing offered, nothing run.
    let remote = Calls()
    let far = ollama(t, host: "http://10.0.0.5:11434", calls: remote)
    #expect(far.report().offered.isEmpty && far.remove(["llama3:latest"]).removed.isEmpty && remote.all.isEmpty)
    for local in ["127.0.0.1:11434", "http://localhost:11434", "0.0.0.0", "[::1]:11434", ""] {
        #expect(ollama(t, host: local).hostIsLocal, "\(local)")
    }
}

// MARK: - Leftovers

@Test func leftoversOnlyWhenTheToolIsGoneAndQuiet() throws {
    let t = Tree()
    t.file(".lmstudio/models/org/m.gguf", bytes: 4000)
    t.file(".lmstudio/conversations/c.json")
    ageAll(t, ".lmstudio", days: 60)
    t.file(".ollama/models/manifests/x")
    ageAll(t, ".ollama", days: 60)
    t.file(".cursor/chats/x")
    t.file(".codex/config.toml")
    ageAll(t, ".codex", days: 60)
    let lms = InstalledApp(
        bundleID: "ai.elementlabs.lmstudio", name: "LM Studio", path: "/Applications/LM Studio.app", version: nil, bytes: 0, cask: nil)

    let withApp = ToolLeftovers(home: t.root, tools: .fixed(["codex"]), apps: [lms]).report()
    #expect(withApp.offered.map(\.tool) == ["ollama"])
    let reasons = Dictionary(uniqueKeysWithValues: withApp.kept.map { (($0.path as NSString).lastPathComponent, $0.reason) })
    #expect(reasons[".lmstudio"] == "LM Studio is still on this Mac")
    #expect(reasons[".codex"] == "The codex command is still on this Mac")
    #expect(reasons[".cursor"]?.hasPrefix("Used 0 days ago") == true, "written today")

    let gone = ToolLeftovers(home: t.root, tools: .fixed([]), apps: []).report()
    let lm = try #require(gone.offered.first { $0.folder.hasSuffix("/.lmstudio") })
    // The folder's contents, never the folder in the home itself.
    #expect(Set(lm.items.map(\.path)) == [t.root + "/.lmstudio/models", t.root + "/.lmstudio/conversations"])
    #expect(lm.modelBytes >= 4000)
}

@Test func aCommandInAHomeBinKeepsTheFolder() {
    let t = Tree()
    t.file(".cursor/chats/x")
    ageAll(t, ".cursor", days: 60)
    t.file(".local/bin/cursor-agent")
    let r = ToolLeftovers(home: t.root, tools: .fixed([]), apps: []).report()
    #expect(r.offered.isEmpty && r.kept.first?.reason == "The cursor-agent command is still on this Mac")
}

// MARK: - Hooks and MCP servers

private func configs(_ t: Tree, running: [ProcessCommand]? = []) -> ToolConfigs {
    ToolConfigs(home: t.root, processes: { running })
}

private let settings = """
    {
      "model": "opus",
      "hooks": {
        "PreToolUse": [
          {
            "matcher": "Bash",
            "hooks": [
              { "type": "command", "command": "~/.claude/hooks/gone.sh --fast" },
              { "type": "command", "command": "node $HOME/tools/present.js" },
              { "type": "command", "command": "npx lint-staged" },
              { "type": "command", "command": "/Users/x/a.sh | tee log" }
            ]
          }
        ],
        "Stop": [ { "hooks": [ { "type": "command", "command": "python3 /opt/homebrew/share/nothing/here.py" } ] } ]
      }
    }

    """

@Test func hooksThatRunAMissingProgramAreOfferedTheRestKept() throws {
    let t = Tree()
    t.file("tools/present.js")
    t.file(".claude/settings.json", settings)
    t.age(".claude/settings.json", days: 3)
    let r = configs(t).report()
    #expect(Set(r.offered.map(\.missing)) == [t.root + "/.claude/hooks/gone.sh", "/opt/homebrew/share/nothing/here.py"])
    let kept = r.kept.map(\.reason).sorted()
    #expect(
        kept == [
            "Runs a command by name, so it can't be checked", "Runs a shell line, so it can't be checked", "The program is still there",
        ])
}

@Test func removingHooksEditsOnlyThoseAndUndoPutsTheBytesBack() throws {
    let t = Tree()
    t.file("tools/present.js")
    let path = t.file(".claude/settings.json", settings)
    chmod(path, 0o640)
    t.age(".claude/settings.json", days: 3)
    let c = configs(t)
    let file = try #require(c.files().first { $0.path == path })
    let offered = c.report().offered
    let edit = try c.prepare(file, entries: Set(offered.map(\.id)))

    // The text is the original minus the two handlers; everything else as written.
    let after = try #require(try JSONSerialization.jsonObject(with: edit.edited) as? [String: Any])
    let pre = try #require((after["hooks"] as? [String: Any])?["PreToolUse"] as? [[String: Any]])
    #expect(
        (pre[0]["hooks"] as? [[String: Any]])?.compactMap { $0["command"] as? String } == [
            "node $HOME/tools/present.js", "npx lint-staged", "/Users/x/a.sh | tee log",
        ])
    let stop = try #require((after["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]])
    #expect((stop[0]["hooks"] as? [Any])?.isEmpty == true)
    let text = String(decoding: edit.edited, as: UTF8.self)
    #expect(text.contains("\"model\": \"opus\",\n  \"hooks\""), "untouched lines keep their spacing")
    #expect(!text.contains("gone.sh") && !text.contains("here.py"))

    let backup = try ToolConfigs.backup(edit, into: t.root + "/backups/1")
    let written = try ToolConfigs.write(edit, scratch: t.root + "/scratch")
    #expect(FileManager.default.contents(atPath: path) == edit.edited)
    var st = stat()
    lstat(path, &st)
    #expect(st.st_mode & 0o7777 == 0o640, "same permissions")
    #expect(FileManager.default.contents(atPath: backup) == edit.original)

    #expect(try ToolConfigs.restore(path, from: backup, written: written, scratch: t.root + "/scratch"))
    #expect(FileManager.default.contents(atPath: path) == Data(settings.utf8), "Undo puts back every byte")
}

@Test func undoAfterALaterEditLeavesTheFile() throws {
    let t = Tree()
    let path = t.file(".cursor/mcp.json", #"{"mcpServers":{"a":{"command":"/Applications/Gone.app/run"},"b":{"url":"https://x"}}}"#)
    t.age(".cursor/mcp.json", days: 3)
    let c = configs(t)
    let file = try #require(c.files().first { $0.path == path })
    let edit = try c.prepare(file, entries: Set(c.report().offered.map(\.id)))
    #expect(String(decoding: edit.edited, as: UTF8.self) == #"{"mcpServers":{"b":{"url":"https://x"}}}"#)
    let backup = try ToolConfigs.backup(edit, into: t.root + "/backups")
    let written = try ToolConfigs.write(edit, scratch: t.root + "/scratch")
    try Data(#"{"mcpServers":{}}"#.utf8).write(to: URL(fileURLWithPath: path))
    #expect(try !ToolConfigs.restore(path, from: backup, written: written, scratch: t.root + "/scratch"))
    #expect(FileManager.default.contents(atPath: path) == Data(#"{"mcpServers":{}}"#.utf8))
}

@Test func aFileThatChangedSinceItWasReadIsNotWritten() throws {
    let t = Tree()
    let path = t.file(".cursor/mcp.json", #"{"mcpServers":{"a":{"command":"/Applications/Gone.app/run"}}}"#)
    t.age(".cursor/mcp.json", days: 3)
    let c = configs(t)
    let file = try #require(c.files().first { $0.path == path })
    let edit = try c.prepare(file, entries: Set(c.report().offered.map(\.id)))
    try Data(#"{"mcpServers":{"a":{"command":"/Applications/Gone.app/run"}},"x":1}"#.utf8).write(to: URL(fileURLWithPath: path))
    #expect(throws: ToolConfigError.changed(path)) { try ToolConfigs.write(edit, scratch: t.root + "/scratch") }
}

@Test func mcpServersPerProjectAndInTheDesktopApp() throws {
    let t = Tree()
    t.file(
        ".claude.json",
        #"{"mcpServers":{"top":{"command":"npx","args":["x"]}},"projects":{"/Users/me/app":{"mcpServers":{"old":{"command":"node","args":["~/srv/gone/index.js"]},"web":{"type":"http","url":"https://h"}}}}}"#
    )
    t.file(
        "Library/Application Support/Claude/claude_desktop_config.json",
        #"{"mcpServers":{"fs":{"command":"/usr/local/bin/gone-mcp","args":[]}}}"#)
    t.age(".claude.json", days: 3)
    t.age("Library/Application Support/Claude/claude_desktop_config.json", days: 3)
    let r = configs(t).report()
    #expect(r.offered.map(\.name).sorted() == ["MCP server fs", "MCP server old (app)"])
    #expect(r.kept.map(\.reason).sorted() == ["Connects to a web address", "Runs a command by name, so it can't be checked"])
    let c = configs(t)
    let file = try #require(c.files().first { $0.path == t.root + "/.claude.json" })
    let edit = try c.prepare(file, entries: Set(r.offered.filter { $0.file == file.path }.map(\.id)))
    #expect(
        String(decoding: edit.edited, as: UTF8.self)
            == #"{"mcpServers":{"top":{"command":"npx","args":["x"]}},"projects":{"/Users/me/app":{"mcpServers":{"web":{"type":"http","url":"https://h"}}}}}"#
    )
}

private let codexConfig = """
    model = "gpt-5"

    [mcp_servers.gone]
    command = "/opt/homebrew/bin/gone-server"
    args = ["--stdio"]

    [mcp_servers.gone.env]
    TOKEN = "secret"

    # Docs server
    [mcp_servers.docs]
    command = "npx"
    args = ["-y", "docs"]

    [profiles.fast]
    model = "mini"

    """

@Test func codexMCPTablesAreCutWithTheirSubtables() throws {
    let t = Tree()
    let path = t.file(".codex/config.toml", codexConfig)
    t.age(".codex/config.toml", days: 3)
    let c = configs(t)
    let r = c.report()
    #expect(r.offered.map(\.name) == ["MCP server gone"])
    let file = try #require(c.files().first { $0.path == path })
    let edit = try c.prepare(file, entries: Set(r.offered.map(\.id)))
    #expect(
        String(decoding: edit.edited, as: UTF8.self) == """
            model = "gpt-5"

            # Docs server
            [mcp_servers.docs]
            command = "npx"
            args = ["-y", "docs"]

            [profiles.fast]
            model = "mini"

            """)
}

@Test func wholeFilesAreKeptWhenLinkedRecentRunningOrUnreadable() throws {
    let t = Tree()
    let body = #"{"mcpServers":{"a":{"command":"/Applications/Gone.app/run"}}}"#
    t.file("dotfiles/mcp.json", body)
    t.dir(".cursor")
    try FileManager.default.createSymbolicLink(atPath: t.root + "/.cursor/mcp.json", withDestinationPath: t.root + "/dotfiles/mcp.json")
    #expect(configs(t).report().kept.map(\.reason) == ["File is managed elsewhere"])

    let t2 = Tree()
    t2.file(".cursor/mcp.json", body)
    #expect(configs(t2).report().kept.map(\.reason) == ["Changed in the last day"])
    t2.age(".cursor/mcp.json", days: 3)
    #expect(
        configs(t2, running: [ProcessCommand(pid: 1, name: "Cursor", args: ["/Applications/Cursor.app/Contents/MacOS/Cursor"])]).report()
            .kept.map(\.reason) == ["In use now"])
    #expect(configs(t2, running: nil).report().kept.map(\.reason) == ["Couldn't list running apps"])
    #expect(configs(t2).report().offered.count == 1)

    t2.file(".cursor/mcp.json", "{ // comment\n" + body + "}")
    t2.age(".cursor/mcp.json", days: 3)
    #expect(configs(t2).report().kept.map(\.reason) == ["File couldn't be read as settings"])
    t2.file(".cursor/mcp.json", String(repeating: " ", count: ToolConfigs.maxBytes) + body)
    #expect(configs(t2).report().kept.map(\.reason) == ["File is over 1 MB, not read"])
}

@Test func claudeCodeRunsUnderItsVersionName() {
    // The native build's binary is named after its version; only its first argument says `claude`.
    let p = ProcessCommand(pid: 1, name: "2.1.3", args: ["claude", "--resume"])
    #expect(ToolConfigs.runs(["claude"], [p]))
    #expect(!ToolConfigs.runs(["Claude"], [p]))
}

@Test func proofNeedsAFullPathThatIsGone() {
    let t = Tree()
    let home = t.root
    func proof(_ s: String) -> ToolConfigs.Proof { ToolConfigs.proof(ShellWords.split(s) ?? ["?"], home: home) }
    #expect(proof("~/hooks/a.sh") == .orphaned(home + "/hooks/a.sh"))
    #expect(proof("\"$HOME/my hooks/a.sh\" --x") == .orphaned(home + "/my hooks/a.sh"))
    #expect(proof("bash ~/gone.sh") == .orphaned(home + "/gone.sh"))
    #expect(proof("/bin/sh ~/gone.sh") == .kept("Runs a program outside the folders this checks"))
    #expect(proof("npx thing") == .kept("Runs a command by name, so it can't be checked"))
    #expect(proof("node --inspect ~/x.js") == .kept("Runs a command by name, so it can't be checked"))
    #expect(proof("/Volumes/USB/run.sh") == .kept("Runs a program outside the folders this checks"))
    #expect(proof("/usr/local/../etc/x") == .kept("Runs a program outside the folders this checks"))
    #expect(ShellWords.split("a.sh && b") == nil && ShellWords.split("$(x)") == nil && ShellWords.split("FOO=1 a") == nil)
    #expect(ShellWords.split("$TOOL/run") == nil && ShellWords.split("'unclosed") == nil)
    // A glob or brace names files the shell finds; the literal name is never there.
    #expect(ShellWords.split("bash ~/hooks/lint-*.sh") == nil && ShellWords.split("~/a{1,2}.sh") == nil)
    #expect(ShellWords.split("~/a?.sh") == nil && ShellWords.split("~/[ab].sh") == nil)
}

@Test func proofKeepsWhatSitsBehindALink() throws {
    let t = Tree()
    let home = t.root
    let disk = Tree()
    t.dir("real")
    // `~/dev` points at a disk that is not plugged in; `~/work` at a folder that is there.
    #expect(symlink(disk.root + "/unplugged", home + "/dev") == 0)
    #expect(symlink(disk.root, home + "/work") == 0)
    func proof(_ s: String) -> ToolConfigs.Proof { ToolConfigs.proof(ShellWords.split(s) ?? ["?"], home: home) }
    #expect(proof("node ~/dev/mcp/index.js") != .orphaned(home + "/dev/mcp/index.js"))
    #expect(proof("~/work/gone.sh") != .orphaned(home + "/work/gone.sh"))
    #expect(proof("~/real/gone.sh") == .orphaned(home + "/real/gone.sh"))
}

@Test func jsonCutsKeepCommasRight() throws {
    func cut(_ s: String, _ path: [JSONStep]) -> String? {
        ToolConfigs.cut([path], from: Data(s.utf8)).map { String(decoding: $0, as: UTF8.self) }
    }
    #expect(cut(#"{"a":[1, 2, 3]}"#, [.key("a"), .index(0)]) == #"{"a":[2, 3]}"#)
    #expect(cut(#"{"a":[1, 2, 3]}"#, [.key("a"), .index(2)]) == #"{"a":[1, 2]}"#)
    #expect(cut(#"{"a":[1]}"#, [.key("a"), .index(0)]) == #"{"a":[]}"#)
    #expect(cut(#"{"x":{"a":1,"b":"},{"}}"#, [.key("x"), .key("b")]) == #"{"x":{"a":1}}"#)
    #expect(cut(#"{"x":{"a":1,"a":2}}"#, [.key("x"), .key("a")]) == nil, "a key twice: not cut")
    #expect(
        ToolConfigs.cut([[.key("a"), .index(0)], [.key("a"), .index(2)]], from: Data(#"{"a":[1,2,3]}"#.utf8)).map {
            String(decoding: $0, as: UTF8.self)
        } == #"{"a":[2]}"#)
}

// MARK: - Fix round (Fable review)

@Test func aVariableInAnMCPPathKeepsTheEntry() throws {
    let t = Tree()
    let home = t.root
    func proof(_ argv: [String]) -> ToolConfigs.Proof { ToolConfigs.proof(argv, home: home) }
    let kept = ToolConfigs.Proof.kept("Uses a variable, so it can't be checked")
    #expect(proof(["node", home + "/mcp/${MCP_VER}/index.js"]) == kept)
    #expect(proof([home + "/mcp/$VER/run"]) == kept)
    #expect(proof(["${env:TOOLS}/run"]) == kept, "Cursor's form")
    #expect(proof(["node", "${userHome}/gone.js"]) == kept)
    #expect(proof(["${HOME}/x/${V}/run"]) == kept, "a variable after $HOME")
    #expect(proof(["${CLAUDE_PROJECT_DIR:-.}/run.sh"]) == kept)
    #expect(proof(["$HOME/gone/run"]) == .orphaned(home + "/gone/run"))
    #expect(proof(["node", "${HOME}/gone.js"]) == .orphaned(home + "/gone.js"))

    // Through the files: JSON (args and a command with no spaces) and Codex's TOML.
    t.file(
        ".cursor/mcp.json",
        #"{"mcpServers":{"a":{"command":"node","args":["\#(home)/mcp/${MCP_VER}/index.js"]},"b":{"command":"${env:TOOLS}/srv"},"c":{"command":"\#(home)/gone/srv"}}}"#
    )
    t.file(".codex/config.toml", "[mcp_servers.v]\ncommand = \"node\"\nargs = [\"$HOME/mcp/${V}/i.js\"]\n")
    t.age(".cursor/mcp.json", days: 3)
    t.age(".codex/config.toml", days: 3)
    let r = configs(t).report()
    #expect(r.offered.map(\.name) == ["MCP server c"])
    #expect(r.kept.filter { $0.reason == "Uses a variable, so it can't be checked" }.count == 3)
}

@Test func cursorChatRootsThatAreLinksAreNotRead() throws {
    let t = Tree()
    let other = Tree()
    other.file("ws1/chat-a/store.db")
    other.file("Users-me-app/old/a.jsonl")
    t.dir(".cursor/projects/Users-me-app")
    #expect(symlink(other.root, t.root + "/.cursor/chats") == 0)
    #expect(symlink(other.root + "/Users-me-app", t.root + "/.cursor/projects/Users-me-app/agent-transcripts") == 0)
    let cursor = try #require(AIChats(home: t.root).read().first { $0.source == .cursor })
    #expect(cursor.units.isEmpty && cursor.inCloud == 0)
}

@Test func aToolInstalledElsewhereKeepsItsFolder() {
    func report(_ setup: (Tree) -> Void, systemBins: (Tree) -> [String] = { _ in [] }) -> LeftoverReport {
        let t = Tree()
        t.file(".codex/sessions/x.jsonl")
        ageAll(t, ".codex", days: 60)
        setup(t)
        return ToolLeftovers(home: t.root, tools: .fixed([]), apps: [], systemBins: systemBins(t)).report()
    }
    #expect(report { _ in }.offered.map(\.tool) == ["codex"], "nothing else: offered")
    for ext in [".vscode/extensions", ".cursor/extensions", ".windsurf/extensions"] {
        let r = report { $0.dir("\(ext)/openai.chatgpt-0.4.12-darwin-arm64") }
        let codex = r.kept.first { $0.path.hasSuffix("/.codex") }
        #expect(r.offered.isEmpty && codex?.reason.hasPrefix("Its extension is still in") == true, "\(ext)")
    }
    #expect(report { $0.dir(".vscode/extensions/openai.other-1.0.0") }.offered.count == 1, "another extension")
    let bins = [
        ".nix-profile/bin", ".local/bin", "bin", ".local/share/mise/shims", ".asdf/shims", ".local/share/mise/installs/codex/1.0/bin",
    ]
    for bin in bins {
        let r = report { $0.file("\(bin)/codex") }
        #expect(r.offered.isEmpty && r.kept.first?.reason == "The codex command is still on this Mac", "\(bin)")
    }
    // A Nix profile's link into a store that is not there still counts.
    let broken = report { t in
        t.dir(".nix-profile/bin")
        _ = symlink("/nix/store/nothing-here/bin/codex", t.root + "/.nix-profile/bin/codex")
    }
    #expect(broken.offered.isEmpty)
    // The system Nix profiles, given as fixture folders.
    let system = report({ $0.file("etc/profiles/per-user/me/bin/codex") }, systemBins: { [$0.root + "/etc/profiles/per-user/me/bin/"] })
    #expect(system.offered.isEmpty && system.kept.first?.reason == "The codex command is still on this Mac")
}

@Test func signInFilesInALeftoverFolderAreNeverOffered() throws {
    let t = Tree()
    t.file(".codex/auth.json")
    t.file(".codex/sessions/2025/rollout-a.jsonl")
    t.file(".codex/log/codex.log")
    t.file(".codex/cache/nested/api_token.txt")
    t.file(".ollama/id_ed25519")
    t.file(".ollama/id_ed25519.pub")
    t.file(".ollama/models/manifests/x")
    t.file(".lmstudio/credentials.json")
    t.file(".lmstudio/conversations/c.json")
    t.file(".lmstudio/.internal/keys/k")
    ageAll(t, ".codex", days: 60)
    ageAll(t, ".ollama", days: 60)
    ageAll(t, ".lmstudio", days: 60)
    let r = ToolLeftovers(home: t.root, tools: .fixed([]), apps: [], systemBins: []).report()
    let offered = Set(r.offered.flatMap { $0.items.map { String($0.path.dropFirst(t.root.count + 1)) } })
    #expect(offered == [".codex/sessions", ".codex/log", ".ollama/models", ".lmstudio/conversations"])
    let kept = Set(r.kept.map { String($0.path.dropFirst(t.root.count + 1)) })
    #expect(
        kept == [
            ".codex/auth.json", ".codex/cache", ".ollama/id_ed25519", ".ollama/id_ed25519.pub", ".lmstudio/credentials.json",
            ".lmstudio/.internal",
        ])
    for name in ["auth.json", "AUTH", "oauth_creds.json", "token", "Credentials.db", "api.key", "keychain", "id_rsa", "cert.pem"] {
        #expect(ToolLeftovers.secretName(name), "\(name)")
    }
    #expect(!ToolLeftovers.secretName("rollout-a.jsonl") && !ToolLeftovers.secretName("models"))
}

@Test func aRecentlyUsedSignInFileKeepsTheWholeFolder() throws {
    // A token refreshed yesterday is use: the rest of the folder is not offered either.
    let t = Tree()
    t.file(".codex/auth.json")
    t.file(".codex/log/codex.log")
    ageAll(t, ".codex", days: 60)
    t.age(".codex/auth.json", days: 1)
    let r = ToolLeftovers(home: t.root, tools: .fixed([]), apps: [], systemBins: []).report()
    #expect(r.offered.isEmpty)
    #expect(r.kept.contains { $0.reason.hasPrefix("Used 1 day") })
    #expect(r.kept.contains { $0.path.hasSuffix("/.codex/auth.json") })
}

private let codexWithArrayAfter = """
    [mcp_servers.gone]
    command = "/opt/homebrew/bin/gone-server"

    [[profiles]]
    name = "fast"

    """

@Test func tomlFormsThePageRefusesAndAnArrayTableAfter() throws {
    // An array-of-tables after the table ends it: the cut stops there.
    let t = Tree()
    let path = t.file(".codex/config.toml", codexWithArrayAfter)
    t.age(".codex/config.toml", days: 3)
    let c = configs(t)
    let file = try #require(c.files().first { $0.path == path })
    let edit = try c.prepare(file, entries: Set(c.report().offered.map(\.id)))
    #expect(String(decoding: edit.edited, as: UTF8.self) == "[[profiles]]\nname = \"fast\"\n")

    // Forms with no header of their own: kept, never offered.
    for text in [
        "[mcp_servers]\ngone = { command = \"/opt/homebrew/bin/gone-server\" }\n",
        "mcp_servers.gone.command = \"/opt/homebrew/bin/gone-server\"\n",
    ] {
        let t2 = Tree()
        t2.file(".codex/config.toml", text)
        t2.age(".codex/config.toml", days: 3)
        let r = configs(t2).report()
        #expect(r.offered.isEmpty && r.kept.map(\.reason) == ["Written in a form this page doesn't change"], "\(text)")
    }
}

@Test func aNextHeaderThatCannotBeReadRefusesTheCut() throws {
    // Valid TOML, but the header after the table has an escape this does not read: where the table ends is unknown.
    let text = "[mcp_servers.gone]\ncommand = \"/opt/homebrew/bin/gone\"\n\n[\"we\\\"ird\"]\nx = 1\n"
    #expect(TOMLValue.document(text) != nil)
    #expect(TOMLTables.span(of: ["mcp_servers", "gone"], in: text) == nil)
    #expect(TOMLTables.removing(["mcp_servers", "gone"], from: text) == nil)
    // An array line that starts with `[` inside the table: refused too.
    let nested = "[mcp_servers.gone]\ncommand = \"/opt/homebrew/bin/gone\"\nargs = [\n[\"a\"],\n]\n"
    #expect(TOMLTables.removing(["mcp_servers", "gone"], from: nested) == nil)
    // `[[mcp_servers.gone.tools]]` is the table's own: cut with it.
    let own = "[mcp_servers.gone]\ncommand = \"/opt/homebrew/bin/gone\"\n\n[[mcp_servers.gone.tools]]\nn = 1\n\n[other]\nx = 1\n"
    #expect(TOMLTables.removing(["mcp_servers", "gone"], from: own) == "[other]\nx = 1\n")

    let t = Tree()
    t.file(".codex/config.toml", text)
    t.age(".codex/config.toml", days: 3)
    let r = configs(t).report()
    #expect(r.offered.isEmpty && r.kept.map(\.reason) == ["Written in a form this page doesn't change"])
}

/// The shipped rule with its `~/` paths moved into the fixture home.
private func shipped(_ id: String, home: String) throws -> Rule {
    var rule = try #require(Catalog.load(from: rulesRoot).rules.first { $0.id == id })
    func move(_ s: String) -> String { s.hasPrefix("~/") ? home + s.dropFirst() : s }
    rule.params = rule.params?.mapValues { v in
        switch v {
        case .string(let s): .string(move(s))
        case .list(let l): .list(l.map(move))
        default: v
        }
    }
    return rule
}

@Test func theNewVersionRulesHoldWhileTheirAppRuns() throws {
    let t = Tree()
    let vm = "Library/Application Support/Claude/claude-code-vm"
    for (v, d) in [("2.0.1", 90.0), ("2.0.2", 60), ("2.0.3", 30)] {
        t.file("\(vm)/\(v)/bin", bytes: 2000)
        ageAll(t, "\(vm)/\(v)", days: d)
    }
    t.file("\(vm)/.sdk-version", "2.0.3\n")
    let agent = "Library/Application Support/Cursor/User/globalStorage/anysphere.cursor-agent-worker/agent-cli"
    for (v, d) in [("2025.01.01", 90.0), ("2025.02.01", 60), ("2025.03.01", 30)] {
        t.file("\(agent)/.local/share/cursor-agent/versions/\(v)/cursor-agent", bytes: 2000)
        ageAll(t, "\(agent)/.local/share/cursor-agent/versions/\(v)", days: d)
    }
    t.dir("\(agent)/.local/bin")
    #expect(
        symlink(
            t.root + "/\(agent)/.local/share/cursor-agent/versions/2025.03.01/cursor-agent", t.root + "/\(agent)/.local/bin/cursor-agent")
            == 0)

    var options = ScanOptions()
    options.home = t.root
    for (id, app, old) in [
        ("clmfm.claude.desktop-code-vm-versions", "Claude", "2.0.1"),
        ("clmfm.cursor.bundled-agent-versions", "Cursor", "2025.01.01"),
        ("clmfm.cursor.bundled-agent-versions", "cursor-agent", "2025.01.01"),
    ] {
        let rule = try shipped(id, home: t.root)
        let found = Providers.versions(rule, config: config([]), home: t.root, isolated: true)
        #expect(found.map { ($0.path as NSString).lastPathComponent } == [old], "\(id)")
        let scanner = Scanner(catalog: Catalog(rules: [rule]), options: options)
        for c in found {
            let held = scanner.item(for: c, measure: Walker.measure(c.path), running: [app])
            #expect(held.tier == .hot && !held.tier.autoCleanable, "\(id) while \(app) runs")
            let free = scanner.item(for: c, measure: Walker.measure(c.path), running: [])
            #expect(free.tier.autoCleanable, "\(id) closed")
        }
    }
}

@Test func ollamaPsFailingWhileTheServerIsUpRemovesNothing() {
    let t = Tree()
    manifest(t, "registry.ollama.ai/library/llama3/latest", layers: [("c1", 10), ("l1", 500)], days: 90)
    let calls = Calls()
    let o = OllamaModels(
        root: t.root + "/models", binary: "ollama",
        runner: CommandRunner { argv, _ in
            calls.argv.withLock { $0.append(argv) }
            if argv == ["ollama", "ps"] { return CommandResult(status: 1, output: "Error: could not connect") }
            if argv == ["ollama", "list"] {
                return CommandResult(status: 0, output: "NAME ID SIZE MODIFIED\nllama3:latest x 1 GB 1 day\n")
            }
            if argv.count == 3, argv[1] == "rm" { return CommandResult(status: 0, output: "deleted") }
            return nil
        }, processes: { ["ollama"] }, host: nil)
    #expect(!o.report().serverUp, "no answer from ps: treated as closed, so the page shows no remove button")
    let r = o.remove(["llama3:latest"])
    #expect(r.removed.isEmpty && r.refused.map(\.path) == ["llama3:latest"])
    #expect(!calls.all.contains { $0.count > 1 && $0[1] == "rm" }, "no ollama rm")
}

@Test func aSettingsFileOnlyInICloudIsNotEdited() throws {
    let t = Tree()
    let body = #"{"mcpServers":{"a":{"command":"/Applications/Gone.app/run"}}}"#
    let path = t.file(".cursor/mcp.json", body)
    t.age(".cursor/mcp.json", days: 3)
    var st = stat()
    lstat(path, &st)
    // A dataless file cannot be made here; the same bit the code reads, swapped for UF_NODUMP, stands in for it.
    #expect(chflags(path, st.st_flags | UInt32(UF_NODUMP)) == 0)
    let c = configs(t)
    try Dataless.$testFlag.withValue(UInt32(UF_NODUMP)) {
        #expect(c.report().kept.map(\.reason) == ["Only in iCloud, not read"] && c.report().offered.isEmpty)
        let file = try #require(c.files().first { $0.path == path })
        #expect(throws: ToolConfigError.changed(path)) { try c.prepare(file, entries: ["\(path)#x"]) }
    }
    #expect(FileManager.default.contents(atPath: path) == Data(body.utf8))
}
