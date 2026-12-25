import Foundation
import Testing

@testable import CleanKit

// Data-safety cases from the review of stream G. Fixture homes only.

private func tilde(_ t: Tree, _ p: String) -> String { p.hasPrefix(t.root + "/") ? "~" + p.dropFirst(t.root.count) : p }

/// No finding is the path itself, or a folder that holds it.
private func covers(_ found: [FreshFinding], _ t: Tree, _ rel: String) -> Bool {
    let p = t.root + "/" + rel
    return found.contains { p == $0.path || p.hasPrefix($0.path + "/") }
}

// MARK: 1. Kept paths never leave through a parent

@Test func keptPathInsideAReportedFolderIsNeverCovered() async {
    let t = Tree()
    // ~/.docker/config.json is kept (registry logins); docker is not installed.
    t.file(".docker/config.json", "{\"auths\":{}}")
    t.file(".docker/contexts/meta/x", bytes: 500)
    // An orphan from D that holds a browser profile.
    t.file("Library/Application Support/Google/Chrome/Default/Cookies")
    t.file("Library/Application Support/Google/OldUpdater/x", bytes: 300)
    let orphan = Leftover(
        path: "~/Library/Application Support/Google", bytes: 999, confidence: .likely, reason: "vendor of a removed app", preselected: false
    )
    let found = await finder(t, uninstaller: StubUninstaller(leftovers: [orphan])).findings()
    #expect(!covers(found, t, ".docker/config.json"))
    #expect(!covers(found, t, "Library/Application Support/Google/Chrome/Default/Cookies"))
    // What is not kept is still found, split out of the parent.
    #expect(found.contains { tilde(t, $0.path) == "~/.docker/contexts" })
    #expect(found.contains { tilde(t, $0.path) == "~/Library/Application Support/Google/OldUpdater" })
}

@Test func foldersHoldingKeysOrCredentialsAreNotReported() async {
    let t = Tree()
    t.file(".oldtool/certs/server.key", "binary")
    t.file(".othertool/deep/a/b/id.pem", "-----BEGIN OPENSSH " + "PRIVATE KEY-----\nabc\n")
    t.file(".certsonly/ca.pem", "-----BEGIN CERTIFICATE-----\nabc\n")
    t.file(".vaulted/store.kdbx")
    t.file(".cloudtool/credentials.json", "{}")
    t.file(".walletapp/wallet.dat")
    t.file("Library/OldVendor/Photos.photoslibrary/db")
    let found = await finder(t).findings()
    for rel in [".oldtool", ".othertool", ".vaulted", ".cloudtool", ".walletapp", "Library/OldVendor"] {
        #expect(!covers(found, t, rel + "/x"), "\(rel) holds a key or credentials")
    }
    #expect(found.contains { tilde(t, $0.path) == "~/.certsonly" }, "public certificates are not secrets")
}

@Test func keptCoversAncestorsToo() {
    let b = testBaseline
    #expect(b.holdsKept("/h/.docker", home: "/h", exists: { _ in true }))
    #expect(b.holdsKept("/h/Library/Application Support/Google", home: "/h", exists: { _ in true }))
    #expect(!b.holdsKept("/h/.docker", home: "/h", exists: { _ in false }), "only when the kept path is there")
    #expect(!b.holdsKept("/h/.gradle", home: "/h", exists: { _ in true }))
}

// MARK: 2. Credentials and user config are the user's

