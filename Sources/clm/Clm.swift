import ArgumentParser
import CleanKit
import Foundation

@main
struct Clm: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "clm",
        abstract: "Find and free disk space on your Mac.",
        subcommands: [
            Scan.self, Setup.self, Clean.self, Undo.self, Trash.self, Guard.self, UninstallCommand.self,
            AskCommand.self, Updates.self, Store.self, Install.self, Leftovers.self,
            Capabilities.self, Completion.self, SafetyData.self,
        ]
    )

    /// Same as ArgumentParser's own `main`, but errors follow the exit-code contract (`Contract.swift`).
    static func main() {
        let json = wantsJSON(CommandLine.arguments.dropFirst().contains("--json"))
        do {
            if let why = Paths.homeProblem() { throw CLIError.failed(why) }
            var command = try parseAsRoot()
            try command.run()
        } catch {
            Failure.exit(error, json: json)
        }
    }
}

let binary = SourceTree.binary

/// Where the rule packs live (`RuleResources`): $CLM_RULES, next to the binary, or (debug builds) the source tree.
func rulesDir() -> URL { RuleResources.folder(binary: binary) }

/// The rules, all of them. With some missing a command finds less and calls the Mac clean, so that is an error, as in the
/// app (`RuleResources.problem`). `CLM_RULES` may point at a single pack, so then no pack has to be there.
func loadRules() throws -> Catalog {
    let catalog = Catalog.load(from: rulesDir())
    if let why = RuleResources.problem(catalog, folder: rulesDir()) {
        throw CLIError.failed("The cleaning rules are missing or damaged: \(why). Install LightMac again.")
    }
    return catalog
}

func human(_ b: UInt64) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .file)
}

/// JSON when asked or when stdout is not a terminal. Failures then print JSON too (`Failure.exit`).
func wantsJSON(_ flag: Bool) -> Bool { flag || isatty(STDOUT_FILENO) == 0 }

/// Every date `clm` prints is ISO 8601 in UTC. The saved files keep their own formats.
func printJSON<T: Encodable>(_ v: T) throws {
    let e = JSONEncoder()
    e.dateEncodingStrategy = .iso8601
    let value = try JSONDecoder().decode(JSONValue.self, from: e.encode(v))
    e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    FileHandle.standardOutput.write(try e.encode(value.datesInWords()))
    print()
}

/// Any JSON, to rewrite the few moments the shared types keep as seconds since 1970.
enum JSONValue: Codable {
    case string(String), int(Int64), uint(UInt64), double(Double), bool(Bool), array([JSONValue]), object([String: JSONValue]), null

    static let epochKeys: Set<String> = ["lastActivity", "newest", "scannedAt"]

    /// 0 means "not known" in those types, so it becomes null.
    func datesInWords() -> JSONValue {
        switch self {
        case .array(let a): return .array(a.map { $0.datesInWords() })
        case .object(let o):
            return .object(
                Dictionary(
                    uniqueKeysWithValues: o.map { key, value in
                        guard Self.epochKeys.contains(key), case .int(let t) = value else { return (key, value.datesInWords()) }
                        return (key, t > 0 ? .string(Date(timeIntervalSince1970: TimeInterval(t)).ISO8601Format()) : .null)
                    }))
        default: return self
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let v = try? c.decode(String.self) {
            self = .string(v)
        } else if let v = try? c.decode(Int64.self) {
            self = .int(v)
        } else if let v = try? c.decode([String: JSONValue].self) {
            self = .object(v)
        } else if let v = try? c.decode([JSONValue].self) {
            self = .array(v)
        } else if let v = try? c.decode(Bool.self) {
            self = .bool(v)
        } else if let v = try? c.decode(UInt64.self) {
            self = .uint(v)
        } else if c.decodeNil() {
            self = .null
        } else {
            self = .double(try c.decode(Double.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .uint(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }
}

extension Plan: ExpressibleByArgument {}
