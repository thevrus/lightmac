import CleanKit
import Foundation

/// An installed app and everything read about it, before sizes are measured.
struct AppRecord: Sendable {
    var app: InstalledApp
    var names: [String]
    var signing: Signing
    /// Bundle IDs of the parts inside the app: extensions, helpers, XPC services, login items.
    var embedded: [String] = []
    /// Bundle IDs of frameworks the app ships. Not leftovers of this app, and not part of `embedded`.
    var frameworks: [String] = []
    /// Labels of the launch jobs the app carries in its own `Contents/Library/LaunchAgents` and `LaunchDaemons`.
    /// The app registers them itself, so a job file outside the bundle with one of these labels is the app's.
    var jobLabels: [String] = []
    /// Shipped by Apple (`com.apple.` or Apple's team). Never a rival for a third-party file.
    var isApple: Bool { app.bundleID.lowercased().hasPrefix("com.apple.") || signing.teamID == Profile.appleTeam }
}

/// What a Homebrew cask's install receipt says about removing it.
struct CaskInfo: Sendable, Equatable {
    var token: String
    var apps: [String]
    /// Where Homebrew put the apps (the symlinks it leaves in `Caskroom/<token>/<version>`).
    var linked: [String]
    /// `zap` paths to trash (`trash`, `delete`), unexpanded.
    var zap: [String]
    /// `zap` folders removed only when empty (`rmdir`), unexpanded.
    var rmdir: [String] = []
    /// launchd labels from the `uninstall` and `zap` stanzas.
    var launchctl: [String]
    /// The Homebrew prefix whose `Caskroom` holds the cask. Empty for a stanza read from the cached API file.
    var prefix = ""
    /// `binary` artifacts: the file each command link points at, and the link's own name or path when the cask sets one.
    var binaries: [CaskLink] = []
    /// Homebrew's own test for "installed" holds: the newest `.metadata/<version>/<timestamp>` folder has
    /// `Casks/<token>.json` (or `.internal.json`, `.rb`). From `Cask::Caskroom.cask_installed_caskfile`.
    var registered = false
    var linkNames: [String] = []
    /// `.app` bundles that sit in a version folder themselves, never moved out to an Applications folder.
    var bundles: [String] = []
    /// Folders below the prefix that Homebrew links the cask's man pages and shell completions into.
    var linkFolders: [String] = []
    /// The cask installed more than files Homebrew moved or linked: a `pkg`, an `installer` or a `suite`.
    var installers = false

    /// `<prefix>/Caskroom/<token>`: while this folder is there, `brew list --cask` shows the cask.
    var folder: String { prefix + "/Caskroom/" + token }
}

/// One `binary` artifact of a cask, as the install receipt writes it.
struct CaskLink: Sendable, Equatable {
    var source: String
    var target: String?
}

/// What becomes of Homebrew's record of a cask when its app is uninstalled.
struct CaskRecord: Sendable, Equatable {
    /// `<prefix>/Caskroom/<token>`.
    var folder: String
    /// Why the folder stays, in plain words. Nil when it is this app's alone and may go with it.
    var kept: String?
    /// The folder is a row in the plan (ticked or not), so it can go to the Trash with the app.
    var offered = false
    /// Homebrew's links whose target is inside the app: they point at nothing once the app is gone.
    var appLinks: [String] = []
    /// Homebrew's links whose target is inside the folder: they point at nothing only if the folder goes.
    var folderLinks: [String] = []
}

enum Apps {
    /// `/Applications`, `~/Applications` and one level of folders inside them (Utilities,
    /// Setapp, vendor folders). Apple's own apps in `/System/Applications` are left out.
    static func discover(_ env: UninstallEnvironment) -> [AppRecord] {
        var unread: [String] = []
        return discover(env, unread: &unread)
    }

