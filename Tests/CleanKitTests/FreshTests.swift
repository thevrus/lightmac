import Foundation
import Testing

@testable import CleanKit

// Every test reads a temp fixture home only; nothing runs a real tool or reads the real home.

func plist(_ t: Tree, _ rel: String, _ dict: [String: Any]) {
    let data = try! PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
    t.dir((rel as NSString).deletingLastPathComponent)
    FileManager.default.createFile(atPath: t.root + "/" + rel, contents: data)
}

let testBaseline: Baseline = {
    let url = Baseline.locate(binary: "/nonexistent")!
    return try! Baseline.load(url)
}()

/// Leftovers as stream D's `orphans()` would report them.
struct StubUninstaller: Uninstaller {
    var leftovers: [Leftover]
    func installedApps() async -> [InstalledApp] {
        // Not on disk: must not count as installed.
        [InstalledApp(bundleID: "com.ghost.app", name: "Ghost", path: "/nonexistent/Ghost.app", version: nil, bytes: 0, cask: nil)]
    }
    func plan(for app: InstalledApp) async -> UninstallPlan { UninstallPlan(app: app, leftovers: [], notes: []) }
    func orphans() async -> [Leftover] { leftovers }
    /// Its leftovers are not on disk: nothing to check again before a move.
    func recheck(_ plan: UninstallPlan, picked: Set<String>) async -> [Refusal] { [] }
}

func finder(_ t: Tree, tools: Set<String> = [], uninstaller: any Uninstaller = FakeUninstaller()) -> OwnerMapFinder {
    var c = FreshConfig(
        baseline: testBaseline, catalog: nil, home: t.root, isolated: true, projectRoots: [t.root + "/Developer"],
        runner: .none, tools: .fixed(tools))
    c.readLoginItems = false
    c.simulatorRuntimes = false
    return OwnerMapFinder(config: c, uninstaller: uninstaller)
}

/// The acceptance fixture, plus the paths that must never be reported.
private func acceptanceHome() -> Tree {
    let t = Tree()
    // Baseline only: never findings.
    t.file("Documents/thesis.txt", bytes: 2000)
    t.file("Desktop/todo.txt")
    t.file("Library/Preferences/com.apple.finder.plist")
    t.file("Library/Caches/com.apple.Safari/x")
    t.file(".zsh_history")
    t.file(".Trash/old.txt")
    // Kept always: keys, keychains, photo and music libraries.
    t.file(".ssh/id_ed25519")
    t.file(".gnupg/pubring.kbx")
    t.file("Library/Keychains/login.keychain-db")
    t.file("Pictures/Photos Library.photoslibrary/database/Photos.sqlite")
    t.file("Music/Music/Music Library.musiclibrary/Library.musicdb")
    // An orphaned launch agent, one with a gone script behind an interpreter, and a working one.
    plist(
        t, "Library/LaunchAgents/com.gone.agent.plist",
        ["Label": "com.gone.agent", "Program": "/Applications/GoneApp.app/Contents/MacOS/gone"])
    plist(
        t, "Library/LaunchAgents/com.gone.script.plist",
        ["Label": "com.gone.script", "ProgramArguments": ["/bin/sh", "-c", "/nonexistent/clmfm/run.sh"]])
    t.file("bin/sync-tool")
    plist(t, "Library/LaunchAgents/com.me.sync.plist", ["Label": "com.me.sync", "ProgramArguments": [t.root + "/bin/sync-tool"]])
    // A dotfile of a missing tool, and of installed ones (by marker, by command).
    t.file(".gradle/caches/modules/a.jar", bytes: 5000)
    t.file(".cargo/bin/cargo")
    t.file(".cargo/registry/index/x", bytes: 3000)
    t.file(".npm/_cacache/x", bytes: 1000)
    // A user git repo in a dot folder and in a plain folder: the user's, never findings.
    t.file(".dotfiles/.git/HEAD", "ref: refs/heads/main")
    t.file(".dotfiles/zshrc")
    t.file("myrepo/.git/HEAD", "ref: refs/heads/main")
    // A dot folder nobody is named after.
    t.file(".mysterytool/state.db", bytes: 700)
    // nvm: old (finding), active through the default alias, pinned by a project (both kept).
    t.file(".nvm/nvm.sh")
    t.file(".nvm/alias/default", "22\n")
    t.file(".nvm/versions/node/v18.20.0/bin/node", bytes: 4000)
    t.file(".nvm/versions/node/v20.11.1/bin/node", bytes: 4000)
    t.file(".nvm/versions/node/v22.11.0/bin/node", bytes: 4000)
    t.file("Developer/shop/.nvmrc", "20\n")
    t.file("Developer/shop/package.json", "{}")
    // AI models of an uninstalled tool, inside that tool's own leftover folder.
    t.file(".ollama/models/blobs/sha256-1", bytes: 9000)
    t.file(".ollama/history", bytes: 100)
    // A ~/Library folder macOS does not make, one owned by an installed app.
    t.file("Library/OldVendorThing/data", bytes: 400)
    plist(
        t, "Applications/Slack.app/Contents/Info.plist",
        ["CFBundleIdentifier": "com.tinyspeck.slackmacgap", "CFBundleName": "Slack", "CFBundleShortVersionString": "4.47"])
    t.file("Library/Slack/cache", bytes: 300)
    // XDG folders: entries checked one by one.
    t.file(".config/gh/hosts.yml")
    t.file(".config/oldtool/config.toml", bytes: 50)
    t.file(".config/zsh-extra/x")
    return t
}