@Test func credentialsAndUserConfigAreNeverFindings() async {
    let t = Tree()
    for f in [
        ".pgpass", ".my.cnf", ".vault-token", ".aliases", ".gitignore_global", ".p10k.zsh", ".zshrc.local", ".yarnrc", ".wakatime.cfg",
    ] {
        t.file(f)
    }
    t.file(".terraform.d/credentials.tfrc.json", "{}")
    t.file(".terraform.d/plugin-cache/x", bytes: 100)
    t.file(".config/sops/age/keys.txt")
    t.file(".config/nvim/init.lua")
    t.file(".config/karabiner/karabiner.json")
    t.file(".config/rclone/rclone.conf")
    t.file(".electrum/wallets/default_wallet")
    let f = finder(t)
    let found = await f.findings()
    for rel in [
        ".pgpass", ".my.cnf", ".vault-token", ".aliases", ".gitignore_global", ".p10k.zsh", ".zshrc.local", ".yarnrc", ".wakatime.cfg",
        ".terraform.d/credentials.tfrc.json", ".config/sops/age/keys.txt", ".config/nvim/init.lua", ".config/karabiner/karabiner.json",
        ".config/rclone/rclone.conf", ".electrum/wallets/default_wallet",
    ] {
        #expect(!covers(found, t, rel), "\(rel)")
    }
}

// MARK: 3. Launch items

@Test func launchTargetsOnlyWhenClear() {
    let t = Tree()
    plist(t, "a.plist", ["ProgramArguments": ["/bin/sh", "-c", "/opt/a/run.sh && /opt/b/other.sh"]])
    plist(t, "b.plist", ["ProgramArguments": ["/bin/sh", "-c", "/opt/a/run.sh --daily"]])
    plist(t, "c.plist", ["ProgramArguments": ["/bin/sh", "-c", "/opt/My\\ App/run.sh"]])
    plist(t, "d.plist", ["ProgramArguments": ["/bin/sh", "-c", " /opt/a/run.sh "]])
    #expect(LaunchItems.target(ofPlist: t.root + "/a.plist")?.path == nil, "a command line, not one path")
    #expect(LaunchItems.target(ofPlist: t.root + "/b.plist")?.path == nil)
    #expect(LaunchItems.target(ofPlist: t.root + "/c.plist")?.path == "/opt/My App/run.sh")
    #expect(LaunchItems.target(ofPlist: t.root + "/d.plist")?.path == "/opt/a/run.sh")
}

@Test func launchItemsMissingMeansENOENTOnly() async {
    let t = Tree()
    plist(t, "Library/LaunchAgents/direct.plist", ["Program": "/nonexistent/clmfm/tool"])
    plist(t, "Library/LaunchAgents/script.plist", ["ProgramArguments": ["/usr/bin/python3", "/nonexistent/clmfm/agent.py"]])
    plist(t, "Library/LaunchAgents/external.plist", ["Program": "/Volumes/ClmfmNoSuchDisk/tool"])
    // A program we may not look at: unknown, not missing.
    t.file("locked/tool")
    chmod(t.root + "/locked", 0)
    defer { chmod(t.root + "/locked", 0o755) }
    plist(t, "Library/LaunchAgents/locked.plist", ["Program": t.root + "/locked/tool"])
    let found = await finder(t).findings().filter { $0.kind == .launchItem }
    let by = Dictionary(uniqueKeysWithValues: found.map { (($0.path as NSString).lastPathComponent, $0) })
    #expect(Set(by.keys) == ["direct.plist", "script.plist"])
    #expect(by["direct.plist"]?.confidence == .certain)
    #expect(by["script.plist"]?.confidence == .likely, "found through an interpreter's arguments")
}

// MARK: 4. Toolchains fail closed

private func nvmHome(_ versions: [String], default d: String) -> Tree {
    let t = Tree()
    t.file(".nvm/nvm.sh")
    t.file(".nvm/alias/default", d)
    for v in versions { t.file(".nvm/versions/node/\(v)/bin/node") }
    return t
}

private func oldToolchains(_ t: Tree) async -> [String] {
    await finder(t, tools: ["node"]).findings().filter { $0.kind == .toolchain }.map { ($0.path as NSString).lastPathComponent }.sorted()
}

@Test func nvmAliasPinsKeepTheirVersion() async {
    let t = nvmHome(["v16.20.0", "v18.20.0", "v22.11.0"], default: "22")
    t.file(".nvm/alias/lts/hydrogen", "v18.20.0")
    t.file("Developer/api/.nvmrc", "lts/hydrogen\n")
    #expect(await oldToolchains(t) == ["v16.20.0"], "hydrogen is v18: pinned")
}

