import Foundation

/// The repository this build came from, so `swift run` finds `Rules`, `Baseline` and `Catalog`.
/// Debug builds only: a release build holds no path of the Mac that built it, and reads only what ships beside it.
public enum SourceTree {
    #if DEBUG
        public static let root: URL? = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    #else
        public static let root: URL? = nil
    #endif

    /// The running program by its full path. Found through PATH, its first argument is a bare "clm", which names no folder.
    public static let binary = Bundle.main.executablePath ?? CommandLine.arguments.first ?? ""

    public static func locate(_ name: String, binary: String = binary) -> URL? {
        let beside = URL(fileURLWithPath: binary).resolvingSymlinksInPath().deletingLastPathComponent()
        return [beside, root].compactMap { $0?.appendingPathComponent(name) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }
}
