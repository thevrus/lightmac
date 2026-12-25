// Moving to the Trash and back. Nothing here deletes: an item is renamed into a Trash folder or out of it.
import CleanKit
import Darwin
import Foundation

public protocol TrashMover: Sendable {
    /// Moves the item into the Trash and returns where it landed.
    func trash(_ path: String) throws -> String
    /// The Trash folders an item could have landed in. Undo only takes items back out of these.
    var trashFolders: [String] { get }
}

/// The real Trash, through `FileManager.trashItem`: Finder shows the item and offers Put Back.
public struct FinderTrash: TrashMover {
    public init() {}
    public func trash(_ path: String) throws -> String {
        var out: NSURL?
        try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &out)
        guard let landed = out?.path else { throw ExecError("the Trash did not say where the item went") }
        return landed
    }
    public var trashFolders: [String] {
        FileManager.default.urls(for: .trashDirectory, in: .userDomainMask).map(\.path)
    }
}

/// A plain folder standing in for the Trash, for tests and `CLM_HOME` runs, so they never reach the real one.
public struct FolderTrash: TrashMover {
    public let folder: String
    public init(folder: String) { self.folder = folder }
    public var trashFolders: [String] { [folder] }
    public func trash(_ path: String) throws -> String {
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let name = (path as NSString).lastPathComponent
        for n in 1...10_000 {
            let to = folder + "/" + (n == 1 ? name : "\(name) \(n)")
            do {
                try moveWithoutReplacing(from: path, to: to)
                return to
            } catch let e as ExecError where e.code == EEXIST { continue }
        }
        throw ExecError("no free name in the Trash")
    }
}

/// Renames `from` to `to`, failing if anything is at `to` (atomic: `renamex_np` with `RENAME_EXCL`).
func moveWithoutReplacing(from: String, to: String) throws {
    guard renamex_np(from, to, UInt32(RENAME_EXCL)) != 0 else { return }
    throw ExecError(String(cString: strerror(errno)), code: errno)
}

public struct ExecError: Error, CustomStringConvertible, Sendable {
    public var description: String
    var code: Int32 = 0
    init(_ description: String, code: Int32 = 0) {
        self.description = description
        self.code = code
    }
}

// MARK: - Emptying the Trash (TrashPolicy)

/// How much of the Trash clmfm put there, from the journal, and how much is there in all.
public struct TrashUsage: Codable, Sendable, Equatable {
    public var fromClmfm: UInt64
    /// nil when the Trash cannot be read (macOS asks for Full Disk Access).
    public var total: UInt64?
    public var fromYou: UInt64? { total.map { $0 - min($0, fromClmfm) } }
}

protocol TrashEmptier: Sendable {
    /// Empties the whole Trash for good. Only ever called after the setting and a confirmation.
    func emptyTrash() throws
}

/// Asks Finder to empty the Trash, as its own menu command does. clmfm never deletes Trash items itself.
/// Not public: the only way to it is `TrashRemover.emptyTrash`, behind the setting and the confirmation.
struct FinderTrashEmptier: TrashEmptier {
    func emptyTrash() throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", "tell application \"Finder\" to empty trash"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw ExecError("Finder did not empty the Trash") }
    }
}

extension TrashRemover {
    /// Bytes in the Trash that clmfm moved there and that are still there, beside the Trash's total.
    public func trashUsage() -> TrashUsage {
        var ours: UInt64 = 0
        for m in (journal.ids() ?? []).compactMap({ journal.state($0) }).flatMap(\.pending) {
            if let st = lstatOf(m.trashed), UInt64(st.st_ino) == m.ino, st.st_dev == m.dev { ours += m.bytes }
        }
        var total: UInt64? = 0
        for folder in mover.trashFolders where lstatOf(folder) != nil {
            let m = Walker.measure(folder)
            total = m.errors > 0 || (try? FileManager.default.contentsOfDirectory(atPath: folder)) == nil ? nil : total.map { $0 + m.bytes }
        }
        return TrashUsage(fromClmfm: ours, total: total)
    }

    /// How many of LightMac's moves from the last `days` days are still in the Trash, leaving out removal `except`.
    /// Undo brings these back only until the Trash is emptied.
    public func recentInTrash(except: String? = nil, days: Int = TrashPolicy.recentDays, now: Date = Date()) -> Int {
        let since = now.addingTimeInterval(-Double(days) * 86_400)
        var n = 0
        for id in journal.ids() ?? [] where id != except {
            guard let state = journal.state(id), state.date >= since else { continue }
            for m in state.pending {
                if let st = lstatOf(m.trashed), UInt64(st.st_ino) == m.ino, st.st_dev == m.dev { n += 1 }
            }
        }
        return n
    }

    /// Empties the Trash when the user's setting asks for it and they confirmed. Returns why not, or nil when done.
    /// "Only items older than N days" is refused: Finder can only empty the whole Trash, and clmfm deletes nothing itself.
    public func emptyTrash(_ policy: TrashPolicy, confirmed: Bool) throws -> String? {
        try emptyTrash(policy, confirmed: confirmed, with: FinderTrashEmptier())
    }

    func emptyTrash(_ policy: TrashPolicy, confirmed: Bool, with emptier: TrashEmptier) throws -> String? {
        guard policy.emptyWhenCleaning else { return "Empty Trash when cleaning is off" }
        guard confirmed else { return "not confirmed" }
        guard policy.olderThanDays == nil else { return "emptying only older items is not supported yet" }
        if let clean = policy.afterClean {
            let recent = recentInTrash(except: clean)
            if recent > 0 {
                return "it holds \(recent == 1 ? "1 item" : "\(recent) items") LightMac moved in the last "
                    + "\(TrashPolicy.recentDays) days, and Undo still works for them"
            }
        }
        try emptier.emptyTrash()
        return nil
    }
}
