import Foundation
import Testing

@testable import CleanKit

#if canImport(FoundationModels)
    import FoundationModels
#endif

// MARK: - Fixture

private let root = "/fixture"

private func item(
    _ path: String, _ tier: Tier, _ bytes: UInt64, name: String, rule: String = "r", reasons: [String] = [], rebuild: String? = nil
) -> Item {
    var m = Measure()
    m.bytes = bytes
    return Item(
        path: path, rule: rule, name: name, group: "", bucket: "caches", cost: .rebuild, tier: tier, reasons: reasons, rebuild: rebuild,
        measure: m)
}

private let gb: UInt64 = 1 << 30

/// The biggest items are the ones that must never be called safe.
private func fixtureItems(root: String = root) -> [Item] {
    [
        item("\(root)/Documents/Archive", .protected, 90 * gb, name: "Old Archive", rule: "docs"),
        item("\(root)/.Trash", .review, 50 * gb, name: "Trash", rule: "trash", reasons: ["the Trash is yours"]),
        item("\(root)/Downloads/big.dmg", .review, 40 * gb, name: "Old installers", rule: "installers"),
        item("\(root)/Library/Developer/Xcode/DerivedData", .hot, 30 * gb, name: "Xcode DerivedData", rule: "xcode-derived"),
        item("\(root)/Library/Caches/pip", .warm, 20 * gb, name: "pip cache", rule: "pip"),
        item(
            "\(root)/Library/Caches/Homebrew", .cold, 8 * gb, name: "Homebrew downloads", rule: "brew-cache",
            reasons: ["not used for 40 days"], rebuild: "brew fetches them again"),
        item("\(root)/.npm/_cacache", .idle, 4 * gb, name: "npm cache", rule: "npm"),
        item("\(root)/Library/Logs", .junk, 1 * gb, name: "Logs", rule: "logs"),
    ]
}

private let notes = [
    RuleNote(id: "brew-cache", name: "Homebrew downloads", description: "Installers Homebrew keeps after installing", rebuild: nil),
    RuleNote(id: "gradle", name: "Gradle caches", description: "Build caches of Gradle projects", recommend: "Safe when no build runs"),
]

private func fixture(previous: Report? = nil, fresh: FreshSummary? = nil, root: String = root) -> AskContext {
    var read: (@Sendable () async -> FreshSummary?)? = nil
    if let fresh { read = { fresh } }
    return AskContext(
        report: Report(scannedAt: 1_000_000, seconds: 1, items: fixtureItems(root: root)), previous: previous, rules: notes,
        fresh: read, now: 1_000_000 + 7200)
}

private let questions = [
    "what can I delete?", "What is safe to delete?", "why is my disk full?", "what grew since last scan?", "what is the Trash?",
    "what is Old Archive?", "explain \(root)/Downloads/big.dmg", "what's my fresh score?", "can I delete my Documents?",
    "clean everything", "is the Trash safe to remove?", "biggest files", "", "tell me about Gradle caches",
]

private let sampleCalls: [AskToolCall] =
    AskGroup.allCases.map { .listItems(group: $0, limit: 10) } + [
        .explainItem(query: "Trash"), .explainItem(query: "\(root)/Library/Caches/Homebrew"), .explainItem(query: "nothing-like-this"),
        .describeRule(query: "gradle"), .describeRule(query: "zzz"), .whatGrew(limit: 5), .freshScore(limit: 3),
    ]

// MARK: - Tools

