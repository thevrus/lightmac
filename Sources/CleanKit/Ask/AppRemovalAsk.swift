// "delete Slack and Zoom", "uninstall chrome", "Slack, Zoom": which installed apps a message asks to remove, read from
// its words alone. Pure: it finds names and nothing else. What goes with an app, and the yes, come later.
import Foundation

public enum AppRemovalAsk {
    public enum Match: Sendable, Equatable {
        case app(InstalledApp)
        /// More than one app fits the word: the person picks.
        case several(word: String, [InstalledApp])
        /// Nothing is called that, one name is close. A guess is never acted on.
        case maybe(word: String, InstalledApp)
        /// Ships with macOS and cannot be removed.
        case macOS(String)
        /// This app itself.
        case own(String)
        case missing(String)
    }

    public struct Request: Sendable, Equatable {
        public var matches: [Match]
        /// A clear request, every name in it certain: the question may open by itself. Never for a question, bare names,
        /// a guess, or a word that fits several apps.
        public var isClear: Bool
        /// The words ask for the apps to go, so the ones named for certain start ticked. Not a question, nor names alone.
        public var isAsked = false

        public var apps: [InstalledApp] { matches.compactMap { if case .app(let app) = $0 { app } else { nil } } }
        /// Every app the answer lists, the certain ones first.
        public var offered: [InstalledApp] {
            var seen: Set<String> = []
            let rest = matches.flatMap { match -> [InstalledApp] in
                switch match {
                case .several(_, let apps): apps
                case .maybe(_, let app): [app]
                default: []
                }
            }
            return (apps + rest).filter { seen.insert($0.id).inserted }
        }
    }

    // MARK: Reading

    /// Whether reading the list of apps is worth it for this message: it has a removing verb, or is a short list of names.
    public static func mayAsk(_ question: String) -> Bool {
        let q = shape(tokens(question))
        guard let q else { return false }
        return q.verb != nil || isList(q)
    }

    /// Two names or more with no verb. One name alone ("Xcode") asks about that tool.
    private static func isList(_ q: Shape) -> Bool { q.rest.contains(where: separators.contains) && q.rest.count <= 12 }

    /// Nil: not about removing apps, so the message goes on as any other question.
    /// - Parameters:
    ///   - names: the words are app names already (`/uninstall slack zoom`).
    ///   - own: this app's bundle identifier.
    public static func read(_ question: String, apps: [InstalledApp], names: Bool = false, own: String? = nil) -> Request? {
        guard let q = names ? listed(question) : shape(tokens(question)) else { return nil }
        // "app" or "uninstall" says the words are apps; "delete photos" says nothing of the kind.
        let surely = names || q.verb == "uninstall" || q.rest.contains(where: appWords.contains)
        let parts = q.rest.split(whereSeparator: separators.contains).map { $0.filter { !fillers.contains($0) && !appWords.contains($0) } }
            .filter { !$0.isEmpty }
        guard !parts.isEmpty else { return nil }
        guard q.verb != nil || isList(q) else { return nil }
        let finder = Finder(apps: apps, own: own, surely: surely, spaced: names)
        // An app may have "and" in its name.
        if let whole = finder.exact(q.rest.filter { !fillers.contains($0) }.joined(separator: " ")) {
            return !surely && generic.contains(whole.word)
                ? nil
                : Request(
                    matches: [finder.match(whole.app)], isClear: q.verb != nil && !q.asks && !finder.isOwn(whole.app),
                    isAsked: q.verb != nil && !q.asks)
        }
        guard q.verb != nil else {
            // Names alone, every one of them in full: anything less is a question about something else.
            var found: [Match] = []
            for part in parts {
                let word = part.joined(separator: " ")
                guard let hit = finder.exact(word), !generic.contains(word) else { return nil }
                found.append(finder.match(hit.app))
            }
            return Request(matches: unique(found), isClear: false)
        }
        var found: [Match] = []
        for part in parts {
            guard let matches = finder.matches(part) else { return nil }
            found += matches
        }
        found = unique(found)
        // "all apps for designers" is a kind of app (`AppListAsk`), not a name.
        if found.contains(where: {
            if case .missing(let word) = $0 { word.split(separator: " ").contains { kindLinks.contains(String($0)) } } else { false }
        }) {
            return nil
        }
        // "delete gradle": no app here is called that, and only an app would be missing.
        guard surely || found.contains(where: { if case .missing = $0 { false } else { true } }) else { return nil }
        // "delete Slack bookmarks and Zoom": words this does not understand. It then does nothing about the rest by itself.
        let strange = found.contains { if case .missing(let word) = $0 { word.contains(" ") } else { false } }
        guard surely || !strange else { return nil }
        let certain = found.allSatisfy {
            switch $0 {
            case .several, .maybe: false
            default: true
            }
        }
        let request = Request(matches: found, isClear: false)
        // "Slack or Zoom": one of them, and which is not said.
        let asks = q.asks || q.rest.contains("or")
        return Request(matches: found, isClear: !asks && certain && !strange && !request.apps.isEmpty, isAsked: !asks && !strange)
    }

