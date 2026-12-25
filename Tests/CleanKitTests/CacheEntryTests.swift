import Darwin
import Foundation
import Testing

@testable import CleanKit

// R1: old entries inside a package cache that is in use. A change time cannot be set back, so these tests move
// the scan's clock 30 days ahead instead: every file was "changed" 30 days before it.

private let ahead: Int64 = 30 * 86400
private let MB = 1 << 20
private let someone = ProcessCommand(pid: 1, name: "launchd", args: ["/sbin/launchd"])
private let noConfigs = NSTemporaryDirectory() + "clm-no-home-" + UUID().uuidString

private func scanner() -> CleanKit.Scanner {
    var o = ScanOptions()
    o.now = Int64(time(nil)) + ahead
    o.home = noConfigs  // no AI tool settings name an npx package
    return CleanKit.Scanner(catalog: Catalog(rules: []), options: o)
}

/// Sets a file's access and write times to `days` before the shifted clock.
private func used(_ t: Tree, _ rel: String, accessDaysAgo: Double, writtenDaysAgo: Double = 30) {
    let base = Int(time(nil)) + Int(ahead)
    var times = [
        timeval(tv_sec: base - Int(accessDaysAgo * 86400), tv_usec: 0), timeval(tv_sec: base - Int(writtenDaysAgo * 86400), tv_usec: 0),
    ]
    utimes(t.root + "/" + rel, &times)
}

private func cacheItem(_ path: String, rule: String, tier: Tier) -> Item {
    Item(
        path: path, rule: rule, name: "cache", group: "g", bucket: "caches", cost: .redownload, tier: tier, reasons: [],
        rebuild: nil, measure: Walker.measure(path))
}

private let bun = ".bun/install/cache"

private func taken(_ t: Tree, _ got: [Item], under rel: String) -> Set<String> {
    Set(got.map { String($0.path.dropFirst(t.root.count + rel.count + 2)) })
}

@Test func bunTakesOnlyOldUnsharedWholeEntriesOfAMegabyteOrMore() {
    let t = Tree()
    let names = [
        "old@1.0.0@@@1", "@types/node@20.0.0@@@1", "fresh@2.0.0@@@1", "cloned@3.0.0@@@1", "linked@4.0.0@@@1",
        "target@5.0.0@@@1", "holder@6.0.0@@@1", "small@7.0.0@@@1", "locked@8.0.0@@@1",
    ]
    for n in names { t.file("\(bun)/\(n)/index.js", bytes: n.hasPrefix("small") ? 100_000 : 3 * MB / 2) }
    used(t, "\(bun)/fresh@2.0.0@@@1/index.js", accessDaysAgo: 1, writtenDaysAgo: 1)
    // A clone in a project, and a hard link: live copies.
    t.dir("Projects/app/node_modules/cloned")
    #expect(clonefile(t.root + "/\(bun)/cloned@3.0.0@@@1/index.js", t.root + "/Projects/app/node_modules/cloned/index.js", 0) == 0)
    t.file("\(bun)/hardlinked@9.0.0@@@1/index.js", bytes: 3 * MB / 2)
    t.dir("Projects/app/node_modules/hl")
    #expect(link(t.root + "/\(bun)/hardlinked@9.0.0@@@1/index.js", t.root + "/Projects/app/node_modules/hl/index.js") == 0)
    // A per-package link beside the entries points at one; a link inside one entry points into another.
    try! FileManager.default.createSymbolicLink(atPath: t.root + "/\(bun)/linked", withDestinationPath: t.root + "/\(bun)/linked@4.0.0@@@1")
    t.dir("\(bun)/holder@6.0.0@@@1/node_modules")
    try! FileManager.default.createSymbolicLink(
        atPath: t.root + "/\(bun)/holder@6.0.0@@@1/node_modules/target", withDestinationPath: t.root + "/\(bun)/target@5.0.0@@@1")
    // An entry that cannot all be read.
    t.dir("\(bun)/locked@8.0.0@@@1/sub")
    chmod(t.root + "/\(bun)/locked@8.0.0@@@1/sub", 0)
    defer { chmod(t.root + "/\(bun)/locked@8.0.0@@@1/sub", 0o755) }

    var items = [cacheItem(t.root + "/" + bun, rule: "bun.cache", tier: .warm)]
    let before = items[0].bytes
    // 25 days on: past the 14 for `idle`, short of the 30 for `cold`. (At 30 days on, a file's change time, which
    // cannot be set back, sat right on the `cold` line: a slow second during setup tipped it over.)
    let got = scanner(daysAhead: 25).oldCacheEntries(&items, processes: [someone])
    #expect(taken(t, got, under: bun) == ["old@1.0.0@@@1", "@types/node@20.0.0@@@1"])
    #expect(got.allSatisfy { $0.tier == .idle && $0.bytes >= UInt64(MB) })
    #expect(got.first?.reasons.first?.hasPrefix("not written or unpacked for 25 d") == true, "\(got.map(\.reasons))")
    #expect(items[0].bytes == before - got.reduce(0) { $0 + $1.bytes })
    #expect(items[0].tier == .warm)
}

