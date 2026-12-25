// "What's killing my battery", "why is my Mac slow", "what's using memory": answered from the readers the Activity
// screen uses (`ActivitySampler` per app, `LiveMetricsSampler` for the whole Mac), so Ask and Activity name the same apps
// with the same numbers. Read only: nothing here quits, stops or removes anything; the answer can only point to Activity.
import Foundation

/// One reading of the Activity screen's readers.
public struct ActivityReading: Sendable, Equatable {
    public var sample: ActivitySample?
    public var metrics: LiveMetrics?

    public init(sample: ActivitySample?, metrics: LiveMetrics?) {
        self.sample = sample
        self.metrics = metrics
    }
}

/// Reads Activity once for a question. The app and `clm` pass `live`; tests pass a fake.
public struct ActivityReader: Sendable {
    public var read: @Sendable () async -> ActivityReading
    /// A second reading on the same sampler, for a per-app network or GPU rate: one reading alone has neither.
    /// The argument asks for `nettop` (about five seconds) with it. Nil where no deep reading exists.
    public var readDeep: (@Sendable (_ network: Bool) async -> ActivityReading)?
    /// True only for `live`: the app checks that it never answers from a fake.
    public private(set) var isLive = false

    public init(read: @escaping @Sendable () async -> ActivityReading) { self.read = read }

    /// The Activity screen's reader types, in instances of Ask's own: `metrics` must come from a `LiveMetricsSampler`
    /// that nothing else reads, and the app sampler is new for each question, so Ask never shifts the CPU or network
    /// window of the menu bar or the Activity screen. The whole-Mac reading is taken before and after the app sample,
    /// so its CPU number covers the same second. About two seconds: no `nettop`, since one reading has no network rate.
    public static func live(metrics: @escaping @Sendable () -> LiveMetrics) -> ActivityReader {
        var reader = ActivityReader {
            await Task.detached(priority: .userInitiated) { () -> ActivityReading in
                _ = metrics()
                let sample = ActivitySampler().sample(network: false)
                return ActivityReading(sample: sample, metrics: metrics())
            }.value
        }
        // Two samples back to back on one sampler: the second carries the network and GPU rates since the first.
        reader.readDeep = { network in
            await Task.detached(priority: .userInitiated) { () -> ActivityReading in
                _ = metrics()
                let sampler = ActivitySampler()
                _ = sampler.sample(network: network)
                let sample = sampler.sample(network: network)
                return ActivityReading(sample: sample, metrics: metrics())
            }.value
        }
        reader.isLive = true
        return reader
    }

    public static func live() -> ActivityReader {
        let sampler = LiveMetricsSampler()
        return live(metrics: { sampler.sample() })
    }
}

/// Writes the answer from one Activity reading. Pure: every number is in the facts block beside it.
public struct ActivityAnswer: Sendable {
    /// For the time of the sample in words; tests pass UTC.
    public var timeZone: TimeZone

    public init(timeZone: TimeZone = .current) { self.timeZone = timeZone }

    /// The topics Activity answers. Battery state, sleep and the Mac in general stay with `FactsAnswerer`.
    public static let topics: Set<FactTopic> = [.cpu, .memory, .energy, .network, .gpu, .temperature]

    /// Below this share of the whole CPU, an app is not "using" it (the Activity card's quiet line).
    static let quietCPU = 0.02

    /// What one topic says: a verdict, the apps worth a point, and words that belong under the list.
    struct Part {
        var verdict: String
        var points: [String] = []
        var notes: [String] = []
    }

    /// A bullet in an answer's text. The Ask screen draws these lines as rows (with the app's picture when it is known).
    public static let bullet = "\u{2022} "

