import Foundation

/// What the public safety page lists: every place a rule may clean, with the lowest tier the scan can give it, and the
/// places the remover never moves anything from. `clm safety-data` prints it; `website/src/data/safety.json` is the
/// committed copy, and `SafetyPageTests` fails when the two differ.
///
/// Three things keep the page true, not only the rules:
/// - a provider declares what it does to its rule's tier (`Providers.tiers`), and the page shows the lower of the two;
/// - the scan holds every item at its rule's floor (`Scanner.holdAtFloor`), so nothing the page calls "never" can reach
///   one-click Clean, whatever a provider or a later pass says;
/// - the places the remover refuses (`neverHome`, `neverSuffixes`, anything outside the home folder but
///   `allowedOutsideHome`) are defined here and read by the remover's guard, so the page and the guard cannot differ.
public struct SafetyRow: Codable, Sendable, Equatable {
    public var id: String
    public var name: String
    public var category: String
    /// Where it looks: the paths, the folder names, or the code that finds it.
    public var places: [String]
    /// The places of `places` the remover never moves anything from (`SafetyPage.never`).
    public var neverPlaces: [String]?
    /// The lowest tier the scan can give an item of this rule, or `by-age` when it follows how long the item sat unused.
    public var tier: String
    /// Whether the one-click Clean may take it: only `junk`, `cold` and `idle` (`Tier.autoCleanable`), and only from a
    /// place the remover does not refuse. For `by-age` rules, only once the item has sat unused for `afterDays`.
    public var autoClean: Bool
    /// For `by-age` rules: days unused before Clean may take it.
    public var afterDays: Int?
    /// Days since the last change before an item is listed at all (`min_age_days`).
    public var minAgeDays: Int?
    /// When the code that finds it goes lower than the rule's own call (`ProviderTiers.when`).
    public var when: String?
    /// What brings it back, in the rule's own words.
    public var comesBack: String?
}

/// One line of "What LightMac never removes", with the places behind it.
public struct SafetyNever: Codable, Sendable, Equatable {
    public var label: String
    public var places: [String]
}

public struct SafetyData: Codable, Sendable, Equatable {
    public var never: [SafetyNever]
    /// What may go once it is old, though its folder looks like something on the never list.
    public var exceptions: [String]
    public var rows: [SafetyRow]
}

extension Rule {
    /// The lowest tier the scan can give an item of this rule; nil when it follows age (`cold` or `idle`) or the rule
    /// finds nothing (a provider with no code, a `process`, `terminal` or `url` rule).
    var lowestTier: Tier? {
        if report_only == true { return .protected }
        let own = ownCall?.tier
        guard kind == .provider, let decl = providerTiers else { return own }
        switch decl.effect {
        case .ruleDecides: return own
        case .sets(let t): return t
        case .mayLower(let t): return min(own ?? t, t)
        case .atLeast(let t): return max(own ?? t, t)
        }
    }

    var providerTiers: ProviderTiers? { provider.flatMap { Providers.tiers[$0] } }

    var findsAnything: Bool {
        switch kind {
        case .path, .artifact: true
        case .provider: provider.map(Providers.implemented.contains) ?? false
        case .process, .terminal, .url: false
        }
    }

    /// The tier below which no item of this rule may go: set only when the rule's lowest is not one one click takes.
    /// `Scanner.holdAtFloor` raises anything lower to it.
    public var floor: Tier? {
        guard let t = lowestTier, !t.autoCleanable else { return nil }
        return t
    }
}

extension Scanner {
    /// Raises every one-click item below its rule's floor (`Rule.floor`) to it: a rule the safety page shows as never taken by
    /// one click cannot be, whatever a provider or a later pass of the scan said.
    static func holdAtFloor(_ items: inout [Item], rules: [Rule]) {
        let floors = Dictionary(rules.compactMap { r in r.floor.map { (r.id, ($0, r)) } }, uniquingKeysWith: { a, _ in a })
        guard !floors.isEmpty else { return }
        for i in items.indices {
            // Only a one-click tier is lifted: `hot` (an app running) and `warm` already wait for the user, with their own
            // reason. A report-only item is never offered, not even by hand.
            guard let (f, r) = floors[items[i].rule], items[i].tier < f, items[i].tier.autoCleanable || r.report_only == true
            else { continue }
            items[i].tier = f
            let why =
                r.report_only == true
                ? "only shown: \(r.recommend ?? "managed in its own app")"
                : "\(f.rawValue): \(f == .review ? "needs your decision" : f.meaning), as its rule says"
            items[i].reasons.insert(why, at: 0)
        }
    }
}

