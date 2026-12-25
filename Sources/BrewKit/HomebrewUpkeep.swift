import Foundation

/// The state of Homebrew itself. Reads only.
public struct HomebrewUpkeep: Codable, Sendable, Equatable {
    /// A package Homebrew is dropping or has dropped.
    public struct Retired: Codable, Sendable, Equatable {
        public enum State: String, Codable, Sendable {
            /// Still works and still updates, for now.
            case deprecated
            /// No more updates, and it cannot be installed again.
            case disabled
        }
        public var name: String
        public var isCask: Bool
        public var state: State
        /// When it reached this state (`2026-10-30`).
        public var date: String?
        /// When a deprecated package will be disabled, if Homebrew says.
        public var disabledOn: String?
        /// Homebrew's own word for why, such as `unmaintained`.
        public var reason: String?
        public var replacement: String?
    }

    public var version: String
    public var prefix: String
    public var formulae: Int
    /// Formulae the user asked for; the others came along as dependencies.
    public var formulaeOnRequest: Int
    public var casks: Int
    public var outdatedFormulae: [OutdatedPackage]
    public var retired: [Retired]
    /// What `brew cleanup` would free, as brew rounds it. Nil when it could not be read.
    public var cleanupBytes: UInt64?

    public static func read(
        _ homebrew: Homebrew, baseEnvironment: [String: String] = ProcessInfo.processInfo.environment
    ) async throws -> HomebrewUpkeep {
        let query = HomebrewQuery(homebrew: homebrew, baseEnvironment: baseEnvironment)
        async let version = query.output(["--version"])
        async let installed = query.output(["info", "--json=v2", "--installed"])
        async let outdated = query.outdatedFormulae()
        // `-n` only lists.
        async let cleanup = try? query.output(["cleanup", "-n"])

        let inventory = try Inventory(await installed)
        return try await HomebrewUpkeep(
            version: parseVersion(version), prefix: homebrew.prefix.path, formulae: inventory.formulae,
            formulaeOnRequest: inventory.onRequest, casks: inventory.casks, outdatedFormulae: outdated, retired: inventory.retired,
            cleanupBytes: cleanup.flatMap(parseCleanup))
    }

    /// `Homebrew 7.0.20-18-g747e68a` → `7.0.20-18-g747e68a`.
    static func parseVersion(_ data: Data) -> String {
        let line = String(decoding: data, as: UTF8.self).split(separator: "\n").first.map(String.init) ?? ""
        return line.hasPrefix("Homebrew ") ? String(line.dropFirst(9)) : line
    }

    /// `This operation would free approximately 1.9GB of disk space.` Homebrew counts in thousands.
    /// With nothing to clean it prints no such line.
    static func parseCleanup(_ data: Data) -> UInt64? {
        let text = String(decoding: data, as: UTF8.self)
        guard let m = text.firstMatch(of: /would free approximately ([0-9.]+)(B|KB|MB|GB) of disk space/) else {
            return text.contains("Would remove") ? nil : 0
        }
        let unit: Double = ["KB": 1e3, "MB": 1e6, "GB": 1e9][String(m.2)] ?? 1
        return Double(m.1).map { UInt64(($0 * unit).rounded()) }
    }

    /// What we need from `brew info --json=v2 --installed`.
    struct Inventory {
        var formulae: Int
        var onRequest: Int
        var casks: Int
        var retired: [Retired]

        init(_ data: Data) throws {
            guard let file = try JSONSerialization.jsonObject(with: HomebrewQuery.json(data)) as? [String: Any],
                let formulae = file["formulae"] as? [[String: Any]], let casks = file["casks"] as? [[String: Any]]
            else { throw CocoaError(.propertyListReadCorrupt) }
            self.formulae = formulae.count
            self.casks = casks.count
            onRequest =
                formulae.filter { f in
                    (f["installed"] as? [[String: Any]] ?? []).contains { $0["installed_on_request"] as? Bool == true }
                }.count
            retired =
                formulae.compactMap { Self.retired($0, name: $0["full_name"], isCask: false) }
                + casks.compactMap { Self.retired($0, name: $0["token"], isCask: true) }
        }

        private static func retired(_ p: [String: Any], name: Any?, isCask: Bool) -> Retired? {
            guard let name = name as? String else { return nil }
            let state: Retired.State
            if p["disabled"] as? Bool == true {
                state = .disabled
            } else if p["deprecated"] as? Bool == true {
                state = .deprecated
            } else {
                return nil
            }
            // `deprecation_date`, `disable_date`, and the same pair for the other fields.
            let key = state == .disabled ? "disable" : "deprecation"
            return Retired(
                name: name, isCask: isCask, state: state, date: p[key + "_date"] as? String,
                disabledOn: p["disable_date"] as? String, reason: p[key + "_reason"] as? String,
                replacement: p[key + "_replacement_formula"] as? String ?? p[key + "_replacement_cask"] as? String)
        }
    }
}
