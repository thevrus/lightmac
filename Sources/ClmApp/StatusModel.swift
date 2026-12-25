import AppKit
import CleanKit
import Foundation
import IOKit.pwr_mgt
import Observation

/// Live readings for Status and the menu bar panel. Nothing is read while neither is on screen.
@MainActor @Observable
final class StatusModel {
    private(set) var now: LiveMetrics?
    private(set) var history: [LiveMetrics] = []
    private(set) var processes: ProcessFacts?
    private(set) var score: HealthScore?
    private(set) var totals = CleanTotals()
    var sort = ProcessSort.memory
    static let kept = 40

    private let services: Services
    /// The accessories' batteries, for the menu bar. Off the main actor; fakes and the demo replace it.
    @ObservationIgnored var readAccessories: @Sendable () -> [AccessoryBattery] = { AccessoryBatteries.readAll() }
    private var sampling = false
    private var listing = false
    init(services: Services) { self.services = services }

    func accessories() async -> [AccessoryBattery] {
        let read = readAccessories
        return await Background.run(qos: .utility) { read() }
    }

    func watch() async {
        await readTotals()
        async let list: Void = watchProcesses()
        while !Task.isCancelled {
            await sample()
            try? await Task.sleep(for: .seconds(2))
        }
        await list
    }

    private func watchProcesses() async {
        while !Task.isCancelled {
            await readProcesses()
            // `top` itself takes a second: not more often than needed.
            try? await Task.sleep(for: .seconds(3))
        }
    }

    func sample() async {
        guard !sampling, now.map({ Date().timeIntervalSince($0.takenAt) > 1 }) ?? true else { return }
        sampling = true
        defer { sampling = false }
        let read = services.metrics
        take(await Background.run(qos: .utility) { read() })
    }

    func take(_ m: LiveMetrics) {
        now = m
        history.append(m)
        if history.count > Self.kept { history.removeFirst(history.count - Self.kept) }
        score = HealthScore(m)
    }

    func readProcesses() async {
        guard !listing, processes.map({ Date().timeIntervalSince($0.takenAt) > 2 }) ?? true else { return }
        listing = true
        defer { listing = false }
        if let p = await services.macFacts(nil).processes() { processes = p }
    }

    func readTotals() async {
        let remover = services.remover
        totals = CleanTotals(await Background.run(qos: .utility) { remover.history() })
    }

    var rows: [ProcessRow] { sort.sorted(processes?.rows ?? []) }

    func series(_ value: (LiveMetrics) -> Double?) -> [Double] { history.map { value($0) ?? 0 } }
}

enum ProcessSort: String, CaseIterable {
    case name, memory, cpu, energy

    func sorted(_ rows: [ProcessRow]) -> [ProcessRow] {
        switch self {
        case .name: rows.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .memory: rows.sorted { $0.memoryBytes > $1.memoryBytes }
        case .cpu: rows.sorted { $0.cpu > $1.cpu }
        case .energy: rows.sorted { ($0.energy ?? 0) > ($1.energy ?? 0) }
        }
    }
}

/// What LightMac has done on this Mac so far, from the journal. What was put back does not count.
struct CleanTotals: Equatable {
    var bytes: UInt64 = 0
    var appsRemoved = 0
    var cleans = 0

    init() {}

    init(_ history: [RemovalRecord]) {
        for r in history where !r.undone && !r.moved.isEmpty {
            bytes += r.bytes
            let apps = r.moved.filter { $0.original.hasSuffix(".app") }.count
            if apps > 0 { appsRemoved += apps } else { cleans += 1 }
        }
    }
}

@MainActor
struct RunningApp {
    let app: NSRunningApplication
    var pid: Int32 { app.processIdentifier }
    var path: String? { app.bundleURL?.path }
    /// Never ourselves or Finder: one would close this window, the other only restarts.
    var canQuit: Bool { app.activationPolicy == .regular && app != .current && app.bundleIdentifier != "com.apple.finder" }

    /// Keyed by the name `ProcessGroups` gives a row: the bundle's file name without `.app`.
    static func byName() -> [String: RunningApp] {
        var out: [String: RunningApp] = [:]
        for a in NSWorkspace.shared.runningApplications {
            guard let file = a.bundleURL?.deletingPathExtension().lastPathComponent else { continue }
            // An app's helper can share its name; the one with a window wins.
            if out[file] == nil || a.activationPolicy == .regular { out[file] = RunningApp(app: a) }
        }
        return out
    }

    func quit() { app.terminate() }
}

/// Keeps the display on until switched off or LightMac quits. macOS drops it with the process.
@MainActor @Observable
final class KeepAwake {
    static let shared = KeepAwake()
    private(set) var isOn = false
    private var id: IOPMAssertionID = 0

    func toggle() {
        if isOn {
            IOPMAssertionRelease(id)
            isOn = false
        } else {
            isOn =
                IOPMAssertionCreateWithName(
                    kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                    "LightMac keeps this Mac awake" as CFString, &id) == kIOReturnSuccess
        }
    }
}