@Test func freshAcceptanceFixture() async {
    let t = acceptanceHome()
    let f = finder(
        t, tools: ["node", "zsh"],
        uninstaller: StubUninstaller(leftovers: [
            Leftover(
                path: "~/Library/Application Support/GoneApp", bytes: 1234, confidence: .certain, reason: "named after GoneApp",
                preselected: true),
            Leftover(
                path: "~/Documents/GoneApp Exports", bytes: 99, confidence: .likely, reason: "named after GoneApp", preselected: false),
            Leftover(path: "~/.ssh/goneapp_key", bytes: 1, confidence: .likely, reason: "named after GoneApp", preselected: false),
        ]))
    let found = await f.findings()
    func tilde(_ p: String) -> String { p.hasPrefix(t.root + "/") ? "~" + p.dropFirst(t.root.count) : p }
    let paths = Set(found.map { tilde($0.path) })

    #expect(
        paths == [
            "~/Library/LaunchAgents/com.gone.agent.plist", "~/Library/LaunchAgents/com.gone.script.plist", "~/.gradle",
            "~/.mysterytool", "~/.nvm/versions/node/v18.20.0", "~/.ollama", "~/.ollama/models", "~/Library/OldVendorThing",
            "~/Library/Application Support/GoneApp",
        ], "~/.config entries are the user's configuration or an installed tool's")
    let byPath = Dictionary(uniqueKeysWithValues: found.map { (tilde($0.path), $0) })
    #expect(byPath["~/Library/LaunchAgents/com.gone.agent.plist"]?.kind == .launchItem)
    #expect(byPath["~/Library/LaunchAgents/com.gone.agent.plist"]?.confidence == .certain)
    #expect(byPath["~/Library/LaunchAgents/com.gone.script.plist"]?.reason.contains("/nonexistent/clmfm/run.sh") == true)
    #expect(byPath["~/.gradle"]?.kind == .dotfile)
    #expect(byPath["~/.gradle"]?.confidence == .possible, "a name match is a guess")
    #expect(byPath["~/Library/LaunchAgents/com.gone.script.plist"]?.confidence == .likely)
    #expect(byPath["~/.gradle"]?.bytes ?? 0 >= 5000)
    #expect(byPath["~/.mysterytool"]?.confidence == .possible)
    #expect(byPath["~/.nvm/versions/node/v18.20.0"]?.kind == .toolchain)
    #expect(byPath["~/.ollama/models"]?.kind == .aiModel)
    #expect(byPath["~/.ollama/models"]?.owner == Owner.none)
    #expect(byPath["~/Library/OldVendorThing"]?.kind == .other)
    #expect(byPath["~/Library/Application Support/GoneApp"]?.kind == .appLeftover)
    #expect(byPath["~/Library/Application Support/GoneApp"]?.bytes == 1234, "D's size is kept, not re-measured")

    // Nested findings never count the same bytes twice: ~/.ollama reports only what is outside models.
    let ollama = byPath["~/.ollama"]!.bytes, models = byPath["~/.ollama/models"]!.bytes
    #expect(models >= 9000 && ollama < 9000)

    // Nothing the user keeps, nothing with an owner.
    for f in found {
        #expect(!f.path.contains("/Documents/") && !f.path.contains("/.ssh") && !f.path.contains("/Keychains"))
        #expect(f.owner != .user && f.owner != .system)
    }
    let s = f.score(found)
    let sure = found.filter { $0.owner == .none && $0.kind != .aiModel && $0.confidence != .possible }
    #expect(Set(sure.map(\.kind)) == [.launchItem, .toolchain, .appLeftover], "guesses and models are not in the score")
    #expect(s.items == sure.count)
    #expect(s.bytes == sure.reduce(0) { $0 + $1.bytes })
}

