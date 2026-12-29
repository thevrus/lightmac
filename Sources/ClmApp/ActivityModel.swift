import CleanKit
import Foundation
import Observation

/// A bounded rolling store: the newest `capacity` readings, oldest first. The Status charts draw from it.
/// Storage is a ring: appends write at the head index, never shifting the kept readings.
struct RingBuffer<Element> {
    let capacity: Int
    private var storage: [Element?]
    private var head = 0
    private(set) var count = 0

    init(capacity: Int) {
        self.capacity = max(1, capacity)
        storage = Array(repeating: nil, count: max(1, capacity))
    }

    var values: [Element] { (0..<count).map { storage[(head + $0) % storage.count]! } }

    mutating func append(_ element: Element) {
        if count < storage.count {
            storage[(head + count) % storage.count] = element
            count += 1
        } else {
            storage[head] = element
            head = (head + 1) % storage.count
        }
    }

    mutating func removeAll() {
        storage = Array(repeating: nil, count: storage.count)
        head = 0
        count = 0
    }
}

/// The chart series derived from the ring buffer once per reading, so views never re-map the whole history.
struct StatusSeries {
    var cpu: [Double] = []
    var gpu: [Double] = []
    var memory: [Double] = []
    var battery: [Double] = []
    var down: [Double] = []
    var up: [Double] = []
    /// The network pair's shared top edge.
    var networkPeak: Double = 1
}

/// Activity: what each app uses right now. Read only while the screen is open; the one action is an app's own Quit.
@MainActor @Observable
final class ActivityModel {
    private(set) var sample: ActivitySample?
    private(set) var now: LiveMetrics?
    private var ring = RingBuffer<LiveMetrics>(capacity: ActivityModel.kept)
    /// Readings since the screen opened, oldest first: what the sparklines draw.
    var history: [LiveMetrics] { ring.values }
    private(set) var readings = 0
    /// Connected Bluetooth devices' charges, for the Battery card's rings. Read by `watchAccessories` only
    /// while the screen is open; never anywhere else.
    private(set) var accessories: [AccessoryRing] = []
    /// When demo or test code seeded `accessories` directly: the reader waits a minute before replacing them.
    private var accessoriesSeededAt: Date?
    /// The Mac's chip name for the Health card's capsule, set by the screen when This Mac loads.
    private(set) var chipName: String?
    /// The eight cards, rebuilt once per reading instead of on every render.
    private(set) var cards: [ActivityCard] = []
    /// Chart series and peaks, derived once per reading.
    private(set) var series = StatusSeries()
    /// App readings for the chart's minute, in memory only: who made a chart rise at the moment pointed at.
    private var spikes = SpikeHistory()
    /// The core count the process table divides CPU by. Set only when it changes: a reading each second must not
    /// redraw every row of the table.
    private(set) var tableCores = Double(ProcessInfo.processInfo.activeProcessorCount)
    /// The health score behind the ring gauge, taken once per reading.
    private(set) var healthScore: Int?
    /// Bumped on every table sample: the filtered-rows memo keys on it.
    private var sampleVersion = 0
    private var appsMemo: (version: Int, sort: ActivitySort, query: String, result: [ActivityApp])?
    private var processesMemo: (version: Int, sort: ActivitySort, query: String, result: [ActivityProcess])?
    /// The table opens sorted by memory.
    var sort = ActivitySort.memory
    /// The app whose Quit was clicked, until the question is answered.
    var quitting: ActivityApp?
    /// The app whose Force Quit was clicked, until the question is answered.
    var forceQuitting: ActivityApp?
    /// Whether the screen is open: the loops below run only then.
    private(set) var watching = false
    /// Counts the times the screen opened. A loop from an earlier opening stops at its next step and changes nothing.
    private var generation = 0
    /// About a minute of readings at one a second: the width of a Status sparkline.
    static let kept = 60

    /// Every reading, for This Mac's card on the same page.
    @ObservationIgnored var onReading: (LiveMetrics) -> Void = { _ in }

    private let services: Services
    /// Which app was in front, and when. Watched for as long as LightMac runs, not only while the screen is open.
    let use: AppUse
    /// LightMac's own bundle: never offered.
    private let ownBundle: String
    init(services: Services, use: AppUse = AppUse(), ownBundle: String = Bundle.main.bundlePath) {
        self.services = services
        self.use = use
        self.ownBundle = ownBundle
        cards = ActivityCards.make(sample: nil, metrics: nil, history: [], readings: 0)
    }

    /// Runs for as long as the view's task does. When it ends, the counters are forgotten and nothing more is read.
    /// Opened again while the last opening still waits on a reading: this one takes over, and the old one only stops.
    func watch() async {
        if watching {
            // The old loops may still wait on `nettop`: their readings must not count toward this opening.
            readings = 0
            services.activity.reset()
        }
        generation += 1
        let gen = generation
        watching = true
        // A list from the last opening may name an app used since: start empty, with no CPU history.
        idleApps = []
        recentCPU = RecentCPU()
        spikes = SpikeHistory()
        defer {
            if generation == gen {
                watching = false
                readings = 0
                services.activity.reset()
            }
        }
        async let apps: Void = watchApps(gen)
        async let accessoriesTask: Void = watchAccessories(gen)
        while !Task.isCancelled, generation == gen {
            let read = services.metrics
            let m = await Background.run(qos: .utility) { read() }
            guard !Task.isCancelled, generation == gen else { break }
            take(m)
            try? await Task.sleep(for: .seconds(1))
        }
        await apps
        await accessoriesTask
    }