/// A real read, not a set time. On macOS a read moves the access time only while it is older than the last write,
/// so a read of an old package is usually not seen: that is why only caches with a live-copy signal are pruned.
@Test func aRealReadIsHeldOnlyWhenTheDiskRecordsIt() {
    let t = Tree()
    t.file("\(bun)/read@1.0.0@@@1/index.js", bytes: 3 * MB / 2)
    let file = t.root + "/\(bun)/read@1.0.0@@@1/index.js"
    used(t, "\(bun)/read@1.0.0@@@1/index.js", accessDaysAgo: 40, writtenDaysAgo: 40)
    var before = stat()
    stat(file, &before)
    _ = FileManager.default.contents(atPath: file)
    var after = stat()
    stat(file, &after)
    let recorded = after.st_atimespec.tv_sec > before.st_atimespec.tv_sec
    var items = [cacheItem(t.root + "/" + bun, rule: "bun.cache", tier: .warm)]
    let got = scanner().oldCacheEntries(&items, processes: [someone])
    // Documented gap: when the disk did not record the read, the entry is offered.
    #expect(got.isEmpty == recorded, "access time moved: \(recorded)")
}

@Test func homebrewDownloadsGoFileByFileAndCargoAndCacacheAreNotPruned() {
    let t = Tree()
    let dl = "Library/Caches/Homebrew/downloads"
    t.file("\(dl)/abc--wget-1.0.bottle.tar.gz", bytes: 2 * MB)
    t.file("\(dl)/def--curl-2.0.bottle.tar.gz.incomplete", bytes: 2 * MB)
    t.file("\(dl)/ghi--new.bottle.tar.gz", bytes: 2 * MB)
    used(t, "\(dl)/ghi--new.bottle.tar.gz", accessDaysAgo: 2, writtenDaysAgo: 2)
    var items = [cacheItem(t.root + "/" + dl, rule: "system.homebrew-cache", tier: .warm)]
    #expect(taken(t, scanner().oldCacheEntries(&items, processes: [someone]), under: dl) == ["abc--wget-1.0.bottle.tar.gz"])
    // No sign of use for these: reads are invisible and nothing clones from them.
    for (rel, rule) in [(".cargo/registry/src", "rust.cargo-registry"), (".npm/_cacache", "npm.cache")] {
        t.file(rel + "/x/y/z.bin", bytes: 2 * MB)
        var other = [cacheItem(t.root + "/" + rel, rule: rule, tier: .warm)]
        #expect(scanner(daysAhead: 400).oldCacheEntries(&other, processes: [someone]).isEmpty, "\(rel)")
    }
}