    public func answer(_ topics: [FactTopic], _ reading: ActivityReading, power: PowerFacts? = nil, question: String) -> AskAnswer {
        guard let sample = reading.sample, !sample.apps.isEmpty else {
            return AskAnswer(
                text: "I could not read what each app uses just now. The Status screen shows it live.", items: [], source: .rules,
                facts: block(reading, power: power), next: .activity)
        }
        let single = topics.count == 1
        var parts: [Part] = []
        for topic in topics {
            switch topic {
            case .cpu: parts.append(cpu(sample, reading.metrics, limit: single ? 3 : 2))
            case .memory: parts.append(memory(sample, reading.metrics, question, limit: single ? 3 : 2))
            case .energy: parts.append(energy(sample, reading.metrics, power, limit: single ? 3 : 2))
            case .network: parts.append(network(sample, reading.metrics, limit: single ? 3 : 2))
            case .gpu: parts.append(gpu(sample, reading.metrics, limit: single ? 3 : 2))
            case .temperature: parts.append(temperature(reading.metrics))
            default: break
            }
        }
        // What the question names comes first; an app in two topics is one line that says both.
        var points: [String] = []
        if let named = named(sample, reading.metrics, question) { points.append(named.point) }
        points = Self.merged(points + parts.flatMap(\.points))
        let text = Self.compose(
            parts.map(\.verdict).joined(separator: " "), points, parts.flatMap(\.notes) + ["The Status screen shows this live."])
        return AskAnswer(
            text: text, items: [], source: .rules, facts: block(reading, power: power), next: .activity)
    }

    /// A verdict, the points under it as bullet lines, then any plain notes: the shape every answer of Ask's facts has.
    static func compose(_ verdict: String, _ points: [String], _ notes: [String], limit: Int = 4) -> String {
        var blocks = [verdict]
        if !points.isEmpty { blocks.append(points.prefix(limit).map { bullet + $0 }.joined(separator: "\n")) }
        return (blocks + notes).joined(separator: "\n\n")
    }

    /// One point per app, in order of first mention: a second point on the same app adds what the first did not say.
    static func merged(_ points: [String]) -> [String] {
        var out: [(name: String, rest: String)] = []
        for point in points {
            let name = appName(point)
            let rest = String(point.dropFirst(name.count + 1)).trimmingCharacters(in: .whitespaces)
            if let i = out.firstIndex(where: { $0.name == name }) {
                if !out[i].rest.contains(rest) { out[i].rest += ", " + rest }
            } else {
                out.append((name, rest))
            }
        }
        return out.prefix(4).map { "\($0.name): \($0.rest)" }
    }

    /// The app a point is about: its words up to the first colon.
    static func appName(_ point: String) -> String { String(point.prefix { $0 != ":" }) }

    // MARK: Topics

    func cpu(_ s: ActivitySample, _ m: LiveMetrics?, limit: Int) -> Part {
        let cores = cores(m)
        let top = Self.top(s.apps.filter(Self.isUserApp), limit) { $0.cpu }.filter { share($0.cpu, cores) >= Self.quietCPU }
        var part: Part
        switch m?.cpu {
        case let busy? where busy >= 0.75: part = Part(verdict: "Your Mac is working hard right now.")
        case let busy? where busy >= 0.4: part = Part(verdict: "Your Mac is moderately busy right now.")
        case .some: part = Part(verdict: "Your Mac isn't working hard right now.")
        case nil:
            part = Part(
                verdict: top.isEmpty ? "Nothing is using much of the processor right now." : "Here is what uses the most processing power.")
        }
        part.points = top.map { "\($0.name): \(percent(share($0.cpu, cores))) of the processor" }
        if let heat = m?.heat, heat != .nominal { part.notes.append("Your Mac is running warm.") }
        return part
    }

    func memory(_ s: ActivitySample, _ m: LiveMetrics?, _ question: String, limit: Int) -> Part {
        var part = Part(verdict: "I could not tell how much memory is in use.")
        var tight = false
        if let m, let total = m.memoryTotal, let used = m.memoryUsed {
            let ratio = Double(used) / Double(max(total, 1))
            tight = (m.pressure.map { $0 != .normal } ?? (ratio > 0.9)) || (m.swapUsed ?? 0) > 2 << 30
            let of = "\(Self.gb(used)) of \(Self.gb(total))"
            part.verdict = tight ? "Your Mac is short on memory: \(of) is in use." : "Memory is fine: \(of) is in use."
        }
        // "Can I delete Chrome's cache to save memory": a cache is a file, so deleting it frees no RAM.
        let q = AskRouter.padded(question)
        if ["cache", "caches", "cached"].contains(where: { q.contains(" \($0) ") }) {
            part.notes.append("A cache is on disk, not in memory: deleting it frees disk space, not memory.")
        }
        let top = Self.top(s.apps.filter(Self.isUserApp), limit) { Double($0.memoryBytes) }
        part.points = top.map { "\($0.name): \(Self.gb($0.memoryBytes)) of memory" }
        if tight, let first = top.first { part.notes.append("Quitting \(first.name) frees the most memory.") }
        return part
    }