    /// `discover`, adding to `unread` each folder there that exists but could not be listed.
    static func discover(_ env: UninstallEnvironment, unread: inout [String]) -> [AppRecord] {
        var seen = Set<String>()
        var out: [AppRecord] = []
        for top in [env.system("/Applications"), env.home + "/Applications"] {
            for p in bundles(in: top, depth: 2, unread: &unread) where seen.insert(p).inserted {
                if let r = read(p, env) { out.append(r) }
            }
        }
        return out
    }

    /// System extensions and drivers macOS has activated (`/Library/SystemExtensions/<UUID>/<id>.systemextension`).
    /// They run without their app being in an Applications folder, so they count as installed.
    static func systemExtensions(_ env: UninstallEnvironment) -> [AppRecord] {
        var unread: [String] = []
        return systemExtensions(env, unread: &unread)
    }

    /// Each folder there that exists but could not be listed is added to `unread`.
    static func systemExtensions(_ env: UninstallEnvironment, unread: inout [String]) -> [AppRecord] {
        let fm = FileManager.default
        let top = env.system("/Library/SystemExtensions")
        var out: [AppRecord] = []
        for slot in names(top, unread: &unread) where !slot.hasPrefix(".") {
            for n in names(top + "/" + slot, unread: &unread) {
                let ext = (n as NSString).pathExtension.lowercased()
                guard ext == "systemextension" || ext == "dext" else { continue }
                let path = top + "/" + slot + "/" + n
                let data = fm.contents(atPath: path + "/Contents/Info.plist") ?? fm.contents(atPath: path + "/Info.plist")
                let info = data.flatMap(Plist.dictionary(_:))
                // The bundle is named for its identifier; trust the name when the plist cannot be read.
                let id = (info?["CFBundleIdentifier"] as? String) ?? (n as NSString).deletingPathExtension
                let app = InstalledApp(bundleID: id, name: id, path: path, version: nil, bytes: 0, cask: nil)
                out.append(AppRecord(app: app, names: [], signing: Signing()))
            }
        }
        return out
    }

    static func bundles(in dir: String, depth: Int) -> [String] {
        var unread: [String] = []
        return bundles(in: dir, depth: depth, unread: &unread)
    }

    static func bundles(in dir: String, depth: Int, unread: inout [String]) -> [String] {
        guard depth > 0 else { return [] }
        var out: [String] = []
        for n in names(dir, unread: &unread) where !n.hasPrefix(".") {
            let p = dir + "/" + n
            // A symlinked app lives somewhere else; removing the link would not remove it.
            guard isDir(p) else { continue }
            if n.lowercased().hasSuffix(".app") { out.append(p) } else { out += bundles(in: p, depth: depth - 1, unread: &unread) }
        }
        return out
    }

    /// A folder's entries, sorted; none when it is not there. One that is there but cannot be listed is added
    /// to `unread`: what it holds is not known, so neither is what it claims.
    private static func names(_ dir: String, unread: inout [String]) -> [String] {
        switch LeftoverUninstaller.list(dir) {
        case .entries(let names): return names
        case .missing: return []
        case .unreadable:
            unread.append(dir)
            return []
        }
    }

    /// A bundle's `Info.plist` and the folder its parts sit in. A Mac app keeps both in `Contents`. An iPhone or
    /// iPad app keeps them right inside the bundle, and one installed on a Mac sits whole in `Wrapper`.
    /// A framework keeps the plist in `Resources` (also the symlink a versioned framework leaves at its root)
    /// or in `Versions/Current/Resources`.
    static func info(_ bundle: String) -> (info: [String: Any], base: String)? {
        var bases = [bundle + "/Contents"]
        for n in ((try? FileManager.default.contentsOfDirectory(atPath: bundle + "/Wrapper")) ?? []).sorted()
        where n.lowercased().hasSuffix(".app") {
            bases.append(bundle + "/Wrapper/" + n)
        }
        bases.append(bundle)
        if (bundle as NSString).pathExtension.lowercased() == "framework" {
            bases.append(bundle + "/Resources")
            bases.append(bundle + "/Versions/Current/Resources")
        }
        for base in bases {
            if let info = Plist.dictionary(at: base + "/Info.plist") {
                return (info, base)
            }
        }
        return nil
    }

