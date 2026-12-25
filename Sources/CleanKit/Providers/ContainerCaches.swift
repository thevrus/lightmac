import Darwin
import Foundation

extension Providers {
    // MARK: Caches of sandboxed apps

    /// `~/Library/Containers/<id>/Data/Library/Caches`, one item per app. The tier is the rule's age call
    /// (`warm_days`); this only finds them and holds the ones that may be in use:
    ///
    /// - `hot` when an app whose bundle id is the container's, or is the container's app or one of its
    ///   extensions (`com.foo.app` and `com.foo.app.share`), is running, or when that cannot be told;
    /// - `hot` when a process has a file open inside it;
    /// - `review` when an app installed in an Applications folder (`AppIndex.scan`) is the container's app
    ///   (same id rule as running): the scorecard
    ///   counts anything in an installed app's container as its data (`keep-homeonly`), so only the
    ///   cache of an app that is no longer installed goes by age.
    ///
    /// Apple's own containers and the rule's `exclude` (password managers, VPNs, sync clients) are never
    /// listed. Every folder on the way must be a real folder, never a link.
    static func containerCaches(
        _ rule: Rule, home: String, installed: [String],
        running: () -> Set<String>? = Providers.runningBundleIDs,
        openFiles: () -> [String: String]? = Processes.openFiles
    ) -> [Scanner.Candidate] {
        let root = home + "/Library/Containers"
        guard !Paths.isSymlink(root), let entries = Dir.read(root) else { return [] }
        var found: [(id: String, path: String)] = []
        for e in entries where e.isDir && !e.isSymlink {
            let id = e.name
            guard !id.lowercased().hasPrefix("com.apple."), !Scanner.excluded(id, rule) else { continue }
            var path = root + "/" + id
            var real = true
            for part in ["Data", "Library", "Caches"] {
                path += "/" + part
                var st = stat()
                guard lstat(path, &st) == 0, st.st_mode & S_IFMT == S_IFDIR else {
                    real = false
                    break
                }
            }
            if real { found.append((id, path)) }
        }
        guard !found.isEmpty else { return [] }
        let ids = running()
        let open = openFiles()
        func same(_ id: String, _ other: String) -> Bool {
            let (a, b) = (id.lowercased(), other.lowercased())
            return a == b || a.hasPrefix(b + ".") || b.hasPrefix(a + ".")
        }
        return found.map { id, path in
            var v = Verdict(label: "\(id) (\(rule.name))")
            if let ids {
                if let app = ids.first(where: { same(id, $0) }) {
                    v.floor = .hot
                    v.reasons = ["\(app) is running"]
                }
            } else {
                v.floor = .hot
                v.reasons = ["could not check whether its app is running"]
            }
            if v.floor == nil {
                let inside = (Paths.real(path) ?? path).lowercased() + "/"
                if let open {
                    if let holder = open.first(where: { $0.key.hasPrefix(inside) })?.value {
                        v.floor = .hot
                        v.reasons = ["\(holder) has a file in it open"]
                    }
                } else {
                    v.floor = .hot
                    v.reasons = ["could not check which files are open"]
                }
            }
            if v.floor == nil, let app = installed.first(where: { same(id, $0) }) {
                v.floor = .review
                v.reasons = ["\(app) is installed: its container is yours to decide"]
            }
            return Scanner.Candidate(path: path, rule: rule, fromEach: false, verdict: v)
        }
    }

    /// Bundle ids of the apps with a process running, read from each running app's Info.plist. nil when the
    /// process list cannot be read.
    static func runningBundleIDs() -> Set<String>? {
        guard Processes.allPids() != nil else { return nil }
        return Set(
            LiveMacFacts.runningAppBundles().compactMap { app in
                Plist.dictionary(at: app + "/Contents/Info.plist")?["CFBundleIdentifier"] as? String
            })
    }
}
