import Foundation
import Testing

@testable import CleanKit

private let installers = Rule.make(
    "id = \"junk.installers\"\nkind = \"path\"\npaths = [\"~/Downloads/*.dmg\"]\ncost = \"redownload\"\nwarm_days = 14\n")

private func tier(_ path: String, in t: Tree) -> Tier {
    let c = KeepSafe.check([Candidate(path: path, rule: installers, fromEach: false)], home: t.root)[0]
    // Judged as if untouched for a year, so only KeepSafe can keep it.
    var options = ScanOptions()
    options.now += 365 * 86400
    return item(c, options: options).tier
}

@Test func diskImagesOfTheUserAreNeverOneClick() {
    let t = Tree()
    #expect(tier(t.file("Downloads/Taxes 2024.dmg", "encrcdsa"), in: t) == .review)
    #expect(tier(t.file("Desktop/Wedding photos.DMG"), in: t) == .review)
    #expect(tier(t.file("Downloads/Tool.pkg"), in: t) == .review)
    // A package manager's own download is a cache.
    #expect(tier(t.file("Library/Caches/Homebrew/downloads/a--Slack.dmg"), in: t) == .cold)
}

@Test func aDatabaseInAFolderNamedCacheIsKept() {
    let t = Tree()
    let s = "Library/Application Support/"
    t.file(s + "Ledger/Cache/deep/er/ledger.sqlite")
    #expect(tier(t.root + "/" + s + "Ledger/Cache", in: t) == .review)
    // What Chromium keeps in `Cache` is a cache.
    t.file(s + "Slack/Cache/Cache_Data/index")
    t.file(s + "Slack/Cache/Cache_Data/f_000001")
    #expect(tier(t.root + "/" + s + "Slack/Cache", in: t) == .cold)
    // Its own engine folders may use a database and are still caches.
    t.file(s + "Slack/GPUPersistentCache/data.db")
    #expect(tier(t.root + "/" + s + "Slack/GPUPersistentCache", in: t) == .cold)
    // Under ~/Library/Caches a database is a cache by Apple's rules.
    t.file("Library/Caches/com.example/Cache.db")
    #expect(tier(t.root + "/Library/Caches/com.example", in: t) == .cold)
}

@Test func aFolderTooBigOrDeepToCheckIsKept() {
    let t = Tree()
    let dir = t.dir("Library/Application Support/Big/Cache")
    for i in 0..<20 { t.file("Library/Application Support/Big/Cache/f\(i)") }
    #expect(KeepSafe.holdsDatabase(dir, maxEntries: 10) == .unknown)
    #expect(KeepSafe.holdsDatabase(dir) == .no)
    t.dir("Library/Application Support/Big/Cache/1/2/3")
    #expect(KeepSafe.holdsDatabase(dir, maxDepth: 2) == .unknown)
}

@Test func whatCleanRefusesOutsideTheHomeFolderIsNotCalledSafe() {
    let c = KeepSafe.check([Candidate(path: "/Library/Audio/Apple Loops/Apple", rule: installers, fromEach: false)], home: "/Users/me")[0]
    #expect(c.verdict?.floor == .review)
    #expect(c.verdict?.reasons == ["outside your home folder, so Clean never touches it"])
}

@Test func coreDataAndLevelDBStoresInAFolderNamedCacheAreKept() {
    let t = Tree()
    let s = "Library/Application Support/"
    t.file(s + "Notes/Cache/Model.storedata")  // Core Data's XML/binary store
    #expect(tier(t.root + "/" + s + "Notes/Cache", in: t) == .review)
    t.file(s + "Chat/Cache/db/000005.ldb")  // LevelDB table file
    #expect(tier(t.root + "/" + s + "Chat/Cache", in: t) == .review)
    t.file(s + "Web/Cache/IndexedDB/https_app_0.indexeddb.blob/1/00/1")  // IndexedDB keeps blobs beside its LevelDB
    #expect(tier(t.root + "/" + s + "Web/Cache", in: t) == .review)
}

@Test func applicationSupportIsMatchedWhateverItsCase() {
    let t = Tree()
    t.file("Library/Application Support/Ledger/Cache/ledger.sqlite")
    // The volume ignores case, so a rule can name the same folder in any case.
    #expect(tier(t.root + "/library/application support/Ledger/Cache", in: t) == .review)
}

