// The eligibility check is ported from another project (NOTICE). The item stays `review` and goes to the Trash only when
// the person keeps it selected.
import Darwin
import Foundation

extension Providers {
    /// What the macOS installer check needs from this Mac. Tests hand in their own.
    struct InstallerChecks: Sendable {
        /// The major version of the running macOS (27 for 27.2.1). Nil when it cannot be read: then nothing is offered.
        var runningMajor: @Sendable () -> Int?
        /// The bundle's code is signed by Apple itself (`codesign --verify --ignore-resources -R='anchor apple'`).
        var appleSigned: @Sendable (_ app: String) -> Bool
        /// A process runs from inside the bundle.
        var running: @Sendable (_ app: String) -> Bool

        static func live(_ runner: CommandRunner) -> InstallerChecks {
            InstallerChecks(
                runningMajor: {
                    let v = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
                    return v > 0 ? v : nil
                },
                appleSigned: { app in
                    guard let r = runner.run(["/usr/bin/codesign", "--verify", "--ignore-resources", "-R=anchor apple", app], 60)
                    else { return false }
                    return r.status == 0
                },
                running: { app in
                    // `pgrep -f` exits 1 when nothing matches; anything else (a match, or an error) counts as running.
                    // `pgrep -f` reads a regular expression: "(1)" in a copy's name must match itself.
                    guard let r = runner.run(["/usr/bin/pgrep", "-f", pgrepPattern(app)], 5) else { return true }
                    return r.status != 1
                })
        }
    }

    /// `Install macOS *.app` in /Applications and ~/Applications that is Apple's own installer, for a macOS older than
    /// the one running, and not open. Each is `review`: the person decides, and it is never part of one-click Clean.
    /// An installer that fails any check is left to the plain path rule (`junk.macos-installers`), which lists it.
    static func macInstallers(_ rule: Rule, home: String, isolated: Bool, checks: InstallerChecks) -> [Scanner.Candidate] {
        guard let major = checks.runningMajor() else { return [] }
        let roots = (isolated ? [] : ["/Applications"]) + [home + "/Applications"]
        var out: [Scanner.Candidate] = []
        for root in roots {
            for e in Dir.read(root) ?? [] where e.isDir && !e.isSymlink {
                guard e.name.hasPrefix("Install macOS "), e.name.hasSuffix(".app") else { continue }
                let app = root + "/" + e.name
                guard let target = installerMajor(app), target < major, !checks.running(app), checks.appleSigned(app) else { continue }
                let name = String(e.name.dropLast(4))
                let v = Verdict(
                    tier: .review, label: name,
                    reasons: ["an installer for macOS \(target), older than the macOS \(major) on this Mac", "signed by Apple, not open"])
                out.append(Scanner.Candidate(path: app, rule: rule, fromEach: false, verdict: v))
            }
        }
        return out
    }

    /// The bundle's path as a `pgrep -f` pattern that matches only that text.
    static func pgrepPattern(_ app: String) -> String { NSRegularExpression.escapedPattern(for: app) }

    /// The macOS major version the bundle installs, from `DTPlatformVersion`. Nil unless the bundle
    /// is `com.apple.InstallAssistant` (or a seed of it) with a plain, readable Info.plist.
    static func installerMajor(_ app: String) -> Int? {
        let plist = app + "/Contents/Info.plist"
        guard !Paths.isSymlink(plist), let info = Plist.dictionary(at: plist),
            let id = info["CFBundleIdentifier"] as? String,
            id == "com.apple.InstallAssistant" || id.hasPrefix("com.apple.InstallAssistant."),
            let version = info["DTPlatformVersion"] as? String,
            let major = version.split(separator: ".").first.flatMap({ Int($0) })
        else { return nil }
        return major
    }
}
