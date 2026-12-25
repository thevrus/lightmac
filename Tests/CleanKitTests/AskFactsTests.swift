// Ask's live facts: the parsers against captured tool output, the router, and answers written
// from fake providers. Nothing here reads this Mac's live state, scans a home folder or runs a tool.
import Foundation
import Testing

@testable import CleanKit

// MARK: - Captured samples

/// `top -l 2 -s 1 -o power -stats pid,cpu,mem,power,command`, trimmed. The first sample's CPU
/// numbers cover no time and must be ignored. Names hold spaces and are cut at 16 characters.
private let topSample = """
    Processes: 1003 total, 3 running, 1000 sleeping, 5456 threads
    2026/12/10 00:48:29
    Load Avg: 3.70, 5.01, 5.67
    CPU usage: 3.71% user, 10.35% sys, 85.93% idle
    PhysMem: 29G used (3745M wired, 4946M compressor), 2043M unused.

    PID    %CPU MEM    POWER COMMAND
    460    99.0 863M   99.0  WindowServer
    42625  0.0  6288K  0.0   top
    Processes: 1004 total, 3 running, 1001 sleeping, 5460 threads
    2026/12/10 00:48:30
    Load Avg: 3.70, 5.01, 5.67
    CPU usage: 20.00% user, 5.50% sys, 74.50% idle
    PhysMem: 29G used (3745M wired, 4946M compressor), 2043M unused.

    PID    %CPU MEM    POWER COMMAND
    460    25.4 863M-  28.2  WindowServer
    42625  9.9  6288K+ 9.9   top
    20484  3.0  475M+  4.3   T3 Code (Nightly
    2728   2.6  1.2G   2.9   Aside Helper (Ap
    2729   1.0  300M   1.1   Aside Helper (Ap
    0      3.6  30M+   0.0   kernel_task
    455    2.5  5184K  2.5   sandboxd
    999    oops 12M    1.0   broken row
    1000   1.0
    garbage line without numbers

    """

@Test func topParserReadsOnlyTheLastSampleWithNamesThatHoldSpaces() {
    let s = TopParser.parse(topSample)
    #expect(s.processCount == 1004)
    #expect(abs((s.cpuBusy ?? 0) - 0.255) < 0.0001)
    // The first sample's 99% is gone; rows that cannot be read are skipped, never guessed.
    #expect(s.rows.map(\.pid) == [460, 42625, 20484, 2728, 2729, 0, 455])
    let window = s.rows[0]
    #expect(window.command == "WindowServer" && window.cpu == 25.4 && window.power == 28.2)
    #expect(window.memoryBytes == 863 * 1024 * 1024)
    #expect(s.rows[2].command == "T3 Code (Nightly")
    #expect(s.rows[3].command == "Aside Helper (Ap" && s.rows[3].memoryBytes == UInt64(1.2 * 1024 * 1024 * 1024))
    #expect(s.rows[5].command == "kernel_task" && s.rows[5].pid == 0)
}

@Test func topParserCopesWithMissingColumnsAndEmptyOutput() {
    #expect(TopParser.parse("").rows.isEmpty)
    #expect(TopParser.parse("").cpuBusy == nil)
    // No POWER column (an older top): energy is missing, not zero.
    let noPower = TopParser.parse("PID  %CPU MEM  COMMAND\n12   4.0  10M  Some App\n")
    #expect(noPower.rows == [TopRow(pid: 12, cpu: 4, memoryBytes: 10 * 1024 * 1024, power: nil, command: "Some App")])
    // A layout where the command is not last is not read at all rather than read wrong.
    #expect(TopParser.parse("PID COMMAND %CPU\n1 launchd 0.1\n").rows.isEmpty)
    for (text, bytes) in [("863M-", 863 * 1024 * 1024), ("6288K+", 6288 * 1024), ("0B", 0), ("512B", 512), ("2G*", 2 << 30)] {
        #expect(TopParser.memory(text) == UInt64(bytes), "\(text)")
    }
    #expect(TopParser.memory("") == nil && TopParser.memory("xM") == nil && TopParser.memory("-5M") == nil)
}

@Test func helpersRollUpUnderTheirAppAndTheSamplerIsLeftOut() {
    let helper =
        "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Helpers/"
        + "Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"
    #expect(ProcessGroups.owner(path: helper, command: "Google Chrome He") == "Google Chrome")
    #expect(ProcessGroups.owner(path: "/usr/libexec/sandboxd", command: "sandboxd") == "sandboxd")
    #expect(ProcessGroups.owner(path: nil, command: "kernel_task") == "kernel_task")
    let paths: [Int32: String] = [
        2728: "/Applications/Aside.app/Contents/Frameworks/Aside Helper (Apps).app/Contents/MacOS/Aside Helper (Apps)",
        2729: "/Applications/Aside.app/Contents/MacOS/Aside",
    ]
    let rows = ProcessGroups.rollUp(TopParser.parse(topSample).rows) { paths[$0] }
    #expect(!rows.contains { $0.name == "top" })
    let aside = rows.first { $0.name == "Aside" }
    #expect(aside?.processes == 2 && aside?.cpu == 3.6 && aside?.memoryBytes == UInt64(1.2 * 1024 * 1024 * 1024) + 300 * 1024 * 1024)
    #expect(abs((aside?.energy ?? 0) - 4.0) < 0.0001)
    // Without a readable path the process keeps the name top printed.
    #expect(rows.contains { $0.name == "T3 Code (Nightly" && $0.processes == 1 })
}

@Test(arguments: [
    // Parts of an app stay with it.
    ("/Applications/Xcode.app/Contents/SharedFrameworks/X.framework/XPCServices/Svc.xpc/Contents/MacOS/Svc", "Xcode"),
    ("/Applications/Slack.app/Contents/Frameworks/Slack Helper (GPU).app/Contents/MacOS/Slack Helper (GPU)", "Slack"),
    ("/Applications/Dropbox.app/Contents/Library/LoginItems/DropboxHelper.app/Contents/MacOS/DropboxHelper", "Dropbox"),
    ("/Applications/Foo.app/Contents/PlugIns/Bar.app/Contents/MacOS/Bar", "Foo"),
    ("/Applications/Foo.app/Contents/XPCServices/Fetch.app/Contents/MacOS/Fetch", "Foo"),
    ("/Applications/Foo.app/Contents/Helpers/Tool.app/Contents/MacOS/Tool", "Foo"),
    // Apps shipped inside another app are apps of their own.
    ("/Applications/Xcode.app/Contents/Developer/Applications/Simulator.app/Contents/MacOS/Simulator", "Simulator"),
    ("/Applications/Xcode.app/Contents/Applications/Instruments.app/Contents/MacOS/Instruments", "Instruments"),
    ("/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal", "Terminal"),
])
func aProcessBelongsToTheRightApp(path: String, app: String) {
    #expect(ProcessGroups.owner(path: path, command: "x") == app)
}

