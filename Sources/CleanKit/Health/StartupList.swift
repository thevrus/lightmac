// What starts with your Mac, in plain words: one row per app, a few fixed lines, four groups. The Startup screen and
// Ask both say it this way. Also the one switch LightMac has here: `launchctl disable` / `enable` for the user's own
// launch agents in ~/Library/LaunchAgents. Nothing here needs or asks for an admin password, and no file is moved.
import Darwin
import Foundation

/// The groups of the list, in the order they show. Two carry the names System Settings gives them.
public enum StartupSection: Int, Sendable, CaseIterable, Comparable {
    case leftBehind, loginItems, background

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    public var title: String {
        switch self {
        case .leftBehind: "Left behind by deleted apps"
        case .loginItems: "Login Items"
        case .background: "Starts with your Mac"
        }
    }
}

extension StartupItem {
    /// The one plain line: what System Settings would call it.
    public var line: String { kind == .loginItem ? "Opens when you log in" : "Runs in the background" }

    /// Keeps an app up to date, by its label, name or program.
    public var isUpdater: Bool {
        let words = [label, name, program ?? ""].map { $0.lowercased() }
        return words.contains { $0.contains("update") || $0.contains("keystone") }
    }

    /// The name a person knows: the app's, else the vendor's from the label. Never the raw label.
    public var shownName: String {
        if let appName { return appName }
        if let ownerApp { return ((ownerApp as NSString).lastPathComponent as NSString).deletingPathExtension }
        if label.hasPrefix("homebrew.mxcl."), label.count > 14 { return String(label.dropFirst(14)) }
        return Self.plain(owner)
    }

    /// "Google" from "com.google"; "CleanMyMac 5 Updater" from "CleanMyMac_5_Updater". A name with a space stays.
    static func plain(_ owner: String) -> String {
        guard !owner.contains(" ") else { return owner }
        let parts = owner.split(separator: ".")
        if parts.count == 2, let last = parts.last, !last.isEmpty {
            return last.prefix(1).uppercased() + last.dropFirst()
        }
        return owner.replacingOccurrences(of: "_", with: " ")
    }

    public var runsAs: String {
        switch kind {
        case .userAgent: "You"
        case .agent: "Every user who logs in"
        case .daemon: "macOS itself, from startup"
        case .loginItem: "You"
        case .backgroundItem: "Set by macOS"
        }
    }
}

public struct StartupRow: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    /// The app bundle, for its icon. Nil: no installed app was found.
    public var app: String?
    public var items: [StartupItem]

    /// The owning app is no longer installed and its program is gone.
    public var isGone: Bool { items.contains(where: \.leftover) }
    public var isUpdater: Bool { items.allSatisfy(\.isUpdater) }

    public var isOff: Bool { items.allSatisfy(\.disabled) }
    /// What the item is for, when the list knows it: a login item opens with you, an updater keeps its app current.
    /// Nil otherwise: "runs in the background" says nothing the section does not, so no line shows.
    public var line: String? {
        if items.contains(where: { $0.kind == .loginItem }) { return "Opens when you log in" }
        return isUpdater ? "Keeps it up to date" : nil
    }

    public var section: StartupSection {
        if isGone { return .leftBehind }
        return items.contains { $0.kind == .loginItem } ? .loginItems : .background
    }
}

public struct StartupList: Sendable, Equatable {
    public var sections: [(section: StartupSection, rows: [StartupRow])]
    /// Records only macOS may read: what an organization or macOS put there. Their labels, for the details.
    public var managed: [String]

    public static func == (a: Self, b: Self) -> Bool {
        a.managed == b.managed && a.sections.map(\.section) == b.sections.map(\.section)
            && a.sections.map(\.rows) == b.sections.map(\.rows)
    }

    public var rows: [StartupRow] { sections.flatMap(\.rows) }