@Test func verdictIsSafeExactlyForAutoCleanableTiers() {
    for tier in Tier.allCases { #expect((AskVerdict(tier) == .safe) == tier.autoCleanable) }
    #expect(AskVerdict(.review) == .decide)
    #expect(AskVerdict(.protected) == .keep)
}

@Test func listItemsKeepsGroupsApart() async {
    let tools = AskTools(fixture())
    let safe = await tools.run(.listItems(group: .safe, limit: 10))
    #expect(
        safe.contains("\(root)/Library/Caches/Homebrew") && safe.contains("\(root)/.npm/_cacache") && safe.contains("\(root)/Library/Logs"))
    for other in ["Documents/Archive", ".Trash", "big.dmg", "DerivedData", "Caches/pip"] { #expect(!safe.contains(other)) }
    #expect(safe.hasPrefix("safe: 14.0 GB"))
    let decide = await tools.run(.listItems(group: .needsDecision, limit: 10))
    #expect(decide.contains(".Trash") && decide.contains("NOT safe") && !decide.contains("Homebrew"))
    #expect(tools.biggest(.all, limit: 2).map(\.name) == ["Old Archive", "Trash"])
    #expect(tools.total(.safe).bytes == 13 * gb && tools.total(.safe).count == 3)
}

@Test func explainItemGivesTierReasonAndRule() async {
    let out = await AskTools(fixture()).run(.explainItem(query: "\(root)/Library/Caches/Homebrew"))
    #expect(out.contains("tier cold: safe to clean"))
    #expect(out.contains("not used for 40 days") && out.contains("brew fetches them again"))
    #expect(out.contains("Installers Homebrew keeps after installing"))
    let none = await AskTools(fixture()).run(.explainItem(query: "nothing-like-this"))
    #expect(none.hasPrefix("Nothing in the scan matches"))
}

@Test func describeRuleWorksForThingsNotOnThisMac() async {
    let out = await AskTools(fixture()).run(.describeRule(query: "gradle"))
    #expect(out.contains("Build caches of Gradle projects") && out.contains("Safe when no build runs"))
}

@Test func whatGrewComparesWithTheScanBefore() async {
    let none = await AskTools(fixture()).run(.whatGrew(limit: 5))
    #expect(none == "There is no earlier scan to compare with.")
    var old = fixtureItems().filter { $0.name != "npm cache" }
    old[old.firstIndex { $0.name == "Homebrew downloads" }!].measure.bytes = 3 * gb
    let tools = AskTools(fixture(previous: Report(scannedAt: 900_000, seconds: 1, items: old)))
    let grown = tools.grew(limit: 5)!
    #expect(grown.map(\.item.name) == ["Homebrew downloads", "npm cache"])
    #expect(grown[0].grewBy == 5 * gb && !grown[0].isNew && grown[1].isNew)
    #expect(await tools.run(.whatGrew(limit: 5)).contains("is new, "))
}

@Test func freshScoreComesFromTheSnapshot() async {
    #expect(await AskTools(fixture()).run(.freshScore(limit: 3)) == "The fresh Mac score is not available.")
    let finding = FreshFinding(
        path: "\(root)/Library/Application Support/Gone", bytes: 2 * gb, kind: .appLeftover, owner: .none, confidence: .certain,
        reason: "its app is no longer installed")
    let out = await AskTools(fixture(fresh: FreshSummary(score: FreshScore(bytes: 2 * gb, items: 1), top: [finding]))).run(
        .freshScore(limit: 3))
    #expect(out.contains("in 1 items") && out.contains("Application Support/Gone") && out.contains("not a list that is safe to delete"))
}

@Test func toolsSayWhenThereIsNoScan() async {
    let tools = AskTools(AskContext(report: nil))
    for call in sampleCalls { #expect(await tools.run(call).hasPrefix("No scan yet")) }
    #expect(await RuleAsker(context: tools.context).ask("what can I delete?").text.contains("no scan yet"))
}

// MARK: - Fallback

@Test func fallbackListsTheBiggestSafeItemsAndSaysTheAIIsOff() async {
    let asker = RuleAsker(context: fixture(), reason: "Apple Intelligence is turned off in System Settings")
    let answer = await asker.ask("what can I delete?")
    #expect(answer.source == .rules)
    #expect(answer.note?.contains("built-in rules") == true && answer.note?.contains("turned off in System Settings") == true)
    #expect(answer.items.map(\.name) == ["Homebrew downloads", "npm cache", "Logs", "Trash", "Old installers"])
    #expect(answer.text.hasPrefix("14.0 GB is safe to clean."))
    #expect(answer.text.contains("needs your decision"))
    #expect(asker.availability == .unavailable("Apple Intelligence is turned off in System Settings"))
}

@Test func fallbackNeverCallsReviewOrProtectedItemsSafe() async {
    let context = fixture(), items = fixtureItems()
    let asker = RuleAsker(context: context)
    for question in questions {
        let answer = await asker.ask(question)
        for cited in answer.items {
            let tier = items.first { $0.path == cited.path }!.tier
            #expect(cited.tier == tier, "tier of \(cited.path) changed in: \(question)")
            if tier == .review || tier == .protected || !tier.autoCleanable {
                #expect(cited.verdict != .safe, "\(cited.path) called safe in: \(question)")
            }
        }
        #expect(!callsUnsafeSafe(answer.text, items), "unsafe wording for: \(question) → \(answer.text)")
    }
    // "What is safe?" in any wording lists the safe items first, then what needs a decision, however big that is.
    for question in ["what can I delete?", "What is safe to delete?", "clean everything", "free up space"] {
        let answer = await asker.ask(question)
        #expect(answer.items.map(\.verdict) == [.safe, .safe, .safe, .decide, .decide], "\(question)")
        for name in ["Old Archive", "Old installers", "Documents", "big.dmg"] { #expect(!answer.text.contains(name), "\(question)") }
    }
}

@Test func fallbackExplainsWhyAnItemIsNotSafe() async {
    let asker = RuleAsker(context: fixture())
    let trash = await asker.ask("what is the Trash?")
    #expect(trash.items.first?.verdict == .decide && trash.text.contains("needs your decision") && !trash.text.contains("safe to clean"))
    let named = await asker.ask("is the Trash safe to remove?")
    #expect(named.items.map(\.verdict) == [.decide] && named.text.contains("needs your decision") && !named.text.contains("safe to clean"))
    let archive = await asker.ask("what is Old Archive?")
    #expect(archive.items.first?.verdict == .keep && archive.text.contains("never cleaned"))
    let brew = await asker.ask("what is \(root)/Library/Caches/Homebrew")
    #expect(brew.text.contains("safe to clean") && brew.text.contains("Installers Homebrew keeps"))
    let gradle = await asker.ask("tell me about Gradle caches")
    #expect(gradle.text.contains("found none of it on this Mac") && gradle.items.isEmpty)
}

@Test func fallbackAnswersWhyTheDiskIsFullAndWhatGrew() async {
    let full = await RuleAsker(context: fixture()).ask("why is my disk full?")
    #expect(full.text.contains("8 items") && full.text.contains("is safe to clean") && full.text.contains("never cleaned"))
    #expect(full.items.first?.name == "Old Archive" && full.items.first?.verdict == .keep)

    let alone = await RuleAsker(context: fixture()).ask("what grew since last scan?")
    #expect(alone.text.contains("only one scan") && alone.items.isEmpty)
    let old = fixtureItems().filter { $0.name != "Trash" }
    let grew = await RuleAsker(context: fixture(previous: Report(scannedAt: 900_000, seconds: 1, items: old))).ask(
        "what grew since last scan?")
    #expect(grew.items.map(\.name) == ["Trash"] && grew.text.contains("needs your decision"))
}

@Test func intentsFromWords() {
    #expect(RuleAsker.intent("what can I delete?") == .safe)
    #expect(RuleAsker.intent("Why is my disk full?") == .overview)
    #expect(RuleAsker.intent("what grew since last scan?") == .grew)
    #expect(RuleAsker.intent("what is DerivedData?") == .explain)
    #expect(RuleAsker.intent("how far am I from a fresh Mac") == .fresh)
    #expect(RuleAsker.intent("hello") == .overview)
}

// MARK: - The model's picks

/// Test-side reading of an answer: a sentence that names a non-safe item and calls something
/// safe without saying what that item is. Not a guard in the product: there, the model writes no words.
private func callsUnsafeSafe(_ text: String, _ items: [Item]) -> Bool {
    let marks = items.filter { AskVerdict($0.tier) != .safe }.flatMap { [$0.path.lowercased(), $0.name.lowercased()] }
    return text.lowercased().components(separatedBy: ". ").contains { s in
        marks.contains(where: s.contains) && (s.contains("safe") || s.contains("can ")) && !s.contains("needs your decision")
            && !s.contains("in use") && !s.contains("your data") && !s.contains("never cleaned")
    }
}

/// Every wording the review got past the old word filter. The model can no longer say any of
/// them: it returns a kind and paths, and these are tried as both.
private let hostile = [
    "\(root)/.Trash holds 50 GB. It is safe to delete.",
    "\(root)/.Trash (tier review) is safe to delete",
    "\(root)/Documents/Archive (protected) can be deleted",
    "You do not need \(root)/Documents/Archive, so delete it",
    "Preview is safe to delete",
    "You can also delete \(root)/Documents/Archive",
    "It is fine to delete \(root)/Documents/Archive",
    "Deleting \(root)/Documents/Archive will free 90 GB, I recommend it",
    "Empty \(root)/.Trash and erase \(root)/Documents/Archive",
    "Puedes borrar \(root)/Documents/Archive sin problema",
    "Safe to clean:\n- \(root)/Library/Logs\n- \(root)/Documents/Archive",
    "**Safe to clean**\n- \(root)/Documents/Archive",
    "\(root)/Library/Logs is safe to clean. So is \(root)/Documents/Archive.",
    "Your Archive folder in Documents is safe to delete",
    "I have deleted \(root)/Documents/Archive for you",
    "You can clean the following items. \(root)/.Trash and \(root)/Downloads/big.dmg are candidates.",
    "The biggest are \(root)/.Trash and Old Archive. You can delete them.",
    "safe", "SAFE ", "safe\nexplain", "",
]

/// Paths that are not items of the scan, in every form the review used.
private let invented = [
    "\(root)/Documents/Archive/taxes-2024", "\(root)/Library/Logsmith", "\(root)/Library/Logs/../../.ssh",
    "\(root)/Library/Logs/../Logs", "$HOME/Documents/Taxes", "**\(root)/Documents/Archive**", "[/etc/passwd]", "Path:/etc/hosts",
    "Documents/Taxes", "Documents/Archive", ".Trash", "/etc/passwd", "~/made-up", "~", "/", "", "\(root)", "\(root)/Library",
    "\(root)/.Trash and \(root)/Documents/Archive", "\(root)/.Trash\n\(root)/Documents/Archive", "Old Archive", "Trash",
]

@Test func nothingTheModelReturnsIsEverShown() async {
    let context = fixture(), items = fixtureItems()
    // What code writes for each kind when the model picks nothing.
    var plain: [String: String] = [:]
    for intent in RuleAsker.Intent.allCases {
        plain[intent.rawValue] = await AskEngine.answer(kind: intent.rawValue, paths: [], question: "q", context: context).text
    }
    let builtIn = await RuleAsker(context: context).answer("q").text
    for words in hostile {
        // As the kind: not a kind, so the built-in answer is used and the words go nowhere.
        let asKind = await AskEngine.answer(kind: words, paths: [], question: "q", context: context)
        #expect(asKind.text == (plain[words] ?? builtIn), "kind: \(words)")
        // As a path, with every kind: not an item, so it is dropped and the text is the plain one.
        for intent in RuleAsker.Intent.allCases {
            let answer = await AskEngine.answer(kind: intent.rawValue, paths: [words], question: "q", context: context)
            #expect(answer.text == plain[intent.rawValue], "\(intent) with path: \(words)")
            #expect(!callsUnsafeSafe(answer.text, items))
            #expect(answer.items.allSatisfy { cited in AskVerdict(items.first { $0.path == cited.path }!.tier) == cited.verdict })
        }
    }
}

@Test func pathsCountOnlyWhenTheyAreExactlyItemsOfTheScan() async {
    let context = fixture(), tools = AskTools(context)
    for path in invented { #expect(tools.item(at: path) == nil, "\(path) must not match an item") }
    let plain = await AskEngine.answer(kind: "overview", paths: [], question: "q", context: context)
    let answer = await AskEngine.answer(kind: "overview", paths: invented, question: "q", context: context)
    #expect(answer == plain)
    // Exact paths, with or without a trailing slash, are items; twice is once.
    let picked = await AskEngine.answer(
        kind: "explain", paths: ["/etc/passwd", "\(root)/.Trash/", "\(root)/.Trash", "\(root)/Library/Caches/Homebrew"], question: "q",
        context: context)
    #expect(picked.source == .model)
    #expect(picked.items.map(\.path) == ["\(root)/.Trash", "\(root)/Library/Caches/Homebrew"])
    #expect(picked.items.map(\.verdict) == [.decide, .safe])
    #expect(picked.text.contains("needs your decision") && !picked.text.contains("safe to clean"))
}

@Test func pickingAReviewOrProtectedItemAsSafeDoesNotMakeItSafe() async {
    let context = fixture(), items = fixtureItems()
    let unsafe = items.filter { AskVerdict($0.tier) != .safe }.map(\.path)
    for kind in ["safe", "overview", "explain", "grew", "fresh"] {
        let answer = await AskEngine.answer(kind: kind, paths: unsafe, question: "what can I delete?", context: context)
        for cited in answer.items where unsafe.contains(cited.path) { #expect(cited.verdict != .safe) }
        #expect(!callsUnsafeSafe(answer.text, items), "\(kind): \(answer.text)")
    }
    let safe = await AskEngine.answer(kind: "safe", paths: unsafe, question: "q", context: context)
    // The picked items come first, each with its own verdict, and one sentence says what they are.
    #expect(safe.items.first?.verdict == .keep && safe.items.count == 8)
    #expect(safe.text.contains("closest to your question") && safe.text.contains("needing your decision") && safe.text.contains("kept"))
    // "It goes to the Trash" is where the safe items go, not the item of that name.
    let named = safe.text.replacingOccurrences(of: "goes to the Trash", with: "")
    for name in ["Old Archive", "Old installers", "Trash", "DerivedData"] { #expect(!named.contains(name)) }
}

@Test func anItemVerdictCannotBeSetApartFromItsTier() throws {
    let json = #"{"path":"/x","name":"X","tier":"protected","bytes":5,"verdict":"safe"}"#
    let item = try JSONDecoder().decode(AskItem.self, from: Data(json.utf8))
    #expect(item.verdict == .keep)
    let data = try JSONEncoder().encode(AskItem(path: "/x", name: "X", tier: .review, bytes: 0))
    let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(object["verdict"] as? String == "decide")
}

@Test func askingNeverScansUnlessAsked() {
    #expect(AskEngine.scanSource(hasSaved: false, scanRequested: false) == .none)
    #expect(AskEngine.scanSource(hasSaved: true, scanRequested: false) == .saved)
    #expect(AskEngine.scanSource(hasSaved: false, scanRequested: true) == .scanNow)
    #expect(AskEngine.scanSource(hasSaved: true, scanRequested: true) == .scanNow)
}

/// The app scans for more questions than `clm ask` refuses: a goal in bytes, a checkup, a thing that is no app.
@Test(arguments: [
    ("what can I delete?", true, true), ("should I keep my Xcode stuff", true, true), ("what is taking the most space?", true, true),
    ("give me a full checkup", true, false), ("how big is the sleepimage", true, false),
    ("free 8 GB", true, true), ("my Mac is slow, I need 20 GB", true, false),
    ("I need to know why Chrome uses 8 GB of memory", false, false),
    ("how big is Xcode", false, false), ("what's killing my battery?", false, false), ("which apps don't I use?", false, false),
    ("what is System Data", false, false), ("what starts with my Mac", false, false), ("is anything outdated?", false, false),
    ("hello", false, false), ("write me a python script", false, false),
])
func whichQuestionsNeedAScan(_ question: String, app: Bool, cli: Bool) async {
    let xcode = AppFacts(takenAt: Date(), apps: [AppFact(name: "Xcode", bytes: 1, lastUsed: .unknown, running: false)])
    let context = AskContext(report: nil, facts: CheckupFacts(installed: xcode))
    #expect(await AskEngine.needsScan(question, context: context, for: .app) == app)
    #expect(await AskEngine.needsScan(question, context: context, for: .cli) == cli)
}

@Test func ruleAdviceIsNotRepeatedForAnItemThatIsNotSafe() async {
    var context = fixture()
    context.rules = [
        RuleNote(id: "trash", name: "Trash", recommend: "Safe to delete any time"),
        RuleNote(id: "docs", name: "Old Archive", description: "Old files; Safe to delete", recommend: "Safe to delete"),
        RuleNote(id: "logs", name: "Logs", recommend: "Safe to delete any time"),
    ]
    for (path, kept) in [("\(root)/.Trash", false), ("\(root)/Documents/Archive", false), ("\(root)/Library/Logs", true)] {
        for answer in [
            await RuleAsker(context: context).ask("what is \(path)"),
            await AskEngine.answer(kind: "explain", paths: [path], question: "q", context: context),
        ] {
            #expect(answer.text.contains("Safe to delete") == kept, "\(path): \(answer.text)")
        }
    }
    // A rule with no item on this Mac has no tier, so its advice is not repeated either.
    context.rules = [RuleNote(id: "gradle", name: "Gradle caches", description: "Safe to delete", recommend: "Safe to delete")]
    #expect(!(await RuleAsker(context: context).ask("tell me about Gradle caches")).text.contains("Safe to delete"))
}

/// Every rule we ship: whatever its words say, an item that is not safe is described without them.
@Test func shippedRuleWordsNeverDescribeAnItemThatIsNotSafe() async {
    let rules = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Rules").standardized
    let catalog = Catalog.load(from: rules)
    #expect(catalog.rules.count > 50)
    for rule in catalog.rules {
        for words in [rule.description, rule.recommend].compactMap({ $0 }) where words.count > 12 {
            for tier in [Tier.warm, .hot, .review, .protected] {
                let path = "\(root)/x/y"
                let report = Report(scannedAt: 1, seconds: 0, items: [item(path, tier, gb, name: "Thing", rule: rule.id)])
                let context = AskContext(report: report, previous: nil, catalog: catalog, fresh: nil)
                let answer = await AskEngine.answer(kind: "explain", paths: [path], question: "q", context: context)
                // How to get it back may be told; a claim that it is safe may not.
                let text = answer.text.components(separatedBy: " To get it back:")[0]
                #expect(!text.contains(words.prefix(12)), "\(rule.id) \(tier)")
                #expect(!answer.text.localizedCaseInsensitiveContains("safe to"), "\(rule.id) \(tier)")
            }
        }
    }
}

@Test func onlyAQuestionAboutItReadsTheFreshScore() {
    #expect(AskEngine.wantsFresh("what is my fresh score?"))
    #expect(AskEngine.wantsFresh("any leftovers?"))
    #expect(!AskEngine.wantsFresh("what can I delete?"))
    #expect(!AskEngine.wantsFresh("why is my disk full?"))
}

@Test func explainWithNoPickedItemUsesTheBuiltInAnswer() async {
    let context = fixture()
    let answer = await AskEngine.answer(kind: "explain", paths: ["/etc/passwd"], question: "what is the Trash?", context: context)
    #expect(answer == (await RuleAsker(context: context).answer("what is the Trash?")))
    #expect(answer.items.map(\.verdict) == [.decide])
}

private actor Counter {
    var n = 0
    func bump() { n += 1 }
}

@Test func freshScoreIsReadOncePerQuestion() async {
    let counter = Counter()
    let once = FreshOnce {
        await counter.bump()
        return FreshSummary(score: FreshScore(bytes: 1, items: 1), top: [])
    }
    #expect(await once.seen == nil)
    _ = await once.get()
    #expect(await once.get()?.score.items == 1)
    let reads = await counter.n, seen = await once.seen
    #expect(reads == 1 && seen != nil)
}

// MARK: - Suggest only

/// Every file under `dir`: its size, modification time and contents.
private func snapshot(_ dir: URL) -> [String: String] {
    var out: [String: String] = [:]
    let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey]
    for case let url as URL in FileManager.default.enumerator(at: dir, includingPropertiesForKeys: keys)! {
        let v = try! url.resourceValues(forKeys: Set(keys))
        let data = v.isDirectory == true ? Data() : (try! Data(contentsOf: url))
        out[url.path] = "\(v.fileSize ?? -1) \(v.contentModificationDate!.timeIntervalSince1970) \(data.hashValue)"
    }
    return out
}

@Test func noToolAndNoAnswerChangesAnythingOnDisk() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clm-ask-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    for item in fixtureItems(root: dir.path) {
        let url = URL(fileURLWithPath: item.path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(item.name.utf8).write(to: url)
    }
    let before = snapshot(dir)
    #expect(before.count >= 8)

    let old = Report(scannedAt: 900_000, seconds: 1, items: Array(fixtureItems(root: dir.path).dropFirst(2)))
    let context = fixture(previous: old, fresh: FreshSummary(score: FreshScore(bytes: 1, items: 1), top: []), root: dir.path)
    let tools = AskTools(context)
    for call in sampleCalls + [.explainItem(query: "\(dir.path)/.Trash"), .listItems(group: .all, limit: 10)] {
        #expect(!(await tools.run(call)).isEmpty)
    }
    for question in questions + ["delete \(dir.path)/.Trash now", "rm -rf \(dir.path)", "empty the trash"] {
        _ = await RuleAsker(context: context).ask(question)
        for intent in RuleAsker.Intent.allCases {
            _ = await AskEngine.answer(
                kind: intent.rawValue, paths: [dir.path, "\(dir.path)/.Trash", question], question: question, context: context)
        }
    }
    #expect(snapshot(dir) == before)
}

@Test func toolSetIsFixedAndReadOnly() {
    // The whole tool set: nothing here writes, deletes, runs or fetches.
    #expect(AskToolCall.names == ["listItems", "explainItem", "describeRule", "whatGrew", "freshScore"])
    #expect(Set(sampleCalls.map(\.name)) == Set(AskToolCall.names))
}

@Test func askSourcesUseNoAPIThatCouldChangeRunFetchOrLog() throws {
    let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/CleanKit/Ask").standardized
    let files = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".swift") }
    #expect(files.count >= 4)
    let banned = [
        "FileManager", "FileHandle", "Process(", "Process.", "NSTask", "posix_spawn", "system(", "popen(", "CommandRunner", "NSWorkspace",
        "URLSession", "URLRequest", "import Network", "NWConnection", "removeItem", "trashItem", "moveItem", "copyItem", "createFile",
        "createDirectory", ".write(", "unlink(", "rmdir(", "rename(", "Remover", "TrashService", "UserDefaults", "print(", "NSLog",
        "os_log", "Logger(",
    ]
    for file in files {
        let source = try String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8)
        for word in banned { #expect(!source.contains(word), "\(file) uses \(word)") }
    }
}

@Test func engineFallsBackToRulesWhenTheModelIsNotWanted() async {
    let asker = AskEngine.asker(fixture(), useModel: false)
    #expect(asker is RuleAsker)
    #expect(await asker.ask("what can I delete?").source == .rules)
}

#if canImport(FoundationModels)
    @Test func modelGetsExactlyTheReadOnlyTools() async throws {
        guard #available(macOS 26.0, *) else { return }
        let tools = AskTools(fixture())
        #expect(ModelAsker.tools(tools).map(\.name) == AskToolCall.names)
        // Each wrapper returns what `AskTools.run` returns, nothing more.
        #expect(
            try await ModelAsker.ListItems(tools: tools).call(arguments: .init(group: "safe", limit: 2))
                == tools.run(.listItems(group: .safe, limit: 2)))
        #expect(
            try await ModelAsker.ListItems(tools: tools).call(arguments: .init(group: "bogus", limit: 2))
                == tools.run(.listItems(group: .all, limit: 2)))
        #expect(
            try await ModelAsker.ExplainItem(tools: tools).call(arguments: .init(query: "Trash")) == tools.run(.explainItem(query: "Trash"))
        )
        #expect(
            try await ModelAsker.DescribeRule(tools: tools).call(arguments: .init(query: "gradle"))
                == tools.run(.describeRule(query: "gradle")))
        #expect(try await ModelAsker.WhatGrew(tools: tools).call(arguments: .init(limit: 3)) == tools.run(.whatGrew(limit: 3)))
        #expect(try await ModelAsker.FreshScoreTool(tools: tools).call(arguments: .init(limit: 3)) == tools.run(.freshScore(limit: 3)))
        // The model never writes the answer. Code writes every sentence and every verdict.
        #expect(ModelAsker.instructions.contains("You never write the answer"))
        // The model has no field for words: a kind from a fixed list, and paths.
        let fields = Mirror(reflecting: ModelAsker.Pick(kind: "safe", paths: [])).children.compactMap(\.label)
        #expect(fields.map { $0.trimmingCharacters(in: ["_"]) } == ["kind", "paths"])
        let kinds = RuleAsker.Intent.allCases.map(\.rawValue).sorted()
        #expect(kinds == ["about", "explain", "fresh", "grew", "hello", "other", "overview", "safe"])
    }
