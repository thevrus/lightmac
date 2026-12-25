// Ask's Activity questions ("what's killing my battery", "why is my Mac slow", "what's using memory"): the route, and
// answers written from a fake reading of the Activity screen's readers. Nothing here reads this Mac or runs a tool.
import Foundation
import Testing

@testable import CleanKit

private let gb: UInt64 = 1 << 30
private let at = Date(timeIntervalSince1970: 1_765_000_000)  // 05:46:40 UTC

private func app(_ name: String, pids: Int, cpu: Double, memory: Double, energy: Double?, system: Bool = false) -> ActivityApp {
    ActivityApp(
        name: name, bundle: system ? nil : "/Applications/\(name).app", pids: (0..<pids).map { Int32(500 + $0) }, cpu: cpu,
        memoryBytes: UInt64(memory * Double(gb)), energy: energy)
}

/// A busy MacBook on battery, as the Activity screen would read it.
private func reading(sample: Bool = true, energy: Bool = true) -> ActivityReading {
    let apps = [
        app("Google Chrome", pids: 23, cpu: 64, memory: 4.2, energy: energy ? 28 : nil),
        app("zoom.us", pids: 4, cpu: 48, memory: 0.9, energy: energy ? 21 : nil),
        app("WindowServer", pids: 1, cpu: 14, memory: 0.7, energy: energy ? 6 : nil, system: true),
        app("kernel_task", pids: 1, cpu: 9, memory: 2.9, energy: energy ? 0 : nil, system: true),
    ]
    var m = LiveMetrics(takenAt: at)
    m.cpu = 0.34
    m.cores = 8
    m.memoryTotal = 16 * gb
    m.memoryUsed = 11 * gb
    m.swapUsed = 0
    m.pressure = .normal
    var b = BatteryHealth(verdict: .good)
    b.chargePercent = 76
    b.charge = .onBattery
    m.battery = b
    let s = ActivitySample(takenAt: at, apps: apps, processes: [], networkMeasured: false, gpuMeasured: false)
    return ActivityReading(sample: sample ? s : nil, metrics: m)
}

private let writer = ActivityAnswer(timeZone: TimeZone(identifier: "UTC")!)

private func context(_ reader: ActivityReader?, facts: (any MacFactsProvider)? = nil) -> AskContext {
    var c = AskContext(report: Report(scannedAt: 0, seconds: 1, items: []), rules: [], now: 3600, facts: facts)
    c.activity = reader
    return c
}

private final class Reads: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    var count: Int { lock.withLock { n } }
    func add() { lock.withLock { n += 1 } }
}

private func fakeReader(_ reads: Reads, _ r: ActivityReading = reading()) -> ActivityReader {
    ActivityReader {
        reads.add()
        return r
    }
}

/// Live facts with only what keeps the Mac awake; the rest is read from Activity.
private struct AwakeFacts: MacFactsProvider {
    func processes() async -> ProcessFacts? {
        ProcessFacts(
            takenAt: at, seconds: 1, cpuBusy: 0.2, processCount: 3,
            rows: [ProcessRow(name: "Old Reader", cpu: 99, memoryBytes: 1, energy: 99)])
    }
    func power() async -> PowerFacts {
        PowerFacts(
            takenAt: at, battery: nil, timeRemaining: nil,
            blockers: [SleepBlocker(process: "zoom.us", what: "display sleep", reason: "In a meeting")])
    }
    func apps() async -> AppFacts? { nil }
    func systemState() async -> SystemFacts { SystemFacts(takenAt: at) }
}

// MARK: - Routing