public enum SafetyPage {
    /// Under the home folder: nothing at or inside these is ever removed, with words. The remover's guard reads its
    /// list from here (`RemovalGuard.homeTrees`): this is the one never list.
    public static let neverHome: [(place: String, label: String)] = [
        ("Documents", "Your Documents, Desktop, Pictures, Music, Movies and Public folders"),
        ("Desktop", "Your Documents, Desktop, Pictures, Music, Movies and Public folders"),
        ("Pictures", "Your Documents, Desktop, Pictures, Music, Movies and Public folders"),
        ("Music", "Your Documents, Desktop, Pictures, Music, Movies and Public folders"),
        ("Movies", "Your Documents, Desktop, Pictures, Music, Movies and Public folders"),
        ("Public", "Your Documents, Desktop, Pictures, Music, Movies and Public folders"),
        (".Trash", "What is already in the Trash"),
        (".ssh", "Keys and sign-ins of developer tools"),
        (".gnupg", "Keys and sign-ins of developer tools"),
        (".password-store", "Keys and sign-ins of developer tools"),
        (".aws", "Keys and sign-ins of developer tools"),
        (".kube", "Keys and sign-ins of developer tools"),
        (".config/gh", "Keys and sign-ins of developer tools"),
        (".config/gcloud", "Keys and sign-ins of developer tools"),
        (".config/op", "Keys and sign-ins of developer tools"),
        (".local/share/keyrings", "Keys and sign-ins of developer tools"),
        ("Library/Safari", "Safari's history and bookmarks"),
        ("Library/Keychains", "Keychains and saved passwords"),
        ("Library/Mobile Documents", "iCloud Drive and other cloud folders"),
        ("Library/CloudStorage", "iCloud Drive and other cloud folders"),
        ("Library/Mail", "Your mailboxes"),
        ("Library/Messages", "Messages and their attachments"),
        ("Library/Accounts", "Your accounts, calendars and contacts"),
        ("Library/Calendars", "Your accounts, calendars and contacts"),
        ("Library/Application Support/AddressBook", "Your accounts, calendars and contacts"),
        ("Library/Application Support/MobileSync", "iPhone and iPad backups"),
        ("Library/Group Containers/group.com.apple.notes", "Notes, Reminders, Voice Memos and Stickies"),
        ("Library/Containers/com.apple.Notes", "Notes, Reminders, Voice Memos and Stickies"),
        ("Library/Group Containers/group.com.apple.reminders", "Notes, Reminders, Voice Memos and Stickies"),
        ("Library/Containers/com.apple.reminders", "Notes, Reminders, Voice Memos and Stickies"),
        ("Library/Reminders", "Notes, Reminders, Voice Memos and Stickies"),
        ("Library/Group Containers/group.com.apple.VoiceMemos.shared", "Notes, Reminders, Voice Memos and Stickies"),
        ("Library/Containers/com.apple.VoiceMemos", "Notes, Reminders, Voice Memos and Stickies"),
        ("Library/Application Support/com.apple.voicememos", "Notes, Reminders, Voice Memos and Stickies"),
        ("Library/Containers/com.apple.Stickies", "Notes, Reminders, Voice Memos and Stickies"),
        ("Library/StickiesDatabase", "Notes, Reminders, Voice Memos and Stickies"),
        (Paths.supportFolderRelative, "LightMac's own record of what it moved"),
    ]
    /// Packages that are a photo, music or video library wherever they sit. The guard's `librarySuffixes`.
    public static let neverSuffixes = [".photoslibrary", ".musiclibrary", ".tvlibrary", ".imovielibrary", ".fcpbundle", ".aplibrary"]
    /// Outside the home folder, where Clean's remover may move from (`TrashRemover(scope: .clean)`) besides this account's
    /// own temporary folders (`Paths.perUserFolders`), and the first of an uninstall's removal roots.
    public static let allowedOutsideHome = ["/Applications"]

    /// Days unused before a `by-age` item can be `idle`: the scanner's own defaults.
    static var defaultIdleDays: Int { ScanOptions().defaultIdleDays }
    static var defaultWarmDays: Int { ScanOptions().defaultWarmDays }

