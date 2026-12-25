import CleanKit
import Foundation

// What Clean's Details lists and its review deck hold. Moved out of ReviewView: the view only draws them.

extension CleanModel {
    /// The deck for Needs Your Decision: the old installers first (selected to start, as their list does), then the
    /// rest, largest first, all starting as Keep.
    var deckCards: [DeckCard] {
        oldInstallers.map { DeckCard(item: $0, startsTrash: installerTicked($0)) }
            + shownItems(.review).sorted { $0.bytes > $1.bytes }.map { DeckCard(item: $0) }
    }
}

extension CleanModel {
    /// What the Optional list has ticked, among the items it shows.
    var pickedOptional: [Item] { shownItems(.review).filter(isPicked) }

    /// The question before a hand-picked move, from the Optional list or the deck: it names every path, largest first,
    /// and only its yes moves them, through `moveReviewed`. Nil when nothing named is still listed.
    func reviewQuestion(_ paths: [String]) -> ListedQuestion? {
        let named = Set(paths)
        let rows = reviewItems.filter { named.contains($0.path) }.sorted { $0.bytes > $1.bytes }
        guard !rows.isEmpty else { return nil }
        return ListedQuestion(
            title: L10n.t("Move %@ to the Trash?", itemCount(rows.count)),
            message: L10n.t("Empty the Trash to get the space; until then, Undo puts them back."),
            rows: rows.map { ListedQuestion.Row(path: $0.path, note: $0.name, size: $0.bytes.bytesText) },
            button: L10n.t("Move to Trash")
        ) { [weak self] in Task { await self?.moveReviewed(rows.map(\.path)) } }
    }
}

extension CleanModel {
    /// What a Details list shows as groups: the old macOS installers have their own section above.
    func shownItems(_ filter: DetailsFilter) -> [Item] {
        let all = items(filter)
        return filter == .review ? all.filter { $0.rule != Self.installerRule } : all
    }

    func items(_ filter: DetailsFilter) -> [Item] {
        guard let report, let plan else { return [] }
        switch filter {
        case .clean:
            // After a clean this list has gone; what stayed is still worth reading.
            switch phase {
            case .found, .cleaning: return plan.items
            default: return []
            }
        case .review: return reviewItems
        case .kept:
            // The plan folds an item into the folder that takes it along: that one is not kept.
            // A recently used row lists all of it in Ready to clean, ticked or not.
            let planned = Set(plan.items.map(\.path)), offered = Set(recent.map(\.path))
            return cleanSees.filter {
                $0.tier != .review && !planned.contains($0.path) && !($0.oneClick && Paths.isIn(planned, $0.path))
                    && !Paths.isIn(takenByDeepClean, $0.path) && !Paths.isIn(offered, $0.path)
            }
        }
    }

    /// The largest parts of a list, by `name`, with sizes: "Xcode caches 2.1 GB · Gradle 800 MB". Nil when empty.
    nonisolated static func largest(_ items: [Item], _ count: Int = 3, by name: (Item) -> String) -> String? {
        var sums: [String: UInt64] = [:]
        for item in items where item.bytes > 0 { sums[name(item), default: 0] += item.bytes }
        let top = sums.sorted { $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key) }.prefix(count)
        return top.isEmpty ? nil : top.map { "\($0.key) \($0.value.bytesText)" }.joined(separator: " · ")
    }

    nonisolated static func kind(_ item: Item) -> String { item.group.isEmpty ? item.name : item.group }
}

/// Left alone in plain words: why an item stays, and what a person can do about it, if anything. Each sentence promises
/// only what the scan's own rules do. The engine's words (tiers, refusals, process names) never reach the screen here.
/// `apps`: the apps running now, by process name, with the name the Mac shows (`QuitHint.regularApps`).
enum KeptWords {
    static func why(_ item: Item, apps: [String: String]) -> String {
        if item.tier >= .review { return L10n.t("This may hold files or settings you need. Clean never removes it.") }
        if item.isProjectDependency {
            return L10n.t(
                "Part of one of your projects. Clean takes it only when the project has not changed for %lld days.", OldProjects.days)
        }
        switch item.projectHold {
        case .open: return L10n.t("Part of a project that was open at the last scan. The next scan checks it again.")
        case .uncommitted: return L10n.t("Part of a project you worked on in the last week, so it stays for now.")
        case .worktree: return L10n.t("Part of a project an AI assistant may still be using, so it stays for now.")
        case .unchecked:
            return L10n.t("LightMac could not check whether this project is open, so it stays. The next scan checks it again.")
        case .unsure: return L10n.t("Part of this may still be in use, so it stays for now.")
        case nil: break
        }
        switch item.tier {
        case .hot: return inUse(item, apps: apps)
        case .warm: return L10n.t("Used recently. Clean offers it after it goes unused for a while.")
        case .junk, .cold, .idle, .review, .protected:
            return L10n.t("LightMac could not be sure this is safe to move, so it stays. The next scan checks it again.")
        }
    }

    private static func inUse(_ item: Item, apps: [String: String]) -> String {
        if let app = quit(item, apps: apps) { return L10n.t("In use by %@. Quit it and scan again to clean this.", app) }
        if let app = holder(item, apps: apps) { return L10n.t("In use by %@. The next scan checks it again.", app) }
        if item.reasons.contains(where: { $0.contains("could not") }) {
            return L10n.t("LightMac could not check whether this is in use, so it stays. The next scan checks it again.")
        }
        // `Scanner.classify` calls what changed in the last hour in use, with these words.
        if item.reasons.contains(where: { $0.contains("last changed") && $0.hasSuffix(" min ago") }) {
            return L10n.t("Changed shortly before the last scan, so it may be in use. The next scan checks it again.")
        }
        return L10n.t("In use at the last scan. The next scan checks it again.")
    }

    /// The app to quit so that Clean can take this item after a new scan. Nil when quitting an app would not be enough.
    static func quit(_ item: Item, apps: [String: String]) -> String? {
        guard item.projectHold == nil, let hold = item.appHold, hold.tier.autoCleanable else { return nil }
        return holder(item, apps: apps)
    }

    /// The open app that alone keeps this item, by the name the Mac shows. `QuitHint` decides which apps may be named; its
    /// floor on size and tier is for the one line after a clean, not for a list the user opened, so both are met here.
    private static func holder(_ item: Item, apps: [String: String]) -> String? {
        guard let hold = item.appHold else { return nil }
        var asked = item
        asked.appHold = AppHold(app: hold.app, tier: .idle)
        asked.measure.bytes = max(item.bytes, QuitHint.minBytes)
        return QuitHint.best([asked], maxTier: .idle, apps: apps)?.app
    }

    /// The most useful step for a group: "Quit Xcode, then scan again to clean 2 GB". The app that keeps the most. Nil when
    /// there is nothing to do.
    static func next(_ items: [Item], apps: [String: String]) -> String? {
        var sums: [String: UInt64] = [:]
        for item in items { if let app = quit(item, apps: apps) { sums[app, default: 0] += item.bytes } }
        guard let most = sums.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }) else { return nil }
        return L10n.t("Quit %@, then scan again to clean %@", most.key, most.value.bytesText)
    }
}
