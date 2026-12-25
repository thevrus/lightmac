// Which facts a question needs, told by its words, before any model sees it. Live questions
// (CPU, memory, battery, apps) read only the facts they need; questions about the disk go to the
// scan; anything else is told plainly that Ask cannot answer it, never handed an unrelated report.
import Foundation

public enum FactTopic: String, Sendable, CaseIterable, Codable {
    case cpu, memory, energy, network, gpu, temperature, battery, sleep, heaviestApps, unusedApps, system

    public var needs: Set<FactSet> {
        switch self {
        case .cpu, .memory: [.processes, .system]
        case .energy: [.processes, .power]
        // Network and GPU per app exist only in the Activity readers, which take no FactSet.
        case .network, .gpu: []
        case .temperature: [.system]
        case .battery, .sleep: [.power]
        case .heaviestApps, .unusedApps: [.apps]
        case .system: [.system, .power]
        }
    }

    /// Topics whose words are specific enough to beat a named tool or a disk question.
    public var isStrong: Bool { [.cpu, .memory, .energy, .network, .gpu, .temperature, .battery, .sleep].contains(self) }
}

/// One group of live facts, read with one call of `MacFactsProvider`.
public enum FactSet: String, Sendable, CaseIterable, Codable { case processes, power, apps, system }

public enum AskRoute: Sendable, Equatable {
    case smallTalk
    case facts([FactTopic])
    /// What apps use now (CPU, memory, energy), from the Activity screen's readers, in the order asked.
    case activity([FactTopic])
    /// A tool the scan knows ("xcode", "rust"): the answer is about its items only.
    case subject(String)
    case scan
    /// "What is System Data", "where did my space go": the System Data breakdown.
    case systemData
    /// "What starts with my Mac", "login items": the list of what launches at login or runs in the background.
    case startup
    /// "Do I have duplicate files": files saved more than once, from the Duplicates finder.
    case duplicates
    /// "Homebrew services", "is postgres running": what Homebrew keeps running in the background.
    case brewServices
    /// "AirPods battery status?", "my keyboard battery": a named accessory's charge, never this Mac's battery.
    case accessories
    /// "Do I have Spotify installed", "how big is Google Chrome": one installed app's size and last use.
    case appInfo(query: String, askInstalled: Bool)
    /// "What Mac do I have", "what macOS version is this": model, chip and system version.
    case identity
    /// "Any updates available", "what's outdated": what is behind its newest version.
    case updates
    /// "What did I delete last", "undo my last clean": what LightMac already moved, from the journal.
    case history
    /// "Give me a full checkup", "what should I do next": every list Ask knows, in one answer.
    case checkup
    /// Not about this Mac: said plainly.
    case notAnswerable
}

public enum AskRouter {
    /// The whole decision. `tools` is the snapshot, so a question that names an item goes to the scan.
    /// In order: a task is refused unless it asks for cleanup; a strong live topic (CPU, memory,
    /// energy, battery, sleep) is read live; then a named item, a named tool and a folder go to the
    /// scan before any weaker live topic (apps, disk state, the Mac in general).
    public static func route(_ question: String, tools: AskTools, excludingAppInfo: Bool = false) -> AskRoute {
        if RuleAsker.smallTalk(question) != nil { return .smallTalk }
        let q = padded(question)
        // Before cleanup words: "delete my duplicate files" is about duplicates, not the scan.
        // Only when the app has the Duplicates tool: without it the question goes on like any other.
        if asksDuplicates(q) && tools.context.duplicates != nil { return .duplicates }
        if asksCheckup(q) { return .checkup }
        let cleanup = mentionsCleanup(q) || SafeQuestion.isPlain(question)
        // "Write me a python script" is a task, not a question about this Mac. Cleanup words win:
        // "make space" and "fix my full disk" are questions about it.
        if !cleanup && isTask(question) { return .notAnswerable }
        let topics = topics(question)
        // A named accessory's battery is that accessory's: "airpods battery", "keyboard battery". Before the live
        // battery topic below can take the question; this Mac's battery, asked for too by name, joins the answer.
        if AccessoriesAnswer.asked(q) { return .accessories }
        // This Mac itself, what is behind, and what was already moved: each has its own reader, and the scan
        // would answer a different question than the one asked.
        if IdentityAnswer.asked(q) { return .identity }
        if UpdatesAnswer.asked(q) { return .updates }
        if HistoryAnswer.asked(q) { return .history }
        if !cleanup && BrewServicesAnswer.asked(q) && !namesProblemOrResource(q) { return .brewServices }
        // What launches at login, before "running", "processes" or "apps" read as live facts. A question whose
        // subject is a problem or a resource ("slow at startup", "background items using my battery") stays live.
        if asksStartup(q) && !namesProblemOrResource(q) { return .startup }
        // Space macOS does not explain: before "system" reads as the Mac's state and "space" as the scan.
        if asksSystemData(q) { return .systemData }
        // A named installed app in so many words; the answer falls through to the scan when no such app exists.
        if !excludingAppInfo, let app = appInfo(q) { return .appInfo(query: app.query, askInstalled: app.askInstalled) }
        // "Why is my disk full and my Mac slow": the disk part needs the scan, and a CPU sample
        // alone would answer half the question, so the scan answers it.
        // "What can I delete to make my Mac faster" asks about files too; a CPU sample names none.
        let filesForSpeed = topics == [.cpu] && SafeQuestion.isForSpeed(q) || topics == [.memory] && SafeQuestion.isForMemory(question)
        if topics.contains(where: \.isStrong) && !mentionsDiskSpace(q) && !filesForSpeed { return live(topics, q) }
        let storage = cleanup || mentionsStorage(question)
        let aboutIt = storage || asksAboutSomething(question)
        // An item named by its path or full name is the most exact match.
        if RuleAsker(context: tools.context).named(question, tools) != nil { return .scan }
        if aboutIt, let tool = subject(question, tools: tools) { return .subject(tool) }
        // "Tell me about Gradle caches": what the rule says, before "the scan found none of it".
        let explained = RuleAsker.intent(question) == .explain && RuleAsker(context: tools.context).explain(question, tools) != nil
        if explained { return .scan }
        if aboutIt, let tool = knownTool(question) { return .subject(tool) }
        if namesFolder(question) { return .scan }
        // "What's running right now", "what uses the most resources": every Activity number, after a named tool had
        // its turn ("what's running in the background from Homebrew" is Homebrew's).
        if asksActivity(q) && !mentionsDiskSpace(q) { return .activity([.cpu, .memory, .energy]) }
        if topics.contains(.heaviestApps) || topics.contains(.unusedApps) { return .facts(topics) }
        // "How much space is left" is the disk's state; "how much space can I free" is the scan's.
        if asksDiskState(q) && !asksToFree(q) { return .facts([.system]) }
        if storage { return .scan }
        if topics.contains(.system) { return .facts(topics) }
        return .notAnswerable
    }