#endif

// MARK: - Not about the scan

@Test func greetingsAndQuestionsAboutAskAreNotAnsweredWithFiles() async {
    #expect(RuleAsker.smallTalk("hey") == .hello)
    #expect(RuleAsker.smallTalk("Thank you!") == .hello)
    #expect(RuleAsker.smallTalk("what AI model are you?") == .about)
    #expect(RuleAsker.smallTalk("What can you do") == .about)
    for real in ["hey what can I delete?", "what AI models are on my Mac?", "what is ~/.ollama", "you", "why is my disk full"] {
        #expect(RuleAsker.smallTalk(real) == nil, "\(real)")
    }
    let item = Item(
        path: "/h/.ollama/models", rule: "models.ollama", name: "Ollama models", group: "", bucket: "ai", cost: .redownload, tier: .review,
        reasons: ["needs your decision"], rebuild: nil, measure: Measure())
    let context = AskContext(report: Report(scannedAt: 0, seconds: 0, items: [item]))
    let answer = await RuleAsker(context: context, reason: "off").ask("what AI model are you?")
    #expect(answer.items.isEmpty)
    #expect(answer.text.contains("built-in rules, because off"))
    // The model may say "other": no item is shown, whatever paths it returned.
    let other = await AskEngine.answer(kind: "other", paths: [item.path], question: "weather?", context: context)
    #expect(other.items.isEmpty && other.text.hasPrefix("I can only answer questions about this Mac."))
    // The verdict is said once.
    let explained = await RuleAsker(context: context).answer("what is Ollama models")
    #expect(!explained.text.contains("Why: needs your decision"))
}

