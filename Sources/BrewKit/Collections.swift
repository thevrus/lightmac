import CleanKit
import Foundation

/// How an app in a collection is paid for. Finer than `Pricing`: "free" there hides whether a
/// paid tier exists, and "paid" hides whether it is a one-time buy or a subscription.
public enum AppLabel: String, Codable, Sendable, CaseIterable {
    /// Free to use, source closed.
    case free
    /// Free to use, source under an open license.
    case openSource
    /// One-time purchase (a trial may exist).
    case paid
    /// Useful free tier, more for money.
    case freemium
    /// Needs a recurring payment to be useful.
    case subscription

    /// The coarser contract label. A free tier counts as free; any payment needed counts as paid.
    public var pricing: Pricing {
        switch self {
        case .free, .freemium: .free
        case .openSource: .openSource
        case .paid, .subscription: .paid
        }
    }
}

/// Which Homebrew catalog a token lives in.
public enum PackageKind: String, Codable, Sendable {
    case cask, formula
}

/// The curated collections in `Catalog/collections.json`: who each one is for, a featured pick,
/// and our own one line per app on why it is there.
public struct Collections: Codable, Sendable, Equatable {
    public struct App: Codable, Sendable, Equatable {
        public var token: String
        /// What the app calls itself, where the token alone would read wrong: "VLC" for `vlc`. Nil: the token says it.
        public var name: String?
        public var kind: PackageKind
        public var label: AppLabel
        public var why: String

        public init(token: String, name: String? = nil, kind: PackageKind = .cask, label: AppLabel, why: String) {
            self.token = token
            self.name = name
            self.kind = kind
            self.label = label
            self.why = why
        }

        enum CodingKeys: String, CodingKey { case token, name, kind, label, why }

        /// A missing or unknown label names the app, instead of a bare decoding path.
        public init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            token = try c.decode(String.self, forKey: .token)
            name = try c.decodeIfPresent(String.self, forKey: .name)
            let rawKind = try c.decodeIfPresent(String.self, forKey: .kind) ?? PackageKind.cask.rawValue
            guard let kind = PackageKind(rawValue: rawKind) else {
                throw CollectionsError.invalid(["\(token) has unknown kind \(rawKind)"])
            }
            self.kind = kind
            why = try c.decodeIfPresent(String.self, forKey: .why) ?? ""
            guard let raw = try c.decodeIfPresent(String.self, forKey: .label) else {
                throw CollectionsError.invalid(["\(token) has no label"])
            }
            guard let label = AppLabel(rawValue: raw) else {
                throw CollectionsError.invalid(["\(token) has unknown label \(raw)"])
            }
            self.label = label
        }
    }

    public struct Collection: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var title: String
        public var audience: String
        public var featured: String
        public var apps: [App]
    }

    public var version: Int
    public var collections: [Collection]

    public static let supportedVersion = 1
    public static let allowedSize = 10...15
    public static let maxWhyLength = 80

    /// Decodes and validates. Any problem fails the load: a broken catalog must not ship quietly.
    public static func decode(_ data: Data) throws -> Collections {
        let file: Collections
        do {
            file = try JSONDecoder().decode(Collections.self, from: data)
        } catch let e as CollectionsError {
            throw e
        } catch DecodingError.keyNotFound(let key, let ctx) {
            throw CollectionsError.invalid(["missing field \(key.stringValue) at \(Self.where_(ctx))"])
        } catch DecodingError.typeMismatch(_, let ctx), DecodingError.valueNotFound(_, let ctx) {
            throw CollectionsError.invalid(["wrong value at \(Self.where_(ctx))"])
        } catch {
            throw CollectionsError.invalid(["collections.json is not valid JSON"])
        }
        let p = file.problems
        if !p.isEmpty { throw CollectionsError.invalid(p) }
        return file
    }

    public static func load(_ url: URL) throws -> Collections {
        guard let data = try? Data(contentsOf: url) else {
            throw CollectionsError.invalid(["cannot read \(url.lastPathComponent)"])
        }
        return try decode(data)
    }

    private static func where_(_ ctx: DecodingError.Context) -> String {
        let path = ctx.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
        return path.isEmpty ? "the top level" : path
    }

    public subscript(id: String) -> Collection? { collections.first { $0.id == id } }

    /// Label per token. Tokens in several collections carry the same label (checked by `problems`).
    public var labels: [String: AppLabel] {
        var out: [String: AppLabel] = [:]
        for c in collections { for a in c.apps where out[a.token] == nil { out[a.token] = a.label } }
        return out
    }

    public var problems: [String] {
        var out: [String] = []
        if version != Self.supportedVersion { out.append("version \(version) is not supported (want \(Self.supportedVersion))") }
        var seenIDs = Set<String>()
        var firstSeen: [String: App] = [:]
        for c in collections {
            if !seenIDs.insert(c.id).inserted { out.append("collection \(c.id) appears twice") }
            if c.id.isEmpty { out.append("a collection has no id") }
            if c.title.isEmpty { out.append("collection \(c.id) has no title") }
            if c.audience.isEmpty { out.append("collection \(c.id) does not say who it is for") }
            if !Self.allowedSize.contains(c.apps.count) {
                out.append(
                    "collection \(c.id) has \(c.apps.count) apps (want \(Self.allowedSize.lowerBound)-\(Self.allowedSize.upperBound))")
            }
            if !c.apps.contains(where: { $0.token == c.featured }) {
                out.append("collection \(c.id) features \(c.featured), which is not in it")
            }
            var inThis = Set<String>()
            for a in c.apps {
                if !inThis.insert(a.token).inserted { out.append("\(a.token) is in \(c.id) twice") }
                if let bad = CaskToken.problem(a.token, called: "Homebrew") { out.append(bad) }
                let why = a.why.trimmingCharacters(in: .whitespacesAndNewlines)
                if why.isEmpty { out.append("\(a.token) in \(c.id) has no reason") }
                if why.count > Self.maxWhyLength { out.append("\(a.token) in \(c.id): reason is over \(Self.maxWhyLength) characters") }
                if let first = firstSeen[a.token] {
                    if first.label != a.label {
                        out.append("\(a.token) is \(first.label.rawValue) in one collection, \(a.label.rawValue) in another")
                    }
                    if first.kind != a.kind {
                        out.append("\(a.token) is a \(first.kind.rawValue) in one collection, a \(a.kind.rawValue) in another")
                    }
                } else {
                    firstSeen[a.token] = a
                }
            }
        }
        return out
    }

    public static func defaultURL(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
        CatalogFiles.sibling("collections.json", environment: environment)
    }
}

public enum CollectionsError: Error, Equatable, CustomStringConvertible {
    case invalid([String])

    public var description: String {
        switch self {
        case .invalid(let p): "collections.json is invalid: " + p.joined(separator: "; ")
        }
    }
}
