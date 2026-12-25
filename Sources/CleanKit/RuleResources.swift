import Foundation

/// Where the rule packs live and whether all of them loaded, one answer for the app and `clm`: `$CLM_RULES`, next to the
/// binary, or (debug builds) the source tree.
public enum RuleResources {
    /// The packs a full install ships. A scan with one missing finds less and looks clean.
    public static let packs = ["poo", "clmfm", "ported"]

    /// `CLM_RULES`, when set and not empty. It may point at a single pack.
    public static var chosen: String? { ProcessInfo.processInfo.environment["CLM_RULES"].flatMap { $0.isEmpty ? nil : $0 } }

    /// The packs that must be there: none when `CLM_RULES` points at one pack.
    public static var required: [String] { chosen == nil ? packs : [] }

    /// The rules folder. Not found: the place it should be, so a message says what is missing.
    public static func folder(binary: String = SourceTree.binary) -> URL {
        if let chosen { return URL(fileURLWithPath: chosen) }
        return SourceTree.locate("Rules", binary: binary)
            ?? URL(fileURLWithPath: binary).resolvingSymlinksInPath().deletingLastPathComponent().appendingPathComponent("Rules")
    }

    /// Why the rules cannot be trusted, in short words, or nil when all of them loaded. `folder` is named when no rule
    /// loaded at all.
    public static func problem(_ catalog: Catalog, packs: [String] = required, folder: URL? = nil) -> String? {
        let loaded = Set(catalog.rules.map(\.pack))
        return catalog.problems.first ?? packs.first { !loaded.contains($0) }.map { "no rules from \($0)" }
            ?? (catalog.rules.isEmpty ? folder.map { "no rules in \($0.path)" } ?? "no rules found" : nil)
    }
}
