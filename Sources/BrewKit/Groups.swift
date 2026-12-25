import CleanKit
import Foundation

/// The curated app groups in `Catalog/groups.json`: what a new Mac is offered, in order, with
/// our pricing label per cask (Homebrew has no license data for casks).
public struct GroupsFile: Codable, Sendable, Equatable {
    public struct App: Codable, Sendable, Equatable {
        public var token: String
        public var pricing: Pricing
    }

    public struct Group: Codable, Sendable, Equatable {
        public var id: String
        public var title: String
        public var pick: String?
        public var apps: [App]
    }

    public var version: Int
    public var groups: [Group]

    public static let allowedGroupSize = 4...8

    public static func load(_ url: URL) throws -> GroupsFile {
        try JSONDecoder().decode(GroupsFile.self, from: Data(contentsOf: url))
    }

    public var appGroups: [AppGroup] {
        groups.map { AppGroup(id: $0.id, title: $0.title, tokens: $0.apps.map(\.token), pick: $0.pick) }
    }

    /// Pricing per token. A token in two groups keeps its first label.
    public var pricing: [String: Pricing] {
        var out: [String: Pricing] = [:]
        for g in groups { for a in g.apps where out[a.token] == nil { out[a.token] = a.pricing } }
        return out
    }

    public var problems: [String] {
        var out: [String] = []
        var seenGroups = Set<String>()
        var seenTokens = Set<String>()
        for g in groups {
            if !seenGroups.insert(g.id).inserted { out.append("group \(g.id) appears twice") }
            if !Self.allowedGroupSize.contains(g.apps.count) {
                out.append(
                    "group \(g.id) has \(g.apps.count) apps (want \(Self.allowedGroupSize.lowerBound)-\(Self.allowedGroupSize.upperBound))")
            }
            if let pick = g.pick, !g.apps.contains(where: { $0.token == pick }) {
                out.append("group \(g.id) picks \(pick), which is not in the group")
            }
            for a in g.apps {
                if !seenTokens.insert(a.token).inserted { out.append("\(a.token) is in more than one group") }
                if a.pricing == .unknown { out.append("\(a.token) has no pricing") }
                if let bad = CaskToken.problem(a.token, called: "cask") { out.append(bad) }
            }
        }
        return out
    }

    public static func defaultURL(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
        CatalogFiles.groups(environment: environment)
    }
}

/// Cask tokens as Homebrew writes them: `name` (the official cask repository), or
/// `user/tap/name` for a third-party tap. Checked before any token reaches `brew`, so nothing that
/// looks like an option gets through. Third-party tokens are refused unless `allowTaps`: brew
/// would add that GitHub repository as a tap and run its Ruby code.
public enum CaskToken {
    /// Why a token in a curated file cannot be used, in plain words, or nil when it is fine.
    public static func problem(_ token: String, called noun: String) -> String? {
        isValid(token) ? nil : "\(token) is not a valid \(noun) token"
    }

    public static func isValid(_ token: String, allowTaps: Bool = false) -> Bool {
        let parts = token.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 1 || (allowTaps && parts.count == 3) else { return false }
        return parts.allSatisfy { part in
            guard let first = part.first, first.isASCII, first.isLetter || first.isNumber else { return false }
            return part.allSatisfy { c in c.isASCII && (c.isLowercase || c.isNumber || "-_.@+".contains(c)) }
        }
    }
}