    static func read(_ path: String, _ env: UninstallEnvironment) -> AppRecord? {
        guard let (info, base) = info(path) else { return nil }
        var signing = env.signing(path)
        if base.hasPrefix(path + "/Wrapper/") {
            // The wrapped bundle is the one that is signed with the app's groups.
            let inner = env.signing(base)
            signing.teamID = signing.teamID ?? inner.teamID
            signing.groups += inner.groups.filter { !signing.groups.contains($0) }
        }
        let file = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let display = info["CFBundleDisplayName"] as? String
        let bundleName = info["CFBundleName"] as? String
        let exe = info["CFBundleExecutable"] as? String
        var names: [String] = []
        for n in [display, bundleName, file, exe].compactMap(\.self) where !n.isEmpty && !names.contains(n) { names.append(n) }
        let version = (info["CFBundleShortVersionString"] as? String) ?? (info["CFBundleVersion"] as? String)
        let app = InstalledApp(
            bundleID: info["CFBundleIdentifier"] as? String ?? "", name: display ?? bundleName ?? file, path: path,
            version: version, bytes: 0, cask: nil)
        return AppRecord(
            app: app, names: names, signing: signing, embedded: embedded(in: path, base: base),
            frameworks: frameworks(in: path, base: base), jobLabels: jobLabels(in: path, base: base))
    }

    /// Labels of the job files in the app's own `Library/LaunchAgents` and `Library/LaunchDaemons`. Ported from
    /// another project (NOTICE): uninstalling Pritunl left the root service it registers from its bundle running.
    static func jobLabels(in app: String, base: String? = nil) -> [String] {
        var labels: [String] = []
        for folder in ["Library/LaunchAgents", "Library/LaunchDaemons"] {
            let dir = (base ?? app + "/Contents") + "/" + folder
            for n in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
            where (n as NSString).pathExtension.lowercased() == "plist" {
                if let label = LaunchJobs.read(dir + "/" + n)?["Label"] as? String, !label.isEmpty, !labels.contains(label) {
                    labels.append(label)
                }
            }
        }
        return labels
    }

    /// Folders inside a bundle where macOS looks for its parts.
    static let partFolders = [
        "PlugIns", "Extensions", "XPCServices", "Frameworks", "Helpers", "Resources", "Library/LoginItems",
        "Library/SystemExtensions", "Library/LaunchServices",
    ]

    /// Identifiers of the bundles one level inside the app's part folders. A privileged helper
    /// in `Library/LaunchServices` is a bare executable named by its identifier.
    static func embedded(in app: String, base: String? = nil) -> [String] {
        var ids: [String] = []
        for folder in partFolders {
            let dir = (base ?? app + "/Contents") + "/" + folder
            for n in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] {
                let ext = (n as NSString).pathExtension.lowercased()
                if ["app", "appex", "xpc", "systemextension", "bundle"].contains(ext) {
                    if let id = info(dir + "/" + n)?.info["CFBundleIdentifier"] as? String { ids.append(id) }
                } else if folder == "Library/LaunchServices", Identifier.isReverseDNS(n) {
                    ids.append(n)
                }
            }
        }
        return ids
    }

    /// Bundle ids of `.framework`s one level inside the app. Kept apart from `embedded`: a shared
    /// framework is not a leftover of the app that ships it.
    static func frameworks(in app: String, base: String? = nil) -> [String] {
        var ids: [String] = []
        for folder in partFolders {
            let dir = (base ?? app + "/Contents") + "/" + folder
            for n in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
            where (n as NSString).pathExtension.lowercased() == "framework" {
                if let id = info(dir + "/" + n)?.info["CFBundleIdentifier"] as? String, !id.isEmpty { ids.append(id) }
            }
        }
        return ids
    }

    static func isDir(_ p: String) -> Bool {
        var st = stat()
        return lstat(p, &st) == 0 && (st.st_mode & S_IFMT) == S_IFDIR
    }
}

