// "delete all apps for designers", "which apps do I barely use?", "what apps do I use the most?": apps asked for by what
// they are or how much they are used, not by name. The answer is a list with nothing ticked: a kind is a guess about an app,
// and an old date is no proof that nobody needs it.
import Foundation

/// Everything Ask can be asked about apps to remove: some by name, or a list of them.
public enum AppAsk: Sendable, Equatable {
    case named(AppRemovalAsk.Request)
    case list(AppListAsk)

    /// "apps" is a kind of them before it is a name ("remove my music apps"); one "app" is a name first ("the Clean app").
    public static func read(_ question: String, apps: [InstalledApp], own: String? = nil) -> AppAsk? {
        let named = AppRemovalAsk.read(question, apps: apps, own: own).map(AppAsk.named)
        let list = AppListAsk.read(question, apps: apps).map(AppAsk.list)
        let plural = AppRemovalAsk.tokens(question).contains { ["apps", "applications", "programs", "software"].contains($0) }
        return plural ? list ?? named : named ?? list
    }

    public static func mayAsk(_ question: String) -> Bool { AppRemovalAsk.mayAsk(question) || AppListAsk.mayAsk(question) }
}

public enum AppListAsk: Sendable, Equatable {
    case kind(AppKind)
    /// "apps like Figma": whatever kind that one is.
    case like(InstalledApp)
    case usage(most: Bool, least: Bool)
    /// Asks for apps of some kind this list has no word for.
    case unknownKind

    public static func read(_ question: String, apps: [InstalledApp]) -> AppListAsk? {
        let words = AppRemovalAsk.tokens(question).filter { $0 != "," && $0 != "?" }
        let q = " " + words.joined(separator: " ") + " "
        if let usage = usage(q) { return usage }
        return kind(words, question: question, apps: apps)
    }

    /// Whether the list of apps is worth reading for this message.
    public static func mayAsk(_ question: String) -> Bool {
        if read(question, apps: []) != nil { return true }
        // "apps like Figma": only the list knows whether Figma is an app here.
        let words = AppRemovalAsk.tokens(question)
        return words.contains("like") && words.contains(where: AppRemovalAsk.appWords.contains)
    }

    // MARK: Usage

    private static func has(_ q: String, _ phrases: [String]) -> Bool { phrases.contains { q.contains(" \($0) ") } }

    private static func usage(_ q: String) -> AppListAsk? {
        guard has(q, ["app", "apps", "application", "applications", "program", "programs", "software"]) else { return nil }
        // "which apps use the most memory" is about now, and has its own answer.
        guard
            !has(
                q,
                [
                    "memory", "ram", "cpu", "battery", "energy", "power", "network", "internet", "data", "disk", "space", "storage", "gpu",
                    "processor", "resources", "support", "bandwidth", "wifi",
                ])
        else { return nil }
        let least = has(
            q,
            [
                "barely use", "barely used", "barely open", "rarely use", "rarely used", "rarely open", "hardly use", "hardly used",
                "hardly ever use", "seldom use", "never use", "never used", "never open", "never opened", "almost never use", "unused",
                "dont use",
                "do not use", "dont i use", "do i not use", "not use", "not used", "not using", "dont need", "havent used", "havent opened",
                "have not used", "use the least", "use least", "used the least", "least used", "stopped using", "forgot about", "dont open",
                "dont i open",
            ])
        let most = has(
            q,
            [
                "i use the most", "i use most", "i use a lot", "i use more", "i use often", "my most used", "most used apps",
                "most used app",
                "i open the most", "i open most", "most opened apps", "use most often", "i use the most often", "use the most and",
            ])
        return most || least ? .usage(most: most, least: least) : nil
    }

    // MARK: Kinds

    /// Words that may stand around a kind. Any other word means the message asks for something else.
    private static let around: Set<String> = [
        "app", "apps", "application", "applications", "program", "programs", "software", "tool", "tools", "all", "any", "every", "my",
        "the", "a", "an", "of", "for", "that", "which", "what", "do", "does", "are", "is", "can", "i", "have", "got", "installed", "show",
        "me", "list", "like", "or", "and", "something", "similar", "such", "as", "to", "on", "in", "with", "this", "mac", "macs", "stuff",
        "things", "related", "about", "used", "use", "by", "kind", "type", "make", "made", "&", "+", "find", "other", "others", "from",
        "work", "etc", "whatever", "one", "ones", "doing", "their", "help", "helps",
    ]

