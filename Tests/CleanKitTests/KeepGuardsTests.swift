import Darwin
import Foundation
import Testing

@testable import CleanKit

// Keep guards: live sockets, keep rules, Mail's
// untouched copies. Fixture trees only.

private let userCaches = Rule.make(
    "id = \"system.app-caches\"\nkind = \"path\"\npaths = [\"~/Library/Caches\"]\neach = true\ncost = \"rebuild\"\nwarm_days = 30\n")

/// The tier a scan gives `c` after the keep guards, as if untouched for a year.
private func tier(_ c: Candidate, home: String, sockets: [(path: String, by: String)]? = []) -> Item {
    let checked = KeepSafe.check([c], home: home, sockets: { sockets })[0]
    var options = ScanOptions()
    options.now += 365 * 86400
    return item(checked, options: options)
}

/// A short temp folder: a socket's whole path must fit in 104 bytes, and the usual temp folder is too deep.
private final class ShortTree {
    let root: String
    init() {
        var template = Array("/tmp/clmks.XXXXXX".utf8CString)
        root = Paths.real(String(cString: mkdtemp(&template)!))!
    }
    deinit { try? FileManager.default.removeItem(atPath: root) }
    func dir(_ rel: String) -> String {
        try! FileManager.default.createDirectory(atPath: root + "/" + rel, withIntermediateDirectories: true)
        return root + "/" + rel
    }
}

/// A socket listening at `path`, open in this process until `close`.
private func listen(_ path: String) -> Int32 {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &addr.sun_path) { b in
        _ = path.withCString { strncpy(b.baseAddress!.assumingMemoryBound(to: CChar.self), $0, b.count - 1) }
    }
    let bound = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    #expect(bound == 0)
    Darwin.listen(fd, 1)
    return fd
}

// MARK: - Sockets

@Test func aCacheFolderWithASocketARunningProgramListensOnIsInUse() {
    let t = ShortTree()
    let folder = t.dir("Library/Caches/cua")
    let fd = listen(t.dir("Library/Caches/cua/run") + "/d.sock")
    let live = Processes.unixSockets()
    #expect(live?.contains { $0.path == folder + "/run/d.sock" } == true)
    let held = tier(Candidate(path: folder, rule: userCaches, fromEach: true), home: t.root, sockets: live)
    #expect(held.tier == .hot)
    #expect(held.reasons.first?.contains("uses a socket in it (d.sock)") == true)
    // Closed, the socket file stays and no process of ours has it open. A root or launchd process may (their sockets
    // cannot be read), so it waits at review.
    close(fd)
    let stale = tier(Candidate(path: folder, rule: userCaches, fromEach: true), home: t.root, sockets: Processes.unixSockets())
    #expect(stale.tier == .review)
    #expect(stale.reasons.first?.contains("holds a socket (d.sock) a system program may use") == true)
    // Without a socket file the folder is a cache again.
    #expect(unlink(folder + "/run/d.sock") == 0)
    #expect(tier(Candidate(path: folder, rule: userCaches, fromEach: true), home: t.root, sockets: Processes.unixSockets()).tier == .cold)
}

@Test func aSocketFileNoVisibleProcessHoldsKeepsItsFolderEvenWhenEveryListWasRead() {
    let t = ShortTree()
    let folder = t.dir("Library/Caches/svc")
    close(listen(t.dir("Library/Caches/svc/a") + "/root.sock"))
    // A live list that names other sockets only: what holds this one is out of sight.
    let held = tier(Candidate(path: folder, rule: userCaches, fromEach: true), home: t.root, sockets: [("/tmp/x/other.sock", "x")])
    #expect(held.tier == .review)
    // Three levels down is past the two that are read: only a live socket counts there.
    let deep = t.dir("Library/Caches/deep")
    close(listen(t.dir("Library/Caches/deep/a/b") + "/s"))
    #expect(tier(Candidate(path: deep, rule: userCaches, fromEach: true), home: t.root).tier == .cold)
}