    /// A live question about what apps use now (CPU, memory, energy) goes to Activity's readers; one that also asks
    /// about the battery's state, sleep or the Mac in general stays with the live facts. Slowness is CPU or memory, so a
    /// "slow" question that names neither gets both.
    static func live(_ topics: [FactTopic], _ q: String) -> AskRoute {
        guard !topics.isEmpty, topics.allSatisfy(ActivityAnswer.topics.contains) else { return .facts(topics) }
        let slow = ["slow", "slower", "slowing", "sluggish", "lag", "laggy", "lagging", "faster", "speed up", "performance"]
            .contains { q.contains(" \($0) ") }
        if topics == [.cpu] && slow && !["cpu", "processor", "cpus", "cores"].contains(where: { q.contains(" \($0) ") }) {
            return .activity([.cpu, .memory])
        }
        return .activity(topics)
    }

    /// What runs now, or what uses the Mac's resources, without naming CPU, memory or energy.
    static func asksActivity(_ q: String) -> Bool {
        [
            "what is running", "what's running", "whats running", "what apps are running", "which apps are running",
            "what programs are running", "running apps", "running programs", "running processes", "processes are running",
            "activity monitor", "resources", "resource hog", "resource hogs",
        ].contains { q.contains(" \($0) ") }
    }

    /// Words of cleanup and disk space. They beat both a leading verb and any weak live topic.
    static func mentionsCleanup(_ q: String) -> Bool {
        [
            "disk", "space", "storage", "delete", "deleting", "free", "freeing", "reclaim", "clean", "cleaning", "cleanup",
            "clean up", "remove", "removing", "safe", "safely", "full", "trash", "junk", "get rid",
        ].contains { q.contains(" \($0) ") }
    }

    /// A checkup in so many words. "How is my Mac doing" stays the health question it always was.
    static func asksCheckup(_ q: String) -> Bool {
        [
            "checkup", "health check", "what should i do next", "what to do next", "what should i do",
            "do next", "next steps", "check my mac over", "look over my mac", "overall health of my mac",
            "how healthy is my mac",
        ].contains { q.contains(" \($0) ") }
    }

    /// System Data, "Other" storage, purgeable space, local snapshots, or space gone missing.
    static func asksSystemData(_ q: String) -> Bool {
        // "What other data can I delete" is a cleaning question for the scan, not this read-only breakdown.
        let deleting = ["delete", "remove", "clean", "get rid", "free up", "erase"].contains { q.contains(" \($0) ") }
        let named =
            [
                "system data", "other storage", "purgeable", "local snapshots", "local snapshot", "apfs snapshots",
                "time machine snapshots",
            ].contains { q.contains(" \($0) ") } || (q.contains(" other data ") && !deleting)
        // "Where did my space go", "where has all my storage gone", "where is all my free space going".
        // Not "where do downloads go on disk": the space itself must be what went.
        let space = [
            "my space", "my storage", "my disk space", "my free space", "all my space", "all my storage", "all my disk space",
            "all my free space", "the space", "the storage", "my gb", "my gigabytes", "all the space",
        ].contains { q.contains(" \($0) ") }
        let went = [" go ", " gone ", " going ", " went "].contains(where: q.contains)
        return named || (q.contains(" where ") && space && went)
    }

    static func asksDuplicates(_ q: String) -> Bool {
        [
            "duplicate", "duplicates", "duplicated", "duplicate files", "same file twice", "identical files", "double files",
            "copies of my files", "file copies", "dupes",
        ].contains { q.contains(" \($0) ") }
    }

    /// A named installed app asked about in so many words: whether it is installed, how big it is, when it was last
    /// opened. `q` is `padded`. The query is the name as asked; `askInstalled` marks "do I have X" questions, where
    /// "no such app" is the answer rather than a fallthrough. A thing, not an app (the disk, System Data,
    /// Application Support, the Trash), is never taken for one: "how big is my disk" keeps its route.
    static func appInfo(_ q: String) -> (query: String, askInstalled: Bool)? {
        func wordsAfter(_ phrase: String) -> [String]? {
            guard let range = q.range(of: " \(phrase) ") else { return nil }
            return q[range.upperBound...].split(separator: " ").map(String.init)
        }
        let stop: Set<String> = ["installed", "install", "please", "my", "the", "a", "an", "is", "it", "on", "this"]
        func name(from words: [String]) -> String? {
            if q.contains(" application support ") { return nil }
            let kept = words.filter { !stop.contains($0) }
            guard !kept.isEmpty else { return nil }
            let things: Set<String> = [
                "disk", "storage", "space", "system", "data", "trash", "folder", "snapshots", "snapshot", "mac", "macbook",
            ]
            if kept.allSatisfy(things.contains) { return nil }
            return kept.joined(separator: " ")
        }
        if let after = wordsAfter("do i have"), let found = name(from: after) { return (found, true) }
        if let after = wordsAfter("have i got"), let found = name(from: after) { return (found, true) }
        if q.contains(" installed "), let after = wordsAfter("is") {
            let between = Array(after.prefix(while: { $0 != "installed" }))
            if let found = name(from: between) { return (found, true) }
        }
        for verb in ["open", "opened", "use", "used"] {
            if let after = wordsAfter("last \(verb)"), let found = name(from: after) { return (found, false) }
        }
        for phrase in ["how big is", "how large is", "size of"] {
            if let after = wordsAfter(phrase), let found = name(from: after) { return (found, false) }
        }
        return nil
    }

    static func asksStartup(_ q: String) -> Bool {
        [
            "starts with my mac", "start with my mac", "starts with the mac", "start with the mac", "starting with my mac",
            "at startup", "at start up", "on startup", "at login", "at log in", "on login", "at boot", "login item", "login items",
            "log in items", "startup item", "startup items", "startup apps", "startup programs", "launch agent", "launch agents",
            "launch daemon", "launch daemons", "launchagents", "launchdaemons", "background items", "start automatically",
            "starts automatically", "open automatically", "opens automatically", "when my mac starts", "when my mac boots",
            "when i log in", "when i login",
        ].contains { q.contains(" \($0) ") }
    }