@Test func unreadablePinKeepsEveryVersion() async {
    let t = nvmHome(["v16.20.0", "v18.20.0", "v22.11.0"], default: "22")
    t.file("Developer/api/.nvmrc", "lts/unknown-codename\n")
    #expect(await oldToolchains(t).isEmpty, "cannot tell what the project needs")
    let u = nvmHome(["v16.20.0", "v22.11.0"], default: "22")
    u.file("Developer/api/.nvmrc", "20\n")
    #expect(await oldToolchains(u).isEmpty, "a pin no installed version satisfies: something is off, keep all")
}

@Test func misePinShapesAndLegacyRustToolchain() {
    let t = Tree()
    t.file("a/mise.toml", "[tools]\nnode = [\"18\", \"20\"]\npython = { version = \"3.11\", virtualenv = \".venv\" }\ngo = \"1.22\"\n")
    t.file("b/.mise.toml", "[tools.ruby]\nversion = \"3.3\"\n")
    t.file("c/rust-toolchain", "[toolchain]\nchannel = \"1.80.0\"\ncomponents = [\"rustfmt\"]\n")
    t.file("d/rust-toolchain", "nightly-2024-05-01\n")
    t.file("e/mise.toml", "[tools]\njava = { something = [\n")
    let pins = Toolchains.projectPins(roots: [t.root])
    #expect(Set(pins["node"]?.specs ?? []) == ["18", "20"])
    #expect(pins["python"]?.specs == ["3.11"])
    #expect(pins["go"]?.specs == ["1.22"])
    #expect(pins["ruby"]?.specs == ["3.3"])
    #expect(Set(pins["rust"]?.specs ?? []) == ["1.80.0", "nightly-2024-05-01"])
    #expect(pins["java"]?.unreadable == true, "a pin we cannot parse keeps every version")
    #expect(pins["node"]?.unreadable == false)
}

// MARK: 5-7. Baseline, login items, score

@Test func baselineHasFirstLoginLibraryFolders() {
    for n in ["Saved Application State", "KeyBindings", "Scripts", "Dictionaries", "SyncedPreferences", "MobileDevice"] {
        #expect(testBaseline.has(n, in: .homeLibrary), "\(n)")
    }
}

@Test func loginItemsAreNotReadUnlessAsked() {
    let c = FreshConfig(baseline: testBaseline, home: "/nonexistent", isolated: false, runner: .none, tools: .fixed([]))
    #expect(c.readLoginItems == false, "sfltool may ask for a password: only on request")
}

@Test func scoreCountsOnlySureLeftovers() async {
    let t = Tree()
    t.file(".gradle/caches/x", bytes: 5000)
    t.file(".ollama/models/blob", bytes: 9000)
    plist(t, "Library/LaunchAgents/gone.plist", ["Program": "/nonexistent/clmfm/tool"])
    let f = finder(t)
    let found = await f.findings()
    #expect(found.first { $0.path.hasSuffix("/.gradle") }?.confidence == .possible, "a name match is a guess")
    let s = f.score(found)
    #expect(s.items == 1, "the launch agent; not the guessed dotfile, never the models")
    #expect(s.bytes == found.first { $0.kind == .launchItem }?.bytes)
    let maybe = f.possible(found)
    let guesses = found.filter { $0.kind == .dotfile }
    #expect(maybe.items == 2 && maybe.bytes == guesses.reduce(0) { $0 + $1.bytes }, "models are never in a score")
}

// MARK: Owner map

