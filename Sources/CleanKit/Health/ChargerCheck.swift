// Is the cable and charger enough for this Mac? Pure: readings in, one verdict out.
import Foundation

/// One reading of what the charger gives and what the battery does, from `AppleSmartBattery`.
public struct ChargerReading: Sendable, Equatable {
    /// What the charger and the Mac agreed on.
    public var agreedWatts: Int?
    /// The most the charger offers through this cable. Nil for a plain 5 V one, which offers no choice.
    public var offeredWatts: Int?
    /// What really arrives, and what the Mac uses. Nil where macOS does not report it.
    public var arrivingWatts: Double?
    /// Into the battery, negative while it drains.
    public var batteryWatts: Double
    /// Hours until full at this pace. Nil when the battery is not filling.
    public var hoursToFull: Double?
    public var percent: Int?
    public var full: Bool
    /// macOS gives a reason of its own for not charging, or for charging slowly (heat, a charge limit).
    public var held: Bool
    public var slowedByMac: Bool

    public init(
        agreedWatts: Int? = nil, offeredWatts: Int? = nil, arrivingWatts: Double? = nil, batteryWatts: Double,
        hoursToFull: Double? = nil,
        percent: Int? = nil, full: Bool = false, held: Bool = false, slowedByMac: Bool = false
    ) {
        self.agreedWatts = agreedWatts
        self.offeredWatts = offeredWatts
        self.arrivingWatts = arrivingWatts
        self.batteryWatts = batteryWatts
        self.hoursToFull = hoursToFull
        self.percent = percent
        self.full = full
        self.held = held
        self.slowedByMac = slowedByMac
    }

    /// Nil when unplugged, without a battery, or when the battery's current cannot be read.
    public static func parse(smart: [String: Any]) -> ChargerReading? {
        guard smart["ExternalConnected"] as? Bool == true, smart["BatteryInstalled"] as? Bool != false else { return nil }
        let data = smart["BatteryData"] as? [String: Any] ?? [:]
        func int(_ k: String) -> Int? { (smart[k] as? NSNumber)?.intValue ?? (data[k] as? NSNumber)?.intValue }
        guard let amps = int("InstantAmperage") ?? int("Amperage"), let volts = int("Voltage"), volts > 0 else { return nil }
        let power = smart["PowerTelemetryData"] as? [String: Any] ?? [:]
        let charger = smart["ChargerData"] as? [String: Any] ?? [:]
        func watts(_ k: String) -> Double? { (power[k] as? NSNumber).map { $0.doubleValue / 1000 } }
        func reason(_ k: String) -> Bool { ((charger[k] as? NSNumber)?.intValue ?? 0) != 0 }
        var r = ChargerReading(batteryWatts: Double(amps) * Double(volts) / 1_000_000)
        r.agreedWatts = ((smart["AdapterDetails"] as? [String: Any])?["Watts"] as? NSNumber).map(\.intValue).flatMap { $0 > 0 ? $0 : nil }
        let menu = (smart["AdapterDetails"] as? [String: Any])?["UsbHvcMenu"] as? [[String: Any]] ?? []
        let offers = menu.compactMap { o -> (volts: Double, watts: Double)? in
            guard let mv = (o["MaxVoltage"] as? NSNumber)?.doubleValue, let ma = (o["MaxCurrent"] as? NSNumber)?.doubleValue else {
                return nil
            }
            return (mv / 1000, mv * ma / 1_000_000)
        }
        if offers.contains(where: { $0.volts > 5 }) { r.offeredWatts = offers.map(\.watts).max().map { Int($0.rounded()) } }
        r.arrivingWatts = watts("SystemPowerIn")
        if amps > 0, let now = int("AppleRawCurrentCapacity"), let max = int("AppleRawMaxCapacity"), max > now {
            r.hoursToFull = Double(max - now) / Double(amps)
        }
        if let now = int("CurrentCapacity"), let max = int("MaxCapacity"), max > 0 { r.percent = now * 100 / max }
        r.full = smart["FullyCharged"] as? Bool ?? false
        r.held = reason("NotChargingReason")
        r.slowedByMac = reason("SlowChargingReason")
        return r
    }

    public static func read() -> ChargerReading? { Registry.properties(service: "AppleSmartBattery").flatMap(parse) }

    /// Nearly all the charger offers is in use, so a slow pace is the charger's or cable's limit, not macOS's choice.
    var atItsLimit: Bool {
        guard let agreedWatts, let arrivingWatts else { return false }
        return arrivingWatts >= Double(agreedWatts) * 0.8
    }