    /// A problem or a resource as the subject: slowness, heat, fans, battery, energy, memory, CPU. Generic words
    /// ("running", "processes", "background", "apps") are not one.
    static func namesProblemOrResource(_ q: String) -> Bool {
        [
            "slow", "slower", "slowly", "sluggish", "lag", "laggy", "hot", "heat", "overheating", "fan", "fans", "battery",
            "drain", "drains", "draining", "energy", "memory", "ram", "cpu", "processor",
        ].contains { q.contains(" \($0) ") }
    }

    /// The disk's space itself (not a cache, not RAM): "disk", "space", "storage", "full".
    static func mentionsDiskSpace(_ q: String) -> Bool {
        ["disk", "space", "storage", "full", "drive", "ssd"].contains { q.contains(" \($0) ") }
    }

    /// Asks to free or delete something, not how the disk stands. "Free space" and "disk is free"
    /// describe the disk; they ask to free nothing.
    static func asksToFree(_ q: String) -> Bool {
        let described = q.replacingOccurrences(of: " free space ", with: " space ").replacingOccurrences(of: " is free ", with: " ")
        return ["free", "freeing", "delete", "deleting", "clean", "cleaning", "reclaim", "remove", "safe", "safely", "get rid"]
            .contains { described.contains(" \($0) ") }
    }

    /// The disk's size and free space now, which the system facts hold.
    static func asksDiskState(_ q: String) -> Bool {
        [
            "space left", "space is left", "space remaining", "left on my disk", "left on my mac", "capacity of my disk",
            "disk capacity", "size of my disk", "disk size", "how much space do i have", "disk free", "how much free space",
            "free space left", "free space do i have", "free space on my", "disk is free",
        ].contains { q.contains(" \($0) ") }
    }

    /// A folder or a path: "my programming folder", "Application Support", "~/Library".
    static func namesFolder(_ question: String) -> Bool {
        if question.contains("/") || question.contains("~") { return true }
        let q = padded(question)
        return [
            "folder", "folders", "directory", "directories", "application support", "library", "downloads", "documents", "desktop",
        ].contains { q.contains(" \($0) ") }
    }

    /// A request to make something (code, text, a translation) rather than a question about this Mac.
    static func isTask(_ question: String) -> Bool {
        let verbs: Set<String> = [
            "write", "compose", "generate", "create", "draft", "translate", "summarize", "summarise", "code", "build", "make",
            "give", "tell", "sing", "draw", "calculate", "convert", "fix", "debug", "implement",
        ]
        let words = padded(question).split(separator: " ").map(String.init)
        guard let first = words.first(where: { !["please", "can", "could", "you", "would", "pls", "hey"].contains($0) }) else {
            return false
        }
        if first == "tell" || first == "give" {
            // "tell me about Xcode" and "give me the biggest apps" are questions; "tell me a joke" is not.
            return padded(question).contains(" a joke ") || padded(question).contains(" a story ") || padded(question).contains(" a poem ")
        }
        return verbs.contains(first) && !padded(question).contains(" my mac ")
    }

    /// Words that ask about a thing rather than ask for a task.
    static func asksAboutSomething(_ question: String) -> Bool {
        let q = padded(question)
        return [
            "keep", "stuff", "need", "needed", "should", "worth", "what", "what's", "whats", "why", "how much", "how big", "size",
            "is", "are", "does", "explain", "about", "use", "using", "used",
        ].contains { q.contains(" \($0) ") }
    }

    /// The text of a question as words, lowercased, with spaces around it so " word " matches whole words.
    static func padded(_ question: String) -> String {
        let words = question.lowercased().replacingOccurrences(of: "’", with: "'")
            .split { !$0.isLetter && !$0.isNumber && $0 != "'" }
        return " " + words.joined(separator: " ") + " "
    }

    public static func topics(_ question: String) -> [FactTopic] {
        let q = padded(question)
        // Whole words and phrases only.
        func has(_ words: [String]) -> Bool { words.contains { q.contains(" \($0) ") } }
        var out: [FactTopic] = []
        // "Application Support" is a folder, not an app.
        let app =
            has(["app", "apps", "application", "applications", "program", "programs", "software"]) && !has(["application support"])
        // A weak word ("hot", "busy", "running", "charge") counts only next to one of these.
        let aboutTheMac = has(["mac", "macbook", "computer", "laptop", "system", "cpu", "processor", "fan", "fans"])

        // Apps on disk: the heaviest, and the ones not used.
        if app {
            if has([
                "dont use", "don't use", "do not use", "don't i use", "dont i use", "do i not use", "not use", "not used", "never use",
                "never used", "unused", "havent used",
                "haven't used", "have not used", "never opened", "never open", "rarely", "forgot", "forgotten", "last used",
                "last opened", "stopped using",
            ]) {
                out.append(.unusedApps)
            } else if has([
                "heaviest", "biggest", "largest", "big", "huge", "size", "sizes", "most space", "takes the most", "take the most",
                "taking the most", "space", "disk",
            ]), !has(["memory", "ram", "cpu", "battery", "energy", "power"]) {
                out.append(.heaviestApps)
            }
        }

        // The sleep image is a file on disk, not sleep.
        let sleepWords =
            has([
                "sleep", "asleep", "awake", "insomnia", "prevent sleep", "preventing sleep", "keeps my mac awake", "wont sleep",
                "won't sleep",
            ]) && !has(["sleep image", "sleepimage"])
        let drain = has([
            "drain", "draining", "drains", "killing my battery", "kills my battery", "eating my battery", "eats my battery",
            "energy", "power hungry", "power hog", "battery hog", "using the battery", "using my battery", "uses the battery",
            "uses my battery", "using battery", "battery usage", "battery life", "save battery", "saving battery",
            "save my battery", "use less battery", "uses less battery",
        ])
        if drain || (has(["battery"]) && has(["which", "what", "who"]) && has(["app", "apps", "process", "processes"])) {
            out.append(.energy)
        } else if has(["battery", "batteries", "charging", "charged", "cycle count", "plugged in", "unplugged"])
            || (has(["charge"]) && has(["battery", "mac", "macbook", "laptop"]))
        {
            // "capacity" and "cycles" alone are not the battery's: "the capacity of my disk".
            out.append(.battery)
        }
        if sleepWords { out.append(.sleep) }

        // "What's using my network": per-app rates only the Activity readers measure. A download asked about as a
        // folder to clean ("delete my downloads") has no using/speed word next to it and stays the scan's.
        // "Brew downloading in the background" is Homebrew's work, not a per-app network question.
        let brewWork = has(["brew", "homebrew"])
        let networkWords =
            has(["network", "internet", "bandwidth", "wifi", "ethernet", "connection"])
            || (!brewWork && has(["downloading", "uploading"]))
            || (has(["download", "downloads", "upload", "uploads"]) && has(["speed", "using", "usage", "rate", "slow", "slowing", "fast"]))
        if networkWords { out.append(.network) }
        if has(["gpu", "graphics"]) { out.append(.gpu) }
        // Temperature asked for in so many words; a hot, loud Mac stays the CPU question it was.
        let explicitTemperature = has(["temperature", "temperatures", "thermal"]) || q.contains(" how hot ")
        if explicitTemperature { out.append(.temperature) }

        let memoryWords = has(["memory", "ram", "swap", "swapping", "memory pressure"])
        if has([
            "cpu", "processor", "cpus", "cores", "slow", "slowing", "sluggish", "laggy", "lag", "lagging", "fan", "fans", "heating",
            "overheating", "faster", "speed up", "performance",
        ]) || (has(["process", "processes"]) && !memoryWords)
            || (has(["hot", "heat", "busy", "load", "running", "hog", "hogging"]) && aboutTheMac && !explicitTemperature)
        {
            out.append(.cpu)
        }
        if memoryWords { out.append(.memory) }
        if has([
            "uptime", "restart", "restarted", "reboot", "rebooted", "been on", "been running", "how is my mac", "how's my mac",
            "hows my mac", "mac doing", "mac health", "health of my mac", "status of my mac", "mac status", "load average",
        ]), !out.contains(.battery) {
            out.append(.system)
        }
        var seen = Set<FactTopic>()
        return out.filter { seen.insert($0).inserted }
    }

