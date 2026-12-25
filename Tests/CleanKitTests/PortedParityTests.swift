import Foundation
import Testing

@testable import CleanKit

/// The rules in `Rules/ported/parity.toml`, scanned on a fixture home: what one click may take, and what waits.
@Test func portedParityRulesTierAsDocumented() {
    let t = Tree()
    let rules = Catalog.load(from: rulesRoot).rules.filter { $0.id.hasPrefix("ported.parity.") }.map { r -> Rule in
        var r = r
        r.paths = r.paths?.map { $0.hasPrefix("~/") ? t.root + $0.dropFirst() : $0 }
        r.running_apps = nil  // whatever runs on the test machine must not decide the answer
        return r
    }
    #expect(rules.count == 12)

    let ardia = "Library/Application Support/com.ardia.browser/Chromium/"
    let wechat = "Library/Containers/com.tencent.xinWeChat/Data/"
    let wecom = "Library/Containers/com.tencent.WeWorkMac/Data/"
    let worker = "Library/Application Support/Cursor/User/globalStorage/anysphere.cursor-agent-worker/"
    let old = [
        worker + "cursor-agent-worker-1.log",
        ".local/share/cursor-agent/agent.log",
        "Library/Application Support/Codex/Crashpad/pending/a.dmp",
        "Library/DiagnosticReports/app.ips",
        "Library/DiagnosticReports/notes.txt",
        "Library/DiagnosticReports/Retired/old.ips",
        ".oh-my-zsh/cache/grep-alias",
        ".oh-my-zsh/cache/completions/_gh",
        ".oh-my-zsh/cache/dotenv-allowed.list",
        ".oh-my-zsh/cache/last-working-dir",
        ".oh-my-zsh/cache/.zsh-update",
        ardia + "Profile 1/GPUCache/x",
        ardia + "Default/Cookies",
        ardia + "Default/Service Worker/CacheStorage/x",
        wechat + "Documents/app_data/log/1.xlog",
        wecom + "Library/Application Support/WXWork/Log/1.log",
        wecom + "Documents/cefcache/wew_1/Cache/x",
        wecom + "Documents/cefcache/Default/Local Storage/x",
        wechat + "Documents/app_data/radium/web/profiles/p/Service Worker/CacheStorage/x",
        wecom + "Documents/cefcache/Default/Service Worker/CacheStorage/x",
        "Library/Application Support/com.NeatDownloadManager/123/seg.x0",
        "Library/Application Support/com.NeatDownloadManager/NeatDB.db",
        ".lesshst",
        "Library/Application Support/LarkShell/iron/users/u/profile_main/Service Worker/CacheStorage/blob",
        "Library/Application Support/LarkShell/iron/users/u/profile_main/Cookies",
        "Library/Application Support/Figma/DesktopProfile/v38/GPUCache/data_0",
        "Library/Application Support/Figma/DesktopProfile/v38/Local Storage/leveldb",
    ]
    for f in old { t.file(f, bytes: 4096) }
    t.file(worker + "cursor-agent-worker-2.log", bytes: 4096)  // written today: too young
    t.file(wechat + "Documents/app_data/log/2.xlog", bytes: 4096)
    for f in old {
        var p = f
        while !p.isEmpty && p != "." {
            t.age(p, days: 40)
            p = (p as NSString).deletingLastPathComponent
        }
    }

    var o = ScanOptions()
    o.minBytes = 0; o.index = .off; o.ignore = IgnoreList(); o.home = t.root
    let items = CleanKit.Scanner(catalog: Catalog(rules: rules), options: o).scan().items
    let tiers = Dictionary(uniqueKeysWithValues: items.map { (String($0.path.dropFirst(t.root.count + 1)), $0.tier) })

    #expect(tiers[worker + "cursor-agent-worker-1.log"] == .junk)
    #expect(tiers[worker + "cursor-agent-worker-2.log"] == nil, "a log from today waits a week")
    #expect(tiers[".local/share/cursor-agent/agent.log"] == .junk)
    #expect(tiers["Library/Application Support/Codex/Crashpad/pending/a.dmp"] == .junk)
    #expect(tiers["Library/DiagnosticReports/app.ips"] == .junk)
    #expect(tiers["Library/DiagnosticReports/notes.txt"] == nil, "only report files")
    #expect(tiers["Library/DiagnosticReports"] == nil, "the folder stays")
    #expect(!tiers.keys.contains { $0.contains("Retired") }, "subfolders stay")
    #expect(tiers[".oh-my-zsh/cache/grep-alias"].map(\.autoCleanable) == true)
    #expect(tiers[".oh-my-zsh/cache/completions"] == nil, "an open shell autoloads from it")
    for kept in ["dotenv-allowed.list", "last-working-dir", ".zsh-update"] {
        #expect(tiers[".oh-my-zsh/cache/" + kept] == nil, "\(kept) is the user's state")
    }
    #expect(tiers[ardia + "Profile 1/GPUCache/x"].map(\.autoCleanable) == true)
    #expect(!tiers.keys.contains { $0.hasPrefix(ardia + "Default") }, "cookies and Service Worker storage stay")
    #expect(tiers[wechat + "Documents/app_data/log/1.xlog"] == .junk)
    #expect(tiers[wecom + "Library/Application Support/WXWork/Log/1.log"] == .junk)
    #expect(tiers[wechat + "Documents/app_data/log/2.xlog"] == nil, "a log from today waits a week")
    #expect(tiers[wecom + "Documents/cefcache/wew_1/Cache/x"].map(\.autoCleanable) == true)
    #expect(!tiers.keys.contains { $0.hasPrefix(wecom + "Documents/cefcache/Default/Local Storage") })
    #expect(tiers["Library/Application Support/Figma/DesktopProfile/v38/GPUCache/data_0"].map(\.autoCleanable) == true)
    #expect(!tiers.keys.contains { $0.contains("Local Storage") || $0.hasSuffix("Cookies") || $0.hasSuffix("NeatDB.db") })

    // These need a decision, never one click.
    #expect(tiers["Library/Application Support/com.NeatDownloadManager/123"] == .review)
    #expect(tiers[".lesshst"] == .review)
    #expect(tiers["Library/Application Support/LarkShell/iron/users/u/profile_main/Service Worker/CacheStorage"] == .review)
    #expect(tiers[wechat + "Documents/app_data/radium/web/profiles/p/Service Worker/CacheStorage"] == .review)
    #expect(tiers[wecom + "Documents/cefcache/Default/Service Worker/CacheStorage"] == .review)
}

/// The holds: an owner that is running makes the item hot, whatever its age.
@Test func portedParityRulesHoldWhileTheirOwnerRuns() {
    let all = Catalog.load(from: rulesRoot).rules
    func rule(_ id: String) -> Rule { all.first { $0.id == id }! }
    var o = ScanOptions(); o.now = 1_000_000_000
    let s = CleanKit.Scanner(catalog: Catalog(rules: []), options: o)
    var m = Measure(); m.bytes = 1; m.newest = o.now - 40 * 86400
    #expect(s.classify(rule("ported.parity.codex-crashpad-pending"), m, running: ["Codex"]).0 == .hot)
    #expect(s.classify(rule("ported.parity.codex-crashpad-pending"), m, running: []).0 == .junk)
    #expect(s.classify(rule("ported.parity.cursor-agent-worker-logs"), m, running: ["Cursor"]).0 == .hot)
    #expect(s.classify(rule("ported.parity.ardia-caches"), m, running: ["Ardia"]).0 == .hot)
    #expect(rule("ported.parity.ardia-caches").min_age_days == 3)
    #expect(rule("ported.parity.cursor-agent-logs").min_age_days == 7, "the floor, since the CLI may run as node")
}
