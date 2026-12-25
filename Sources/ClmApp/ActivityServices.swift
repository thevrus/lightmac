import AppKit
import CleanKit
import Foundation

struct ActivityControl: Sendable {
    /// Takes about five seconds on a real Mac. Nil when nothing could be read.
    var sample: @Sendable () async -> ActivitySample?
    var reset: @Sendable () -> Void

    static func live() -> ActivityControl {
        let sampler = ActivitySampler()
        return ActivityControl(sample: { await Background.run(qos: .utility) { sampler.sample() } }, reset: { sampler.reset() })
    }

    /// Made-up apps that move a little with the clock. Reads nothing.
    static func fake(_ make: @escaping @Sendable (Date, Int) -> ActivitySample = FakeActivity.sample) -> ActivityControl {
        let count = Locked(0)
        return ActivityControl(
            sample: {
                let n = count.next()
                // The first reading has no network or GPU yet, as on a real Mac.
                return make(Date(), n)
            }, reset: { count.zero() })
    }
}

/// Asks an app to quit, as its own Quit menu item would: it may ask to save, or say no. Force Quit and ending processes
/// run only behind the screen's own question, and nothing that is part of macOS is ever asked.
struct AppQuitter: Sendable {
    var canQuit: @MainActor @Sendable (_ bundle: String) -> Bool
    var quit: @MainActor @Sendable (_ bundle: String) -> Bool
    /// Forces it closed without asking. Only ever called behind the screen's own confirmation.
    var forceQuit: @MainActor @Sendable (_ bundle: String) -> Bool
    var open: @MainActor @Sendable (_ bundles: [String]) -> [String: Date?]
    /// The user a process runs as, and its executable: what `ProcessEnding.refusal` decides by.
    var owner: @Sendable (_ pid: Int32) -> uid_t? = ProcessEnding.owner(of:)
    var path: @Sendable (_ pid: Int32) -> String? = ProcessEnding.path(of:)
    /// Ends the person's own processes (see `ProcessEnding.end`); returns the ones still running.
    var end: @Sendable (_ targets: [(pid: Int32, path: String?)]) async -> [Int32] = { await ProcessEnding.end($0) }

    static let live = AppQuitter(
        canQuit: { !running($0).isEmpty },
        quit: { bundle in
            let apps = running(bundle)
            // `terminate()`, never a forced quit: the app decides, unsaved work is asked about.
            for app in apps { _ = app.terminate() }
            return !apps.isEmpty
        },
        forceQuit: { bundle in
            let apps = running(bundle)
            for app in apps { _ = app.forceTerminate() }
            return !apps.isEmpty
        },
        open: { bundles in
            let wanted = Set(bundles.filter { !$0.hasPrefix("/System/Library/") })
            var out: [String: Date?] = [:]
            for app in NSWorkspace.shared.runningApplications where askable(app) {
                guard let path = app.bundleURL?.path, wanted.contains(path) else { continue }
                let was = out[path] ?? nil
                out[path] = [was, app.launchDate].compactMap { $0 }.min()
            }
            return out
        })

    /// The running copies of an app that may be asked: a regular app, not LightMac, not Finder, not macOS's own parts.
    @MainActor static func running(_ bundle: String) -> [NSRunningApplication] {
        guard !bundle.hasPrefix("/System/Library/") else { return [] }
        return NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.path == bundle && askable($0) }
    }

    @MainActor private static func askable(_ app: NSRunningApplication) -> Bool {
        app.activationPolicy == .regular && app != .current && app.bundleIdentifier != "com.apple.finder"
    }

    /// Never quits anything: records what it was asked. Apps whose path is in `open` can be asked; `launched` says
    /// when each started.
    static func fake(
        open: Set<String>? = nil, launched: [String: Date] = [:], asked: Locked<[String]> = Locked([]),
        forced: Locked<[String]> = Locked([]), owners: [Int32: uid_t] = [:], ended: Locked<[Int32]> = Locked([])
    ) -> AppQuitter {
        let can: @Sendable (String) -> Bool = { bundle in open?.contains(bundle) ?? !bundle.hasPrefix("/System/Library/") }
        return AppQuitter(
            canQuit: { can($0) },
            quit: { bundle in
                asked.update { $0.append(bundle) }
                return true
            },
            forceQuit: { bundle in
                forced.update { $0.append(bundle) }
                return true
            },
            open: { bundles in
                Dictionary(bundles.filter(can).map { ($0, launched[$0]) }, uniquingKeysWith: { a, _ in a })
            },
            // A process not named in `owners` is the person's own.
            owner: { owners[$0] ?? getuid() }, path: { _ in nil },
            end: { targets in
                ended.update { $0 += targets.map(\.pid) }
                return []
            })
    }
}