@Test func sleepBlockersLeaveOutMacOSItselfAndSayWhoAsked() {
    let names: [Int32: String] = [401: "powerd", 22659: "caffeinate", 20484: "T3 Code", 67178: "Xcode", 500: "Music"]
    let byPID: [Int32: [[String: Any]]] = [
        401: [["AssertType": "PreventUserIdleSystemSleep", "AssertName": "Powerd - Prevent sleep while display is on"]],
        22659: [
            [
                "AssertType": "PreventUserIdleSystemSleep", "AssertName": "caffeinate command-line tool",
                "AssertionOnBehalfOfPID": NSNumber(value: 20484), "AssertLevel": NSNumber(value: 255),
            ]
        ],
        67178: [["AssertType": "PreventUserIdleSystemSleep", "AssertName": "Xcode running tests."]],
        500: [
            ["AssertType": "PreventUserIdleDisplaySleep", "AssertName": "Playing video"],
            ["AssertType": "PreventUserIdleSystemSleep", "AssertName": "released", "AssertLevel": NSNumber(value: 0)],
            ["AssertType": "BackgroundTask", "AssertName": "not a sleep blocker"],
        ],
    ]
    let blockers = SleepBlockers.from(byPID) { names[$0] }
    #expect(!blockers.contains { $0.process == "powerd" })
    #expect(blockers.count == 3)
    #expect(blockers.first { $0.process == "caffeinate" }?.onBehalfOf == "T3 Code")
    // System sleep first; display sleep after.
    #expect(blockers.last == SleepBlocker(process: "Music", what: "display sleep", reason: "Playing video"))
    #expect(SleepBlockers.from([:]) { _ in nil }.isEmpty)
}

// MARK: - Router

private func item(_ path: String, _ rule: String, _ name: String, _ tier: Tier, _ bytes: UInt64) -> Item {
    var m = Measure()
    m.bytes = bytes
    return Item(
        path: path, rule: rule, name: name, group: "", bucket: "dev", cost: .rebuild, tier: tier, reasons: [], rebuild: nil, measure: m)
}

private let gb: UInt64 = 1 << 30

/// Rust targets are the biggest items, so an answer that falls back to "the biggest" names them.
private let devItems = [
    item("/h/code/couch/target", "rust.target", "couch/target (Rust target directories)", .review, 40 * gb),
    item("/h/code/charts/target", "rust.target", "charts/target (Rust target directories)", .review, 30 * gb),
    item("/h/Library/Developer/Xcode/DerivedData", "xcode.derived-data", "Xcode DerivedData", .hot, 6 * gb),
    item("/h/Library/Developer/CoreSimulator/Devices/A", "simulator.devices", "iPhone 17 (iOS 26.5)", .review, 3 * gb),
    item("/h/Library/Logs/CoreSimulator", "simulator.logs", "Simulator logs", .junk, gb / 10),
    item("/h/Library/Caches/Homebrew", "brew-cache", "Homebrew downloads", .cold, 2 * gb),
    item("/h/code/web/node_modules", "node.modules", "web/node_modules (Node dependencies)", .review, gb),
]

private func devContext(facts: (any MacFactsProvider)? = nil) -> AskContext {
    AskContext(report: Report(scannedAt: 0, seconds: 1, items: devItems), rules: [], now: 3600, facts: facts)
}