    func energy(_ s: ActivitySample, _ m: LiveMetrics?, _ power: PowerFacts?, limit: Int) -> Part {
        let total = s.apps.reduce(0) { $0 + ($1.energy ?? 0) }
        let top = Self.top(s.apps.filter(Self.isUserApp), limit) { $0.energy ?? 0 }.filter { ($0.energy ?? 0) >= 1 }
        let onBattery = m?.battery?.charge == .onBattery
        var part: Part
        if let first = top.first, total > 0 {
            part = Part(verdict: "\(first.name) is using the most \(onBattery ? "battery" : "energy").")
            part.points = top.map { "\($0.name): \(percent(($0.energy ?? 0) / total)) of what apps use" }
        } else if s.apps.contains(where: { $0.energy != nil }) {
            part = Part(verdict: "Nothing is using much energy right now.")
        } else {
            part = Part(verdict: "macOS did not say how much energy each app uses just now.")
        }
        if let b = m?.battery {
            var bits: [String] = []
            if let c = b.chargePercent { bits.append("Your battery is at \(c)%") }
            if let state = b.charge { bits.append(state == .onBattery ? "not plugged in" : state.words.lowercased()) }
            if !bits.isEmpty { part.notes.append(bits.joined(separator: ", ") + ".") }
        } else if m != nil {
            part.notes.append("This Mac has no battery: it runs on power only.")
        }
        if let blockers = power?.blockers, !blockers.isEmpty {
            let words = FactsAnswerer(facts: nil, timeZone: timeZone)
            part.notes.append("Keeping the Mac awake: " + blockers.prefix(4).map(words.blocker).joined(separator: "; ") + ".")
        }
        return part
    }

    func network(_ s: ActivitySample, _ m: LiveMetrics?, limit: Int) -> Part {
        let top = Self.top(s.apps.filter(Self.isUserApp), limit) { $0.network ?? 0 }
        var part: Part
        if s.networkMeasured, let first = top.first {
            part = Part(verdict: "\(first.name) is using the most network right now.")
            part.points = top.map { app in
                var bits: [String] = []
                if let down = app.downPerSecond, down > 0 { bits.append("\(Self.rate(down)) down") }
                if let up = app.upPerSecond, up > 0 { bits.append("\(Self.rate(up)) up") }
                return "\(app.name): " + bits.joined(separator: ", ")
            }
        } else if s.networkMeasured {
            part = Part(verdict: "Nothing is using much network right now.")
        } else {
            part = Part(verdict: "I could not measure per-app network use just now.")
        }
        if let m, let down = m.downPerSecond, let up = m.upPerSecond {
            part.notes.append("This Mac (\(m.network ?? "network")): \(Self.rate(down)) down, \(Self.rate(up)) up.")
        }
        return part
    }

    func gpu(_ s: ActivitySample, _ m: LiveMetrics?, limit: Int) -> Part {
        let top = Self.top(s.apps.filter(Self.isUserApp), limit) { $0.gpu ?? 0 }
        var part: Part
        if s.gpuMeasured, let first = top.first {
            part = Part(verdict: "\(first.name) is using the most GPU right now.")
            part.points = top.map { "\($0.name): \(percent($0.gpu ?? 0)) of the GPU" }
        } else if s.gpuMeasured {
            part = Part(verdict: "Nothing is using much of the GPU right now.")
        } else {
            part = Part(verdict: "macOS did not say how much GPU each app uses just now.")
        }
        if let whole = m?.gpu { part.notes.append("Whole GPU: \(percent(whole)).") }
        return part
    }