@Test func nothingIsTakenWhileTheToolRunsByAnyNameOrWithoutAProcessList() {
    let t = Tree()
    t.file("\(bun)/old@1.0.0@@@1/index.js", bytes: 3 * MB / 2)
    t.file("Library/Caches/Homebrew/downloads/a.bottle.tar.gz", bytes: 2 * MB)
    let cache = t.root + "/" + bun
    var items = [
        cacheItem(cache, rule: "bun.cache", tier: .hot),
        cacheItem(t.root + "/Library/Caches/Homebrew/downloads", rule: "system.homebrew-cache", tier: .warm),
    ]
    #expect(scanner().oldCacheEntries(&items, processes: [someone]).count == 2)
    #expect(scanner().oldCacheEntries(&items, processes: nil).isEmpty)
    #expect(scanner().oldCacheEntries(&items, processes: []).isEmpty)
    let bunRuns = ProcessCommand(pid: 2, name: "bun", args: ["bun", "install"])
    let nodeWithPath = ProcessCommand(pid: 3, name: "node", args: ["node", "tool.js", "--cache-dir=" + cache + "/"])
    let nodeInside = ProcessCommand(pid: 4, name: "node", args: ["node", "x.js"], cwd: cache + "/old@1.0.0@@@1")
    // As brew.sh starts it: brew.rb is the 4th argument.
    let brew = ProcessCommand(
        pid: 5, name: "ruby",
        args: [
            "/opt/homebrew/Library/Homebrew/vendor/portable-ruby/current/bin/ruby", "-W1", "--disable=gems,rubyopt",
            "/opt/homebrew/Library/Homebrew/brew.rb", "upgrade",
        ])
    for (p, left) in [(bunRuns, 1), (nodeWithPath, 1), (nodeInside, 1), (brew, 1)] {
        #expect(scanner().oldCacheEntries(&items, processes: [someone, p]).count == left, "\(p.name) \(p.args)")
    }
    #expect(scanner().oldCacheEntries(&items, processes: [someone, bunRuns, brew]).isEmpty)
    items[0].tier = .review
    #expect(scanner().oldCacheEntries(&items, processes: [someone]).count == 1)
}

@Test func aPrunedCacheGoesWholeOnlyAfterFourteenDaysWithoutAChange() {
    let t = Tree()
    t.file("\(bun)/abc/package.json", "{}")
    t.file("\(bun)/def/package.json", "{}")
    used(t, "\(bun)/abc/package.json", accessDaysAgo: 30, writtenDaysAgo: 1)
    used(t, "\(bun)/def/package.json", accessDaysAgo: 30, writtenDaysAgo: 30)
    var items = [
        cacheItem(t.root + "/" + bun, rule: "bun.cache", tier: .cold), cacheItem(t.root + "/\(bun)/def", rule: "other", tier: .cold),
    ]
    scanner().heldByReads(&items)
    #expect(items[0].tier == .warm)
    #expect(items[0].reasons == ["changed 1 d ago"], "the early stop at a recent change names that change")
    #expect(items[1].tier == .cold)
    used(t, "\(bun)/abc/package.json", accessDaysAgo: 30, writtenDaysAgo: 5)
    var five = [cacheItem(t.root + "/" + bun, rule: "bun.cache", tier: .cold)]
    scanner().heldByReads(&five)
    #expect(five[0].tier == .warm)
    used(t, "\(bun)/abc/package.json", accessDaysAgo: 20, writtenDaysAgo: 20)
    var again = [cacheItem(t.root + "/" + bun, rule: "bun.cache", tier: .cold)]
    scanner().heldByReads(&again)
    #expect(again[0].tier == .cold)
}

@Test func npxAndCargoStillGoWholeOnlyAfterFourteenQuietDays() {
    let t = Tree()
    t.file(".npm/_npx/abc/package.json", "{}")
    used(t, ".npm/_npx/abc/package.json", accessDaysAgo: 1, writtenDaysAgo: 30)
    t.file(".cargo/registry/src/i/tokio/lib.rs", "x")
    used(t, ".cargo/registry/src/i/tokio/lib.rs", accessDaysAgo: 4, writtenDaysAgo: 4)
    var items = [
        cacheItem(t.root + "/.npm/_npx", rule: "npm.cache", tier: .cold),
        cacheItem(t.root + "/.cargo/registry/src", rule: "rust.cargo-registry", tier: .idle),
    ]
    scanner().heldByReads(&items)
    #expect(items.map(\.tier) == [.warm, .warm])
}

