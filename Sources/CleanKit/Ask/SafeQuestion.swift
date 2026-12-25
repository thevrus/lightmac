// "What can I delete safely?" in any wording. The words alone decide it, before the on-device model has a say: the
// model once read it as "explain this item" and answered with the items that are not safe.
import Foundation

enum SafeQuestion {
    /// Asks what could go, and names nothing of its own: "what can I throw away", "help me free up space",
    /// "anything safe to remove". "Is DerivedData safe to delete?" is about that item, so it is not one.
    static func asked(_ question: String, _ tools: AskTools) -> Bool {
        guard isOpen(question) else { return false }
        guard !isAboutChange(question) else { return false }
        let known = names(tools)
        return AskRouter.knownTool(question) == nil && !own(question).contains { known.contains($0) }
    }

    /// What grew, or what a fresh Mac would not have, is the question itself. Whole words: "to increase space",
    /// "files I haven't changed in years" and "refresh my Mac" only say what the cleaning is for.
    private static func isAboutChange(_ question: String) -> Bool {
        let q = AskRouter.padded(question)
        return [
            "grew", "grow", "grown", "growing", "since last", "since the last", "changed since", "what changed", "what has changed",
            "bigger than", "what's new", "what is new", "leftover", "leftovers", "left over", "score", "fresh mac", "fresh install",
            "fresh score",
        ].contains { q.contains(" \($0) ") }
    }

    /// Asks to remove something, without saying what: an open question, or one with no word of its own.
    static func isOpen(_ question: String) -> Bool {
        let q = AskRouter.padded(question)
        guard wantsRemoval(q), !question.contains("/"), !question.contains("~") else { return false }
        return own(question).isEmpty || open.contains { q.contains(" \($0) ") }
    }

    /// Asks to remove something in words that name nothing at all: "what can I throw away", never "how do I clear my throat".
    static func isPlain(_ question: String) -> Bool { wantsRemoval(AskRouter.padded(question)) && own(question).isEmpty }

    /// "What can I delete to free up memory" asks for files. "Can I delete Chrome's cache to save memory" names one
    /// thing, and is told what that does for memory.
    static func isForMemory(_ question: String) -> Bool {
        let q = AskRouter.padded(question)
        return isOpen(question) && ["delete", "remove", "throw away", "get rid"].contains { q.contains(" \($0) ") }
            && !["ram", "process", "processes"].contains { q.contains(" \($0) ") }
    }

    /// Deleting files to make the Mac faster, not a question about what runs.
    static func isForSpeed(_ q: String) -> Bool {
        func has(_ words: [String]) -> Bool { words.contains { q.contains(" \($0) ") } }
        return has(["delete", "remove", "clean", "clean up", "throw away", "get rid"])
            && has(["faster", "speed up", "slow", "slowing", "sluggish", "performance"])
            && !has(["process", "processes", "cpu", "cpus", "processor", "fan", "fans", "running"])
    }

    static func wantsRemoval(_ q: String) -> Bool { removal.contains { q.contains(" \($0) ") } }

    /// Whether an open question still means this item. A name any such question could use ("Trash", "Logs") counts
    /// only when it is pointed at: "the Trash", "my logs", not "what trash can I delete".
    static func points(at name: String, in question: String) -> Bool {
        guard own(name).isEmpty else { return true }
        let q = AskRouter.padded(question), n = AskRouter.padded(name)
        return [" the", " my", " is"].contains { q.contains($0 + n) }
    }

    private static let removal = [
        "delete", "deleting", "deleted", "remove", "removing", "removed", "clean", "cleaning", "cleaned", "cleanup", "clear", "clearing",
        "safe", "safely", "erase", "wipe", "purge", "trash", "bin", "junk", "reclaim", "recover", "discard", "ditch", "toss", "dump",
        "throw away", "throw out", "throw", "get rid", "getting rid", "free up", "free space", "free some", "free more", "freeing",
        "make space", "make room", "make some space", "make some room", "make more space", "more space", "save space", "lose",
        "don't need", "dont need", "do not need", "no longer need", "not needed", "unneeded", "unnecessary", "useless", "do without",
        "live without", "can go", "could go", "should go", "more storage", "free storage", "more room", "not need", "don't i need",
        "garbage", "clutter", "crap", "rubbish",
    ]

    private static let open = [
        "what", "what's", "whats", "which", "anything", "something", "everything", "how", "where", "help", "stuff", "things", "some",
    ]

    /// Words such a question uses that name no item.
    private static let common = Set(
        (removal + open).flatMap { $0.split(separator: " ").map(String.init) } + [
            "a", "about", "actually", "again", "all", "am", "an", "and", "any", "app", "application", "applications", "apps", "are",
            "around", "as", "at", "be", "best", "big", "biggest", "bit", "but", "by", "cache", "caches", "can", "could", "computer",
            "data", "disk", "do", "does", "don't", "dont", "drive", "easily", "easy", "else", "extra", "fast", "file", "files", "folder",
            "folders", "for", "from", "full", "gb", "gigabytes", "give", "go", "good", "got", "hard", "have", "harm", "here", "hi", "i",
            "i'm", "if", "im", "in", "instead", "is", "isn't", "it", "item", "items", "just", "kind", "know", "large", "largest", "least",
            "left", "let", "library", "like", "list", "log", "logs", "mac", "macbook", "machine", "many", "may", "me", "most", "much",
            "must", "my", "need", "needed", "no", "not", "now", "of", "off", "ok", "okay", "old", "on", "one", "ones", "or", "out",
            "please", "problem", "quick", "quickly", "really", "right", "risk", "room", "running", "should", "show", "so", "space",
            "ssd", "still", "storage", "suggest", "system", "tell", "temp", "temporary", "than", "that", "the", "their", "them", "then",
            "there", "these", "they", "thing", "this", "to", "today", "try", "unused", "up", "use", "used", "using", "want", "way",
            "ways", "we", "will", "with", "without", "won't", "worry", "worrying", "would", "you", "your",
        ])

    private static func own(_ text: String) -> [String] {
        AskRouter.padded(text).split(separator: " ").map(String.init).filter { $0.count > 1 && !common.contains($0) }
    }

    /// The words of the names, folders and rules Ask knows. Whole words only: "update" is not "com.x.updater".
    private static func names(_ tools: AskTools) -> Set<String> {
        var out = Set<String>()
        for item in tools.items {
            for text in [item.name, (item.path as NSString).lastPathComponent] {
                out.formUnion(own(text))
                out.insert(text.lowercased())
            }
        }
        for rule in tools.context.rules { out.formUnion(own(rule.name)) }
        return out
    }
}
