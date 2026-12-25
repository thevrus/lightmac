// Stream K: keep it clean. The menu bar helper's brain: when to rescan in the background, when to nudge,
// leftovers of apps dragged to the Trash, and the one-time "Keep an eye on your Mac?" question.
// It never cleans: every path out of here opens the main window, where the user presses the button.
import CleanKit
import Foundation
import Observation

@MainActor @Observable
final class HelperSettings {
    private let defaults: UserDefaults

    var menuBarShown: Bool { didSet { defaults.set(menuBarShown, forKey: "menuBarShown") } }
    /// "N GB can go safely", at most weekly, only above `weeklyThreshold`.
    var weeklyNudge: Bool { didSet { defaults.set(weeklyNudge, forKey: "nudge.weekly") } }
    var weeklyThreshold: UInt64 { didSet { defaults.set(Int64(weeklyThreshold), forKey: "nudge.weeklyThreshold") } }
    /// Free space below 10% or 20 GB, once until the disk has recovered.
    var lowDiskNudge: Bool { didSet { defaults.set(lowDiskNudge, forKey: "nudge.lowDisk") } }
    /// Nil (the default) is off: the Trash is the user's backup.
    var trashThreshold: UInt64? { didSet { defaults.set(trashThreshold.map { Int64($0) }, forKey: "nudge.trashThreshold") } }
    /// A quiet row in the menu when an app lands in the Trash: "Remove its leftovers too?". No banner, no sound.
    var offerLeftovers: Bool { didSet { defaults.set(offerLeftovers, forKey: "offerLeftovers") } }
    var leftoversBanner: Bool { didSet { defaults.set(leftoversBanner, forKey: "nudge.leftovers") } }
    /// ⌥⌘L from any app opens LightMac's command bar (`GlobalKey`). Off until turned on.
    var globalKey: Bool { didSet { defaults.set(globalKey, forKey: "globalKey") } }
    /// "Keep an eye on your Mac?" was answered (either way). Never asked again.
    var loginAsked: Bool { didSet { defaults.set(loginAsked, forKey: "loginAsked") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            // Every notification is off until the user turns it on in Settings (owner decision, 2026-12-09).
            "menuBarShown": true, "nudge.weekly": false, "nudge.weeklyThreshold": Int64(2_000_000_000), "nudge.lowDisk": false,
            "nudge.leftovers": false, "offerLeftovers": true,
        ])
        menuBarShown = defaults.bool(forKey: "menuBarShown")
        weeklyNudge = defaults.bool(forKey: "nudge.weekly")
        weeklyThreshold = UInt64(max(0, defaults.object(forKey: "nudge.weeklyThreshold") as? Int64 ?? 2_000_000_000))
        lowDiskNudge = defaults.bool(forKey: "nudge.lowDisk")
        trashThreshold = (defaults.object(forKey: "nudge.trashThreshold") as? Int64).map { UInt64(max(0, $0)) }
        offerLeftovers = defaults.bool(forKey: "offerLeftovers")
        leftoversBanner = defaults.bool(forKey: "nudge.leftovers")
        loginAsked = defaults.bool(forKey: "loginAsked")
        globalKey = defaults.bool(forKey: "globalKey")
    }

    func isOn(_ nudge: Nudge) -> Bool {
        switch nudge {
        case .weekly: weeklyNudge
        case .lowDisk: lowDiskNudge
        case .trash: trashThreshold != nil
        case .leftovers: leftoversBanner
        }
    }

    func turnOff(_ nudge: Nudge) {
        switch nudge {
        case .weekly: weeklyNudge = false
        case .lowDisk: lowDiskNudge = false
        case .trash: trashThreshold = nil
        case .leftovers: leftoversBanner = false
        }
    }

    // Bookkeeping, not settings: when things last happened.
    func date(_ key: String) -> Date? { defaults.object(forKey: "helper." + key) as? Date }
    func setDate(_ key: String, _ value: Date?) { defaults.set(value, forKey: "helper." + key) }
    func int(_ key: String) -> Int { defaults.integer(forKey: "helper." + key) }
    func setInt(_ key: String, _ value: Int) { defaults.set(value, forKey: "helper." + key) }
}

enum Nudge: String, CaseIterable, Sendable {
    case weekly, lowDisk, trash, leftovers

    var plural: String {
        switch self {
        case .weekly: "weekly reminders"
        case .lowDisk: "low disk warnings"
        case .trash: "Trash size reminders"
        case .leftovers: "leftover offers"
        }
    }
}