@Test func ownerMapSaysWhoOwnsWhat() async {
    let t = Tree()
    t.file(".aliases")
    t.file(".dotfiles/.git/HEAD")
    t.file(".ssh/id_ed25519")
    t.file(".cargo/bin/cargo")
    t.file(".config/nvim/init.lua")
    t.file(".mystery/x")
    let map = await finder(t).ownerMap()
    let by = Dictionary(uniqueKeysWithValues: map.map { (tilde(t, $0.path), $0.owner) })
    #expect(by["~/.aliases"] == .user)
    #expect(by["~/.dotfiles"] == .user)
    #expect(by["~/.ssh"] == .user)
    #expect(by["~/.config/nvim"] == .user)
    #expect(by["~/.cargo"] == .tool(name: "cargo"))
    #expect(by["~/.mystery"] == Owner.none)
    let found = await finder(t).findings()
    #expect(found.allSatisfy { $0.owner != .user && $0.owner != .system })
}

// MARK: Second review round

@Test func aFlagsValueIsNeverTakenForTheScript() {
    let t = Tree()
    func target(_ args: [String]) -> String? {
        plist(t, "x.plist", ["ProgramArguments": args])
        return LaunchItems.target(ofPlist: t.root + "/x.plist")?.path
    }
    #expect(target(["/usr/bin/python3", "-W", "/x", "/bin/real.py"]) == nil)
    #expect(target(["/usr/bin/perl", "-I", "/gone/lib", "script"]) == nil)
    #expect(target(["/usr/bin/env", "-u", "/x", "/bin/ls"]) == nil)
    #expect(target(["/usr/local/bin/node", "--require", "/gone/hook.js", "server.js"]) == nil)
    #expect(target(["/usr/bin/python3", "-u", "/opt/x/agent.py"]) == nil, "only shells have flags we know take no value")
    #expect(target(["/bin/sh", "-o", "pipefail", "/opt/x/run.sh"]) == nil)
    // Still read: no flags, a shell's no-argument flags, and -c with a single path.
    #expect(target(["/usr/bin/python3", "/opt/x/agent.py"]) == "/opt/x/agent.py")
    #expect(target(["/bin/bash", "-x", "-e", "/opt/x/run.sh"]) == "/opt/x/run.sh")
    #expect(target(["/bin/zsh", "-l", "-c", "/opt/x/run.sh"]) == "/opt/x/run.sh")
    #expect(target(["/bin/zsh", "-lc", "/opt/x/run.sh"]) == "/opt/x/run.sh")
    #expect(target(["/usr/bin/env", "FOO=1", "/opt/x/tool"]) == "/opt/x/tool")
}

@Test func certainOnlyForAnAbsoluteProgram() {
    let t = Tree()
    func target(_ dict: [String: Any]) -> LaunchItems.Target? {
        plist(t, "x.plist", dict)
        return LaunchItems.target(ofPlist: t.root + "/x.plist")
    }
    #expect(target(["Program": "/opt/x/tool"]) == .init(path: "/opt/x/tool", direct: true))
    #expect(target(["ProgramArguments": ["/opt/x/tool", "--serve"]])?.direct == true)
    #expect(target(["ProgramArguments": ["~/bin/tool"]])?.direct != true, "launchd does not expand ~: not a sure program")
    #expect(target(["ProgramArguments": ["/usr/bin/python3", "/opt/x/agent.py"]])?.direct == false)
    #expect(target(["ProgramArguments": ["tool"]]) == nil)
}

@Test func unparsableLoginItemURLIsNoFinding() {
    #expect(LaunchItems.filePath(ofURL: "file:///nonexistent/Gone.app/") == "/nonexistent/Gone.app")
    #expect(LaunchItems.filePath(ofURL: "file:///nonexistent/Gone.app/", parse: { _ in nil }) == nil)
    #expect(LaunchItems.filePath(ofURL: "/Applications/X.app") == "/Applications/X.app")
}

