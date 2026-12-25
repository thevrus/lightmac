import CleanKit
import Foundation

/// An installed Homebrew: the `brew` executable and the prefix it lives in.
public struct Homebrew: Sendable, Equatable {
    public var brew: URL
    public init(brew: URL) { self.brew = brew }

    /// Apple silicon first, then Intel. These are the only prefixes Homebrew supports for casks.
    public static let standardPaths = Paths.homebrewPrefixes.map { $0 + "/bin/brew" }

    public static func locate(candidates: [String] = standardPaths) -> Homebrew? {
        candidates.first { FileManager.default.isExecutableFile(atPath: $0) }.map { Homebrew(brew: URL(fileURLWithPath: $0)) }
    }

    /// `<prefix>/bin/brew` → `<prefix>`.
    public var prefix: URL { brew.deletingLastPathComponent().deletingLastPathComponent() }

    /// When Homebrew last fetched its own code (`brew update` writes `.git/FETCH_HEAD`). The repository is the prefix on
    /// Apple silicon and `<prefix>/Homebrew` on Intel. Nil when neither has one (a Homebrew not installed from git).
    public func lastSelfUpdate() -> Date? {
        for repo in [prefix.appendingPathComponent("Homebrew"), prefix] {
            let head = repo.appendingPathComponent(".git/FETCH_HEAD").path
            if let date = (try? FileManager.default.attributesOfItem(atPath: head))?[.modificationDate] as? Date { return date }
        }
        return nil
    }

    /// The Updates screen's note when Homebrew has not updated itself for 30 days: we run brew with
    /// `HOMEBREW_NO_AUTO_UPDATE`, so only the user's own `brew update` (or any brew command in Terminal) brings it up to date.
    public static func selfUpdateNote(lastUpdate: Date?, now: Date = Date()) -> String? {
        guard let lastUpdate else { return nil }
        let days = Int(now.timeIntervalSince(lastUpdate) / 86400)
        guard days >= 30 else { return nil }
        return "Homebrew itself hasn’t been updated for \(days) days, so some updates may fail. To update it, run brew update in Terminal."
    }

    /// Installed formulae, read from `<prefix>/Cellar` (one folder per formula, by short name) without running brew.
    public func installedFormulae() -> Set<String> {
        let cellar = prefix.appendingPathComponent("Cellar").path
        let names = (try? FileManager.default.contentsOfDirectory(atPath: cellar)) ?? []
        return Set(names.filter { !$0.hasPrefix(".") })
    }

    /// Installed casks, read from `<prefix>/Caskroom` without running brew, by Homebrew's own test (`Cask#installed?`):
    /// the cask's installed caskfile exists. A folder alone is not enough: a failed install can leave one, and
    /// `brew upgrade` on such a cask would be an install.
    public func installedCasks() -> Set<String> {
        let room = prefix.appendingPathComponent("Caskroom").path
        let names = (try? FileManager.default.contentsOfDirectory(atPath: room)) ?? []
        return Set(names.filter { !$0.hasPrefix(".") && installedCaskfile($0) != nil })
    }

    /// `Cask::Caskroom.cask_installed_caskfile` (Homebrew/brew 9e3fd98, cask/caskroom.rb): the cask's folder is a real
    /// folder, and the newest `.metadata/<version>/<timestamp>` in it holds `Casks/<token>.json`, `.internal.json` or
    /// `.rb`. Newest is by the timestamp's name, as Homebrew sorts it.
    public func installedCaskfile(_ token: String) -> String? {
        let fm = FileManager.default, dir = prefix.appendingPathComponent("Caskroom").path + "/" + token
        guard (try? fm.attributesOfItem(atPath: dir))?[.type] as? FileAttributeType == .typeDirectory else { return nil }
        let metadata = dir + "/.metadata"
        let stamps = ((try? fm.contentsOfDirectory(atPath: metadata)) ?? []).flatMap { version in
            ((try? fm.contentsOfDirectory(atPath: metadata + "/" + version)) ?? []).map {
                (stamp: $0, path: "\(metadata)/\(version)/\($0)")
            }
        }
        guard let newest = stamps.max(by: { $0.stamp < $1.stamp }) else { return nil }
        return ["json", "internal.json", "rb"].map { "\(newest.path)/Casks/\(token).\($0)" }.first(where: fm.fileExists)
    }