@Test func tooManyFoldersToCheckForSocketsIsHeldForReview() {
    let t = Tree()
    let folder = t.dir("Library/Caches/wide")
    for i in 0...2_000 { t.dir("Library/Caches/wide/d\(i)") }
    #expect(KeepSafe.socketFiles(folder) == .tooMany)
    let held = tier(Candidate(path: folder, rule: userCaches, fromEach: true), home: t.root)
    #expect(held.tier == .review)
    #expect(held.reasons.first?.contains("too many folders") == true)
}

@Test func liveSocketsAreFoldedOnceAndEachPathCountsOnce() {
    let live = KeepSafe.folded([("/A/b.sock", "one"), ("/a/B.sock", "two"), ("/c.sock", "three")])
    #expect(live.map(\.folded) == ["/a/b.sock", "/c.sock"])
    #expect(live.map(\.by) == ["one", "three"])
}

@Test func aSocketOnANetworkVolumeIsNotResolved() {
    #expect(Processes.onNetworkVolume("/Volumes/share/x.sock"))
    #expect(Processes.onNetworkVolume("/network/servers/a"))
    #expect(!Processes.onNetworkVolume("/Users/me/Volumes/x"))
    #expect(LaunchAgentRefs.canonical("/Volumes/Gone/code/../api", home: "/h") == "/Volumes/Gone/api")
}

@Test func aLiveSocketDeepInAFolderHoldsIt() {
    let t = Tree()
    let folder = t.dir("Library/Caches/tool")
    t.file("Library/Caches/tool/a/b/c/data")
    let c = Candidate(path: folder, rule: userCaches, fromEach: true)
    let deep = Paths.real(folder)! + "/a/b/c/daemon.sock"
    #expect(tier(c, home: t.root, sockets: [(deep, "daemon")]).tier == .hot)
    // A socket elsewhere, or one whose name only starts like the folder's, is no hold.
    #expect(tier(c, home: t.root, sockets: [(Paths.real(folder)! + "-2/x.sock", "other")]).tier == .cold)
}

@Test func aSocketThatCannotBeCheckedIsHeldForReview() {
    let t = ShortTree()
    let folder = t.dir("Library/Caches/engine")
    let fd = listen(folder + "/engine.sock")
    defer { close(fd) }
    let c = Candidate(path: folder, rule: userCaches, fromEach: true)
    let unknown = tier(c, home: t.root, sockets: nil)
    #expect(unknown.tier == .review)
    #expect(unknown.reasons.first?.contains("which programs use it could not be read") == true)
    // No socket file within two levels, but no process list: a live socket deeper down cannot be ruled out.
    let plain = tier(Candidate(path: t.dir("Library/Caches/plain"), rule: userCaches, fromEach: true), home: t.root, sockets: nil)
    #expect(plain.tier == .review)
    #expect(plain.reasons.first?.contains("could not read which programs are running") == true)
}

@Test func aSocketWhosePathIsTooLongToMatchIsHeldForReviewEvenBesideAStaleOne() {
    let t = ShortTree()
    let folder = t.dir("Library/Caches/engine")
    close(listen(folder + "/a.sock"))  // stale: nothing has it open
    // Bound short, then moved deep: the kernel cannot report a path this long, so the live list cannot name it.
    let fd = listen(t.root + "/b.sock")
    defer { close(fd) }
    let deep = t.dir("Library/Caches/engine/" + String(repeating: "d", count: 80)) + "/b.sock"
    #expect(rename(t.root + "/b.sock", deep) == 0)
    let held = tier(Candidate(path: folder, rule: userCaches, fromEach: true), home: t.root, sockets: Processes.unixSockets())
    #expect(held.tier == .review)
    #expect(held.reasons.first?.contains("(b.sock) whose path is too long") == true)
}

@Test func aFolderThatCannotBeReadForSocketsIsHeldForReview() {
    let t = Tree()
    let folder = t.dir("Library/Caches/locked")
    let inner = t.dir("Library/Caches/locked/private")
    chmod(inner, 0)
    defer { chmod(inner, 0o755); withExtendedLifetime(t) {} }
    #expect(KeepSafe.socketFiles(folder) == .unreadable)
    #expect(tier(Candidate(path: folder, rule: userCaches, fromEach: true), home: t.root).tier == .review)
}

