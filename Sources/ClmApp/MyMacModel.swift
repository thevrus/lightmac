import CleanKit
import Foundation
import Observation

/// My Mac: what this Mac is and whether it is healthy. Read-only; every value may be missing.
@MainActor @Observable
final class MyMacModel {
    private(set) var snapshot: MacSnapshot?
    private(set) var loading = false
    /// Filled only when the user presses Show. Kept in memory for the screen, never written or logged.
    private(set) var serial: String?
    /// Show was pressed and macOS gave nothing.
    private(set) var serialMissing = false

    @ObservationIgnored private var live: LiveMetrics?
    private let health: any MacHealth
    init(health: any MacHealth) { self.health = health }

    /// One line for Home: "Battery good, disk 194 GB free". Nil when nothing is known.
    var healthLine: String? { snapshot.flatMap { MacFacts.healthLine($0) } }

    var headline: String? { snapshot.flatMap { MacFacts.headline($0) ?? $0.identity.modelName } }
    var since: String? { snapshot.flatMap { MacFacts.since($0) } }
    var groups: [MacGroup] { snapshot.map { MacFacts.groups($0) } ?? [] }
    /// Model, chip, memory and macOS on one line: what Copy puts on the clipboard.
    var identity: String? { snapshot.flatMap { MacFacts.identity($0) } }
    var coverageURL: URL? { snapshot.flatMap { URL(string: $0.coverage.checkURL) } }

    func load() async {
        guard !loading else { return }
        loading = true
        let started = Date()
        snapshot = await health.snapshot()
        loading = false
        // The slow checks take a second or more: a live reading that came meanwhile is newer than theirs.
        if let live, live.takenAt >= started { take(live) }
    }

    /// Status's reading of each second, for the rows that change while the page is open. A value it lacks stays as it
    /// was, and nothing is set when nothing changed, so the card is not redrawn for it. True when the battery changed.
    @discardableResult
    func take(_ m: LiveMetrics) -> Bool {
        live = m
        guard let old = snapshot else { return false }
        var new = old
        if let battery = m.battery { new.battery = battery }
        if let memory = m.pressure { new.memory = memory }
        if let heat = m.heat { new.heat = heat }
        // Free space moves by a few bytes all the time: only a change someone can read counts.
        if let free = m.diskFree, old.disk.freeBytes.map(MacFacts.size) != MacFacts.size(free) { new.disk.freeBytes = free }
        if new != old { snapshot = new }
        return new.battery != old.battery
    }

    /// The only place the serial number is read: the user's own click.
    func showSerial() {
        serial = health.serialNumber()
        serialMissing = serial == nil
    }

    func hideSerial() {
        serial = nil
        serialMissing = false
    }
}

struct MacFact: Identifiable, Equatable {
    var id: String { label }
    var label: String
    var value: String
    var note: String?
    /// What the note stands for, shown on hover: the names behind a plain sentence.
    var help: String?
    /// The System Settings page where a person changes it. Nil when there is nothing to open.
    var settings: URL?
}

/// One category on This Mac: closed it is a name and one short answer, open it shows its facts.
struct MacGroup: Identifiable, Equatable {
    enum Kind: String { case battery, storage, safety, about }
    var id: Kind
    var title: String
    /// What the closed row says. Anything wrong inside is named here, so nothing needs opening to be noticed.
    var summary: String
    /// The summary names a problem, so other news joins it and never takes its place.
    var isTrouble = false
    var facts: [MacFact]

    /// The Battery row with the charger's trouble: in place of "Good", beside "Worn".
    func summary(charger trouble: String?) -> String {
        guard let trouble else { return summary }
        return isTrouble ? summary + " · " + trouble : trouble
    }
}

/// The words on My Mac, from a snapshot. A missing value drops its row or its part; nothing is guessed.
enum MacFacts {
    static func size(_ bytes: UInt64) -> String { bytes.bytesText }

    /// "Battery good, disk 194 GB free". Memory and heat join only when they are not normal.
    static func healthLine(_ s: MacSnapshot) -> String? {
        var parts: [String] = []
        if let b = s.battery, b.verdict != .unknown {
            // The engine's verdict, without the explanation after the colon.
            let words = b.verdict.words.split(separator: ":").first.map(String.init) ?? b.verdict.words
            parts.append("battery " + words.lowercased())
        }
        if let free = s.disk.freeBytes { parts.append("disk \(size(free)) free") }
        if let m = s.memory, m != .normal { parts.append("memory " + m.words.lowercased()) }
        guard !parts.isEmpty else { return nil }
        let line = parts.joined(separator: ", ")
        return line.prefix(1).uppercased() + line.dropFirst()
    }

