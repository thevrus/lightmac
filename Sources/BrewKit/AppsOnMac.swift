import CleanKit
import Foundation

/// Apps that are on this Mac without Homebrew: dragged in, from the App Store, put there by an installer. A cask that
/// would install one of them has nothing left to do, so it must not be offered.
enum AppsOnMac {
    /// Where the app of each cask is, by token. Only the exact file name a cask installs counts: "T3 Code (Nightly).app"
    /// is `t3-code@nightly`, never `t3-code`. An app Homebrew did install is left to the cask that did.
    ///
    /// A name alone is weak: a browser's web app or any bundle in ~/Applications can share it. So a cask that names its
    /// bundle ids must list this app's id, and one that names none matches only an app at the top of `top`, the main
    /// Applications folder.
    static func outside(apps: [AppBundle], installed: [InstalledCask], catalog: [CaskVersionRecord], top: String?)
        -> [String: String]
    {
        let records = Dictionary(grouping: catalog.filter { $0.identity.appName != nil }) { $0.identity.appName! }
        var found: [String: String] = [:]
        // A cask without links to its apps still owns the ones it names.
        let owned = Set(installed.filter(\.linkedApps.isEmpty).flatMap(\.identity.apps))
        for app in apps where !owned.contains(app.fileName.lowercased()) && !installed.contains(where: { $0.installed(app) }) {
            let id = app.bundleID.lowercased()
            guard !webApps.contains(where: id.hasPrefix) else { continue }
            let atTop = top.map { (app.path as NSString).deletingLastPathComponent == $0 } ?? false
            // A cask that lists this id is proof, wherever the app is. Without proof, only the top of /Applications counts,
            // and there every cask of the name takes it: Homebrew could install none of them over it. Cask ids go stale
            // (MonitorControl changed its id), so a missing id is no reason to refuse.
            let named = records[app.fileName.lowercased()] ?? []
            let proven = named.filter { $0.identity.ids.contains(id) }
            let claims = !proven.isEmpty ? proven : atTop ? named : []
            for cask in claims where found[cask.token] == nil { found[cask.token] = app.path }
        }
        return found
    }

    /// The edition on this Mac of each cask that is not: `t3-code` when "T3 Code (Nightly).app" is here. Editions are
    /// casks of one name before the "@" in their tokens. `outside` is what the function above found.
    static func editions(apps: [AppBundle], installed: [InstalledCask], catalog: [CaskVersionRecord], outside: [String: String])
        -> [String: OtherEdition]
    {
        var here = outside
        for cask in installed where here[cask.token] == nil {
            // Several apps: no single one says which edition this is.
            let own = cask.linkedApps.isEmpty ? apps.filter(cask.installed).map(\.path) : Array(cask.linkedApps)
            if own.count == 1 { here[cask.token] = own[0] }
        }
        let byPath = Dictionary(apps.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let taken = Set(outside.keys).union(installed.map(\.token))
        // Sorted, so with two editions here the same one is named each time.
        let found = Dictionary(grouping: here.keys.sorted()) { Categories.base($0) }
        let ids = Dictionary(catalog.map { ($0.token, $0.identity.ids) }, uniquingKeysWith: { first, _ in first })
        var out: [String: OtherEdition] = [:]
        for cask in catalog where !taken.contains(cask.token) {
            guard let file = cask.identity.appName else { continue }
            let others = (found[Categories.base(cask.token)] ?? []).compactMap { token -> OtherEdition? in
                guard let app = here[token].flatMap({ byPath[$0] }) else { return nil }
                // A beta's leftovers name the regular app too (Chrome, Firefox). An id only the beta names is its own: two apps.
                let own = cask.identity.ids
                let same = own.contains(app.bundleID.lowercased()) && own.isSubset(of: ids[token] ?? [])
                let beside = app.fileName.lowercased() != file
                return OtherEdition(
                    name: (app.fileName as NSString).deletingPathExtension, path: app.path, sameApp: same || !beside, fitsBeside: beside)
            }
            out[cask.token] = others.first(where: \.sameApp) ?? others.first
        }
        return out
    }

    /// Bundle ids of the small apps Chromium browsers make for websites ("Slack.app" that opens slack.com), every channel.
    static let webApps = [
        "com.google.chrome.app.", "com.google.chrome.beta.app.", "com.google.chrome.dev.app.", "com.google.chrome.canary.app.",
        "com.microsoft.edgemac.app.", "com.microsoft.edgemac.beta.app.", "com.microsoft.edgemac.dev.app.",
        "com.microsoft.edgemac.canary.app.", "com.brave.browser.app.", "com.brave.browser.beta.app.",
        "com.brave.browser.nightly.app.", "org.chromium.chromium.app.", "company.thebrowser.browser.app.",
        "com.vivaldi.vivaldi.app.",
    ]
}

extension CaskIdentity {
    /// The one app this cask is about, as its file is called, lowercased. A cask that runs an installer names it only
    /// among what it removes. Nil when there is none, or several: then no single app says whether it is here.
    var appName: String? {
        if !apps.isEmpty { return apps.count == 1 ? apps.first : nil }
        let removed = removes.filter { ($0 as NSString).deletingLastPathComponent == "/Applications" }
        return removed.count == 1 ? removed.first.map { ($0 as NSString).lastPathComponent.lowercased() } : nil
    }
}