    /// What follows `/uninstall`. "all but slack" is no clear request there either.
    private static func listed(_ text: String) -> Shape {
        let words = tokens(text)
        return Shape(verb: "uninstall", asks: words.contains(where: refusals.contains), rest: words)
    }

    private static func unique(_ found: [Match]) -> [Match] {
        var out: [Match] = []
        for match in found where !out.contains(match) { out.append(match) }
        return out
    }

    // MARK: The shape of a message

    struct Shape {
        var verb: String?
        /// "can I delete Slack?": it gets the list, never the question by itself.
        var asks: Bool
        var rest: [String]
    }

    private static let separators: Set<String> = [",", "and", "&", "+", "plus", "or"]
    static let appWords: Set<String> = ["app", "apps", "application", "applications", "program", "programs"]
    static let kindLinks: Set<String> = ["for", "that", "which", "like", "about", "who", "do", "does", "i"]
    private static let fillers: Set<String> = [
        "my", "the", "a", "both", "also", "please", "old", "all", "of", "this", "that", "called", "named",
    ]
    /// One of these anywhere, and the message does not simply ask for what it names to go.
    private static let refusals: Set<String> = [
        "dont", "not", "never", "except", "but", "without", "keep", "everything", "cant", "wont", "unless", "instead", "undo", "restore",
        "if", "only", "besides", "than", "excluding", "exclude", "minus", "no", "nor", "none", "nothing", "leave", "skip", "wait", "cancel",
        "stop", "save", "spare", "apart", "aside",
    ]
    private static let verbs: [[String]] = [
        ["get", "rid", "of"], ["uninstall"], ["deinstall"], ["delete"], ["remove"], ["trash"], ["erase"],
    ]
    private static let asking: [[String]] = [
        ["can", "i", "safely"], ["can", "i"], ["could", "i"], ["should", "i"], ["may", "i"], ["how", "do", "i"], ["how", "can", "i"],
        ["how", "to"], ["is", "it", "safe", "to"], ["is", "it", "ok", "to"], ["is", "it", "okay", "to"],
    ]
    private static let polite: [[String]] = [
        ["please"], ["can", "you"], ["could", "you"], ["would", "you"], ["will", "you"], ["i", "want", "to"], ["i", "wanna"],
        ["i", "would", "like", "to"], ["id", "like", "to"], ["i", "need", "to"], ["help", "me"], ["just"], ["lets"], ["hey"], ["ok"],
        ["now"], ["go", "ahead", "and"],
    ]
    private static let endings: [[String]] = [
        ["from", "my", "mac"], ["from", "this", "mac"], ["from", "the", "mac"], ["from", "my", "computer"], ["from", "my", "laptop"],
        ["from", "here"], ["for", "me"], ["for", "good"], ["please"], ["completely"], ["entirely"], ["fully"], ["now"], ["thanks"],
        ["thank", "you"], ["too"],
    ]