/// bun names a tarball or git package `@T@<hash>@@@1`: an entry, not a scope. It goes whole, never `dist` alone.
@Test func anAtNamedPackageEntryIsWholeNotAScope() {
    let t = Tree()
    t.file("\(bun)/@T@abc@@@1/dist/big.js", bytes: 2 * MB)
    t.file("\(bun)/@types/node@20.0.0@@@1/index.d.ts", bytes: 2 * MB)
    var items = [cacheItem(t.root + "/" + bun, rule: "bun.cache", tier: .warm)]
    let got = taken(t, scanner().oldCacheEntries(&items, processes: [someone]), under: bun)
    #expect(got == ["@T@abc@@@1", "@types/node@20.0.0@@@1"])
    #expect(!got.contains { $0.hasSuffix("/dist") })
    #expect(CleanKit.Scanner.isScope("@types") && !CleanKit.Scanner.isScope("@T@522a931ba63b2c65@@@1"))
}

/// A folder in iCloud is never opened, so an entry holding one is not read whole and is not taken.
@Test func anEntryWithAFolderInICloudIsNotTaken() {
    let t = Tree()
    t.file("\(bun)/old@1.0.0@@@1/index.js", bytes: 3 * MB / 2)
    t.file("\(bun)/cloud@2.0.0@@@1/index.js", bytes: 3 * MB / 2)
    t.file("\(bun)/cloud@2.0.0@@@1/lib/new.js")
    let lib = t.root + "/\(bun)/cloud@2.0.0@@@1/lib"
    var st = stat()
    lstat(lib, &st)
    #expect(chflags(lib, st.st_flags | UInt32(UF_NODUMP)) == 0)
    Dataless.$testFlag.withValue(UInt32(UF_NODUMP)) {
        var items = [cacheItem(t.root + "/" + bun, rule: "bun.cache", tier: .warm)]
        #expect(Walker.measure(t.root + "/\(bun)/cloud@2.0.0@@@1").errors == 1)
        #expect(taken(t, scanner().oldCacheEntries(&items, processes: [someone]), under: bun) == ["old@1.0.0@@@1"])
    }
}

// MARK: - Owner ruling (2026-12-13): old bun and npx entries go `cold`

/// A scanner whose clock is `days` past now: every file was changed that long before it.
private func scanner(daysAhead days: Int64) -> CleanKit.Scanner {
    var o = ScanOptions()
    o.now = Int64(time(nil)) + days * 86400
    o.home = noConfigs  // no AI tool settings name an npx package
    return CleanKit.Scanner(catalog: Catalog(rules: []), options: o)
}

/// bun's own layout: each entry `<name>@<version>@@@1` also has an index link `<name>/<version>@@@1` pointing at it
/// (bun's `create_index_link`, "for auto-install", best effort; installs never read it). 5,618 of them on the owner's
/// Mac held every entry they point at, so per-entry pruning offered next to nothing.
private func bunEntry(_ t: Tree, _ name: String, _ version: String, bytes: Int = 3 * MB / 2) {
    t.file("\(bun)/\(name)@\(version)@@@1/package.json", bytes: bytes)
    t.dir("\(bun)/\(name)")
    try! FileManager.default.createSymbolicLink(
        atPath: t.root + "/\(bun)/\(name)/\(version)@@@1", withDestinationPath: t.root + "/\(bun)/\(name)@\(version)@@@1")
}