    func temperature(_ m: LiveMetrics?) -> Part {
        guard let m else { return Part(verdict: "I could not read the temperature.") }
        var part: Part
        switch m.heat {
        case .hot, .veryHot: part = Part(verdict: "Your Mac is hot: macOS is slowing things down to cool off.")
        case .warm: part = Part(verdict: "Your Mac is a little warm.")
        case .nominal, nil: part = Part(verdict: "Your Mac's temperature is normal.")
        }
        if let celsius = m.cpuCelsius { part.points.append("Processor: \(Self.celsius(celsius))") }
        if let celsius = m.gpuCelsius { part.points.append("Graphics: \(Self.celsius(celsius))") }
        for fan in m.fans.prefix(2) {
            part.notes.append(
                "Fan: \(Int(fan.rpm.rounded())) rpm" + (fan.load.map { ", \(percent($0)) of its top speed" } ?? "") + ".")
        }
        if part.points.isEmpty && m.heat == nil { part.verdict = "I could not read the temperature." }
        return part
    }

    /// A point on the app the question names, when it is in the sample: "Is Docker using a lot of memory".
    func named(_ s: ActivitySample, _ m: LiveMetrics?, _ question: String) -> (point: String, app: ActivityApp)? {
        let q = AskRouter.padded(question)
        guard let app = s.apps.filter({ FactsAnswerer.mentions(q, name: $0.name) }).max(by: { $0.memoryBytes < $1.memoryBytes })
        else { return nil }
        var bits = ["\(percent(share(app.cpu, cores(m)))) of the processor", "\(Self.gb(app.memoryBytes)) of memory"]
        let total = s.apps.reduce(0) { $0 + ($1.energy ?? 0) }
        if let e = app.energy, total > 0 { bits.append("\(percent(e / total)) of what apps use for energy") }
        return (app.name + ": " + bits.joined(separator: ", ") + (app.macOSSummary.map { ". Part of macOS: \($0)" } ?? ""), app)
    }

    // MARK: The facts block