/// Phrasings that must reach Activity's readers, with the numbers they ask for.
private let hits: [(String, [FactTopic])] = [
    ("what's killing my battery", [.energy]),
    ("What is eating my battery?", [.energy]),
    ("which app drains my battery the most", [.energy]),
    ("why is my Mac slow", [.cpu, .memory]),
    ("my macbook is so laggy today", [.cpu, .memory]),
    ("why is everything sluggish", [.cpu, .memory]),
    ("what's using memory", [.memory]),
    ("what is using all my RAM?", [.memory]),
    ("is Chrome using a lot of memory", [.memory]),
    ("which app uses the most CPU", [.cpu]),
    ("what's using my network", [.network]),
    ("which app is downloading the most", [.network]),
    ("what's using my GPU", [.gpu]),
    ("how hot is my Mac", [.temperature]),
    ("what temperature is my Mac", [.temperature]),
    ("what is hogging my processor", [.cpu]),
    ("why are my fans so loud", [.cpu]),
    ("Which process uses the most CPU or memory?", [.cpu, .memory]),
    ("what's running right now", [.cpu, .memory, .energy]),
    ("what apps are running", [.cpu, .memory, .energy]),
    ("which apps use the most resources", [.cpu, .memory, .energy]),
    ("what does activity monitor say", [.cpu, .memory, .energy]),
]

@Test(arguments: hits)
func activityQuestionsReachActivitysReaders(question: String, topics: [FactTopic]) {
    #expect(AskRouter.route(question, tools: AskTools(context(nil))) == .activity(topics), "\(question)")
}

/// Near misses keep the route they had: battery state, sleep, the Mac in general, startup, Homebrew services, the disk.
private let misses: [(String, AskRoute)] = [
    ("is my battery healthy", .facts([.battery])),
    ("battery cycle count", .facts([.battery])),
    ("what keeps my Mac awake", .facts([.sleep])),
    ("is safari draining battery while i sleep", .facts([.energy, .sleep])),
    ("how is my Mac doing", .facts([.system])),
    ("which app takes the most space", .facts([.heaviestApps])),
    ("which apps don't I use", .facts([.unusedApps])),
    ("is postgres running", .brewServices),
    ("what's running in the background from Homebrew", .subject("homebrew")),
    ("what runs at login", .startup),
    ("show me the apps running at startup", .startup),
    ("why is my disk full and my Mac slow", .scan),
    ("how much space is left", .facts([.system])),
    ("what can I delete", .scan),
    ("write me a python script", .notAnswerable),
    ("what's the weather", .notAnswerable),
]

@Test(arguments: misses)
func nearMissesKeepTheirRoute(question: String, route: AskRoute) {
    #expect(AskRouter.route(question, tools: AskTools(context(nil))) == route, "\(question)")
}

// MARK: - Answers

@Test func aBatteryAnswerLeadsWithTheVerdictThenNamesTheAppsWithTheirShares() {
    let a = writer.answer([.energy], reading(), question: "what's killing my battery")
    #expect(
        a.text.hasPrefix(
            "Google Chrome is using the most battery.\n\n\u{2022} Google Chrome: 51% of what apps use\n\u{2022} zoom.us: 38% of what apps use"
        ))
    #expect(a.text.contains("Your battery is at 76%, not plugged in."))
    // macOS's own processes are not named, and none of the technical words are in the answer.
    for word in ["WindowServer", "kernel_task", "processes", "05:46:40", "sampled", "Activity"] {
        #expect(!a.text.contains(word), "\(word)")
    }
    #expect(a.next == .activity && a.items.isEmpty && a.source == .rules)
    #expect(a.facts?.contains("Energy impact: Google Chrome (23 processes) 28; zoom.us (4 processes) 21; WindowServer 6.0") == true)
}

@Test func aSlowMacAnswerSaysHowBusyItIsThenWhatToLookAt() {
    let a = writer.answer([.cpu, .memory], reading(), question: "why is my Mac slow")
    // 34% busy, 11 of 16 GB with normal pressure: moderate CPU and fine memory, in one verdict line.
    #expect(a.text.hasPrefix("Your Mac isn't working hard right now. Memory is fine: 11 GB of 16 GB is in use."))
    // An app in both lists is one line.
    #expect(a.text.contains("\u{2022} Google Chrome: 8% of the processor, 4.2 GB of memory"))
    #expect(a.text.components(separatedBy: "\u{2022} Google Chrome").count == 2)
    // Memory is fine, so no one is told to quit anything.
    #expect(!a.text.contains("Quitting"))
    #expect(a.text.hasSuffix("The Status screen shows this live."))
    for word in ["WindowServer", "kernel_task", "swap", "pressure", "cores", "processes", "Sampled", "share of the whole CPU"] {
        #expect(!a.text.contains(word), "\(word)")
    }
    // At most a few points, one per line.
    #expect(a.text.components(separatedBy: "\n").filter { $0.hasPrefix("\u{2022} ") }.count <= 4)
    // The technical detail is one click away.
    #expect(
        a.facts?.contains("Whole Mac (at 05:46:40): CPU 34%, memory 11 GB of 16 GB, pressure normal, no swap, battery 76%, on battery")
            == true)
}