/// One notification. `path` is the trashed app for a leftovers offer.
struct NudgeNote: Sendable, Equatable {
    var nudge: Nudge
    var title: String
    var body: String
    var path: String?
    /// The "turned off" note: clicking it changes nothing and it is never counted as ignored.
    var isFinal = false
}

struct PowerState: Sendable, Equatable {
    var onAdapter: Bool
    /// Nil on a Mac without a battery.
    var batteryPercent: Int?
    var lowPowerMode = false

    /// Background work only on the adapter or above half a battery, and never in Low Power Mode.
    var allowsBackgroundWork: Bool { !lowPowerMode && (onAdapter || (batteryPercent ?? 100) > 50) }
}

struct DiskSpace: Sendable, Equatable {
    var free: UInt64
    var total: UInt64
    /// Below 10% or 20 GB.
    var isLow: Bool { free < 20_000_000_000 || (total > 0 && free * 10 < total) }
    /// Clearly above that line again: 25 GB and 12%. Between the two nothing changes, so a disk that hovers at the
    /// line is one episode, not many.
    var hasRecovered: Bool { free >= 25_000_000_000 && Double(free) >= Double(total) * 0.12 }
}

protocol Notifier: Sendable {
    /// Asks macOS once; later calls return the stored answer.
    func requestPermission() async -> Bool
    func post(_ note: NudgeNote) async
}

protocol LoginItem: Sendable {
    var isEnabled: Bool { get }
    func setEnabled(_ on: Bool) throws
}

struct HelperEnvironment: Sendable {
    var now: @Sendable () -> Date
    var power: @Sendable () -> PowerState
    var disk: @Sendable () -> DiskSpace?
    /// The user's own items in the Trash (what clmfm moved there is left out). Nil when macOS will not let
    /// us read the Trash. Measuring walks the Trash: called off the main actor, at most daily.
    var trashBytes: @Sendable () -> UInt64?
    /// A low-priority incremental rescan. Nil when only a full walk could answer: nothing was read.
    var backgroundScan: @Sendable () async -> Report?
    var notifier: any Notifier
    var loginItem: any LoginItem
    /// The trashed bundle's app is still installed somewhere else (same bundle ID, outside the Trash):
    /// its data belongs to that copy, so no leftovers are offered.
    var otherCopyInstalled: @Sendable (_ trashedPath: String) -> Bool = { _ in false }
    /// clmfm moved this path to the Trash itself (an uninstall): its leftovers were already handled.
    var movedByClmfm: @Sendable (_ trashedPath: String) -> Bool = { _ in false }
    /// A short wait before a trashed app is offered: an updater trashes the old bundle a moment before
    /// the new one is in place.
    var settle: @Sendable () async -> Void = {}
    var exists: @Sendable (_ path: String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
}

@MainActor @Observable
final class KeepCleanModel {
    static let refreshEvery: TimeInterval = 6 * 3600
    static let fullWalkEvery: TimeInterval = 24 * 3600
    static let weekly: TimeInterval = 7 * 86400
    /// A number found longer ago than this is not said in a notification.
    static let numberIsFreshFor: TimeInterval = 86400

    private(set) var reclaimable: UInt64?
    private(set) var reportDate: Date?
    private(set) var disk: DiskSpace?
    /// Apps that landed in the Trash while we watched, newest first. Each is an offer, never an action.
    private(set) var trashedApps: [String] = []
    private(set) var refreshing = false
    /// Show "Keep an eye on your Mac?": after the first successful clean, until answered.
    private(set) var askingLogin = false
    var loginFailure: String?

    let settings: HelperSettings
    let env: HelperEnvironment
    /// True while the main window scans or cleans: no background scan then.
    var isBusy: @MainActor () -> Bool = { false }
    var xcodeIsOpen: @MainActor () -> Bool = { false }
    private var oldFolders: Set<String> = []
    private var running: Task<Void, Never>?
    /// Bumped by every clean and undo: a background report that started before one is stale.
    private var generation = 0

    init(settings: HelperSettings, env: HelperEnvironment) {
        self.settings = settings
        self.env = env
        if settings.date("firstRun") == nil { settings.setDate("firstRun", env.now()) }
    }

    // MARK: Reports

    func adopt(_ report: Report) {
        reclaimable = DeepClean.oneClickBytes(report.items, xcodeIsOpen: xcodeIsOpen(), oldFolders: oldFolders)
        reportDate = Date(timeIntervalSince1970: TimeInterval(report.scannedAt))
        settings.setDate("lastRefresh", env.now())
    }

