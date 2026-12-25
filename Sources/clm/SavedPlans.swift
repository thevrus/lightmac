import CleanKit
import CryptoKit
import Darwin
import Foundation

/// A plan a command showed, kept so that the same command with `--yes --approved <id>` can do that and nothing more.
/// `clean` was the first: a file an older `clm` wrote has only its fields, so every newer one has a default.
struct SavedPlan: Codable {
    /// What an item looked like on disk when it was shown: the same facts the executor compares right before a move.
    struct Look: Codable, Equatable {
        var dev: Int32, ino: UInt64, mode: UInt16, size: Int64, mtime: Int64, mtimeNanos: Int
        var measure: Measure

        init?(_ path: String) {
            var st = stat()
            guard lstat(path, &st) == 0 else { return nil }
            (dev, ino, mode, size) = (st.st_dev, st.st_ino, st.st_mode, st.st_size)
            (mtime, mtimeNanos) = (Int64(st.st_mtimespec.tv_sec), st.st_mtimespec.tv_nsec)
            measure = Walker.measure(path)
        }
    }
    struct Entry: Codable {
        var path: String
        /// As shown to the user: the scan's numbers.
        var bytes: UInt64, newest: Int64
        var look: Look?
    }
    /// What a plan that moves no files acts on: an app or a service, and what was true of it when it was shown.
    struct Subject: Codable, Equatable {
        var id: String
        var facts: [String: String]
    }

    /// Makes two equal plans two approvals.
    var nonce = UUID()
    var created = Date()
    /// The action's name in `ActionList`. A plan belongs to one command.
    var kind = "clean"
    /// Which cleaning plan. Only a `clean` has one.
    var plan: Plan?
    var arguments: [String] = []
    var pick: [String] = []
    /// With `--recent`: judged again by the same rules when it runs.
    var recent = false
    var items: [Entry] = []
    var subjects: [Subject] = []
    var notes: [String] = []

    /// A plan that moves files: what each item looked like when it was shown binds the id. `plan` is a `clean`'s, or with
    /// `kind` "free" and the target in `arguments`, a `free`'s; nil for every other command.
    init(plan: Plan?, pick: [String], items: [Item], kind: String = "clean", arguments: [String] = [], recent: Bool = false) {
        self.kind = kind
        self.recent = recent
        self.plan = plan
        self.pick = pick
        self.arguments = arguments
        self.items = items.map { Entry(path: $0.path, bytes: $0.bytes, newest: $0.measure.newest, look: Look($0.path)) }
    }

    init(kind: String, arguments: [String], subjects: [Subject], notes: [String]) {
        self.kind = kind
        self.arguments = arguments
        self.subjects = subjects
        self.notes = notes
    }

    /// A yes counts for an hour.
    var isFresh: Bool { (0...PlanStore.lifetime).contains(Date().timeIntervalSince(created)) }

    /// How a `clm` before `kind` marked a `free` plan.
    private enum LegacyOrigin: Decodable {
        case clean
        case free(target: UInt64)
    }
    private enum LegacyKeys: String, CodingKey { case origin }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        nonce = try c.decode(UUID.self, forKey: .nonce)
        created = try c.decode(Date.self, forKey: .created)
        plan = try c.decodeIfPresent(Plan.self, forKey: .plan)
        arguments = try c.decodeIfPresent([String].self, forKey: .arguments) ?? []
        if let kind = try c.decodeIfPresent(String.self, forKey: .kind) {
            self.kind = kind
        } else if case .free(let target)? = try decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent(
            LegacyOrigin.self, forKey: .origin)
        {
            (kind, arguments) = ("free", [String(target)])
        }
        pick = try c.decodeIfPresent([String].self, forKey: .pick) ?? []
        recent = try c.decodeIfPresent(Bool.self, forKey: .recent) ?? false
        items = try c.decodeIfPresent([Entry].self, forKey: .items) ?? []
        subjects = try c.decodeIfPresent([Subject].self, forKey: .subjects) ?? []
        notes = try c.decodeIfPresent([String].self, forKey: .notes) ?? []
    }

    /// Splits the plan made now by what was approved. Every approved item is in `go` or in `failed`.
    func compare(_ now: RemovalPlan) -> (go: [Item], failed: [Refusal], skipped: [Refusal]) {
        let planned = Dictionary(now.items.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        let refused = Dictionary(now.refused.map { ($0.path, $0.reason) }, uniquingKeysWith: { a, _ in a })
        var go: [Item] = []
        var failed: [Refusal] = []
        for old in items {
            let look = Look(old.path)
            if let item = planned[old.path], look != nil, look == old.look, item.bytes <= old.bytes, item.measure.newest <= old.newest {
                go.append(item)
                continue
            }
            let why: String
            if look == nil {
                why = "no longer there"
            } else if planned[old.path] != nil {
                why = "changed since the plan was shown"
            } else if let outer = now.items.first(where: { old.path.hasPrefix($0.path + "/") }) {
                why = "now part of \(Paths.tilde(outer.path)), which was not in the approved plan"
            } else {
                why = refused[old.path] ?? "no longer in the plan"
            }
            failed.append(Refusal(path: old.path, reason: why))
        }
        let approved = Set(items.map(\.path))
        let skipped = now.items.filter { !approved.contains($0.path) }.map { Refusal(path: $0.path, reason: "not in the approved plan") }
        return (go, failed, skipped)
    }
}