/// Every question the review listed, with the route it must take.
private let routeTable: [(String, AskRoute)] = [
    // Live facts.
    ("what's killing my battery", .activity([.energy])),
    ("which process takes most of my CPU or memory", .activity([.cpu, .memory])),
    ("Which process uses the most CPU or memory?", .activity([.cpu, .memory])),
    ("how much RAM is Chrome using", .activity([.memory])),
    ("what's the heaviest app on my Mac", .facts([.heaviestApps])),
    ("which app takes the most space", .facts([.heaviestApps])),
    ("which apps I don't use", .facts([.unusedApps])),
    ("Which apps don't I use?", .facts([.unusedApps])),
    ("apps I never opened", .facts([.unusedApps])),
    ("which app uses the most energy", .activity([.energy])),
    ("what is draining the battery?", .activity([.energy])),
    ("is my battery healthy", .facts([.battery])),
    ("battery cycle count", .facts([.battery])),
    ("what keeps my Mac awake", .facts([.sleep])),
    ("what is keeping my Mac awake", .facts([.sleep])),
    ("why won't my mac sleep", .facts([.sleep])),
    ("why is my Mac so slow", .activity([.cpu, .memory])),
    ("my fans are loud and it is hot", .activity([.cpu])),
    ("is it swapping", .activity([.memory])),
    ("how is my Mac doing", .facts([.system])),
    ("when did I last restart", .facts([.system])),
    ("how much space is left", .facts([.system])),
    ("what's the capacity of my disk", .facts([.system])),
    // A named tool: its items of the scan, before any live topic.
    ("how much space is Xcode using", .subject("xcode")),
    ("how much space does docker use", .subject("docker")),
    ("what's the status of Xcode", .subject("xcode")),
    ("should I keep my Xcode stuff", .subject("xcode")),
    ("is my xcode derived data safe to delete", .subject("xcode")),
    ("should I delete my rust targets", .subject("rust")),
    ("node_modules safe to delete?", .subject("node")),
    // The disk and the scan.
    ("is my disk busy", .scan),
    ("what's hot on my disk", .scan),
    ("is the scan still running", .scan),
    ("what's using space in my programming folder", .scan),
    ("how big is Application Support", .scan),
    ("who is in charge of cleanup", .scan),
    ("how much space can I free", .scan),
    ("what can I delete", .scan),
    ("What is taking the most space?", .scan),
    ("What grew since the last scan?", .scan),
    ("biggest files", .scan),
    ("why is my disk full", .scan),
    ("how much space can I safely delete", .scan),
    ("is the Trash safe to remove?", .scan),
    ("what is /h/Library/Caches/Homebrew", .scan),
    ("can you make space on my mac", .scan),
    ("make space", .scan),
    ("create more free space", .scan),
    ("fix my full disk", .scan),
    ("calculate how much disk space I can reclaim", .scan),
    ("build folders: safe to delete?", .scan),
    // Not about this Mac.
    ("write me a python script", .notAnswerable),
    ("tell me a joke", .notAnswerable),
    ("what's the weather", .notAnswerable),
    // Second review: the sleep image is a file, not sleep.
    ("sleep image file size", .scan),
    ("how big is the sleepimage", .appInfo(query: "sleepimage", askInstalled: false)),
    // A full disk with a live word: the scan, never a CPU sample alone.
    ("why is my disk full and my Mac slow", .scan),
    // Saving battery is about what drains it.
    ("should I remove node to save battery", .activity([.energy])),
    // "Free space" is how the disk stands, not a request to free something.
    ("how much free space do I have", .facts([.system])),
    ("how much free space", .facts([.system])),
    ("free space left", .facts([.system])),
    ("how much disk is free", .facts([.system])),
    // A cache on disk asked about to save memory: the memory answer (with a word on disk vs RAM).
    ("can I delete Chrome's cache to save memory", .activity([.memory])),
    ("can I delete ~/Library/Caches to free ram", .activity([.memory])),
    // Must stay as they are.
    ("is Docker using a lot of memory", .activity([.memory])),
    ("does Xcode drain my battery", .activity([.energy])),
    ("free up RAM", .activity([.memory])),
    ("free memory", .activity([.memory])),
    ("clean up my ram please", .activity([.memory])),
    ("how much ram is left", .activity([.memory])),
    ("why wont this thing sleep", .facts([.sleep])),
    ("is the battery charged", .facts([.battery])),
    ("is safari draining battery while i sleep", .facts([.energy, .sleep])),
    ("what process is busy", .activity([.cpu])),
    ("y is my macbook so hot lol", .activity([.cpu])),
    // System Data: the breakdown, never the Mac's state or the scan alone.
    ("what is system data", .systemData),
    ("What is System Data?", .systemData),
    ("why is system data so big", .systemData),
    ("why is System Data taking 200 GB", .systemData),
    ("where did my space go", .systemData),
    ("where did all my disk space go?", .systemData),
    ("where has my storage gone", .systemData),
    ("what is purgeable space", .systemData),
    ("how big are my local snapshots", .systemData),
    ("what is other storage on my mac", .systemData),
    // Near misses keep their routes: "where" without space gone, "data" without "system".
    ("where is the Trash", .scan),
    ("is my data safe to delete", .scan),
    // "Other data" to delete is a cleaning question: the scan, not the read-only breakdown.
    ("what other data can I delete", .scan),
    ("what is other data on my mac", .systemData),
    // "Where … go … disk" about where a thing is kept, not space that went missing.
    ("where do downloads go on disk", .scan),
    ("where does Xcode put its files on my disk", .subject("xcode")),
    ("where do screenshots go on my mac", .notAnswerable),
    // What starts with the Mac: the startup list, read-only.
    ("what starts with my Mac", .startup),
    ("What runs at login?", .startup),
    ("login items", .startup),
    ("what is running in the background at startup", .startup),
    ("what apps open at login", .startup),
    ("show me my launch agents", .startup),
    ("what launches when my mac starts", .startup),
    ("something is running at startup and I do not know what it is", .startup),
    // Near misses keep their routes.
    ("why is my mac slow to start", .activity([.cpu, .memory])),
    ("what is running right now", .activity([.cpu, .memory, .energy])),
    // A live signal (slow, CPU, memory, battery) keeps its live route even next to a startup word.
    ("why is my mac slow at startup", .activity([.cpu, .memory])),
    ("what background items are using my battery", .activity([.energy])),
    ("how much memory do my login items use", .activity([.memory])),
    ("my mac gets hot at startup", .activity([.cpu])),
    ("is my battery draining at login", .activity([.energy])),
    // Generic words (running, processes, background, apps) never take a startup-list question away.
    ("what starts with my mac and keeps running", .startup),
    ("what background processes start with my mac", .startup),
    ("which apps open at login", .startup),
    ("what processes run at login", .startup),
    ("list the background items that start with my mac", .startup),
    ("show me the apps running at startup", .startup),
    // A problem or a resource as the subject keeps the live route.
    ("which login items use the most cpu", .activity([.cpu])),
    ("how much ram do my startup items use", .activity([.memory])),
    ("do my login items drain the battery", .activity([.energy])),
    ("why are my fans loud at startup", .activity([.cpu])),
    // Homebrew services: what Homebrew keeps running in the background, read-only.
    // "Background" alone never takes the services route: these keep their old routes.
    ("what's running in the background from Homebrew", .subject("homebrew")),
    ("what does brew run in the background", .subject("brew")),
    ("why is brew downloading in the background", .scan),
    ("did brew finish in the background", .notAnswerable),
    ("is homebrew autoupdate running in the background", .subject("homebrew")),
    ("is the homebrew installer running in the background", .subject("homebrew")),
    ("is the homebrew installation running in the background", .subject("homebrew")),
    ("is homebrew reinstalling in the background", .subject("homebrew")),
    ("is homebrew compiling in the background", .subject("homebrew")),
    ("is homebrew fetching bottles in the background", .subject("homebrew")),
    ("is postgres running", .brewServices),
    ("homebrew services", .brewServices),
    ("brew services", .brewServices),
    ("is redis started?", .brewServices),
    ("which databases does homebrew run at login", .startup),
    ("how do I stop nginx", .brewServices),
    ("is php-fpm running", .brewServices),
    ("is nginx up", .brewServices),
    ("what is homebrew running in the background", .subject("homebrew")),
    // Homebrew itself starting, stopping or updating, and "start using", keep the route they had before services.
    ("did my homebrew update start", .notAnswerable),
    ("how do I stop homebrew from updating", .notAnswerable),
    ("should I start using postgres", .notAnswerable),
    ("is the installed nginx running", .brewServices),
    ("is postgres up to date", .notAnswerable),
    ("is mysql up to date", .notAnswerable),
    ("what's up with nginx", .notAnswerable),
    ("how do I start a php project", .notAnswerable),
    ("how do I stop php from showing errors", .notAnswerable),
    ("how do I start a redis project", .notAnswerable),
    ("how do I stop mysql from logging", .notAnswerable),
    ("stop mysql from starting at login", .startup),
    ("is homebrew installing in the background", .subject("homebrew")),
    // Steals of the third review: anything after the state word or the object keeps the old route.
    ("mysql stopped working", .notAnswerable),
    ("nginx stopped responding", .notAnswerable),
    ("has postgres stopped working", .notAnswerable),
    ("is redis running a query", .notAnswerable),
    ("is my postgres backup running", .notAnswerable),
    ("is nginx running out of connections", .notAnswerable),
    ("postgres started crashing", .notAnswerable),
    ("how do I stop nginx logs from growing", .scan),
    ("how do I stop apache access logs", .scan),
    ("stop mysql errors", .notAnswerable),
    ("was homebrew updated in the background", .notAnswerable),
    ("homebrew upgraded in the background", .notAnswerable),
    ("did homebrew get installed in the background", .notAnswerable),
    ("homebrew customer service", .notAnswerable),
    ("nginx getting started guide", .notAnswerable),
    ("is postgres running slow", .activity([.cpu, .memory])),
    ("start nginx at login", .startup),
    // Must still take the services route.
    ("how do I stop the nginx", .brewServices),
    ("please stop nginx", .brewServices),
    ("is nginx on or off", .brewServices),
    ("is ollama running", .brewServices),
    // A problem, a resource or a cleanup word keeps its route.
    ("is postgres using a lot of memory", .activity([.memory])),
    ("how much space does homebrew use", .subject("homebrew")),
    ("is the homebrew cache safe to delete", .subject("homebrew")),
    // Accessories: the battery of a named device is that device's, never this Mac's.
    ("airpods battery status?", .accessories),
    ("what is my AirPods Pro battery", .accessories),
    ("how much charge do my airpods have left", .accessories),
    ("magic trackpad battery level", .accessories),
    ("is my keyboard battery low", .accessories),
    ("accessory batteries", .accessories),
    ("bluetooth battery status", .accessories),
    ("are my headphones charged", .accessories),
    ("my mac battery and my airpods battery", .accessories),
    // No device named: still this Mac's battery.
    ("battery status", .facts([.battery])),
    // A named installed app: its size and last use, never the scan's items about it.
    ("do I have Spotify installed", .appInfo(query: "spotify", askInstalled: true)),
    ("is Google Chrome installed", .appInfo(query: "google chrome", askInstalled: true)),
    ("how big is Google Chrome", .appInfo(query: "google chrome", askInstalled: false)),
    ("when did I last open Slack", .appInfo(query: "slack", askInstalled: false)),
    // This Mac itself: model, chip, macOS version. Uptime stays the system facts.
    ("what Mac do I have", .identity),
    ("what macOS version is this", .identity),
    ("how old is my Mac", .identity),
    ("how long has my Mac been on", .facts([.system])),
    // Updates and history: what is behind, what was already moved.
    ("any updates available", .updates),
    ("what's outdated", .updates),
    ("what did I delete last", .history),
    ("undo my last clean", .history),
]