    /// Bluetooth accessory charges on their own cadence, so `system_profiler` (about a second, off the main
    /// thread) never blocks the one-second metrics loop. HID charges are cheap and read often; the profiler
    /// runs on the first pass, when the HID set changes, and at least every five minutes.
    private func watchAccessories(_ gen: Int) async {
        if let seededAt = accessoriesSeededAt {
            try? await Task.sleep(for: .seconds(max(0, 60 - Date().timeIntervalSince(seededAt))))
        }
        var profilerRings: [AccessoryRing] = []
        var lastProfiler = Date.distantPast
        var lastHIDNames: Set<String> = []
        while !Task.isCancelled, generation == gen {
            let hid = await Background.run(qos: .utility) { AccessoryRings.readHID() }
            guard !Task.isCancelled, generation == gen else { break }
            let names = Set(hid.map(\.name))
            if Date().timeIntervalSince(lastProfiler) >= 300 || names != lastHIDNames {
                profilerRings = await Background.run(qos: .utility) { AccessoryRings.readProfiler() }
                guard !Task.isCancelled, generation == gen else { break }
                lastProfiler = Date()
                lastHIDNames = names
            }
            accessories = AccessoryRings.merge(profiler: profilerRings, hid: hid)
            try? await Task.sleep(for: .seconds(15))
        }
    }

    private func watchApps(_ gen: Int) async {
        while !Task.isCancelled, generation == gen {
            let started = Date()
            if let s = await services.activity.sample(), !Task.isCancelled, generation == gen { take(s) }
            // `nettop` takes five seconds by itself; the fakes are quicker and wait the same.
            try? await Task.sleep(for: .seconds(max(1, 5 - Date().timeIntervalSince(started))))
        }
    }

    func take(_ m: LiveMetrics) {
        now = m
        onReading(m)
        ring.append(m)
        let cores = Double(max(1, m.cores ?? ProcessInfo.processInfo.activeProcessorCount))
        if cores != tableCores { tableCores = cores }
        healthScore = HealthScore(m).score
        let kept = ring.values
        func chartSeries(_ value: (LiveMetrics) -> Double?) -> [Double] { kept.map { value($0) ?? 0 } }
        series = StatusSeries(
            cpu: chartSeries(\.cpu), gpu: chartSeries(\.gpu), memory: chartSeries(\.memory),
            battery: chartSeries { $0.battery?.chargePercent.map(Double.init) },
            down: chartSeries(\.downPerSecond), up: chartSeries(\.upPerSecond))
        series.networkPeak = max((series.down + series.up).max() ?? 0, 1)
        rebuildCards()
    }

    /// Sets the accessory rings directly, for the demo and tests; the watch loop reads them itself.
    func takeAccessories(_ rings: [AccessoryRing]) {
        accessories = AccessoryRings.ordered(rings)
        accessoriesSeededAt = Date()
    }

    func take(_ s: ActivitySample) {
        sample = s
        readings += 1
        sampleVersion += 1
        recentCPU.add(Dictionary(s.apps.map { ($0.id, $0.cpu) }, uniquingKeysWith: +), at: s.takenAt)
        spikes.add(s, cores: Int(tableCores))
        refreshIdle()
        rebuildCards()
    }

    /// The chip name from This Mac, once it loads: the cards are rebuilt with it in the Health capsule.
    func setChip(_ chip: String?) {
        guard chip != chipName else { return }
        chipName = chip
        rebuildCards()
    }

    /// The line a card shows while the pointer is on its chart `back` readings before the newest: when, then who rose
    /// most in the ten seconds before ("12s ago · Aside +24%"), or who used the most then ("Mail 30%") when nothing
    /// rose. Nil for a card whose chart is not a minute of readings.
    func moment(_ kind: ActivityCard.Kind, back: Int) -> String? {
        let measure: SpikeHistory.Measure
        switch kind {
        case .cpu: measure = .cpu
        case .gpu: measure = .gpu
        case .memory: measure = .memory
        case .network: measure = .network
        default: return nil
        }
        let kept = history
        let index = kept.count - 1 - back
        guard kept.indices.contains(index) else { return nil }
        let at = kept[index].takenAt
        let ago = Int(Date().timeIntervalSince(at).rounded())
        let when = index == kept.count - 1 || ago < 1 ? L10n.t("Now") : L10n.t("%@s ago", String(ago))
        // No app reading near that moment: say so rather than claim nothing stood out.
        guard let culprits = spikes.culprits(measure, at: at) else { return when + " · " + L10n.t("Reading apps") }
        let names = culprits.map { culprit in
            let amount = SpikeWords.amount(measure, culprit.amount)
            return culprit.rose ? "\(culprit.name) +\(amount)" : "\(culprit.name) \(amount)"
        }
        guard !names.isEmpty else { return when + " · " + L10n.t("No app stood out") }
        return ([when] + names).joined(separator: " · ")
    }

    private func rebuildCards() {
        cards = ActivityCards.make(sample: sample, metrics: now, history: history, readings: readings, chip: chipName)
    }

    var apps: [ActivityApp] { sort.sorted(sample?.apps ?? []) }

    /// The table's rows: the sorted apps the search matches, by name or by the grey line under it.
    /// Memoised: the body asks on every render, but the answer only changes with a new sample, sort or search.
    func filteredApps(_ query: String) -> [ActivityApp] {
        if let memo = appsMemo, memo.version == sampleVersion, memo.sort == sort, memo.query == query { return memo.result }
        let q = query.trimmingCharacters(in: .whitespaces)
        let result =
            q.isEmpty
            ? tableApps
            : tableApps.filter {
                $0.name.localizedCaseInsensitiveContains(q) || ($0.macOSSummary?.localizedCaseInsensitiveContains(q) ?? false)
            }
        appsMemo = (sampleVersion, sort, query, result)
        return result
    }