    private static func kind(_ words: [String], question: String, apps: [InstalledApp]) -> AppListAsk? {
        guard let shape = AppRemovalAsk.shape(AppRemovalAsk.tokens(question)) else { return nil }
        let rest = shape.rest.filter { $0 != "," }
        let lists = ["which", "what", "show", "list", "find", "do"].contains(rest.first ?? "")
        guard shape.verb != nil || lists else { return nil }
        let saysApp = rest.contains(where: AppRemovalAsk.appWords.contains)
        let hits = AppKind.all.filter { !$0.words.isDisjoint(with: rest) }
        let nouns = AppKind.all.filter { !$0.nouns.isDisjoint(with: rest) }
        // The example after "like" may be an app here ("like Figma"), or one that is not.
        var left = rest
        var example: InstalledApp?
        if let at = rest.lastIndex(of: "like"), at + 1 < rest.count {
            let tail = rest[(at + 1)...].filter { !around.contains($0) }.joined(separator: " ")
            example = apps.first { AppRemovalAsk.tokens($0.name).joined(separator: " ") == tail || $0.cask == tail }
            if !hits.isEmpty || example != nil { left = Array(rest[..<at]) }
        }
        let kinds = saysApp ? hits : nouns
        let known = kinds.reduce(into: Set<String>()) { $0.formUnion($1.words.union($1.nouns)) }
        let strange = left.filter { !around.contains($0) && !known.contains($0) }
        if kinds.count == 1, strange.isEmpty { return .kind(kinds[0]) }
        if kinds.isEmpty, saysApp, strange.isEmpty, let example { return .like(example) }
        // "delete all apps for astronauts": say what can be asked instead of answering about something else.
        if shape.verb != nil, saysApp, kinds.isEmpty, rest.contains(where: ["for", "that", "like"].contains) { return .unknownKind }
        return nil
    }
}

/// What an app is for. `category` and `type` are the ids Homebrew's sorted list and the app itself use.
public struct AppKind: Sendable, Equatable, Identifiable {
    public var id: String
    /// "design" in "3 design apps".
    public var title: String
    /// Say this kind beside "apps": "apps for designers".
    public var words: Set<String>
    /// Say it alone: "delete all games".
    public var nouns: Set<String> = []
    public var categories: Set<String> = []
    public var types: Set<String> = []
    /// Parts of an app's name that say it. Only for a kind neither list has.
    public var names: [String] = []

    public static let all: [AppKind] = [
        AppKind(
            id: "cleaning", title: "Mac cleaning",
            words: ["cleaning", "clean", "cleaner", "cleaners", "cleanup", "cleans", "uninstaller", "uninstallers"],
            nouns: ["cleaners"],
            names: [
                "cleaner", "cleanmymac", "clean my mac", "clean master", "cleanup", "daisydisk", "omnidisksweeper", "grandperspective",
                "onyx", "gemini 2", "mangodisk", "disk diet", "sensei",
                "tencent lemon", "puremac", "macdirstat", "opendisk", "peel", "disk inventory", "uninstaller", "maccleanse", "mackeeper",
                "disk drill", "duplicate",
            ]),
        AppKind(
            id: "design", title: "design",
            words: ["design", "designer", "designers", "designing", "graphics", "graphic", "drawing", "illustration"],
            categories: ["design"], types: ["graphics-design"]),
        AppKind(
            id: "developer", title: "developer",
            words: [
                "developer", "developers", "development", "developing", "coding", "code", "programming", "programmer", "programmers", "dev",
            ],
            categories: ["developer-tools"], types: ["developer-tools"]),
        AppKind(
            id: "games", title: "game", words: ["games", "game", "gaming", "playing"], nouns: ["games"], categories: ["games"],
            types: [
                "games", "action-games", "adventure-games", "arcade-games", "board-games", "card-games", "casino-games", "dice-games",
                "educational-games", "family-games", "kids-games", "music-games", "puzzle-games", "racing-games", "role-playing-games",
                "simulation-games", "sports-games", "strategy-games", "trivia-games", "word-games",
            ]),
        AppKind(
            id: "browsers", title: "browser", words: ["browser", "browsers", "browsing"], nouns: ["browsers"], categories: ["browsers"]),
        AppKind(
            id: "music", title: "music", words: ["music", "audio", "sound", "musicians"], categories: ["music"], types: ["music"]),
        AppKind(id: "video", title: "video", words: ["video", "videos", "movie", "movies"], categories: ["video"], types: ["video"]),
        AppKind(
            id: "chat", title: "chat",
            words: ["chat", "chatting", "messaging", "messenger", "messengers", "communication", "calls", "meetings"],
            categories: ["communication"], types: ["social-networking"]),
        AppKind(
            id: "finance", title: "finance", words: ["finance", "money", "trading", "crypto", "budgeting", "banking"],
            categories: ["finance"], types: ["finance"]),
        AppKind(id: "security", title: "security", words: ["security", "privacy", "vpn", "antivirus"], categories: ["security"]),
        AppKind(id: "cloud", title: "cloud storage", words: ["cloud", "sync", "syncing"], categories: ["cloud"]),
        AppKind(
            id: "education", title: "education", words: ["education", "learning", "studying", "school", "science"],
            categories: ["education"], types: ["education", "reference"]),
    ]

    /// Whether an app is of this kind. `category` is Homebrew's sorted list's, `type` what the app says of itself
    /// (`LSApplicationCategoryType`, without its prefix).
    public func holds(_ app: InstalledApp, category: String?, type: String?) -> Bool {
        if let category, categories.contains(category) { return true }
        if let type, types.contains(type) { return true }
        let name = app.name.lowercased()
        return names.contains { name.contains($0) }
    }
}
