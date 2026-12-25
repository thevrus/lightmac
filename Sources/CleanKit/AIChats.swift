// Chats that AI coding tools keep, listed only after the user picks an age. Never opened: only names, sizes and
// dates are read, through the Walker with iCloud downloads off. Paths checked against each tool's docs on 2026-12-13
// (code.claude.com/docs/en/claude-directory; Codex and Cursor do not document theirs).
import Darwin
import Foundation

/// How old a chat must be before it is listed. The page starts at "Don't list" until an age is picked there
/// or in Settings, and never lists one written in the last 30 days: recent chats get resumed.
public enum ChatAge: Int, CaseIterable, Sendable, Identifiable {
    case none = 0, days30 = 30, days90 = 90, months6 = 182, year = 365

    public var id: Int { rawValue }
    /// The smallest age there is. Anything newer is never offered.
    public static let floorDays = 30

    public var title: String {
        switch self {
        case .none: "Don't list"
        default: "Older than \(phrase)"
        }
    }

    public var phrase: String {
        switch self {
        case .none: ""
        case .days30: "30 days"
        case .days90: "90 days"
        case .months6: "6 months"
        case .year: "1 year"
        }
    }

    /// Seconds since 1970 before which a chat counts as old. Nil: list nothing.
    public func cutoff(now: Date) -> Int64? {
        guard self != .none else { return nil }
        return Int64(now.timeIntervalSince1970) - Int64(max(rawValue, Self.floorDays)) * 86_400
    }
}

public enum ChatSource: String, CaseIterable, Sendable {
    case claudeCode, claudeApp, codex, cursor

    public var title: String {
        switch self {
        case .claudeCode: "Claude Code chats"
        case .claudeApp: "Claude app sessions"
        case .codex: "Codex chats"
        case .cursor: "Cursor saved transcripts"
        }
    }
}

/// One chat: its transcript plus what belongs to it alone (Claude Code's folder of the same id).
public struct ChatUnit: Sendable, Equatable, Identifiable {
    public var id: String { paths[0] }
    public var source: ChatSource
    /// The transcript first, then what goes with it.
    public var paths: [String]
    public var bytes: UInt64
    /// Newest change of anything in it, seconds since 1970.
    public var newest: Int64

    public init(source: ChatSource, paths: [String], bytes: UInt64, newest: Int64) {
        self.source = source
        self.paths = paths
        self.bytes = bytes
        self.newest = newest
    }
}

/// What one tool keeps, before any age is picked.
public struct ChatList: Sendable, Equatable {
    public var source: ChatSource
    public var units: [ChatUnit]
    /// Chats only in iCloud: never read, never listed, only counted.
    public var inCloud: Int
    /// Some folder could not be read, so the list may be short.
    public var partial: Bool

    public init(source: ChatSource, units: [ChatUnit] = [], inCloud: Int = 0, partial: Bool = false) {
        self.source = source
        self.units = units
        self.inCloud = inCloud
        self.partial = partial
    }

    public var bytes: UInt64 { units.reduce(0) { $0 + $1.bytes } }

    /// The chats older than `age`. Empty for "Don't list".
    public func older(than age: ChatAge, now: Date) -> [ChatUnit] {
        guard let cutoff = age.cutoff(now: now) else { return [] }
        return units.filter { $0.newest > 0 && $0.newest < cutoff }
    }

    /// Kept, with the reason: chats newer than the age picked.
    public func newer(than age: ChatAge, now: Date) -> [ChatUnit] {
        guard let cutoff = age.cutoff(now: now) else { return [] }
        return units.filter { !($0.newest > 0 && $0.newest < cutoff) }
    }
}

/// Finds the chats of Claude Code, the Claude app, Codex and Cursor under one home.
public struct AIChats: Sendable {
    public var home: String

    public init(home: String = Paths.home) { self.home = home }

    /// Claude Code's config folders: `~/.claude` and any `~/.claude-*` (`CLAUDE_CONFIG_DIR`) that has `projects/`.
    public func claudeConfigDirs() -> [String] { ToolPlaces.claudeConfigDirs(home: home) }