@Test func pinWalkThatCannotSeeEverythingIsOnlyAGuess() async {
    // No depth limit: a pin far down is still a pin.
    let deep = nvmHome(["v16.20.0", "v22.11.0"], default: "22")
    deep.file("Developer/a/b/c/d/e/f/g/h/i/j/k/.nvmrc", "16")
    let pins = Toolchains.projectPins(roots: [deep.root + "/Developer"])
    #expect(pins["node"]?.specs == ["16"] && pins[Toolchains.incomplete] == nil)
    #expect(await oldToolchains(deep).isEmpty, "v16 is pinned, however deep the project")
    #expect(Toolchains.projectPins(roots: [deep.root + "/Developer"], maxFolders: 5)[Toolchains.incomplete]?.unreadable == true)
    // No project root at all: we know nothing about pins.
    #expect(Toolchains.projectPins(roots: [])[Toolchains.incomplete]?.unreadable == true)
    // An unreadable folder.
    let locked = Tree()
    locked.file("r/secret/x")
    chmod(locked.root + "/r/secret", 0)
    defer { chmod(locked.root + "/r/secret", 0o755) }
    #expect(Toolchains.projectPins(roots: [locked.root + "/r"])[Toolchains.incomplete]?.unreadable == true)

    let t = nvmHome(["v16.20.0", "v22.11.0"], default: "22")  // no project root
    let f = finder(t, tools: ["node"])
    let found = await f.findings().filter { $0.kind == .toolchain }
    #expect(found.map { ($0.path as NSString).lastPathComponent } == ["v16.20.0"])
    #expect(found.first?.confidence == .possible, "reported, but as a guess")
    #expect(f.score(found).items == 0)
}

@Test func dottedTomlKeysAndMoreMiseFiles() {
    let t = Tree()
    t.file("a/rust-toolchain.toml", "toolchain.channel = \"1.75.0\"\n")
    t.file("b/mise.toml", "[tools]\nnode.version = \"20\"\nnode.postinstall = \"corepack enable\"\n")
    t.file("c/mise.toml", "tools.python = \"3.11\"\ntools.go.version = \"1.22\"\n")
    t.file("d/mise.local.toml", "[tools]\nruby = \"3.3\"\n")
    t.file("e/.mise.local.toml", "[tools]\njava = \"21\"\n")
    t.file("f/.mise/config.toml", "[tools]\nzig = \"0.13\"\n")
    t.file("g/.config/mise/config.toml", "[tools]\ndeno = \"2\"\n")
    let pins = Toolchains.projectPins(roots: [t.root])
    #expect(pins["rust"]?.specs == ["1.75.0"])
    #expect(pins["node"] == .init(specs: ["20"]))
    #expect(pins["python"]?.specs == ["3.11"])
    #expect(pins["go"]?.specs == ["1.22"])
    #expect(pins["ruby"]?.specs == ["3.3"])
    #expect(pins["java"]?.specs == ["21"])
    #expect(pins["zig"]?.specs == ["0.13"])
    #expect(pins["deno"]?.specs == ["2"])
}

@Test func foldersAreSplitAroundEnvFilesAndSecrets() async {
    let t = Tree()
    t.file(".oldapp/.env", "API_KEY=x")
    t.file(".oldapp/.env.production", "API_KEY=y")
    t.file(".oldapp/secrets.yaml", "k: v")
    t.file(".oldapp/conf/gradle.properties", "signing.password=x")
    t.file(".oldapp/conf/settings.xml")
    t.file(".oldapp/conf/gh.token")
    t.file(".oldapp/conf/login.keyring")
    t.file(".oldapp/conf/theme.json", bytes: 100)
    t.file(".oldapp/data/cache.db", bytes: 500)
    let found = await finder(t).findings()
    for rel in [
        ".env", ".env.production", "secrets.yaml", "conf/gradle.properties", "conf/settings.xml", "conf/gh.token", "conf/login.keyring",
    ] {
        #expect(!covers(found, t, ".oldapp/" + rel), "\(rel)")
    }
    #expect(Set(found.map { tilde(t, $0.path) }) == ["~/.oldapp/data", "~/.oldapp/conf/theme.json"])
}

