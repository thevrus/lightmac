import CleanExec
import CleanKit
import Foundation
import Observation

/// The promise a Trash move makes, said the same way on every screen.
enum TrashWords {
    /// "Undo puts every item back as long as the Trash holds every item." `what` is what comes back: "them", "it", "every item".
    static func undoPromise(_ what: String) -> String {
        "Undo puts \(what) back as long as the Trash holds \(what)."
    }
}

@MainActor @Observable
final class AppSettings {
    private let defaults: UserDefaults
    static let emptyTrashKey = "emptyTrashWhenCleaning"

    /// Said beside every Clean button, so it stays true when the Trash is emptied too.
    var trashNote: String {
        emptyTrashWhenCleaning ? L10n.t("The Trash is emptied after it, so there is no Undo.") : L10n.t("Goes to the Trash.")
    }

    /// "Empty Trash when cleaning". Off by default: some people keep the Trash as a backup, and emptying it ends Undo.
    var emptyTrashWhenCleaning: Bool {
        didSet { defaults.set(emptyTrashWhenCleaning, forKey: Self.emptyTrashKey) }
    }

    static let expireMovedKey = "expireMoved"
    static let expiringKey = "expiringRemovals"

    /// What Clean moved leaves the Trash after a week (docs/v1.md, decided 2026-12-09). Only Clean's: its page shows the
    /// day. What was picked by hand, uninstalled or in the Trash already stays until someone empties it.
    var expireMoved: Bool {
        didSet {
            defaults.set(expireMoved, forKey: Self.expireMovedKey)
            // Off keeps what is there for good: turned on again, only new cleans count.
            if !expireMoved { expiring = [] }
        }
    }
    /// The removals whose page showed the day.
    private(set) var expiring: Set<String> {
        didSet { defaults.set(expiring.sorted(), forKey: Self.expiringKey) }
    }

    /// A clean ended and its page is about to say when it leaves the Trash.
    func willExpire(_ record: RemovalRecord) {
        if expireMoved, !record.moved.isEmpty { expiring.insert(record.id) }
    }
    /// Those were looked at. What was kept stays in the Trash until someone empties it.
    func expired(_ ids: Set<String>) { expiring.subtract(ids) }

    /// The day a removal leaves the Trash by itself, or nil when it stays until someone empties it.
    func leavesTrash(_ record: RemovalRecord) -> Date? {
        expiring.contains(record.id) ? Self.expiryDay(record.date) : nil
    }
    nonisolated static func expiryDay(_ moved: Date) -> Date { moved.addingTimeInterval(Double(TrashPolicy.recentDays) * 86_400) }

    static let mascotKey = "mascotKind"

    /// Which buddy every hero shows. The circle until the person swaps it on a hero.
    var mascotKind: MascotKind {
        didSet { defaults.set(mascotKind.rawValue, forKey: Self.mascotKey) }
    }

    /// Change Mascot walks the cycle and saves it, so every page swaps at once.
    func cycleMascot() { mascotKind = mascotKind.next }

    static let appearanceKey = "appearance"

    /// Light, dark, or whatever the Mac is set to.
    var appearance: Appearance {
        didSet { defaults.set(appearance.rawValue, forKey: Self.appearanceKey) }
    }

    static let appIconKey = "appIcon"

    /// The app's icon in the Dock while it runs.
    var appIcon: AppIconChoice {
        didSet { defaults.set(appIcon.rawValue, forKey: Self.appIconKey) }
    }

    static let windowColorKey = "windowColor"

    /// The colour over the window's glass.
    var windowColor: WindowColor {
        didSet { defaults.set(windowColor.rawValue, forKey: Self.windowColorKey) }
    }

    static let welcomedKey = "welcomed"
    static let welcomeStepKey = "welcomeStep"

    /// The first run's screens were finished, or this person used LightMac before there were any.
    var welcomed: Bool {
        didSet { defaults.set(welcomed, forKey: Self.welcomedKey) }
    }
    /// Which of them is on screen, as macOS reopens LightMac after Full Disk Access is turned on.
    var welcomeStep: Int {
        didSet { defaults.set(welcomeStep, forKey: Self.welcomeStepKey) }
    }

    static let firstRunKey = "firstRunDecided"

    /// The new-Mac question was settled: the user installed, skipped, or this Mac was never new to us.
    var firstRunDecided: Bool {
        didSet { defaults.set(firstRunDecided, forKey: Self.firstRunKey) }
    }

    static let activityModeKey = "activityMode"

    /// Activity's Basic or Detailed view. Basic until the person picks Detailed, then whatever they last picked.
    var activityMode: ActivityMode {
        didSet { defaults.set(activityMode.rawValue, forKey: Self.activityModeKey) }
    }

    static let duplicatesAskedKey = "duplicatesAsked"

    /// The user read why Duplicates reads Downloads, Desktop and Documents, and said go. Asked once.
    var duplicatesAsked: Bool {
        didSet { defaults.set(duplicatesAsked, forKey: Self.duplicatesAskedKey) }
    }

    static let duplicateFoldersKey = "duplicateFolders"