enum Casks {
    /// Installed casks from `<prefix>/Caskroom`, read from each install receipt. No `brew` process.
    static func installed(_ env: UninstallEnvironment) -> [CaskInfo] {
        let fm = FileManager.default
        var out: [CaskInfo] = []
        for prefix in env.brewPrefixes {
            let room = prefix + "/Caskroom"
            guard let tokens = try? fm.contentsOfDirectory(atPath: room) else { continue }
            for token in tokens.sorted() where !token.hasPrefix(".") {
                let dir = room + "/" + token
                var info = CaskInfo(token: token, apps: [], linked: [], zap: [], launchctl: [], prefix: prefix)
                info.registered = hasCaskfile(token: token, dir: dir)
                if let data = fm.contents(atPath: dir + "/.metadata/INSTALL_RECEIPT.json"),
                    let receipt = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                    let artifacts = receipt["uninstall_artifacts"] as? [Any]
                {
                    read(artifacts, into: &info)
                    // The receipt's uninstall list leaves out what only installs (a `pkg`); the full list,
                    // when the receipt has one, still tells.
                    if let all = receipt["artifacts"] as? [Any] {
                        var full = CaskInfo(token: token, apps: [], linked: [], zap: [], launchctl: [])
                        read(all, into: &full)
                        info.installers = info.installers || full.installers
                    }
                }
                for version in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where !version.hasPrefix(".") {
                    for item in (try? fm.contentsOfDirectory(atPath: dir + "/" + version)) ?? []
                    where item.lowercased().hasSuffix(".app") {
                        let link = dir + "/" + version + "/" + item
                        if let dest = try? fm.destinationOfSymbolicLink(atPath: link) {
                            info.linked.append(dest.hasPrefix("/") ? dest : (link as NSString).deletingLastPathComponent + "/" + dest)
                            info.linkNames.append(item)
                        } else if Apps.isDir(link) {
                            info.bundles.append(link)
                        }
                    }
                }
                out.append(info)
            }
        }
        return out
    }

    /// A path as the disk names it, links followed, in one letter case: two spellings of one app compare equal.
    /// A path that cannot be resolved (its target is gone) is compared as written.
    static func same(_ path: String) -> String { Paths.fold(Paths.resolved(path)) }

    /// The cask that installed the app at `path`: Homebrew's own link to it (followed, any letter case),
    /// else the `app` stanza's file name in one of the Applications folders.
    static func owner(of path: String, in casks: [CaskInfo], env: UninstallEnvironment) -> CaskInfo? {
        let own = same(path)
        if let c = casks.first(where: { $0.linked.contains { same($0) == own } }) { return c }
        let dir = (path as NSString).deletingLastPathComponent
        guard dir == env.system("/Applications") || dir == env.home + "/Applications" else { return nil }
        let file = (path as NSString).lastPathComponent.lowercased()
        return casks.first { $0.apps.contains { $0.lowercased() == file } }
    }

    /// Other installed apps that are the cask's too, by name: one of Homebrew's links leads to them, or
    /// the receipt (or a link's own name) names their file, in any letter case and at any depth the
    /// Applications folders are searched. Another app with this app's own file name is a copy, not a sibling.
    static func siblings(of cask: CaskInfo, app: String, among records: [AppRecord]) -> [String] {
        let own = same(app)
        let file = (app as NSString).lastPathComponent.lowercased()
        let targets = Set(cask.linked.map(same))
        let names = Set((cask.apps + cask.linkNames).map { $0.lowercased() }).subtracting([file])
        return records.filter { r in
            let path = same(r.app.path)
            guard path != own else { return false }
            return targets.contains(path) || names.contains((r.app.path as NSString).lastPathComponent.lowercased())
        }
        .map(\.app.name).sorted()
    }

