import CleanKit
import Foundation

/// What each command takes, read from ArgumentParser's own description of `clm` (`Clm._dumpHelp()`, the text of
/// `clm --experimental-dump-help`), so no flag is written down twice.
struct Inputs {
    struct Argument: Decodable {
        struct Name: Decodable { var name: String }
        var kind: String
        var isOptional, isRepeating: Bool
        var preferredName: Name?
        var valueName, defaultValue, abstract: String?
        var allValues: [String]?
        var name: String { preferredName?.name ?? valueName ?? "" }
    }
    private struct Command: Decodable {
        var commandName: String
        var arguments: [Argument]?
        var subcommands: [Command]?
    }
    private struct Dump: Decodable { var command: Command }

    private let root: Command

    init() throws { root = try JSONDecoder().decode(Dump.self, from: Data(Clm._dumpHelp().utf8)).command }

    /// ArgumentParser's own flags, on every command: they print help or the version and run nothing.
    static let builtIn: Set<String> = ["help", "version"]

    func all(_ path: [String]) -> [Argument]? {
        var at: Command? = root
        for word in path { at = at?.subcommands?.first { $0.commandName == word } }
        return at.map { $0.arguments ?? [] }
    }

    /// Every input the command takes, `--yes`, `--approved` and `--dry-run` included: the same flags as the command line.
    func settable(_ path: [String]) -> [Argument] { (all(path) ?? []).filter { !Self.builtIn.contains($0.name) } }

    /// The same as a JSON Schema (2020-12): flag → boolean, option → string, integer or enum, repeating → array. No other
    /// input is taken: an unknown flag is a usage error (64).
    func schema(_ path: [String]) -> JSONValue {
        var properties: [String: JSONValue] = [:], required: [JSONValue] = []
        for a in settable(path) {
            var p: [String: JSONValue] = [:]
            if a.kind == "flag" {
                p["type"] = .string("boolean")
            } else {
                // The description has no types. A whole number as the default says the option is one.
                var one: [String: JSONValue] = ["type": .string(a.defaultValue.flatMap(Int.init) == nil ? "string" : "integer")]
                if let values = a.allValues { one["enum"] = .array(values.map(JSONValue.string)) }
                p = a.isRepeating ? ["type": .string("array"), "items": .object(one)] : one
            }
            if let help = a.abstract { p["description"] = .string(help) }
            if a.kind != "flag", let d = a.defaultValue { p["default"] = Int64(d).map(JSONValue.int) ?? .string(d) }
            properties[a.name] = .object(p)
            if a.kind == "positional", !a.isOptional { required.append(.string(a.name)) }
        }
        var schema: [String: JSONValue] = [
            "type": .string("object"), "properties": .object(properties), "additionalProperties": .bool(false),
        ]
        if !required.isEmpty { schema["required"] = .array(required) }
        return .object(schema)
    }
}