    var duplicateFolders: [String] {
        didSet { defaults.set(duplicateFolders, forKey: Self.duplicateFoldersKey) }
    }

    static let developerModeKey = "showDeveloperTools"

    /// Whether the developer screens show: when this Mac has developer tools, always, or never. Clean's number is the
    /// same either way.
    var developerMode: DeveloperMode {
        didSet { defaults.set(developerMode.rawValue, forKey: Self.developerModeKey) }
    }

    /// "Share anonymous usage". Off until the person turns it on; `Analytics` reads the same key on every event.
    var shareUsage: Bool {
        didSet { defaults.set(shareUsage, forKey: Analytics.enabledKey) }
    }

    /// The soft sound when a headline action finishes (`SuccessSound.swift`). On until the person turns
    /// it off; `SuccessSounds` reads the same key on every cue.
    var successSounds: Bool {
        didSet { defaults.set(successSounds, forKey: SuccessSounds.enabledKey) }
    }

    /// Which sound that is. `SuccessSounds` reads the same key on every cue.
    var finishSound: FinishSound {
        didSet { defaults.set(finishSound.rawValue, forKey: FinishSound.key) }
    }

    static let unusedAppsKey = "unusedAppsDays"

    /// "Apps count as unused after". Three months until the person picks another span: the 90 days the unused-apps
    /// tile and Ask already counted by.
    var unusedAppsAfter: UnusedAfter {
        didSet { defaults.set(unusedAppsAfter.rawValue, forKey: Self.unusedAppsKey) }
    }

    /// The span above in days, for the readers that count unused apps.
    var unusedAppsDays: Int { unusedAppsAfter.rawValue }

    static let aiSessionAgeKey = "aiSessionAge"

    /// "AI sessions count as old after": the age the AI chats lists start from. 90 days until the person picks
    /// another. Listing is not offering: nothing is ticked until the person ticks it.
    var aiSessionAge: ChatAge {
        didSet { defaults.set(aiSessionAge.rawValue, forKey: Self.aiSessionAgeKey) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        shareUsage = Analytics.isOn(defaults)
        successSounds = SuccessSounds.isOn(defaults)
        finishSound = FinishSound.chosen(defaults)
        developerMode = defaults.string(forKey: Self.developerModeKey).flatMap(DeveloperMode.init) ?? .automatic
        duplicatesAsked = defaults.bool(forKey: Self.duplicatesAskedKey)
        duplicateFolders = defaults.stringArray(forKey: Self.duplicateFoldersKey) ?? []
        activityMode = defaults.string(forKey: Self.activityModeKey).flatMap(ActivityMode.init) ?? .basic
        firstRunDecided = defaults.bool(forKey: Self.firstRunKey)
        welcomed = defaults.bool(forKey: Self.welcomedKey)
        welcomeStep = defaults.integer(forKey: Self.welcomeStepKey)
        emptyTrashWhenCleaning = defaults.bool(forKey: Self.emptyTrashKey)
        expireMoved = defaults.object(forKey: Self.expireMovedKey) as? Bool ?? true
        expiring = Set(defaults.stringArray(forKey: Self.expiringKey) ?? [])
        appearance = defaults.string(forKey: Self.appearanceKey).flatMap(Appearance.init) ?? .dark
        appIcon = defaults.string(forKey: Self.appIconKey).flatMap(AppIconChoice.init) ?? .original
        windowColor = defaults.string(forKey: Self.windowColorKey).flatMap(WindowColor.init) ?? .none
        mascotKind = defaults.string(forKey: Self.mascotKey).flatMap(MascotKind.init) ?? .circle
        unusedAppsAfter = (defaults.object(forKey: Self.unusedAppsKey) as? Int).flatMap(UnusedAfter.init) ?? .months3
        aiSessionAge = (defaults.object(forKey: Self.aiSessionAgeKey) as? Int).flatMap(ChatAge.init) ?? .days90
    }
}

/// "Apps count as unused after" (Settings > Scanning & Safety), in the spans a person picks between.
enum UnusedAfter: Int, CaseIterable, Sendable {
    case month1 = 30, months3 = 90, months6 = 182, year1 = 365

    var title: String {
        switch self {
        case .month1: L10n.t("1 month")
        case .months3: L10n.t("3 months")
        case .months6: L10n.t("6 months")
        case .year1: L10n.t("1 year")
        }
    }

    /// After "in the last": "month", never "1 month".
    var phrase: String {
        switch self {
        case .month1: "month"
        case .year1: "year"
        case .months3, .months6: title
        }
    }
}

/// Every removal from the remover's journal, cleans and uninstalls alike, each with Undo.
@MainActor @Observable
final class HistoryModel {
    /// One day's removals, newest first.
    struct Day: Identifiable {
        /// The day's first moment.
        var id: Date
        var records: [RemovalRecord]
        var bytes: UInt64 { records.reduce(0) { $0 + $1.bytes } }

        static func of(_ records: [RemovalRecord], _ calendar: Calendar = .current) -> [Day] {
            Dictionary(grouping: records) { calendar.startOfDay(for: $0.date) }
                .map { Day(id: $0.key, records: $0.value.sorted { $0.date > $1.date }) }
                .sorted { $0.id > $1.id }
        }