@Test func socketFilesLooksTwoLevelsDownAsFindDoes() {
    let t = ShortTree()
    let fds = [listen(t.dir("a/one") + "/s1"), listen(t.dir("b/one/two") + "/s2")]
    defer { fds.forEach { close($0) } }
    #expect(KeepSafe.socketFiles(t.root + "/a") == .found([t.root + "/a/one/s1"]))
    #expect(KeepSafe.socketFiles(t.root + "/b") == .none)
    #expect(KeepSafe.socketFiles(t.root + "/a/one/s1") == .found([t.root + "/a/one/s1"]))
}

// MARK: - Keep rules

private let camoufox = Rule.make(
    "id = \"clmfm.keep.camoufox\"\nkind = \"path\"\ntags = [\"keep\"]\npaths = [\"~/Library/Caches/camoufox\"]\n"
        + "cost = \"redownload\"\ntier = \"review\"\ndescription = \"Camoufox installs its browser here.\"\n")

/// What a scan keeps of these candidates: every hold, in the scan's order, with no app open.
private func found(_ cs: [Candidate], home: String) -> [Candidate] {
    Scanner.applyHolds(cs, home: home, running: [], sockets: { [] })
}

@Test func aToolsBinaryFolderIsHeldWhicheverRuleFindsIt() {
    let t = Tree()
    let folder = t.dir("Library/Caches/camoufox")
    t.file("Library/Caches/camoufox/camoufox.app/Contents/MacOS/camoufox", bytes: 2000)
    t.age("Library/Caches/camoufox", days: 40)
    // The sweep names it as on disk, the keep rule as written: one item, held, with the keep rule's reason.
    let sweep = Candidate(path: folder, rule: userCaches, fromEach: true)
    let keep = Candidate(path: t.root + "/Library/Caches/Camoufox", rule: camoufox, fromEach: false)
    let out = found([sweep, keep], home: t.root)
    #expect(out.map(\.path) == [folder])
    var options = ScanOptions()
    options.now += 365 * 86400
    let it = item(out[0], options: options)
    #expect(it.tier == .review)
    #expect(it.reasons.first == "Camoufox installs its browser here.")
    // Something inside it, found by another rule, waits too.
    let inner = Candidate(path: folder + "/camoufox.app", rule: userCaches, fromEach: false)
    #expect(item(found([inner, keep], home: t.root)[0], options: options).tier == .review)
    // Folders beside it are not touched.
    let other = Candidate(path: t.dir("Library/Caches/camoufox-old"), rule: userCaches, fromEach: true)
    #expect(item(found([other, keep], home: t.root)[0], options: options).tier == .cold)
}

