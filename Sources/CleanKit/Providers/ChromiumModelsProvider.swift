import Darwin
import Foundation

extension Providers {
    /// Chromium's on-device AI model in a browser that is not Google Chrome. A `Local State` file beside it marks
    /// the browser's user data folder.
    static func chromiumModels(_ rule: Rule, home: String, isolated: Bool) -> [Scanner.Candidate] {
        let support = home + "/Library/Application Support/"
        guard let realHome = Paths.real(home), let volume = device(realHome) else { return [] }
        lazy var apps = AppIndex(AppIndex.scan(home: home, isolated: isolated))
        // Google Chrome (stable, Beta, Canary) has its own rule.
        func isChrome(_ path: String, under root: String) -> Bool {
            path.hasPrefix(root) && path.dropFirst(root.count).lowercased().hasPrefix("google/chrome")
        }
        var seen = Set<String>()
        var out: [Scanner.Candidate] = []
        for raw in rule.paramList("paths") {
            let pattern = raw.hasPrefix("~/") ? home + raw.dropFirst() : raw
            if isolated && !pattern.hasPrefix(home + "/") { continue }
            for path in Paths.glob(pattern) where Paths.isDir(path) && path.hasPrefix(support) {
                let data = (path as NSString).deletingLastPathComponent
                // A link may lead anywhere: both folders must really be in the home, on its volume.
                guard let realData = Paths.real(data), let real = Paths.real(path),
                    [realData, real].allSatisfy({ $0.hasPrefix(realHome + "/") && device($0) == volume }),
                    !isChrome(path, under: support), !isChrome(real, under: realHome + "/Library/Application Support/")
                else { continue }
                var st = stat()
                guard lstat(data + "/Local State", &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, seen.insert(real).inserted
                else { continue }
                // "Arc/User Data", "BraveSoftware/Brave-Browser", "com.operasoftware.Opera".
                let folders = data.dropFirst(support.count).split(separator: "/").map(String.init).filter { $0 != "User Data" }
                let owner = folders.last.flatMap { apps.owner(of: $0, vendor: false) }
                // A bundle ID names its app last; a plain folder is the name.
                let parts = folders.last?.split(separator: ".").map(String.init) ?? []
                let plain = (parts.count >= 3 ? parts.last : folders.last)?.replacingOccurrences(of: "-", with: " ")
                let app = owner?.name ?? plain ?? "The browser"
                // The process is named like the app's executable, or like the folder.
                var names = folders.flatMap { [$0, $0.replacingOccurrences(of: "-", with: " ")] }
                names += [plain, owner?.name, owner.flatMap(executable)].compactMap { $0 }
                var owned = rule
                owned.running_apps = names
                var verdict = Verdict(label: "\(app) on-device AI model")
                // `Local State` is rewritten each time the browser runs, so a model in daily use is never old.
                verdict.usedAt = Int64(st.st_mtimespec.tv_sec)
                verdict.reasons = ["age counts from the last time \(app) ran, if that is later"]
                // And whatever its name, an open Chromium profile holds a lock.
                if profileIsOpen(data) {
                    verdict.floor = .hot
                    verdict.reasons = ["\(app) has this profile open"]
                }
                out.append(Scanner.Candidate(path: path, rule: owned, fromEach: false, verdict: verdict))
            }
        }
        return out
    }

    static func device(_ path: String) -> dev_t? {
        var st = stat()
        return stat(path, &st) == 0 ? st.st_dev : nil
    }

    static func executable(_ app: InstalledApp) -> String? {
        let plist = NSDictionary(contentsOfFile: app.path + "/Contents/Info.plist")
        return plist?["CFBundleExecutable"] as? String
    }

    /// `SingletonLock` is a link to "host-pid". One left by a crash names a process that is gone.
    static func profileIsOpen(_ data: String) -> Bool {
        let lock = data + "/SingletonLock"
        guard Paths.exists(lock) else { return false }
        guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: lock),
            let pid = target.split(separator: "-").last.flatMap({ pid_t($0) }), pid > 0
        else { return true }
        // Asked, never signalled: a live process answers `proc_pidinfo`, a dead pid does not.
        // Any failure other than ESRCH (no such process) fails closed, as still open.
        var info = proc_taskinfo()
        let n = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, Int32(MemoryLayout<proc_taskinfo>.size))
        return n > 0 || errno != ESRCH
    }
}