    public func read() -> [ChatList] {
        Dataless.offline {
            [
                measure(.claudeCode, claudeCodeGroups()),
                measure(.claudeApp, claudeAppSessions()),
                measure(.codex, codexRollouts()),
                measure(.cursor, cursorTranscripts()),
            ]
        }
    }

    // MARK: Where each tool keeps them

    var claudeAppRoots: [String] {
        let support = home + "/Library/Application Support/Claude"
        return [support + "/claude-code-sessions", support + "/local-agent-mode-sessions"]
    }

    /// `<root>/<account>/<org>/local_<id>` and `local_<id>.json` beside it, one chat per id. Account and org folders
    /// are ids too; anything else there (`skills-plugin/`, `cowork_plugins/`, settings, caches) stays.
    func claudeAppSessions() -> [[String]] {
        var out: [[String]] = []
        for root in claudeAppRoots {
            for account in Dir.read(root) ?? [] where account.isDir && !account.isSymlink && Self.isSessionID(account.name) {
                let a = root + "/" + account.name
                for org in Dir.read(a) ?? [] where org.isDir && !org.isSymlink && Self.isSessionID(org.name) {
                    let folder = a + "/" + org.name
                    var byID: [String: [String]] = [:]
                    for e in Dir.read(folder) ?? [] where !e.isSymlink && e.name.hasPrefix("local_") {
                        let id = String(e.name.dropFirst(6))
                        if e.isDir, Self.isSessionID(id) {
                            byID[id, default: []].append(folder + "/" + e.name)
                        } else if !e.isDir, id.hasSuffix(".json"), Self.isSessionID(String(id.dropLast(5))) {
                            byID[String(id.dropLast(5)), default: []].append(folder + "/" + e.name)
                        }
                    }
                    out += byID.values.map { $0.sorted() }
                }
            }
        }
        return out.sorted { $0[0] < $1[0] }
    }

    /// `projects/<project>/<id>.jsonl` with its variants (`<id>.orphaned-….jsonl`, `<id>.jsonl.superseded-…`) and
    /// the folder `<id>/` beside it (subagents, tool results). Only session ids: `memory/` and anything else stays.
    func claudeCodeGroups() -> [[String]] {
        var out: [[String]] = []
        for config in claudeConfigDirs() {
            let projects = config + "/projects"
            for p in Dir.read(projects) ?? [] where p.isDir && !p.name.hasPrefix(".") {
                let folder = projects + "/" + p.name
                var byID: [String: [String]] = [:]
                var transcripts = Set<String>()
                for e in Dir.read(folder) ?? [] where !e.isSymlink {
                    if e.isDir {
                        if Self.isSessionID(e.name) { byID[e.name, default: []].append(folder + "/" + e.name) }
                    } else if let id = Self.transcriptID(e.name) {
                        byID[id, default: []].append(folder + "/" + e.name)
                        if e.name == id + ".jsonl" { transcripts.insert(id) }
                    }
                }
                // A folder with no transcript of its id is not a chat this page knows: it stays.
                for (id, paths) in byID where transcripts.contains(id) {
                    let main = folder + "/" + id + ".jsonl"
                    out.append([main] + paths.filter { $0 != main }.sorted())
                }
            }
        }
        return out.sorted { $0[0] < $1[0] }
    }

    /// `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl` and the same under `archived_sessions`. Never a database.
    func codexRollouts() -> [[String]] {
        var out: [[String]] = []
        func visit(_ dir: String, depth: Int) {
            guard depth <= 4 else { return }
            for e in Dir.read(dir) ?? [] where !e.name.hasPrefix(".") && !e.isSymlink {
                let p = dir + "/" + e.name
                if e.isDir {
                    // A folder only in iCloud is never listed: it is counted as one chat that was not read.
                    if Self.inCloud(p) { out.append([p]) } else { visit(p, depth: depth + 1) }
                } else if e.name.hasPrefix("rollout-"), e.name.hasSuffix(".jsonl") {
                    out.append([p])
                }
            }
        }
        visit(home + "/.codex/sessions", depth: 0)
        visit(home + "/.codex/archived_sessions", depth: 0)
        return out.sorted { $0[0] < $1[0] }
    }

