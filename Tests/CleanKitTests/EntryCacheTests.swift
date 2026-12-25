// Package cache entries: saved reads reused on a rescan only while the journal vouches for them, the npx MCP guard, the
// keep guards on entries, and the fail-closed injected lists. Temp trees only; nothing is deleted but the trees.
import Darwin
import Foundation
import Testing

@testable import CleanKit

private let MB = 1 << 20
private let someone = ProcessCommand(pid: 1, name: "launchd", args: ["/sbin/launchd"])
private let bun = ".bun/install/cache"

/// Sets a file's access and write times to `days` before `now` (a clock that may be ahead of the real one).
private func date(_ path: String, daysBefore now: Int64, _ days: Double) {
    let t = Int(now) - Int(days * 86400)
    var times = [timeval(tv_sec: t, tv_usec: 0), timeval(tv_sec: t, tv_usec: 0)]
    utimes(path, &times)
}

/// A bun cache with one old entry (`old@1.0.0@@@1`, with a `lib` folder) and one fresh one that keeps the cache warm,
/// scanned whole with the index on and a scripted journal.
private final class BunScan {
    let t = Tree()
    let journal = ScriptedJournal()
    var settings: IndexSettings
    let folder: URL
    let start = Int64(time(nil))
    var cache: String { t.root + "/" + bun }
    var old: String { cache + "/old@1.0.0@@@1" }

