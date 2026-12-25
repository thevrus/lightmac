// One level of a folder with the size of everything under each item, for the Analyze screen. Read-only.
import Darwin
import Foundation

public struct FolderEntry: Sendable, Equatable, Identifiable {
    public var id: String { path }
    public var path: String
    public var name: String
    public var isFolder: Bool
    public var bytes: UInt64
    public var partial: Bool
    public init(path: String, name: String, isFolder: Bool, bytes: UInt64, partial: Bool = false) {
        self.path = path
        self.name = name
        self.isFolder = isFolder
        self.bytes = bytes
        self.partial = partial
    }
}

public enum FolderMap {
    /// Other volumes and the system's own views of this one: never part of "Whole disk".
    static let outside: Set<String> = ["/Volumes", "/dev", "/net", "/home", "/cores", "/.vol", "/.nofollow", "/.resolve"]

    /// The items directly inside `folder`, not yet measured. Symbolic links are left out: their data is elsewhere.
    /// Nil when the folder cannot be opened.
    public static func list(_ folder: String) -> [FolderEntry]? {
        // A folder in iCloud fails to list rather than downloading its listing.
        guard let names = Dataless.offline({ try? FileManager.default.contentsOfDirectory(atPath: folder) }) else { return nil }
        return names.compactMap { name in
            let path = folder == "/" ? "/" + name : folder + "/" + name
            guard !outside.contains(path) else { return nil }
            var st = stat()
            guard lstat(path, &st) == 0 else { return nil }
            switch st.st_mode & S_IFMT {
            case S_IFDIR: return FolderEntry(path: path, name: name, isFolder: true, bytes: 0)
            case S_IFREG: return FolderEntry(path: path, name: name, isFolder: false, bytes: UInt64(max(0, st.st_blocks)) * 512)
            default: return nil
            }
        }
    }

    /// Hands on the files at once, then each folder as soon as its size is known. Starts no new folder once cancelled.
    public static func measure(_ entries: [FolderEntry], batch: @escaping @Sendable ([FolderEntry]) -> Void) async {
        let files = entries.filter { !$0.isFolder }
        if !files.isEmpty { batch(files) }
        let folders = entries.filter(\.isFolder)
        // The walker already uses every core inside one folder; a few at once keeps small ones from waiting on a big one.
        await withTaskGroup(of: Void.self) { group in
            var next = folders.makeIterator()
            let start = { (group: inout TaskGroup<Void>) in
                guard !Task.isCancelled, let folder = next.next() else { return }
                group.addTask(priority: .userInitiated) {
                    let m = Walker.measure(folder.path)
                    var done = folder
                    done.bytes = m.bytes
                    done.partial = m.errors > 0
                    batch([done])
                }
            }
            for _ in 0..<3 { start(&group) }
            while await group.next() != nil { start(&group) }
        }
    }
}
