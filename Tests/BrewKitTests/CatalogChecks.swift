import Foundation

@testable import BrewKit

/// Checks of the curated catalog against Homebrew's lists. Only tests run them, so they live here, not in the app.
extension Collections {
    /// Tokens Homebrew does not offer (any more). Empty when every app can be installed.
    public func unresolved(casks: [CaskRecord], formulae: [FormulaRecord]) -> [String] {
        let caskBy = Dictionary(casks.map { ($0.token, $0) }, uniquingKeysWith: { a, _ in a })
        let formulaBy = Dictionary(formulae.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [String] = []
        var reported = Set<String>()
        for c in collections {
            for a in c.apps where !reported.contains(a.token) {
                let state: (deprecated: Bool, disabled: Bool)? =
                    switch a.kind {
                    case .cask: caskBy[a.token].map { ($0.deprecated, $0.disabled) }
                    case .formula: formulaBy[a.token].map { ($0.deprecated, $0.disabled) }
                    }
                guard let state else {
                    out.append("\(a.token) (\(c.id)) is not a Homebrew \(a.kind.rawValue)")
                    reported.insert(a.token)
                    continue
                }
                if state.disabled || state.deprecated {
                    out.append("\(a.token) (\(c.id)) is \(state.disabled ? "disabled" : "deprecated") in Homebrew")
                    reported.insert(a.token)
                }
            }
        }
        return out
    }

    /// Tokens whose label here disagrees with their pricing in `groups.json`.
    public func disagreements(with groups: GroupsFile) -> [String] {
        let mine = labels
        return groups.groups.flatMap(\.apps).compactMap { g in
            guard let l = mine[g.token], l.pricing != g.pricing else { return nil }
            return "\(g.token) is \(g.pricing.rawValue) in groups.json but \(l.rawValue) in collections.json"
        }
    }
}

/// The fields we read from one entry of `https://formulae.brew.sh/api/formula.json`.
public struct FormulaRecord: Decodable, Sendable, Equatable {
    public var name: String
    public var deprecated: Bool
    public var disabled: Bool

    enum CodingKeys: String, CodingKey { case name, deprecated, disabled }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        deprecated = (try? c.decodeIfPresent(Bool.self, forKey: .deprecated)) ?? false
        disabled = (try? c.decodeIfPresent(Bool.self, forKey: .disabled)) ?? false
    }
}

extension CaskCatalog {
    static func parseFormulae(_ data: Data) throws -> [FormulaRecord] {
        try JSONDecoder().decode([FormulaRecord].self, from: data)
    }
}