    /// The tap an installed cask came from, as its receipt says (`homebrew/cask` for Homebrew's own). Nil when the
    /// receipt does not say.
    public func caskTap(_ token: String) -> String? {
        let receipt = prefix.appendingPathComponent("Caskroom/\(token)/.metadata/INSTALL_RECEIPT.json")
        let file = (try? Data(contentsOf: receipt)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        return (file?["source"] as? [String: Any])?["tap"] as? String
    }

    /// Settings every brew run gets: never stop to ask, no hints or analytics, no slow git
    /// self-update, but keep the JSON API fresh so installs see current versions.
    public static let fixedEnvironment: [String: String] = [
        "HOMEBREW_NO_ASK": "1",
        "HOMEBREW_NO_ENV_HINTS": "1",
        "HOMEBREW_NO_ANALYTICS": "1",
        "HOMEBREW_NO_AUTO_UPDATE": "1",
        "HOMEBREW_FORCE_API_AUTO_UPDATE": "1",
        "HOMEBREW_NO_COLOR": "1",
    ]

    static let passthroughKeys: Set<String> = [
        "HOME", "USER", "LOGNAME", "LANG", "LC_ALL", "LC_CTYPE", "TMPDIR", "SHELL",
        "http_proxy", "https_proxy", "all_proxy", "no_proxy", "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY",
    ]

    /// The environment for one brew run, built from `base` (usually this process's environment).
    /// Keeps the `HOMEBREW_*` settings in `base` (an `--appdir` in `HOMEBREW_CASK_OPTS`, a mirror; `clm` hands in a
    /// base without most of them) and proxies; drops everything else; then applies ours, which win.
    public func environment(base: [String: String], askpass: String?) -> [String: String] {
        var env = base.filter { Self.passthroughKeys.contains($0.key) || $0.key.hasPrefix("HOMEBREW_") }
        env["PATH"] = [prefix.appendingPathComponent("bin").path, "/usr/bin", "/bin", "/usr/sbin", "/sbin"].joined(separator: ":")
        env.merge(Self.fixedEnvironment) { _, ours in ours }
        if let askpass { env["SUDO_ASKPASS"] = askpass } else { env.removeValue(forKey: "SUDO_ASKPASS") }
        return env
    }
}

/// How Homebrew itself gets onto a Mac that has none. Described, never run in this stream:
/// installing it needs an admin password and the Command Line Tools, and it is the user's call.
public struct BootstrapPlan: Sendable, Equatable {
    public var prefix: String
    public var steps: [String]
    /// The script Homebrew publishes, run with `/bin/bash` and `NONINTERACTIVE=1` so it never waits on a prompt.
    public var scriptURL: URL
    public var environment: [String: String]

    public static func current(arm64: Bool = Self.isAppleSilicon) -> BootstrapPlan {
        let prefix = arm64 ? Paths.homebrewPrefixes[0] : Paths.homebrewPrefixes[1]
        return BootstrapPlan(
            prefix: prefix,
            steps: [
                "Download Homebrew's official install script from \(officialScript.absoluteString).",
                "Run it with /bin/bash and NONINTERACTIVE=1; it asks once for an administrator password.",
                "It installs Apple's Command Line Tools if they are missing (a few minutes).",
                "Homebrew lands in \(prefix); apps then install from it one at a time.",
            ],
            scriptURL: officialScript,
            environment: ["NONINTERACTIVE": "1"])
    }

    public static let officialScript = URL(string: "https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh")!

    public static var isAppleSilicon: Bool {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0 && value == 1
    }
}
