import Foundation

/// Finds apps by what a person types: the name as typed first, then names that start with it, then names with a word that
/// does, then descriptions with such a word. Letters in the middle of a word come last, and only three or more of them:
/// "office" finds LibreOffice, while "t3" does not find ThumbHost3mf.
enum StoreSearch {
    struct Entry: Equatable, Sendable {
        var token: String
        /// The name as written, and without its spaces: "t3 code", "t3code".
        fileprivate var name: String
        fileprivate var joined: String
        /// Each word after a space, so that " code" is a word that starts with "code".
        fileprivate var names: String
        fileprivate var about: String

        init(token: String, name: String, about: String) {
            self.token = token
            self.name = StoreSearch.plain(name)
            joined = self.name.filter { !$0.isWhitespace }
            names = " " + (StoreSearch.words(name) + StoreSearch.words(token)).joined(separator: " ")
            self.about = " " + StoreSearch.words(about).joined(separator: " ")
        }
    }

    static func find(_ text: String, in entries: [Entry], most: Int) -> [String] {
        let whole = plain(text).split(separator: " ").joined(separator: " ")
        let asked = words(whole)
        guard !asked.isEmpty else { return [] }
        var ranks = [[String]](repeating: [], count: 6)
        for entry in entries {
            if let rank = rank(entry, whole: whole, joined: whole.filter { $0 != " " }, words: asked) { ranks[rank].append(entry.token) }
        }
        return Array(ranks.joined().prefix(most))
    }

    private static func rank(_ entry: Entry, whole: String, joined: String, words: [String]) -> Int? {
        if entry.name == whole || entry.token == whole { return 0 }
        if entry.name.hasPrefix(whole) || (joined.count > 2 && entry.joined.hasPrefix(joined)) { return 1 }
        if words.allSatisfy({ entry.names.contains(" " + $0) }) { return 2 }
        // Some of it in the name, the rest in what it is: "firefox browser".
        let starts = words.map { (name: entry.names.contains(" " + $0), about: entry.about.contains(" " + $0)) }
        if starts.allSatisfy({ $0.name || $0.about }) { return starts.contains(where: \.name) ? 3 : 4 }
        return words.allSatisfy({ $0.count > 2 && entry.names.contains($0) }) ? 5 : nil
    }

    private static func plain(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
    }

    /// Words of letters and digits: "T3 Code (Nightly)" is t3, code, nightly.
    private static func words(_ text: String) -> [String] {
        plain(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