    init() {
        settings = tempIndex(journal)
        folder = settings.url!.deletingLastPathComponent()
        settings.maxAge = 400 * 86400
        t.file("\(bun)/old@1.0.0@@@1/package.json", bytes: 3 * MB / 2)
        t.file("\(bun)/old@1.0.0@@@1/lib/a.js")
        t.file("\(bun)/fresh@2.0.0@@@1/package.json", bytes: 3 * MB / 2)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    /// The entries a scan `days` ahead offers, by name, with their tier.
    func scan(daysAhead days: Int64, processes: [ProcessCommand]? = [someone], open: [(path: String, by: String)]? = []) -> [String: Tier] {
        let now = start + days * 86400
        // The fresh entry was written a day before the scan: the cache is warm, so its old entries go one by one.
        date(cache + "/fresh@2.0.0@@@1/package.json", daysBefore: now, 1)
        var o = ScanOptions()
        o.now = now
        o.index = settings
        o.home = t.root
        o.ignore = IgnoreList()
        o.minBytes = 0
        o.processCommands = { processes }
        o.openByProcesses = { open }
        let rule = Rule.make("id = \"bun.cache\"\nkind = \"path\"\npaths = [\"\(cache)\"]\ncost = \"redownload\"\n")
        var catalog = Catalog(rules: [rule])
        catalog.expansion = ExpansionConfig(projectRoots: [])
        let items = Scanner(catalog: catalog, options: o).runAll(progress: nil).all.items
        var out: [String: Tier] = [:]
        for i in items where i.name.hasSuffix(", unused entry") { out[(i.path as NSString).lastPathComponent] = i.tier }
        return out
    }

    /// A write inside the old entry, a level down, that the journal is not told of: only a reused read misses it.
    func unseenWrite(daysAhead days: Int64) {
        let f = t.file("\(bun)/old@1.0.0@@@1/lib/new.js")
        date(f, daysBefore: start + days * 86400, 1)
    }

    /// A clone of the old entry's file outside the cache, where the journal does not look: the entry shares its blocks.
    var clone: String { t.root + "/elsewhere/package.json" }
    func share() {
        t.dir("elsewhere")
        precondition(clonefile(old + "/package.json", clone, 0) == 0)
    }
    func unshare() { unlink(clone) }

    var saved: [String: SavedEntry] { ScanIndex.load(settings.url!)?.entries ?? [:] }
}

@Test func anEntryThatMayBeOfferedIsReadAgainEveryScan() {
    let s = BunScan()
    #expect(s.scan(daysAhead: 31) == ["old@1.0.0@@@1": .cold])
    // Both entries are saved, the young one too, and the offered one with its measure.
    #expect(Set(s.saved.keys) == [s.old, s.cache + "/fresh@2.0.0@@@1"])
    #expect(s.saved[s.old]?.measure?.bytes ?? 0 >= UInt64(MB))
    #expect(s.saved[s.old]?.socketFree == true)
    // A write the journal is not told of: the saved read would offer the entry, so it is read again.
    s.unseenWrite(daysAhead: 31)
    #expect(s.scan(daysAhead: 31) == [:])
}

@Test func aCloneMadeWhereTheJournalDoesNotLookHoldsAnEntryItsSavedReadCalledUnshared() {
    let s = BunScan()
    #expect(s.scan(daysAhead: 31) == ["old@1.0.0@@@1": .cold])
    #expect(s.saved[s.old]?.shared == false)
    // bun clones the entry somewhere the journal does not watch, and no event comes.
    s.share()
    #expect(s.scan(daysAhead: 31) == [:])
}

@Test func anAccessTimeNewerThanTheSavedNewestHoldsAnEntry() {
    let s = BunScan()
    let now = s.start + 31 * 86400
    #expect(s.scan(daysAhead: 31) == ["old@1.0.0@@@1": .cold])
    // A read moves only the access time: no write, no event. The write time stays 60 days back.
    let file = s.old + "/lib/a.js"
    var times = [timeval(tv_sec: Int(now) - 86400, tv_usec: 0), timeval(tv_sec: Int(now) - 60 * 86400, tv_usec: 0)]
    utimes(file, &times)
    #expect((s.saved[s.old]?.newest ?? .max) < now - 86400)
    #expect(s.scan(daysAhead: 31) == [:])
}

@Test func aSavedReadThatSaysKeepIsTakenWhileTheJournalVouchesForIt() {
    let s = BunScan()
    s.share()
    #expect(s.scan(daysAhead: 31) == [:])
    #expect(s.saved[s.old]?.shared == true)
    // The clone goes with no event: the saved "shared" stands and keeps the entry.
    s.unshare()
    #expect(s.scan(daysAhead: 31) == [:], "the saved read stands")
    s.journal.change(s.old + "/lib")
    #expect(s.scan(daysAhead: 31) == ["old@1.0.0@@@1": .cold], "a change the journal reports: read again")
}

@Test func aSavedReadThatSaysTooSmallToOfferStandsUntilTheJournalReportsAChange() {
    let s = BunScan()
    s.t.file("\(bun)/small@1.0.0@@@1/lib/a.js")
    #expect(s.scan(daysAhead: 31) == ["old@1.0.0@@@1": .cold])
    #expect((s.saved[s.cache + "/small@1.0.0@@@1"]?.measure?.bytes ?? .max) < UInt64(MB))
    // It grows a level down with no event: the saved "too small" holds it, which only keeps more.
    s.t.file("\(bun)/small@1.0.0@@@1/lib/big.bin", bytes: 2 * MB)
    #expect(s.scan(daysAhead: 31) == ["old@1.0.0@@@1": .cold])
    s.journal.change(s.cache + "/small@1.0.0@@@1/lib")
    #expect(s.scan(daysAhead: 31) == ["old@1.0.0@@@1": .cold, "small@1.0.0@@@1": .cold])
}

@Test func lostOrOverflowedJournalEventsReadEveryEntryAgain() {
    for changes in [JournalChanges(lost: true), JournalChanges(overflow: true)] {
        let s = BunScan()
        s.share()
        _ = s.scan(daysAhead: 31)
        s.unshare()
        s.journal.set(changes)
        #expect(s.scan(daysAhead: 31) == ["old@1.0.0@@@1": .cold], "\(changes)")
    }
}

@Test func aResetJournalReadsEveryEntryAgain() {
    let s = BunScan()
    s.share()
    _ = s.scan(daysAhead: 31)
    s.unshare()
    s.journal.journalID = "another-journal"
    #expect(s.scan(daysAhead: 31) == ["old@1.0.0@@@1": .cold])
}

@Test func anEntryReplacedAtTheSamePathIsReadAgain() throws {
    let s = BunScan()
    s.share()
    _ = s.scan(daysAhead: 31)
    s.unshare()
    // Swapped for a new folder (a new inode) with the same files, and no event for it.
    try FileManager.default.moveItem(atPath: s.old, toPath: s.t.root + "/gone")
    s.t.file("\(bun)/old@1.0.0@@@1/package.json", bytes: 3 * MB / 2)
    s.t.file("\(bun)/old@1.0.0@@@1/lib/a.js")
    #expect(s.scan(daysAhead: 31) == ["old@1.0.0@@@1": .cold])
}

@Test func anIdleEntryTurnsColdByTimeAlone() {
    let s = BunScan()
    #expect(s.scan(daysAhead: 20) == ["old@1.0.0@@@1": .idle])
    #expect(s.scan(daysAhead: 31) == ["old@1.0.0@@@1": .cold])
}

@Test func aNewInstallBesideAnEntryKeepsTheOtherSavedReads() {
    let s = BunScan()
    s.share()
    _ = s.scan(daysAhead: 31)
    s.unshare()
    // bun installs two packages beside it: the cache folder and a scope folder change.
    s.t.file("\(bun)/new@1.0.0@@@1/package.json")
    s.t.file("\(bun)/@scope/pkg@1.0.0@@@1/package.json")
    s.journal.set(JournalChanges(folders: [s.cache, s.cache + "/@scope"]))
    #expect(s.scan(daysAhead: 31) == [:], "the old entry's saved read stands")
}

@Test func aChangeAboveTheCacheOrARescanAtAnEntryDropsItsSavedRead() {
    let above = { (s: BunScan) in JournalChanges(folders: [s.t.root + "/.bun/install"]) }
    let rescan = { (s: BunScan) in JournalChanges(rescan: [s.t.root + "/.bun"]) }
    let rescanAtCache = { (s: BunScan) in JournalChanges(rescan: [s.cache]) }
    for make in [above, rescan, rescanAtCache] {
        let s = BunScan()
        s.share()
        _ = s.scan(daysAhead: 31)
        s.unshare()
        s.journal.set(make(s))
        #expect(s.scan(daysAhead: 31) == ["old@1.0.0@@@1": .cold])
    }
    let e = SavedEntry(.init(dev: 1, ino: 2, birth: 3, mtime: 4, ctime: 5), LastUse(newest: 9, complete: true, shared: false))
    let c = "/h/.bun/install/cache"
    let saved = ["/c/a": e, c + "/a@1@@@1": e, c + "/@s/b@1@@@1": e]
    #expect(EntryMemo.standing(saved, JournalChanges(folders: ["/x/other"])) == saved)
    #expect(EntryMemo.standing(["/c/a": e], JournalChanges(folders: ["/c/a/b/c"])).isEmpty, "under it")
    #expect(EntryMemo.standing(["/c/a": e], JournalChanges(folders: ["/c"])).isEmpty, "above, in no known cache")
    #expect(EntryMemo.standing(saved, JournalChanges(folders: [c, c + "/@s"])) == saved, "the cache and a scope folder")
    #expect(Set(EntryMemo.standing(saved, JournalChanges(folders: ["/h/.bun/install"])).keys) == ["/c/a"], "above the cache")
    #expect(Set(EntryMemo.standing(saved, JournalChanges(rescan: [c + "/@s"])).keys) == ["/c/a", c + "/a@1@@@1"])
    #expect(EntryMemo.standing(saved, JournalChanges(folders: ["/p/node_modules"])) == saved, "a saved read may only keep")
}

// MARK: - Injected lists fail closed

@Test func injectedProcessOrOpenFileListsThatCannotBeReadTakeNoEntry() {
    let s = BunScan()
    s.settings = .off
    #expect(s.scan(daysAhead: 31) == ["old@1.0.0@@@1": .cold])
    #expect(s.scan(daysAhead: 31, processes: nil) == [:], "no fallback to the live process list")
    #expect(s.scan(daysAhead: 31, open: nil) == [:], "no fallback to the live open files")
}

// MARK: - npx entries an AI tool starts

private let npx = ".npm/_npx"

private func npxEntry(_ t: Tree, _ hash: String, _ package: String) {
    t.file("\(npx)/\(hash)/node_modules/\(package)/index.js", bytes: 2 * MB)
    t.file("\(npx)/\(hash)/package.json", "{\"dependencies\":{\"\(package)\":\"^1.0.0\"}}")
}

private func npxScanner(home: String) -> CleanKit.Scanner {
    var o = ScanOptions()
    o.now = Int64(time(nil)) + 31 * 86400
    o.home = home
    return CleanKit.Scanner(catalog: Catalog(rules: []), options: o)
}

private func npxItem(_ t: Tree) -> Item {
    let path = t.root + "/" + npx
    return Item(
        path: path, rule: "npm.cache", name: "npm", group: "g", bucket: "caches", cost: .redownload, tier: .review, reasons: [],
        rebuild: nil, measure: Walker.measure(path))
}

@Test func npxReadsEveryKnownSettingsFileForTheServersItStarts() {
    let t = Tree()
    t.file(
        ".claude.json",
        #"{"mcpServers":{"a":{"command":"npx","args":["-y","@inkeep/open-knowledge@latest"]}},"#
            + #""projects":{"/p":{"mcpServers":{"b":{"command":"/opt/homebrew/bin/npx","args":["tool-b@1.2.3","--port","3"]}}}}}"#)
    t.dir(".claude-work/projects")
    t.file(".claude-work/.claude.json", #"{"mcpServers":{"w":{"command":"npm","args":["exec","--package=tool-w","--","run"]}}}"#)
    t.file(".claude/settings.json", #"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"bash -c 'npx -y tool-hook'"}]}]}}"#)
    t.file(
        "Library/Application Support/Claude/claude_desktop_config.json", #"{"mcpServers":{"d":{"command":"npx","args":["-y","Tool-D"]}}}"#)
    t.file(".cursor/mcp.json", #"{"mcpServers":{"c":{"command":"npx","args":["tool-c"]},"n":{"command":"node","args":["x.js"]}}}"#)
    t.file(".codex/config.toml", "[mcp_servers.x]\ncommand = \"npx\"\nargs = [\"-y\", \"@scope/tool-x@2\"]\n")
    t.file(".gemini/settings.json", #"{"mcpServers":{"g":{"command":"npx","args":["-y","tool-g"]}}}"#)
    #expect(
        npxNamed(t.root)
            == [
                "@inkeep/open-knowledge", "tool-b", "3", "tool-w", "run", "tool-hook", "tool-d", "tool-c", "@scope/tool-x", "tool-g",
            ], "every name-like word of the command: `--port 3` holds an entry named 3 too")
    #expect(npxNamed(t.root + "/none") == [], "no files: nothing named, nothing held")
    // A package that is not a plain registry name cannot be matched to an entry: every entry stays.
    #expect(NpxConfigs.packages(["npx", "github:me/tool"]) == nil)
    #expect(NpxConfigs.packages(["npx", "-y", "./local"]) == nil)
    #expect(NpxConfigs.packages(["node", "server.js"]) == [])
    // A launcher script that tests for npx before it runs it (the Claude app's own form).
    let script =
        #"command -v npx >/dev/null 2>&1 && exec npx -y @inkeep/open-knowledge@latest mcp; [ -x "$d/npx" ] && exec "$d/npx" -y x-tool"#
    #expect(NpxConfigs.packages(["/bin/sh", "-c", script]) == ["@inkeep/open-knowledge", "mcp", "x-tool"])
    // A file that cannot be parsed or read holds every entry.
    t.file(".cursor/mcp.json", "{not json")
    #expect(npxNamed(t.root) == nil)
    t.file(".cursor/mcp.json", "{}")
    chmod(t.root + "/.gemini/settings.json", 0)
    defer { chmod(t.root + "/.gemini/settings.json", 0o644) }
    #expect(npxNamed(t.root) == nil)
}

@Test func anNpxEntryAnAIToolStartsIsNeverOffered() {
    let t = Tree()
    npxEntry(t, "aaaa1111", "@inkeep/open-knowledge")
    npxEntry(t, "bbbb2222", "other-tool")
    t.file(
        "Library/Application Support/Claude/claude_desktop_config.json",
        #"{"mcpServers":{"k":{"command":"npx","args":["-y","@inkeep/open-knowledge@latest"]}}}"#)
    func offered(_ configs: (() -> ConfigStarts?)? = nil) -> [String] {
        var items = [npxItem(t)]
        return npxScanner(home: t.root).oldCacheEntries(&items, processes: [someone], configs: configs)
            .map { ($0.path as NSString).lastPathComponent }
    }
    #expect(offered() == ["bbbb2222"], "read from the home's settings")
    #expect(offered({ ConfigStarts() }).sorted() == ["aaaa1111", "bbbb2222"])
    #expect(offered({ nil }) == [], "settings that cannot be read hold every entry")
    #expect(offered({ ConfigStarts(npx: nil) }) == [], "a package that cannot be told apart holds every entry")
    // An entry whose packages cannot be read stays too.
    chmod(t.root + "/\(npx)/bbbb2222/node_modules", 0)
    defer { chmod(t.root + "/\(npx)/bbbb2222/node_modules", 0o755) }
    #expect(!offered({ ConfigStarts() }).contains("bbbb2222"))
}

@Test func flagsWithTheirOwnValuesAndNpmFlagsBeforeExecStillNameThePackage() {
    #expect(NpxConfigs.packages(["npx", "--loglevel", "silent", "@scope/server"])?.contains("@scope/server") == true)
    #expect(NpxConfigs.packages(["npx", "--prefix", "dir", "pkg"])?.contains("pkg") == true)
    #expect(NpxConfigs.packages(["npm", "--yes", "--prefix", "dir", "exec", "pkg-e"])?.contains("pkg-e") == true)
    #expect(NpxConfigs.packages(["npm", "--silent", "x", "--", "pkg-x"])?.contains("pkg-x") == true)
    // The command ends at a shell separator: the next one's words are not the package's.
    #expect(NpxConfigs.packages(["sh", "-c", "npx -y one; echo two && npx three|cat"]) == ["one", "three"])
    // A first word that is no registry name still holds every entry.
    #expect(NpxConfigs.packages(["npx", "--prefix", "/tmp/dir", "pkg"]) == nil)
}

@Test func bunxServersHoldTheirBunEntries() {
    #expect(NpxConfigs.packages(["bunx", "srv@latest"], .bunx) == ["srv"])
    #expect(NpxConfigs.packages(["bun", "x", "@sc/tool"], .bunx) == ["@sc/tool"])
    #expect(NpxConfigs.packages(["bun", "--bun", "x", "Other"], .bunx) == ["other"])
    #expect(NpxConfigs.packages(["bunx", "srv"], .npx) == [])
    #expect(NpxConfigs.bunPackage("/c/srv@1.0.0@@@1") == "srv")
    #expect(NpxConfigs.bunPackage("/c/@sc/tool@2.0.0@@@1") == "@sc/tool")
    #expect(NpxConfigs.bunPackage("/c/@T@2702cc2f861df12b@@@1") == nil)
    let t = Tree()
    for n in ["srv@1.0.0@@@1", "srv@0.9.0@@@1", "@sc/tool@2.0.0@@@1", "other@1.0.0@@@1"] {
        t.file("\(bun)/\(n)/package.json", "{}")
        t.file("\(bun)/\(n)/index.js", bytes: 3 * MB / 2)
    }
    t.file(
        ".cursor/mcp.json",
        #"{"mcpServers":{"a":{"command":"bunx","args":["srv@latest"]},"b":{"command":"/opt/bin/bun","args":["x","@sc/tool"]}}}"#)
    let cache = t.root + "/" + bun
    func offered(_ configs: (() -> ConfigStarts?)? = nil) -> [String] {
        var items = [
            Item(
                path: cache, rule: "bun.cache", name: "bun", group: "g", bucket: "caches", cost: .redownload, tier: .warm,
                reasons: [], rebuild: nil, measure: Walker.measure(cache))
        ]
        return npxScanner(home: t.root).oldCacheEntries(&items, processes: [someone], configs: configs)
            .map { $0.path.replacingOccurrences(of: cache + "/", with: "") }.sorted()
    }
    #expect(offered() == ["other@1.0.0@@@1"], "every version of a package bunx starts stays")
    #expect(offered({ nil }) == [], "settings that cannot be read hold every entry")
    #expect(offered({ ConfigStarts(bunx: nil) }) == [])
}

@Test func otherEditorsMCPSettingsAreReadCommentsAndAllAndBrokenOnesHold() {
    let t = Tree()
    let code = "Library/Application Support/Code/User"
    t.file(
        "\(code)/mcp.json",
        """
        // VS Code's user MCP servers
        { "servers": { "pw": { "type": "stdio", "command": "npx", "args": ["-y", "@playwright/mcp@latest",], }, }, /* end */ }
        """)
    t.file(
        "\(code)/settings.json",
        #"{ "editor.fontSize": 13, // a comment"# + "\n"
            + #""mcp": { "servers": { "s": { "command": "npx", "args": ["tool-vs-settings"] } } }, }"#)
    t.file(".codeium/windsurf/mcp_config.json", #"{"mcpServers":{"w":{"command":"npx","args":["-y","tool-windsurf"]}}}"#)
    t.file(
        ".config/zed/settings.json",
        #"{"context_servers":{"a":{"command":"npx","args":["tool-zed"]},"b":{"command":{"path":"npx","args":["-y","tool-zed-old"],"env":{}}}}}"#
    )
    t.file(
        ".config/opencode/opencode.jsonc",
        """
        {
          "$schema": "https://opencode.ai/config.json", // the URL's "//" is not a comment
          "mcp": { "servers": { "o": { "type": "local", "command": ["npx", "-y", "tool-opencode"] } } },
          "note": "a /* in a string, and a ,} too",
        }
        """)
    t.file(".config/opencode/opencode.json", #"{"mcp":{"o2":{"type":"local","command":["bunx","tool-oc-bun"]}}}"#)
    let starts = npxStarts(t.root)
    #expect(starts?.npx == ["@playwright/mcp", "tool-vs-settings", "tool-windsurf", "tool-zed", "tool-zed-old", "tool-opencode"])
    #expect(starts?.bunx == ["tool-oc-bun"])
    // A comment that never ends, or text that is not JSON with the comments out, still holds every entry and is named.
    var unreadable: String?
    t.file(".config/zed/settings.json", #"{"context_servers": {} /* cut off"#)
    #expect(NpxConfigs.read(home: t.root, unreadable: &unreadable) == nil)
    #expect(unreadable == t.root + "/.config/zed/settings.json")
    t.file(".config/zed/settings.json", "{}")
    t.file(".config/opencode/opencode.jsonc", "{ \"mcp\": { // cut off\n")
    #expect(npxStarts(t.root) == nil)
}

@Test func commentsAndTrailingCommasComeOutOnlyOutsideStrings() {
    func plain(_ s: String) -> String? { NpxConfigs.withoutComments(Data(s.utf8)).map { String(decoding: $0, as: UTF8.self) } }
    #expect(
        plain(#"{"a": "x // y", "b": "/* z */", "c": "q,}", "d": "e\"//",}"#)
            == #"{"a": "x // y", "b": "/* z */", "c": "q,}", "d": "e\"//"}"#)
    #expect(plain("[1, 2, /* c */ ]") == "[1, 2   ]")
    #expect(plain("{} /* open") == nil)
    #expect(plain("[1,,]") == "[1,]", "only the last comma goes: the parser still refuses the rest")
    // A string ending in an escaped backslash ends there: the `//` after it is a comment.
    #expect(plain(#"{"a": "\\"} // c"#) == #"{"a": "\\"}  "#)
}

@Test func theBunEntriesAStartedPackageDependsOnStayToo() {
    let t = Tree()
    func entry(_ n: String, _ pkg: String) {
        t.file("\(bun)/\(n)/package.json", pkg)
        t.file("\(bun)/\(n)/index.js", bytes: 3 * MB / 2)
    }
    entry("srv@1.0.0@@@1", #"{"dependencies":{"dep-a":"^1"},"optionalDependencies":{"@sc/opt":"2.x"}}"#)
    entry("dep-a@1.2.0@@@1", #"{"dependencies":{"dep-c":"~3","srv":"*","absent":"1"}}"#)  // back to srv: a cycle
    entry("dep-c@3.0.0@@@1", #"{"dependencies":{"real":"npm:aliased@1"}}"#)
    entry("aliased@1.0.0@@@1", "{}")
    entry("@sc/opt@2.0.0@@@1", "{}")
    entry("other@1.0.0@@@1", #"{"dependencies":{"dep-a":"1"}}"#)
    t.file(".cursor/mcp.json", #"{"mcpServers":{"a":{"command":"bunx","args":["srv@latest"]}}}"#)
    let cache = t.root + "/" + bun
    func offered() -> [String] {
        var items = [
            Item(
                path: cache, rule: "bun.cache", name: "bun", group: "g", bucket: "caches", cost: .redownload, tier: .warm,
                reasons: [], rebuild: nil, measure: Walker.measure(cache))
        ]
        return npxScanner(home: t.root).oldCacheEntries(&items, processes: [someone])
            .map { $0.path.replacingOccurrences(of: cache + "/", with: "") }.sorted()
    }
    #expect(offered() == ["other@1.0.0@@@1"], "srv, what it depends on (optional and aliased too), and theirs stay")
    let entries = Scanner.entries(of: cache, Scanner.entryLayouts[0]).entries
    #expect(NpxConfigs.bunHeld(["srv"], entries: entries, cap: 4) == nil, "past the cap every entry stays")
    #expect(NpxConfigs.bunHeld(["srv"], entries: entries, cap: 5) != nil)
    // A held entry's dependency list that cannot be read holds every bun entry.
    entry("dep-c@3.0.0@@@1", #"{"dependencies":"#)
    #expect(offered() == [])
    entry("dep-c@3.0.0@@@1", "{}")
    unlink(cache + "/dep-a@1.2.0@@@1/package.json")
    #expect(offered() == [], "a held entry without a package.json")
    entry("dep-a@1.2.0@@@1", "{}")
    // An unheld entry's broken list does not matter.
    entry("other@1.0.0@@@1", "not json")
    #expect(offered() == ["dep-c@3.0.0@@@1", "aliased@1.0.0@@@1", "other@1.0.0@@@1"].sorted())
}

/// A bun cache in a fixture tree with `srv` started by bunx; `entry` writes one entry's `package.json`.
private struct BunDepScan {
    let t = Tree()
    var cache: String { t.root + "/" + bun }
    init() { t.file(".cursor/mcp.json", #"{"mcpServers":{"a":{"command":"bunx","args":["srv@latest"]}}}"#) }
    func entry(_ n: String, _ pkg: String) {
        t.file("\(bun)/\(n)/package.json", pkg)
        t.file("\(bun)/\(n)/index.js", bytes: 3 * MB / 2)
    }
    func offered() -> [String] {
        var items = [
            Item(
                path: cache, rule: "bun.cache", name: "bun", group: "g", bucket: "caches", cost: .redownload, tier: .warm,
                reasons: [], rebuild: nil, measure: Walker.measure(cache))
        ]
        return npxScanner(home: t.root).oldCacheEntries(&items, processes: [someone])
            .map { $0.path.replacingOccurrences(of: cache + "/", with: "") }.sorted()
    }
}

@Test func peerDependenciesAndScopedAliasesAreHeld() {
    let s = BunDepScan()
    s.entry("srv@1.0.0@@@1", #"{"peerDependencies":{"peer":"^1"},"dependencies":{"alias":"npm:@s/x@1"}}"#)
    s.entry("peer@1.0.0@@@1", "{}")
    s.entry("@s/x@1.0.0@@@1", "{}")
    s.entry("other@1.0.0@@@1", "{}")
    #expect(s.offered() == ["other@1.0.0@@@1"])
}

/// bun installs a required peer and never an optional one, so only the first is part of a bunx start.
@Test func anOptionalPeerIsNotHeldUnlessSomethingElseNeedsIt() {
    let s = BunDepScan()
    s.entry(
        "srv@1.0.0@@@1",
        #"{"peerDependencies":{"needed":"^1","extra":"^1","both":"^1","odd":"^1"},"dependencies":{"dep":"1"},"#
            + #""peerDependenciesMeta":{"extra":{"optional":true},"both":{"optional":true},"odd":{"optional":"yes"}}}"#)
    s.entry("dep@1.0.0@@@1", #"{"dependencies":{"both":"1"}}"#)
    for n in ["needed", "extra", "both", "odd"] { s.entry("\(n)@1.0.0@@@1", "{}") }
    #expect(s.offered() == ["extra@1.0.0@@@1"], "a dependency's own need, and a mark that is not `true`, still hold")
}

@Test func aLocalTarballHoldsTheUnnamedEntriesAndLinkOrPortalHoldNothing() {
    let s = BunDepScan()
    s.entry("srv@1.0.0@@@1", #"{"dependencies":{"t":"file:../t.tgz","l":"link:../l","p":"portal:../p"}}"#)
    s.entry("@T@89ab0123@@@1", "{}")
    s.entry("@GH@me-g-0abc123@@@1", "{}")
    s.entry("l@1.0.0@@@1", "{}")
    s.entry("p@1.0.0@@@1", "{}")
    #expect(s.offered() == ["l@1.0.0@@@1", "p@1.0.0@@@1"])
}

@Test func aGitDependencyHoldsOnlyTheUnnamedEntriesAndWhatTheyDependOn() {
    let s = BunDepScan()
    s.entry("srv@1.0.0@@@1", #"{"dependencies":{"g":"github:me/g","t":"https://x.dev/t.tgz"}}"#)
    s.entry("@G@0123abcd@@@1", #"{"dependencies":{"via-git":"1"}}"#)
    s.entry("@T@4567ef01@@@1", "{}")
    s.entry("via-git@1.0.0@@@1", "{}")
    s.entry("g@1.0.0@@@1", "{}")  // the dependency's key: held too, in case bun keeps the git one by name
    s.entry("other@1.0.0@@@1", "{}")
    #expect(s.offered() == ["other@1.0.0@@@1"])
    // Without the git dependency the unnamed entries go too.
    s.entry("srv@1.0.0@@@1", "{}")
    #expect(s.offered() == ["@G@0123abcd@@@1", "@T@4567ef01@@@1", "g@1.0.0@@@1", "other@1.0.0@@@1", "via-git@1.0.0@@@1"])
    // An unnamed entry the walk reaches without a package.json holds every entry.
    s.entry("srv@1.0.0@@@1", #"{"dependencies":{"g":"git+https://x.dev/g.git"}}"#)
    unlink(s.cache + "/@T@4567ef01@@@1/package.json")
    #expect(s.offered() == [])
}

@Test func aDependencyKeptOutsideTheCacheHoldsNothingAndEmptyListsAreEmpty() {
    let s = BunDepScan()
    s.entry(
        "srv@1.0.0@@@1",
        #"{"dependencies":{"local":"file:../local","ws":"workspace:*","rel":"./x"},"optionalDependencies":null,"peerDependencies":[]}"#)
    s.entry("local@1.0.0@@@1", "{}")
    s.entry("ws@1.0.0@@@1", "{}")
    s.entry("@T@89abcdef@@@1", "{}")
    #expect(s.offered() == ["@T@89abcdef@@@1", "local@1.0.0@@@1", "ws@1.0.0@@@1"])
    #expect(NpxConfigs.bunDependencies(s.cache + "/srv@1.0.0@@@1") == NpxConfigs.BunDeps())
}

@Test func copilotAndDevinMCPSettingsAreRead() {
    let t = Tree()
    t.file(".copilot/mcp-config.json", #"{"mcpServers":{"c":{"command":"npx","args":["-y","tool-copilot"]}}}"#)
    t.file(".config/devin/mcp_config.json", #"{"mcpServers":{"d":{"command":"bunx","args":["tool-devin"]}}}"#)
    let starts = npxStarts(t.root)
    #expect(starts?.npx == ["tool-copilot"])
    #expect(starts?.bunx == ["tool-devin"])
}

@Test func aPathInTheSettingsHoldsTheEntryItPointsInto() {
    let t = Tree()
    npxEntry(t, "aaaa1111", "foo")
    npxEntry(t, "bbbb2222", "bar")
    t.file(
        ".claude.json",
        #"{"mcpServers":{"n":{"command":"node","args":["~/.npm/_npx/aaaa1111/node_modules/foo/index.js"]}}}"#)
    var items = [npxItem(t)]
    let offered = npxScanner(home: t.root).oldCacheEntries(&items, processes: [someone]).map { ($0.path as NSString).lastPathComponent }
    #expect(offered == ["bbbb2222"])
    // bun too, with `$HOME` and an `=` before the path.
    t.file("\(bun)/srv@1.0.0@@@1/index.js", bytes: 3 * MB / 2)
    t.file("\(bun)/other@1.0.0@@@1/index.js", bytes: 3 * MB / 2)
    let arg = "--require=$HOME/.bun/install/cache/srv@1.0.0@@@1/index.js"
    t.file(".cursor/mcp.json", #"{"mcpServers":{"s":{"command":"node","args":[""# + arg + #""]}}}"#)
    let cache = t.root + "/" + bun
    var bunItems = [
        Item(
            path: cache, rule: "bun.cache", name: "bun", group: "g", bucket: "caches", cost: .redownload, tier: .warm, reasons: [],
            rebuild: nil, measure: Walker.measure(cache))
    ]
    #expect(
        npxScanner(home: t.root).oldCacheEntries(&bunItems, processes: [someone]).map { ($0.path as NSString).lastPathComponent }
            == ["other@1.0.0@@@1"])
}

@Test func projectAndPluginSettingsAreReadAndAnUnreadableOneHoldsEveryEntry() {
    let t = Tree()
    let proj = t.dir("Projects/app"), cproj = t.dir("Projects/cur")
    t.file(".claude.json", #"{"projects":{"\#(proj)":{},"\#(t.root)/Projects/gone":{}}}"#)
    t.file("Projects/app/.mcp.json", #"{"mcpServers":{"p":{"command":"npx","args":["-y","tool-proj"]}}}"#)
    t.file("Projects/app/.cursor/mcp.json", #"{"mcpServers":{"q":{"command":"npx","args":["tool-proj-cursor"]}}}"#)
    t.file(
        "Library/Application Support/Cursor/User/globalStorage/storage.json",
        #"{"backupWorkspaces":{"folders":[{"folderUri":"file://\#(cproj)"}]}}"#)
    t.file("Projects/cur/.mcp.json", #"{"mcpServers":{"c":{"command":"npx","args":["tool-cursor-recent"]}}}"#)
    t.file(".claude/plugins/cache/mkt/plug/1.0.0/.mcp.json", #"{"mcpServers":{"pl":{"command":"npx","args":["-y","tool-plugin"]}}}"#)
    t.file(".claude/plugins/cache/mkt/plug/1.0.0/node_modules/x/.mcp.json", #"{"mcpServers":{"z":{"command":"npx","args":["skipped"]}}}"#)
    #expect(
        npxStarts(t.root)?.npx == ["tool-proj", "tool-proj-cursor", "tool-cursor-recent", "tool-plugin"])
    // A listed project's settings that cannot be read hold every `_npx` entry.
    chmod(proj + "/.mcp.json", 0)
    defer { chmod(proj + "/.mcp.json", 0o644) }
    #expect(npxStarts(t.root) == nil)
    npxEntry(t, "aaaa1111", "other")
    var items = [npxItem(t)]
    #expect(npxScanner(home: t.root).oldCacheEntries(&items, processes: [someone]).isEmpty)
}

@Test func anUnreadableCursorProjectListHoldsEveryEntryAndIsNamed() {
    let t = Tree()
    let storage = "Library/Application Support/Cursor/User/globalStorage/storage.json"
    t.file(storage, #"{"backupWorkspaces":"#)  // cut off mid-write
    var unreadable: String?
    #expect(NpxConfigs.read(home: t.root, unreadable: &unreadable) == nil)
    #expect(unreadable == t.root + "/" + storage)
    // No such file is not a failure.
    unlink(t.root + "/" + storage)
    #expect(npxStarts(t.root) != nil)
}

@Test func aLinkedPluginsFolderIsReadThrough() {
    let t = Tree()
    let real = t.dir("dotfiles/claude-plugins")
    t.file(
        "dotfiles/claude-plugins/cache/mkt/plug/1.0.0/.mcp.json", #"{"mcpServers":{"pl":{"command":"npx","args":["-y","tool-linked"]}}}"#)
    t.dir(".claude")
    symlink(real, t.root + "/.claude/plugins")
    #expect(npxStarts(t.root)?.npx == ["tool-linked"])
    // A plugin version linked into a dev checkout is read too.
    let dev = t.dir("dev/plug")
    t.file("dev/plug/.mcp.json", #"{"mcpServers":{"d":{"command":"npx","args":["tool-dev"]}}}"#)
    symlink(dev, real + "/cache/mkt/plug/2.0.0")
    #expect(npxStarts(t.root)?.npx == ["tool-linked", "tool-dev"])
}

// MARK: - Keep guards on entries

@Test func anEntryALoginItemUsesOrThatHoldsAKeptItemStays() {
    let t = Tree()
    for n in ["plain", "agent", "kept"] { t.file("\(bun)/\(n)@1.0.0@@@1/package.json", bytes: 3 * MB / 2) }
    let cache = t.root + "/" + bun
    func offered(kept: [String] = [], agents: [(path: String, by: String)]? = []) -> [String] {
        var items = [
            Item(
                path: cache, rule: "bun.cache", name: "bun", group: "g", bucket: "caches", cost: .redownload, tier: .warm,
                reasons: [], rebuild: nil, measure: Walker.measure(cache))
        ]
        return npxScanner(home: t.root).oldCacheEntries(&items, processes: [someone], kept: kept, agents: { agents })
            .map { ($0.path as NSString).lastPathComponent }.sorted()
    }
    #expect(offered() == ["agent@1.0.0@@@1", "kept@1.0.0@@@1", "plain@1.0.0@@@1"])
    #expect(
        offered(kept: [cache + "/kept@1.0.0@@@1/bin"], agents: [(cache + "/agent@1.0.0@@@1/server.js", "the login item x.plist")])
            == ["plain@1.0.0@@@1"])
    #expect(offered(agents: nil) == [], "login items that cannot be read hold every entry")
}

// MARK: - Agent worktree holds are guarded

@Test func anAgentWorktreeHoldIsGuarded() {
    let path = "/tmp/wt/target"
    var items = [
        Item(
            path: path, rule: "rust.target", name: "t", group: "g", bucket: "build", cost: .rebuild, tier: .idle, reasons: [],
            rebuild: nil, measure: Measure())
    ]
    let held = CleanKit.Scanner.holdAgentWorktrees(
        &items, uses: [path: AgentWorktrees.Use(root: "/tmp/wt", activity: 0)], now: 1_000_000, processes: { nil })
    #expect(held == [path])
    #expect(items[0].tier == .warm)
}

// MARK: - Cargo's unpacked crates

private let cargoSrc = ".cargo/registry/src"

/// A registry/src with an old crate, a crate with one file written 4 days before the scan, and a crate under the size
/// floor; scanned 40 days after the files were made (their change times cannot be set back).
private func cargoEntries(processes: [ProcessCommand] = [someone]) -> [String: Tier] {
    let t = Tree()
    let reg = "\(cargoSrc)/index.crates.io-1949cf8c6b5b557f"
    var o = ScanOptions()
    o.now = Int64(time(nil)) + 40 * 86400
    o.home = t.root
    /// Unpacked as Cargo does: the archive's old file times, then `.cargo-ok` last.
    func crate(_ name: String, bytes: Int = 2 * MB) {
        date(t.file("\(reg)/\(name)/src/lib.rs", bytes: bytes), daysBefore: o.now, 3000)
        date(t.file("\(reg)/\(name)/.cargo-ok", "{\"v\":1}"), daysBefore: o.now, 40)
    }
    crate("serde-1.0.0")
    crate("tokio-1.38.0")
    date(t.file("\(reg)/tokio-1.38.0/Cargo.toml", "[package]\n"), daysBefore: o.now, 4)
    crate("tiny-0.1.0", bytes: 0)
    crate("patched-1.0.0")
    date(t.file("\(reg)/patched-1.0.0/src/fix.rs", "// edited by hand\n"), daysBefore: o.now, 35)
    t.file("\(reg)/no-marker-1.0.0/src/lib.rs", bytes: 2 * MB)
    t.file("\(cargoSrc)/stray-file", "")
    let s = CleanKit.Scanner(catalog: Catalog(rules: []), options: o)
    let path = t.root + "/" + cargoSrc
    var items = [
        Item(
            path: path, rule: "rust.cargo-registry", name: "Cargo registry", group: "Rust", bucket: "caches", cost: .redownload,
            tier: .warm, reasons: [], rebuild: nil, measure: Walker.measure(path))
    ]
    let out = s.oldCacheEntries(&items, processes: processes, open: { [] }, sockets: { [] }, agents: { [] })
    return Dictionary(uniqueKeysWithValues: out.map { (($0.path as NSString).lastPathComponent, $0.tier) })
}

@Test func cargoCratesGoOneByOneAndACrateUsedThisMonthStaysWhole() {
    #expect(
        cargoEntries() == ["serde-1.0.0": .cold],
        "tokio has a file from 4 days ago, tiny is under the size floor, patched was edited after unpacking, no-marker has no .cargo-ok")
}

@Test func noCrateIsOfferedWhileCargoOrRustAnalyzerRuns() {
    for tool in ["cargo", "rustc", "rust-analyzer"] {
        #expect(cargoEntries(processes: [someone, ProcessCommand(pid: 2, name: tool, args: [tool])]).isEmpty, "\(tool) running")
    }
}

/// What the settings start, the reason a nil had left out.
private func npxStarts(_ home: String) -> ConfigStarts? {
    var unreadable: String?
    return NpxConfigs.read(home: home, unreadable: &unreadable)
}

/// The npx packages the settings start.
private func npxNamed(_ home: String) -> Set<String>? { npxStarts(home)?.npx ?? nil }
