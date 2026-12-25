import CleanKit
import Foundation

// What the AI Tools page shows, and in which rows. Moved out of AIToolsView: the view only draws them.

extension AIToolsModel {
    /// Imported rules that list whole chat folders with no age (and `claude.transcripts` takes `memory/` with a
    /// project), and Ollama's models folder: this page shows them its own way.
    static let shownHere: Set<String> = [
        "claude.transcripts", "codex.sessions", "cursor.agent-history", "desktop.claude-sessions", "models.ollama",
    ]

    static func hasModelsOrLeftovers(_ model: AIToolsModel) -> Bool {
        !model.ollama.models.isEmpty || !model.leftovers.offered.isEmpty || !model.leftovers.kept.isEmpty || !model.configs.offered.isEmpty
            || !model.configs.kept.isEmpty
    }

    static func isEmpty(_ model: AIToolsModel) -> Bool {
        model.chats.allSatisfy { $0.units.isEmpty && $0.inCloud == 0 } && model.ollama.models.isEmpty && model.leftovers.offered.isEmpty
            && model.leftovers.kept.isEmpty && model.configs.offered.isEmpty && model.configs.kept.isEmpty
    }

    /// What the scan offers for review in the `ai` bucket, less what this page lists better itself: chats by age,
    /// Ollama's models by name.
    static func reviewGroups(_ items: [Item]) -> [ItemGroup] {
        Dictionary(grouping: reviewed(items), by: \.name)
            .map { ItemGroup(id: $0.key, title: $0.key, items: $0.value.sorted { $0.bytes > $1.bytes }) }
            .sorted { $0.bytes > $1.bytes }
    }

    static func safeRows(_ items: [Item]) -> [CleanItemsRow.Row] {
        let versions = items.filter { $0.group == "Agent CLIs" }
        let caches = items.filter { $0.group != "Agent CLIs" }
        var out: [CleanItemsRow.Row] = []
        if !versions.isEmpty {
            out.append(.init(title: "Old versions", line: "Earlier builds of \(tools(versions)). A newer one is in use.", items: versions))
        }
        if !caches.isEmpty {
            out.append(.init(title: "Caches and temporary files", line: "From \(tools(caches)). Made again when needed.", items: caches))
        }
        return out
    }

    static func tools(_ items: [Item]) -> String {
        let known: [(String, String)] = [
            ("claude", "Claude"), ("codex", "Codex"), ("cursor", "Cursor"), ("ollama", "Ollama"), ("lmstudio", "LM Studio"),
            ("copilot", "Copilot"), ("chatgpt", "ChatGPT"), ("ai-apps", "ChatGPT"), ("gemini", "Gemini"),
        ]
        var names: [String] = []
        for item in items {
            let name = known.first { item.rule.lowercased().contains($0.0) }?.1 ?? item.name
            if !names.contains(name) { names.append(name) }
        }
        guard names.count > 1 else { return names.first ?? "AI tools" }
        return names.dropLast().joined(separator: ", ") + " and " + names.last!
    }
}