    /// Too little power, and it is the charger, not the cable. Every USB-C cable carries 60 W, so a charger that offers
    /// less is the limit itself; one that offers more only does so through a cable that can take it. At 60 W and 100 W it
    /// can be either: those are where a plain and a 5 A cable make a stronger charger stop.
    public var chargerIsTheLimit: Bool {
        // The Mac took less than was offered: then the offer is not what holds it back.
        guard let offeredWatts, let agreedWatts, agreedWatts >= offeredWatts - 3, atItsLimit else { return false }
        return !(58...62).contains(offeredWatts) && !(95...102).contains(offeredWatts)
    }
}

/// Follows the readings since the Mac was plugged in. It waits before it speaks: macOS's figures still describe the
/// time before the plug for about a minute, and a short burst of work may dip into the battery with any charger.
public struct ChargerCheck: Sendable, Equatable {
    public enum Verdict: Sendable, Equatable {
        case checking, well, slow, notKeepingUp
        /// Full, held by macOS, or filling at a pace macOS does not give: nothing is known to be wrong.
        case enough
    }

    /// How long after plugging in the figures may still be old. Measured on an M5: between 58 and 78 seconds.
    public static let settles: TimeInterval = 90
    /// Too little power for this long, draining or filling slowly, is the charger and not a burst of work.
    public static let drains: TimeInterval = 120
    /// Longer than this between readings: the Mac slept, and anything may have been swapped.
    static let gap: TimeInterval = 180
    /// A fill slower than this is "slowly". A Mac's own charger fills an empty battery in about two hours.
    static let slowHours = 4.0
    /// Around zero the battery's current flickers.
    static let still = 1.0

    public private(set) var verdict: Verdict?
    public private(set) var reading: ChargerReading?
    private var pluggedAt: Date?
    private var drainingSince: Date?
    /// Since when too little arrives: a slow fill, or a drain.
    private var shortSince: Date?
    private var lastAt: Date?
    private var sawUnplugged = false

    public init() {}

    /// `reading`: nil when unplugged.
    public mutating func add(_ new: ChargerReading?, at now: Date) {
        guard let new else {
            self = ChargerCheck()
            sawUnplugged = true
            return
        }
        // A different charger, or a sleep in between: start over.
        if let old = reading, let lastAt, old.agreedWatts != new.agreedWatts || now.timeIntervalSince(lastAt) > Self.gap {
            self = ChargerCheck()
            sawUnplugged = true
        }
        let plugged = pluggedAt ?? now
        pluggedAt = plugged
        reading = new
        lastAt = now
        let draining = new.batteryWatts < -Self.still
        drainingSince = draining ? drainingSince ?? now : nil

        // Already plugged in when LightMac opened, and power is arriving: the figures are current.
        let settled = now.timeIntervalSince(plugged) >= Self.settles || (!sawUnplugged && (new.arrivingWatts ?? 0) > Self.still)
        guard settled else {
            // An old figure proves no drain: the two minutes start with the first fresh one.
            drainingSince = nil
            shortSince = nil
            verdict = .checking
            return
        }
        if draining {
            // macOS can drain on purpose down to a charge limit: then no power arrives and it says why.
            if new.held, (new.arrivingWatts ?? 0) <= Self.still {
                shortSince = nil
                verdict = .enough
                return
            }
            shortSince = shortSince ?? now
            if let since = drainingSince, now.timeIntervalSince(since) >= Self.drains {
                verdict = .notKeepingUp
            } else if verdict == nil {
                verdict = .checking
            }
            return
        }
        let judged = Self.judge(new)
        guard judged == .slow else {
            shortSince = nil
            verdict = judged
            return
        }
        let since = shortSince ?? now
        shortSince = since
        // Already known to give too little: draining before, only filling slowly now.
        if verdict == .notKeepingUp || now.timeIntervalSince(since) >= Self.drains {
            verdict = .slow
        } else if verdict == nil {
            verdict = .checking
        }
    }

    private static func judge(_ r: ChargerReading) -> Verdict {
        if r.full { return .enough }
        guard r.batteryWatts > still else {
            // Neither filling nor draining: the charger only just carries the Mac, or macOS holds the charge.
            return !r.held && r.atItsLimit ? .slow : .enough
        }
        guard let hours = r.hoursToFull else { return .enough }
        guard hours > slowHours else { return .well }
        // Near full every battery fills slowly, and macOS slows a hot one: neither is the cable.
        return r.atItsLimit || (!r.slowedByMac && (r.percent ?? 100) < 80) ? .slow : .well
    }
}