    /// The window's scan ended: the menu shows the very number Clean shows.
    /// `oldFolders`: the old projects' dependency folders in it, for the next background scan, which plans nothing.
    func found(_ bytes: UInt64, oldFolders: Set<String>) {
        reclaimable = bytes
        self.oldFolders = oldFolders
    }

    func readDisk() async {
        let read = env.disk
        disk = await Background.run(qos: .utility) { read() }
    }

    /// When the menu opens: offers whose bundle has left the Trash (put back, or the Trash emptied) go.
    func pruneTrashed() async {
        let exists = env.exists, offers = trashedApps
        let gone = await Background.run(qos: .utility) { offers.filter { !exists($0) } }
        trashedApps.removeAll { gone.contains($0) }
    }

    /// A clean moved `bytes`: the menu number drops at once, without waiting for a rescan.
    func cleaned(_ bytes: UInt64) {
        generation += 1
        reclaimable = reclaimable.map { $0 > bytes ? $0 - bytes : 0 }
    }

    func undone(_ bytes: UInt64) {
        generation += 1
        reclaimable = reclaimable.map { $0 + bytes }
    }

    // MARK: Background refresh

    /// At most every 6 hours, only on the adapter or above half a battery, never in Low Power Mode,
    /// and not for a day after the engine walked everything.
    func canRefresh() -> Bool {
        if let until = settings.date("backoffUntil"), env.now() < until { return false }
        if let last = settings.date("lastRefresh"), env.now().timeIntervalSince(last) < Self.refreshEvery { return false }
        return env.power().allowsBackgroundWork
    }

    func tick() async {
        await readDisk()
        if canRefresh(), !isBusy() { await refresh() }
        await evaluateNudges()
    }

    func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        let task = Task { await runRefresh() }
        running = task
        await task.value
        running = nil
        refreshing = false
    }

    /// Waits for a background scan to end. The window's Scan and Clean wait here, so two scans
    /// never write the index at once.
    func idle() async { await running?.value }

    private func runRefresh() async {
        let started = generation
        // Incremental or nothing: a full walk is the window's scan, with the user there. Until that
        // runs, asking again soon gives the same answer, so wait a day.
        guard let report = await env.backgroundScan() else {
            settings.setDate("backoffUntil", env.now().addingTimeInterval(Self.fullWalkEvery))
            return
        }
        // A clean or undo since the start: this report counts what has moved since. Keep the newer number.
        guard generation == started else { return }
        adopt(report)
    }

    // MARK: Nudges

    func evaluateNudges() async {
        let now = env.now()
        await readDisk()
        if settings.weeklyNudge, let bytes = reclaimable, bytes >= settings.weeklyThreshold,
            now.timeIntervalSince(settings.date("posted.weekly") ?? settings.date("firstRun") ?? now) >= Self.weekly
        {
            await post(
                NudgeNote(nudge: .weekly, title: "\(bytes.bytesText) can go safely", body: "Open LightMac to review and clean."))
        }
        await warnOfLowDisk(now: now)
        // Measuring the Trash reads all of it: at most daily, off the main actor.
        if let limit = settings.trashThreshold, isDue(.trash, every: Self.weekly, now: now),
            now.timeIntervalSince(settings.date("trashChecked") ?? .distantPast) >= 86400
        {
            settings.setDate("trashChecked", now)
            let measure = env.trashBytes
            guard let bytes = await Background.run(qos: .utility, { measure() }), bytes > limit else { return }
            await post(
                NudgeNote(
                    nudge: .trash, title: "The Trash holds \(bytes.bytesText)",
                    body: "Empty it in Finder when you no longer need what is in it."
                ))
        }
    }

    /// Once per episode, and an episode outlives a relaunch. The recovery is noted with the warning off too.
    private func warnOfLowDisk(now: Date) async {
        guard let disk else { return }
        if disk.hasRecovered { settings.setInt(Self.lowDiskTold, 0) }
        guard settings.lowDiskNudge, disk.isLow, !warningOfLowDisk, settings.int(Self.lowDiskTold) == 0 else { return }
        // In memory while macOS asks the user, so a second check stays silent. Saved only once the warning was shown:
        // quitting before that leaves it owed.
        warningOfLowDisk = true
        defer { warningOfLowDisk = false }
        let left = disk.free.bytesText
        let body =
            freshReclaimable(now: now).map { L10n.t("%1$@ left. %2$@ can go safely.", left, $0.bytesText) }
            ?? L10n.t("%@ left. Open LightMac to free some space.", left)
        let told = await post(NudgeNote(nudge: .lowDisk, title: L10n.t("Your Mac is almost full"), body: body))
        if told { settings.setInt(Self.lowDiskTold, 1) }
    }