        /// "Today", "Yesterday", then the date.
        var title: String {
            let words = DateFormatter()
            words.locale = L10n.locale
            words.dateStyle = .medium
            words.timeStyle = .none
            words.doesRelativeDateFormatting = true
            return words.string(from: id)
        }
    }

    var days: [Day] { Day.of(records) }

    /// What one word says of every removal of a day. Nil when they differ: then each row says its own.
    func state(_ day: Day) -> String? {
        if day.records.allSatisfy(\.undone) { return L10n.t("Put back") }
        return day.records.contains { $0.undone || inTrash.contains($0.id) } ? nil : L10n.t("Trash emptied")
    }

    func note(_ day: Day) -> String {
        let undoable = day.records.filter { inTrash.contains($0.id) }.count
        let more = undoable > 0 ? L10n.t("%lld can be undone", undoable) : state(day)
        return [L10n.cleans(day.records.count), more].compactMap { $0 }.joined(separator: " \u{00B7} ")
    }

    /// A day starts open while something in it can be put back, and stays open over what an Undo here just did.
    func startsOpen(_ day: Day) -> Bool { day.records.contains { inTrash.contains($0.id) || results[$0.id] != nil } }

    private(set) var records: [RemovalRecord] = []
    private(set) var results: [String: UndoResult] = [:]
    private(set) var undoing: String?
    /// Removals that still have items in the Trash. The others cannot be undone (the Trash was emptied).
    private(set) var inTrash: Set<String> = []
    private(set) var trashUsage: TrashShare?
    /// How many of LightMac's moves from the last 7 days are in the Trash: Empty Trash ends their Undo, and says so.
    private(set) var trashRecent = 0
    var failure: String?

    private let services: Services
    private let removals: Removals
    init(services: Services, removals: Removals) {
        self.services = services
        self.removals = removals
    }

    /// What Clean moved a week ago leaves the Trash. Never while something moves; what cannot be proven to be ours stays
    /// (`TrashRemover.setAsideExpired`). Asked with the setting off too: a delete that was cut short is finished.
    /// True when something was deleted.
    func expireMoved(_ settings: AppSettings, now: Date = Date()) async -> Bool {
        guard let expiry = services.trash.expiry, removals.leaving.isEmpty else { return false }
        let remover = services.remover
        let old = await Background.run { Set(remover.history().filter { AppSettings.expiryDay($0.date) <= now }.map(\.id)) }
        // Read again after the wait, and marked in the same step: an Undo pressed before this took its removal off the
        // list, and one pressed after it is refused.
        guard !removals.isBusy(), !removals.emptying, removals.leaving.isEmpty else { return false }
        let due = old.intersection(settings.expiring)
        removals.leaving = due
        // Only the check and the rename keep other removals out. The deleting can take minutes and needs no lock.
        let batch = await removals.exclusive(name: "trash") { await Background.run { try? expiry.setAside(due) } }
        var deleted = false
        if let batch {
            settings.expired(due)
            let done = await Background.run(qos: .utility) { try? expiry.delete(batch) }
            deleted = (done?.items ?? 0) > 0
        }
        removals.leaving = []
        if deleted || !due.isEmpty { await refresh() }
        return deleted
    }

    func refresh() async {
        // The journal and the Trash are read off the main actor.
        let remover = services.remover, stillInTrash = services.stillInTrash
        let (list, present) = await Background.run {
            // The welcome's try of Undo is not a removal of the person's once its file is back.
            let list = remover.history().filter { !$0.moved.isEmpty && !($0.undone && WelcomeModel.isTrial($0)) }.sorted {
                $0.date > $1.date
            }
            return (list, Set(list.filter { !$0.undone && stillInTrash($0) }.map(\.id)))
        }
        records = list
        inTrash = present.filter { id in list.first { $0.id == id }.map(removals.mayUndo) ?? false }
        let trash = services.trash
        trashUsage = await Background.run { trash.usage() }
        trashRecent = await Background.run { trash.recent(nil) }
    }

    /// Empties the whole Trash after the user said yes to "Empty the Trash?". Nothing moved before it can be undone after.
    /// The Trash is being emptied, from here or from Clean: Undo and Empty Trash wait.
    var emptying: Bool { removals.emptying }

    @discardableResult
    func emptyTrash(confirmed: Bool) async -> TrashEmptyResult {
        let result = await removals.emptyTrash(services.trash, confirmed: confirmed)
        await refresh()
        return result
    }

    func undo(_ record: RemovalRecord) async {
        guard undoing == nil, !record.undone, inTrash.contains(record.id), !removals.emptying, removals.mayUndo(record) else { return }
        undoing = record.id
        defer { undoing = nil }
        do {
            // Any removal can be an uninstall, whose record may hold a cask's folder in a Homebrew Caskroom.
            results[record.id] = try await removals.undo(record.id, with: services.uninstallRemover, name: "history")
        } catch {
            failure = error.localizedDescription
        }
        await refresh()
    }
}