@Test func onlyTheOldUnsharedBunEntryComesOutAndItIsCold() {
    let t = Tree()
    bunEntry(t, "old", "1.0.0")
    bunEntry(t, "cloned", "2.0.0")
    bunEntry(t, "fresh", "3.0.0")
    // bun clones each package into node_modules: that copy is in use, and deleting the entry would free nothing.
    t.dir("Projects/app/node_modules/cloned")
    #expect(
        clonefile(t.root + "/\(bun)/cloned@2.0.0@@@1/package.json", t.root + "/Projects/app/node_modules/cloned/package.json", 0) == 0)
    used(t, "\(bun)/fresh@3.0.0@@@1/package.json", accessDaysAgo: 2, writtenDaysAgo: 2)
    var items = [cacheItem(t.root + "/" + bun, rule: "bun.cache", tier: .hot)]
    let got = scanner(daysAhead: 31).oldCacheEntries(&items, processes: [someone])
    #expect(taken(t, got, under: bun) == ["old@1.0.0@@@1"])
    #expect(got.map(\.tier) == [.cold])
    // The space actually freed: the entry's own blocks, never the clone's.
    #expect(got.first?.bytes == Walker.measure(t.root + "/\(bun)/old@1.0.0@@@1").bytes)
    #expect(items[0].tier == .hot, "the cache as a whole keeps its tier")
}

/// bun at 14 days still offers an entry, at `idle`; at 30 days it is `cold`.
@Test func aBunEntryIsIdleAfterFourteenDaysAndColdAfterThirty() {
    let t = Tree()
    bunEntry(t, "mid", "1.0.0")
    var items = [cacheItem(t.root + "/" + bun, rule: "bun.cache", tier: .warm)]
    #expect(scanner(daysAhead: 20).oldCacheEntries(&items, processes: [someone]).map(\.tier) == [.idle])
    items = [cacheItem(t.root + "/" + bun, rule: "bun.cache", tier: .warm)]
    #expect(scanner(daysAhead: 31).oldCacheEntries(&items, processes: [someone]).map(\.tier) == [.cold])
}

/// Only a link of bun's exact index shape is let go; another link beside the entries, or a folder that holds a file
/// too, still holds what it points at.
@Test func onlyBunsOwnIndexLinksLetTheirEntryGo() {
    let t = Tree()
    bunEntry(t, "a", "1.0.0")
    bunEntry(t, "@scope/b", "2.0.0")
    // A folder of links that also holds a file is an entry, and its link holds `c`.
    bunEntry(t, "c", "3.0.0")
    t.file("\(bun)/c/notes.txt", "x")
    // A link that points at another version than its name says.
    bunEntry(t, "d", "4.0.0")
    try! FileManager.default.createSymbolicLink(atPath: t.root + "/\(bun)/d/9.9.9@@@1", withDestinationPath: t.root + "/\(bun)/d@4.0.0@@@1")
    var items = [cacheItem(t.root + "/" + bun, rule: "bun.cache", tier: .warm)]
    let got = taken(t, scanner(daysAhead: 31).oldCacheEntries(&items, processes: [someone]), under: bun)
    #expect(got == ["a@1.0.0@@@1", "@scope/b@2.0.0@@@1"])
    #expect(CleanKit.Scanner.isVersionIndex(t.root + "/\(bun)/a") && !CleanKit.Scanner.isVersionIndex(t.root + "/\(bun)/d"))
    // An index link whose entry is gone (taken before) still leaves its folder out of the entries.
    try! FileManager.default.removeItem(atPath: t.root + "/\(bun)/a@1.0.0@@@1")
    #expect(CleanKit.Scanner.isVersionIndex(t.root + "/\(bun)/a"))
}