    /// Homebrew's test for an installed cask (`Cask::Caskroom.cask_installed_caskfile`): the folder is a real
    /// folder, and its newest `.metadata/<version>/<timestamp>` holds `Casks/<token>` as `json`,
    /// `internal.json` or `rb`.
    static func hasCaskfile(token: String, dir: String) -> Bool {
        let fm = FileManager.default
        guard Apps.isDir(dir) else { return false }
        var newest: (stamp: String, path: String)?
        for version in (try? fm.contentsOfDirectory(atPath: dir + "/.metadata")) ?? [] {
            for stamp in (try? fm.contentsOfDirectory(atPath: dir + "/.metadata/" + version)) ?? [] {
                if newest == nil || stamp > newest!.stamp { newest = (stamp, dir + "/.metadata/" + version + "/" + stamp) }
            }
        }
        guard let newest else { return false }
        return ["json", "internal.json", "rb"].contains { Paths.exists(newest.path + "/Casks/" + token + "." + $0) }
    }

    /// Said of the cask's folder and of its zap paths while a different app of the same file name is installed.
    static func namesake(_ file: String, at path: String) -> String { "a different app named \(file) is installed at \(path)" }

    /// Where a different app with this app's file name is installed: same name in any letter case, another
    /// bundle ID. An ID that is missing or cannot be read is not known to be the same, so it counts as
    /// different. The same ID is another copy of this app, which `otherCopies` holds on its own path.
    static func namesakes(of app: InstalledApp, among records: [AppRecord], env: UninstallEnvironment) -> [String] {
        let own = same(app.path)
        let file = (app.path as NSString).lastPathComponent
        let id = app.bundleID.lowercased()
        var found = records.filter { r in
            let name = (r.app.path as NSString).lastPathComponent.lowercased()
            guard same(r.app.path) != own, name == file.lowercased() else { return false }
            return id.isEmpty || r.app.bundleID.lowercased() != id
        }
        .map(\.app.path)
        // A bundle whose Info.plist cannot be read is in no record, and is still an app of that name.
        let known = Set(records.map { same($0.app.path) })
        for top in [env.system("/Applications"), env.home + "/Applications"] {
            for path in Apps.bundles(in: top, depth: 2)
            where (path as NSString).lastPathComponent.lowercased() == file.lowercased() && same(path) != own
                && !known.contains(same(path)) && !found.contains(path)
            {
                found.append(path)
            }
        }
        return found.sorted()
    }

    /// Whether Homebrew's record of `cask` is `app`'s alone, and which of the cask's command links point
    /// into the app or the record. The record goes only when token, receipt and app path all agree.
    static func record(_ cask: CaskInfo, app: String, siblings: [String], namesakes: [String] = [], env: UninstallEnvironment)
        -> CaskRecord?
    {
        guard !cask.prefix.isEmpty else { return nil }
        let folder = cask.folder
        let file = (app as NSString).lastPathComponent
        let own = same(app)
        // Every other app the cask is known to have installed: named by the receipt or by a link in the folder.
        // If one of them can still be on this Mac, the folder is not this app's alone.
        let otherNames = (cask.apps + cask.linkNames).filter { $0.lowercased() != file.lowercased() }
        let liveLink = zip(cask.linkNames, cask.linked).first { _, dest in same(dest) != own && Paths.real(dest) != nil }
        var kept: String?
        if !Apps.isDir(folder) {
            kept = "it is not a plain folder"
        } else if Paths.isAtOrInside(folder, env.system("/usr")) {
            kept = "it is under /usr, where LightMac moves nothing"
        } else if !cask.registered {
            kept = "Homebrew's own install file for \(cask.token) is not in it"
        } else if !cask.apps.contains(where: { $0.lowercased() == file.lowercased() }) {
            kept = "its receipt does not name \(file)"
        } else if !cask.linked.contains(where: { same($0) == own }) {
            kept = "Homebrew's link in it does not point at this copy of the app"
        } else if let bundle = cask.bundles.first {
            kept = "it holds the app \((bundle as NSString).lastPathComponent) itself, not a link to it"
        } else if !siblings.isEmpty {
            kept = "the cask's other app \(siblings.joined(separator: ", ")) is still installed"
        } else if let namesake = namesakes.first {
            // The receipt names a file, not an app: nothing says which of the two the cask's files belong to.
            kept = Self.namesake(file, at: namesake)
        } else if let liveLink {
            kept = "Homebrew's link in it still points at \(liveLink.0)"
        } else if let other = otherNames.first {
            // Not found by name or by link: it may be renamed or moved, and nobody can say it is gone.
            kept = "the cask also installed \(other), which may still be on this Mac under another name or in another place"
        } else if cask.installers || cachedZap(token: cask.token, cache: env.caskCache)?.installers == true {
            kept = "the cask installed more than this app (an installer package or a suite), which only Homebrew can remove"
        }
        let links = links(cask, app: app)
        return CaskRecord(folder: folder, kept: kept, appLinks: links.app, folderLinks: links.folder)
    }