@Test func aFolderRiddledWithSecretsIsLeftWhole() async {
    let t = Tree()
    for i in 0..<30 {
        t.file(".agentstuff/skill\(i)/.env", "K=v")
        t.file(".agentstuff/skill\(i)/notes.md")
    }
    let found = await finder(t).findings()
    #expect(found.isEmpty, "30 pieces around 30 secrets: not reported at all")
}

// MARK: Third review round

@Test func rulesWithoutAPinReaderStayGuesses() async throws {
    let t = Tree()
    t.file("Developer/app/README.md")
    for v in ["33.0.0", "34.0.0"] { t.file("Library/Android/sdk/build-tools/\(v)/aapt") }
    t.age("Library/Android/sdk/build-tools/33.0.0", days: 90)
    for v in ["11.0.2-tem", "17.0.9-tem", "21.0.2-tem"] { t.file(".sdkman/candidates/java/\(v)/bin/java") }
    t.age(".sdkman/candidates/java/11.0.2-tem", days: 90)
    t.file(".sdkman/bin/sdkman-init.sh")
    try FileManager.default.createSymbolicLink(
        atPath: t.root + "/.sdkman/candidates/java/current", withDestinationPath: t.root + "/.sdkman/candidates/java/21.0.2-tem")
    func rule(_ id: String, _ path: String, _ extra: String = "") -> Rule {
        Rule.make(
            "id = \"\(id)\"\nkind = \"provider\"\nprovider = \"versions\"\ncost = \"redownload\"\ntags = [\"toolchain\"]\n"
                + "params.path = \"\(path)\"\nparams.keep = 1\n" + extra)
    }
    var c = FreshConfig(
        baseline: testBaseline,
        catalog: Catalog(rules: [
            rule("android.sdk-build-tools", t.root + "/Library/Android/sdk/build-tools"),
            rule(
                "jvm.sdkman-java", t.root + "/.sdkman/candidates/java", "params.active = [\"\(t.root)/.sdkman/candidates/java/current\"]\n"),
        ]), home: t.root, isolated: true, projectRoots: [t.root + "/Developer"], runner: .none, tools: .fixed(["adb", "java"]))
    c.simulatorRuntimes = false
    let found = await OwnerMapFinder(config: c).findings().filter { $0.kind == .toolchain }
    let by = Dictionary(uniqueKeysWithValues: found.map { (($0.path as NSString).lastPathComponent, $0.confidence) })
    #expect(by == ["33.0.0": .possible, "11.0.2-tem": .likely], "no project file pins Android build-tools; .sdkmanrc pins java")
}

@Test func moreMiseConfigFiles() {
    let t = Tree()
    t.file("a/mise/config.toml", "[tools]\nnode = \"20\"\n")
    t.file("b/.config/mise.toml", "[tools]\npython = \"3.11\"\n")
    t.file("c/.config/mise/conf.d/ruby.toml", "[tools]\nruby = \"3.3\"\n")
    t.file("d/mise.production.toml", "[tools]\ngo = \"1.22\"\n")
    t.file("e/.mise.ci.toml", "[tools]\ndeno = \"2\"\n")
    let pins = Toolchains.projectPins(roots: [t.root])
    #expect(pins["node"]?.specs == ["20"])
    #expect(pins["python"]?.specs == ["3.11"])
    #expect(pins["ruby"]?.specs == ["3.3"])
    #expect(pins["go"]?.specs == ["1.22"])
    #expect(pins["deno"]?.specs == ["2"])
}

