import CleanKit
import Foundation
import Observation

/// My Mac's battery rows that change by the minute: which apps used the battery since the first reading on battery
/// (up to a minute after unplugging, or LightMac's launch, hence "in the last …" in the words), what keeps the
/// Mac awake, and Low Power Mode. Reads once a minute while LightMac runs, in memory only; never writes, never sends.
@MainActor @Observable
final class BatteryModel {
    private(set) var onBattery = false
    private(set) var hasBattery = false
    private(set) var lowPowerMode = false
    private(set) var top: [BatteryUse.Share] = []
    private(set) var since: Date?
    private(set) var blockers: [SleepBlocker] = []
    private(set) var now = Date()

    private(set) var charger = ChargerCheck()

    private var use: BatteryUse?
    /// The last reading, so names are looked up once per process.
    private var lastReadings: [EnergyReading] = []
    /// One reading at a time: the loop, the screen and Turn Off can all ask for one, and two at once would apply out of
    /// order and count a minute twice.
    private var ticking = false
    private let power: @Sendable () -> PowerState
    private let energy: @Sendable ([EnergyReading]) -> [EnergyReading]
    private let awake: @Sendable () -> [SleepBlocker]?
    private let plug: @Sendable () -> ChargerReading?
    private var loop: Task<Void, Never>?
    /// The fakes only: when they were "unplugged", so two readings a moment apart already make shares.
    private let unpluggedAt: Date?

    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")!

    init(
        power: @escaping @Sendable () -> PowerState, energy: @escaping @Sendable ([EnergyReading]) -> [EnergyReading],
        awake: @escaping @Sendable () -> [SleepBlocker]?, plug: @escaping @Sendable () -> ChargerReading? = { nil },
        unpluggedAt: Date? = nil
    ) {
        self.plug = plug
        self.unpluggedAt = unpluggedAt
        self.power = power
        self.energy = energy
        self.awake = awake
    }

    static func live() -> BatteryModel {
        BatteryModel(
            power: { Power.read() }, energy: { EnergyCounters.read(known: $0) }, awake: { LiveMacFacts.sleepBlockers() },
            plug: { ChargerReading.read() })
    }

    /// A reading a minute until LightMac quits. A reading takes a few milliseconds and starts no process.
    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    /// While Health is on screen: someone may be swapping cables to compare them, so a minute is too long to notice.
    func watchCharger() async {
        while !Task.isCancelled {
            checkCharger()
            try? await Task.sleep(for: .seconds(3))
        }
    }

    func checkCharger(at now: Date = Date()) {
        var next = charger
        next.add(plug(), at: now)
        charger = next
    }

    func tick(at now: Date = Date()) async {
        guard !ticking else { return }
        ticking = true
        defer { ticking = false }
        checkCharger(at: now)
        let p = power()
        hasBattery = p.batteryPercent != nil
        onBattery = hasBattery && !p.onAdapter
        lowPowerMode = p.lowPowerMode
        let energy = energy
        let awake = awake
        let onBattery = onBattery
        let known = lastReadings
        let (readings, held) = await Task.detached(priority: .utility) { (onBattery ? energy(known) : nil, awake()) }.value
        lastReadings = readings ?? []
        blockers = held ?? []
        if let readings {
            if use == nil, let unpluggedAt {
                // The fakes: everything they read started after the "unplug", so it all counts.
                var fake = BatteryUse(since: unpluggedAt, baseline: [])
                fake.add(readings, at: now)
                use = fake
            } else if use == nil {
                use = BatteryUse(since: now, baseline: readings)
            } else {
                use?.add(readings, at: now)
            }
        } else {
            // Plugged in: the next unplug starts over.
            use = nil
        }
        since = use?.since
        top = use.map { $0.ready(at: now) ? $0.top(3) : [] } ?? []
        self.now = now
    }

    // MARK: - Words

    /// "Google Chrome" most, "41% of what apps used in the last 1 h 20 min. Then Xcode 22%, Slack 9%." Only on battery,
    /// after ten minutes of it.
    var useRow: MacFact? {
        guard onBattery, let first = top.first, let since else { return nil }
        let length = HealthWords.uptime(max(BatteryUse.settles, now.timeIntervalSince(since)))
        let span = length == "1 hour" ? "hour" : length == "1 day" ? "day" : length
        var note = "\(Self.percent(first.share)) of what apps used in the last \(span)."
        let rest = top.dropFirst().map { "\($0.app) \(Self.percent($0.share))" }
        if !rest.isEmpty { note += " Then " + rest.joined(separator: ", ") + "." }
        return MacFact(label: "Used the battery most", value: first.app, note: note)
    }

    /// The app keeping the Mac (or its screen) awake. System services and command-line tools are left out: there is
    /// nothing anyone should quit there.
    var awakeBlocker: SleepBlocker? { blockers.first { $0.app != nil || $0.isSelf } }

