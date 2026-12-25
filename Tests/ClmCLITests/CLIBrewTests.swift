import Foundation
import Testing

@testable import CleanKit

/// A stand-in `brew` inside the fixture home. It logs each call and its environment, and answers from files beside it.
/// No test here can reach a real one: `CLM_BREW_PATH` must name a program inside the test home.
///
/// A download is the file `downloads/<token>`: a zip's first bytes, unless the test put another file there first. An
/// installed cask is what Homebrew leaves: its caskfile under `.metadata`.
struct FakeBrew {
    static let script = #"""
        #!/bin/sh
        root="$(cd "$(dirname "$0")/.." && pwd)"
        printf '%s\n' "$*" >> "$root/log"
        env > "$root/env-$1"
        while [ -f "$root/hold-$1" ]; do sleep 0.05; done
        if [ -f "$root/fail-$1" ]; then cat "$root/fail-$1" >&2; exit 1; fi
        put_cask() { mkdir -p "$root/Caskroom/$1/.metadata/1/2/Casks" && : > "$root/Caskroom/$1/.metadata/1/2/Casks/$1.json"; }
        case "$1 $2" in
          "services info") cat "$root/services.json" ;;
          "outdated --cask") cat "$root/outdated.json" ;;
          "outdated --formula") echo '{"formulae": [], "casks": []}' ;;
          "info --json=v2") echo '{"formulae": [], "casks": []}' ;;
          "fetch --cask") mkdir -p "$root/downloads"; [ -e "$root/downloads/$3" ] || printf 'PK\003\004' > "$root/downloads/$3" ;;
          "--cache --cask") echo "$root/downloads/$3" ;;
          "install --cask") put_cask "$3" ;;
          "upgrade --cask") cp "$root/new.plist" "$root/../Applications/Figma.app/Contents/Info.plist" ;;
        esac
        exit 0
        """#

    let fx: CLIFixture
    let root: URL
    var path: String { root.appendingPathComponent("bin/brew").path }
    var env: [String: String] { ["CLM_BREW_PATH": path] }

    init(_ fx: CLIFixture) throws {
        self.fx = fx
        root = fx.home.appendingPathComponent("brew")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("bin"), withIntermediateDirectories: true)
        try put("bin/brew", Self.script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        try services(["redis": "started", "nginx": "none"])
        try catalog(Self.apps)
        // Figma is installed, through Homebrew, and one version behind.
        try put("../Applications/Figma.app/Contents/Info.plist", Self.plist("1.0"))
        try put("new.plist", Self.plist("2.0"))
        try put("Caskroom/figma/.metadata/INSTALL_RECEIPT.json", #"{"source": {"tap": "homebrew/cask", "version": "1.0"}}"#)
        try installed("figma", "1.0")
        try put("Caskroom/figma/1.0/note")
        try FileManager.default.createSymbolicLink(
            atPath: root.appendingPathComponent("Caskroom/figma/1.0/Figma.app").path, withDestinationPath: figma)
        try put(
            "outdated.json",
            #"{"formulae": [], "casks": [{"name": "figma", "installed_versions": ["1.0"], "current_version": "2.0"}]}"#)
    }

    var figma: String { fx.home.path + "/Applications/Figma.app" }
    static func plist(_ version: String) -> String {
        "<plist version=\"1.0\"><dict><key>CFBundleIdentifier</key><string>com.figma.Desktop</string>"
            + "<key>CFBundleShortVersionString</key><string>\(version)</string></dict></plist>"
    }
    /// The caskfile Homebrew keeps of a cask it installed: its own test for "installed".
    func installed(_ token: String, _ version: String = "1") throws {
        try put("Caskroom/\(token)/.metadata/\(version)/20260101000000.000/Casks/\(token).json", "{}")
    }
    /// A formula as Homebrew counts it installed: a version with a receipt, and the `opt` link.
    func formula(_ name: String) throws {
        try put("Cellar/\(name)/1.0/INSTALL_RECEIPT.json", "{}")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("opt"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            atPath: root.appendingPathComponent("opt/\(name)").path, withDestinationPath: "../Cellar/\(name)/1.0")
    }
    /// What Homebrew downloads for a cask, by its first bytes.
    func download(_ token: String, _ bytes: [UInt8]) throws {
        try FileManager.default.createDirectory(at: root.appendingPathComponent("downloads"), withIntermediateDirectories: true)
        try Data(bytes).write(to: root.appendingPathComponent("downloads/\(token)"))
    }
    /// The catalog every test starts with.
    static let apps = ["firefox": "140.0", "notes": "2.0", "figma": "2.0"]
    static let sevenZip: [UInt8] = [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C, 0, 4]

    static let saved = "../Library/Application Support/clmfm/homebrew-api/cask.json"
    static let server = "../Library/Application Support/clmfm/homebrew-api-test-server/cask.json"
    /// The network is gone: the catalog cannot be asked for, and only a saved copy is left.
    func offline() throws { try take(Self.server) }

    /// Homebrew's catalog as its server has it now. `more` adds keys to an entry, as Homebrew's API writes them:
    /// `depends_on`, `variations`, `url`, `container`. The copy clm saved is dropped, so the next read sees this;
    /// `keepSaved` leaves it, minutes old at most, as it is between a plan and its yes.
    func catalog(_ versions: [String: String], more: [String: [String: Any]] = [:], keepSaved: Bool = false) throws {
        let all = versions.sorted { $0.key < $1.key }.map { token, version -> [String: Any] in
            [
                "token": token, "name": [token.capitalized], "desc": "About \(token)", "homepage": "https://example.com",
                "version": version,
                "artifacts": [["app": [token.capitalized + ".app"]], ["uninstall": [["quit": "org.\(token)"]]]],
            ].merging(more[token] ?? [:]) { $1 }
        }
        try put(Self.server, String(decoding: JSONSerialization.data(withJSONObject: all), as: UTF8.self))
        if !keepSaved { try? take(Self.saved) }
    }
    var environment: (String) throws -> String {
        { try String(contentsOf: root.appendingPathComponent("env-" + $0), encoding: .utf8) }
    }
    /// Waits until brew was asked this.
    func wait(for call: String) throws {
        let until = Date().addingTimeInterval(30)
        while !changes.contains(call), Date() < until { usleep(20_000) }
        try #require(changes.contains(call))
    }

    func put(_ name: String, _ text: String = "") throws {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }
    func take(_ name: String) throws { try FileManager.default.removeItem(at: root.appendingPathComponent(name)) }
    func services(_ all: [String: String], user: String = NSUserName(), file: String = "/x/a.plist") throws {
        let list = all.sorted { $0.key < $1.key }.map { ["name": $0.key, "status": $0.value, "user": user, "file": file] }
        try put("services.json", String(decoding: JSONSerialization.data(withJSONObject: list), as: UTF8.self))
    }

    /// What was asked of brew, without the questions that change nothing.
    var changes: [String] {
        let log = (try? String(contentsOf: root.appendingPathComponent("log"), encoding: .utf8)) ?? ""
        return log.split(separator: "\n").map(String.init).filter {
            !["services info", "services list", "outdated --cask", "outdated --formula", "--cache --cask"].contains(where: $0.hasPrefix)
        }
    }

    func run(_ args: [String], env extra: [String: String] = [:]) throws -> CLIRun { try fx.run(args, env: env.merging(extra) { $1 }) }
    /// The plan's id and the plan.
    func plan(_ args: [String]) throws -> (id: String, plan: [String: Any]) {
        let r = try run(args + ["--dry-run", "--json"])
        #expect(r.status == 0 && r.err.isEmpty, "\(r.err)")
        let plan = try #require(r.json as? [String: Any])
        return (try #require(plan["planId"] as? String, "\(plan)"), plan)
    }
    func apply(_ args: [String], _ id: String, env: [String: String] = [:]) throws -> CLIRun {
        try run(args + ["--yes", "--approved", id, "--json"], env: env)
    }
}

extension CLIRun {
    func ids(_ key: String) -> [String] { ((json as? [String: Any])?[key] as? [[String: String]] ?? []).compactMap { $0["id"] } }
    func reasons(_ key: String) -> String {
        ((json as? [String: Any])?[key] as? [[String: String]] ?? []).compactMap { $0["reason"] }.joined(separator: " ")
    }
}

/// The rules every command that changes something through Homebrew must keep, asked of each of them.
@Suite struct CLIBrewApprovalTests {
    struct Case: CustomTestStringConvertible {
        var args: [String]
        /// The same command about something else.
        var other: [String]
        /// What reaches brew when it runs.
        var brew: [String]
        var testDescription: String { args.joined(separator: " ") }
    }
    static let cases = [
        Case(args: ["install", "firefox"], other: ["install", "notes"], brew: ["fetch --cask firefox", "install --cask firefox"]),
        Case(
            args: ["updates", "install", "figma"], other: ["updates", "install", "firefox"],
            brew: ["fetch --cask figma", "upgrade --cask figma"]),
    ]

    private func ready() throws -> (CLIFixture, FakeBrew) {
        let fx = try CLIFixture()
        return (fx, try FakeBrew(fx))
    }

    @Test(arguments: cases) func aPlanIsShownFirstThenDoneOnce(_ c: Case) throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let bare = try brew.run(c.args)
        #expect(bare.failedCleanly(2, "refused"))
        let shown = try #require(bare.json as? [String: Any]), id = try #require(shown["planId"] as? String)
        #expect(
            Set(shown.keys) == ["kind", "planId", "approveBefore", "apply", "arguments", "pick", "subjects", "refused", "notes"])
        #expect(shown["apply"] as? String == "clm " + (c.args + ["--yes", "--approved", id]).joined(separator: " "))
        #expect(brew.changes.isEmpty)

        // On a terminal and off it, --yes alone is not enough.
        #expect(try brew.run(c.args + ["--yes"]).failedCleanly(2, "refused"))
        #expect(try fx.run(c.args + ["--yes"], env: brew.env, terminal: true).out.contains("--yes needs the plan"))
        // --dry-run wins over --yes, and an id needs --yes.
        #expect(try brew.run(c.args + ["--yes", "--dry-run"]).status == 0)
        #expect(try brew.run(c.args + ["--approved", id]).failedCleanly(64, "usage"))
        #expect(brew.changes.isEmpty)

        let done = try brew.apply(c.args, id)
        #expect(done.status == 0 && done.err.isEmpty, "\(done.err)")
        let result = try #require(done.json as? [String: Any])
        #expect(Set(result.keys) == ["kind", "done", "failed", "skipped"])
        #expect(result["kind"] as? String == shown["kind"] as? String)
        #expect(done.ids("done").count == 1)
        #expect(brew.changes == c.brew)
        #expect(try brew.apply(c.args, id).failedCleanly(2, "refused"))
        #expect(brew.changes == c.brew)
    }

    @Test(arguments: cases) func anIdForSomethingElseIsRefusedAndKept(_ c: Case) throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let id = try brew.plan(c.args).id, clean = try fx.approve()
        #expect(try brew.apply(c.other, id).failedCleanly(2, "refused"))
        #expect(try brew.apply(c.args, clean).err.contains("made by `clm clean`"))
        for other in Self.cases where other.args.dropLast() != c.args.dropLast() {
            #expect(try brew.apply(other.args, id).err.contains("This plan was made by"))
        }
        #expect(try fx.clean(id).failedCleanly(2, "refused"))
        #expect(fx.exists(fx.junk) && brew.changes.isEmpty)
        // An edited file, and an old plan.
        let text = try String(contentsOf: fx.plans, encoding: .utf8)
        try Data(text.replacingOccurrences(of: "facts", with: "fact5").utf8).write(to: fx.plans)
        #expect(try brew.apply(c.args, id).failedCleanly(2, "refused"))
        try Data(text.utf8).write(to: fx.plans)
        #expect(try brew.apply(c.args, id).status == 0, "nothing above spent it")
    }

    @Test(arguments: cases) func twoRunsAtOnceDoItOnceAndABusyHomebrewKeepsTheId(_ c: Case) throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let id = try brew.plan(c.args).id, args = c.args + ["--yes", "--approved", id, "--json"]
        // Another run holds Homebrew.
        let dir = fx.plans.deletingLastPathComponent(), held = open(dir.appendingPathComponent("brew.lock").path, O_RDWR | O_CREAT, 0o600)
        try #require(held >= 0 && flock(held, LOCK_EX) == 0)
        let busy = try brew.run(args)
        #expect(busy.failedCleanly(1, "error") && busy.err.contains("busy"))
        close(held)
        let runs = try (0..<2).map { _ in try fx.start(args, env: brew.env) }.map { $0.finish() }
        // The other one finds Homebrew busy (1) or the id used (2).
        #expect(runs.filter { $0.status == 0 }.count == 1 && runs.allSatisfy { [0, 1, 2].contains($0.status) }, "\(runs.map(\.err))")
        #expect(brew.changes == c.brew)
    }

    /// The user's own `HOMEBREW_*` settings never reach a brew that clm runs, but for the ones that only make Homebrew
    /// refuse more: what the user agreed to is what the plan showed.
    @Test(arguments: cases) func theUsersHomebrewSettingsStayOut(_ c: Case) throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let id = try brew.plan(c.args).id
        let dropped = [
            "HOMEBREW_CASK_OPTS": "--appdir=/tmp/elsewhere --no-binaries", "HOMEBREW_API_DOMAIN": "https://mirror.example",
            "HOMEBREW_ARTIFACT_DOMAIN": "https://mirror.example", "HOMEBREW_BOTTLE_DOMAIN": "https://mirror.example",
            "HOMEBREW_NO_INSTALL_FROM_API": "1", "HOMEBREW_CURL_PATH": "/tmp/curl", "HOMEBREW_CURLRC": "1", "HOMEBREW_CACHE": "/tmp/c",
            "HOMEBREW_DEVELOPER": "1", "HOMEBREW_NO_REQUIRE_TAP_TRUST": "1", "HOMEBREW_XDG_CONFIG_HOME": "/tmp/cfg",
            "HOMEBREW_SYSTEM_ENV_TAKES_PRIORITY": "1", "HOMEBREW_NO_VERIFY_ATTESTATIONS": "1",
        ]
        // Each only makes Homebrew refuse more (`CaskOnly.restrictOnly`).
        let kept = [
            "HOMEBREW_FORBIDDEN_CASKS": "evil", "HOMEBREW_NO_INSECURE_REDIRECT": "1", "HOMEBREW_FORBIDDEN_FORMULAE": "wget",
            "HOMEBREW_ALLOWED_TAPS": "homebrew/cask", "HOMEBREW_FORBIDDEN_CASK_ARTIFACTS": "pkg",
            "HOMEBREW_CASK_OPTS_REQUIRE_SHA": "1", "HOMEBREW_REQUIRE_TAP_TRUST": "1", "HOMEBREW_FORBID_PACKAGES_FROM_PATHS": "1",
            "HOMEBREW_FORBID_CASKS": "0",
        ]
        let done = try brew.apply(c.args, id, env: dropped.merging(kept) { $1 }.merging(["HOMEBREW_NO_AUTO_UPDATE": "0"]) { $1 })
        #expect(done.status == 0, "\(done.err)")
        for step in Set(c.brew.map { String($0.split(separator: " ")[0]) }) {
            var env: [String: String] = [:]
            for line in try brew.environment(step).split(separator: "\n") {
                let pair = line.split(separator: "=", maxSplits: 1).map(String.init)
                if pair.count == 2 { env[pair[0]] = pair[1] }
            }
            for (key, value) in kept { #expect(env[key] == value, "\(step): \(key)") }
            for key in dropped.keys { #expect(env[key] == nil, "\(step): \(key)") }
            #expect(env["HOMEBREW_NO_AUTO_UPDATE"] == "1", "ours win")
        }
    }

    @Test(arguments: cases) func theRealHomeAndARealBrewAreRefused(_ c: Case) throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let id = try brew.plan(c.args).id
        let real = try brew.apply(c.args, id, env: ["CLM_TEST_REAL_HOME": fx.home.path])
        #expect(real.failedCleanly(2, "refused") && real.err.contains("real one"))
        // Paths that are not a brew of this test: the real ones, one outside the home, and a link out of it.
        let link = fx.home.appendingPathComponent("brew-link")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "/usr/bin/true")
        for path in [
            "/opt/homebrew/bin/brew", "/usr/local/bin/brew", "/usr/bin/true", link.path, "/no/such", "brew", fx.home.path + "/../x",
        ] {
            #expect(try fx.run(c.args + ["--dry-run"], env: ["CLM_BREW_PATH": path]).failedCleanly(2, "refused"), "\(path)")
        }
        // Without the variable a test has no Homebrew at all, whatever this Mac has.
        #expect(try fx.run(c.args + ["--dry-run"]).failedCleanly(1, "error"))
        // A test variable on the real home is refused before any brew runs, with or without CLM_BREW_PATH: never taken for
        // "no Homebrew", and never a test brew run over the real home. Reading is refused too.
        let realHome = ["CLM_TEST_REAL_HOME": fx.home.path], log = brew.root.appendingPathComponent("log")
        let asked = try? String(contentsOf: log, encoding: .utf8)
        for r in [try brew.run(c.args + ["--dry-run"], env: realHome), try fx.run(c.args + ["--dry-run"], env: realHome)] {
            #expect(r.failedCleanly(2, "refused") && r.err.contains("real one"), "\(r.err)")
        }
        for read in [["store", "list", "--json"], ["updates", "--json"]] {
            #expect(try brew.run(read, env: realHome).failedCleanly(2, "refused"), "\(read)")
        }
        #expect((try? String(contentsOf: log, encoding: .utf8)) == asked, "brew was asked something")
        #expect(brew.changes.isEmpty)
        #expect(try brew.apply(c.args, id).status == 0)
    }

}