    /// The cask's `binary` links that are really its own: a symlink, in the Homebrew prefix (its `bin`, or
    /// the place below the prefix the receipt names), whose target resolves into the app or the cask's
    /// folder. A regular file, a link to anything else, and any place outside the prefix are left out.
    static func links(_ cask: CaskInfo, app: String) -> (app: [String], folder: [String]) {
        guard !cask.prefix.isEmpty, let prefix = Paths.real(cask.prefix) else { return ([], []) }
        let realApp = Paths.real(app), realFolder = Paths.real(cask.folder)
        var candidates: [String] = []
        for b in cask.binaries {
            let named = b.target ?? (b.source as NSString).lastPathComponent
            var link = named.replacingOccurrences(of: "$HOMEBREW_PREFIX", with: cask.prefix)
            if !link.hasPrefix("/") { link = cask.prefix + "/bin/" + link }
            let parts = link.split(separator: "/")
            guard !parts.contains(".."), !parts.contains("."), Paths.isAtOrInside(link, cask.prefix), link != cask.prefix
            else { continue }
            candidates.append(link)
        }
        // Man pages and shell completions have no name of their own in the receipt: every entry of the
        // prefix folder Homebrew links that kind into is looked at, and judged like a command link.
        for sub in cask.linkFolders {
            let top = cask.prefix + "/" + sub
            let dirs = sub == "share/man" ? LeftoverUninstaller.entries(top).filter { $0.hasPrefix("man") }.map { top + "/" + $0 } : [top]
            for dir in dirs { candidates += LeftoverUninstaller.entries(dir).map { dir + "/" + $0 } }
        }
        func strictlyInside(_ path: String, _ dir: String?) -> Bool {
            dir.map { path != $0 && Paths.isAtOrInside(path, $0) } ?? false
        }
        var intoApp: [String] = []
        var intoFolder: [String] = []
        for link in Set(candidates) {
            // The folder the link sits in must itself be inside the prefix, as the disk locates it.
            guard let dir = Paths.real((link as NSString).deletingLastPathComponent),
                dir == prefix || Paths.isAtOrInside(dir, prefix)
            else { continue }
            var st = stat()
            guard lstat(link, &st) == 0, (st.st_mode & S_IFMT) == S_IFLNK, let dest = Paths.real(link) else { continue }
            if strictlyInside(dest, realApp) { intoApp.append(link) } else if strictlyInside(dest, realFolder) { intoFolder.append(link) }
        }
        return (intoApp.sorted(), intoFolder.sorted())
    }

    /// Where Homebrew links each kind of artifact, below the prefix (`Cask::Config`: `manpagedir`,
    /// `bash_completion`, `zsh_completion`, `fish_completion`).
    static let linkFolders = [
        "manpage": "share/man", "bash_completion": "etc/bash_completion.d", "zsh_completion": "share/zsh/site-functions",
        "fish_completion": "share/fish/vendor_completions.d",
    ]