@Test(arguments: routeTable)
func everyQuestionTakesItsRoute(question: String, route: AskRoute) {
    #expect(AskRouter.route(question, tools: AskTools(devContext())) == route, "\(question)")
}

@Test func eachLiveTopicReadsOnlyTheFactsItNeeds() {
    #expect(FactTopic.energy.needs == [.processes, .power])
    #expect(FactTopic.battery.needs == [.power])
    #expect(FactTopic.heaviestApps.needs == [.apps] && FactTopic.unusedApps.needs == [.apps])
    #expect(FactTopic.cpu.needs == [.processes, .system] && FactTopic.memory.needs == [.processes, .system])
    #expect(FactTopic.temperature.needs == [.system])
    #expect(FactTopic.network.needs.isEmpty && FactTopic.gpu.needs.isEmpty)
    // No live topic reads the scan, and none needs the apps but the app questions.
    #expect(FactTopic.allCases.filter { $0.needs.contains(.apps) } == [.heaviestApps, .unusedApps])
}

@Test(arguments: [
    "what can I delete?", "What is taking the most space?", "What grew since the last scan?", "biggest files", "why is my disk full",
    "is the Trash safe to remove?", "what is /h/Library/Caches/Homebrew",
])
func diskQuestionsStillGoToTheScan(question: String) {
    #expect(AskRouter.topics(question).isEmpty)
    #expect(AskRouter.route(question, tools: AskTools(devContext())) == .scan)
}

@Test(arguments: [
    "write me a python script", "Write a bash script to rename files in a folder", "what's the weather tomorrow", "tell me a joke",
    "translate hello into French", "who won the game last night", "",
])
func questionsNotAboutThisMacAreSaidSoPlainly(question: String) async {
    #expect(AskRouter.route(question, tools: AskTools(devContext())) == .notAnswerable, "\(question)")
    let answer = await RuleAsker(context: devContext()).ask(question)
    #expect(answer.text.hasPrefix("I can only answer questions about this Mac"), "\(question)")
    #expect(answer.items.isEmpty && answer.facts == nil && answer.note == nil)
    // Never a storage report.
    #expect(!answer.text.contains("GB"))
}

@Test func theXcodeQuestionIsAnsweredWithXcodeItemsNotRust() async {
    let question = "should I keep my Xcode stuff"
    #expect(AskRouter.route(question, tools: AskTools(devContext())) == .subject("xcode"))
    let answer = await RuleAsker(context: devContext()).ask(question)
    #expect(answer.text.hasPrefix("Xcode takes"))
    let xcode = Set(devItems.filter { $0.rule.hasPrefix("xcode.") || $0.rule.hasPrefix("simulator.") }.map(\.path))
    #expect(Set(answer.items.map(\.path)) == xcode)
    #expect(!answer.text.contains("Rust") && !answer.items.contains { $0.path.hasSuffix("/target") })
    // Verdicts still come from the tiers: only the junk log is called safe.
    #expect(answer.text.contains("102.4 MB is safe to clean") || answer.text.contains("safe to clean"))
    #expect(answer.text.contains("needs your decision") && answer.text.contains("in use"))
    // The same question with the model available takes the same path (decided before any model).
    let engine = await AskEngine.preanswer(question, context: devContext())
    #expect(engine?.items == answer.items)
    // A tool the scan found nothing of is said so, not answered with the biggest items.
    let none = await RuleAsker(context: devContext()).ask("should I keep my docker stuff")
    #expect(none.text == "The last scan found nothing of Docker on this Mac." && none.items.isEmpty)
}

// MARK: - Answers from fake facts