    /// Every process the search matches, sorted the way the table is.
    func filteredProcesses(_ query: String) -> [ActivityProcess] {
        if let memo = processesMemo, memo.version == sampleVersion, memo.sort == sort, memo.query == query { return memo.result }
        let q = query.trimmingCharacters(in: .whitespaces)
        let result =
            q.isEmpty
            ? processes
            : processes.filter {
                $0.name.localizedCaseInsensitiveContains(q) || $0.app.localizedCaseInsensitiveContains(q)
            }
        processesMemo = (sampleVersion, sort, query, result)
        return result
    }

    var processes: [ActivityProcess] {
        let list = sample?.processes ?? []
        switch sort {
        case .name: return list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .cpu: return list.sorted { $0.cpu > $1.cpu }
        case .memory: return list.sorted { $0.memoryBytes > $1.memoryBytes }
        case .energy: return list.sorted { ($0.energy ?? 0) > ($1.energy ?? 0) }
        case .network:
            return list.sorted { ($0.downPerSecond ?? 0) + ($0.upPerSecond ?? 0) > ($1.downPerSecond ?? 0) + ($1.upPerSecond ?? 0) }
        case .gpu: return list.sorted { ($0.gpu ?? 0) > ($1.gpu ?? 0) }
        case .threads: return list.sorted { ($0.threads ?? 0) > ($1.threads ?? 0) }
        case .pid: return list.sorted { $0.pid > $1.pid }
        }
    }

    // MARK: Not used lately

    /// Open apps that have not been in front for two hours or more, longest first. Worked out on each reading, not
    /// by the view. Only apps Quit may ask (never a part of macOS, never LightMac itself), and only ones worth quitting:
    /// 300 MB or more, and not busy in the background (see `IdleApps.busyCPU`).
    private(set) var idleApps: [(app: ActivityApp, unused: TimeInterval)] = []
    private var recentCPU = RecentCPU()

    func refreshIdle() {
        let candidates = (sample?.apps ?? []).filter { a in
            mayAsk(a) && a.memoryBytes >= IdleApps.smallMemory && !recentCPU.busy(a.id)
        }
        let byBundle = Dictionary(candidates.compactMap { a in a.bundle.map { ($0, a) } }, uniquingKeysWith: { a, _ in a })
        // One look at the running apps for the whole list.
        let open = services.quitter.open(Array(byBundle.keys))
        idleApps = use.idle(open.map { ($0.key, $0.value) }).compactMap { idle in byBundle[idle.path].map { ($0, idle.unused) } }
    }

    // MARK: Quit

    /// Only a normal app that is running now: never a part of macOS, never a process without an app.
    func canQuit(_ app: ActivityApp) -> Bool {
        guard mayAsk(app), let bundle = app.bundle else { return false }
        return services.quitter.canQuit(bundle)
    }

    /// The checks that need no look at the running apps.
    private func mayAsk(_ app: ActivityApp) -> Bool {
        guard !app.isMacOS, let bundle = app.bundle else { return false }
        return bundle != ownBundle
    }

    func askToQuit(_ app: ActivityApp) {
        guard canQuit(app) else { return }
        quitting = app
    }

    @discardableResult
    func quit(_ app: ActivityApp) -> Bool {
        quitting = nil
        guard canQuit(app), let bundle = app.bundle else { return false }
        return services.quitter.quit(bundle)
    }

    /// What Force Quit would do for a row: force-quit a normal app, end the person's own processes of a row that is
    /// not one (a tool, the helpers of a closed app), or nothing, with the line that says why.
    func forceQuitPlan(_ app: ActivityApp) -> ForceQuitPlan {
        if canQuit(app), let bundle = app.bundle { return .app(bundle: bundle) }
        if app.bundle == ownBundle { return .refused(ForceQuitWords.isLightMac) }
        if app.isMacOS { return .refused(ForceQuitWords.partOfMacOS) }
        let refusals = app.pids.map { pid in
            ProcessEnding.refusal(
                pid: pid, owner: services.quitter.owner(pid), name: app.name, path: services.quitter.path(pid), ownBundle: ownBundle)
        }
        let allowed = zip(app.pids, refusals).filter { $0.1 == nil }.map(\.0)
        if !allowed.isEmpty { return .processes(allowed) }
        return .refused(refusals.contains(.lightMac) ? ForceQuitWords.isLightMac : ForceQuitWords.notYours)
    }

    /// Clicked Force Quit: asks first, and the question says unsaved work is lost.
    func askToForceQuit(_ app: ActivityApp) {
        if case .refused = forceQuitPlan(app) { return }
        forceQuitting = app
    }

    /// The line Force Quit's failure shows, until it is read.
    var forceQuitFailure: String?

    /// Answered yes: the app is closed at once, without being asked about unsaved work. Processes are asked to end,
    /// then forced after two seconds; the table reads again as soon as they are gone.
    @discardableResult
    func forceQuit(_ app: ActivityApp) -> Bool {
        forceQuitting = nil
        switch forceQuitPlan(app) {
        case .refused: return false
        case .app(let bundle):
            let done = services.quitter.forceQuit(bundle)
            if !done { forceQuitFailure = ForceQuitWords.failed(app.name) }
            return done
        case .processes(let pids):
            let targets = pids.map { (pid: $0, path: services.quitter.path($0)) }
            let end = services.quitter.end
            Task {
                let left = await end(targets)
                if !left.isEmpty { forceQuitFailure = ForceQuitWords.failed(app.name) }
                await readAgain()
            }
            return true
        }
    }

    /// One reading now, so a row that just ended leaves the table without waiting for the next pass.
    private func readAgain() async {
        guard watching, let s = await services.activity.sample(), watching else { return }
        take(s)
    }

    // MARK: Table rows