    /// Reads `app`, `binary`, `zap` and `uninstall` artifacts, as the receipt and the API both write them.
    static func read(_ artifacts: [Any], into info: inout CaskInfo) {
        for case let a as [String: Any] in artifacts {
            if let binary = a["binary"] as? [Any], let source = binary.first as? String {
                let target = binary.dropFirst().compactMap { ($0 as? [String: Any])?["target"] as? String }.first
                info.binaries.append(CaskLink(source: source, target: target))
            }
            for (key, folder) in linkFolders where a[key] != nil && !info.linkFolders.contains(folder) { info.linkFolders.append(folder) }
            if a["pkg"] != nil || a["installer"] != nil || a["suite"] != nil { info.installers = true }
            for case let stanza as [String: Any] in (a["uninstall"] as? [Any]) ?? [] where stanza["pkgutil"] != nil {
                info.installers = true
            }
            if let app = a["app"] as? [Any] {
                for v in app {
                    if let s = v as? String { info.apps.append((s as NSString).lastPathComponent) }
                    if let d = v as? [String: Any], let t = d["target"] as? String { info.apps.append((t as NSString).lastPathComponent) }
                }
            }
            for key in ["zap", "uninstall"] {
                for case let stanza as [String: Any] in (a[key] as? [Any]) ?? [] {
                    if key == "zap" {
                        for k in ["trash", "delete"] { info.zap += strings(stanza[k]) }
                        info.rmdir += strings(stanza["rmdir"])
                    }
                    info.launchctl += strings(stanza["launchctl"])
                }
            }
        }
    }

    /// The zap stanza from BrewKit's cached `cask.json`, for a cask whose receipt has none.
    static func cachedZap(token: String, cache: String?) -> CaskInfo? {
        guard let cache, let artifacts = CaskIndex.artifacts(token: token, in: cache) else { return nil }
        var info = CaskInfo(token: token, apps: [], linked: [], zap: [], launchctl: [])
        read(artifacts, into: &info)
        return info
    }

    /// `cask.json` parsed once per version of the file: it is about 20 MB and took ~250 ms to parse, once for the plan
    /// and again for the recheck right before each app's move. A file changed in any way (other inode, size or
    /// modification time) is parsed again, so the answer is always the one the file on disk gives now.
    enum CaskIndex {
        private struct Key: Equatable {
            var path: String, dev: Int64, ino: UInt64, size: Int64, sec: Int, nsec: Int
        }
        private nonisolated(unsafe) static var last: (key: Key, byToken: [String: [Any]])?
        private static let lock = NSLock()

        static func artifacts(token: String, in path: String) -> [Any]? {
            var st = stat()
            guard stat(path, &st) == 0 else { return nil }
            let key = Key(
                path: path, dev: Int64(st.st_dev), ino: UInt64(st.st_ino), size: Int64(st.st_size),
                sec: st.st_mtimespec.tv_sec, nsec: st.st_mtimespec.tv_nsec)
            return lock.withLock { () -> [Any]? in
                if let last, last.key == key { return last.byToken[token] }
                guard let data = FileManager.default.contents(atPath: path),
                    let all = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
                else {
                    last = nil
                    return nil
                }
                var byToken: [String: [Any]] = [:]
                var seen: Set<String> = []
                // The first entry for a token decides, as `first(where:)` did, even when it has no artifacts.
                for entry in all {
                    guard let t = entry["token"] as? String, seen.insert(t).inserted, let a = entry["artifacts"] as? [Any] else { continue }
                    byToken[t] = a
                }
                last = (key, byToken)
                return byToken[token]
            }
        }
    }

    private static func strings(_ v: Any?) -> [String] {
        if let s = v as? String { return [s] }
        return (v as? [Any])?.compactMap { $0 as? String } ?? []
    }
}