private final class FakeFacts: MacFactsProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [FactSet] = []
    var processFacts: ProcessFacts?
    var powerFacts: PowerFacts
    var appFacts: AppFacts?
    var systemFacts: SystemFacts

    static let at = Date(timeIntervalSince1970: 1_765_000_000)  // 2025-12-06 05:46:40 UTC

    init(battery: Bool = true, spotlight: Bool = true, processes: Bool = true) {
        processFacts =
            processes
            ? ProcessFacts(
                takenAt: Self.at, seconds: 1, cpuBusy: 0.42, processCount: 600,
                rows: [
                    ProcessRow(name: "Google Chrome", processes: 12, cpu: 48.5, memoryBytes: 3 * gb, energy: 61.2),
                    ProcessRow(name: "WindowServer", cpu: 12.0, memoryBytes: gb / 2, energy: 14.0),
                    ProcessRow(name: "Slack", processes: 4, cpu: 3.1, memoryBytes: 2 * gb, energy: 4.4),
                ]) : nil
        var b = BatteryHealth(verdict: .someWear)
        b.chargePercent = 41
        b.charge = .onBattery
        b.healthPercent = 86
        b.cycles = 640
        b.designCycles = 1000
        powerFacts = PowerFacts(
            takenAt: Self.at, battery: battery ? b : nil, timeRemaining: battery ? .minutes(135) : .onPower,
            blockers: [SleepBlocker(process: "zoom.us", what: "system sleep", reason: "In a meeting")])
        let day: TimeInterval = 86_400
        appFacts = AppFacts(
            takenAt: Self.at,
            apps: [
                AppFact(name: "Xcode", bytes: 12 * gb, lastUsed: spotlight ? .date(Self.at - day) : .unknown),
                AppFact(name: "GarageBand", bytes: 2 * gb, lastUsed: spotlight ? .date(Self.at - 400 * day) : .unknown),
                AppFact(name: "Old Game", bytes: gb, lastUsed: .unknown),
                AppFact(name: "Tiny", bytes: nil, lastUsed: .unknown),
                // Running now, whatever Spotlight's date says: never "unused".
                AppFact(name: "Music", bytes: gb, lastUsed: spotlight ? .date(Self.at - 500 * day) : .unknown, running: true),
            ])
        var s = SystemFacts(takenAt: Self.at)
        s.memoryTotal = 16 * gb
        s.memoryUsed = 12 * gb
        s.compressed = 2 * gb
        s.swapUsed = gb
        s.pressure = .busy
        s.cpuBusy = 0.42
        s.load1 = 4.25
        s.cores = 8
        s.heat = .warm
        s.uptime = 2 * day + 3600
        s.diskFree = 50 * gb
        s.diskTotal = 500 * gb
        systemFacts = s
    }

    var read: [FactSet] { lock.withLock { calls } }
    private func note(_ s: FactSet) { lock.withLock { calls.append(s) } }

    func processes() async -> ProcessFacts? {
        note(.processes)
        return processFacts
    }
    func power() async -> PowerFacts {
        note(.power)
        return powerFacts
    }
    func apps() async -> AppFacts? {
        note(.apps)
        return appFacts
    }
    func systemState() async -> SystemFacts {
        note(.system)
        return systemFacts
    }
}

private func ask(_ question: String, _ facts: (any MacFactsProvider)?, scan: Bool = false) async -> AskAnswer {
    let context = AskContext(report: scan ? Report(scannedAt: 0, seconds: 1, items: devItems) : nil, facts: facts)
    // Facts answers are written in the asker's time zone; tests read them in UTC.
    // With no Activity readers in the context, an Activity question gets this same answer (see AskActivityTests).
    switch AskRouter.route(question, tools: AskTools(context)) {
    case .facts(let topics), .activity(let topics):
        return await FactsAnswerer(facts: facts, timeZone: TimeZone(identifier: "UTC")!).answer(topics, question: question)
    default: break
    }
    return await RuleAsker(context: context).ask(question)
}

@Test func batteryDrainIsAnsweredWithEnergyNumbersAndTheSampleTime() async {
    let facts = FakeFacts()
    let a = await ask("what's killing my battery", facts)
    #expect(Set(facts.read) == [.processes, .power])
    // The verdict first, in plain words: no sample time, no process count, no macOS internals.
    #expect(a.text.hasPrefix("Google Chrome is using the most battery.\n\n\u{2022} Google Chrome: "))
    #expect(!a.text.contains("at 05:46:40") && !a.text.contains("processes") && !a.text.contains("WindowServer"))
    // 135 minutes is 2 h 15 min, not "about 2 hours".
    #expect(a.text.contains("Your battery is at 41%") && a.text.contains("not plugged in") && a.text.contains("about 2 h 15 min left"))
    #expect(a.text.contains("zoom.us stops system sleep"))
    #expect(a.facts?.contains("Energy impact: Google Chrome (12 processes) 61") == true)
    #expect(a.facts?.contains("Battery (at 05:46:40): 41%") == true)
    #expect(a.items.isEmpty && a.next == nil)
}

@Test func cpuAndMemoryNameTheTopAppsAndTheAppTheQuestionNames() async {
    let facts = FakeFacts()
    let a = await ask("which process takes most of my CPU or memory? is chrome bad?", facts)
    #expect(Set(facts.read) == [.processes, .system])
    #expect(a.text.hasPrefix("Your Mac is moderately busy right now."))
    #expect(a.text.contains("\u{2022} Google Chrome: 6% of the processor"))
    // Memory in the 1024-based memory style: 3 GiB reads "3 GB", 16 GiB "16 GB", as Activity Monitor says.
    #expect(a.text.contains("Your Mac is short on memory: 12 GB of 16 GB is in use."))
    #expect(a.text.contains("Quitting Google Chrome frees the most memory."))
    // macOS's own processes and the technical words stay out of the answer; they are in the facts.
    #expect(!a.text.contains("WindowServer") && !a.text.contains("swap") && !a.text.contains("pressure") && !a.text.contains("cores"))
    #expect(a.facts?.contains("Memory: Google Chrome (12 processes) 3 GB; Slack (4 processes) 2 GB; WindowServer 512 MB") == true)
    #expect(a.facts?.contains("memory 12 GB of 16 GB, compressed 2 GB, swap 1 GB") == true)
    // One CPU-busy figure in the block: the process sample's.
    #expect(a.facts?.components(separatedBy: "CPU 42%").count == 2)
    #expect(a.text.contains("\u{2022} Google Chrome: 6% of the processor, 3 GB of memory"))  // named by "chrome", first
    #expect(a.text.contains("Your Mac is running warm."))
}

