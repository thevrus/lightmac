// Stream K: the real Mac behind `HelperEnvironment`: notifications, launch at login, power, the Trash watcher.
import AppKit
import CleanKit
import CoreServices
import Foundation
import IOKit.ps
import ServiceManagement
import UserNotifications

extension HelperEnvironment {
    static func live(services: Services, notifier: any Notifier) -> HelperEnvironment {
        let trash = services.trash
        return HelperEnvironment(
            now: { Date() },
            power: { Power.read() },
            disk: { Disk.space() },
            trashBytes: { trash.usage().userBytes },
            backgroundScan: services.backgroundScan,
            notifier: notifier,
            loginItem: MainAppLoginItem(),
            otherCopyInstalled: { TrashedApp.otherCopyInstalled($0) },
            movedByClmfm: { [remover = services.remover] path in
                remover.history().contains { $0.moved.contains { $0.trashed == path } }
            },
            settle: { try? await Task.sleep(for: .seconds(5)) })
    }

    /// For `.fakes` (screenshots, tests): nothing posts, nothing registers.
    static func fakes(services: Services) -> HelperEnvironment {
        HelperEnvironment(
            now: { Date() },
            power: { PowerState(onAdapter: true, batteryPercent: nil) },
            disk: { DiskSpace(free: 182_400_000_000, total: 994_700_000_000) },
            trashBytes: { 0 },
            backgroundScan: services.backgroundScan,
            notifier: SilentNotifier(),
            loginItem: MemoryLoginItem(),
            exists: { _ in true })
    }
}

extension Disk {
    static func space() -> DiskSpace? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
            let free = v.volumeAvailableCapacityForImportantUsage, let total = v.volumeTotalCapacity
        else { return nil }
        return DiskSpace(free: UInt64(max(0, free)), total: UInt64(max(0, total)))
    }
}

enum TrashedApp {
    /// The bundle's Info.plist, read from disk each time: `Bundle(path:)` caches, and a different app can
    /// land at the same Trash path later.
    static func info(_ path: String) -> [String: Any]? {
        guard let data = FileManager.default.contents(atPath: path + "/Contents/Info.plist") else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    static func bundleID(_ path: String) -> String? {
        guard let id = info(path)?["CFBundleIdentifier"] as? String, !id.isEmpty else { return nil }
        return id
    }

    /// True when a process runs from inside the bundle. An empty process list means we could not look:
    /// that counts as running (fail closed).
    static func isRunning(_ path: String, processes: [String]) -> Bool {
        guard !processes.isEmpty else { return true }
        let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        return processes.contains { p in p.hasPrefix(path + "/") || p.hasPrefix(real + "/") }
    }

    /// Executable paths of every running process, or nil when the list cannot be trusted: it is empty, or a
    /// process would not give its path. Only a process that has already exited (`ESRCH`, also what a zombie
    /// answers) may be missing: it runs nothing. Stricter than the uninstaller's own list, for this offer only.
    static func runningPaths() -> [String]? {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return nil }
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard n > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        return trustedPaths(pids: pids.prefix(Int(n)).filter { $0 > 0 }) { pid in
            errno = 0
            let len = Int(proc_pidpath(pid, &buf, UInt32(buf.count)))
            guard len > 0 else { return .failure(PidError(code: errno)) }
            return .success(String(decoding: buf.prefix(len).map { UInt8(bitPattern: $0) }, as: UTF8.self))
        }
    }

    struct PidError: Error { var code: Int32 }

    /// The paths of `pids`, or nil as soon as one live process would not give its path.
    static func trustedPaths(pids: [pid_t], resolve: (pid_t) -> Result<String, PidError>) -> [String]? {
        var out: [String] = []
        for pid in pids {
            switch resolve(pid) {
            case .success(let path): out.append(path)
            case .failure(let error) where error.code == ESRCH: continue  // exited since the list was made
            case .failure: return nil
            }
        }
        return out.isEmpty ? nil : out
    }

    /// Bundle ids of running apps, as the system sees them: this also finds a copy running from an ejected
    /// disk image or a translocated path, which no path check would.
    static func runningBundleIDs() -> Set<String> { Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)) }

    /// Why the leftovers of the trashed app at `path` may not go, or nil when they may.
    /// `processes` nil means the process list could not be trusted: refused (fail closed).
    static func refusal(_ path: String, processes: [String]?, runningBundleIDs: Set<String>) -> String? {
        guard path.contains("/.Trash/"), FileManager.default.fileExists(atPath: path) else { return "it is no longer in the Trash" }
        guard let id = bundleID(path) else {
            return "its information file can’t be read, so its leftovers can’t be told apart from other apps'"
        }
        guard let processes, !processes.isEmpty else { return "the list of running apps could not be read" }
        if isRunning(path, processes: processes) || runningBundleIDs.contains(id) { return "it is still open. Quit it first" }
        if otherCopyInstalled(path) { return "another copy is still installed and uses the same data" }
        return nil
    }

    /// Another copy with the same bundle ID is registered outside the Trash and still exists.
    /// An unreadable bundle counts as yes: no offer is the safe answer.
    static func otherCopyInstalled(_ path: String) -> Bool {
        guard let id = bundleID(path) else { return true }
        return NSWorkspace.shared.urlsForApplications(withBundleIdentifier: id).contains { url in
            !url.path.contains("/.Trash/") && url.path != path && FileManager.default.fileExists(atPath: url.path)
        }
    }
}

