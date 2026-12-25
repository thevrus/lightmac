import CleanKit
import Foundation

public enum CatalogFiles {
    /// `groups.json`: `$CLM_CATALOG`, `Catalog/` next to the binary, or (debug builds) the source tree.
    public static func groups(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
        if let env = environment["CLM_CATALOG"], !env.isEmpty { return URL(fileURLWithPath: env) }
        return SourceTree.locate("Catalog/groups.json")
    }

    public static func sibling(_ name: String, environment: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
        guard let groups = groups(environment: environment) else { return nil }
        let url = groups.deletingLastPathComponent().appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