@Test func deletingACacheToSaveMemoryIsToldItFreesDiskNotRAM() async {
    for q in ["can I delete Chrome's cache to save memory", "can I delete ~/Library/Caches to free ram"] {
        let a = await ask(q, FakeFacts())
        #expect(a.text.contains("A cache is on disk, not in memory: deleting it frees disk space, not memory."), "\(q)")
        #expect(a.text.contains("12 GB of 16 GB is in use"), "\(q)")
    }
    let plain = await ask("how much RAM is Chrome using", FakeFacts())
    #expect(!plain.text.contains("A cache is on disk"))
}

@Test func aRunningAppIsFoundThroughSymlinksAndOddPaths() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clm-running-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir.appendingPathComponent("real/Linked.app"), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(
        at: dir.appendingPathComponent("link"), withDestinationURL: dir.appendingPathComponent("real"))
    let installed = [
        InstalledApp(bundleID: "a", name: "Linked", path: dir.path + "/link/Linked.app", version: nil, bytes: 1, cask: nil),
        InstalledApp(bundleID: "b", name: "Dotted", path: "/Applications/Dotted.app", version: nil, bytes: 1, cask: nil),
    ]
    let running: Set<String> = [dir.path + "/real/Linked.app", "/Applications/Utilities/../Dotted.app/"]
    let live = LiveMacFacts(runner: .none, installedApps: { installed }, dates: { _ in [:] }, runningApps: { running })
    let facts = try #require(await live.apps())
    let marked = facts.apps.filter { $0.running }.map(\.name)
    #expect(marked == ["Linked", "Dotted"])
}

@Test func aMacWithoutABatterySaysSo() async {
    let a = await ask("is my battery healthy", FakeFacts(battery: false))
    #expect(a.text == "This Mac has no battery: it runs on power only.")
    #expect(a.facts?.contains("Battery: none (this Mac has no battery).") == true)
    let full = await ask("is my battery healthy", FakeFacts())
    #expect(full.text.contains("Health: 86% of its original capacity") && full.text.contains("Charge cycles: 640 (made for about 1000)"))
    #expect(full.text.contains("Condition: Some wear"))
}

// MARK: - Accessories

private let fakeAccessories: [AccessoryBattery] = [
    AccessoryBattery(name: "Alex’s AirPods Pro", percent: 78, left: 78, right: 78, casePercent: 100),
    AccessoryBattery(name: "Magic Trackpad", percent: 64),
    AccessoryBattery(name: "Magic Keyboard", percent: 88, charging: true),
]

private func askAccessories(_ question: String, _ batteries: [AccessoryBattery]?) async -> AskAnswer? {
    var context = AskContext(report: nil, facts: FakeFacts())
    if let batteries { context.accessories = { @Sendable in batteries } }
    return await AskEngine.preanswer(question, context: context)
}

@Test func anAirPodsQuestionIsAnsweredWithTheAirPodsNotTheMac() async throws {
    // The reported bug, word for word: this used to answer with the Mac's 41% and 640 cycles.
    let a = try #require(await askAccessories("airpods battery status?", fakeAccessories))
    #expect(a.text.contains("AirPods Pro") && a.text.contains("78%"))
    #expect(a.text.contains("Left: 78%") && a.text.contains("Right: 78%") && a.text.contains("Case: 100%"))
    #expect(!a.text.contains("640") && !a.text.contains("Charge cycles") && !a.text.contains("41%"))
    #expect(!a.text.contains("Alex") && !a.text.contains("Magic Trackpad"))
    #expect(a.facts?.contains("AirPods Pro") == true)
}

@Test func accessoryBatteriesListEveryConnectedAccessory() async throws {
    let a = try #require(await askAccessories("accessory batteries", fakeAccessories))
    #expect(a.text.contains("AirPods Pro") && a.text.contains("Magic Trackpad") && a.text.contains("Magic Keyboard"))
    #expect(a.text.contains("64%") && a.text.contains("88%"))
    #expect(!a.text.contains("640") && !a.text.contains("41%"))
}

@Test func aNamedAccessoryThatReportsNothingIsSaidPlainlyNotWithTheMacsBattery() async throws {
    let a = try #require(await askAccessories("beats battery", fakeAccessories))
    #expect(a.text.contains("Beats"))
    // What is connected is named instead of falling back to this Mac's battery.
    #expect(a.text.contains("AirPods Pro"))
    #expect(!a.text.contains("640") && !a.text.contains("41%") && !a.text.contains("Charge cycles"))
}

@Test func anAccessoriesQuestionWithoutAReaderNeverFallsBackToTheMacBattery() async throws {
    let noReader = try #require(await askAccessories("airpods battery status?", nil))
    #expect(!noReader.text.contains("640") && !noReader.text.contains("41%"))
    let noneConnected = try #require(await askAccessories("airpods battery status?", []))
    #expect(noneConnected.text.contains("No connected accessory"))
    #expect(!noneConnected.text.contains("640") && !noneConnected.text.contains("41%"))
}

@Test func aQuestionAskingForBothBatteriesGetsBoth() async throws {
    let a = try #require(await askAccessories("my mac battery and my airpods battery", fakeAccessories))
    #expect(a.text.contains("AirPods Pro") && a.text.contains("78%"))
    #expect(a.text.contains("Your battery is at 41%") && a.text.contains("Charge cycles: 640"))
}

@Test func accessoryProfilerParsingReadsBudsAndCaseOfConnectedDevicesOnly() {
    let json = Data(
        #"{"SPBluetoothDataType": [{"device_connected": [{"Alex’s AirPods Pro": {"device_batteryLevelLeft": "80%", "device_batteryLevelRight": "75%", "device_batteryLevelCase": "40%"}}], "device_not_connected": [{"Old AirPods": {"device_batteryLevelLeft": "79%"}}]}]}"#
            .utf8)
    let read = AccessoryBatteries.parseProfiler(json)
    #expect(read.count == 1 && read[0].name == "Alex’s AirPods Pro")
    #expect(read[0].left == 80 && read[0].right == 75 && read[0].casePercent == 40 && read[0].percent == 80)
}

// MARK: - App info, identity, updates, history