    /// The table's apps: macOS's loose processes gathered under one "macOS" row (see `StatusRows`).
    var tableApps: [ActivityApp] { sort.sorted(StatusRows.make(sample?.apps ?? [])) }

    /// The processes of a row, sorted the way the table is: what it shows when opened.
    func members(of app: ActivityApp) -> [ActivityProcess] {
        let wanted = Set(app.pids)
        return processes.filter { wanted.contains($0.pid) }
    }
}

/// The Status table's rows. Every loose process macOS ships (no app of its own, run from where only macOS installs)
/// folds into one "macOS" row, its numbers the sum of theirs. WindowServer and kernel_task keep their own rows: they
/// are often the busiest thing on the Mac and the names people look for. Apps, and loose processes that are not
/// macOS's (node, an agent in /opt), stay as they are; same-name processes already share a row (`ActivityGroups`).
enum StatusRows {
    static let standAlone: Set<String> = ["WindowServer", "kernel_task"]
    static let macOSName = "macOS"

    static func make(_ apps: [ActivityApp]) -> [ActivityApp] {
        var out: [ActivityApp] = []
        var group: ActivityApp?
        for a in apps {
            guard a.bundle == nil, a.isMacOS, !standAlone.contains(a.name) else {
                out.append(a)
                continue
            }
            guard var g = group else {
                var first = ActivityApp(
                    name: macOSName, bundle: nil, pids: a.pids, cpu: a.cpu, memoryBytes: a.memoryBytes, energy: a.energy,
                    threads: a.threads, downPerSecond: a.downPerSecond, upPerSecond: a.upPerSecond, gpu: a.gpu)
                first.isMacOSGroup = true
                group = first
                out.append(first)
                continue
            }
            g.pids += a.pids
            g.cpu += a.cpu
            g.memoryBytes += a.memoryBytes
            g.energy = sum(g.energy, a.energy)
            g.threads = sum(g.threads, a.threads)
            g.downPerSecond = sum(g.downPerSecond, a.downPerSecond)
            g.upPerSecond = sum(g.upPerSecond, a.upPerSecond)
            g.gpu = sum(g.gpu, a.gpu).map { min(1, $0) }
            group = g
        }
        guard let group, let at = out.firstIndex(where: { $0.isMacOSGroup }) else { return out }
        out[at] = group
        return out
    }

    private static func sum<T: AdditiveArithmetic>(_ a: T?, _ b: T?) -> T? {
        guard a != nil || b != nil else { return nil }
        return (a ?? .zero) + (b ?? .zero)
    }
}

enum ActivityMode: String, CaseIterable {
    case basic, detailed
    var title: String { self == .basic ? L10n.t("Basic") : L10n.t("Detailed") }
}

enum ActivitySort: String, CaseIterable {
    case name, cpu, memory, energy, network, gpu, threads, pid

    var title: String {
        switch self {
        case .name: L10n.t("Name")
        case .cpu: L10n.t("CPU")
        case .memory: L10n.t("Memory")
        case .energy: L10n.t("Energy")
        case .network: L10n.t("Network")
        case .gpu: L10n.t("GPU")
        case .threads: L10n.t("Threads")
        case .pid: L10n.t("Process number")
        }
    }

    func sorted(_ apps: [ActivityApp]) -> [ActivityApp] {
        switch self {
        case .name: apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .cpu: apps.sorted { $0.cpu > $1.cpu }
        case .memory: apps.sorted { $0.memoryBytes > $1.memoryBytes }
        case .energy: apps.sorted { ($0.energy ?? 0) > ($1.energy ?? 0) }
        case .network: apps.sorted { ($0.network ?? 0) > ($1.network ?? 0) }
        case .gpu: apps.sorted { ($0.gpu ?? 0) > ($1.gpu ?? 0) }
        case .threads: apps.sorted { ($0.threads ?? 0) > ($1.threads ?? 0) }
        case .pid: apps.sorted { ($0.pids.first ?? 0) > ($1.pids.first ?? 0) }
        }
    }
}

/// One card of the grid: a big number with its unit, a small word top right, a small chart and a line under it. The five
/// that apps use (Battery, CPU, Memory, Network, GPU) also say who uses the most, and the top three apps.
struct ActivityCard: Identifiable {
    enum Kind: CaseIterable { case health, cpu, gpu, memory, battery, disk, network, temperature }
    enum Chart {
        case trend([Double], top: Double?)
        case meter(Double)
        case none
    }
    struct Top: Identifiable {
        var app: ActivityApp
        var value: String
        /// 0...1 of the first app's amount, for the bar.
        var share: Double
        var id: String { app.id }
    }
    var kind: Kind
    var title: String
    var symbol: String
    var number: String
    var unit = ""
    /// The quiet capsule at the card's top right: a temperature, the chip, the disk's size.
    var badge = ""
    /// Small words after the title: a battery's cycle count.
    var titleNote = ""
    /// Small words after the number: the watts from the adapter, or from the battery when unplugged.
    var side = ""
    /// The line under the number. Health puts its one issue here.
    var sub = ""
    var note = ""
    /// What `note` leaves out so it fits the smallest window (820 × 548), one hover away.
    var noteMore = ""
    /// A second line under `note`. Health puts the uptime here ("up 3 days, 4 hours").
    var foot = ""
    /// The uptime by itself, for Health's row.
    var uptime = ""
    /// The verdict without the app it blames ("Busy"), when `note` names one.
    var word = ""
    /// The rows the chip opens on hover: the readings behind the number ("Wired Memory · 3.76 GB").
    var details: [StatusDetail] = []
    var chart = Chart.none
    var warns = false
    /// Who uses the most; nil on a card that is not about apps.
    var sentence: String?
    var top: [Top] = []
    /// The app the note names ("Safari · 6.1 GB"), so the card can offer to quit it. Nil when the note names none.
    var lead: ActivityApp?
    var id: Kind { kind }
}