@Test func hiddenAndLinkedFoldersAreWalkedOrFailClosed() throws {
    let t = Tree()
    t.file("r/.work/api/.nvmrc", "18")
    t.file("r/real/web/.nvmrc", "20")
    let fm = FileManager.default
    try fm.createSymbolicLink(atPath: t.root + "/r/alias", withDestinationPath: t.root + "/r/real")
    try fm.createSymbolicLink(atPath: t.root + "/r/real/loop", withDestinationPath: t.root + "/r")
    let pins = Toolchains.projectPins(roots: [t.root + "/r"])
    #expect(Set(pins["node"]?.specs ?? []) == ["18", "20"], "hidden folders are walked; a loop ends")
    #expect(pins[Toolchains.incomplete] == nil, "links inside the root are followed, once")
    // A link that leaves the root: projects we did not look at.
    t.file("elsewhere/x/.nvmrc", "16")
    try fm.createSymbolicLink(atPath: t.root + "/r/out", withDestinationPath: t.root + "/elsewhere")
    #expect(Toolchains.projectPins(roots: [t.root + "/r"])[Toolchains.incomplete]?.unreadable == true)
}

@Test func aDroppedProjectRootMakesToolchainsGuesses() async {
    let t = nvmHome(["v16.20.0", "v22.11.0"], default: "22")
    t.file("Developer/app/README.md")
    t.file("Library/CloudStorage/Drive/code/app/.nvmrc", "16")
    var c = FreshConfig(
        baseline: testBaseline, home: t.root, isolated: true,
        projectRoots: [t.root + "/Developer", t.root + "/Library/CloudStorage/Drive/code"], runner: .none, tools: .fixed(["node"]))
    c.simulatorRuntimes = false
    let found = await OwnerMapFinder(config: c).findings().filter { $0.kind == .toolchain }
    #expect(found.map(\.confidence) == [.possible], "a cloud root is not walked, so its pins are unknown")
}

@Test func homeFolderPinsAreGlobalPins() async {
    let t = nvmHome(["v16.20.0", "v18.20.0", "v22.11.0"], default: "22")
    t.file("Developer/app/README.md")
    t.file(".nvmrc", "16")
    t.file(".tool-versions", "nodejs 18.20.0\n")
    #expect(await oldToolchains(t).isEmpty)
    let p = Tree()
    p.file(".pyenv/version", "3.12.0")
    for v in ["3.10.0", "3.11.0", "3.12.0"] { p.file(".pyenv/versions/\(v)/bin/python") }
    p.file(".python-version", "3.10.0")
    p.file(".config/mise/config.toml", "[tools]\npython = \"3.11\"\n")
    #expect(Toolchains.findings(home: p.root, isolated: true, catalog: nil, pins: [:]).isEmpty)
}

@Test func loginItemURLsMustBeFilePaths() {
    #expect(LaunchItems.filePath(ofURL: "https://example.com/Gone.app") == nil)
    #expect(LaunchItems.filePath(ofURL: "smb://server/share/Gone.app") == nil)
    #expect(LaunchItems.filePath(ofURL: "") == nil)
    #expect(LaunchItems.filePath(ofURL: "file://") == nil)
    #expect(LaunchItems.filePath(ofURL: "Contents/Library/LoginItems/Helper.app") == "Contents/Library/LoginItems/Helper.app")
    let dump = " Records for UID 501 : A\n #1:\n   Type: login item (0x4)\n   Identifier: 4.x\n   URL: https://example.com/Gone.app\n"
    #expect(LaunchItems.loginFindings(LaunchItems.parseBTM(dump, uid: 501), home: "/nonexistent", uid: 501).isEmpty)
}

// MARK: Held orphans stay out of the score

@Test func orphansTheUninstallerHeldAreOnlyGuesses() async {
    let t = Tree()
    t.file("Library/Containers/com.gone.app/Data/x", bytes: 4000)
    let held = Leftover(
        path: "~/Library/Containers/com.gone.app", bytes: 4000, confidence: .likely,
        reason: "could not be read (grant Full Disk Access to check)", preselected: false)
    let f = finder(t, uninstaller: StubUninstaller(leftovers: [held]))
    let found = await f.findings()
    let hit = found.first { tilde(t, $0.path) == "~/Library/Containers/com.gone.app" }
    #expect(hit?.confidence == .possible)
    #expect(f.score(found).items == 0)
}