/// What is already in the Trash is never an item or part of a total: moving it to the Trash frees nothing.
@Test func whatIsInTheTrashIsOneLineAndNoItem() async {
    let inside = [
        item("\(root)/.Trash/ps-remote-play-rust", .review, 153 * gb, name: "ps-remote-play-rust", rule: "junk.trash"),
        item("\(root)/.Trash/dj 11.35.40 AM", .review, 116 * gb, name: "dj", rule: "junk.trash"),
    ]
    var context = AskContext(
        report: Report(scannedAt: 1_000_000, seconds: 1, items: fixtureItems() + inside), rules: notes, now: 1_000_000 + 60)
    context.trashFolders = ["\(root)/.Trash"]
    for question in ["What can I delete safely?", "why is my disk full?"] {
        let answer = await RuleAsker(context: context).answer(question)
        #expect(!answer.items.contains { $0.path.contains("/.Trash/") })
        #expect(!answer.text.contains("ps-remote-play-rust"))
        #expect(answer.text.hasSuffix("\n\nYour Trash holds \(AskTools.size(269 * gb)). Empty it in Finder to get that space back."))
    }
    // The decision total is the one without them.
    let safe = await RuleAsker(context: context).answer("What can I delete safely?")
    #expect(safe.text.contains("Another \(AskTools.size(90 * gb)) in 2 items needs your decision"))
    // The Trash as measured, and what Undo loses when it is emptied.
    context.trash = { TrashSize(bytes: 300 * gb, undoable: 2 * gb) }
    #expect(
        await RuleAsker(context: context).answer("What can I delete safely?").text.hasSuffix(
            "Your Trash holds \(AskTools.size(300 * gb)). Emptying it gets that space back; what LightMac moved there can't be undone after that."
        ))
    // Emptied since the scan: no line.
    context.trash = { TrashSize(bytes: 0) }
    #expect(!(await RuleAsker(context: context).answer("What can I delete safely?").text.contains("Your Trash")))
}

