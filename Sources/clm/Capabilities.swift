import ArgumentParser
import CleanKit

/// The action list itself, so an agent can see what this copy of `clm` can do.
struct Capabilities: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "List everything this copy of clm can do, for agents: each command, its inputs, and what it changes.")
    @Flag(help: "Print JSON (default when piped).") var json = false

    struct Entry: Encodable {
        var action: Action
        var inputSchema: JSONValue

        private enum Keys: String, CodingKey { case inputSchema }
        func encode(to encoder: Encoder) throws {
            try action.encode(to: encoder)
            var c = encoder.container(keyedBy: Keys.self)
            try c.encode(inputSchema, forKey: .inputSchema)
        }
    }
    struct Output: Encodable {
        var schema = ActionList.schema
        var version = ActionList.version
        var actions: [Entry]
        var appOnly = ActionList.appOnly
        var planned = ActionList.planned
    }

    func run() throws {
        let inputs = try Inputs()
        if wantsJSON(json) {
            return try printJSON(Output(actions: ActionList.all.map { Entry(action: $0, inputSchema: inputs.schema($0.command)) }))
        }
        for (effect, title) in [(Action.Effect.reads, "Only reads"), (.changes, "Changes something, and only after your yes")] {
            print("\n\(title)")
            for a in ActionList.all where a.effect == effect {
                print("  clm \(a.command.joined(separator: " ").padding(toLength: 18, withPad: " ", startingAt: 0)) \(a.summary)")
            }
        }
        print("\nOnly in the app")
        for a in ActionList.appOnly { print("  \(a.name). \(a.why)") }
    }
}
