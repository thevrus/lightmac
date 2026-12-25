import CleanKit
import Darwin
import Foundation

struct AppBundle: Sendable, Equatable {
    var path: String
    var name: String
    var bundleID: String
    var versions: BundleVersions
    /// Has a Mac App Store receipt (TestFlight apps have one too).
    var fromAppStore: Bool

    var fileName: String { (path as NSString).lastPathComponent }

    static var defaultFolders: [String] { ["/Applications", Paths.home + "/Applications"] }

    /// Apps in `folders` and one level of folders inside them. Symlinked apps live somewhere else
    /// and Apple's own come with macOS, so both are left out.
    static func discover(in folders: [String]) -> [AppBundle] {
        folders.flatMap { bundles(in: $0, depth: 2) }.compactMap(read).filter { !$0.bundleID.lowercased().hasPrefix("com.apple.") }
    }

    private static func bundles(in dir: String, depth: Int) -> [String] {
        guard depth > 0, let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return [] }
        return names.sorted().filter { !$0.hasPrefix(".") }.flatMap { name -> [String] in
            let path = dir + "/" + name
            var st = stat()
            guard lstat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else { return [] }
            return name.lowercased().hasSuffix(".app") ? [path] : bundles(in: path, depth: depth - 1)
        }
    }

    static func read(_ path: String) -> AppBundle? {
        guard let data = FileManager.default.contents(atPath: path + "/Contents/Info.plist"),
            let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return AppBundle(
            path: path, name: ((path as NSString).lastPathComponent as NSString).deletingPathExtension,
            bundleID: info["CFBundleIdentifier"] as? String ?? "",
            versions: BundleVersions(short: info["CFBundleShortVersionString"] as? String, build: info["CFBundleVersion"] as? String),
            fromAppStore: FileManager.default.fileExists(atPath: path + "/Contents/_MASReceipt"))
    }
}

enum RunningApps {
    static func executables() -> Set<String> {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        var out: Set<String> = []
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        for pid in pids.prefix(Int(max(0, n))) where pid > 0 {
            let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
            if length > 0 { out.insert(String(decoding: buffer.prefix(Int(length)), as: UTF8.self)) }
        }
        return out
    }

    /// Only the app's own program counts. Its extensions and login helpers run while the app is
    /// closed, and a person cannot quit those.
    static func isRunning(_ app: String, executables: Set<String> = executables()) -> Bool {
        let folder = Paths.urlResolved(app) + "/Contents/MacOS/"
        return executables.contains { $0.hasPrefix(folder) }
    }
}