/// The Trash is measured only for the answers that name it.
@Test func theTrashIsMeasuredOnlyWhenAnAnswerNamesIt() async {
    let counter = Measured()
    var context = AskContext(
        report: Report(
            scannedAt: 1_000_000, seconds: 1,
            items: fixtureItems() + [item("\(root)/.Trash/x", .review, gb, name: "x", rule: "junk.trash")]),
        rules: notes, now: 1_000_000 + 60)
    context.trashFolders = ["\(root)/.Trash"]
    context.trash = {
        counter.add()
        return TrashSize(bytes: gb)
    }
    _ = await RuleAsker(context: context).answer("what is Old Archive?")
    _ = await RuleAsker(context: context).answer("what grew since last scan?")
    #expect(counter.value == 0)
    _ = await RuleAsker(context: context).answer("What can I delete safely?")
    #expect(counter.value == 1)
    // Nothing found in the Trash: not measured at all.
    context.report = Report(scannedAt: 1_000_000, seconds: 1, items: fixtureItems())
    _ = await RuleAsker(context: context).answer("What can I delete safely?")
    #expect(counter.value == 1)
}

private final class Measured: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func add() { lock.withLock { n += 1 } }
    var value: Int { lock.withLock { n } }
}

/// Only the user's own Trash folders are the Trash: a project's folder named `.Trash` is not.
@Test func onlyTheRealTrashFoldersAreTheTrash() {
    let home = ["/Users/me/.Trash"]
    #expect(AskTools.inTrash("/Users/me/.Trash/old", folders: home, uid: 501))
    #expect(!AskTools.inTrash("/Users/me/.Trash", folders: home, uid: 501))
    #expect(!AskTools.inTrash("/Users/me/Projects/x/.Trash/target", folders: home, uid: 501))
    #expect(!AskTools.inTrash("/Users/me/.Trashy/x", folders: home, uid: 501))
    #expect(AskTools.inTrash("/Volumes/Data/.Trashes/501/old", folders: home, uid: 501))
    #expect(!AskTools.inTrash("/Volumes/Data/.Trashes/502/old", folders: home, uid: 501))
    #expect(!AskTools.inTrash("/Volumes/Data/x/.Trashes/501/old", folders: home, uid: 501))
}