    static func mentionsStorage(_ question: String) -> Bool {
        let q = padded(question)
        let words = [
            "disk", "space", "storage", "full", "file", "files", "folder", "folders", "cache", "caches", "delete", "deleting",
            "clean", "cleaning", "free", "freeing", "remove", "removing", "trash", "junk", "scan", "big", "bigger", "biggest",
            "large", "largest", "huge", "gb", "mb", "tb", "download", "downloads", "safe", "grew", "grow", "grown", "growing",
            "changed", "fresh", "leftover", "leftovers", "reclaim", "get rid", "taking up", "takes up", "using up", "library",
            "logs",
        ]
        return words.contains { q.contains(" \($0) ") }
    }

    /// Tool names people use, mapped to the first part of the rule ids that cover them.
    static let toolAliases: [String: [String]] = [
        "xcode": ["xcode", "simulator"], "simulator": ["simulator"], "simulators": ["simulator"], "ios": ["simulator", "xcode"],
        "rust": ["rust"], "cargo": ["rust"], "rustup": ["rust"], "node": ["node", "pnpm"], "npm": ["node"], "nodejs": ["node"],
        "yarn": ["node"], "pnpm": ["pnpm"], "bun": ["node"], "docker": ["docker"], "python": ["python"], "pip": ["python"],
        "conda": ["python"], "gradle": ["gradle", "jvm"], "android": ["android"], "java": ["jvm"], "maven": ["jvm"],
        "homebrew": ["brew"], "brew": ["brew"], "ollama": ["ollama", "ai"], "jetbrains": ["jetbrains"], "unity": ["unity"],
        "flutter": ["flutter", "dart"], "dart": ["dart"], "ruby": ["ruby"], "golang": ["go"], "swift": ["swift"],
        "claude": ["claude"], "codex": ["codex"], "terraform": ["terraform"], "browser": ["browser"], "chrome": ["browser"],
        "safari": ["browser"], "firefox": ["browser"], "vscode": ["editor"], "cursor": ["editor"],
    ]

    /// The tool a question names, when the scan has items of it. The answer is then about those items
    /// only: "should I keep my Xcode stuff" is answered with Xcode's items, never the biggest of the rest.
    static func subject(_ question: String, tools: AskTools) -> String? {
        let q = padded(question)
        for word in q.split(separator: " ").map(String.init) where toolAliases[word] != nil {
            if !items(of: word, tools: tools).isEmpty { return word }
        }
        return nil
    }

    /// A tool name in the question, whether or not the scan found any of it.
    static func knownTool(_ question: String) -> String? {
        padded(question).split(separator: " ").map(String.init).first { toolAliases[$0] != nil }
    }

    /// The items of a tool, biggest first: by the first part of the rule id, or a whole word of the item's name.
    static func items(of tool: String, tools: AskTools) -> [Item] {
        let prefixes = Set(toolAliases[tool] ?? [tool])
        return tools.items.filter { item in
            let prefix = item.rule.split(separator: ".").first.map(String.init)?.lowercased() ?? ""
            if prefixes.contains(prefix) || prefixes.contains(item.rule.lowercased()) { return true }
            return padded(item.name).contains(" \(tool) ")
        }.sorted { $0.bytes > $1.bytes }
    }
}

// MARK: - Answers from live facts

/// Writes answers from live facts. Every number in the answer is in the facts block beside it.
public struct FactsAnswerer: Sendable {
    public var facts: (any MacFactsProvider)?
    /// For the time of the sample in words; tests pass UTC.
    public var timeZone: TimeZone
    /// Apps not opened for this many days count as not used, when no span is passed.
    public static let unusedDays = 90
    /// The span in force for this answerer: the caller's pick (Settings in the app), else the default above.
    public var unusedSpan: Int

    public init(facts: (any MacFactsProvider)?, timeZone: TimeZone = .current, unusedSpan: Int = FactsAnswerer.unusedDays) {
        self.facts = facts
        self.timeZone = timeZone
        self.unusedSpan = unusedSpan
    }

    init(context: AskContext) { self.init(facts: context.facts, unusedSpan: context.unusedSpan) }

    /// What was read for one question. Each group is read once, and only when a topic needs it.
    public struct Gathered: Sendable {
        public var processes: ProcessFacts?
        public var power: PowerFacts?
        public var apps: AppFacts?
        public var system: SystemFacts?
        /// Which groups were asked for, so "could not be read" is told from "not asked".
        public var asked: Set<FactSet>
    }

