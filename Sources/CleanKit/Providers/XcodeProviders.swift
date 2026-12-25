// `xcode_derived_data` and `simulator_devices` are ported from another project: see NOTICE.
import Darwin
import Foundation

extension Providers {
    // MARK: Xcode DerivedData

    /// One item per DerivedData folder, named after the project it was built from (Xcode writes
    /// the path to `info.plist`). A folder whose project is gone is an orphan: junk, nothing to
    /// rebuild. Params: `path`, `skip` (shared caches that are not per-project).
    static func derivedData(_ rule: Rule, home: String, isolated: Bool) -> [Scanner.Candidate] {
        let root = Paths.expand(rule.paramString("path") ?? "~/Library/Developer/Xcode/DerivedData")
        if isolated && !(root == home || root.hasPrefix(home + "/")) { return [] }
        let skip = Set(rule.paramList("skip"))
        var out: [Scanner.Candidate] = []
        for e in Dir.read(root) ?? [] where e.isDir && !e.isSymlink && !e.name.hasPrefix(".") && !skip.contains(e.name) {
            let path = root + "/" + e.name
            let project = e.name.split(separator: "-").first.map(String.init) ?? e.name
            var v = Verdict(label: "\(project) (\(rule.name))")
            if let ws = workspacePath(path) {
                let place = Paths.tilde((ws as NSString).deletingLastPathComponent)
                v.label = "\((ws as NSString).lastPathComponent) · \(place)"
                if gone(ws, home: home) {
                    v.tier = .junk
                    v.cost = Cost.none
                    v.reasons = ["its Xcode project \(Paths.tilde(ws)) no longer exists"]
                }
            }
            out.append(Scanner.Candidate(path: path, rule: rule, fromEach: false, verdict: v))
        }
        return out
    }

    /// The project or workspace a DerivedData folder was built from, from its `info.plist`.
    static func workspacePath(_ derivedDataFolder: String) -> String? {
        guard let plist = Plist.dictionary(at: derivedDataFolder + "/info.plist"),
            let ws = plist["WorkspacePath"] as? String, ws.hasPrefix("/")
        else { return nil }
        return ws
    }

    /// Really gone: missing in a place always on this Mac (`projectGoneForSure`), or on a disk that is mounted right now
    /// with no link on the way. A signed-out cloud drive or a link to an unplugged disk only looks gone.
    static func gone(_ path: String, home: String) -> Bool {
        if projectGoneForSure(path, home: home) { return true }
        let parts = path.split(separator: "/")
        guard parts.first == "Volumes", parts.count > 2, !parts.contains("..") else { return false }
        let volume = "/Volumes/" + parts[1]
        return Paths.exists(volume) && !linkOnTheWay(path, below: volume + "/") && LaunchItems.isMissing(path)
    }

    // MARK: Simulators

    /// Every simulator device under the user's CoreSimulator folder, from its `device.plist`. A
    /// device holds the apps and data put on it, so it is the user's call (`review`) unless its
    /// runtime is gone and it can never boot again (`cold`, if `KeepSafe` finds it was never used).
    /// "Gone" needs both of simctl's answers: the device is unavailable and no installed runtime has its id. A device that is only
    /// unavailable to the Xcode selected right now, or anything simctl did not say, stays `review`.
    static func simulatorDevices(_ rule: Rule, runner: CommandRunner, home: String, now: Int64) -> [Scanner.Candidate] {
        let folders = simulatorFolders(home: home)
        guard !folders.isEmpty else { return [] }
        var gone: [String: SimDevice] = [:]
        if let d = runner.run(["xcrun", "simctl", "list", "devices", "-j"], 30), d.status == 0,
            let r = runner.run(["xcrun", "simctl", "runtime", "list", "-j"], 30), r.status == 0,
            let installed = installedRuntimes(listJSON: r.output)
        {
            for dev in unavailableDevices(listJSON: d.output) where !installed.contains(dev.runtimeID) { gone[dev.udid.uppercased()] = dev }
        }
        var out: [Scanner.Candidate] = []
        for (folder, plist) in folders {
            guard let udid = plist["UDID"] as? String, let runtime = plist["runtime"] as? String else { continue }
            let name = plist["name"] as? String ?? "Simulator"
            let used = (plist["lastBootedAt"] ?? plist["lastUsedAt"]) as? Date
            let ago = used.map { "last booted \(Scanner.span(max(0, now - Int64($0.timeIntervalSince1970)))) ago" }
            let last = neverBooted(plist) ? "never booted" : ago ?? "boot date unknown"
            var v = Verdict(tier: .review, label: "\(name) (\(runtimeLabel(runtime)))", reasons: ["simulator \(name), \(last)"])
            v.neverBooted = neverBooted(plist)
            if (plist["state"] as? Int) == 3 {
                v.tier = .hot
                v.reasons = ["simulator \(name) is booted"]
            } else if let g = gone[udid.uppercased()], g.runtimeID == runtime, g.dataPath == folder + "/data" {
                v.tier = .cold
                v.reasons = ["runtime removed: \(g.runtime) is no longer installed, so \(name) cannot boot (\(last))"]
            }
            out.append(Scanner.Candidate(path: folder, rule: rule, fromEach: false, verdict: v))
        }
        return out
    }

