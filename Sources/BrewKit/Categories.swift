import Foundation

/// What each app of Homebrew's list is for: `Catalog/categories.json`, written by `scripts/catalog/update.py`.
/// Homebrew itself has no categories.
public struct Categories: Codable, Sendable, Equatable {
    public struct Category: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var title: String
        public var tokens: [String]
        public var also: [String]?
        public var all: [String] { tokens + (also ?? []) }

        public init(id: String, title: String, tokens: [String], also: [String]? = nil) {
            self.id = id
            self.title = title
            self.tokens = tokens
            self.also = also
        }
    }

    public var version: Int
    public var categories: [Category]

    public init(version: Int = 1, categories: [Category]) {
        self.version = version
        self.categories = categories
    }

    public var byToken: [String: String] {
        Dictionary(categories.flatMap { c in c.tokens.map { ($0, c.id) } }, uniquingKeysWith: { a, _ in a })
    }

    /// `firefox@nightly` is another edition of `firefox`.
    public static func base(_ token: String) -> String { String(token.prefix { $0 != "@" }) }

    public static func load(_ url: URL) throws -> Categories {
        try JSONDecoder().decode(Categories.self, from: Data(contentsOf: url))
    }

    public static func defaultURL(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
        CatalogFiles.sibling("categories.json", environment: environment)
    }
}