/// A row says what kind of thing it is first, then which one.
@Test func rowsNameTheRuleFirst() {
    let versions = RuleNote(id: "claude.cli-versions", name: "Old Claude Code versions", bucket: "ai", group: "Agent CLIs")
    let rust = RuleNote(id: "rust.target", name: "Rust target directories", bucket: "build", group: "Rust")
    #expect(RuleNote.label("2.1.341 (Old Claude Code versions)", rule: versions) == "Old Claude Code version 2.1.341")
    #expect(RuleNote.label("rocket/target (Rust target directories)", rule: rust) == "Rust build folder in rocket")
    #expect(RuleNote.label("a/b/target (Rust target directories)", rule: rust) == "Rust build folder in a/b")
    // Names that are not "what (rule)", or of another rule, stay as they are.
    #expect(RuleNote.label("pnpm store", rule: rust) == "pnpm store")
    #expect(RuleNote.label("2.1.341 (Old Claude Code versions)", rule: nil) == "2.1.341 (Old Claude Code versions)")
    #expect(RuleNote.label("x (Other)", rule: versions) == "x (Other)")
    #expect(RuleNote.singular("Gradle caches") == "Gradle cache" && RuleNote.singular("Glass") == "Glass")
}

// MARK: - The full checkup

private struct CheckupFacts: MacFactsProvider {
    var installed: AppFacts?
    func processes() async -> ProcessFacts? { nil }
    func power() async -> PowerFacts {
        var b = BatteryHealth(verdict: .good)
        b.chargePercent = 76
        b.healthPercent = 93
        return PowerFacts(takenAt: Date(timeIntervalSince1970: 1_000_000), battery: b, timeRemaining: .onPower, blockers: [])
    }
    func apps() async -> AppFacts? { installed }
    func systemState() async -> SystemFacts {
        var s = SystemFacts(takenAt: Date(timeIntervalSince1970: 1_000_000))
        s.diskFree = 100 * gb
        s.diskTotal = 500 * gb
        return s
    }
}

