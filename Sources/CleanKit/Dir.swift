import Darwin
import Foundation

struct DirEntry: Sendable {
    var name: String
    var isDir: Bool
    var isSymlink: Bool
    /// A UNIX socket: a running program may listen on it (`KeepSafe.socketHold`).
    var isSocket = false
}

enum Dir {
    static func read(_ path: String) -> [DirEntry]? {
        Dataless.offline { list(path) }
    }

    /// `read` for a caller that is already in `Dataless.offline`: listing a folder in iCloud would download it.
    static func list(_ path: String) -> [DirEntry]? {
        guard let d = opendir(path) else { return nil }
        defer { closedir(d) }
        var out: [DirEntry] = []
        while let e = readdir(d) {
            let name = withUnsafePointer(to: &e.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(e.pointee.d_namlen) + 1) { String(cString: $0) }
            }
            if name == "." || name == ".." { continue }
            var isDir = e.pointee.d_type == UInt8(DT_DIR), isLink = e.pointee.d_type == UInt8(DT_LNK)
            var isSocket = e.pointee.d_type == UInt8(DT_SOCK)
            if e.pointee.d_type == UInt8(DT_UNKNOWN) {
                var st = stat()
                if lstat(path + "/" + name, &st) == 0 {
                    isDir = (st.st_mode & S_IFMT) == S_IFDIR
                    isLink = (st.st_mode & S_IFMT) == S_IFLNK
                    isSocket = (st.st_mode & S_IFMT) == S_IFSOCK
                }
            }
            out.append(DirEntry(name: name, isDir: isDir, isSymlink: isLink, isSocket: isSocket))
        }
        return out
    }

    static func mtime(_ path: String) -> Int64? {
        var st = stat()
        return lstat(path, &st) == 0 ? Int64(st.st_mtimespec.tv_sec) : nil
    }
}
