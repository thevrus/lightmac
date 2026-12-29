import AppKit
import CleanKit
import SwiftUI

// Two Mac tools on the Tools page, beside Keep Screen On and Clean Screen: Eject All Disks and Internet Speed. Neither
// removes or moves a file. Internet Speed runs macOS's own `networkQuality` against Apple's servers, only when pressed.

/// How many disks Eject All Disks let go of, and the first one that would not (it is in use).
struct EjectResult: Equatable {
    var ejected: Int
    var busy: BusyDisk?
}

/// A disk that would not eject, and what holds it. No holders: nothing LightMac may look at (macOS itself, mostly).
struct BusyDisk: Equatable {
    var name: String
    var mount: String
    var holders: [DiskHolder] = []
}

/// What `networkQuality` measured: bits per second each way, and responsiveness in round trips per minute.
struct SpeedResult: Equatable {
    var down: Double
    var up: Double
    var rpm: Int?

    /// `networkQuality -c`'s JSON. Nil when it holds no download figure (offline, or the test was cut short).
    static func parse(_ data: Data) -> SpeedResult? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let down = (json["dl_throughput"] as? NSNumber)?.doubleValue, down > 0
        else { return nil }
        let up = (json["ul_throughput"] as? NSNumber)?.doubleValue ?? 0
        let rpm = (json["responsiveness"] as? NSNumber ?? json["dl_responsiveness"] as? NSNumber)?.intValue
        return SpeedResult(down: down, up: up, rpm: rpm)
    }

    /// "↓ 312 Mbps  ↑ 41 Mbps": the tile's line once a test has run.
    var figures: String {
        "↓ \(Self.mbps(down))  ↑ \(Self.mbps(up))"
    }

    /// What the speed is good for, in words anyone reads: the toast after a test.
    var verdict: String {
        let megabits = down / 1_000_000
        let lag = (rpm ?? 1000) < 200
        let use =
            megabits < 5
            ? L10n.t("Slow: pages load, but video may stutter.")
            : megabits < 25
                ? L10n.t("Good for browsing and HD video.")
                : megabits < 100 ? L10n.t("Fast: 4K video and video calls run smoothly.") : L10n.t("Very fast.")
        return lag ? use + " " + L10n.t("Video calls may lag.") : use
    }

    static func mbps(_ bits: Double) -> String {
        let megabits = bits / 1_000_000
        return megabits < 10
            ? L10n.t("%@ Mbps", megabits.formatted(.number.precision(.fractionLength(1))))
            : L10n.t("%@ Mbps", Int(megabits.rounded()).formatted())
    }
}

struct MacTools {
    var ejectDisks: @MainActor () async -> EjectResult
    /// Nil when there was no connection or the test failed.
    var speedTest: @MainActor () async -> SpeedResult?

    static let live = MacTools(
        ejectDisks: {
            await Task.detached(priority: .userInitiated) { () -> EjectResult in
                let keys: [URLResourceKey] = [.volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey, .volumeNameKey]
                let volumes =
                    FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
                var result = EjectResult(ejected: 0)
                for url in volumes where url.path != "/" {
                    guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
                    let external = values.volumeIsEjectable == true || values.volumeIsRemovable == true
                    guard external, values.volumeIsInternal != true else { continue }
                    do {
                        try NSWorkspace.shared.unmountAndEjectDevice(at: url)
                        result.ejected += 1
                    } catch {
                        // A second volume of a drive already ejected went with it: not busy, just gone.
                        let mounted = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil) ?? []
                        guard mounted.contains(where: { $0.standardizedFileURL == url.standardizedFileURL }) else { continue }
                        // In use: a file is open on it or a copy is running. It stays, and the question names what holds it.
                        if result.busy == nil {
                            result.busy = BusyDisk(
                                name: values.volumeName ?? url.lastPathComponent, mount: url.path,
                                holders: DiskHolders.read(on: url.path) ?? [])
                        }
                    }
                }
                return result
            }.value
        },
        speedTest: {
            await Task.detached(priority: .userInitiated) { () -> SpeedResult? in
                let test = Process()
                test.executableURL = URL(fileURLWithPath: "/usr/bin/networkQuality")
                // Computer-readable output, and never longer than half a minute.
                test.arguments = ["-c", "-M", "30"]
                let out = Pipe()
                test.standardOutput = out
                test.standardError = FileHandle.nullDevice
                do { try test.run() } catch {
                    NSLog("LightMac: could not run networkQuality: \(error)")
                    return nil
                }
                let data = out.fileHandleForReading.readDataToEndOfFile()
                test.waitUntilExit()
                return SpeedResult.parse(data)
            }.value
        })
}

extension MacTools {
    /// For tests and screenshot runs: nothing on the Mac or the network is touched.
    @MainActor static func inMemory(speed: SpeedResult? = SpeedResult(down: 312_000_000, up: 41_000_000, rpm: 900)) -> MacTools {
        MacTools(ejectDisks: { EjectResult(ejected: 0) }, speedTest: { speed })
    }
}
