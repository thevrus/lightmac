// clmfm's own code: an editor's state for a project that was deleted, and extension versions the editor no longer loads.
import Darwin
import Foundation
import SQLite3

extension Providers {
    // MARK: Workspace state of deleted projects

    /// VS Code-family editors keep one `workspaceStorage/<hash>` folder per project they opened, with the project's URI in
    /// `workspace.json` (`folder` for a folder, `workspace` for a `.code-workspace` file). Only folders whose project is gone
    /// for sure are listed; the rule's own tier (`cold`) decides, so an open editor still holds them (`hot`). Chats with an
    /// AI assistant are not rebuilt: a folder that has some, and every folder of an editor that keeps them in its database
    /// (`params.chats_in_database`), waits at `review`. A remote, virtual or unreadable project is not listed, so the plain
    /// path rule keeps it at `review`. Params: `path` (the `workspaceStorage` folders), `chats_in_database`.
    static func editorWorkspaces(_ rule: Rule, home: String, isolated: Bool) -> [Scanner.Candidate] {
        let chatsInDatabase = rule.paramList("chats_in_database").map(Paths.expand)
        var out: [Scanner.Candidate] = []
        for root in rule.paramList("path").map(Paths.expand) {
            if isolated && !root.hasPrefix(home + "/") { continue }
            let databaseChats = chatsInDatabase.contains(root)
            for e in Dir.read(root) ?? [] where e.isDir && !e.isSymlink && !e.name.hasPrefix(".") {
                let folder = root + "/" + e.name
                guard let project = workspaceProject(folder), projectGoneForSure(project, home: home) else { continue }
                let name = (project as NSString).lastPathComponent
                var v = Verdict(label: "\(name) · \(Paths.tilde((project as NSString).deletingLastPathComponent))")
                v.reasons = ["its project \(Paths.tilde(project)) no longer exists"]
                if databaseChats {
                    v.hold(at: .review, because: "this editor keeps its AI chats in it, and they cannot be made again")
                } else if let chats = chatCount(folder), chats > 0 {
                    v.hold(at: .review, because: "holds \(chats) AI chat\(chats == 1 ? "" : "s"), which cannot be made again")
                }
                out.append(Scanner.Candidate(path: folder, rule: rule, fromEach: false, verdict: v))
            }
        }
        return out
    }

    /// The local path of the project a `workspaceStorage` folder belongs to, or nil for anything else (no `workspace.json`,
    /// a remote or virtual URI, a path that is not absolute).
    static func workspaceProject(_ folder: String) -> String? {
        guard let data = FileManager.default.contents(atPath: folder + "/workspace.json"),
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let uri = (obj["folder"] ?? obj["workspace"]) as? String,
            let url = URL(string: uri), url.scheme == "file", url.host == nil || url.host == ""
        else { return nil }
        let path = url.path
        return path.hasPrefix("/") && path.count > 1 ? path : nil
    }

    /// Gone for sure, as a launch agent's program is (`goneForSure`): in a place always on this Mac, with no link on the way
    /// that may point at a disk not plugged in, and missing (ENOENT, not a folder we may not look into).
    static func projectGoneForSure(_ path: String, home: String) -> Bool {
        // A cloud drive that is signed out, or still downloading its list, looks deleted.
        guard !path.split(separator: "/").contains(where: { $0 == ".." || $0 == "." }),
            !["/library/cloudstorage/", "/library/mobile documents/"].contains(where: {
                path.lowercased().hasPrefix(home.lowercased() + $0)
            }),
            let root = sureRoots(home: home).first(where: { path.hasPrefix($0) }),
            !linkOnTheWay(path, below: root)
        else { return false }
        return LaunchItems.isMissing(path)
    }

    /// How many chats with an AI assistant VS Code kept for the workspace, or nil when it kept none. Read from the
    /// workspace's own database and its `chatSessions` and `chatEditingSessions` folders: a session file counts unless the
    /// chat index (`chat.ChatSessionStore.index`) says it is empty. Older VS Code kept chats in the database only
    /// (`interactive.sessions`, `memento/interactive-session`). A database or folder it cannot read counts as one chat.
    static func chatCount(_ folder: String) -> Int? {
        var empty = Set<String>()
        var count = 0
        let db = folder + "/state.vscdb"
        // Only a backup left: the editor would bring it back, chats and all.
        if !Paths.exists(db), Paths.exists(db + ".backup") { return 1 }
        if Paths.exists(db) {
            // Opened immutable, the database never sees writes still in its logs: those may be chats.
            for log in ["-wal", "-journal"] {
                let size = (try? FileManager.default.attributesOfItem(atPath: db + log))?[.size] as? NSNumber
                if (size?.intValue ?? 0) > 0 { return 1 }
            }
            guard let values = databaseValues(db, keys: chatKeys) else { return 1 }
            empty = emptyChats(index: values["chat.ChatSessionStore.index"])
            count += oldChats(values["interactive.sessions"], history: values["memento/interactive-session"])
        }
        for name in ["chatSessions", "chatEditingSessions"] {
            let dir = folder + "/" + name
            guard Paths.exists(dir) else { continue }
            guard let entries = Dir.read(dir) else { return max(count, 1) }
            count +=
                entries.filter { e in
                    let id = e.name.split(separator: ".").first.map(String.init) ?? e.name
                    return !e.name.hasPrefix(".") && !empty.contains(id)
                }.count
        }
        return count > 0 ? count : nil
    }