    public func gather(_ topics: [FactTopic]) async -> Gathered? {
        guard let facts else { return nil }
        let needs = topics.reduce(into: Set<FactSet>()) { $0.formUnion($1.needs) }
        // The groups run at the same time: the process sample takes about a second on its own.
        async let p = needs.contains(.processes) ? facts.processes() : nil
        async let w = needs.contains(.power) ? facts.power() : nil
        async let a = needs.contains(.apps) ? facts.apps() : nil
        async let s = needs.contains(.system) ? facts.systemState() : nil
        return Gathered(processes: await p, power: await w, apps: await a, system: await s, asked: needs)
    }

    public func answer(_ topics: [FactTopic], question: String) async -> AskAnswer {
        guard let got = await gather(topics) else {
            return AskAnswer(
                text: "Live facts about this Mac (CPU, memory, battery, apps) are not available here.", items: [], source: .rules)
        }
        return write(topics, got, question: question)
    }

    /// The answer and its facts block, from what was gathered. Pure: tests call it with fakes.
    public func write(_ topics: [FactTopic], _ got: Gathered, question: String) -> AskAnswer {
        var parts: [String] = []
        var next: AskNextStep?
        for topic in topics {
            switch topic {
            case .cpu: parts.append(cpu(got, question))
            case .memory: parts.append(memory(got, question))
            case .energy: parts.append(energy(got, question))
            // Without Activity's readers these cannot be read here; said so, never guessed.
            case .network: parts.append("I could not read per-app network use here. The Status screen shows it live.")
            case .gpu: parts.append("I could not read per-app GPU use here. The Status screen shows it live.")
            case .temperature: parts.append(temperature(got.system))
            case .battery: parts.append(battery(got.power))
            case .sleep: parts.append(sleep(got.power))
            case .heaviestApps:
                parts.append(heaviest(got.apps))
                if got.apps?.apps.isEmpty == false { next = .uninstall }
            case .unusedApps:
                parts.append(unused(got.apps))
                if got.apps?.apps.isEmpty == false { next = .uninstall }
            case .system: parts.append(machine(got))
            }
        }
        return AskAnswer(text: parts.joined(separator: "\n\n"), items: [], source: .rules, facts: block(got), next: next)
    }

    // MARK: Topics

    func cpu(_ got: Gathered, _ question: String) -> String {
        guard let p = got.processes else { return "I could not read what is running just now, so I cannot say what uses the processor." }
        let busy = p.cpuBusy ?? got.system?.cpuBusy
        let cores = Double(max(1, got.system?.cores ?? ProcessInfo.processInfo.activeProcessorCount)) * 100
        let top = Array(p.rows.filter(Self.isUserApp).sorted { $0.cpu > $1.cpu }.prefix(3)).filter {
            $0.cpu / cores >= ActivityAnswer.quietCPU
        }
        let verdict: String
        switch busy {
        case let b? where b >= 0.75: verdict = "Your Mac is working hard right now."
        case let b? where b >= 0.4: verdict = "Your Mac is moderately busy right now."
        case .some: verdict = "Your Mac isn't working hard right now."
        case nil:
            verdict = top.isEmpty ? "Nothing is using much of the processor right now." : "Here is what uses the most processing power."
        }
        var points = top.map { "\($0.name): \(pct($0.cpu / cores)) of the processor" }
        if let named = named(p, question, { "\(pct($0.cpu / cores)) of the processor, \(ActivityAnswer.gb($0.memoryBytes)) of memory" }) {
            points.insert(named, at: 0)
        }
        points = ActivityAnswer.merged(points)
        var notes: [String] = []
        if let heat = got.system?.heat, heat != .nominal { notes.append("Your Mac is running warm.") }
        return ActivityAnswer.compose(verdict, points, notes)
    }

    func memory(_ got: Gathered, _ question: String) -> String {
        var notes: [String] = []
        // "Can I delete Chrome's cache to save memory": a cache is a file, so deleting it frees no RAM.
        let q = AskRouter.padded(question)
        if ["cache", "caches", "cached"].contains(where: { q.contains(" \($0) ") }) {
            notes.append("A cache is on disk, not in memory: deleting it frees disk space, not memory.")
        }
        var verdict = "I could not tell how much memory is in use."
        var tight = false
        if let sys = got.system, let total = sys.memoryTotal, let used = sys.memoryUsed {
            tight = (sys.pressure.map { $0 != .normal } ?? (Double(used) / Double(max(total, 1)) > 0.9)) || (sys.swapUsed ?? 0) > 2 << 30
            let of = "\(ActivityAnswer.gb(used)) of \(ActivityAnswer.gb(total))"
            verdict = tight ? "Your Mac is short on memory: \(of) is in use." : "Memory is fine: \(of) is in use."
        }
        guard let p = got.processes else {
            notes.insert("I could not read what is running just now, so I cannot say which app uses the most.", at: 0)
            return ActivityAnswer.compose(verdict, [], notes)
        }
        let top = Array(p.rows.filter(Self.isUserApp).sorted { $0.memoryBytes > $1.memoryBytes }.prefix(3))
        var points = top.map { "\($0.name): \(ActivityAnswer.gb($0.memoryBytes)) of memory" }
        if tight, let first = top.first { notes.append("Quitting \(first.name) frees the most memory.") }
        if let named = named(p, question, { "\(ActivityAnswer.gb($0.memoryBytes)) of memory" }) { points.insert(named, at: 0) }
        points = ActivityAnswer.merged(points)
        return ActivityAnswer.compose(verdict, points, notes)
    }

