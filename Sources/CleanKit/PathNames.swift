// How a path is named on disk and how two paths compare: the small helpers every module used to copy.
import Darwin
import Foundation

extension Paths {
    /// The path with every symlink followed (`realpath(3)`), or nil when that fails (missing, or a folder on the way
    /// cannot be read).
    public static func real(_ path: String) -> String? {
        guard let p = realpath(path, nil) else { return nil }
        defer { free(p) }
        return String(cString: p)
    }

    public static func resolved(_ path: String) -> String { real(path) ?? path }

    /// The path as `URL.resolvingSymlinksInPath` gives it: links followed as far as they exist, `.` and `..` taken out,
    /// and a leading `/private` dropped where the short form names the same place (`/private/var` is `/var`). Unlike
    /// `real`, it never fails.
    public static func urlResolved(_ path: String) -> String { URL(fileURLWithPath: path).resolvingSymlinksInPath().path }

    /// One spelling for names that are the same file on a case-insensitive, normalization-insensitive disk.
    public static func fold(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased() }

    /// `path` is below `folder`, not `folder` itself. Everything but `/` is inside `/`.
    public static func isInside(_ path: String, _ folder: String) -> Bool {
        path.hasPrefix(folder == "/" ? "/" : folder + "/") && path != folder
    }

    /// `path` is `folder` or below it, by the words alone (`folder` is not trimmed: `/` holds only itself).
    public static func isAtOrInside(_ path: String, _ folder: String) -> Bool { path == folder || path.hasPrefix(folder + "/") }

    public static func isIn(_ folders: Set<String>, _ path: String) -> Bool {
        guard !folders.isEmpty else { return false }
        var p = path
        while p.count > 1 {
            if folders.contains(p) { return true }
            let up = (p as NSString).deletingLastPathComponent
            if up == p { return false }
            p = up
        }
        return false
    }
}