    /// Apple's title-case label in sentence case, as every row reads: "Coverage Expired" as "Coverage expired". Only
    /// plain capitalised words after the first are lowered, so a name like "AppleCare+" keeps its capitals.
    static func sentenceCase(_ label: String) -> String {
        label.split(separator: " ", omittingEmptySubsequences: false).enumerated().map { index, word in
            guard index > 0, let first = word.first, first.isUppercase, word.dropFirst().allSatisfy(\.isLowercase) else {
                return String(word)
            }
            return word.lowercased()
        }
        .joined(separator: " ")
    }

    /// "You've used this Mac for 2 years, 3 months" (no period, like every row title). Nil when the setup date is unknown.
    static func headline(_ s: MacSnapshot, now: Date = Date()) -> String? {
        guard let setup = s.identity.setupDate, setup <= now else { return nil }
        return "You’ve used this Mac for \(HealthWords.span(from: setup, to: now))"
    }

    /// "Set up 4 March 2024. Made around January 2024."
    static func since(_ s: MacSnapshot) -> String? {
        guard let setup = s.identity.setupDate else { return nil }
        var line = "Set up \(setup.formatted(date: .long, time: .omitted))."
        if let made = s.identity.madeAround { line += " Made around \(made.formatted(.dateTime.month(.wide).year()))." }
        return line
    }

