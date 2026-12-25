import Foundation

// System data a simulator makes again by itself. It goes only on a device that is shut down. NOTICE has the credit for
// the list of folders.
extension Providers {
    /// Under a device's `data` folder, with the words its row carries. Never app containers, photos or settings.
    /// `Library/Application Support/PRBPosterExtensionDataStore` is left out: it holds the lock screens someone
    /// set up on the device.
    static let simulatorLeaves: [(place: String, what: String)] = [
        ("private/var/MobileAsset/AssetsV2", "downloaded system assets"),
        ("var/db/diagnostics", "system logs"),
        ("var/db/uuidtext", "system log symbols"),
        ("Library/Caches", "system caches"),
    ]

    /// The folders of `simulatorLeaves` that hold something, on each device whose `device.plist` says it is shut down and not
    /// deleted. The rule's `running_apps` holds them all while any simulator runs; the remover asks again (`OpenFiles`).
    static func simulatorSystemData(_ rule: Rule, home: String) -> [Scanner.Candidate] {
        guard let realRoot = Paths.real(home + "/" + simulatorsPlace) else { return [] }
        var out: [Scanner.Candidate] = []
        // A device that never started has nothing to give, and goes whole when its runtime is gone (`simulatorDevices`).
        for (device, plist) in simulatorFolders(home: home) where isShutDown(plist) && !neverBooted(plist) {
            let name = plist["name"] as? String ?? "Simulator"
            let runtime = (plist["runtime"] as? String).map { " (\(runtimeLabel($0)))" } ?? ""
            for leaf in simulatorLeaves {
                let path = device + "/data/" + leaf.place
                // No link anywhere on the way: `realpath` of the folder is the same place under the same device.
                guard Paths.real(path) == realRoot + "/" + (device as NSString).lastPathComponent + "/data/" + leaf.place,
                    let inside = Dir.read(path), !inside.isEmpty
                else { continue }
                out.append(
                    Scanner.Candidate(
                        path: path, rule: rule, fromEach: false, verdict: Verdict(label: "\(name)\(runtime): \(leaf.what)")))
            }
        }
        return out
    }

    /// Only a plain "shut down" (1) counts: a missing or other state is not one we know.
    static func isShutDown(_ device: [String: Any]) -> Bool {
        guard (device["state"] as? Int) == 1 else { return false }
        guard let deleted = device["isDeleted"] else { return true }
        return (deleted as? Bool) == false
    }
}