    private static let lowDiskTold = "lowDiskTold"
    private var warningOfLowDisk = false

    /// What Clean would free, or nil when that is unknown, nothing, or from a scan too old to repeat.
    private func freshReclaimable(now: Date) -> UInt64? {
        guard let reclaimable, reclaimable > 0, let reportDate,
            (0..<Self.numberIsFreshFor).contains(now.timeIntervalSince(reportDate))
        else { return nil }
        return reclaimable
    }

    private func isDue(_ nudge: Nudge, every: TimeInterval, now: Date) -> Bool {
        guard let last = settings.date("posted." + nudge.rawValue) else { return true }
        return now.timeIntervalSince(last) >= every
    }

    /// Posts a nudge, or, when the last two of its kind went unopened, turns that kind off and says so once.
    /// A leftovers offer belongs to one app, not a schedule: it is never counted as ignored.
    /// False when nothing was shown: the kind is off, or macOS does not allow it.
    @discardableResult
    func post(_ note: NudgeNote) async -> Bool {
        let kind = note.nudge.rawValue
        guard settings.isOn(note.nudge) else { return false }
        settings.setDate("posted." + kind, env.now())
        // Nothing reaches the user without permission: then nothing can be ignored either.
        guard await env.notifier.requestPermission() else { return false }
        guard note.nudge != .leftovers else {
            await env.notifier.post(note)
            return true
        }
        // The previous one of this kind was shown and never opened.
        if settings.int("pending." + kind) == 1 { settings.setInt("ignored." + kind, settings.int("ignored." + kind) + 1) }
        if settings.int("ignored." + kind) >= 2 {
            settings.turnOff(note.nudge)
            settings.setInt("ignored." + kind, 0)
            settings.setInt("pending." + kind, 0)
            await env.notifier.post(
                NudgeNote(
                    nudge: note.nudge, title: "No more \(note.nudge.plural)",
                    body: "You ignored the last two, so they are off. Turn them back on in Settings.", isFinal: true))
            return true
        }
        settings.setInt("pending." + kind, 1)
        await env.notifier.post(note)
        return true
    }

    /// The user turned a notification on in Settings: the one moment macOS is asked for permission.
    func notificationsWanted() async { _ = await env.notifier.requestPermission() }

    /// The user clicked a nudge: it was not ignored.
    func opened(_ nudge: Nudge) {
        settings.setInt("pending." + nudge.rawValue, 0)
        settings.setInt("ignored." + nudge.rawValue, 0)
    }

    // MARK: Apps dragged to the Trash

    /// Called by the Trash watcher with bundles that just appeared in the Trash.
    func appsTrashed(_ paths: [String]) async {
        guard settings.offerLeftovers else { return }
        let env = env
        // The journal and LaunchServices are read off the main actor.
        let held: @Sendable (String) -> Bool = { env.movedByClmfm($0) || env.otherCopyInstalled($0) }
        var fresh: [String] = []
        for path in paths where !trashedApps.contains(path) {
            if !(await Background.run(qos: .utility) { held(path) }) { fresh.append(path) }
        }
        guard !fresh.isEmpty else { return }
        // An updater trashes the old bundle just before the new one lands: look again a moment later.
        await env.settle()
        for path in fresh where !trashedApps.contains(path) {
            if await Background.run(qos: .utility, { env.otherCopyInstalled(path) }) { continue }
            trashedApps.insert(path, at: 0)
            let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            await post(
                NudgeNote(
                    nudge: .leftovers, title: "\(name) is in the Trash",
                    body: "Move its leftovers to the Trash too?",
                    path: path))
        }
    }

    func dismissTrashed(_ path: String) { trashedApps.removeAll { $0 == path } }

    // MARK: Launch at login

    /// After the first successful clean, ask once. Shown counts as asked: quitting without an answer
    /// does not bring the question back.
    func cleanSucceeded() {
        guard !settings.loginAsked else { return }
        settings.loginAsked = true
        if !env.loginItem.isEnabled { askingLogin = true }
    }

    /// Yes: open at login and show the menu bar item. No: never asked again.
    func answerLogin(_ yes: Bool) {
        askingLogin = false
        settings.loginAsked = true
        guard yes else { return }
        settings.menuBarShown = true
        setLogin(true)
    }

    var opensAtLogin: Bool { env.loginItem.isEnabled }

    func setLogin(_ on: Bool) {
        loginFailure = nil
        do { try env.loginItem.setEnabled(on) } catch { loginFailure = "macOS did not allow it: \(error.localizedDescription)" }
    }
}