    /// The readings the answer drew on, with the time of each.
    public func block(_ r: ActivityReading, power: PowerFacts? = nil) -> String {
        var lines: [String] = []
        if let s = r.sample {
            let cores = cores(r.metrics)
            lines.append("Status (sampled \(when(s.takenAt)), \(s.apps.count) apps, \(s.processes.count) processes):")
            lines.append(
                "  CPU, share of all \(cores) cores: "
                    + Self.top(s.apps, 5) { $0.cpu }.map { "\(label($0)) \(percent(share($0.cpu, cores)))" }.joined(separator: "; "))
            lines.append(
                "  Memory: "
                    + Self.top(s.apps, 5) { Double($0.memoryBytes) }.map { "\(label($0)) \(FactsAnswerer.mem($0.memoryBytes))" }
                    .joined(separator: "; "))
            let e = Self.top(s.apps, 5) { $0.energy ?? 0 }.filter { $0.energy != nil }
            if !e.isEmpty {
                lines.append("  Energy impact: " + e.map { "\(label($0)) \(num($0.energy ?? 0))" }.joined(separator: "; "))
            }
            if s.networkMeasured {
                let n = Self.top(s.apps, 5) { $0.network ?? 0 }
                if !n.isEmpty {
                    lines.append(
                        "  Network: "
                            + n.map { "\(label($0)) \(Self.rate($0.downPerSecond ?? 0)) down, \(Self.rate($0.upPerSecond ?? 0)) up" }
                            .joined(separator: "; "))
                }
            }
            if s.gpuMeasured {
                let g = Self.top(s.apps, 5) { $0.gpu ?? 0 }
                if !g.isEmpty {
                    lines.append("  GPU: " + g.map { "\(label($0)) \(percent($0.gpu ?? 0))" }.joined(separator: "; "))
                }
            }
            // What the busiest parts of macOS do, in plain words, so an answer need not guess.
            let shown = Self.top(s.apps, 5) { $0.cpu } + Self.top(s.apps, 5) { Double($0.memoryBytes) }
            var seen = Set<String>()
            let known = shown.compactMap { a in a.macOSSummary.flatMap { seen.insert(a.name).inserted ? "\(a.name): \($0)" : nil } }
            if !known.isEmpty { lines.append("  Parts of macOS: " + known.joined(separator: " ")) }
        } else {
            lines.append("Status: could not be read.")
        }
        if let m = r.metrics {
            var parts: [String] = []
            if let c = m.cpu { parts.append("CPU \(percent(c))") }
            if let used = m.memoryUsed, let total = m.memoryTotal {
                parts.append("memory \(FactsAnswerer.mem(used)) of \(FactsAnswerer.mem(total))")
            }
            if let p = m.pressure { parts.append("pressure \(p.rawValue)") }
            if let w = m.swapUsed { parts.append(w > 0 ? "swap \(FactsAnswerer.mem(w))" : "no swap") }
            if let b = m.battery {
                parts.append(
                    "battery " + [b.chargePercent.map { "\($0)%" }, b.charge?.words.lowercased()].compactMap { $0 }.joined(separator: ", "))
            }
            if let c = m.cpuCelsius { parts.append("cpu temp \(Self.celsius(c))") }
            if let c = m.gpuCelsius { parts.append("gpu temp \(Self.celsius(c))") }
            if !m.fans.isEmpty { parts.append("fans " + m.fans.map { "\(Int($0.rpm.rounded())) rpm" }.joined(separator: ", ")) }
            if let down = m.downPerSecond, let up = m.upPerSecond {
                parts.append("network \(Self.rate(down)) down, \(Self.rate(up)) up")
            }
            lines.append("Whole Mac (\(when(m.takenAt))): " + parts.joined(separator: ", "))
        }
        if let bl = power?.blockers {
            let words = FactsAnswerer(facts: nil, timeZone: timeZone)
            lines.append("Keeping awake: " + (bl.isEmpty ? "nothing" : bl.prefix(6).map(words.blocker).joined(separator: "; ")))
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Words

    static func top(_ apps: [ActivityApp], _ n: Int, by amount: (ActivityApp) -> Double) -> [ActivityApp] {
        Array(apps.filter { amount($0) > 0 }.sorted { amount($0) > amount($1) }.prefix(n))
    }

    /// An app a person would recognise: not a part of macOS (kernel_task, WindowServer and the like).
    static func isUserApp(_ a: ActivityApp) -> Bool { !a.isMacOS && a.macOSSummary == nil }
    /// "7.5 GB", "21 GB": one decimal under 10, none above.
    static func gb(_ bytes: UInt64) -> String {
        let v = Double(bytes) / Double(1 << 30)
        if v < 0.1 { return "\(max(1, Int((Double(bytes) / Double(1 << 20)).rounded()))) MB" }
        let tenth = (v * 10).rounded() / 10
        if v >= 10 || tenth == tenth.rounded() { return "\(Int(v.rounded())) GB" }
        return String(format: "%.1f GB", v)
    }

    /// "300 KB/s", "1.2 MB/s": one decimal under 10, none above, as the Activity screen writes rates.
    static func rate(_ perSecond: Double) -> String {
        func unit(_ value: Double, _ name: String) -> String {
            let tenth = (value * 10).rounded() / 10
            return tenth == tenth.rounded() ? "\(Int(tenth.rounded())) \(name)/s" : String(format: "%.1f %@/s", value, name)
        }
        let bytes = max(0, perSecond)
        if bytes < 1024 { return "\(Int(bytes.rounded())) B/s" }
        if bytes < 1024 * 1024 { return unit(bytes / 1024, "KB") }
        return unit(bytes / (1024 * 1024), "MB")
    }

    static func celsius(_ value: Double) -> String { "\(Int(value.rounded()))°C" }

    func cores(_ m: LiveMetrics?) -> Int { max(1, m?.cores ?? ProcessInfo.processInfo.activeProcessorCount) }
    /// Percent of one core as a share of the whole Mac, the way the Activity screen counts it.
    func share(_ cpu: Double, _ cores: Int) -> Double { cpu / (Double(cores) * 100) }
    func label(_ a: ActivityApp) -> String { a.pids.count > 1 ? "\(a.name) (\(a.pids.count) processes)" : a.name }
    /// "8%", or "under 1%" for a share that is there but small, as the Activity screen writes it.
    func percent(_ v: Double) -> String {
        let p = v * 100
        return p > 0 && p < 1 ? "under 1%" : "\(Int(p.rounded()))%"
    }
    func num(_ v: Double) -> String { v >= 10 ? "\(Int(v.rounded()))" : String(format: "%.1f", v) }
    func when(_ d: Date) -> String { FactsAnswerer(facts: nil, timeZone: timeZone).when(d) }
}