/// npx: an entry `_npx/<hash>` with no write or unpack for 30 days is `cold`, even while the folder as a whole is held
/// for review (the keep rule); a younger one stays, and so does every entry while npx runs or a process works inside.
@Test func oldNpxEntriesAreColdUnderAFolderHeldForReview() {
    let t = Tree()
    let npx = ".npm/_npx"
    t.file("\(npx)/0a1b2c3d4e5f6a7b/node_modules/old-tool/index.js", bytes: 2 * MB)
    t.file("\(npx)/0a1b2c3d4e5f6a7b/package.json", "{}")
    t.file("\(npx)/1111222233334444/node_modules/new-tool/index.js", bytes: 2 * MB)
    used(t, "\(npx)/1111222233334444/node_modules/new-tool/index.js", accessDaysAgo: 3, writtenDaysAgo: 3)
    let root = t.root + "/" + npx
    var items = [cacheItem(root, rule: "npm.cache", tier: .review)]
    let got = scanner(daysAhead: 31).oldCacheEntries(&items, processes: [someone])
    #expect(taken(t, got, under: npx) == ["0a1b2c3d4e5f6a7b"])
    #expect(got.map(\.tier) == [.cold])
    #expect(items[0].tier == .review, "the folder as a whole never goes cold")
    // At 20 days npx offers nothing: it has no `idle` step.
    items = [cacheItem(root, rule: "npm.cache", tier: .review)]
    #expect(scanner(daysAhead: 20).oldCacheEntries(&items, processes: [someone]).isEmpty)
    // npx running, as `npx`, as `npm exec`, or a server started from the cache: nothing is taken. npm sets its process
    // title, so a live `npx -y some-mcp` reads as below (`ps` on macOS: `node`, then "npm exec some-mcp" and three
    // empty arguments), with a scoped package too.
    let held = [
        ProcessCommand(pid: 2, name: "node", args: ["npm exec some-mcp", "", "", ""]),
        ProcessCommand(pid: 6, name: "node", args: ["npm exec @modelcontextprotocol/server-filesystem /tmp", "", "", ""]),
        ProcessCommand(pid: 7, name: "node", args: ["npx -y @scope/pkg", "", ""]),
        ProcessCommand(pid: 3, name: "node", args: ["node", "/opt/homebrew/lib/node_modules/npm/bin/npm-cli.js", "exec", "x"]),
        ProcessCommand(pid: 4, name: "node", args: ["node", root + "/1111222233334444/node_modules/.bin/new-tool"]),
    ]
    for p in held {
        items = [cacheItem(root, rule: "npm.cache", tier: .review)]
        #expect(scanner(daysAhead: 31).oldCacheEntries(&items, processes: [someone, p]).isEmpty, "\(p.args)")
    }
    // Another node program whose title has words is not npx.
    let other = ProcessCommand(pid: 8, name: "node", args: ["next-server (v15.1.0)", ""])
    items = [cacheItem(root, rule: "npm.cache", tier: .review)]
    #expect(scanner(daysAhead: 31).oldCacheEntries(&items, processes: [someone, other]).count == 1)
    // A node process with a file in `_npx` open, or working in it, holds every entry.
    for path in [root + "/0a1b2c3d4e5f6a7b/node_modules/old-tool/index.js", root + "/1111222233334444"] {
        items = [cacheItem(root, rule: "npm.cache", tier: .review)]
        #expect(scanner(daysAhead: 31).oldCacheEntries(&items, processes: [someone], open: { [(path, "node")] }).isEmpty, "\(path)")
    }
    items = [cacheItem(root, rule: "npm.cache", tier: .review)]
    #expect(scanner(daysAhead: 31).oldCacheEntries(&items, processes: [someone], open: { nil }).isEmpty, "unreadable: nothing")
    items = [cacheItem(root, rule: "npm.cache", tier: .review)]
    #expect(scanner(daysAhead: 31).oldCacheEntries(&items, processes: [someone], open: { [("/tmp/elsewhere", "node")] }).count == 1)
    // npm's other caches under review are not pruned: only `_npx` is.
    t.file(".npm/_cacache/content-v2/x.bin", bytes: 2 * MB)
    var cacache = [cacheItem(t.root + "/.npm/_cacache", rule: "npm.cache", tier: .review)]
    #expect(scanner(daysAhead: 31).oldCacheEntries(&cacache, processes: [someone]).isEmpty)
}