@Test func installedToolsAndAppsOwnTheirFolders() async {
    let t = Tree()
    t.file(".gradle/caches/x")
    t.file(".ollama/models/blob", bytes: 10)
    t.file("Library/Google/stuff")
    plist(
        t, "Applications/Google Chrome.app/Contents/Info.plist",
        ["CFBundleIdentifier": "com.google.Chrome", "CFBundleName": "Google Chrome"])
    plist(t, "Applications/Ollama.app/Contents/Info.plist", ["CFBundleIdentifier": "com.electron.ollama", "CFBundleName": "Ollama"])
    let found = await finder(t, tools: ["java"]).findings()
    #expect(!found.contains { $0.path.hasSuffix("/.gradle") }, "gradle runs on any JDK")
    #expect(!found.contains { $0.path.hasSuffix("/Library/Google") }, "a vendor folder of an installed app")
    let models = found.first { $0.path.hasSuffix("/.ollama/models") }
    #expect(models?.owner == .app(bundleID: "com.electron.ollama"), "models are reported with their owner, for review")
    #expect(!found.contains { $0.path.hasSuffix("/.ollama") })
    #expect(finder(t).score(found).items == 0)
}

// MARK: - Launch and login items

@Test func launchTargets() {
    let t = Tree()
    plist(t, "a.plist", ["Program": "/usr/bin/true"])
    plist(t, "b.plist", ["ProgramArguments": ["/usr/bin/python3", "/opt/x/agent.py"]])
    plist(t, "c.plist", ["ProgramArguments": ["/bin/zsh", "-lc", "cd ~ && echo hi"]])
    plist(t, "d.plist", ["ProgramArguments": ["relative-tool"]])
    #expect(LaunchItems.target(ofPlist: t.root + "/a.plist")?.path == "/usr/bin/true")
    #expect(LaunchItems.target(ofPlist: t.root + "/b.plist")?.path == "/opt/x/agent.py")
    #expect(LaunchItems.target(ofPlist: t.root + "/c.plist")?.path == nil, "unclear: never reported")
    #expect(LaunchItems.target(ofPlist: t.root + "/d.plist")?.path == nil)
}

@Test func loginItemsFromBTM() {
    let t = Tree()
    t.dir("Applications/Here.app")
    let dump = """
        ========================
         Records for UID 0 : FFFF
        ========================
         #1:
                         Name: RootThing
                         Type: login item (0x4)
                          URL: file:///Applications/NotMine.app/
        ========================
         Records for UID 501 : A751
        ========================

         Items:

         #1:
                         Name: Gone
                         Type: app (0x2)
                  Disposition: [enabled, allowed, notified] (0xb)
                   Identifier: 2.com.gone.app
                          URL: file:///nonexistent/Gone.app/
         #2:
                         Name: Gone Helper
                         Type: login item (0x4)
                   Identifier: 4.com.gone.helper
                          URL: Contents/Library/LoginItems/Helper.app
            Parent Identifier: 2.com.gone.app
         #3:
                         Name: Here
                         Type: app (0x2)
                   Identifier: 2.com.here
                          URL: /Users/501/Applications/Here.app
         #4:
                         Name: Here Helper
                         Type: login item (0x4)
                   Disposition: [disabled, allowed, notified] (0xa)
                   Identifier: 4.com.here.helper
                          URL: Contents/Library/LoginItems/Missing.app
            Parent Identifier: 2.com.here
         #5:
                         Name: zsh
                         Type: legacy agent (0x10008)
                          URL: /Users/501/Library/LaunchAgents/x.plist
        """
    let records = LaunchItems.parseBTM(dump, uid: 501)
    #expect(records.count == 5, "only this user's records")
    let found = LaunchItems.loginFindings(records, home: t.root, uid: 501)
    #expect(found.map(\.path) == ["/nonexistent/Gone.app", t.root + "/Applications/Here.app/Contents/Library/LoginItems/Missing.app"])
    #expect(found.allSatisfy { $0.kind == .loginItem && $0.owner == .none })
    #expect(found[1].reason.contains("disabled"))
}