    public static var never: [SafetyNever] {
        var out: [SafetyNever] = []
        for (place, label) in neverHome {
            if let i = out.firstIndex(where: { $0.label == label }) {
                out[i].places.append("~/" + place)
            } else {
                out.append(SafetyNever(label: label, places: ["~/" + place]))
            }
        }
        out.append(SafetyNever(label: "Photos, Music, TV, iMovie and Final Cut libraries, wherever they are", places: neverSuffixes))
        out.append(
            SafetyNever(
                label: "macOS itself, and anything outside your home folder but Applications and your own temporary files", places: ["/"]))
        return out
    }

    /// Why the remover never moves anything from this place, as a rule writes it (`~/...`, `/...`), or nil.
    public static func neverReason(_ place: String) -> String? {
        let parts = place.split(separator: "/").map(String.init)
        if let s = neverSuffixes.first(where: { s in parts.contains { $0.lowercased().hasSuffix(s) } }) { return "a library (\(s))" }
        if place.hasPrefix("~/") {
            let rel = String(place.dropFirst(2)).lowercased()
            return neverHome.first { rel == $0.place.lowercased() || rel.hasPrefix($0.place.lowercased() + "/") }.map { "~/\($0.place)" }
        }
        // This account's own temporary and cache folders, in `/var/folders`: what is inside may go. A rule that names every
        // account's (`/private/var/folders/*/*`) finds this account's too, and the guard refuses the others.
        if ["$TMPDIR", "$DARWIN_USER_CACHE_DIR", "/private/var/folders/"].contains(where: place.hasPrefix) { return nil }
        if place.hasPrefix("/") { return allowedOutsideHome.contains { place.hasPrefix($0 + "/") } ? nil : "outside your home folder" }
        return nil
    }

    public static func data(_ catalog: Catalog) -> SafetyData {
        SafetyData(never: never, exceptions: exceptions(catalog), rows: rows(catalog))
    }

    /// Rules that take something from a folder whose name looks like one on the never list but is not inside it
    /// (`~/Library/Mail Downloads` beside `~/Library/Mail`), in words.
    static func exceptions(_ catalog: Catalog) -> [String] {
        catalog.enabled.filter(\.traits.mailException).map { r in
            "Copies of attachments you opened from Mail (\(r.paths?.joined(separator: ", ") ?? "")) are not your mailbox: "
                + "one click may take them once unchanged for \(r.min_age_days ?? 0) days. The originals stay in Mail."
        }
    }

    public static func rows(_ catalog: Catalog) -> [SafetyRow] {
        catalog.enabled.filter(\.findsAnything).map(row).sorted {
            ($0.category, $0.places.first ?? "", $0.id) < ($1.category, $1.places.first ?? "", $1.id)
        }
    }

    static func row(_ r: Rule) -> SafetyRow {
        let places: [String]
        switch r.kind {
        case .path: places = r.paths ?? []
        case .artifact: places = (r.names ?? []).map { "folders named \($0)" }
        case .provider:
            let at = r.providerTiers?.places ?? []
            places = at.isEmpty ? ["found by LightMac itself: \(r.provider ?? r.id)"] : at
        case .process, .terminal, .url: places = ["\(r.kind.rawValue): \(r.action ?? r.id)"]
        }
        let never = places.filter { neverReason($0) != nil }
        var tier = "by-age", after: Int?
        let lowest = r.lowestTier
        var sets = false
        if case .sets? = r.providerTiers?.effect { sets = true }
        let byAge =
            r.report_only != true && r.ownCall == nil && !sets && lowest?.autoCleanable != false
        if !byAge, let lowest {
            tier = lowest.rawValue
        } else {
            after = min(r.idle_days ?? defaultIdleDays, r.warm_days ?? defaultWarmDays)
        }
        // Clean takes it only when its tier allows and at least one of its places is not one the remover refuses.
        let tierTakes = tier == "by-age" || Tier(rawValue: tier)?.autoCleanable == true
        let takes = tierTakes && never.count < places.count
        return SafetyRow(
            id: r.id, name: r.name, category: r.bucket, places: places, neverPlaces: never.isEmpty ? nil : never, tier: tier,
            autoClean: takes, afterDays: after, minAgeDays: r.min_age_days, when: r.providerTiers?.when,
            comesBack: r.rebuild ?? r.traits.wayBack)
    }

    public static func json(_ catalog: Catalog) throws -> String {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try e.encode(data(catalog)), as: UTF8.self) + "\n"
    }
}