    /// "MacBook Pro (14-inch, M5) · Apple M5 Pro · 32 GB memory · macOS 27.2 (26C123)": the line Copy puts on the clipboard.
    static func identity(_ s: MacSnapshot) -> String? {
        let id = s.identity
        let ram = id.memoryBytes.map { "\($0 >> 30) GB memory" }
        let os = id.macOSVersion.map { "macOS \($0)" + (id.macOSBuild.map { " (\($0))" } ?? "") }
        let parts = [id.modelName ?? id.modelID, id.chip, ram, os].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Past two weeks without a restart, the Last restart row suggests one, once, without nagging.
    static let restartHint: TimeInterval = 14 * 86_400

    private static func settingsPage(_ page: String) -> URL? { URL(string: "x-apple.systempreferences:com.apple." + page) }

    /// One line per built-in guard: On or Off, what that means, and for an off one the Settings page that changes it.
    /// A guard that could not be read has no line. System Integrity Protection has no Settings page, so its line says
    /// what to do instead. Status only: nothing here changes a setting.
    static func protection(_ p: Protection) -> [MacFact] {
        func line(_ name: String, _ on: Bool?, _ whenOn: String, _ whenOff: String, _ page: String?) -> MacFact? {
            guard let on else { return nil }
            return MacFact(
                label: name, value: on ? L10n.t("On") : L10n.t("Off"), note: on ? whenOn : whenOff,
                settings: on ? nil : page.flatMap(settingsPage))
        }
        return [
            line(
                "FileVault", p.fileVault, L10n.t("Your files stay locked if this Mac is lost or stolen."),
                L10n.t("If this Mac is lost or stolen, someone may be able to read your files."),
                "settings.PrivacySecurity.extension?FileVault"),
            line(
                L10n.t("Firewall"), p.firewall, L10n.t("Blocks unwanted connections from other computers."),
                L10n.t("Off is how macOS comes; turn it on if you use public Wi-Fi."),
                "Network-Settings.extension?Firewall"),
            line(
                "Gatekeeper", p.gatekeeper, L10n.t("Checks apps from the internet before they open."),
                L10n.t("Apps from the internet open without Apple\u{2019}s safety check."),
                "settings.PrivacySecurity.extension?Security"),
            line(
                "System Integrity Protection", p.sip, L10n.t("Keeps the files that run macOS from being changed."),
                L10n.t("To turn it on, start your Mac in Recovery, open Terminal, type csrutil enable and restart."),
                nil),
        ].compactMap { $0 }
    }

    /// What the closed category says about the guards that are off. The firewall being off is how macOS comes, so it
    /// is not counted beside a guard that is really missing: it is named only when nothing else is off.
    static func offSummary(_ p: Protection) -> String? {
        let off = p.missing
        if off.count > 1 { return "\(off.count) protections off" }
        switch off.first {
        case .fileVault: return "FileVault off"
        case .gatekeeper: return "Gatekeeper off"
        case .sip: return "System Integrity Protection off"
        case nil: return p.firewall == false ? "Firewall off" : nil
        }
    }

    /// The facts in four categories. A category with nothing known is left out.
    static func groups(_ s: MacSnapshot, now: Date = Date()) -> [MacGroup] {
        let facts = rows(s, now: now)
        func pick(_ labels: String...) -> [MacFact] { labels.compactMap { label in facts.first { $0.label == label } } }
        // The words before the engine's explanation: "Worn", not "Worn: below 80% of its original capacity".
        func short(_ words: String) -> String { words.split(separator: ":").first.map(String.init) ?? words }
        var out: [MacGroup] = []

        var battery = pick("Battery", "Charge")
        if let first = battery.first {
            let verdict = s.battery.flatMap { $0.verdict == .unknown ? nil : short($0.verdict.words) }
            // Its category is already called Battery.
            if first.label == "Battery" { battery[0].label = "Condition" }
            let isTrouble = s.battery.map { $0.verdict == .worn || $0.verdict == .serviceRecommended } ?? false
            out.append(
                MacGroup(id: .battery, title: "Battery", summary: verdict ?? first.value, isTrouble: isTrouble, facts: battery))
        }

        var storage: [String] = []
        if s.disk.smart == .failing { storage.append("Disk failing") }
        if let m = s.memory, m != .normal { storage.append("Memory " + m.words.lowercased()) }
        if let h = s.heat, h != .nominal { storage.append(short(h.words)) }
        if let free = s.disk.freeBytes { storage.append(size(free) + " free") }
        let storageFacts = pick("Disk", "Memory", "Heat")
        if let first = storageFacts.first {
            out.append(
                MacGroup(
                    id: .storage, title: "Storage and memory",
                    summary: storage.isEmpty ? first.value : storage.joined(separator: " · "), facts: storageFacts))
        }

        let guards = protection(s.protection)
        let safetyFacts = pick("Backups") + guards
        if !safetyFacts.isEmpty {
            var wrong: [String] = []
            if s.backups?.count == 0 { wrong.append("Backups not set up") }
            if let off = offSummary(s.protection) { wrong.append(off) }
            // "All on" only when the backups and all four guards were read. Fewer guards are counted, not called all.
            let guardsOn = guards.count == 4 ? "Protections on" : guards.count == 1 ? "1 protection on" : "\(guards.count) protections on"
            let fine = guards.isEmpty ? "Backups on" : s.backups != nil && guards.count == 4 ? "All on" : guardsOn
            out.append(
                MacGroup(
                    id: .safety, title: "Backups and protection",
                    summary: wrong.isEmpty ? fine : wrong.joined(separator: " · "),
                    facts: safetyFacts))
        }

        out.append(
            MacGroup(
                id: .about, title: "About this Mac", summary: s.identity.modelName ?? s.identity.chip ?? "",
                facts: pick("Last restart", "Coverage")))
        return out
    }

    static func rows(_ s: MacSnapshot, now: Date = Date()) -> [MacFact] {
        var out: [MacFact] = []
        if let b = s.battery {
            var parts: [String] = []
            if let p = b.healthPercent { parts.append("\(p)% of its original capacity") }
            if let runway = BatteryRunway.words(battery: b, setup: s.identity.setupDate, now: now) { parts.append(runway) }
            if let c = b.cycles { parts.append(b.designCycles.map { "\(c) of \($0) cycles" } ?? "\(c) cycles") }
            if b.verdict != .unknown {
                let verdict = b.appleCondition.map { "\(b.verdict.words) (macOS says: \($0))" } ?? b.verdict.words
                out.append(MacFact(label: "Battery", value: verdict, note: parts.isEmpty ? nil : parts.joined(separator: " · ")))
            } else if let first = parts.first {
                let rest = parts.dropFirst()
                out.append(MacFact(label: "Battery", value: first, note: rest.isEmpty ? nil : rest.joined(separator: " · ")))
            }
            // How full it is now is another question than how worn it is, so it has its own row.
            var charge = [b.chargePercent.map { "\($0)%" }, b.charge?.words].compactMap { $0 }
            if let w = b.chargerWatts { charge.append("\(w.formatted())\u{00A0}W charger") }
            if let first = charge.first {
                let rest = charge.dropFirst()
                out.append(MacFact(label: "Charge", value: first, note: rest.isEmpty ? nil : rest.joined(separator: " · ")))
            }
        }
        let smart: String? =
            switch s.disk.smart {
            case .verified, .failing: "Health check: \(s.disk.smart.words)"
            case .notSupported, .unknown: nil
            }
        if let free = s.disk.freeBytes {
            let value = size(free) + " free" + (s.disk.totalBytes.map { " of " + size($0) } ?? "")
            out.append(MacFact(label: "Disk", value: value, note: smart))
        } else if let smart {
            out.append(MacFact(label: "Disk", value: smart, note: nil))
        }
        if let m = s.memory {
            let note =
                switch m {
                case .normal: "Plenty of room for the apps you have open."
                case .busy: "macOS is squeezing memory to keep up. Nothing to do yet."
                case .tight: "Apps may slow down. Closing a few helps."
                }
            out.append(MacFact(label: "Memory", value: m.words, note: note))
        }
        if let h = s.heat, h != .nominal { out.append(MacFact(label: "Heat", value: h.words, note: nil)) }
        if let b = s.backups {
            if b.count == 0 {
                out.append(
                    MacFact(label: "Backups", value: "Not set up", note: "Time Machine has no backup disk. Set one up in System Settings."))
            } else {
                let note = b.names.isEmpty ? nil : "Time Machine backs up to " + b.names.joined(separator: " and ") + "."
                out.append(MacFact(label: "Backups", value: "On", note: note))
            }
        }
        out += protection(s.protection)
        if let boot = s.identity.bootDate, boot <= now {
            let up = now.timeIntervalSince(boot)
            let note = up >= restartHint ? "Restarting now and then clears slowdowns. Do it when it suits you." : nil
            out.append(MacFact(label: "Last restart", value: HealthWords.uptime(up) + " ago", note: note))
        }
        if let label = s.coverage.label {
            out.append(
                MacFact(
                    label: "Coverage", value: sentenceCase(label) + (s.coverage.theftAndLoss == true ? " · theft and loss" : ""),
                    note: "From this Mac’s own records."))
        }
        return out
    }
}

final class FakeMacHealth: MacHealth, @unchecked Sendable {
    private let lock = NSLock()
    private var reads = 0
    private let made: MacSnapshot
    private let serial: String?