/// The last few plans shown, in `clean-plans.json` beside the ignore list. A plan's id is the hash of its saved text, so
/// an edited plan no longer answers to the id the user approved. Each id works once.
struct PlanStore {
    static let lifetime: TimeInterval = 3600
    static let kept = 20

    let url = IgnoreList.url().deletingLastPathComponent().appendingPathComponent("clean-plans.json")

    private struct File: Codable { var plans: [String] = [] }

    static func id(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    func save(_ plan: SavedPlan) throws -> String {
        let text = String(decoding: try JSONEncoder().encode(plan), as: UTF8.self)
        try change { $0 = Array(($0 + [text]).suffix(Self.kept)) }
        return Self.id(text)
    }

    /// The plan with this id, or a refusal (exit 2) when it is unknown, altered, used or too old.
    /// So is one that another command made: the user said yes to that, not to this. Loading never spends the id.
    /// `again` is the way back to a new plan; it defaults to the command's own `--dry-run --json`.
    func load(_ id: String, kind: String, again: String? = nil) throws -> SavedPlan {
        let again = again ?? Self.again(kind)
        guard let plan = find(id) else { throw Self.unknown(id, kind, again) }
        guard plan.kind == kind else {
            let maker = ActionList.all.first { $0.name == plan.kind }?.command.joined(separator: " ") ?? plan.kind
            throw CLIError.refused("This plan was made by `clm \(maker)`. Nothing \(Self.verb(kind)). \(again)")
        }
        guard plan.isFresh else {
            throw CLIError.refused("The approved plan is more than an hour old. Nothing \(Self.verb(kind)). \(again)")
        }
        return plan
    }

    private func find(_ id: String) -> SavedPlan? {
        guard let text = read().plans.first(where: { Self.id($0) == id }) else { return nil }
        return try? JSONDecoder().decode(SavedPlan.self, from: Data(text.utf8))
    }

    /// Takes the id out of use. Refuses when another run already has it.
    func use(_ id: String, kind: String, again: String? = nil) throws {
        try change { plans in
            guard let i = plans.firstIndex(where: { Self.id($0) == id }) else {
                throw Self.unknown(id, kind, again ?? Self.again(kind))
            }
            plans.remove(at: i)
        }
    }

    static func again(_ kind: String) -> String {
        let a = ActionList.all.first { $0.name == kind }
        let words = (a?.command ?? [kind]).joined(separator: " ")
        return "Run `clm \(words) --dry-run --json` again and show the user the new plan."
    }
    /// What did not happen, in a refusal.
    private static func verb(_ kind: String) -> String {
        ActionList.all.first { $0.name == kind }?.removes == true ? "moved" : "changed"
    }
    private static func unknown(_ id: String, _ kind: String, _ again: String) -> CLIError {
        .refused(
            "No saved plan has the id \"\(id)\": it was never made here, was already used, or was changed. Nothing \(verb(kind)). "
                + again)
    }

    private func read() -> File {
        (try? JSONDecoder().decode(File.self, from: Data(contentsOf: url))) ?? File()
    }

    private func change(_ edit: (inout [String]) throws -> Void) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // One writer at a time, with the lock the ignore list uses.
        let lock = open(dir.path, O_RDONLY)
        guard lock >= 0, flock(lock, LOCK_EX) == 0 else { throw CLIError.failed("Cannot lock \(dir.path) to save the plan.") }
        defer { close(lock) }
        var file = read()
        try edit(&file.plans)
        // Owner-only from the first byte: it lists what is in the user's home.
        let mask = umask(0o077)
        defer { umask(mask) }
        try JSONEncoder().encode(file).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