/// Chromium's own caches use its disk cache format, never LevelDB: adding LevelDB must not keep them.
@Test func chromiumCachesStayCachesWithLevelDBKnown() {
    let t = Tree()
    let p = "Library/Application Support/Google/Chrome/Default/"
    for f in [
        "Cache/Cache_Data/index", "Cache/Cache_Data/data_0", "Cache/Cache_Data/f_00000a", "Code Cache/js/index",
        "Code Cache/js/index-dir/the-real-index", "Code Cache/wasm/index", "GPUCache/index", "GPUCache/data_1",
        "Service Worker/CacheStorage/abc/index.txt", "Service Worker/CacheStorage/abc/def/index", "Service Worker/ScriptCache/index",
    ] { t.file(p + f) }
    for folder in ["Cache", "Code Cache", "GPUCache", "Service Worker/CacheStorage", "Service Worker/ScriptCache"] {
        #expect(tier(t.root + "/" + p + folder, in: t) == .cold, "\(folder)")
    }
    // The service worker's registration database next to them is LevelDB and is kept.
    t.file(p + "Service Worker/Database/000003.ldb")
    #expect(tier(t.root + "/" + p + "Service Worker", in: t) == .review)
}

/// The remover reaches this account's own temporary and cache folders and refuses every other one, so what a rule finds
/// in another waits, never in one click. The imported Metal rule names every account's folder literally.
@Test func onlyThisAccountsOwnTempFoldersMayGoInOneClick() throws {
    let t = Tree()
    let metal = try #require(Catalog.load(from: rulesRoot).rules.first { $0.id == "macos.gpu-shader-caches" })
    for path in ["/private/var/folders/zz/abc/C/x/com.apple.metal", "/var/folders/zz/abc/T/x"] {
        let c = KeepSafe.check([Candidate(path: path, rule: metal, fromEach: false)], home: t.root)[0]
        #expect(c.verdict?.floor == .review, "\(path)")
        #expect(c.verdict?.reasons.first == KeepSafe.perUserTempReason)
    }
    // A home inside /var/folders (every test home) is judged as before.
    let inside = KeepSafe.check([Candidate(path: t.root + "/x", rule: metal, fromEach: false)], home: t.root)[0]
    #expect(inside.verdict == nil)
    #expect(Paths.perUserFolders.count == 2 && Paths.perUserFolders.allSatisfy { $0.hasPrefix("/var/folders/") })
    for own in Paths.perUserFolders {
        for path in [own + "/x/com.apple.metal", "/private" + own + "/x/com.apple.metal"] {
            #expect(KeepSafe.check([Candidate(path: path, rule: metal, fromEach: false)], home: t.root)[0].verdict == nil, "\(path)")
            #expect(Paths.isOwnTemp(path, sandboxed: false) && !Paths.inPerUserTemp(path, home: t.root))
            // A `CLM_HOME` run reaches nothing outside its home.
            #expect(!Paths.isOwnTemp(path, sandboxed: true))
        }
        for sneaky in [own + "/../../../../Users/x", own + "/./x", own + "/x/.."] {
            #expect(!Paths.isOwnTemp(sneaky, sandboxed: false) && Paths.inPerUserTemp(sneaky, home: t.root), "\(sneaky)")
        }
        // The folder itself, and a neighbor whose name starts the same.
        #expect(!Paths.isOwnTemp(own, sandboxed: false) && !Paths.isOwnTemp(own + "x/a", sandboxed: false))
    }
}

/// A `$TMPDIR` a shell set to a folder of the user's own must not make the temp rules list that folder.
@Test func tempRulesLookOnlyInThisAccountsOwnTempFolder() {
    let own = Paths.perUserFolders[0]
    for same in [own, own + "/", "/private" + own, "/private" + own + "/"] {
        #expect(Paths.ruleTmpDir(env: ["TMPDIR": same]) == same.trimmingSuffix("/"), "\(same)")
    }
    for other in [["TMPDIR": Paths.home + "/work"], ["TMPDIR": "/tmp"], ["TMPDIR": own + "/sub"], ["TMPDIR": ""], [:]] {
        let dir = Paths.ruleTmpDir(env: other)
        #expect(!Paths.exists(dir) && dir.hasPrefix("/nonexistent"), "\(other)")
    }
}
