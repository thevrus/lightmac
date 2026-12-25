import Foundation

/// One line of `brew outdated --json=v2`.
public struct OutdatedPackage: Codable, Sendable, Equatable {
    /// Full name for a third-party tap's formula (`user/tap/name`).
    public var name: String
    public var installed: String
    public var available: String
    /// The user told Homebrew to keep this version.
    public var pinned: Bool
    public init(name: String, installed: String, available: String, pinned: Bool) {
        self.name = name
        self.installed = installed
        self.available = available
        self.pinned = pinned
    }
}

/// Read-only questions to brew. None of these changes anything on the Mac.
struct HomebrewQuery: Sendable {
    var runner: BrewRunner

    init(homebrew: Homebrew, baseEnvironment: [String: String]) {
        runner = BrewRunner(brew: homebrew.brew, environment: homebrew.environment(base: baseEnvironment, askpass: nil))
    }

    func output(_ arguments: [String]) async throws -> Data {
        let (status, output) = try await runner.capture(arguments)
        guard status == 0 else { throw BrewError.commandFailed(command: arguments.joined(separator: " "), status: Int(status)) }
        return output
    }

    /// `--greedy` adds the casks that update themselves, which plain `brew outdated` may skip.
    func outdatedCasks() async throws -> [OutdatedPackage] {
        try Self.parseOutdated(await output(["outdated", "--cask", "--greedy", "--json=v2"])).casks
    }

    func outdatedFormulae() async throws -> [OutdatedPackage] {
        try Self.parseOutdated(await output(["outdated", "--formula", "--json=v2"])).formulae
    }

    static func parseOutdated(_ data: Data) throws -> (formulae: [OutdatedPackage], casks: [OutdatedPackage]) {
        struct File: Decodable {
            struct Entry: Decodable {
                var name: String
                var installed_versions: [String]
                var current_version: String
                var pinned: Bool?
                var package: OutdatedPackage {
                    OutdatedPackage(
                        name: name, installed: installed_versions.last ?? "", available: current_version, pinned: pinned ?? false)
                }
            }
            var formulae: [Entry]
            var casks: [Entry]
        }
        let file = try JSONDecoder().decode(File.self, from: json(data))
        return (file.formulae.map(\.package), file.casks.map(\.package))
    }

    /// The JSON object in brew's output. Refreshing its catalog can print progress lines first.
    static func json(_ data: Data) -> Data {
        if data.first == UInt8(ascii: "{") { return data }
        guard let start = data.firstRange(of: Data("\n{".utf8)) else { return data }
        return data.subdata(in: data.index(after: start.lowerBound)..<data.endIndex)
    }
}