    /// One row per app: items of one installed app together, else items of one shown name.
    public init(_ report: StartupReport) {
        let byApp = Dictionary(grouping: report.items) { $0.app ?? ("name:" + $0.shownName.lowercased()) }
        let rows = byApp.map { key, items in
            let sorted = items.sorted { ($0.leftover ? 0 : 1, $0.label) < ($1.leftover ? 0 : 1, $1.label) }
            return StartupRow(id: key, name: sorted[0].shownName, app: sorted.compactMap(\.app).first, items: sorted)
        }
        let grouped = Dictionary(grouping: rows, by: \.section)
        sections = StartupSection.allCases.compactMap { s in
            guard let rows = grouped[s], !rows.isEmpty else { return nil }
            return (s, rows.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
        }
        managed = report.protected.map(StartupReport.label(ofRecord:))
    }

    /// "6 items managed by your organization or macOS". Nil when there are none.
    public var managedLine: String? {
        guard !managed.isEmpty else { return nil }
        return "\(managed.count == 1 ? "1 item" : "\(managed.count) items") managed by your organization or macOS"
    }

    public static let intro = "These start by themselves when your Mac starts or you log in."
}

// MARK: - Stop Starting and Let It Start

/// `launchctl disable` (and `bootout`) or `enable` for one of the user's own launch agents, in the user's own `gui/<uid>`
/// domain. That needs no admin password. No file is moved or changed by LightMac; launchd keeps the on/off list.
public struct LaunchAgentSwitch: Sendable {
    public enum Outcome: Sendable, Equatable {
        case done
        /// Off from the next login, but launchd would not stop the running copy now.
        case partly(String)
        case refused(String)
        case failed(String)
    }

    static let launchctl = "/bin/launchctl"

    let runner: CommandRunner
    let uid: uid_t
    let home: String
    /// A regular file, not a link or a folder: what Move to Trash may take. Tests pass their own.
    public let isPlainFile: @Sendable (String) -> Bool

    public init(
        runner: CommandRunner, uid: uid_t = getuid(), home: String = NSHomeDirectory(),
        isPlainFile: @escaping @Sendable (String) -> Bool = LaunchAgentSwitch.lstatPlainFile
    ) {
        self.runner = runner
        self.uid = uid
        self.home = home
        self.isPlainFile = isPlainFile
    }

    public static let lstatPlainFile: @Sendable (String) -> Bool = { path in
        var st = stat()
        return lstat(path, &st) == 0 && st.st_mode & S_IFMT == S_IFREG
    }

    /// Another item of the list shares its label but is not the user's own agent: `gui/<uid>/<label>` could then name
    /// that one, so neither is switched here.
    public static func collides(_ item: StartupItem, in items: [StartupItem]) -> Bool {
        items.contains { $0.id != item.id && $0.label == item.label && $0.kind != .userAgent }
    }

    public static var live: LaunchAgentSwitch { LaunchAgentSwitch(runner: .live) }

    /// Why this item cannot be switched here, or nil. Only a plist straight inside ~/Library/LaunchAgents, read as the
    /// user's own agent, with a plain label that is not Apple's.
    public static func refusal(_ item: StartupItem, home: String) -> String? {
        let folder = home + "/Library/LaunchAgents/"
        let name = item.record.hasPrefix(folder) ? String(item.record.dropFirst(folder.count)) : ""
        guard item.kind == .userAgent, !name.isEmpty, !name.contains("/"), name.hasSuffix(".plist"), name != ".plist",
            (item.record as NSString).standardizingPath == item.record
        else { return "Only items that start for you alone can be changed here. Use Login Items in System Settings." }
        guard item.label.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9._@-]{0,254}/) != nil, !item.label.hasPrefix("com.apple.") else {
            return "LightMac does not change this item. Use Login Items in System Settings."
        }
        return nil
    }

    public func refusal(_ item: StartupItem) -> String? { Self.refusal(item, home: home) }

    /// Turns it off for good: launchd will not start it again, at login or otherwise, until it is let start again.
    /// Then stops it if it is running now; one that is not running is fine.
    public func stop(_ item: StartupItem) -> Outcome {
        if let why = refusal(item) { return .refused(why) }
        let target = "gui/\(uid)/\(item.label)"
        guard let r = runner.run([Self.launchctl, "disable", target], 10), r.status == 0 else {
            return .failed("macOS did not turn \(item.shownName) off. Nothing was changed.")
        }
        // 3 and 113: not running now, which is fine. Anything else: off from next login, still running now.
        guard let r = runner.run([Self.launchctl, "bootout", target], 10), [0, 3, 113].contains(r.status) else {
            return .partly("\(item.shownName) is turned off from your next login, but it is still running now.")
        }
        return .done
    }

    /// Takes it off launchd's off list, so it starts again the next time you log in.
    public func allow(_ item: StartupItem) -> Outcome {
        if let why = refusal(item) { return .refused(why) }
        guard let r = runner.run([Self.launchctl, "enable", "gui/\(uid)/\(item.label)"], 10), r.status == 0 else {
            return .failed("macOS did not turn \(item.shownName) back on.")
        }
        return .done
    }
}