    private static let chatKeys = ["chat.ChatSessionStore.index", "interactive.sessions", "memento/interactive-session"]

    /// The ids of sessions the chat index marks `"isEmpty": true`.
    static func emptyChats(index: String?) -> Set<String> {
        guard let index, let obj = try? JSONSerialization.jsonObject(with: Data(index.utf8)) as? [String: Any],
            let entries = obj["entries"] as? [String: Any]
        else { return [] }
        return Set(entries.compactMap { id, e in ((e as? [String: Any])?["isEmpty"] as? Bool) == true ? id : nil })
    }

    /// Chats older VS Code kept in the database: the sessions list, and the input history per assistant. A value that is
    /// there but not what we expect counts as one.
    static func oldChats(_ sessions: String?, history: String?) -> Int {
        var n = 0
        if let sessions {
            n += (try? JSONSerialization.jsonObject(with: Data(sessions.utf8)) as? [Any]).map(\.count) ?? 1
        }
        if let history {
            if let obj = try? JSONSerialization.jsonObject(with: Data(history.utf8)) as? [String: Any] {
                let lists = (obj["history"] as? [String: Any])?.values.compactMap { $0 as? [Any] } ?? []
                n += lists.contains { !$0.isEmpty } ? 1 : 0
            } else {
                n += 1
            }
        }
        return n
    }