@Test func aKeepRuleMatchesWhateverCaseTheDiskOrTheRuleUses() {
    let t = Tree()
    let zellij = Rule.make(
        "id = \"clmfm.keep.zellij\"\nkind = \"path\"\ntags = [\"keep\"]\npaths = [\"~/Library/Caches/org.Zellij-Contributors.Zellij\"]\n"
            + "cost = \"data\"\ndescription = \"Zellij keeps every session here.\"\n")
    let folder = t.dir("library/caches/ORG.ZELLIJ-CONTRIBUTORS.ZELLIJ")
    t.file("library/caches/ORG.ZELLIJ-CONTRIBUTORS.ZELLIJ/contract_version_1/session_info/s/session-layout.kdl")
    var options = ScanOptions()
    options.now += 365 * 86400
    let keep = Candidate(path: t.root + "/Library/Caches/org.Zellij-Contributors.Zellij", rule: zellij, fromEach: false)
    // Something inside it, named in a third case.
    let inner = Candidate(path: folder + "/Contract_Version_1", rule: userCaches, fromEach: false)
    let out = found([inner, keep], home: t.root)
    let it = item(try! #require(out.first { $0.path == inner.path }), options: options)
    #expect(it.tier == .protected)
    #expect(it.reasons.first == "Zellij keeps every session here.")
}

@Test func aRuleThatNamesTheFolderHoldingAKeepFolderWaitsToo() {
    let t = Tree()
    t.file("Library/Caches/camoufox/camoufox.app/Contents/MacOS/camoufox", bytes: 2000)
    t.file("Library/Caches/other/data")
    t.age("Library/Caches", days: 40)
    let whole = Rule.make("id = \"all.caches\"\nkind = \"path\"\npaths = [\"~/Library/Caches\"]\ncost = \"rebuild\"\nwarm_days = 30\n")
    let parent = Candidate(path: t.root + "/library/CACHES", rule: whole, fromEach: false)
    let keep = Candidate(path: t.root + "/Library/Caches/Camoufox", rule: camoufox, fromEach: false)
    var options = ScanOptions()
    options.now += 365 * 86400
    let out = found([parent, keep], home: t.root)
    let held = item(try! #require(out.first { $0.rule.id == "all.caches" }), options: options)
    #expect(held.tier == .review)
    #expect(held.reasons.first?.hasPrefix("holds the folder of") == true)
    // A folder beside it is no parent of it.
    let beside = Candidate(path: t.dir("Library/Caches/camoufox-old"), rule: userCaches, fromEach: true)
    #expect(item(found([beside, keep], home: t.root)[0], options: options).tier == .cold)
}

@Test func aKeepRulesOwnItemIsHeldWhateverItAsks() {
    let t = Tree()
    let zellij = Rule.make(
        "id = \"k\"\nkind = \"path\"\ntags = [\"keep\"]\npaths = [\"~/z\"]\ncost = \"data\"\ndescription = \"sessions\"\n")
    let loose = Rule.make("id = \"k2\"\nkind = \"path\"\ntags = [\"keep\"]\npaths = [\"~/y\"]\ncost = \"rebuild\"\nwarm_days = 1\n")
    var options = ScanOptions()
    options.now += 365 * 86400
    let z = found([Candidate(path: t.dir("z"), rule: zellij, fromEach: false)], home: t.root)
    #expect(item(z[0], options: options).tier == .protected)
    let y = found([Candidate(path: t.dir("y"), rule: loose, fromEach: false)], home: t.root)
    #expect(item(y[0], options: options).tier == .review)
}

@Test func theShippedKeepRulesLoadAndHoldNpxButNotTheRestOfNpmsCache() throws {
    let catalog = Catalog.load(from: rulesRoot)
    #expect(catalog.problems.filter { $0.contains("keep.toml") }.isEmpty)
    let keeps = catalog.rules.filter { $0.source == "clmfm/keep.toml" }
    #expect(keeps.count == 14)
    #expect(keeps.allSatisfy { $0.keeps && $0.keepTier >= .review && $0.description != nil })
    #expect(keeps.allSatisfy { $0.provenance?.hasPrefix("upstream:") == true })
    let names = Set(keeps.flatMap { $0.paths ?? [] }.map { ($0 as NSString).lastPathComponent.lowercased() })
    for tool in ["camoufox", "org.zellij-contributors.zellij", "docker-secrets-engine", "cua-driver", "tlrc", "_npx"] {
        #expect(names.contains(tool), "\(tool)")
    }
    // Test browsers are not touched yet: moving them out of one click is the owner's call.
    #expect(!names.contains { $0.contains("cypress") || $0.contains("puppeteer") || $0.contains("playwright") })

    let t = Tree()
    t.file(".npm/_npx/1a2b/node_modules/server/index.js")
    t.file(".npm/_cacache/index-v5/00/aa")
    let npm = try #require(catalog.rules.first { $0.id == "npm.cache" })
    let npx = try #require(keeps.first { $0.id == "clmfm.keep.npx" })
    let cs = [
        Candidate(path: t.root + "/.npm/_cacache", rule: npm, fromEach: false),
        Candidate(path: t.root + "/.npm/_npx", rule: npm, fromEach: false),
        Candidate(path: t.root + "/.npm/_npx", rule: npx, fromEach: false),
    ]
    var options = ScanOptions()
    options.now += 365 * 86400
    let tiers = Dictionary(found(cs, home: t.root).map { ($0.path, item($0, options: options).tier) }, uniquingKeysWith: { a, _ in a })
    #expect(tiers == [t.root + "/.npm/_cacache": .cold, t.root + "/.npm/_npx": .review])
}

@Test func visualIntelligenceAndSiriFoldersAreNeverOffered() throws {
    let catalog = Catalog.load(from: rulesRoot)
    let keeps = catalog.rules.filter { $0.source == "clmfm/keep.toml" }
    let kept = Set(keeps.filter { $0.keepTier == .protected }.flatMap { $0.paths ?? [] })
    for path in [
        "~/Library/Containers/com.apple.mediaanalysisd", "~/Library/Caches/com.apple.VisualIntelligenceCore",
        "~/Library/Caches/com.apple.visualintelligenced", "~/Library/Caches/SiriEntityCache", "~/Library/Suggestions",
        "~/Library/Caches/com.apple.akd",
    ] {
        #expect(kept.contains(path), "\(path)")
    }
    // The imported rule that cleans the media analysis container's caches is held at protected.
    let t = Tree()
    t.file("Library/Containers/com.apple.mediaanalysisd/Data/Library/Caches/ocr/model.bin", bytes: 2000)
    t.age("Library/Containers/com.apple.mediaanalysisd", days: 40)
    let media = try #require(keeps.first { $0.id == "clmfm.keep.mediaanalysisd" })
    let cs = [
        Candidate(path: t.root + "/Library/Containers/com.apple.mediaanalysisd/Data/Library/Caches", rule: userCaches, fromEach: false),
        Candidate(path: t.root + "/Library/Containers/com.apple.mediaanalysisd", rule: media, fromEach: false),
    ]
    var options = ScanOptions()
    options.now += 365 * 86400
    let out = found(cs, home: t.root)
    #expect(out.allSatisfy { item($0, options: options).tier == .protected })
}

// MARK: - Mail attachment copies

private let mail = Rule.make(
    "id = \"system.mail-downloads\"\nkind = \"path\"\npaths = [\"~/Library/Mail Downloads\"]\neach = true\ncost = \"none\"\nmin_age_days = 30\n"
)

/// Sets a file's modification time `days` ago. Earlier than its birth, it moves the birth back with it, as Mail's
/// own write would have set both.
private func date(_ path: String, days: Double) {
    let t = time(nil) - Int(days * 86400)
    var times = [timeval(tv_sec: t, tv_usec: 0), timeval(tv_sec: t, tv_usec: 0)]
    utimes(path, &times)
}

/// A Mail folder with one copy in it, both as Mail left them `days` ago.
private func mailCopy(_ t: Tree, _ id: String, days: Double = 40) -> String {
    let file = t.file("Library/Mail Downloads/\(id)/Invoice.pdf", "%PDF")
    date(file, days: days)
    let folder = (file as NSString).deletingLastPathComponent
    date(folder, days: days)
    return folder
}

@Test func aMailCopyNobodyTouchedIsOfferedAndAnEditedOneWaits() {
    let t = Tree()
    let untouched = mailCopy(t, "A1")
    #expect(KeepSafe.untouchedMailCopy(untouched))
    #expect(tier(Candidate(path: untouched, rule: mail, fromEach: true), home: t.root).tier == .junk)

    // Saved over: the file changed after its birth.
    let edited = mailCopy(t, "B2")
    date(edited + "/Invoice.pdf", days: 35)
    date(edited, days: 40)
    #expect(!KeepSafe.untouchedMailCopy(edited))
    let held = tier(Candidate(path: edited, rule: mail, fromEach: true), home: t.root)
    #expect(held.tier == .review)
    #expect(held.reasons.first?.contains("your only edit") == true)
}

@Test func aMailCopyWithAFileSavedBesideItWaits() {
    let t = Tree()
    // A file born after the folder.
    let beside = mailCopy(t, "C3")
    let export = t.file("Library/Mail Downloads/C3/Invoice signed.pdf")
    date(export, days: 35)
    date(beside, days: 40)
    #expect(!KeepSafe.untouchedMailCopy(beside))
    // The folder written after it was made (a file saved there, then removed).
    let rewritten = mailCopy(t, "D4")
    date(rewritten, days: 39)
    #expect(!KeepSafe.untouchedMailCopy(rewritten))
    // Finder's .DS_Store, a hard link, a loose file: not as Mail left it.
    let hidden = mailCopy(t, "E5")
    date(t.file("Library/Mail Downloads/E5/.DS_Store"), days: 40)
    date(hidden, days: 40)
    #expect(!KeepSafe.untouchedMailCopy(hidden))
    let linked = mailCopy(t, "F6")
    #expect(link(linked + "/Invoice.pdf", t.root + "/elsewhere.pdf") == 0)
    date(linked, days: 40)
    #expect(!KeepSafe.untouchedMailCopy(linked))
    #expect(!KeepSafe.untouchedMailCopy(t.file("Library/Mail Downloads/loose.pdf")))
}

// MARK: - LaunchAgents

extension Tree {
    /// A plist in this home's ~/Library/LaunchAgents.
    @discardableResult
    func launchAgent(_ name: String, _ plist: [String: Any]) -> String {
        let data = try! PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        dir("Library/LaunchAgents")
        let path = root + "/Library/LaunchAgents/" + name
        try! data.write(to: URL(fileURLWithPath: path))
        return path
    }
}

@Test func launchAgentPathsAreReadFromEveryKeyThatNamesOne() throws {
    let t = Tree()
    #expect(LaunchAgentRefs.read(home: t.root)?.isEmpty == true)  // no folder: nothing
    t.dir("code/api/node_modules")
    t.launchAgent(
        "com.me.api.plist",
        [
            "Label": "com.me.api", "ProgramArguments": ["/usr/bin/env", "node", t.root + "/code/api/server.js", "--port", "8080"],
            "WorkingDirectory": "~/code/api/", "EnvironmentVariables": ["NODE_PATH": t.root + "/code/lib:/usr/lib/node", "HOME": "/x"],
        ])
    try "not a plist".write(toFile: t.root + "/Library/LaunchAgents/broken.plist", atomically: true, encoding: .utf8)
    let real = Paths.real(t.root)!
    let refs = try #require(LaunchAgentRefs.read(home: t.root))
    let paths = Set(refs.map { $0.path })
    for want in ["/usr/bin/env", real + "/code/api/server.js", real + "/code/api", real + "/code/lib", "/usr/lib/node", "/x"] {
        #expect(paths.contains(want), "\(want)")
    }
    // Every path is real or folded; no flag or bare word outside the working folder.
    #expect(!paths.contains { $0.contains("--port") || $0.contains("/./") || $0.contains("/../") })
    #expect(refs.allSatisfy { $0.by == "the login item com.me.api.plist" })
    // One that cannot be read may name any project.
    let locked = t.launchAgent("com.root.plist", ["Label": "x"])
    chmod(locked, 0)
    defer { chmod(locked, 0o644); withExtendedLifetime(t) {} }
    #expect(LaunchAgentRefs.read(home: t.root) == nil)
}

@Test func launchAgentShellStringsFlagsAndRelativeArgumentsNameTheirPaths() {
    let home = "/Users/me"
    func refs(_ plist: [String: Any]) -> Set<String> { Set(LaunchAgentRefs.paths(in: plist, home: home)) }
    // A shell's command line, split at blanks, `;`, `&&` and `|`, quotes honoured.
    let shell = refs([
        "ProgramArguments": [
            "/bin/zsh", "-lc",
            "cd ~/code/api && source .venv/bin/activate; exec \"$HOME/My Projects/bot/run.sh\" --log=/tmp/x | tee ~/logs/a.log",
        ]
    ])
    for want in ["~/code/api", "/Users/me/My Projects/bot/run.sh", "/tmp/x", "~/logs/a.log", "/bin/zsh"] {
        #expect(shell.contains(want), "\(want)")
    }
    // `--flag=/path`, `VAR=~/path`, and `PATH`-like lists in any argument or environment value.
    let flags = refs([
        "ProgramArguments": ["/usr/bin/env", "--config=/Users/me/code/web/app.yml", "APP=~/code/cli", "-Dpath=/a/b:/c/d"],
        "EnvironmentVariables": ["APP_ROOT": "${HOME}/code/svc", "LANG": "en_US.UTF-8"],
    ])
    for want in ["/Users/me/code/web/app.yml", "~/code/cli", "/a/b", "/c/d", "/Users/me/code/svc"] {
        #expect(flags.contains(want), "\(want)")
    }
    // A relative argument counts from the working folder, `..` included.
    let relative = refs(["ProgramArguments": ["node", "../shared/.venv/bin/python", "-v"], "WorkingDirectory": "/Users/me/code/api"])
    #expect(relative.contains("/Users/me/code/api/../shared/.venv/bin/python"))
    #expect(!relative.contains("/Users/me/code/api/-v"))
    #expect(LaunchAgentRefs.canonical("/Users/me/code/api/../shared/.venv", home: home) == "/Users/me/code/shared/.venv")
    // An unbalanced quote loses nothing: the loose split still names the path.
    #expect(LaunchAgentRefs.tokens("run '/opt/a b/c").contains("/opt/a"))
    // Streams and watched paths count too.
    let other = refs(["StandardOutPath": "~/code/api/log/out.log", "WatchPaths": ["/Users/me/code/watch"]])
    #expect(other.isSuperset(of: ["~/code/api/log/out.log", "/Users/me/code/watch"]))
}

/// The whole scan: a project's `.venv` an agent runs from is not one click, however old the project.
@Test func aScanHoldsBuildFoldersOfAProjectALaunchAgentRunsFrom() throws {
    let t = Tree()
    t.file("code/api/app.py")
    t.file("code/api/.venv/pyvenv.cfg")
    t.file("code/api/.venv/bin/python", bytes: 4096)
    t.file("code/web/package.json")
    t.file("code/web/node_modules/x/index.js", bytes: 4096)
    var catalog = Catalog(rules: [venv, nodeModules])
    catalog.expansion = config([t.root + "/code"])
    var options = ScanOptions()
    options.index = .off
    options.ignore = IgnoreList()
    options.minBytes = 0
    options.home = t.root
    options.now += 60 * 86400
    func tiers() -> [String: Item] {
        let items = Scanner(catalog: catalog, options: options).runAll(progress: nil).all.items
        return Dictionary(items.map { (String($0.path.dropFirst(t.root.count + 1)), $0) }, uniquingKeysWith: { a, _ in a })
    }
    let before = tiers()
    #expect(before["code/api/.venv"]?.tier.autoCleanable == true)
    #expect(before["code/web/node_modules"]?.tier.autoCleanable == true)
    // The agent runs the project's own python; no process is running now.
    t.launchAgent(
        "com.me.api.plist",
        ["Label": "com.me.api", "ProgramArguments": ["/bin/sh", "-c", "exec ~/code/api/.venv/bin/python app.py"]])
    let after = tiers()
    let held = try #require(after["code/api/.venv"])
    #expect(held.tier == .review)
    #expect(held.reasons.first == "the login item com.me.api.plist runs from api")
    #expect(after["code/web/node_modules"]?.tier.autoCleanable == true, "another project is not held")
    // An agent that cannot be read may run from any project.
    let locked = t.launchAgent("com.root.plist", ["Label": "x"])
    chmod(locked, 0)
    defer { chmod(locked, 0o644); withExtendedLifetime(t) {} }
    let unread = tiers()
    #expect(unread["code/web/node_modules"]?.tier == .review)
    #expect(unread["code/web/node_modules"]?.reasons.first == LaunchAgentRefs.unreadable)
}

/// What `mvn install` put in the repository is on no server: the folder waits for the person.
@Test func aMavenRepositoryWithLibrariesFromThisMacNeedsADecision() {
    let t = Tree()
    let rule = Rule.make("id = \"maven.repo\"\nkind = \"path\"\npaths = [\"~/.m2/repository\"]\ncost = \"redownload\"\nwarm_days = 30\n")
    let c = Candidate(path: t.root + "/repository", rule: rule, fromEach: false)
    func held() -> Tier? { Scanner.applyHolds([c], home: t.root, running: [], sockets: { [] })[0].verdict?.floor }
    t.file("repository/org/apache/commons/1.0/commons-1.0.jar")
    t.file("repository/org/apache/commons/1.0/_remote.repositories")
    t.file("repository/org/apache/commons/maven-metadata-central.xml")
    #expect(held() == nil, "downloads only")
    t.file("repository/com/me/lib/maven-metadata-local.xml")
    #expect(held() == .review)
    try! FileManager.default.removeItem(atPath: t.root + "/repository/com")
    #expect(held() == nil)
    t.file("repository/com/me/sbt/1.0/sbt-1.0.pom")
    #expect(held() == .review, "nothing says it was downloaded")
}