@Test func tightMemoryAdvisesFreeingItFromTheBiggestApp() {
    var tight = reading()
    tight.metrics?.pressure = .busy
    let a = writer.answer([.memory], tight, question: "what's using memory")
    #expect(a.text.hasPrefix("Your Mac is short on memory: 11 GB of 16 GB is in use."))
    #expect(a.text.contains("\u{2022} Google Chrome: 4.2 GB of memory"))
    #expect(a.text.contains("Quitting Google Chrome frees the most memory."))
}

@Test func aNamedAppGetsItsOwnLine() {
    let a = writer.answer([.memory], reading(), question: "is Chrome using a lot of memory")
    #expect(a.text.contains("\u{2022} Google Chrome: 8% of the processor, 4.2 GB of memory, 51% of what apps use for energy"))
    // Said once: the memory list does not repeat it.
    #expect(a.text.components(separatedBy: "\u{2022} Google Chrome").count == 2)
}

@Test func aCacheAskedAboutToSaveMemoryIsSaidToBeOnDisk() {
    let a = writer.answer([.memory], reading(), question: "can I delete Chrome's cache to save memory")
    #expect(a.text.contains("A cache is on disk, not in memory"))
}

@Test func whatCouldNotBeReadIsSaidNeverGuessed() {
    let none = writer.answer([.cpu], reading(sample: false), question: "why is my Mac slow")
    #expect(none.text.hasPrefix("I could not read what each app uses just now. The Status screen shows it live.") && none.next == .activity)
    #expect(none.facts?.contains("Status: could not be read.") == true)
    let noEnergy = writer.answer([.energy], reading(energy: false), question: "what's killing my battery")
    #expect(noEnergy.text.hasPrefix("macOS did not say how much energy each app uses just now."))
    // An idle Mac: nobody is "using the most".
    var idle = reading()
    idle.sample?.apps = [app("Finder", pids: 1, cpu: 0.4, memory: 0.3, energy: 0.1)]
    let quiet = writer.answer([.cpu, .energy], idle, question: "what's running")
    #expect(quiet.text.contains("Your Mac isn't working hard right now.") && quiet.text.contains("Nothing is using much energy right now."))
}

/// Ask may point to Activity; it never quits, stops or removes anything, and never tells the person to.
@Test func anActivityAnswerIsReadOnly() {
    for topics in [[FactTopic.cpu], [.memory], [.energy], [.cpu, .memory, .energy]] {
        let a = writer.answer(topics, reading(), question: "what's running")
        let words = AskRouter.padded(a.text)
        for verb in ["quit", "kill", "force", "terminate", "stop", "close", "delete", "remove"] {
            #expect(!words.contains(" \(verb) "), "\(topics): \(verb)")
        }
        #expect(a.items.isEmpty && a.next == .activity)
    }
}

// MARK: - Through Ask

@Test func askReadsActivityOnceAndAddsWhatKeepsTheMacAwake() async throws {
    let reads = Reads()
    let a = try #require(await AskEngine.preanswer("what's killing my battery", context: context(fakeReader(reads), facts: AwakeFacts())))
    #expect(reads.count == 1)
    #expect(
        a.text.contains("Google Chrome is using the most battery") && a.text.contains("Keeping the Mac awake: zoom.us stops display sleep"))
    // The live facts' own process sample is not what the answer names.
    #expect(!a.text.contains("Old Reader") && a.next == .activity)
}