    func energy(_ got: Gathered, _ question: String) -> String {
        var verdict: String
        var points: [String] = []
        let onBattery = got.power?.battery?.charge == .onBattery
        if let p = got.processes, !p.top(energy: 1).isEmpty {
            let total = p.rows.reduce(0) { $0 + ($1.energy ?? 0) }
            let top = Array(p.rows.filter(Self.isUserApp).sorted { ($0.energy ?? 0) > ($1.energy ?? 0) }.prefix(3)).filter {
                ($0.energy ?? 0) >= 1
            }
            if let first = top.first, total > 0 {
                verdict = "\(first.name) is using the most \(onBattery ? "battery" : "energy")."
                points = top.map { "\($0.name): \(pct(($0.energy ?? 0) / total)) of what apps use" }
            } else {
                verdict = "Nothing is using much energy right now."
            }
            if let named = named(
                p, question, { "\(pct(($0.energy ?? 0) / max(total, 1))) of what apps use, \(ActivityAnswer.gb($0.memoryBytes)) of memory" }
            ) {
                points.insert(named, at: 0)
            }
        } else {
            verdict = "I could not read energy use per app just now."
        }
        points = ActivityAnswer.merged(points)
        var notes: [String] = []
        if let b = batteryLine(got.power) { notes.append(b) }
        if let blockers = got.power?.blockers, !blockers.isEmpty {
            notes.append("Keeping the Mac awake: " + blockers.prefix(4).map(blocker).joined(separator: "; ") + ".")
        }
        return ActivityAnswer.compose(verdict, points, notes)
    }

    /// "Your battery is at 76%, not plugged in, 3 h 10 min left." Nil when there is nothing to say.
    func batteryLine(_ power: PowerFacts?) -> String? {
        guard let power else { return "I could not read the battery." }
        guard let b = power.battery else { return "This Mac has no battery: it runs on power only." }
        var bits: [String] = []
        if let c = b.chargePercent { bits.append("Your battery is at \(c)%") }
        if let state = b.charge { bits.append(state == .onBattery ? "not plugged in" : state.words.lowercased()) }
        switch power.timeRemaining {
        case .minutes(let m)?: bits.append("about \(Self.duration(minutes: m)) left")
        case .calculating?: bits.append("macOS is still estimating the time left")
        case .onPower?, nil: break
        }
        return bits.isEmpty ? nil : bits.joined(separator: ", ") + "."
    }

    func battery(_ power: PowerFacts?, short: Bool = false) -> String {
        guard let power else { return "I could not read the battery." }
        guard let b = power.battery else { return "This Mac has no battery: it runs on power only." }
        let verdict = batteryLine(power) ?? "I could not read the battery's state."
        var points: [String] = []
        if let h = b.healthPercent { points.append("Health: \(h)% of its original capacity") }
        if let cycles = b.cycles {
            points.append("Charge cycles: \(cycles)" + (b.designCycles.map { " (made for about \($0))" } ?? ""))
        }
        points.append("Condition: \(b.appleCondition ?? b.verdict.words)")
        return ActivityAnswer.compose(verdict, short ? [] : points, [])
    }

    func temperature(_ system: SystemFacts?) -> String {
        guard let heat = system?.heat else { return "I could not read the temperature." }
        return "Temperature: \(heat.words)."
    }

    func sleep(_ power: PowerFacts?) -> String {
        guard let blockers = power?.blockers else { return "I could not read what keeps the Mac awake." }
        guard !blockers.isEmpty else { return "Nothing is keeping the Mac awake right now: it can sleep when idle." }
        return "Keeping the Mac awake now: " + blockers.prefix(6).map(blocker).joined(separator: "; ") + "."
    }

    func heaviest(_ apps: AppFacts?) -> String {
        guard let apps, !apps.apps.isEmpty else { return "I could not read the installed apps." }
        let sized = apps.apps.filter { ($0.bytes ?? 0) > 0 }.sorted { ($0.bytes ?? 0) > ($1.bytes ?? 0) }
        guard !sized.isEmpty else { return "I could not measure the installed apps." }
        let total = sized.reduce(UInt64(0)) { $0 + ($1.bytes ?? 0) }
        var s = "Your heaviest apps: " + sized.prefix(5).map { "\($0.name) \(Self.size($0.bytes ?? 0))" }.joined(separator: ", ") + "."
        s += " \(sized.count) apps take \(Self.size(total)) together (sizes read \(when(apps.takenAt)))."
        s += " This counts the app itself, not its caches or documents. To remove one, open Uninstall."
        return s
    }

    func unused(_ apps: AppFacts?) -> String {
        guard let apps, !apps.apps.isEmpty else { return "I could not read the installed apps." }
        guard apps.anyDated else {
            return
                "I have no record of when your apps were used (Spotlight may be off or still indexing), so I cannot tell which ones you do not use."
        }
        let cutoff = apps.takenAt.addingTimeInterval(-Double(unusedSpan) * 86_400)
        // An app running now is in use, whatever Spotlight's date says.
        let old = apps.apps.compactMap { a -> (AppFact, Date)? in
            if !a.running, case .date(let d) = a.lastUsed, d < cutoff { return (a, d) }
            return nil
        }.sorted { ($0.0.bytes ?? 0) > ($1.0.bytes ?? 0) }
        let unknown = apps.apps.filter { $0.lastUsed == .unknown && !$0.running }.sorted { ($0.bytes ?? 0) > ($1.bytes ?? 0) }
        var parts: [String] = []
        let oldButRunning = apps.apps.filter { a in
            if a.running, case .date(let d) = a.lastUsed, d < cutoff { return true }
            return false
        }.count
        if old.isEmpty && oldButRunning == 0 {
            parts.append("Every app with a last-used date was used in the last \(unusedSpan) days.")
        } else if old.isEmpty {
            parts.append(
                "No app with a last-used date looks unused: \(Self.apps(oldButRunning)) last used over \(unusedSpan) days ago "
                    + "\(oldButRunning == 1 ? "is" : "are") running now, so \(oldButRunning == 1 ? "it counts" : "they count") as used.")
        } else {
            let bytes = old.reduce(UInt64(0)) { $0 + ($1.0.bytes ?? 0) }
            parts.append(
                "Not used in over \(unusedSpan) days: \(Self.apps(old.count)), \(Self.size(bytes)). Biggest: "
                    + old.prefix(5).map { "\($0.0.name) (\(sizeOrDash($0.0.bytes)), last used \(day($0.1)))" }.joined(separator: ", ")
                    + ".")
        }
        if !unknown.isEmpty {
            parts.append(
                "No record of when \(Self.apps(unknown.count)) \(unknown.count == 1 ? "was" : "were") last used ("
                    + unknown.prefix(5).map(\.name).joined(separator: ", ") + (unknown.count > 5 ? " and \(unknown.count - 5) more" : "")
                    + "), so I cannot say whether you use them.")
        }
        parts.append("To remove an app, open Uninstall.")
        return parts.joined(separator: " ")
    }