/// An entry holding a socket stays, though the cache around it is `hot` for that socket or not: a socket file within two
/// levels (a program out of sight may use it), a live one at any depth, or an entry that cannot be read for them.
@Test func aCacheEntryHoldingASocketStays() {
    let t = Tree()
    bunEntry(t, "plain", "1.0.0")
    bunEntry(t, "deep", "2.0.0")
    t.file("\(bun)/deep@2.0.0@@@1/a/b/c/x.bin", bytes: 2 * MB)
    let deep = t.root + "/\(bun)/deep@2.0.0@@@1/a/b/c/run.sock"
    var items = [cacheItem(t.root + "/" + bun, rule: "bun.cache", tier: .hot)]
    let got = taken(t, scanner(daysAhead: 31).oldCacheEntries(&items, processes: [someone], sockets: { [(deep, "daemon")] }), under: bun)
    #expect(got == ["plain@1.0.0@@@1"])
    items = [cacheItem(t.root + "/" + bun, rule: "bun.cache", tier: .hot)]
    #expect(scanner(daysAhead: 31).oldCacheEntries(&items, processes: [someone], sockets: { nil }).isEmpty, "no socket list")
    #expect(CleanKit.Scanner.holdsSocket(t.root + "/\(bun)/plain@1.0.0@@@1", live: []) == false)
    #expect(CleanKit.Scanner.holdsSocket(t.root + "/\(bun)/missing@1.0.0@@@1", live: []) == false)
}

/// A bun cache of more than 2,000 packages is still read for sockets to the end, so it is not held for review as too
/// many to check, and its old entries still go one by one. A socket file in it still holds it.
@Test func aBunCacheOfMoreThanTwoThousandPackagesKeepsItsPruning() {
    let t = Tree()
    let cache = t.dir(bun)
    for i in 0...2_000 { t.dir("\(bun)/p\(i)@1.0.0@@@1") }
    bunEntry(t, "old", "1.0.0")
    let bunRule = Rule.make("id = \"bun.cache\"\nkind = \"path\"\npaths = [\"\(cache)\"]\ncost = \"redownload\"\n")
    let other = Rule.make("id = \"system.app-caches\"\nkind = \"path\"\npaths = [\"\(cache)\"]\ncost = \"rebuild\"\n")
    #expect(KeepSafe.socketFiles(cache) == .tooMany, "past the usual limit")
    let checked = KeepSafe.check([Candidate(path: cache, rule: bunRule, fromEach: false)], home: t.root, sockets: { [] })[0]
    #expect(checked.verdict?.floor == nil, "\(String(describing: checked.verdict?.reasons))")
    let wide = KeepSafe.check([Candidate(path: cache, rule: other, fromEach: false)], home: t.root, sockets: { [] })[0]
    #expect(wide.verdict?.floor == .review, "any other folder that wide still waits")
    var items = [cacheItem(cache, rule: "bun.cache", tier: .warm)]
    #expect(
        taken(t, scanner(daysAhead: 31).oldCacheEntries(&items, processes: [someone], sockets: { [] }), under: bun) == ["old@1.0.0@@@1"])
    // A socket file two levels down, in the 2,001st folder. A short folder: a socket's path must fit in 104 bytes.
    var template = Array("/tmp/clmce.XXXXXX".utf8CString)
    let short = String(cString: mkdtemp(&template)!)
    defer { try? FileManager.default.removeItem(atPath: short) }
    let wideCache = short + "/" + bun
    for i in 0...2_000 { try! FileManager.default.createDirectory(atPath: wideCache + "/p\(i)", withIntermediateDirectories: true) }
    let s = socket(AF_UNIX, SOCK_STREAM, 0)
    defer { close(s) }
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let path = wideCache + "/p2000/s"
    _ = withUnsafeMutableBytes(of: &addr.sun_path) { b in
        path.withCString { strncpy(b.baseAddress!.assumingMemoryBound(to: CChar.self), $0, b.count - 1) }
    }
    let bound = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    #expect(bound == 0)
    let shortRule = Rule.make("id = \"bun.cache\"\nkind = \"path\"\npaths = [\"\(wideCache)\"]\ncost = \"redownload\"\n")
    let held = KeepSafe.check([Candidate(path: wideCache, rule: shortRule, fromEach: false)], home: short, sockets: { [] })[0]
    #expect(held.verdict?.floor == .review, "\(String(describing: held.verdict?.reasons))")
}