private func askConfigured(_ question: String, _ configure: (inout AskContext) -> Void) async -> AskAnswer? {
    var context = AskContext(report: Report(scannedAt: 0, seconds: 1, items: devItems), facts: FakeFacts())
    configure(&context)
    return await AskEngine.preanswer(question, context: context)
}

private var fakeIdentity: MacIdentity {
    var id = MacIdentity()
    id.modelName = "MacBook Pro (14-inch, M4)"
    id.chip = "Apple M4"
    id.memoryBytes = 32 << 30
    id.macOSVersion = "15.0"
    id.macOSBuild = "24A"
    id.bootDate = FakeFacts.at.addingTimeInterval(-3 * 86_400)
    return id
}

@Test func appInfoAnswersSizeAndLastUseOfTheNamedApp() async throws {
    let big = try #require(await askConfigured("how big is GarageBand") { _ in })
    #expect(big.text.contains("GarageBand") && big.text.contains("2.1 GB"))
    #expect(big.next == .uninstall)
    let last = try #require(await askConfigured("when did I last open GarageBand") { _ in })
    #expect(last.text.contains("GarageBand") && last.text.contains("last used"))
}

@Test func appInfoSaysNotInstalledWhenAskedAndFallsThroughWhenNot() async throws {
    let missing = try #require(await askConfigured("do I have Spotify installed") { _ in })
    #expect(missing.text.contains("No installed app matches"))
    // Not an app at all: the scan answers, as before, never "no such app".
    let file = try #require(await askConfigured("how big is the sleepimage") { _ in })
    #expect(!file.text.contains("No installed app matches"))
}

@Test func identityAnswerNamesModelChipAndMacOS() async throws {
    let a = try #require(await askConfigured("what Mac do I have") { $0.identity = { @Sendable in fakeIdentity } })
    #expect(a.text.contains("MacBook Pro (14-inch, M4)") && a.text.contains("Apple M4"))
    #expect(a.text.contains("macOS 15.0") && a.text.contains("32 GB"))
    #expect(!a.text.contains("640") && !a.text.contains("Charge cycles"))
    let noReader = try #require(await askConfigured("what macOS version is this") { _ in })
    #expect(!noReader.text.contains("15.0") && !noReader.text.contains("MacBook"))
}

@Test func updatesAnswerListsWhatIsBehind() async throws {
    let summary = UpdatesSummary(
        brew: [UpdateLine(name: "Slack", installed: "4.40", available: "4.41")],
        elsewhere: [UpdateLine(name: "Zoom", installed: "6.0", available: "6.1")],
        tools: [UpdateLine(name: "ripgrep", installed: "14", available: "15")])
    let a = try #require(await askConfigured("any updates available") { $0.updates = { @Sendable in summary } })
    #expect(a.text.contains("Slack") && a.text.contains("4.40") && a.text.contains("4.41"))
    #expect(a.text.contains("Zoom") && a.text.contains("ripgrep"))
    #expect(a.next == .updates)
    let none = try #require(await askConfigured("what's outdated") { $0.updates = { @Sendable in UpdatesSummary() } })
    #expect(none.text.contains("Nothing is behind"))
    let noReader = try #require(await askConfigured("any updates available") { _ in })
    #expect(!noReader.text.contains("Slack"))
}

private var fakeHistory: [RemovalRecord] {
    let day: TimeInterval = 86_400
    return [
        RemovalRecord(
            id: "old", date: FakeFacts.at.addingTimeInterval(-30 * day),
            moved: [MovedItem(original: "/Users/me/Library/Caches/Old", trashed: "/Users/me/.Trash/Old", bytes: gb)],
            refused: []),
        RemovalRecord(
            id: "last", date: FakeFacts.at,
            moved: [
                MovedItem(original: "/Users/me/Library/Caches/Foo", trashed: "/Users/me/.Trash/Foo", bytes: gb),
                MovedItem(original: "/Users/me/Library/Caches/Bar", trashed: "/Users/me/.Trash/Bar", bytes: gb / 2),
            ], refused: []),
    ]
}

@Test func historyAnswerNamesTheLastCleanAndItsUndo() async throws {
    let a = try #require(await askConfigured("what did I delete last") { $0.history = { @Sendable in fakeHistory } })
    #expect(a.text.contains("Foo") && a.text.contains("Bar"))
    #expect(a.text.contains("put it back"))
    #expect(a.next == .history)
    let undone = try #require(
        await askConfigured("undo my last clean") {
            $0.history = { @Sendable in [RemovalRecord(id: "u", date: FakeFacts.at, moved: fakeHistory[1].moved, refused: [], undone: true)]
            }
        })
    #expect(undone.text.contains("already undone"))
    let empty = try #require(await askConfigured("what did I delete last") { $0.history = { @Sendable in [] } })
    #expect(empty.text.contains("not moved anything"))
}

@Test func aCheckupNamesAccessoriesThatNeedACharge() async throws {
    let low = AccessoryBattery(name: "Alex’s AirPods Pro", percent: 10, left: 10, right: 12, casePercent: 90)
    let a = try #require(await askConfigured("give me a full checkup") { $0.accessories = { @Sendable in [low] } })
    #expect(a.text.contains("AirPods Pro") && a.text.contains("10%"))
}

@Test func heaviestAndUnusedAppsOfferUninstallAndKeepNeverApartFromOld() async {
    let facts = FakeFacts()
    let heavy = await ask("what's the heaviest app on my Mac", facts)
    #expect(facts.read == [.apps])
    // App sizes use the one size rule of the app: decimal units, one decimal under 100.
    #expect(heavy.text.hasPrefix("Your heaviest apps: Xcode 12.9 GB, GarageBand 2.1 GB, Old Game 1.1 GB, Music 1.1 GB."))
    #expect(heavy.next == .uninstall && heavy.items.isEmpty)
    let unused = await ask("which apps I don't use", facts)
    #expect(unused.text.contains("Not used in over 90 days: 1 app,"))
    #expect(unused.text.contains("GarageBand (2.1 GB, last used 2024-11-01)"))
    // No date is "no record", never "never opened".
    #expect(!unused.text.lowercased().contains("never"))
    #expect(unused.text.contains("No record of when 2 apps were last used (Old Game, Tiny)"))
    // Running now: not unused, whatever its date.
    #expect(!unused.text.contains("Music") && !unused.text.contains("Xcode"))
    #expect(unused.next == .uninstall)
    // Spotlight off: no app is called unused.
    let off = await ask("which apps I don't use", FakeFacts(spotlight: false))
    #expect(off.text.hasPrefix("I have no record of when your apps were used") && !off.text.contains("GarageBand"))
    // The only old app is running: say so, not "every app was used in the last 90 days".
    let onlyRunning = FakeFacts()
    onlyRunning.appFacts = AppFacts(
        takenAt: FakeFacts.at,
        apps: [
            AppFact(name: "Music", bytes: gb, lastUsed: .date(FakeFacts.at - 500 * 86_400), running: true),
            AppFact(name: "Notes", bytes: gb, lastUsed: .date(FakeFacts.at - 86_400)),
            AppFact(name: "Tiny", bytes: nil, lastUsed: .unknown),
        ])
    let hidden = await ask("which apps I don't use", onlyRunning)
    #expect(!hidden.text.contains("Every app"))
    #expect(hidden.text.contains("1 app last used over 90 days ago is running now"))
    #expect(hidden.text.contains("No record of when 1 app was last used (Tiny)"))
}

