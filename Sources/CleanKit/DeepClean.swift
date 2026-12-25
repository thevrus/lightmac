import Foundation

/// What Deep Clean may offer: caches that come back by themselves but were used in the last days (tier `warm`).
/// The app's Clean ticks the easy ones; `clm clean` takes them only with `--recent`. Only what the rules call a cache with a way back is here, and nothing that holds
/// something in use, yours, or that needs a look.
public enum DeepClean {
    /// Below this the row on Clean is not worth anyone's question.
    public static let floor: UInt64 = 500_000_000
    public static let smallest: UInt64 = 10_000_000
    /// A download this large is the user's to decide, however automatic it is. Not a package cache's:
    /// its tool fetches back only what a project still asks for (`CacheEntryLayout.judgedByTool`).
    public static let bigDownload: UInt64 = 5_000_000_000

    public struct Offer: Identifiable, Equatable, Sendable {
        public var id: String { path }
        public var path: String
        public var name: String
        public var bytes: UInt64
        public var alsoInClean: UInt64
        /// Xcode made something in it, and reads it while it is open.
        public var isXcodes: Bool
        /// When something in it last changed. Nil when the scan does not say.
        public var used: Date?
        public var back: String
        /// Why it does not start ticked. Nil when it comes back by itself at a small cost.
        public var hard: String?
    }

    // MARK: What is offered

    /// The outermost recently used caches among `items`, easy ones first, largest first. `items` must be every item
    /// of a scan, however small: one that has to stay keeps the folder around it.
    public static func offers(_ items: [Item], home: String = Paths.home) -> [Offer] {
        // Sorted with "/" lowest, what is inside a folder comes right after it ("a", "a/b", "a-b").
        let sorted = items.map { (key: $0.path.replacingOccurrences(of: "/", with: "\u{1}"), item: $0) }.sorted { $0.key < $1.key }
        var out: [Offer] = []
        var i = 0
        while i < sorted.count {
            let top = sorted[i]
            guard why(top.item, home: home) == nil else { i += 1; continue }
            var inside: [Item] = []
            var next = i + 1
            while next < sorted.count, sorted[next].key.hasPrefix(top.key + "\u{1}") {
                inside.append(sorted[next].item)
                next += 1
            }
            // Something in it stays, so it stays. What else is in it can still be offered by itself.
            guard inside.allSatisfy({ goesAlong($0) }) else { i += 1; continue }
            let offer = offer(top.item, inside)
            if offer.bytes >= smallest { out.append(offer) }
            i = next
        }
        return out.sorted { ($0.hard == nil ? 0 : 1, $1.bytes, $0.path) < ($1.hard == nil ? 0 : 1, $0.bytes, $1.path) }
    }

    /// Why an item is not Deep Clean's, or nil when it is.
    public static func why(_ item: Item, home: String = Paths.home) -> String? {
        let first = item.reasons.first.map { ": \($0)" } ?? ""
        if let hold = item.projectHold {
            // Its own reason names the project; the folder's parent is only a stand-in.
            return item.reasons.first ?? hold.reason(((item.path as NSString).deletingLastPathComponent as NSString).lastPathComponent)
        }
        switch item.tier {
        case .warm: break
        case .hot: return "in use now\(first)"
        case .review: return "needs your decision first\(first)"
        case .protected: return "yours, never cleaned"
        case .junk, .cold, .idle: return "not used recently, so Clean already takes it"
        }
        if item.isProjectDependency { return "a project still uses it" }
        if item.cost == .data { return "nothing brings it back" }
        if !rebuildsItself(item) { return "not a cache that rebuilds itself" }
        guard Paths.expand(item.path).hasPrefix(home + "/") else { return "outside your home folder" }
        return nil
    }

    /// Toolchains and libraries a project does not run without, devices, and work: not what Deep Clean is for.
    private static func rebuildsItself(_ item: Item) -> Bool {
        !["deps", "containers", "android", "elsewhere", "worktrees"].contains(item.bucket) && item.rule != "simulator.devices"
    }

    /// Inside a cache that goes, only what could go by itself may go with it.
    private static func goesAlong(_ item: Item) -> Bool {
        item.tier <= .warm && item.projectHold == nil && !item.isProjectDependency && item.cost != .data && rebuildsItself(item)
    }

