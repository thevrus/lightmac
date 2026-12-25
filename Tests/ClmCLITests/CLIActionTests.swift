import Foundation
import Testing

@testable import CleanKit

/// The action list, the commands `clm` really has, and the skill file say the same.
@Suite struct CLIActionTests {
    /// Commands that are about `clm` itself, or hidden build tools (`safety-data` feeds the website).
    /// `guard` is an agent's hook: it answers in that agent's format, moves nothing, and no person runs it.
    static let notActions: Set<String> = ["completion", "capabilities", "help", "safety-data", "guard"]

    private struct Leaf {
        var path: [String]
        var flags: Set<String>, positionals: Set<String>
    }

    private func leaves(_ fx: CLIFixture) throws -> [Leaf] {
        let r = try fx.run(["--experimental-dump-help"])
        let root = try #require((r.json as? [String: Any])?["command"] as? [String: Any])
        func walk(_ c: [String: Any], _ path: [String]) -> [Leaf] {
            let subs = c["subcommands"] as? [[String: Any]] ?? []
            if !subs.isEmpty { return subs.flatMap { walk($0, path + [$0["commandName"] as? String ?? "?"]) } }
            let args = c["arguments"] as? [[String: Any]] ?? []
            func names(_ positional: Bool) -> Set<String> {
                Set(
                    args.filter { ($0["kind"] as? String == "positional") == positional }.compactMap {
                        ($0["preferredName"] as? [String: Any])?["name"] as? String ?? $0["valueName"] as? String
                    })
            }
            return [Leaf(path: path, flags: names(false), positionals: names(true))]
        }
        return walk(root, []).filter { !Self.notActions.contains($0.path.first ?? "") }
    }

    private func capabilities(_ fx: CLIFixture) throws -> [String: Any] {
        let r = try fx.run(["capabilities", "--json"])
        #expect(r.status == 0 && r.err.isEmpty)
        return try #require(r.json as? [String: Any])
    }

    @Test func everyCommandIsOneActionAndEveryActionIsACommand() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let found = try leaves(fx)
        #expect(Set(found.map(\.path)) == Set(ActionList.all.map(\.command)))
        #expect(Set(ActionList.all.map(\.command)).count == ActionList.all.count)
        #expect(Set(ActionList.all.map(\.name)).count == ActionList.all.count)
        for leaf in found {
            guard let a = ActionList.action(leaf.path) else { continue }
            #expect(a.name == a.command.joined(separator: "."))
            #expect(leaf.flags.contains("json"), "\(a.name) has no --json")
            let approval: Set<String> = ["yes", "approved", "dry-run"]
            if a.needsPlan {
                #expect(a.effect == .changes && approval.isSubset(of: leaf.flags), "\(a.name) must take --yes, --approved and --dry-run")
            } else {
                // `uninstall` and `updates` have an older --dry-run; neither can do more.
                #expect(leaf.flags.isDisjoint(with: ["yes", "approved"]), "\(a.name) must not take --yes")
            }
            // `trash` is the one remover without a plan: the caller names every path, in place of `rm`.
            if a.removes, a.name != "trash" { #expect(a.needsPlan, "\(a.name) removes files without a plan") }
        }
    }

    @Test func capabilitiesListsTheInputsTheCommandsTake() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let caps = try capabilities(fx)
        #expect(Set(caps.keys).isSuperset(of: ["schema", "version", "actions", "appOnly", "planned"]))
        #expect(caps["schema"] as? Int == ActionList.schema)
        let actions = try #require(caps["actions"] as? [[String: Any]])
        #expect(actions.compactMap { $0["name"] as? String } == ActionList.all.map(\.name))
        let keys: Set<String> = [
            "name", "command", "summary", "effect", "needsPlan", "removes", "network", "screen", "services", "output", "inputSchema",
        ]
        let found = Dictionary(uniqueKeysWithValues: try leaves(fx).map { ($0.path, $0) })
        // Every flag the command line takes, so a caller can do what a person at the terminal can; only ArgumentParser's own.
        let hidden: Set<String> = ["help", "version"]
        for a in actions {
            #expect(Set(a.keys) == keys)
            let path = try #require(a["command"] as? [String]), leaf = try #require(found[path])
            let schema = try #require(a["inputSchema"] as? [String: Any])
            #expect(schema["additionalProperties"] as? Bool == false)
            let properties = try #require(schema["properties"] as? [String: [String: Any]])
            #expect(Set(properties.keys) == leaf.flags.union(leaf.positionals).subtracting(hidden), "\(path)")
            #expect(Set(schema["required"] as? [String] ?? []).isSubset(of: leaf.positionals))
        }
        func schema(_ name: String) throws -> [String: Any] {
            try #require(actions.first { $0["name"] as? String == name }?["inputSchema"] as? [String: Any])
        }
        let clean = try #require(try schema("clean")["properties"] as? [String: [String: Any]])
        #expect(clean["plan"]?["enum"] as? [String] == ["quick", "stale", "deep"])
        #expect(clean["pick"]?["type"] as? String == "array")
        #expect(clean["min-mb"]?["type"] as? String == "integer")
        for flag in ["yes", "approved", "dry-run", "json"] { #expect(clean[flag] != nil, "\(flag)") }
        #expect(try schema("install")["properties"].flatMap { $0 as? [String: Any] }?["progress"] != nil)
        #expect(try schema("ask")["required"] as? [String] == ["question"])
    }

    @Test func theSkillNamesEveryAction() throws {
        let skill = try String(contentsOf: CLIFixture.repo.appendingPathComponent("skills/lightmac/SKILL.md"), encoding: .utf8)
        for a in ActionList.all {
            let words = "`clm " + a.command.joined(separator: " ")
            #expect(skill.contains(words + " ") || skill.contains(words + "`"), "\(words)` is not in SKILL.md")
        }
        #expect(skill.contains("clm capabilities --json"))
    }
}