@Test func missingFactsAreSaidMissingNeverInvented() async {
    let a = await ask("what uses the CPU", FakeFacts(processes: false))
    #expect(a.text.hasPrefix("I could not read what is running just now"))
    #expect(a.facts?.contains("Processes: could not be read.") == true)
    let none = await RuleAsker(context: AskContext(report: nil)).ask("what's killing my battery")
    #expect(none.text == "Live facts about this Mac (CPU, memory, battery, apps) are not available here.")
}

@Test func liveQuestionsNeedNoScanAndSystemAnswerHasEveryNumber() async {
    let facts = FakeFacts()
    let a = await ask("how is my Mac doing", facts)
    #expect(Set(facts.read) == [.system, .power])
    #expect(a.text.hasPrefix("Your Mac is under some strain: memory is tight, it is running warm."))
    for part in [
        "Running for 2 days, 1 hour since the last restart", "Processor: 42% busy", "Memory: 12 GB of 16 GB in use",
        "Disk: 53.7 GB free of 537 GB", "Battery: 41%",
    ] {
        #expect(a.text.contains(part), "\(part)")
    }
}

@Test func spotlightDatesMapToLastUsedAndRunningAppsAreMarked() async throws {
    let used = Date(timeIntervalSince1970: 1_700_000_000)
    let list = [("Dated", 5), ("NoDate", 5), ("Open", 5), ("Unmeasured", 0)].map { name, bytes in
        InstalledApp(
            bundleID: "b.\(name)", name: name, path: "/Applications/\(name).app", version: nil, bytes: UInt64(bytes), cask: nil)
    }
    let live = LiveMacFacts(
        runner: .none, installedApps: { list },
        dates: { _ in ["/Applications/Dated.app": AppDates(lastUse: AppLastUse(date: used, source: .spotlight))] },
        runningApps: { ["/Applications/Open.app"] })
    let facts = try #require(await live.apps())
    let byName = Dictionary(uniqueKeysWithValues: facts.apps.map { ($0.name, $0) })
    #expect(byName["Dated"]?.lastUsed == .date(used) && byName["Dated"]?.running == false)
    // No Spotlight date is "unknown": Spotlight has no value that means "never opened".
    #expect(byName["NoDate"]?.lastUsed == .unknown)
    #expect(byName["Open"]?.lastUsed == .unknown && byName["Open"]?.running == true)
    #expect(byName["Unmeasured"]?.bytes == nil)
    // The running list comes from the process paths, by the app that owns each process.
    #expect(
        ProcessGroups.bundle(of: "/Applications/Slack.app/Contents/Frameworks/Slack Helper.app/Contents/MacOS/Slack Helper")
            == "/Applications/Slack.app")
    #expect(ProcessGroups.bundle(of: "/usr/libexec/sandboxd") == nil)
}

@Test func answersAboutFactsCarryThemThroughJSON() throws {
    let answer = AskAnswer(text: "t", items: [], source: .rules, facts: "Battery: 41%", next: .uninstall)
    let back = try JSONDecoder().decode(AskAnswer.self, from: JSONEncoder().encode(answer))
    #expect(back == answer)
    // Old answers without the new fields still decode.
    let old = try JSONDecoder().decode(AskAnswer.self, from: Data(#"{"text":"t","items":[],"source":"rules"}"#.utf8))
    #expect(old.facts == nil && old.next == nil)
}

/// `clm ask` routes before it knows whether a scan exists. A duplicates question must stay a duplicates question with no
/// saved scan, so it is answered without one; the feed is what says the tool is there.
@Test func aDuplicatesQuestionNeedsNoScanWhenTheFeedIsThere() {
    var withFeed = AskContext(report: nil)
    withFeed.duplicates = { @Sendable in nil }
    #expect(AskRouter.route("do I have duplicate files?", tools: AskTools(withFeed)) == .duplicates)
    #expect(AskRouter.route("do I have duplicate files?", tools: AskTools(AskContext(report: nil))) != .duplicates)
}

@Test func askGetsAnOwnFileDateWhenSpotlightHasNone() async throws {
    let home = NSTemporaryDirectory() + "clm-askdates-" + UUID().uuidString
    defer { try? FileManager.default.removeItem(atPath: home) }
    try FileManager.default.createDirectory(atPath: home + "/Library/Preferences", withIntermediateDirectories: true)
    #expect(FileManager.default.createFile(atPath: home + "/Library/Preferences/com.example.saver.plist", contents: Data("x".utf8)))
    let app = InstalledApp(
        bundleID: "com.example.saver", name: "Saver", path: "/Applications/Saver.app", version: nil, bytes: 1, cask: nil)
    let live = LiveMacFacts(
        runner: .none, installedApps: { [app] },
        dates: { AppLastUse.read(apps: $0, home: home, screenTime: [:], spotlight: { _ in nil }) },
        runningApps: { [] })
    let facts = try #require(await live.apps())
    guard case .date(let d) = facts.apps.first?.lastUsed else {
        Issue.record("expected a date from the app's own file")
        return
    }
    #expect(abs(d.timeIntervalSinceNow) < 60)
}

/// Settings' "Apps count as unused after" reaches the answer, not the built-in 90 days.
@Test func theUnusedAnswerFollowsTheSpanFromSettings() async {
    let answer = await FactsAnswerer(facts: FakeFacts(), unusedSpan: 30).answer([.unusedApps], question: "which apps I don't use")
    #expect(answer.text.contains("over 30 days") || answer.text.contains("last 30 days"))
    #expect(!answer.text.contains("90 days"))
}