enum ActivityCards {
    /// Read once: the processor count does not change while the app runs.
    private static let fallbackCores = ProcessInfo.processInfo.activeProcessorCount
    static func percent(_ v: Double) -> String {
        let p = v * 100
        return p > 0 && p < 1 ? L10n.t("under 1%") : "\(Int(p.rounded()))%"
    }

    /// A rate: "2.0 MB/s", "881 KB/s", and under a kilobyte a second, "<1 KB/s".
    static func rate(_ bytesPerSecond: Double) -> String {
        if bytesPerSecond <= 0 { return "0 KB/s" }
        if bytesPerSecond < 1024 { return "<1 KB/s" }
        return "\(UInt64(bytesPerSecond).bytesText)/s"
    }

    /// "68W": a power in whole watts.
    static func watts(_ w: Double) -> String { "\(Int(w.rounded()))W" }

    /// "Normal", "Warm", "Slowing down": the one word for the Mac's heat, or "" when macOS does not say. Hot is said as
    /// what it does to you: macOS slows the Mac to cool it.
    static func heatWord(_ heat: Heat?) -> String {
        switch heat {
        case .nominal: L10n.t("Normal")
        case .warm: L10n.t("Warm")
        case .hot, .veryHot: L10n.t("Slowing down")
        case nil: ""
        }
    }

    /// "M5 Pro" for "Apple M5 Pro": the chip capsule on the Health card.
    static func chipName(_ chip: String?) -> String {
        guard let chip else { return "" }
        return chip.hasPrefix("Apple ") ? String(chip.dropFirst("Apple ".count)) : chip
    }

    /// The one thing worth saying about the Mac's health, with its amount where there is one.
    static func issue(score: HealthScore, metrics m: LiveMetrics?) -> String {
        if let free = m?.diskFree, let total = m?.diskTotal, total > 0, free * 10 < total {
            // "76 GB free": whole gigabytes read plainer than "76.0".
            let size = free.bytesText.replacingOccurrences(of: ".0 ", with: " ")
            return "\(size) free. Cleaning would help."
        }
        return score.notes.first?.text ?? "All checks passed"
    }

    /// "4.2 GB" as "4.2" and "GB".
    static func split(_ text: String) -> (String, String) {
        guard let space = text.lastIndex(of: " ") else { return (text, "") }
        return (String(text[..<space]), String(text[text.index(after: space)...]))
    }

    /// "Chrome is using the most memory: 4.2 GB", or "most of your memory" when it uses half or more of what apps use.
    static func sentence(_ name: String, _ what: String, share: Double, amount: String?) -> String {
        let most = share >= 0.5 ? "most of your \(what)" : "the most \(what)"
        return "\(name) is using \(most)" + (amount.map { ": \($0)." } ?? ".")
    }