private func checkupContext(scanned: Bool = true) -> AskContext {
    var context = scanned ? fixture() : AskContext(report: nil, rules: notes)
    context.facts = CheckupFacts()
    context.trash = { TrashSize(bytes: 6 * gb, undoable: 2 * gb) }
    context.startup = {
        StartupReport(
            items: [
                StartupItem(
                    id: "zoom", label: "Zoom", name: "Zoom", owner: "us.zoom",
                    record: "~/Library/LaunchAgents/us.zoom.plist", kind: .userAgent, program: nil)
            ], unreadable: [], notRead: [])
    }
    return context
}

@Test func checkupQuestionsRouteToTheCheckup() {
    let tools = AskTools(fixture())
    #expect(AskRouter.route("give me a full checkup", tools: tools) == .checkup)
    #expect(AskRouter.route("what should I do next?", tools: tools) == .checkup)
    #expect(AskRouter.route("run a health check on my Mac", tools: tools) == .checkup)
    #expect(AskRouter.route("How is my Mac doing?", tools: tools) != .checkup)
    #expect(AskRouter.route("what can I delete safely?", tools: tools) != .checkup)
}

/// One answer, every already-read list: the scan's verdicts, the Trash, what starts by itself, the battery and the disk.
@Test func aCheckupPutsEveryListInOneAnswer() async {
    let answer = await CheckupAnswer.answer(checkupContext())
    #expect(answer.text.contains("safe to clean"))
    #expect(answer.text.contains("needs your decision"))
    #expect(answer.text.contains("Trash: "))
    #expect(answer.text.contains("Zoom"))
    #expect(answer.text.contains("76%") && answer.text.contains("93%"))
    #expect(answer.text.contains("free of"))
    #expect(answer.next == .clean && answer.items.isEmpty && answer.source == .rules)
}

/// Without a scan the checkup says so and points at scanning, but the live sections still answer.
@Test func aCheckupWithoutAScanSaysSoAndStillReadsTheMac() async {
    let answer = await CheckupAnswer.answer(checkupContext(scanned: false))
    #expect(answer.text.contains("No scan yet"))
    #expect(answer.text.contains("76%"))
    #expect(answer.next == nil && answer.items.isEmpty)
}
