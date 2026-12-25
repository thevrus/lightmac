import Foundation
import Testing

@testable import CleanExec
@testable import CleanKit

/// What the AI Tools page hands the remover, as hand picks of tier `review`: the real guard must take each one, and
/// still refuse a tool's folder right in the home (so leftovers go as their contents).
@Test func aiToolPicksPassTheRealGuardAndTopLevelFoldersDoNot() throws {
    let f = Fixture()
    let picks = [
        ".claude/projects/-Users-me-app/0b9a5c4e-1111-4a5b-9c1d-2e3f4a5b6c7d.jsonl",
        ".claude/projects/-Users-me-app/0b9a5c4e-1111-4a5b-9c1d-2e3f4a5b6c7d/subagents/a.jsonl",
        ".codex/sessions/2025/01/02/rollout-2025-01-02-abc.jsonl",
        ".cursor/chats/ws1/chat-a/store.db",
        "Library/Application Support/Claude/claude-code-sessions/s1/x.json",
        ".lmstudio/models/m.gguf",
        "Library/Application Support/LightMac/ConfigBackups/20261213-101500/.claude/settings.json",
    ]
    for p in picks { f.file(p) }
    let paths = [
        f.home + "/" + picks[0],
        f.home + "/.claude/projects/-Users-me-app/0b9a5c4e-1111-4a5b-9c1d-2e3f4a5b6c7d",
        f.home + "/" + picks[2],
        f.home + "/.cursor/chats/ws1/chat-a",
        f.home + "/Library/Application Support/Claude/claude-code-sessions/s1",
        f.home + "/.lmstudio/models",
        f.home + "/" + picks[6],
    ]
    let items = paths.map { Item.picked(path: $0, bytes: 1, name: "AI tools", reason: "picked on the AI Tools page") }
    let plan = f.remover().plan(items, maxTier: .idle, picked: Set(paths))
    #expect(plan.refused.isEmpty, "\(plan.refused)")
    #expect(Set(plan.items.map(\.path)) == Set(paths))

    let top = Item.picked(path: f.home + "/.lmstudio", bytes: 1, name: "AI tools", reason: "left behind")
    let refused = f.remover().plan([top], maxTier: .idle, picked: [top.path])
    #expect(refused.items.isEmpty && f.reason(refused, ".lmstudio")?.contains("top-level") == true)

    // Not picked, a review item never moves.
    #expect(f.remover().plan(items, maxTier: .idle, picked: []).items.isEmpty)
}