    private static func line(_ parts: String?...) -> String { parts.compactMap { $0 }.joined(separator: " · ") }
    private static func warm(_ c: Double?) -> String { c.map { "\(Int($0.rounded()))°C" } ?? "" }
    private static func load(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(2))) }
    /// "93°C" with the hottest of the last minute after it, when that was hotter.
    private static func heatDetail(_ label: String, _ now: Double?, _ past: [Double]) -> StatusDetail? {
        guard let now else { return nil }
        let peak = max(now, past.max() ?? now)
        return StatusDetail(label, warm(now), more: peak.rounded() > now.rounded() ? L10n.t("Max %@", warm(peak)) : "")
    }
    private static func whole(_ v: Double?) -> String { v.map { "\(Int(($0 * 100).rounded()))" } ?? "–" }

    /// The eight cards, always: before the first reading their numbers are a dash, never a sentence about waiting.
    /// `chip` is the Mac's chip for the Health card's capsule ("M5 Pro"); the menu bar panel passes none.
    static func make(sample: ActivitySample?, metrics m: LiveMetrics?, history: [LiveMetrics], readings: Int, chip: String? = nil)
        -> [ActivityCard]
    {
        let apps = sample?.apps ?? []
        let reading = ""
        let measuring = ""
        let cores = Double(max(1, m?.cores ?? Self.fallbackCores))
        func series(_ v: (LiveMetrics) -> Double?) -> [Double] { history.map { v($0) ?? 0 } }

        func tops(_ amount: (ActivityApp) -> Double, _ text: (ActivityApp) -> String) -> [ActivityCard.Top] {
            let list = apps.filter { amount($0) > 0 }.sorted { amount($0) > amount($1) }.prefix(3)
            let first = list.first.map(amount) ?? 1
            return list.map { ActivityCard.Top(app: $0, value: text($0), share: first > 0 ? amount($0) / first : 0) }
        }
        func total(_ amount: (ActivityApp) -> Double) -> Double { apps.reduce(0) { $0 + amount($1) } }
        func who(_ what: String, _ amount: (ActivityApp) -> Double, quiet: Double, idle: String, text: (ActivityApp) -> String?) -> String {
            guard sample != nil else { return reading }
            guard let top = apps.max(by: { amount($0) < amount($1) }), amount(top) >= quiet else { return idle }
            return sentence(top.name, what, share: amount(top) / max(total(amount), .leastNonzeroMagnitude), amount: text(top))
        }

        var out: [ActivityCard] = []

        do {
            let score = m.map { HealthScore($0) }
            out.append(
                ActivityCard(
                    kind: .health, title: "Health", symbol: "heart", number: score.map { "\($0.score)" } ?? "—",
                    unit: score?.word ?? "", badge: chipName(chip),
                    sub: score.map { issue(score: $0, metrics: m) } ?? "",
                    foot: m?.uptime.map { "up \(HealthWords.uptime($0))" } ?? "",
                    uptime: m?.uptime.map { HealthWords.uptime($0) } ?? "",
                    details: [
                        chip.map { StatusDetail(L10n.t("Chip"), $0) },
                        m?.cores.map { StatusDetail(L10n.t("CPU Cores"), "\($0)") },
                        m?.gpuCores.map { StatusDetail(L10n.t("GPU Cores"), "\($0)") },
                        m?.memoryTotal.map { StatusDetail(L10n.t("Memory"), $0.memoryText) },
                        StatusDetail(L10n.t("macOS"), ThisMac.macOS),
                        ThisMac.model.map { StatusDetail(L10n.t("Model Identifier"), $0) },
                        m?.uptime.map { StatusDetail(L10n.t("Uptime"), HealthWords.uptime($0)) },
                    ].compactMap { $0 },
                    warns: (score?.score ?? 100) < 55))
        }

        // CPU: as a share of the whole Mac, the way the number above it counts.
        // The note says calm or busy, and names the app when one alone works hard: the thing a person can act on.
        let cpu: (ActivityApp) -> Double = { $0.cpu / (cores * 100) }
        let cpuNote = StatusVerdict.load(apps: sample?.apps, whole: m?.cpu, share: cpu)
        out.append(
            ActivityCard(
                kind: .cpu, title: "CPU", symbol: "cpu", number: m?.cpu == nil ? "—" : whole(m?.cpu), unit: m?.cpu == nil ? "" : "%",
                badge: m?.cores.map { L10n.t("%@ cores", "\($0)") } ?? "",
                note: cpuNote.text,
                noteMore: line(
                    m?.cores.map { "\($0) cores" },
                    m?.load1.map { "Load average \($0.formatted(.number.precision(.fractionLength(1))))" }),
                word: cpuNote.word,
                details: [
                    heatDetail(L10n.t("CPU Temperature"), m?.cpuCelsius, history.compactMap(\.cpuCelsius)),
                    m?.cores.map { n in
                        StatusDetail(
                            L10n.t("Cores"), "\(n)",
                            more: m?.efficiencyCores.map { L10n.t("%@ performance · %@ efficiency", "\(n - $0)", "\($0)") } ?? "")
                    },
                    m?.load1.map { one in
                        StatusDetail(
                            L10n.t("Load Average"), [one, m?.load5, m?.load15].compactMap { $0.map(load) }.joined(separator: " · "))
                    },
                ].compactMap { $0 },
                chart: .trend(series(\.cpu), top: 1),
                sentence: who("CPU", cpu, quiet: 0.02, idle: "Nothing is using much CPU right now.") { percent(cpu($0)) },
                top: tops(cpu) { percent(cpu($0)) }, lead: cpuNote.lead))

        let gpu: (ActivityApp) -> Double = { $0.gpu ?? 0 }
        let gpuLine: String
        if let sample {
            if sample.gpuMeasured {
                gpuLine = who("GPU", gpu, quiet: 0.02, idle: "Nothing is using the GPU much right now.") { percent(gpu($0)) }
            } else {
                gpuLine = readings > 2 ? "macOS does not say which app uses the GPU on this Mac." : measuring
            }
        } else {
            gpuLine = reading
        }
        // Without per-app GPU readings the verdict comes from the whole GPU and names no app.
        let gpuNote = StatusVerdict.load(apps: sample.map { $0.gpuMeasured ? $0.apps : [] }, whole: m?.gpu, share: gpu)
        out.append(
            ActivityCard(
                kind: .gpu, title: "GPU", symbol: "display", number: m?.gpu == nil ? "—" : whole(m?.gpu),
                unit: m?.gpu == nil ? "" : "%",
                badge: m?.gpuCores.map { L10n.t("%@ cores", "\($0)") } ?? "",
                note: gpuNote.text,
                noteMore: m?.gpuCores.map { "\($0) cores" } ?? "",
                word: gpuNote.word,
                details: [
                    heatDetail(L10n.t("GPU Temperature"), m?.gpuCelsius, history.compactMap(\.gpuCelsius)),
                    m?.gpuCores.map { StatusDetail(L10n.t("Cores"), "\($0)") },
                ].compactMap { $0 },
                chart: .trend(series(\.gpu), top: 1), sentence: gpuLine,
                top: tops(gpu) { percent(gpu($0)) }, lead: gpuNote.lead))

        let memory: (ActivityApp) -> Double = { Double($0.memoryBytes) }
        let tight = m?.pressure == .busy || m?.pressure == .tight
        let memoryNote = StatusVerdict.memory(apps: sample?.apps, pressure: m?.pressure, used: m?.memoryUsed, total: m?.memoryTotal)
        let memoryUsed = line(
            m?.memoryUsed.map { "\($0.memoryText) used" },
            m?.swapUsed.flatMap { $0 > 0 ? "\($0.memoryText) swap" : nil })
        out.append(
            ActivityCard(
                kind: .memory, title: "Memory", symbol: "memorychip", number: m?.memory == nil ? "—" : whole(m?.memory),
                unit: m?.memory == nil ? "" : "%",
                badge: m?.pressure.map { $0 == .normal ? "" : $0.words } ?? "",
                note: memoryNote.text,
                noteMore: memoryUsed,
                word: memoryNote.word,
                details: [
                    m?.memoryApp.map { StatusDetail(L10n.t("App Memory"), $0.memoryText) },
                    m?.memoryWired.map { StatusDetail(L10n.t("Wired Memory"), $0.memoryText) },
                    m?.memoryCompressed.map { StatusDetail(L10n.t("Compressed"), $0.memoryText) },
                    m?.swapUsed.map { StatusDetail(L10n.t("Swap Used"), $0.memoryText) },
                    m?.memoryTotal.map { StatusDetail(L10n.t("Installed"), $0.memoryText) },
                ].compactMap { $0 },
                chart: .trend(series(\.memory), top: 1), warns: tight,
                sentence: who("memory", memory, quiet: 1, idle: reading) { $0.memoryBytes.memoryText },
                top: tops(memory) { $0.memoryBytes.memoryText }, lead: memoryNote.lead))

        // Battery: Energy Impact has no unit a person knows, so apps show their share of what all apps use.
        let energy: (ActivityApp) -> Double = { $0.energy ?? 0 }
        let energyTotal = total(energy)
        let battery = m?.battery
        let onBattery = battery?.charge == .onBattery
        // The battery's own power says nothing about the adapter: plugged in, only the adapter's figure is shown.
        let powerWatts = battery?.charge == nil ? nil : onBattery ? m?.batteryWatts : m?.adapterWatts
        let adapterWords: String? = battery.flatMap { b in
            if let w = powerWatts {
                return watts(w) + (b.charge == .onBattery ? " from the battery" : " from the adapter")
            }
            return b.chargerWatts.map { "\($0)W adapter" }
        }
        let stateWords: String? =
            switch battery?.charge {
            case .charging: L10n.t("Charging")
            case .charged: L10n.t("Battery full")
            case .pluggedIn: L10n.t("Plugged in")
            case .onBattery: L10n.t("On battery")
            case nil: nil
            }
        out.append(
            ActivityCard(
                kind: .battery, title: "Battery", symbol: "battery.75percent",
                number: battery?.chargePercent.map(String.init) ?? "—", unit: battery?.chargePercent == nil ? "" : "%",
                badge: battery?.healthPercent.map { "\($0)% health" } ?? "",
                titleNote: battery?.cycles.map { "\($0) cycles" } ?? "",
                side: powerWatts.map(watts) ?? "",
                note: battery == nil
                    ? ""
                    : StatusVerdict.battery(state: stateWords, power: adapterWords, percent: battery?.chargePercent, onBattery: onBattery),
                // The same with the bare watts: which side they come from is one hover away.
                word: battery == nil
                    ? ""
                    : StatusVerdict.battery(
                        state: stateWords, power: powerWatts.map(watts), percent: battery?.chargePercent, onBattery: onBattery),
                details: [
                    battery?.healthPercent.map { StatusDetail(L10n.t("Health"), "\($0)%", more: battery?.appleCondition ?? "") },
                    battery?.cycles.map { c in
                        StatusDetail(L10n.t("Cycles"), "\(c)", more: battery?.designCycles.map { L10n.t("of %@", "\($0)") } ?? "")
                    },
                    stateWords.map { StatusDetail(L10n.t("Power"), $0, more: adapterWords ?? "") },
                ].compactMap { $0 },
                chart: battery.map { .meter(Double($0.chargePercent ?? 0) / 100) } ?? .none, warns: (battery?.chargePercent ?? 100) < 15,
                sentence: who(onBattery ? "battery" : "energy", energy, quiet: 1, idle: "Nothing is using much energy right now.") { _ in
                    nil
                },
                top: tops(energy) { percent(energyTotal > 0 ? ($0.energy ?? 0) / energyTotal : 0) }))

        do {
            let (n, unit) = m?.diskFree.map { split($0.bytesText) } ?? ("—", "")
            let used = m.flatMap { mm in mm.diskTotal.map { Double(mm.diskUsed ?? 0) / Double(max(1, $0)) } } ?? 0
            // The note is the screen's to fill: what Clean can free, beside a way to Clean. Reads and writes are one hover away.
            out.append(
                ActivityCard(
                    kind: .disk, title: "Disk", symbol: "internaldrive", number: n, unit: unit.isEmpty ? "" : "\(unit) free",
                    badge: m?.diskTotal.map(\.bytesText) ?? "",
                    noteMore: line(
                        m?.diskReadPerSecond.map { "Read \(rate($0))" }, m?.diskWritePerSecond.map { "Write \(rate($0))" }),
                    details: [
                        m?.diskUsed.map { StatusDetail(L10n.t("Used"), $0.bytesText) },
                        m?.diskFree.map { StatusDetail(L10n.t("Available"), $0.bytesText) },
                        m?.diskReadPerSecond.map { StatusDetail(L10n.t("Reading"), rate($0)) },
                        m?.diskWritePerSecond.map { StatusDetail(L10n.t("Writing"), rate($0)) },
                    ].compactMap { $0 },
                    chart: m?.diskTotal == nil ? .none : .meter(used), warns: used > 0.95))
        }

        let network: (ActivityApp) -> Double = { $0.network ?? 0 }
        // Down and up together, as each app's row counts them, so the rows are parts of the number.
        let moving = m.flatMap { m in m.downPerSecond == nil && m.upPerSecond == nil ? nil : (m.downPerSecond ?? 0) + (m.upPerSecond ?? 0) }
        let (moved, movedUnit) = moving.map { split(rate($0)) } ?? ("—", "")
        // Per-app rates only once a reading has them: the first app reading has nothing to compare with.
        let networkNote = StatusVerdict.network(
            apps: sample?.networkMeasured == true ? sample?.apps : nil, down: m?.downPerSecond, up: m?.upPerSecond,
            online: m?.network != nil)
        out.append(
            ActivityCard(
                kind: .network, title: "Network", symbol: "network", number: moved,
                unit: movedUnit, badge: m?.network ?? (m == nil ? "" : "Offline"),
                // The number is both ways together; the line says quiet or who is busy, and each rate is one hover away.
                note: networkNote.text,
                noteMore: line(m?.downPerSecond.map { "Down \(rate($0))" }, m?.upPerSecond.map { "Up \(rate($0))" }),
                word: networkNote.word,
                details: [
                    m?.network.map { StatusDetail(L10n.t("Connection"), $0) },
                    m?.link?.ipv4.map { StatusDetail(L10n.t("IPv4"), $0) },
                    m?.link?.proxy.map { StatusDetail(L10n.t("Proxy"), $0) },
                    m?.link?.rssi.map { StatusDetail(L10n.t("Signal"), L10n.t(NetworkLink.signalWord($0)), more: "\($0) dBm") },
                    m?.link.flatMap { l in
                        let parts = [
                            l.standard, l.band, l.rateMbps.map { "\(Int($0.rounded())) Mbps" },
                        ].compactMap { $0 }
                        return parts.isEmpty ? nil : StatusDetail(L10n.t("Link"), parts.joined(separator: " · "))
                    },
                    m?.downPerSecond.map { StatusDetail(L10n.t("Download"), rate($0)) },
                    m?.upPerSecond.map { StatusDetail(L10n.t("Upload"), rate($0)) },
                ].compactMap { $0 },
                chart: .trend(series { ($0.downPerSecond ?? 0) + ($0.upPerSecond ?? 0) }, top: nil),
                sentence: sample.map { $0.networkMeasured }.map {
                    $0
                        ? who("network", network, quiet: 10_000, idle: "Nothing is using the network much right now.") { rate(network($0)) }
                        : measuring
                } ?? reading,
                top: tops(network) { rate(network($0)) }, lead: networkNote.lead))

        // Temperature: the hotter of CPU and GPU, macOS's own word for it, and the fan that answers it. One card
        // for heat, so CPU and GPU no longer each carry a degree; a Mac with no fan still has a temperature.
        do {
            let hottest = [m?.cpuCelsius, m?.gpuCelsius].compactMap { $0 }.max()
            let fan = m?.fans.max(by: { $0.rpm < $1.rpm })
            let spinning = (fan?.rpm ?? 0) > 0
            let fanWords: String? = fan.map { f in
                let name = (m?.fans.count ?? 0) > 1 ? L10n.t("Fans") : L10n.t("Fan")
                return spinning ? "\(name) \(Int(f.rpm.rounded()).formatted()) RPM" : "\(name) off"
            }
            let hot = m?.heat == .hot || m?.heat == .veryHot
            let busiest = sample?.apps.max { cpu($0) < cpu($1) }
            let heatNote = StatusVerdict.heat(m?.heat, busiest: busiest, share: busiest.map(cpu) ?? 0, fan: fanWords)
            out.append(
                ActivityCard(
                    kind: .temperature, title: "Temperature", symbol: "thermometer.medium",
                    number: hottest.map { "\(Int($0.rounded()))" } ?? (m?.heat == nil ? "—" : heatWord(m?.heat)),
                    unit: hottest == nil ? "" : "°C",
                    badge: hottest == nil || m?.heat == .nominal ? "" : heatWord(m?.heat),
                    note: heatNote.text,
                    noteMore: line(
                        m?.cpuCelsius.map { _ in "CPU \(warm(m?.cpuCelsius))" },
                        m?.gpuCelsius.map { _ in "GPU \(warm(m?.gpuCelsius))" }),
                    // The fan has a row, so the line says how warm that is.
                    word: hottest == nil ? "" : heatWord(m?.heat),
                    details: [
                        heatDetail(L10n.t("CPU"), m?.cpuCelsius, history.compactMap(\.cpuCelsius)),
                        heatDetail(L10n.t("GPU"), m?.gpuCelsius, history.compactMap(\.gpuCelsius)),
                    ].compactMap { $0 }
                        + (m?.fans ?? []).enumerated().map { i, f in
                            StatusDetail(
                                (m?.fans.count ?? 0) > 1 ? L10n.t("Fan %@", "\(i + 1)") : L10n.t("Fan"),
                                f.rpm > 0 ? "\(Int(f.rpm.rounded()).formatted()) RPM" : L10n.t("Off"),
                                more: f.max.map { L10n.t("Max %@", "\(Int($0.rounded()).formatted()) RPM") } ?? "")
                        },
                    // 40 °C is cool, 110 °C is where Apple silicon throttles: the bar warms across that span.
                    chart: hottest.map { .meter(min(1, max(0, ($0 - 40) / 70))) } ?? .none,
                    warns: hot, top: heatNote.lead.map { [.init(app: $0, value: percent(cpu($0)), share: 1)] } ?? [], lead: heatNote.lead))
        }
        return out
    }
}

/// The quiet line under the process table, as Raster ends its window: "20 apps · 686 processes · 475 GB free ·
/// 80% battery". Swap, said as memory on disk, only when some is used: zero is nothing to say.
enum TableStatus {
    static func line(apps: Int, processes: Int, swap: UInt64?, free: UInt64?, battery: Int?) -> String {
        var parts = [L10n.apps(apps), L10n.processes(processes)]
        if let swap, swap > 0 { parts.append(L10n.t("%@ memory on disk", swap.memoryText)) }
        if let free { parts.append(L10n.t("%@ free", free.bytesText)) }
        if let battery { parts.append(L10n.t("%@ battery", "\(battery)%")) }
        return parts.joined(separator: " · ")
    }
}

/// A culprit's amount in the card's own unit: "24%" of the whole Mac, "1.2 GB", "300 KB/s".
enum SpikeWords {
    static func amount(_ measure: SpikeHistory.Measure, _ value: Double) -> String {
        switch measure {
        case .cpu, .gpu: ActivityCards.percent(value)
        case .memory: UInt64(max(0, value)).memoryText
        case .network: ActivityCards.rate(value)
        }
    }
}