    /// The values of `keys` in a VS Code state database (`ItemTable`), opened read-only and immutable so nothing is ever
    /// written beside it. nil when it cannot be read.
    static func databaseValues(_ file: String, keys: [String]) -> [String: String]? {
        guard var url = URLComponents(string: "file:") else { return nil }
        url.path = file
        url.queryItems = [URLQueryItem(name: "mode", value: "ro"), URLQueryItem(name: "immutable", value: "1")]
        guard let uri = url.string else { return nil }
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else { return nil }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let sql = "SELECT key, CAST(value AS TEXT) FROM ItemTable WHERE key IN (\(keys.map { _ in "?" }.joined(separator: ",")))"
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, key) in keys.enumerated() { sqlite3_bind_text(statement, Int32(i + 1), key, -1, transient) }
        var out: [String: String] = [:]
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                guard let k = sqlite3_column_text(statement, 0) else { continue }
                out[String(cString: k)] = sqlite3_column_text(statement, 1).map { String(cString: $0) } ?? ""
            case SQLITE_DONE: return out
            default: return nil
            }
        }
    }

    // MARK: Extension versions the editor no longer loads

    /// Folders in a VS Code-family `extensions` folder the editor no longer loads: listed in `.obsolete` (it replaced or
    /// uninstalled them and removes them on its next start), or listed by no profile while an older version than one a
    /// profile lists. The rule's own tier (`junk`) decides, so an open editor still holds them (`hot`). Every other folder is
    /// left out, an unlisted one with no listed version too: an editor may keep its list elsewhere. Params: `path` (the
    /// `extensions` folders), `profiles` (each one's `User/profiles` folder, in the same order; "" for none). When the
    /// profiles cannot all be read, only `.obsolete` counts.
    static func editorExtensions(_ rule: Rule, home: String, isolated: Bool) -> [Scanner.Candidate] {
        let roots = rule.paramList("path").map(Paths.expand)
        let profiles = rule.paramList("profiles").map { $0.isEmpty ? "" : Paths.expand($0) }
        var out: [Scanner.Candidate] = []
        for (i, root) in roots.enumerated() {
            if isolated && !root.hasPrefix(home + "/") { continue }
            guard let entries = Dir.read(root) else { continue }
            let obsolete = obsoleteFolders(root + "/.obsolete")
            // Every list the editor loads from this folder: the default profile's, then each other profile's.
            let main = root + "/extensions.json"
            var lists: [[InstalledExtension]]? = Paths.exists(main) ? installedExtensions(main).map { [$0] } : [[]]
            if i < profiles.count, !profiles[i].isEmpty, Paths.exists(profiles[i]) {
                if let ids = Dir.read(profiles[i]) {
                    for p in ids where p.isDir {
                        let file = profiles[i] + "/" + p.name + "/extensions.json"
                        guard Paths.exists(file) else { continue }
                        if let list = installedExtensions(file) { lists?.append(list) } else { lists = nil }
                    }
                } else {
                    lists = nil
                }
            } else if i >= profiles.count {
                lists = nil
            }
            let installed = (lists ?? []).flatMap { $0 }
            let inUse = Set(installed.map { $0.folder.lowercased() })
            for e in entries where e.isDir && !e.isSymlink && !e.name.hasPrefix(".") {
                let folder = e.name.lowercased()
                guard !inUse.contains(folder) else { continue }
                var v = Verdict(label: e.name)
                if obsolete.contains(e.name) {
                    v.reasons = ["the editor already replaced or uninstalled it (listed in .obsolete)"]
                } else if lists != nil, let older = olderThanListed(folder, installed) {
                    v.reasons = ["an older copy of \(older.id); the editor loads \(older.version)"]
                } else {
                    continue
                }
                out.append(Scanner.Candidate(path: root + "/" + e.name, rule: rule, fromEach: false, verdict: v))
            }
        }
        return out
    }

    /// The listed extension this folder is an older version of, or nil. The folder must be `<id>-<version>` or
    /// `<id>-<version>-<platform>`, and older than every listed version of that id.
    static func olderThanListed(_ folder: String, _ installed: [InstalledExtension]) -> InstalledExtension? {
        let same = installed.filter { folderVersion(folder, id: $0.id) != nil }
        guard let mine = same.first.flatMap({ folderVersion(folder, id: $0.id) }) else { return nil }
        let listed = same.compactMap { x in versionNumbers(x.version).map { (x, $0) } }
        guard !listed.isEmpty, listed.count == same.count, listed.allSatisfy({ mine.lexicographicallyPrecedes($0.1) }) else {
            return nil
        }
        return listed.max { $0.1.lexicographicallyPrecedes($1.1) }?.0
    }

    struct InstalledExtension: Equatable {
        var id: String
        var version: String
        var folder: String
    }

    /// What one `extensions.json` lists: the extensions the editor loads, each with the folder it loads it from. nil when
    /// it cannot be read whole: then nothing it may list can be called unused.
    static func installedExtensions(_ file: String) -> [InstalledExtension]? {
        guard let data = FileManager.default.contents(atPath: file),
            let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { return nil }
        let read: [InstalledExtension?] = list.map { x in
            guard let id = (x["identifier"] as? [String: Any])?["id"] as? String, !id.isEmpty else { return nil }
            let location = (x["location"] as? [String: Any])?["path"] as? String
            guard let folder = (x["relativeLocation"] as? String) ?? location.map({ ($0 as NSString).lastPathComponent }) else {
                return nil
            }
            return InstalledExtension(id: id, version: x["version"] as? String ?? "", folder: folder)
        }
        return read.contains(nil) ? nil : read.compactMap { $0 }
    }

    /// The version in `<id>-1.2.3` or `<id>-1.2.3-darwin-arm64` (lowercased folder name): exactly three numbers, then the end
    /// or a dash. nil for anything else, so `<id>-2-0.9.0` (another extension, `<id>-2`) is not this one's.
    static func folderVersion(_ folder: String, id: String) -> [Int]? {
        let prefix = id.lowercased() + "-"
        guard folder.hasPrefix(prefix) else { return nil }
        let rest = folder.dropFirst(prefix.count)
        let version = rest.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        guard let numbers = versionNumbers(String(version)), numbers.count == 3 else { return nil }
        return numbers
    }

    /// `1.2.3` as numbers; nil when a part is not a plain number that fits.
    static func versionNumbers(_ s: String) -> [Int]? {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.count <= 4 else { return nil }
        var out: [Int] = []
        for p in parts {
            guard !p.isEmpty, p.allSatisfy({ $0.isASCII && $0.isNumber }), p.count <= 9, let n = Int(p) else { return nil }
            out.append(n)
        }
        return out
    }

    /// The folders `.obsolete` marks (`{"<folder>": true, …}`); empty when missing or unreadable.
    static func obsoleteFolders(_ file: String) -> Set<String> {
        guard let data = FileManager.default.contents(atPath: file),
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [] }
        return Set(obj.compactMap { ($0.value as? Bool) == true ? $0.key : nil })
    }
}