    init(snapshot: MacSnapshot = FakeMacHealth.sample(), serial: String? = "C02DEMO123XY") {
        made = snapshot
        self.serial = serial
    }

    var serialReads: Int { lock.withLock { reads } }

    func snapshot() async -> MacSnapshot { made }

    func serialNumber() -> String? {
        lock.withLock { reads += 1 }
        return serial
    }

    static func sample(now: Date = Date()) -> MacSnapshot {
        var id = MacIdentity()
        id.modelName = "MacBook Pro (14-inch, M5)"
        id.chip = "Apple M5 Pro"
        id.memoryBytes = 32 << 30
        id.macOSVersion = "27.2"
        id.macOSBuild = "26C101"
        id.bootDate = now.addingTimeInterval(-(3 * 86_400 + 4 * 3600))
        id.setupDate = Calendar.current.date(byAdding: DateComponents(year: -2, month: -3, day: -4), to: now)
        id.madeAround = Calendar.current.date(byAdding: DateComponents(year: -2, month: -4), to: now)
        let battery = BatteryHealth.parse(
            smart: [
                "CycleCount": 212, "DesignCycleCount9C": 1000, "DesignCapacity": 6249, "NominalChargeCapacity": 5770,
                "ExternalConnected": true, "IsCharging": false, "FullyCharged": true, "AdapterDetails": ["Watts": 96],
            ], ps: ["Current Capacity": 100, "Max Capacity": 100])
        return MacSnapshot(
            battery: battery, disk: DiskHealth(freeBytes: 76_000_000_000, totalBytes: 994_700_000_000, smart: .verified),
            memory: .normal, identity: id, heat: .nominal, cpu: CPUUsage(now: 0.08, average24h: nil, samples: 0),
            coverage: Coverage(label: "AppleCare+", theftAndLoss: false), backups: Backups(count: 1, names: ["Backup Disk"]),
            protection: Protection(fileVault: true, firewall: true, sip: true, gatekeeper: true))
    }
}