    var awakeRow: MacFact? {
        guard let b = awakeBlocker, let app = b.app ?? (b.isSelf ? "LightMac" : nil) else { return nil }
        let screen = b.what == "display sleep"
        let note =
            b.isSelf
            ? "You turned on Keep Awake."
            : screen
                ? "The screen stays on while \(app) needs it. Quit it when you’re done."
                : "Your Mac won’t sleep while \(app) needs it. Quit it when you’re done."
        return MacFact(label: screen ? "Keeping the screen on" : "Keeping your Mac awake", value: app, note: note)
    }

    var lowPowerRow: MacFact? {
        guard onBattery else { return nil }
        return lowPowerMode
            ? MacFact(label: "Low Power Mode", value: "On", note: "The battery lasts longer. Some things run a little slower.")
            : MacFact(label: "Low Power Mode", value: "Off", note: "Turning it on makes the battery last longer.")
    }

    /// Is the cable and charger enough, only while plugged in. It names the charger when it is surely the charger
    /// (`chargerIsTheLimit`), and otherwise says either.
    var chargerRow: MacFact? {
        guard let verdict = charger.verdict, let r = charger.reading else { return nil }
        let label = "Charger and cable"
        func w(_ n: Double) -> String { "\(Int(n.rounded()))\u{00A0}W" }
        let arriving = r.arrivingWatts.map(w)
        let swap =
            r.chargerIsTheLimit
            ? "The cable is fine, but only \(w(Double(r.offeredWatts ?? 0))) is offered here. Try a stronger charger."
            : "Try another cable or a stronger charger."
        switch verdict {
        case .checking:
            return MacFact(label: label, value: "Checking…", note: "This takes a few minutes after you plug in.")
        case .well:
            return MacFact(
                label: label, value: "Charging well",
                note: (arriving.map { "Your Mac is getting \($0). " } ?? "") + "The charger and the cable are fine.")
        case .enough:
            return MacFact(
                label: label, value: "Enough power",
                note: r.full
                    ? "The battery is full."
                    : r.batteryWatts > 1 ? "The battery is charging." : "macOS is not charging the battery right now.")
        case .slow:
            return MacFact(
                label: label, value: "Charging slowly",
                note: r.chargerIsTheLimit ? swap : (arriving.map { "Only \($0) arrives. " } ?? "") + swap)
        case .notKeepingUp:
            if let got = r.arrivingWatts, got < 1 {
                return MacFact(label: label, value: "Not charging", note: "No power is arriving. Try another cable or charger.")
            }
            return MacFact(label: label, value: "Not keeping up", note: r.chargerIsTheLimit ? swap : "The battery is draining. " + swap)
        }
    }

    /// The charger's trouble in two words, for This Mac's closed Battery row. Nil when it charges as it should.
    var chargerTrouble: String? {
        switch charger.verdict {
        case .slow, .notKeepingUp: chargerRow?.value
        default: nil
        }
    }

    static func percent(_ share: Double) -> String { "\(max(1, Int((share * 100).rounded())))%" }
}

extension BatteryModel {
    /// The fakes: on battery at 64%, Low Power Mode off, Zoom keeping the Mac awake, and apps whose energy grows at a
    /// fixed pace each reading, so two readings make the screenshot's shares.
    static func demo() -> BatteryModel {
        final class Step: @unchecked Sendable {
            private let lock = NSLock()
            private var n: UInt64 = 0
            func next() -> UInt64 {
                lock.withLock {
                    n += 1; return n
                }
            }
        }
        let step = Step()
        let unplugged = Date().addingTimeInterval(-80 * 60)
        let apps: [(String, UInt64)] = [("Google Chrome", 41), ("Xcode", 22), ("Slack", 9), ("Music", 6), ("Finder", 2)]
        return BatteryModel(
            power: { PowerState(onAdapter: false, batteryPercent: 64, lowPowerMode: false) },
            energy: { _ in
                let n = step.next()
                return apps.enumerated().map { i, a in
                    EnergyReading(
                        pid: Int32(100 + i), started: unplugged.timeIntervalSince1970 + 60, app: a.0, nanojoules: a.1 * n * 1_000_000_000)
                }
            },
            awake: { [SleepBlocker(process: "zoom.us", what: "system sleep", reason: "In a meeting", app: "zoom.us")] },
            // `CLM_CHARGER=weak`: a 30 W charger on a busy Mac, for a picture of the row.
            plug: {
                guard ProcessInfo.processInfo.environment["CLM_CHARGER"] == "weak" else { return nil }
                return ChargerReading(
                    agreedWatts: 30, offeredWatts: 30, arrivingWatts: 29, batteryWatts: 4, hoursToFull: 9, percent: 64)
            },
            unpluggedAt: unplugged)
    }
}