    func machine(_ got: Gathered) -> String {
        guard let sys = got.system else { return "I could not read this Mac's state." }
        var points: [String] = []
        var strained: [String] = []
        if let busy = sys.cpuBusy {
            points.append("Processor: \(pct(busy)) busy")
            if busy >= 0.75 { strained.append("the processor is busy") }
        }
        if let total = sys.memoryTotal, let used = sys.memoryUsed {
            points.append("Memory: \(ActivityAnswer.gb(used)) of \(ActivityAnswer.gb(total)) in use")
            if let p = sys.pressure, p != .normal { strained.append("memory is tight") }
        }
        if let free = sys.diskFree {
            points.append("Disk: \(Self.size(free)) free" + (sys.diskTotal.map { " of \(Self.size($0))" } ?? ""))
            if let total = sys.diskTotal, total > 0, Double(free) / Double(total) < 0.1 { strained.append("the disk is nearly full") }
        }
        if let heat = sys.heat, heat != .nominal {
            points.append("Temperature: \(heat.words)")
            strained.append("it is running warm")
        }
        if let up = sys.uptime { points.append("Running for \(HealthWords.uptime(up)) since the last restart") }
        if got.asked.contains(.power), let line = batteryLine(got.power) {
            points.append(line.replacingOccurrences(of: "Your battery is at", with: "Battery:"))
        }
        let verdict =
            strained.isEmpty ? "Your Mac looks fine right now." : "Your Mac is under some strain: \(strained.joined(separator: ", "))."
        return ActivityAnswer.compose(verdict, points, [], limit: 6)
    }

    // MARK: The facts block