    static let simulatorsPlace = "Library/Developer/CoreSimulator/Devices"

    /// Each folder that is a simulator device for sure (its `device.plist` names it), with what that file says.
    static func simulatorFolders(home: String) -> [(folder: String, plist: [String: Any])] {
        let root = home + "/" + simulatorsPlace
        guard !Paths.isSymlink(root) else { return [] }
        return (Dir.read(root) ?? []).compactMap { e in
            guard e.isDir, !e.isSymlink, let plist = Plist.dictionary(at: root + "/" + e.name + "/device.plist"),
                (plist["UDID"] as? String)?.uppercased() == e.name.uppercased()
            else { return nil }
            return (root + "/" + e.name, plist)
        }
    }

    /// Whether a `device.plist` says for sure that the device never booted: its boot date is there and is
    /// before any simulator existed (a placeholder), and so is its last use when given. A missing or
    /// unreadable date says nothing, so it does not count.
    static func neverBooted(_ device: [String: Any]) -> Bool {
        func placeholder(_ v: Any) -> Bool { (v as? Date).map { $0.timeIntervalSince1970 < 0 } ?? false }
        guard let booted = device["lastBootedAt"], placeholder(booted) else { return false }
        return device["lastUsedAt"].map(placeholder) ?? true
    }

    /// Runtime ids from `simctl runtime list -j` (disk images, legacy downloads, bundled with
    /// Xcode), or nil when the answer is empty or not what we expect.
    static func installedRuntimes(listJSON: String) -> Set<String>? {
        guard let map = try? JSONSerialization.jsonObject(with: Data(listJSON.utf8)) as? [String: [String: Any]] else { return nil }
        let ids = map.values.map { $0["runtimeIdentifier"] as? String }
        // No runtime at all is what simctl says while CoreSimulator starts or Xcode is switched: unknown.
        return ids.isEmpty || ids.contains(nil) ? nil : Set(ids.compactMap { $0 })
    }

    struct SimDevice: Equatable {
        var udid: String
        var name: String
        var runtime: String
        var dataPath: String
        var runtimeID = ""
    }

    /// Devices simctl reports as unavailable, from `simctl list devices -j` output.
    static func unavailableDevices(listJSON: String) -> [SimDevice] {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(listJSON.utf8)) as? [String: Any],
            let map = obj["devices"] as? [String: Any]
        else { return [] }
        var out: [SimDevice] = []
        for (runtime, list) in map.sorted(by: { $0.key < $1.key }) {
            for case let d as [String: Any] in (list as? [Any]) ?? [] {
                guard (d["isAvailable"] as? Bool) == false,
                    let udid = d["udid"] as? String, !udid.isEmpty,
                    let data = d["dataPath"] as? String, !data.isEmpty
                else { continue }
                out.append(
                    SimDevice(
                        udid: udid, name: d["name"] as? String ?? "Simulator", runtime: runtimeLabel(runtime), dataPath: data,
                        runtimeID: runtime))
            }
        }
        return out
    }

    /// `com.apple.CoreSimulator.SimRuntime.iOS-17-5` becomes `iOS 17.5`.
    static func runtimeLabel(_ key: String) -> String {
        let tail = key.split(separator: ".").last.map(String.init) ?? key
        let parts = tail.split(separator: "-", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return tail }
        return "\(parts[0]) \(parts[1].replacingOccurrences(of: "-", with: "."))"
    }
}