    /// A message as lowercase words, with its commas and question marks as words of their own.
    static func tokens(_ text: String) -> [String] {
        let plain = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "\n", with: ",")
        var out: [String] = []
        var word = ""
        func end() {
            while word.hasSuffix(".") || word.hasSuffix("!") { word.removeLast() }
            if word.hasSuffix(".app") { word.removeLast(4) }
            if !word.isEmpty { out.append(word) }
            word = ""
        }
        for c in plain {
            if c.isWhitespace || "\"\u{201C}\u{201D}:".contains(c) {
                end()
            } else if ",;&?".contains(c) || (c == "+" && word.isEmpty) {
                end()
                out.append(c == ";" ? "," : String(c))
            } else {
                word.append(c)
            }
        }
        end()
        return out
    }

    static func shape(_ all: [String]) -> Shape? {
        var words = all.filter { $0 != "?" }
        var asks = all.contains("?")
        guard !words.isEmpty, words.count <= 40, !words.contains(where: refusals.contains) else { return nil }
        var isPolite = false
        while let lead = polite.first(where: { words.starts(with: $0) }) {
            words.removeFirst(lead.count)
            if words.first == "," { words.removeFirst() }
            isPolite = true
        }
        if let lead = asking.first(where: { words.starts(with: $0) }) {
            words.removeFirst(lead.count)
            asks = true
        } else if isPolite {
            // "Can you delete Slack?" asks for it to be done.
            asks = false
        }
        let verb = verbs.first { words.starts(with: $0) }
        if let verb { words.removeFirst(verb.count) }
        words = withoutEnding(words)
        guard !words.isEmpty else { return nil }
        return Shape(verb: verb?.first == "deinstall" ? "uninstall" : verb?.joined(separator: " "), asks: asks, rest: words)
    }

    /// Drops "from my Mac", "please" and "with all its leftovers" from the end. "Slack leftovers" and "Slack data" keep
    /// their last word: those ask for the files without the app.
    private static func withoutEnding(_ words: [String]) -> [String] {
        var words = words
        let whats: Set<String> = ["leftovers", "leftover", "files", "data", "caches", "cache", "settings", "stuff", "remains"]
        let owners: Set<String> = ["all", "its", "their", "the", "of", "any", "every"]
        while true {
            if let end = endings.first(where: { words.count > $0.count && words.suffix($0.count).elementsEqual($0) }) {
                words.removeLast(end.count)
                continue
            }
            guard let last = words.last, whats.contains(last) else { return words }
            var rest = words
            while let word = rest.last, whats.contains(word) { rest.removeLast() }
            let before = rest.count
            while let word = rest.last, owners.contains(word) { rest.removeLast() }
            let owned = rest.count < before || last.hasPrefix("leftover")
            guard owned, let link = rest.last, ["and", "with", "plus", "&", "including", "+"].contains(link), rest.count > 1 else {
                return words
            }
            rest.removeLast()
            if rest.last == "," { rest.removeLast() }
            words = rest
        }
    }

    // MARK: Names

    /// Words for files and places, not names: an app called one of them needs "app" or "uninstall" beside it.
    static let generic: Set<String> = [
        "clean", "cleaner", "trash", "bin", "photos", "photo", "pictures", "images", "files", "file", "cache", "caches", "junk",
        "downloads", "download", "duplicates", "duplicate", "mac", "space", "storage", "disk", "logs", "log", "folders", "folder",
        "messages", "mail", "mails", "email", "emails", "notes", "note", "music", "movies", "videos", "video", "documents", "document",
        "data", "leftovers", "leftover", "desktop", "code", "projects", "project", "books", "podcasts", "contacts", "calendar",
        "reminders", "history", "chat", "chats", "screenshots", "screenshot", "backups", "backup", "models", "simulators", "simulator",
        "settings", "preferences", "cookies", "stuff", "things", "installers", "installer", "home", "system", "memory", "tools",
        "studio", "music library", "derived", "support", "extensions", "extension", "updates", "library", "libraries", "packages",
        "containers", "images", "volumes", "archives", "everything", "it", "them", "me", "to", "tell", "empty", "is", "are", "what",
        "how", "why", "from", "in", "on", "with", "for", "i", "you", "unused", "big", "large", "games", "game", "browser", "browsers",
        "design", "designer", "designers",
    ]
    /// Apple's own apps in the system folder. The ones whose name is also a kind of file count only beside "app".
    private static let systemApps: Set<String> = [
        "safari", "finder", "facetime", "app store", "siri", "textedit", "photo booth", "quicktime player", "quicktime", "font book",
        "activity monitor", "disk utility", "system settings", "time machine", "image capture", "freeform", "voice memos", "find my",
        "keychain access", "automator", "terminal", "stocks", "photos", "messages", "mail", "notes", "music", "books", "podcasts",
        "contacts", "calendar", "reminders", "tv", "apple tv", "news", "maps", "home", "shortcuts", "calculator", "weather", "preview",
        "clock", "dictionary", "stickies", "chess", "console",
    ]

    /// Whether an app may be listed for removal at all: not this app, not what macOS ships.
    public static func isRemovable(_ app: InstalledApp, own: String?) -> Bool {
        !(own != nil && app.bundleID == own) && !Finder.isSystem(app)
    }

    private struct Finder {
        var apps: [InstalledApp]
        var own: String?
        var surely: Bool
        /// Names may follow each other with only a space between them.
        var spaced: Bool
        /// Every app's name as `plain` gives it, worked out once.
        private let plains: [String]

        init(apps: [InstalledApp], own: String?, surely: Bool, spaced: Bool) {
            self.apps = apps
            self.own = own
            self.surely = surely
            self.spaced = spaced
            plains = apps.map { Self.plain($0.name) }
        }

        private func called(_ word: String) -> [InstalledApp] { zip(apps, plains).filter { $0.1 == word }.map(\.0) }

        private static func plain(_ name: String) -> String {
            AppRemovalAsk.tokens(name).filter { $0 != "," }.joined(separator: " ")
        }

        func isOwn(_ app: InstalledApp) -> Bool { own != nil && app.bundleID == own }
        func match(_ app: InstalledApp) -> Match { isOwn(app) ? .own(app.name) : .app(app) }

        /// "zoom.us" as separate words, for a name the person would say.
        private static func spoken(_ name: String) -> String { plain(name).replacingOccurrences(of: ".", with: " ") }

        /// Safari shows in Applications like any other app, but macOS keeps it.
        static func isSystem(_ app: InstalledApp) -> Bool {
            app.bundleID.lowercased().hasPrefix("com.apple.") && systemApps.contains(plain(app.name))
        }

        /// The one app with exactly this name, or, when no app has it, this Homebrew name.
        func exact(_ word: String) -> (word: String, app: InstalledApp)? {
            var hits = called(word)
            if hits.isEmpty { hits = apps.filter { $0.cask == word.replacingOccurrences(of: " ", with: "-") } }
            return hits.count == 1 && !Self.isSystem(hits[0]) ? (word, hits[0]) : nil
        }

        /// What one part of the list names. Nil when it says more than a name.
        func matches(_ words: [String]) -> [Match]? {
            let phrase = words.joined(separator: " ")
            if surely || !generic.contains(phrase) {
                if let hit = exact(phrase) { return [match(hit.app)] }
                let same = called(phrase).filter { !Self.isSystem($0) }
                if same.count > 1 { return [.several(word: phrase, same)] }
                if systemApps.contains(phrase) {
                    return [.macOS(phrase.capitalized.replacingOccurrences(of: "Facetime", with: "FaceTime"))]
                }
            }
            if words.count > 1, let run = run(words), run.count > 1 { return run }
            // A word about files beside a name ("slack cache") asks for the files.
            guard surely && words.count == 1 || !words.contains(where: generic.contains) else { return nil }
            let holding = apps.filter { !Self.isSystem($0) && (" " + Self.spoken($0.name) + " ").contains(" " + phrase + " ") }
            if phrase.count >= 3, !holding.isEmpty {
                return holding.count == 1 ? [match(holding[0])] : [.several(word: phrase, holding)]
            }
            if let near = near(phrase) { return [.maybe(word: phrase, near)] }
            return words.count <= 3 && (spaced || !words.contains(where: generic.contains)) ? [.missing(phrase)] : nil
        }

        /// "slack zoom": full names one after another, the longest first, with nothing left over.
        private func run(_ words: [String]) -> [Match]? {
            // A pasted text is no list of names.
            guard words.count <= 40 else { return nil }
            var out: [Match] = []
            var at = 0
            next: while at < words.count {
                for end in stride(from: words.count, to: at, by: -1) {
                    let name = words[at..<end].joined(separator: " ")
                    guard !generic.contains(name) else { continue }
                    if let hit = exact(name) {
                        out.append(match(hit.app))
                        at = end
                        continue next
                    }
                }
                guard spaced, let single = matches([words[at]]) else { return nil }
                out += single
                at += 1
            }
            return out
        }

        /// The one app whose name is a letter or so away.
        private func near(_ word: String) -> InstalledApp? {
            guard word.count >= 4 else { return nil }
            let limit = word.count >= 8 ? 2 : 1
            let hits = apps.filter { AppRemovalAsk.distance(Self.plain($0.name), word, limit: limit) <= limit }
            return hits.count == 1 && !isOwn(hits[0]) && !Self.isSystem(hits[0]) ? hits[0] : nil
        }
    }

    /// Letters to add, drop, change or swap with their neighbour to get from one word to the other. Past `limit`, any number
    /// above it.
    static func distance(_ a: String, _ b: String, limit: Int) -> Int {
        let a = Array(a), b = Array(b)
        guard abs(a.count - b.count) <= limit else { return limit + 1 }
        guard !a.isEmpty, !b.isEmpty else { return max(a.count, b.count) }
        var rows = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { rows[i][0] = i }
        for j in 0...b.count { rows[0][j] = j }
        for i in 1...a.count {
            for j in 1...b.count {
                let change = rows[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)
                rows[i][j] = min(rows[i - 1][j] + 1, rows[i][j - 1] + 1, change)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { rows[i][j] = min(rows[i][j], rows[i - 2][j - 2] + 1) }
            }
        }
        return rows[a.count][b.count]
    }
}
