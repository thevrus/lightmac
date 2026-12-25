import CleanKit
import Foundation

/// One formula on this Mac: a command-line tool or a library Homebrew installed. Read from
/// `brew info --json=v2 --installed`, plus its size on disk and when one of its commands last ran.
public struct BrewTool: Sendable, Equatable, Identifiable {
    /// The full name: `user/tap/name` for a third-party tap's formula, else the plain name.
    public var name: String
    /// The folder name under Cellar and opt: always the plain name.
    public var short: String
    public var desc: String
    public var homepage: String?
    public var version: String
    /// When Homebrew installed this version.
    public var installedAt: Date?
    /// The user asked for it; false when it came along as a part of another formula.
    public var onRequest: Bool
    public var outdated: Bool
    public var pinned: Bool
    public var retired: HomebrewUpkeep.Retired.State?
    /// It defines a background service (`brew services`).
    public var hasService: Bool
    /// Installed versions: Remove takes every one.
    public var versions: Int = 1
    /// Every formula it needs to run, as Homebrew recorded at install (the whole chain, not only direct ones).
    public var dependencies: [String]
    /// Its version folder in the Cellar. Nil until measured or when it could not be read.
    public var bytes: UInt64?
    /// The newest access time of its commands (`bin`, `sbin`). macOS sets it when a command runs; unpacking at install
    /// sets it too, so a time close to `installedAt` means never run since. Nil: it has no commands.
    public var lastRun: Date?

    public var id: String { name }

    public init(
        name: String, short: String? = nil, desc: String, homepage: String? = nil, version: String, installedAt: Date? = nil,
        onRequest: Bool, outdated: Bool = false, pinned: Bool = false, retired: HomebrewUpkeep.Retired.State? = nil,
        hasService: Bool = false, dependencies: [String] = [], bytes: UInt64? = nil, lastRun: Date? = nil
    ) {
        self.name = name
        self.short = short ?? String(name.split(separator: "/").last ?? Substring(name))
        self.desc = desc
        self.homepage = homepage
        self.version = version
        self.installedAt = installedAt
        self.onRequest = onRequest
        self.outdated = outdated
        self.pinned = pinned
        self.retired = retired
        self.hasService = hasService
        self.dependencies = dependencies
        self.bytes = bytes
        self.lastRun = lastRun
    }

    /// Never run since it was installed: its commands were last opened within a minute of the install.
    public var neverRun: Bool {
        guard let lastRun, let installedAt else { return false }
        return lastRun.timeIntervalSince(installedAt) < 60
    }
}

/// Apps > Tools: the formulae on this Mac, and Remove and Reinstall for one. Every command is a fixed argument vector
/// (`info`, `uninstall --formula`, `install --formula`), with no shell, stdin from /dev/null and no password helper.
///
/// `brew uninstall` deletes for good (no Trash), and by default also removes every formula nothing needs anymore,
/// on the whole Mac. So it always runs with `HOMEBREW_NO_AUTOREMOVE=1` and is given every name that goes: what the user
/// confirmed and nothing else. Never `--zap` or `--ignore-dependencies`: Homebrew's own check that no other formula or
/// cask still needs one stays on, and runs before anything is removed (Homebrew 7.0 `uninstall.rb`).
///
/// `--force` is given for one reason: without it brew removes only the linked version and says the rest "are still
/// installed" with a success exit. With it every version goes, which is what Remove says. It also removes a pin, and skips
/// names that are no longer installed without a word, so the model refuses pinned formulae and checks a fresh list right
/// before the run.
public struct HomebrewTools: Sendable {
    public static let infoArguments = ["info", "--json=v2", "--installed"]

    public static func uninstallArguments(_ names: [String]) -> [String] { ["uninstall", "--formula", "--force"] + names }
    public static func reinstallArguments(_ names: [String]) -> [String] { ["install", "--formula"] + names }

    /// Nil: no Homebrew on this Mac.
    public var brew: (any BrewServicesBrew)?
    /// Homebrew's prefix (`/opt/homebrew`), where Cellar and opt are.
    public var prefix: String
    /// Size and last run of one formula. The live one reads the disk; tests give their own.
    public var probe: @Sendable (_ tool: BrewTool, _ prefix: String) -> (bytes: UInt64?, lastRun: Date?)

    public init(
        brew: (any BrewServicesBrew)?, prefix: String,
        probe: @escaping @Sendable (BrewTool, String) -> (bytes: UInt64?, lastRun: Date?) = { _, _ in (nil, nil) }
    ) {
        self.brew = brew
        self.prefix = prefix
        self.probe = probe
    }

    /// The Homebrew on this Mac, looked up now. No catalog refresh, no password helper, no autoremove.
    public static func live(base: [String: String] = ProcessInfo.processInfo.environment) -> HomebrewTools {
        guard let homebrew = Homebrew.locate() else { return HomebrewTools(brew: nil, prefix: "") }
        return HomebrewTools(
            brew: BrewRunner(brew: homebrew.brew, environment: environment(homebrew, base: base)), prefix: homebrew.prefix.path,
            probe: Self.diskProbe)
    }