enum Power {
    static func read() -> PowerState {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return PowerState(onAdapter: true, batteryPercent: nil) }
        let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        let onAdapter = source == kIOPMACPowerKey
        var percent: Int?
        let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] ?? []
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                let now = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0
            else { continue }
            percent = now * 100 / max
        }
        return PowerState(onAdapter: onAdapter, batteryPercent: percent, lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled)
    }
}

/// `SMAppService.mainApp`: the app itself opens at login. Only a real app bundle can register.
struct MainAppLoginItem: LoginItem {
    var isEnabled: Bool { Bundled.isApp && SMAppService.mainApp.status == .enabled }

    func setEnabled(_ on: Bool) throws {
        guard Bundled.isApp else { throw HelperError("LightMac must run from its app bundle to open at login.") }
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}

final class MemoryLoginItem: LoginItem, @unchecked Sendable {
    private let lock = NSLock()
    private var on = false
    var isEnabled: Bool { lock.withLock { on } }
    func setEnabled(_ on: Bool) throws { lock.withLock { self.on = on } }
}

struct SilentNotifier: Notifier {
    func requestPermission() async -> Bool { false }
    func post(_ note: NudgeNote) async {}
}

struct HelperError: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum Bundled {
    /// `swift run` has no bundle: UserNotifications and SMAppService need one (and crash or fail without).
    static var isApp: Bool { Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil }
}

/// Banners through UserNotifications. Clicks come back through `onOpen`, on the main actor.
final class SystemNotifier: NSObject, Notifier, UNUserNotificationCenterDelegate, @unchecked Sendable {
    private let onOpen: @MainActor @Sendable (Nudge, String?) -> Void

    init(onOpen: @escaping @MainActor @Sendable (Nudge, String?) -> Void) {
        self.onOpen = onOpen
        super.init()
        if Bundled.isApp { UNUserNotificationCenter.current().delegate = self }
    }

    func requestPermission() async -> Bool {
        guard Bundled.isApp else { return false }
        let center = UNUserNotificationCenter.current()
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional: return true
        case .denied: return false
        default: return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        }
    }

    func post(_ note: NudgeNote) async {
        guard Bundled.isApp else { return }
        let content = UNMutableNotificationContent()
        content.title = note.title
        content.body = note.body
        content.userInfo = ["nudge": note.nudge.rawValue, "path": note.path ?? "", "final": note.isFinal]
        // One banner per kind (per app for leftovers): a newer one replaces the older.
        let id = "clmfm." + note.nudge.rawValue + (note.path.map { "." + $0 } ?? "")
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions { [.banner, .list] }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
            let nudge = (info["nudge"] as? String).flatMap(Nudge.init(rawValue:)), info["final"] as? Bool != true
        else { return }
        let path = (info["path"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        await onOpen(nudge, path)
    }
}

/// Watches `~/.Trash` with FSEvents while the helper runs and reports app bundles that appear in it.
/// Reads names only. When macOS will not let us list the Trash (no Full Disk Access), it stays quiet.
final class TrashWatcher: @unchecked Sendable {
    private let folder: String
    private let onApps: @Sendable ([String]) -> Void
    private let queue = DispatchQueue(label: "clm.trash-watch", qos: .utility)
    private var stream: FSEventStreamRef?
    private var known: Set<String> = []

    init(folder: String = Paths.home + "/.Trash", onApps: @escaping @Sendable ([String]) -> Void) {
        self.folder = folder
        self.onApps = onApps
    }

    static func apps(in folder: String) -> Set<String>? {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return nil }
        return Set(names.filter { $0.lowercased().hasSuffix(".app") })
    }

    /// False when the Trash cannot be listed (no Full Disk Access) or FSEvents refused: try again later.
    @discardableResult
    func start() -> Bool {
        queue.sync { [self] in
            if stream != nil { return true }
            guard let now = Self.apps(in: folder) else { return false }
            known = now
            var ctx = FSEventStreamContext(
                version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
            let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
                Unmanaged<TrashWatcher>.fromOpaque(info!).takeUnretainedValue().changed()
            }
            guard
                let s = FSEventStreamCreate(
                    nil, callback, &ctx, [folder] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.0,
                    FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone))
            else { return false }
            FSEventStreamSetDispatchQueue(s, queue)
            guard FSEventStreamStart(s) else {
                FSEventStreamInvalidate(s)
                FSEventStreamRelease(s)
                return false
            }
            stream = s
            return true
        }
    }

    func stop() {
        queue.sync {
            guard let s = stream else { return }
            FSEventStreamStop(s)
            FSEventStreamInvalidate(s)
            FSEventStreamRelease(s)
            stream = nil
        }
    }

    private func changed() {
        guard let now = Self.apps(in: folder) else { return }
        let added = now.subtracting(known).sorted()
        known = now
        if !added.isEmpty { onApps(added.map { folder + "/" + $0 }) }
    }

    /// The stream holds an unretained pointer to `self`: it must be gone before `self` is.
    deinit { stop() }

}