@Test func otherQuestionsNeverReadActivity() async {
    let reads = Reads()
    for q in ["is my battery healthy", "how much space is left", "what keeps my Mac awake", "what starts with my Mac"] {
        _ = await AskEngine.preanswer(q, context: context(fakeReader(reads), facts: AwakeFacts()))
    }
    #expect(reads.count == 0)
}

private func measuredReading() -> ActivityReading {
    let apps = [
        ActivityApp(
            name: "Google Chrome", bundle: "/Applications/Google Chrome.app", pids: [501], cpu: 60, memoryBytes: 4 * gb, energy: 20,
            downPerSecond: 1_200_000, upPerSecond: 300_000, gpu: 0.31),
        ActivityApp(
            name: "zoom.us", bundle: "/Applications/zoom.us.app", pids: [502], cpu: 40, memoryBytes: gb, energy: 10,
            downPerSecond: 50_000, upPerSecond: 400_000, gpu: 0.09),
    ]
    var m = LiveMetrics(takenAt: at)
    m.cores = 8
    m.cpu = 0.3
    m.cpuCelsius = 72.4
    m.gpuCelsius = 65.2
    m.gpu = 0.42
    m.downPerSecond = 2_000_000
    m.upPerSecond = 900_000
    m.network = "Wi-Fi"
    m.fans = [LiveMetrics.Fan(rpm: 2400, max: 6000)]
    m.heat = .warm
    return ActivityReading(
        sample: ActivitySample(takenAt: at, apps: apps, processes: [], networkMeasured: true, gpuMeasured: true), metrics: m)
}

@Test func networkAndGPUAnswersNameTheTopAppsWithTheirRates() {
    let net = writer.answer([.network], measuredReading(), question: "what's using my network")
    #expect(net.text.hasPrefix("Google Chrome is using the most network"))
    #expect(net.text.contains("MB/s") && net.text.contains("zoom.us"))
    let gpu = writer.answer([.gpu], measuredReading(), question: "what's using my GPU")
    #expect(gpu.text.hasPrefix("Google Chrome is using the most GPU"))
    #expect(gpu.text.contains("31% of the GPU"))
}

@Test func temperatureAnswerReadsSensorsAndFans() {
    let a = writer.answer([.temperature], measuredReading(), question: "how hot is my Mac")
    #expect(a.text.contains("warm"))
    #expect(a.text.contains("72°C") && a.text.contains("65°C"))
    #expect(a.text.contains("2400"))
}

@Test func unmeasuredNetworkAndGPUAreSaidNeverGuessed() {
    let net = writer.answer([.network], reading(), question: "what's using my network")
    #expect(net.text.contains("could not measure"))
    #expect(!net.text.contains("MB/s"))
    let gpu = writer.answer([.gpu], reading(), question: "what's using my GPU")
    #expect(gpu.text.contains("could not measure") || gpu.text.contains("did not say"))
}

@Test func networkQuestionsUseTheDeepReaderOnce() async throws {
    let reads = Reads()
    let deep = Reads()
    var reader = fakeReader(reads)
    reader.readDeep = { _ in
        deep.add(); return measuredReading()
    }
    let a = try #require(await AskEngine.preanswer("what's using my network", context: context(reader)))
    #expect(deep.count == 1 && reads.count == 0)
    #expect(a.text.hasPrefix("Google Chrome is using the most network"))
}

@Test func withoutActivitysReadersTheLiveFactsAnswer() async throws {
    let a = try #require(await AskEngine.preanswer("why is my Mac slow", context: context(nil, facts: AwakeFacts())))
    #expect(a.text.contains("Old Reader") && a.next == nil)
}

/// A process or app "running out of" disk space is a disk question, even with Activity's words in it.
@Test(arguments: [
    "what is running out of space on my Mac", "what's running out of storage",
    "Activity Monitor says my disk is full, what can I delete",
])
func runningOutOfSpaceIsTheScans(question: String) {
    #expect(AskRouter.route(question, tools: AskTools(context(nil))) == .scan, "\(question)")
}

@Test func onlyTheLiveReaderSaysItIsLive() {
    #expect(ActivityReader.live().isLive)
    #expect(!ActivityReader { ActivityReading(sample: nil, metrics: nil) }.isLive)
}