    private static func offer(_ top: Item, _ inside: [Item]) -> Offer {
        let all = [top] + inside
        let bytes = all.reduce(UInt64(0)) { $0 + $1.bytes }
        let newest = all.map(\.measure.newest).max() ?? 0
        let downloads = all.filter { $0.cost == .redownload }.reduce(UInt64(0)) { $0 + $1.bytes }
        let hard =
            all.lazy.compactMap(byHand).first
            ?? (downloads >= bigDownload && !all.allSatisfy { Scanner.toolJudgedRules.contains($0.rule) }
                ? "Not selected: \(downloads.bytesText) to download again" : nil)
        return Offer(
            path: top.path, name: top.name, bytes: bytes,
            alsoInClean: inside.filter(\.oneClick).reduce(0) { $0 + $1.bytes },
            isXcodes: all.contains {
                $0.bucket == "xcode" || $0.rule.hasPrefix("xcode.") || $0.rule.hasPrefix("simulator.") || $0.rule == "swift.swiftpm-cache"
            },
            used: newest > 0 ? Date(timeIntervalSince1970: TimeInterval(newest)) : nil,
            back: back(top), hard: hard)
    }

    // MARK: What starts ticked

    /// The offers Clean ticks by itself: they come back alone at a small cost, and Xcode's only while it is closed.
    public static func ticked(_ offers: [Offer], xcodeIsOpen: Bool) -> [Offer] {
        offers.filter { $0.hard == nil && !(xcodeIsOpen && $0.isXcodes) }
    }

    /// What one press of Clean would take from a scan's `items`, for a number shown without a plan (the menu bar, the last
    /// scan): each byte once. Old projects' dependency
    /// folders need a look at the project: only those the last plan took (`oldFolders`) count.
    public static func oneClickBytes(
        _ items: [Item], xcodeIsOpen: Bool, oldFolders: Set<String> = [], home: String = Paths.home
    ) -> UInt64 {
        let within = items.filter { !CleanPlanner.inTrash($0) && !CleanPlanner.cannotTake($0) }
        let sure = within.filter {
            $0.oneClick || ($0.tier.autoCleanable && $0.projectHold == nil && oldFolders.contains($0.path))
        }.reduce(UInt64(0)) { $0 + $1.bytes }
        return ticked(offers(within, home: home), xcodeIsOpen: xcodeIsOpen).reduce(sure) { $0 + $1.bytes - $1.alsoInClean }
    }

    // MARK: What it costs

    /// The plain way back, which the question's message already says for every row.
    public static let refills = "Apps fill it again"

    public static func back(_ item: Item) -> String {
        switch item.cost {
        case .none: refills
        case .rebuild: how("Rebuilds on this Mac", item.rebuild)
        case .redownload: how("Downloads again", item.rebuild)
        case .data: "Nothing makes it again"
        }
    }

    private static func how(_ what: String, _ rebuild: String?) -> String {
        guard let rebuild, let first = rebuild.first else { return what }
        return first.isUppercase ? "\(what). \(rebuild)" : "\(what): \(rebuild)"
    }

    /// Their tools do not fetch or make these by themselves: someone has to run the command.
    private static let needsACommand: Set<String> = [
        "browsers.playwright", "browsers.puppeteer", "browsers.cypress", "rn.expo-prebuild", "espidf.dist", "emscripten.downloads",
        "helix.grammar-sources", "julia.conda", "cmake.build", "meson.build", "cpp.libtool-dirs", "xcode.xip-downloads",
    ]
    /// They come back by themselves, after a long wait.
    private static let slow: Set<String> = [
        "xcode.device-support", "xcode.device-support-caches", "unity.library", "godot.cache", "unreal.intermediate", "unreal.binaries",
        "haskell.caches", "cpp.vcpkg-trees", "cpp.vcpkg-installed",
    ]
    private static func byHand(_ item: Item) -> String? {
        if item.cost == .none { return nil }
        if needsACommand.contains(item.rule) { return "Not selected: it comes back only when you run that yourself" }
        if slow.contains(item.rule) { return "Not selected: it takes long to come back" }
        guard item.cost == .redownload else { return nil }
        if item.bucket == "ai" { return "Not selected: you may have to download it again yourself" }
        return item.rebuild == nil ? "Not selected: LightMac can’t tell how to get it back" : nil
    }