    /// `~/.cursor/chats/<workspace>/<chat>` and `~/.cursor/projects/<project>/agent-transcripts/<chat>`. A root that
    /// is a link (to a synced folder, another disk) is not read: what it points at is not Cursor's own.
    func cursorTranscripts() -> [[String]] {
        var out: [[String]] = []
        let cursor = home + "/.cursor"
        guard !Paths.isSymlink(cursor) else { return [] }
        let chats = cursor + "/chats"
        for w in (Paths.isSymlink(chats) ? [] : Dir.read(chats) ?? []) where !w.name.hasPrefix(".") && !w.isSymlink {
            let p = chats + "/" + w.name
            if w.isDir && !Self.inCloud(p) {
                out += children(of: [p])
            } else {
                out.append([p])
            }
        }
        let projects = cursor + "/projects"
        for p in (Paths.isSymlink(projects) ? [] : Dir.read(projects) ?? []) where p.isDir && !p.isSymlink && !p.name.hasPrefix(".") {
            let root = projects + "/" + p.name + "/agent-transcripts"
            if !Paths.isSymlink(root) { out += children(of: [root]) }
        }
        return out.sorted { $0[0] < $1[0] }
    }

    func children(of roots: [String]) -> [[String]] {
        roots.flatMap { root in (Dir.read(root) ?? []).filter { !$0.name.hasPrefix(".") && !$0.isSymlink }.map { [root + "/" + $0.name] } }
    }

    // MARK: Sizes and dates

    /// One parallel walk over every path. A chat with a part only in iCloud is counted, never listed; one with a
    /// part that could not be read is left out, and the list says it may be short.
    func measure(_ source: ChatSource, _ groups: [[String]]) -> ChatList {
        let flat = groups.flatMap { $0 }
        let measures = flat.isEmpty ? [] : Walk().run(flat)
        var out = ChatList(source: source)
        var i = 0
        for group in groups {
            let parts = measures[i..<(i + group.count)]
            i += group.count
            if parts.contains(where: { $0.inCloud > 0 }) || group.contains(where: Self.fileInCloud) {
                out.inCloud += 1
            } else if parts.contains(where: { $0.errors > 0 }) {
                out.partial = true
            } else {
                out.units.append(
                    ChatUnit(
                        source: source, paths: group, bytes: parts.reduce(0) { $0 + $1.bytes },
                        newest: parts.map(\.newest).max() ?? 0))
            }
        }
        return out
    }

    /// A file (not a folder) whose contents are only in iCloud. The walker marks only folders.
    static func fileInCloud(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0 && (st.st_mode & S_IFMT) == S_IFREG && st.st_flags & (Dataless.flag | Dataless.testFlag) != 0
    }

    /// A file or folder only in iCloud, by the same bit the walker reads.
    static func inCloud(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0 && st.st_flags & (Dataless.flag | Dataless.testFlag) != 0
    }

    // MARK: Names

    /// A Claude Code session id: a UUID, `8-4-4-4-12` hex digits.
    static func isSessionID(_ name: String) -> Bool {
        let parts = name.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.map(\.count) == [8, 4, 4, 4, 12] else { return false }
        return parts.allSatisfy { $0.allSatisfy(\.isHexDigit) }
    }

    /// The session a transcript file belongs to: `<id>.jsonl`, `<id>.orphaned-….jsonl`, `<id>.jsonl.superseded-…`.
    static func transcriptID(_ name: String) -> String? {
        guard name.count > 36 else { return nil }
        let id = String(name.prefix(36))
        let rest = name.dropFirst(36)
        guard isSessionID(id), rest.hasPrefix("."), rest.hasSuffix(".jsonl") || rest.contains(".jsonl.") else { return nil }
        return id
    }
}