    /// brew's usual environment with no password helper, no catalog refresh, and no autoremove: `uninstall` removes
    /// only the names it is given.
    public static func environment(_ homebrew: Homebrew, base: [String: String]) -> [String: String] {
        var env = BrewServicesControl.environment(homebrew: homebrew, base: base)
        env["HOMEBREW_NO_AUTOREMOVE"] = "1"
        env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        return env
    }

    public enum Listing: Sendable, Equatable {
        case loaded([BrewTool])
        case failed(String)
        case noHomebrew
    }

    /// Every formula, measured. Reads only.
    public func list() async -> Listing {
        guard let brew else { return .noHomebrew }
        guard let r = try? await brew.capture(Self.infoArguments), r.status == 0 else {
            return .failed("Homebrew’s list of installed tools could not be read.")
        }
        guard let tools = try? Self.parse(r.output) else { return .failed("Homebrew’s list of installed tools could not be read.") }
        let (prefix, probe) = (prefix, probe)
        let measured = await Task.detached(priority: .userInitiated) {
            tools.map { t in
                var t = t
                (t.bytes, t.lastRun) = probe(t, prefix)
                return t
            }
        }.value
        return .loaded(measured)
    }

    public enum Outcome: Sendable, Equatable {
        case done
        /// Homebrew said no or failed: its last lines, as it wrote them.
        case failed(String)
    }

    /// `brew uninstall --formula <names>`, autoremove off. Homebrew checks them as one set: if any is still needed,
    /// nothing is removed.
    public func uninstall(_ names: [String]) async -> Outcome {
        await run(names, Self.uninstallArguments(names), what: "removed")
    }

    /// `brew install --formula <names>`: the newest version, with what it needs.
    public func reinstall(_ names: [String]) async -> Outcome {
        await run(names, Self.reinstallArguments(names), what: "installed")
    }

    private func run(_ names: [String], _ arguments: [String], what: String) async -> Outcome {
        guard let brew else { return .failed("Homebrew is not on this Mac.") }
        guard !names.isEmpty, names.allSatisfy(Self.isName) else {
            return .failed("That name can’t be passed to Homebrew.")
        }
        let lines = LineLog()
        guard let status = try? await brew.run(arguments, onLine: { lines.add($0) }) else {
            return .failed("Homebrew could not be started.")
        }
        if status == 0 { return .done }
        let said = lines.last(4).filter { !$0.isEmpty }.joined(separator: "\n")
        return .failed(said.isEmpty ? "Homebrew stopped before it \(what) it." : said)
    }