    // MARK: What moves

    /// What to hand to the remover for the rows the user said yes to, judged by a scan made now, and why the others
    /// stay. Nothing outside `asked` is ever in it: not what is new, and not what Clean would take.
    public static func going(_ asked: [Offer], now items: [Item], ignore: IgnoreList, home: String = Paths.home) -> (
        items: [Item], refused: [Refusal]
    ) {
        let offered = Dictionary(offers(items, home: home).map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        var going: [Item] = []
        var refused: [Refusal] = []
        for row in asked {
            let inside = items.filter { $0.path.hasPrefix(row.path + "/") }
            // The scan drops what the user ignores, and then nothing in its items says the folder holds it.
            let stays: String? =
                if let ignored = ignored(row.path, items.filter { $0.path == row.path } + inside, ignore) {
                    ignored
                } else if let now = items.first(where: { $0.path == row.path }) {
                    why(now, home: home)
                        ?? inside.first { !goesAlong($0) }.map { "holds \(Paths.tilde($0.path)), which stays" }
                        ?? changed(row, offered[row.path])
                } else {
                    "a new scan does not find it anymore"
                }
            if let stays {
                refused.append(Refusal(path: row.path, reason: stays))
            } else {
                going += items.filter { $0.path == row.path } + inside
            }
        }
        return (going, refused)
    }

    /// Why the ignore list keeps a path where it is, or nil. A list that cannot be read keeps everything.
    public static func ignored(_ path: String, _ inside: [Item] = [], _ list: IgnoreList) -> String? {
        let full = Paths.expand(path)
        if list.damaged { return "your hidden list can’t be read, so nothing moves until it is fixed" }
        if list.hides(path: full) { return "on your hidden list" }
        if let held = list.holds(path: full) ?? inside.first(where: { list.hides(rule: $0.rule) })?.path {
            return "holds \(Paths.tilde(held)), which you chose to hide"
        }
        // What a hand pick is refused for: paths an ignored rule covers, and what the scan said a folder holds.
        return list.refusal(path: full, reasons: inside.flatMap(\.reasons))
    }

    /// The recently used caches Clean would tick, from a scan made now, and the paths a remover must be handed as picks to
    /// take them. For `clm clean --recent`: the app asks the same rules through its rows.
    public static func tickedPicks(_ items: [Item], xcodeIsOpen: Bool, ignore: IgnoreList, home: String = Paths.home) -> (
        paths: Set<String>, bytes: UInt64
    ) {
        let within = items.filter { !CleanPlanner.inTrash($0) && !CleanPlanner.cannotTake($0) }
        let offers = ticked(offers(within, home: home), xcodeIsOpen: xcodeIsOpen)
        let (go, refused) = going(offers, now: within, ignore: ignore, home: home)
        let stays = Set(refused.map(\.path))
        return (
            Set(go.filter { $0.tier == .warm }.map(\.path)),
            offers.filter { !stays.contains($0.path) }.reduce(0) { $0 + $1.bytes - $1.alsoInClean }
        )
    }

    private static func changed(_ asked: Offer, _ now: Offer?) -> String? {
        // Too small to offer now, or inside a larger cache that is offered since: either way not what was asked.
        guard let now else { return "changed since you were asked" }
        let newer = now.used.map { n in asked.used.map { n > $0 } ?? true } ?? false
        return newer || now.bytes > asked.bytes ? "changed since you were asked" : nil
    }
}

extension Item {
    /// Installed project dependencies belong to their own screen and button, whatever tier the scan gave them.
    public var isProjectDependency: Bool { OldProjects.governs(self) }
    /// What the one-click Clean may take by itself: junk, cold and idle, and no project's dependencies. An old
    /// project's dependencies go too, but only when `OldProjects` says so for the plan at hand.
    public var oneClick: Bool { tier.autoCleanable && projectHold == nil && !isProjectDependency }
}