    /// The facts the answer drew on, a few short lines per group, with the time of each sample.
    public func block(_ got: Gathered) -> String {
        var lines: [String] = []
        if got.asked.contains(.processes) {
            if let p = got.processes {
                lines.append(
                    "Processes (\(p.processCount), sampled \(when(p.takenAt)) over \(secs(p.seconds))"
                        + (p.cpuBusy.map { ", CPU \(pct($0)) busy" } ?? "") + "):")
                lines.append("  CPU % of one core: " + p.top(cpu: 5).map { "\(label($0)) \(num($0.cpu))" }.joined(separator: "; "))
                lines.append("  Memory: " + p.top(memory: 5).map { "\(label($0)) \(Self.mem($0.memoryBytes))" }.joined(separator: "; "))
                let e = p.top(energy: 5)
                if !e.isEmpty {
                    lines.append("  Energy impact: " + e.map { "\(label($0)) \(num($0.energy ?? 0))" }.joined(separator: "; "))
                }
            } else {
                lines.append("Processes: could not be read.")
            }
        }
        if got.asked.contains(.power) {
            if let w = got.power {
                if let b = w.battery {
                    var s = "Battery (\(when(w.takenAt))):"
                    if let c = b.chargePercent { s += " \(c)%" }
                    if let st = b.charge { s += ", \(st.words.lowercased())" }
                    if case .minutes(let m)? = w.timeRemaining { s += ", \(m) min left" }
                    if let h = b.healthPercent { s += ", capacity \(h)% of new" }
                    if let c = b.cycles { s += ", \(c) cycles" }
                    lines.append(s)
                } else {
                    lines.append("Battery: none (this Mac has no battery).")
                }
                if let bl = w.blockers {
                    lines.append("Keeping awake: " + (bl.isEmpty ? "nothing" : bl.prefix(6).map(blocker).joined(separator: "; ")))
                } else {
                    lines.append("Keeping awake: could not be read.")
                }
            } else {
                lines.append("Battery: could not be read.")
            }
        }
        if got.asked.contains(.system) {
            if let s = got.system {
                var parts: [String] = []
                if let t = s.memoryTotal { parts.append("memory \(s.memoryUsed.map(Self.mem) ?? "?") of \(Self.mem(t))") }
                if let c = s.compressed { parts.append("compressed \(Self.mem(c))") }
                if let w = s.swapUsed { parts.append("swap \(Self.mem(w))") }
                if let p = s.pressure { parts.append("pressure \(p.rawValue)") }
                // One CPU figure per block: the process sample's when there is one.
                if let b = s.cpuBusy, got.processes?.cpuBusy == nil { parts.append("CPU \(pct(b))") }
                if let l = s.load1 { parts.append("load \(String(format: "%.2f", l))") }
                if let c = s.cores { parts.append("\(c) cores") }
                if let h = s.heat { parts.append("heat \(h.rawValue)") }
                if let u = s.uptime { parts.append("up \(HealthWords.uptime(u))") }
                if let f = s.diskFree { parts.append("disk free \(Self.size(f))") }
                lines.append("System (\(when(s.takenAt))): " + parts.joined(separator: ", "))
            } else {
                lines.append("System: could not be read.")
            }
        }
        if got.asked.contains(.apps) {
            if let a = got.apps {
                let sized = a.apps.filter { ($0.bytes ?? 0) > 0 }.sorted { ($0.bytes ?? 0) > ($1.bytes ?? 0) }
                lines.append(
                    "Apps (\(a.apps.count), read \(when(a.takenAt))): heaviest "
                        + sized.prefix(5).map { "\($0.name) \(Self.size($0.bytes ?? 0))" }.joined(separator: "; "))
                let dated = a.apps.filter { if case .date = $0.lastUsed { true } else { false } }.count
                let running = a.apps.filter(\.running).count
                lines.append("  Last-used date known for \(dated), no record for \(a.apps.count - dated); running now \(running)")
            } else {
                lines.append("Apps: could not be read.")
            }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Words

    /// A sentence on the app or process the question names, when it is in the sample.
    func named(_ p: ProcessFacts, _ question: String, _ what: (ProcessRow) -> String) -> String? {
        let q = AskRouter.padded(question)
        guard let row = p.rows.filter({ Self.mentions(q, name: $0.name) }).max(by: { $0.memoryBytes < $1.memoryBytes }) else {
            return nil
        }
        return "\(row.name): \(what(row))"
    }

    /// Whether the padded question names this app or process.
    static func mentions(_ q: String, name: String) -> Bool {
        if name.count >= 3 && q.contains(AskRouter.padded(name)) { return true }
        // "Chrome" for "Google Chrome": the last word, when it is a real word of its own.
        guard let last = name.split(separator: " ").last.map(String.init), last.count >= 4, last.allSatisfy(\.isLetter) else {
            return false
        }
        return q.contains(" \(last.lowercased()) ")
    }

    /// An app a person would recognise: not one of macOS's own background processes.
    static func isUserApp(_ r: ProcessRow) -> Bool { !SystemProcesses.isSystem(name: r.name) }

    func label(_ r: ProcessRow) -> String { r.processes > 1 ? "\(r.name) (\(r.processes) processes)" : r.name }

    func blocker(_ b: SleepBlocker) -> String {
        var s = "\(b.process)" + (b.onBehalfOf.map { " for \($0)" } ?? "") + " stops \(b.what)"
        if let r = b.reason, !r.isEmpty { s += " (\"\(AskTools.clip(r, 60))\")" }
        return s
    }

    func when(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "HH:mm:ss"
        return "at " + f.string(from: d)
    }

    func day(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    func secs(_ s: Double) -> String { s == s.rounded() ? "\(Int(s)) s" : String(format: "%.1f s", s) }
    func pct(_ share: Double) -> String { "\(Int((share * 100).rounded()))%" }
    func num(_ v: Double) -> String { v >= 10 ? "\(Int(v.rounded()))" : String(format: "%.1f", v) }
    func sizeOrDash(_ b: UInt64?) -> String { b.map(Self.size) ?? "size unknown" }
    /// Disk and app sizes, as Finder shows them (1000-based).
    static func size(_ b: UInt64) -> String { AskTools.size(b) }
    /// Memory, compressed, swap and process memory, as Activity Monitor shows them (1024-based: 32 GB, not 34.36 GB).
    static func mem(_ b: UInt64) -> String { ByteCountFormatter.string(fromByteCount: Int64(clamping: b), countStyle: .memory) }

    static func apps(_ n: Int) -> String { n == 1 ? "1 app" : "\(n) apps" }

    static func duration(minutes m: Int) -> String {
        let h = m / 60, rest = m % 60
        if h == 0 { return "\(rest) min" }
        return rest == 0 ? "\(h) h" : "\(h) h \(rest) min"
    }
}

// MARK: - Before any model

extension AskEngine {
    /// The answers decided by the question's words alone: live facts, a named tool, or "I cannot
    /// answer that". Nil: the question is about the scan (or small talk) and goes on as before.
    public static func preanswer(_ question: String, context: AskContext) async -> AskAnswer? {
        // "I need 20 GB": a plan sized by code from the safe tier, whatever the model might say.
        if let goal = GoalAnswer.bytes(question), context.report != nil { return await RuleAsker(context: context).goal(goal) }
        return await answer(route: AskRouter.route(question, tools: AskTools(context)), question: question, context: context)
    }

    /// The answer for one route, or nil where the question goes on to the model (the scan, small talk).
    static func answer(route: AskRoute, question: String, context: AskContext) async -> AskAnswer? {
        let tools = AskTools(context)
        switch route {
        case .smallTalk, .scan: return nil
        case .facts(let topics):
            return await FactsAnswerer(context: context).answer(topics, question: question)
        case .activity(let topics):
            // Without Activity's readers (an older caller), the same question gets the live facts' answer.
            guard let reader = context.activity else {
                return await FactsAnswerer(context: context).answer(topics, question: question)
            }
            // What keeps the Mac awake is part of a battery answer; Activity has no reader for it.
            async let power = topics.contains(.energy) ? context.facts?.power() : nil
            // A per-app network or GPU rate needs a second reading on one sampler; every other topic one reading.
            let deep = topics.contains(.network) || topics.contains(.gpu)
            let reading =
                if deep, let readDeep = reader.readDeep {
                    await readDeep(topics.contains(.network))
                } else {
                    await reader.read()
                }
            return ActivityAnswer().answer(topics, reading, power: await power, question: question)
        case .subject(let tool): return RuleAsker(context: context).subject(tool, tools)
        case .notAnswerable: return notAnswerable
        case .systemData: return SpaceAnswer.answer(await context.space?())
        case .startup: return StartupAnswer.answer(await context.startup?())
        case .duplicates: return DuplicatesAnswer.answer(await context.duplicates?())
        case .brewServices: return BrewServicesAnswer.answer(await context.brewServices?(), question: question)
        case .accessories:
            var answer = AccessoriesAnswer.answer(await context.accessories?(), question: question)
            // Both batteries asked for ("my Mac's battery and my AirPods battery"): this Mac's joins the accessory's.
            if AccessoriesAnswer.alsoAsksMacBattery(AskRouter.padded(question)) {
                let mac = await FactsAnswerer(context: context).answer([.battery], question: question)
                answer.text += "\n\n" + mac.text
                answer.facts = [answer.facts, mac.facts].compactMap { $0 }.joined(separator: "\n")
            }
            return answer
        case .appInfo(let query, let askInstalled):
            let writer = FactsAnswerer(context: context)
            let apps = await context.facts?.apps()
            guard let rerouted = reroute(question, query: query, askInstalled: askInstalled, apps: apps, tools: tools) else {
                return writer.apps(named: query, in: apps)
            }
            if rerouted == .scan || rerouted == .smallTalk { return await RuleAsker(context: context).answer(question) }
            return await answer(route: rerouted, question: question, context: context)
        case .identity: return IdentityAnswer.answer(await context.identity?())
        case .updates: return UpdatesAnswer.answer(await context.updates?(), question: question)
        case .history: return HistoryAnswer.answer(await context.history?())
        case .checkup: return await CheckupAnswer.answer(context)
        }
    }

    /// Where a question about an app goes when no installed app has that name. Nil: the apps answer it.
    static func reroute(_ question: String, query: String, askInstalled: Bool, apps: AppFacts?, tools: AskTools) -> AskRoute? {
        // Asked whether it exists: "no such app" is the answer. Otherwise it was never an app question
        // ("how big is the sleepimage") and keeps the route it would have had without this one.
        if askInstalled || apps?.apps.contains(where: { matches(query, [$0.name]) }) == true { return nil }
        return AskRouter.route(question, tools: tools, excludingAppInfo: true)
    }

    static let topics =
        "what uses your disk space and what is safe to delete, which apps use the CPU, memory, battery, network or GPU right now, which apps are the heaviest or unused, which apps you have installed, what Mac this is, whether anything is outdated, what was already cleaned, and how this Mac is doing"

    static var notAnswerable: AskAnswer {
        AskAnswer(
            text: "I can only answer questions about this Mac. Ask me \(topics).", items: [], source: .rules)
    }
}