    /// A formula name as Homebrew prints one: letters, digits and `@+-._`, with up to two `/` for a tap. Never an
    /// option, so nothing given here is read as a flag.
    public static func isName(_ s: String) -> Bool {
        guard let first = s.unicodeScalars.first, CharacterSet.alphanumerics.contains(first), s.count < 200 else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "@+-._/"))
        return s.unicodeScalars.allSatisfy(allowed.contains) && s.split(separator: "/", omittingEmptySubsequences: false).count <= 3
            && !s.contains("..")
    }

    // MARK: Reading

    public static func parse(_ data: Data) throws -> [BrewTool] {
        guard let file = try JSONSerialization.jsonObject(with: HomebrewQuery.json(data)) as? [String: Any],
            let formulae = file["formulae"] as? [[String: Any]]
        else { throw CocoaError(.propertyListReadCorrupt) }
        return formulae.compactMap { f in
            guard let name = f["full_name"] as? String, let installed = (f["installed"] as? [[String: Any]])?.last else { return nil }
            let deps = (installed["runtime_dependencies"] as? [[String: Any]] ?? []).compactMap { $0["full_name"] as? String }
            let time = (installed["time"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
            let retired: HomebrewUpkeep.Retired.State? =
                f["disabled"] as? Bool == true ? .disabled : f["deprecated"] as? Bool == true ? .deprecated : nil
            let onRequest = (f["installed"] as? [[String: Any]] ?? []).contains { $0["installed_on_request"] as? Bool == true }
            var tool = BrewTool(
                name: name, short: f["name"] as? String, desc: f["desc"] as? String ?? "", homepage: f["homepage"] as? String,
                version: installed["version"] as? String ?? "", installedAt: time, onRequest: onRequest,
                outdated: f["outdated"] as? Bool ?? false, pinned: f["pinned"] as? Bool ?? false, retired: retired,
                hasService: !(f["service"] is NSNull) && f["service"] != nil, dependencies: deps)
            tool.versions = (f["installed"] as? [[String: Any]])?.count ?? 1
            return tool
        }
    }

    /// Installed formulae that need `name` to run.
    public static func usedBy(_ name: String, in tools: [BrewTool]) -> [String] {
        tools.filter { $0.name != name && $0.dependencies.contains(name) }.map(\.name).sorted()
    }

    /// The parts that would be left needed by nothing once `name` goes: formulae it needs that the user never asked for
    /// and that no other formula still on the Mac needs. Casks that need a formula are not known here; Homebrew's own
    /// check refuses those.
    public static func freedWith(_ name: String, in tools: [BrewTool]) -> [String] {
        guard let tool = tools.first(where: { $0.name == name }) else { return [] }
        let byName = Dictionary(tools.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        var going: Set<String> = [name]
        var changed = true
        while changed {
            changed = false
            for dep in tool.dependencies where !going.contains(dep) {
                // A pinned part stays: brew would skip it anyway.
                guard let d = byName[dep], !d.onRequest, !d.pinned else { continue }
                if tools.allSatisfy({ going.contains($0.name) || !$0.dependencies.contains(dep) }) {
                    going.insert(dep)
                    changed = true
                }
            }
        }
        going.remove(name)
        return going.sorted()
    }

    /// The live probe: the size of every installed version (Remove takes them all), and the newest access time among the
    /// current version's commands.
    @Sendable public static func diskProbe(_ tool: BrewTool, _ prefix: String) -> (bytes: UInt64?, lastRun: Date?) {
        let rack = "\(prefix)/Cellar/\(tool.short)"
        let keg = "\(rack)/\(tool.version)"
        let m = Walker.measure(rack)
        let bytes: UInt64? = m.errors == 0 || m.bytes > 0 ? m.bytes : nil
        var newest: Date?
        for folder in ["bin", "sbin"] {
            let dir = "\(keg)/\(folder)"
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { continue }
            for n in names {
                var st = stat()
                // stat follows a link inside bin to the file it names, which is what runs.
                guard stat("\(dir)/\(n)", &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { continue }
                let t = Date(timeIntervalSince1970: Double(st.st_atimespec.tv_sec))
                if newest.map({ t > $0 }) ?? true { newest = t }
            }
        }
        return (bytes, newest)
    }
}

/// Lines brew wrote, kept for the failure message. Only the end is used.
private final class LineLog: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    func add(_ line: String) {
        lock.withLock {
            lines.append(line)
            if lines.count > 40 { lines.removeFirst(lines.count - 40) }
        }
    }
    func last(_ n: Int) -> [String] { lock.withLock { Array(lines.suffix(n)) } }
}

/// A brew that answers `info --json=v2 --installed` from a list in memory and changes that list the way `uninstall` and
/// `install` would, for tests, fakes and screenshots. It refuses an uninstall that would leave a formula without one it
/// needs, as Homebrew does. It runs nothing.
public final class ScriptedToolsBrew: BrewServicesBrew, @unchecked Sendable {
    private let lock = NSLock()
    private var _calls: [[String]] = []
    private var tools: [BrewTool]
    private var removed: [BrewTool] = []
    public var infoStatus: Int32 = 0
    public var actionStatus: Int32 = 0

    public init(tools: [BrewTool]) { self.tools = tools }

    public var calls: [[String]] { lock.withLock { _calls } }
    public var installed: [String] { lock.withLock { tools.map(\.name) } }
    /// The list changes outside LightMac (installed or removed in Terminal).
    public func replace(_ tools: [BrewTool]) { lock.withLock { self.tools = tools } }

    public func capture(_ arguments: [String]) async throws -> (status: Int32, output: Data) {
        lock.withLock { _calls.append(arguments) }
        let list = lock.withLock { tools }
        let formulae: [[String: Any]] = list.map { t in
            [
                "full_name": t.name, "name": t.short, "desc": t.desc, "homepage": t.homepage ?? NSNull(), "outdated": t.outdated,
                "pinned": t.pinned, "deprecated": t.retired == .deprecated, "disabled": t.retired == .disabled,
                "service": t.hasService ? ["run": ["x"]] : NSNull(),
                "installed": [
                    [
                        "version": t.version, "installed_on_request": t.onRequest,
                        "time": (t.installedAt?.timeIntervalSince1970 ?? 0) as Double,
                        "runtime_dependencies": t.dependencies.map { ["full_name": $0] },
                    ]
                ],
            ]
        }
        return (infoStatus, try JSONSerialization.data(withJSONObject: ["formulae": formulae, "casks": []]))
    }

    public func run(_ arguments: [String], onLine: @Sendable (String) -> Void) async throws -> Int32 {
        lock.withLock { _calls.append(arguments) }
        guard actionStatus == 0 else {
            onLine("Error: something went wrong")
            return actionStatus
        }
        let names = Set(arguments.dropFirst(2).filter { !$0.hasPrefix("-") })
        return lock.withLock {
            if arguments.first == "uninstall" {
                let left = tools.filter { !names.contains($0.name) }
                if let needer = left.first(where: { !names.isDisjoint(with: $0.dependencies) }) {
                    onLine("Error: Refusing to uninstall because it is required by \(needer.name), which is currently installed.")
                    return 1
                }
                removed += tools.filter { names.contains($0.name) }
                tools = left
            } else if arguments.first == "install" {
                for n in names where !tools.contains(where: { $0.name == n }) {
                    if var t = removed.first(where: { $0.name == n }) {
                        t.onRequest = true
                        tools.append(t)
                        for d in t.dependencies where !tools.contains(where: { $0.name == d }) {
                            if let dt = removed.first(where: { $0.name == d }) { tools.append(dt) }
                        }
                    }
                }
            }
            return 0
        }
    }
}
