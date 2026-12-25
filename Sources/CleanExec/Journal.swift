// The record of every removal: one file per removal, one JSON line per event, each line fsynced before the
// next step. The planned paths are written before the first move and an `intent` line before each
// move, so a crash at any point leaves a record undo can read.
import CleanKit
import Darwin
import Foundation

struct JournalLine: Codable, Sendable {
    enum Kind: String, Codable, Sendable { case begin, intent, moved, refused, end, restored, undone }
    var t: Kind
    var id: String?
    var date: Double?
    var planned: [String]?
    var path: String?
    var trashed: String?
    var bytes: UInt64?
    var dev: Int32?
    var ino: UInt64?
    var reason: String?
}

/// One item as the journal knows it: where it was, where it went, and which file it is (device and inode).
struct JournalMove: Sendable, Equatable {
    var original: String
    var trashed: String
    var bytes: UInt64
    var dev: Int32
    var ino: UInt64
}

/// What a journal file says happened, whether the removal finished or was cut short.
struct JournalState: Sendable {
    var id = ""
    var date = Date(timeIntervalSince1970: 0)
    var moved: [JournalMove] = []
    var refused: [Refusal] = []
    var restored = Set<String>()
    /// Moves that were announced but never recorded: the process stopped in between. `trashed` is unknown.
    var unrecorded: [JournalMove] = []
    var complete = false
    var undone = false

    var pending: [JournalMove] { moved.filter { !restored.contains($0.original) } }
    var record: RemovalRecord {
        RemovalRecord(
            id: id, date: date, moved: moved.map { MovedItem(original: $0.original, trashed: $0.trashed, bytes: $0.bytes) },
            refused: refused, undone: undone)
    }

    init?(_ lines: [JournalLine]) {
        guard let first = lines.first, first.t == .begin, let id = first.id else { return nil }
        self.id = id
        date = Date(timeIntervalSince1970: first.date ?? 0)
        var intents: [JournalMove] = []
        for l in lines.dropFirst() {
            let move = JournalMove(original: l.path ?? "", trashed: l.trashed ?? "", bytes: l.bytes ?? 0, dev: l.dev ?? 0, ino: l.ino ?? 0)
            switch l.t {
            case .begin: break
            case .intent: intents.append(move)
            case .moved: moved.append(move)
            case .refused: refused.append(Refusal(path: move.original, reason: l.reason ?? ""))
            case .restored: restored.insert(move.original)
            case .end: complete = true
            case .undone: undone = true
            }
        }
        let settled = Set(moved.map(\.original)).union(refused.map(\.path)).union(restored)
        unrecorded = intents.filter { !settled.contains($0.original) }
    }
}

struct Journal: Sendable {
    let dir: String
    var lockWait = 2.0

    /// The file of a removal. Ids are plain words, so an id can never name a file elsewhere.
    func file(_ id: String) -> String? {
        let plain = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-".utf8)
        let ok = !id.isEmpty && id.utf8.allSatisfy(plain.contains)
        return ok ? dir + "/" + id + ".jsonl" : nil
    }

    /// Writes one line and waits until it is on disk. Throws when it cannot: then nothing may move.
    func append(_ id: String, _ line: JournalLine, create: Bool = false) throws {
        guard let path = file(id) else { throw ExecError("bad removal id") }
        if create {
            try FileManager.default.createDirectory(
                atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        let fd = open(path, O_RDWR | O_APPEND | O_NOFOLLOW | (create ? O_CREAT | O_EXCL : 0), 0o600)
        guard fd >= 0 else { throw ExecError("cannot write the journal: \(String(cString: strerror(errno)))") }
        defer { close(fd) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(line)
        data.append(0x0A)
        // A line cut short by a crash must not swallow the next one.
        var last: UInt8 = 0x0A
        let size = lseek(fd, 0, SEEK_END)
        if size > 0, pread(fd, &last, 1, size - 1) == 1, last != 0x0A { data.insert(0x0A, at: 0) }
        let wrote = data.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        // F_FULLFSYNC reaches the disk itself; plain fsync on macOS stops at the drive's cache.
        guard wrote == data.count, fcntl(fd, F_FULLFSYNC) == 0 || fsync(fd) == 0 else {
            throw ExecError("cannot write the journal: \(String(cString: strerror(errno)))")
        }
        // A new file is only safe once its folder is on disk too.
        if create, case let d = open(dir, O_RDONLY), d >= 0 {
            _ = fcntl(d, F_FULLFSYNC)
            close(d)
        }
    }

    /// Runs `body` while holding the journal folder's lock, so two processes never move or undo at once.
    func locked<T>(_ body: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let fd = open(dir, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { throw ExecError("cannot open the journal folder: \(String(cString: strerror(errno)))") }
        defer { close(fd) }
        // Never waits for good: a short retry, then a plain answer the caller can show.
        let deadline = Date().addingTimeInterval(lockWait)
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK || errno == EINTR else {
                throw ExecError("cannot lock the journal: \(String(cString: strerror(errno)))")
            }
            guard Date() < deadline else { throw ExecError("another clean is running") }
            usleep(50_000)
        }
        return try body()
    }

    func state(_ id: String) -> JournalState? {
        guard let path = file(id), let data = FileManager.default.contents(atPath: path) else { return nil }
        let decoder = JSONDecoder()
        return JournalState(data.split(separator: 0x0A).compactMap { try? decoder.decode(JournalLine.self, from: $0) })
    }

    /// The records' ids. A folder that is not there yet holds none; nil when it is there but cannot be read,
    /// so a caller never says "nothing moved" about a journal it could not open.
    func ids() -> [String]? {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else {
            var st = stat()
            return lstat(dir, &st) != 0 && errno == ENOENT ? [] : nil
        }
        return names.filter { $0.hasSuffix(".jsonl") }.map { String($0.dropLast(6)) }
    }
}
