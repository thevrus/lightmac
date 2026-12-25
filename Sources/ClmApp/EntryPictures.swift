import AppKit
import CleanKit
import Foundation

/// The picture before a line under a System Data group, from its path and group alone: the app that owns it when that
/// app is installed, else a symbol for what it is, else Finder's plain picture of a file or folder.
struct EntryPicture: Hashable, Sendable {
    /// What stands there when no app owns it, or the app is not installed.
    enum Plain: Hashable, Sendable {
        case symbol(String)
        case file(String, isFolder: Bool?)
    }

    /// Bundle ids of the app that owns it, tried in order.
    var ids: [String] = []
    /// An app's name, looked for as `<name>.app` in the app folders when no id answers (Ollama from Homebrew has no id).
    var appName: String?
    var plain: Plain

    var asksForApp: Bool { !ids.isEmpty || appName != nil }

    static func symbol(_ name: String) -> EntryPicture { EntryPicture(plain: .symbol(name)) }

    /// Read from the text alone: nothing on disk is looked at here.
    static func of(path: String, name: String, kind: SpaceKind) -> EntryPicture {
        if path.hasPrefix("snapshot:") { return .symbol("clock.arrow.circlepath") }
        if path.hasPrefix("volume:") { return .symbol("internaldrive") }
        if path.hasPrefix("simruntime:") { return .symbol(platform(name)) }
        // The made-up lines: the rest folded into one, the folders that could not be read, copies counted once.
        if path.hasSuffix("/…more") || path.hasSuffix("/…") { return .symbol("ellipsis") }
        if path.hasSuffix("/…locked") { return .symbol("lock") }
        if path.hasSuffix("/…shared") { return .symbol("square.on.square") }
        let file = (path as NSString).lastPathComponent
        switch kind {
        case .developer:
            if path.contains("/Xcode/DerivedData") || path.contains("/Xcode/Archives") {
                return EntryPicture(ids: ["com.apple.dt.Xcode"], plain: .symbol("hammer"))
            }
            if path.contains("/Xcode/") && path.hasSuffix("DeviceSupport") { return .symbol(platform(file)) }
            if path.contains("/CoreSimulator") {
                return EntryPicture(ids: ["com.apple.iphonesimulator"], plain: .symbol("iphone.gen3"))
            }
        case .aiModels:
            if path.contains("/.ollama/") {
                return EntryPicture(ids: ["com.electron.ollama"], appName: "Ollama", plain: .file(path, isFolder: true))
            }
            if path.contains("/.lmstudio/") || path.contains("/lm-studio/") {
                return EntryPicture(ids: ["ai.elementlabs.lmstudio"], appName: "LM Studio", plain: .file(path, isFolder: true))
            }
        case .docker:
            if path.contains("/com.docker.docker/") {
                return EntryPicture(ids: ["com.docker.docker"], appName: "Docker", plain: .symbol("externaldrive"))
            }
            if path.contains(".dev.orbstack/") {
                return EntryPicture(ids: ["dev.kdrag0n.MacVirt"], appName: "OrbStack", plain: .symbol("externaldrive"))
            }
            return .symbol("externaldrive")
        case .vm: return .symbol(file == "sleepimage" ? "moon.zzz" : "memorychip")
        case .mail: return EntryPicture(ids: ["com.apple.mail"], plain: .symbol("envelope"))
        case .messages: return EntryPicture(ids: ["com.apple.MobileSMS"], plain: .symbol("message"))
        case .backups: return .symbol("iphone")
        case .iCloud: return .symbol("icloud")
        case .trash: return .symbol("trash")
        case .otherUsers: return .symbol("person")
        case .yourFiles where path.hasSuffix(".photoslibrary"):
            return EntryPicture(ids: ["com.apple.Photos"], plain: .file(path, isFolder: true))
        case .caches, .appSupport, .containers, .library, .systemCaches, .sharedLibrary:
            // A folder named for an app: by its bundle id (com.apple.Safari, group.com.apple.notes, TEAMID.com.x.y), or,
            // in Application Support, by the app's own name (Slack, Google Chrome).
            let ids = bundleIDs(file)
            let named = kind == .appSupport && ids.isEmpty ? file : nil
            return EntryPicture(ids: ids, appName: named, plain: .file(path, isFolder: true))
        default: break
        }
        return EntryPicture(plain: .file(path, isFolder: kind == .apps ? nil : true))
    }

    /// The simulator or device platform a name speaks of; a phone when it names none.
    static func platform(_ name: String) -> String {
        let n = name.lowercased()
        if n.contains("watchos") { return "applewatch" }
        if n.contains("tvos") { return "appletv" }
        if n.contains("visionos") || n.contains("xros") { return "visionpro" }
        return "iphone"
    }

    /// Bundle ids a folder name may stand for, longest first: "com.microsoft.VSCode.ShipIt" tries the whole name, then
    /// "com.microsoft.VSCode". A group's "group." and a team's "ABCDE12345." are dropped. None for a plain name.
    static func bundleIDs(_ folder: String) -> [String] {
        var id = folder
        if id.hasPrefix("group.") { id.removeFirst(6) }
        let head = id.split(separator: ".", maxSplits: 1)
        if head.count == 2, head[0].count == 10, head[0].allSatisfy({ $0.isUppercase || $0.isNumber }) { id = String(head[1]) }
        var parts = id.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3, !id.contains(" "), parts.allSatisfy({ !$0.isEmpty }) else { return [] }
        var out: [String] = []
        while parts.count >= 3 {
            out.append(parts.joined(separator: "."))
            parts.removeLast()
        }
        return out
    }
}

/// Where the app that owns a line is, looked up once per picture and away from the main thread: LaunchServices for an
/// id, the app folders for a name.
enum EntryApps {
    /// The answer: an app's path, or nil when none is installed.
    private final class Found {
        let path: String?
        init(_ path: String?) { self.path = path }
    }

    nonisolated(unsafe) private static let cache: NSCache<NSString, Found> = {
        let cache = NSCache<NSString, Found>()
        cache.countLimit = 500
        return cache
    }()

    private static func key(_ p: EntryPicture) -> NSString { (p.ids.joined(separator: ",") + "|" + (p.appName ?? "")) as NSString }

    /// Known already: `.some(path)` (nil path: no app), or nil when not looked up yet.
    static func known(_ p: EntryPicture) -> String?? {
        cache.object(forKey: key(p)).map { $0.path }
    }

    static func find(_ p: EntryPicture) async -> String? {
        if let found = known(p) { return found }
        let path = await Task.detached(priority: .userInitiated) { lookUp(p) }.value
        cache.setObject(Found(path), forKey: key(p))
        return path
    }

    nonisolated private static func lookUp(_ p: EntryPicture) -> String? {
        for id in p.ids {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return url.path }
        }
        return p.appName.flatMap { AppIcons.appMatch(forFormula: $0) }
    }
}