extension Locked where Value == Int {
    func next() -> Int {
        update { value -> Int in
            value += 1; return value
        }
    }
    func zero() { update { $0 = 0 } }
}

/// The demo's apps: a browser with many helpers, a video call, a music app, a sync tool, and parts of macOS.
enum FakeActivity {
    struct App {
        var name: String
        var bundle: String?
        var processes: Int
        var cpu: Double
        var memoryGB: Double
        var energy: Double
        var threads: Int
        var downKB: Double
        var upKB: Double
        var gpu: Double
        /// The executable, for a process with no bundle.
        var path: String? = nil
    }

    static let apps: [App] = [
        App(
            name: "Google Chrome", bundle: "/Applications/Google Chrome.app", processes: 23, cpu: 64, memoryGB: 4.2, energy: 28,
            threads: 412, downKB: 180, upKB: 24, gpu: 0.09),
        App(
            name: "zoom.us", bundle: "/Applications/zoom.us.app", processes: 4, cpu: 48, memoryGB: 0.9, energy: 21, threads: 96,
            downKB: 420, upKB: 310, gpu: 0.18),
        App(
            name: "Final Cut Pro", bundle: "/Applications/Final Cut Pro.app", processes: 3, cpu: 22, memoryGB: 2.6, energy: 9, threads: 88,
            downKB: 0, upKB: 0, gpu: 0.31),
        App(
            name: "Music", bundle: "/System/Applications/Music.app", processes: 2, cpu: 3, memoryGB: 0.4, energy: 1.2, threads: 31,
            downKB: 40, upKB: 1, gpu: 0.01),
        App(
            name: "Dropbox", bundle: "/Applications/Dropbox.app", processes: 3, cpu: 6, memoryGB: 0.6, energy: 2.4, threads: 64,
            downKB: 90, upKB: 640, gpu: 0),
        App(
            name: "Slack", bundle: "/Applications/Slack.app", processes: 6, cpu: 4, memoryGB: 1.1, energy: 1.8, threads: 120,
            downKB: 12, upKB: 3, gpu: 0.02),
        App(
            name: "WindowServer", bundle: nil, processes: 1, cpu: 14, memoryGB: 0.7, energy: 6, threads: 24, downKB: 0, upKB: 0,
            gpu: 0.12, path: "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer"),
        App(name: "kernel_task", bundle: nil, processes: 1, cpu: 9, memoryGB: 2.9, energy: 0, threads: 560, downKB: 6, upKB: 2, gpu: 0),
        App(
            name: "Finder", bundle: "/System/Library/CoreServices/Finder.app", processes: 1, cpu: 0.4, memoryGB: 0.3, energy: 0.1,
            threads: 12, downKB: 0, upKB: 0, gpu: 0),
    ]

    /// `n` counts readings since the screen opened; the first has no network or GPU numbers.
    static func sample(now: Date, n: Int) -> ActivitySample {
        let t = now.timeIntervalSince1970
        var processes: [ActivityProcess] = []
        var out: [ActivityApp] = []
        var pid: Int32 = 400
        for (i, a) in apps.enumerated() {
            let wave = 1 + 0.15 * sin(t / 3 + Double(i))
            var pids: [Int32] = []
            for k in 0..<a.processes {
                pid += 1
                // The kernel is process 0, as on a real Mac.
                let pid = a.name == "kernel_task" ? 0 : pid
                pids.append(pid)
                let part = 1 / Double(a.processes)
                processes.append(
                    ActivityProcess(
                        pid: pid, name: k == 0 ? a.name : "\(a.name) Helper", app: a.name, cpu: a.cpu * wave * part,
                        memoryBytes: UInt64(a.memoryGB * part * 1_073_741_824), energy: a.energy * wave * part,
                        threads: a.threads / a.processes, downPerSecond: n > 1 ? a.downKB * 1000 * wave * part : nil,
                        upPerSecond: n > 1 ? a.upKB * 1000 * part : nil, gpu: n > 1 ? a.gpu * wave * part : nil, path: a.path))
            }
            out.append(
                ActivityApp(
                    name: a.name, bundle: a.bundle, pids: pids, cpu: a.cpu * wave, memoryBytes: UInt64(a.memoryGB * 1_073_741_824),
                    energy: a.energy * wave, threads: a.threads, downPerSecond: n > 1 ? a.downKB * 1000 * wave : nil,
                    upPerSecond: n > 1 ? a.upKB * 1000 : nil, gpu: n > 1 ? a.gpu * wave : nil, path: a.path))
        }
        return ActivitySample(takenAt: now, apps: out, processes: processes, networkMeasured: n > 1, gpuMeasured: n > 1)
    }
}
