import CleanKit
import Darwin
import Foundation

/// Ends processes that are not apps macOS can ask to quit (a tool run in Terminal, the helpers left from a closed
/// app), only behind Status's Force Quit question. Only the person's own processes, never macOS's core, never LightMac.
enum ProcessEnding {
    /// Why a process is never ended. Nil: it may be.
    enum Refusal: Equatable {
        /// The kernel, launchd, a process run by root or another user, or one of macOS's core parts by name.
        case system
        /// LightMac itself, or anything inside its bundle.
        case lightMac
    }

    /// macOS's core parts, refused by name as well as by owner: ending one logs the person out or blanks the screen.
    static let protectedNames: Set<String> = [
        "loginwindow", "Finder", "Dock", "WindowServer", "SystemUIServer", "launchd", "kernel_task",
    ]

    /// The rule, from what is known about one process. `owner` is its user id; nil when macOS would not say, which
    /// refuses it as well.
    static func refusal(
        pid: Int32, owner: uid_t?, name: String, path: String?, me: uid_t = getuid(),
        ownPid: Int32 = ProcessInfo.processInfo.processIdentifier, ownBundle: String = Bundle.main.bundlePath
    ) -> Refusal? {
        if pid == ownPid || path.map({ $0.hasPrefix(ownBundle + "/") }) == true { return .lightMac }
        guard pid > 1, let owner, owner == me, owner != 0 else { return .system }
        let file = path.map { ($0 as NSString).lastPathComponent } ?? name
        if protectedNames.contains(name) || protectedNames.contains(file) { return .system }
        return nil
    }

    /// The user id a process runs as, read from the kernel; nil when the process is gone.
    static func owner(of pid: Int32) -> uid_t? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ucred.cr_uid
    }

    static func path(of pid: Int32) -> String? {
        guard pid > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else { return nil }
        return String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    static func isAlive(_ pid: Int32) -> Bool { kill(pid, 0) == 0 || errno == EPERM }

    /// Asks each process to end (SIGTERM), waits up to `grace` for it, then forces the ones still running (SIGKILL).
    /// Every process is checked again first, as it is now: the same executable as when the table read it (a number
    /// macOS gave to a new process is left alone) and still allowed by `refusal`. Returns the ones still running.
    static func end(_ targets: [(pid: Int32, path: String?)], grace: Duration = .seconds(2)) async -> [Int32] {
        var sent: [Int32] = []
        var kept: [Int32] = []
        for t in targets {
            let now = path(of: t.pid)
            guard now == t.path,
                refusal(pid: t.pid, owner: owner(of: t.pid), name: now.map { ($0 as NSString).lastPathComponent } ?? "", path: now) == nil
            else {
                if isAlive(t.pid) { kept.append(t.pid) }
                continue
            }
            if kill(t.pid, SIGTERM) == 0 { sent.append(t.pid) } else if isAlive(t.pid) { kept.append(t.pid) }
        }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: grace)
        while sent.contains(where: isAlive), clock.now < deadline { try? await Task.sleep(for: .milliseconds(100)) }
        for pid in sent where isAlive(pid) { kill(pid, SIGKILL) }
        let settle = clock.now.advanced(by: .milliseconds(500))
        while sent.contains(where: isAlive), clock.now < settle { try? await Task.sleep(for: .milliseconds(50)) }
        return kept + sent.filter(isAlive)
    }
}

/// What Force Quit would do for a row of the Status table.
enum ForceQuitPlan: Equatable {
    /// A normal app: macOS force-quits it, as its own Force Quit window would.
    case app(bundle: String)
    /// These processes, each the person's own.
    case processes([Int32])
    /// Never offered; the line says why.
    case refused(String)
}

/// The words of Force Quit's question.
enum ForceQuitWords {
    static func title(_ name: String) -> String { L10n.t("Force Quit %@?", name) }

    static func message(_ plan: ForceQuitPlan) -> String {
        if case .processes(let pids) = plan, pids.count > 1 {
            return L10n.t("%@ end at once, without asking. Anything not saved in them is lost.", L10n.processes(pids.count))
        }
        return L10n.t("It closes at once, without asking. Unsaved work is lost.")
    }

    static var partOfMacOS: String { L10n.t("Part of macOS, so LightMac leaves it alone") }
    static var notYours: String { L10n.t("Runs for macOS or another user, so LightMac leaves it alone") }
    static var isLightMac: String { L10n.t("This is LightMac") }
    static func failed(_ name: String) -> String { L10n.t("%@ is still running. Try Force Quit again in a moment.", name) }
}