// MARK: - Toolchains

@Test func versionSpecsMatch() {
    #expect(Toolchains.matches("v22.11.0", "22"))
    #expect(Toolchains.matches("v22.11.0", "v22.11"))
    #expect(!Toolchains.matches("v2.0.0", "22"))
    #expect(Toolchains.matches("stable-aarch64-apple-darwin", "stable"))
    #expect(Toolchains.matches("1.82.0-aarch64-apple-darwin", "1.82"))
    #expect(Toolchains.matches("3.12.1", "python-3.12"))
    #expect(!Toolchains.matches("3.1.2", "3.12"))
}

@Test func pinFiles() {
    let t = Tree()
    t.file("a/.tool-versions", "nodejs 20.1.0\npython 3.11.4 3.12.0\n# comment\n")
    t.file("a/rust-toolchain.toml", "[toolchain]\nchannel = \"1.80.0\"\n")
    t.file("a/mise.toml", "[tools]\nnode = \"22\"\nruby = \"3.3\"\n[env]\nFOO = \"1\"\n")
    t.file("a/.sdkmanrc", "java=21.0.2-tem\n")
    t.file("deep/1/2/3/4/5/6/7/.nvmrc", "16")
    t.file("b/node_modules/x/.nvmrc", "14")
    let pins = Toolchains.projectPins(roots: [t.root])
    #expect(Set(pins["node"]?.specs ?? []) == ["20.1.0", "22", "16"], "no depth limit; node_modules is skipped")
    #expect(Set(pins["python"]?.specs ?? []) == ["3.11.4", "3.12.0"])
    #expect(pins["rust"]?.specs == ["1.80.0"])
    #expect(pins["ruby"]?.specs == ["3.3"])
    #expect(pins["java"]?.specs == ["21.0.2-tem"])
    #expect(pins["FOO"] == nil)
}

@Test func activeVersionsOfManagers() {
    let t = Tree()
    t.file(".nvm/alias/default", "lts/*")
    t.file(".nvm/alias/lts/*", "lts/jod")
    t.file(".nvm/alias/lts/jod", "v22.11.0")
    #expect(Toolchains.nvmDefault(t.root, installed: []) == ["v22.11.0"])
    t.file(
        ".rustup/settings.toml", "default_toolchain = \"stable-aarch64-apple-darwin\"\n[overrides]\n\"/x/proj\" = \"nightly-2024-01-01\"\n")
    #expect(Toolchains.rustupActive(t.root) == ["stable-aarch64-apple-darwin", "nightly-2024-01-01"])
    t.file(".pyenv/version", "system\n")
    #expect(Toolchains.versionFile(t.root + "/.pyenv/version") == nil, "system Python: cannot tell, keep all")
}

@Test func unknownActiveVersionKeepsEverything() {
    let t = Tree()
    t.file(".pyenv/versions/3.10.0/bin/python")
    t.file(".pyenv/versions/3.12.0/bin/python")
    #expect(Toolchains.findings(home: t.root, isolated: true, catalog: nil, pins: [:]).isEmpty)
    t.file(".pyenv/version", "3.12.0")
    let old = Toolchains.findings(home: t.root, isolated: true, catalog: nil, pins: [:]).map { ($0.path as NSString).lastPathComponent }
    #expect(old == ["3.10.0"])
    #expect(
        Toolchains.findings(home: t.root, isolated: true, catalog: nil, pins: ["python": .init(specs: ["3.10"])]).isEmpty,
        "pinned by a project")
}

