// Which app was in front, and when, for Activity's "Not used lately". Idea from Spare (github.com/coreyhaines31/spare,
// MIT License, Copyright (c) 2026 Corey Haines; see NOTICE). Memory only: nothing is saved, sent or polled. macOS tells
// us when the frontmost app changes, and when the Mac sleeps or the person switches user; the log forgets everything
// when LightMac quits.
import AppKit
import CleanKit
import Foundation

@MainActor
final class AppUse {
    /// Why nobody can use the Mac right now. Time away never counts as unused.
    enum Away: Hashable { case asleep, otherSession }

    /// Nil until watching starts: until then no app counts as unused.
    private(set) var log: AppUseLog?
    private let now: () -> Date
    private let center: NotificationCenter
    private let frontmost: @MainActor () -> String?
    private let activatedPath: @MainActor (Notification) -> String?
    private var observers: [NSObjectProtocol] = []
    /// Reasons the Mac is away now, and since when. Both sleeping and another session can overlap.
    private var away: Set<Away> = []
    private var awaySince: Date?

    init(
        now: @escaping () -> Date = Date.init, center: NotificationCenter = NSWorkspace.shared.notificationCenter,
        frontmost: @escaping @MainActor () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleURL?.path },
        activatedPath: @escaping @MainActor (Notification) -> String? = {
            ($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleURL?.path
        }
    ) {
        self.now = now
        self.center = center
        self.frontmost = frontmost
        self.activatedPath = activatedPath
    }

    /// Starts the log, with the app in front now. A second call changes nothing.
    func start(frontmost: String?) {
        guard log == nil else { return }
        log = AppUseLog(watchingSince: now(), frontmost: frontmost)
    }

    /// Starts watching: one notification each time the frontmost app changes, the Mac sleeps or wakes, or the session
    /// switches. Nothing in between.
    func startLive() {
        guard observers.isEmpty else { return }
        start(frontmost: frontmost())
        observe(NSWorkspace.didActivateApplicationNotification) { use, note in
            if let path = use.activatedPath(note) { use.activated(path) }
        }
        observe(NSWorkspace.willSleepNotification) { use, _ in use.left(.asleep) }
        observe(NSWorkspace.didWakeNotification) { use, _ in use.returned(.asleep) }
        observe(NSWorkspace.sessionDidResignActiveNotification) { use, _ in use.left(.otherSession) }
        observe(NSWorkspace.sessionDidBecomeActiveNotification) { use, _ in use.returned(.otherSession) }
    }

    private func observe(_ name: Notification.Name, _ handle: @escaping @MainActor (AppUse, Notification) -> Void) {
        observers.append(
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                nonisolated(unsafe) let note = note
                MainActor.assumeIsolated {
                    if let self { handle(self, note) }
                }
            })
    }

    func activated(_ path: String) { log?.activated(path, at: now()) }

    func left(_ why: Away) {
        if away.isEmpty { awaySince = now() }
        away.insert(why)
    }

    func returned(_ why: Away) {
        guard away.remove(why) != nil, away.isEmpty, let since = awaySince else { return }
        awaySince = nil
        log?.skip(from: since, to: now())
    }

    /// The apps among `open` unused for two hours or more, longest first. Empty until watching starts. While the Mac
    /// is still away, the time so far is skipped too.
    func idle(_ open: [(path: String, launched: Date?)]) -> [(path: String, unused: TimeInterval)] {
        guard var log else { return [] }
        let at = now()
        if let awaySince { log.skip(from: awaySince, to: at) }
        return IdleApps.find(open, log: log, now: at)
    }
}