@Test func pyenvVirtualenvKeepsItsPython() throws {
    let t = Tree()
    t.file(".pyenv/version", "3.12.0")
    t.file(".pyenv/versions/3.12.0/bin/python")
    t.file(".pyenv/versions/3.9.0/envs/work/bin/python")
    try FileManager.default.createSymbolicLink(
        atPath: t.root + "/.pyenv/versions/work", withDestinationPath: t.root + "/.pyenv/versions/3.9.0/envs/work")
    #expect(Toolchains.findings(home: t.root, isolated: true, catalog: nil, pins: [:]).isEmpty)
}

@Test func simulatorRuntimesNoDeviceUses() {
    let runtimes = """
        {"A": {"deletable": true, "identifier": "A", "platformIdentifier": "com.apple.platform.iphonesimulator", "runtimeIdentifier": "rt.iOS-17-5", "version": "17.5", "sizeBytes": 7000000000, "path": "/S/a.dmg", "runtimeBundlePath": "/V/iOS 17.5.simruntime"},
         "B": {"deletable": true, "identifier": "B", "platformIdentifier": "com.apple.platform.iphonesimulator", "runtimeIdentifier": "rt.iOS-18-0", "version": "18.0", "sizeBytes": 8000000000, "path": "/S/b.dmg"},
         "C": {"deletable": true, "identifier": "C", "platformIdentifier": "com.apple.platform.iphonesimulator", "runtimeIdentifier": "rt.iOS-16-0", "version": "16.0", "sizeBytes": 6000000000, "path": "/S/c.dmg"}}
        """
    let devices = #"{"devices": {"rt.iOS-16-0": [{"name": "iPhone 14"}], "rt.iOS-18-0": []}}"#
    let runner = CommandRunner { argv, _ in
        argv.contains("runtime") ? CommandResult(status: 0, output: runtimes) : CommandResult(status: 0, output: devices)
    }
    let found = Simulators.findings(runner: runner)
    #expect(found.map(\.path) == ["/S/a.dmg"], "18.0 is newest, 16.0 has a simulator")
    #expect(found.first?.bytes == 7_000_000_000)
    #expect(found.first?.reason.contains("simctl runtime delete A") == true)
}

// MARK: - Baseline and owners

@Test func shippedBaselineKeepsTheUsersThings() {
    let b = testBaseline
    #expect(!b.about.isEmpty, "the file says how it was built")
    for n in ["Desktop", "Documents", "Library", "Pictures", ".Trash"] { #expect(b.has(n, in: .home)) }
    #expect(b.has("com.apple.whatever", in: .homeLibrary))
    #expect(b.has("LaunchDaemons", in: .library))
    #expect(!b.has(".gradle", in: .home))
    for p in ["/h/Documents", "/h/Desktop/a", "/h/.ssh/id", "/h/Library/Keychains/x", "/h/Pictures/P.photoslibrary", "/x/Y.musiclibrary/a"]
    {
        #expect(b.isKept(p, home: "/h"), "\(p)")
    }
    #expect(!b.isKept("/h/.gradle", home: "/h"))
    // A folder that holds a kept path must not be reported whole either.
    for p in ["/h/.docker", "/h/Library/Application Support/Google", "/h/.config", "/h/.terraform.d"] {
        #expect(b.holdsKept(p, home: "/h", exists: { _ in true }), "\(p)")
    }
}

@Test func namesInferOwners() {
    #expect(Hints.inferred(".foorc").tool == "foo")
    #expect(Hints.inferred(".aider-desk").tool == "aider")
    #expect(Hints.hint(for: ".claude.json.tmp.3250.b8")?.tool == "claude")
    #expect(Hints.hint(for: ".zshrc.bak.17961")?.tool == "zsh")
    let apps = AppIndex([
        InstalledApp(bundleID: "com.tinyspeck.slackmacgap", name: "Slack", path: "/A/Slack.app", version: nil, bytes: 0, cask: nil)
    ])
    #expect(apps.owner(of: "Slack") != nil)
    #expect(apps.owner(of: "com.tinyspeck.slackmacgap.ShipIt") != nil)
    #expect(apps.owner(of: "tinyspeck") != nil, "vendor folder")
    #expect(apps.owner(of: "Slacker") == nil)
}
