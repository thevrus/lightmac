import Foundation

/// Last check on what the path rules picked, whichever rule it was: things that look like a cache or a
/// download but may be the only copy of the user's data go to `review`, never to the one-click clean.
/// Imported rules stay as they are; this stands behind them.
public enum KeepSafe {
    /// Adds a `review` floor to every candidate that may hold the user's own data.
    /// `sockets` reads the UNIX sockets running programs use (`Processes.unixSockets`), once per call.
    static func check(
        _ found: [Scanner.Candidate], home: String = Paths.home,
        sockets: () -> [(path: String, by: String)]? = Processes.unixSockets
    ) -> [Scanner.Candidate] {
        let live = found.isEmpty ? [] : sockets().map(folded)
        let found = found.map { c -> Scanner.Candidate in
            guard let (tier, why) = socketHold(c, live: live) else { return c }
            return c.held(at: tier, because: why)
        }
        let checked = found.map { c in
            // Files the user put somewhere are judged by the installer provider (a zip it proved stays `cold`).
            guard
                // The temp floor comes first: no exception below may let a /var/folders item the remover refuses through.
                // The macOS installer check already holds its finds at `review`, and the person moves them by hand.
                let why = inPerUserTemp(c, home: home)
                    ?? projectInTemp(c, home: home)
                    ?? (passesOutsideHome(c) ? nil : outsideHome(c.path, home: home))
                    ?? onlyTagged(c, home: home)
                    ?? holdsInstalledTools(c.path, home: home)
                    ?? holdsSavedData(c.path, home: home)
                    ?? holdsLinkedPackages(c.path, home: home)
                    ?? providerFoundUserData(c)
                    ?? editedMailCopy(c)
                    ?? (c.rule.kind == .path ? reason(c.path, home: home) : nil)
            else { return c }
            return held(c, why)
        }
        // A folder that would take a tagged folder held above along with it is held too.
        let tagged = checked.filter { onlyTagged($0, home: home) != nil }
        guard !tagged.isEmpty else { return checked }
        return checked.map { c in
            guard (c.verdict?.floor ?? .junk) < .review,
                let inner = tagged.first(where: { $0.path.lowercased().hasPrefix(c.path.lowercased() + "/") })
            else { return c }
            return held(c, holdsTagged((inner.path as NSString).lastPathComponent, as: inner.rule.traits.tagMark ?? "a cache"))
        }
    }

    // MARK: Sockets a running program uses

    /// The live sockets, each path once, with its case folded once for every candidate to compare against.
    typealias LiveSockets = [(folded: String, path: String, by: String)]

    static func folded(_ sockets: [(path: String, by: String)]) -> LiveSockets {
        var seen = Set<String>()
        return sockets.compactMap { s in
            let f = s.path.lowercased()
            return seen.insert(f).inserted ? (f, s.path, s.by) : nil
        }
    }

    /// A folder a running program listens or talks on through a UNIX socket inside it is in use, whatever its age says:
    /// taken, the program runs on with its socket gone, and its clients cannot find it (cua-driver and Docker's secrets
    /// engine keep theirs in `~/Library/Caches`). A socket a process of this account has open, at any depth, makes it
    /// `hot`. Any other socket file within two levels holds it at `review`, a check
    /// ported from another project (NOTICE): the sockets of root's and launchd's processes cannot be read, so "no holder seen"
    /// never proves "no holder". So is what cannot be checked: a folder that cannot be read, or too many folders to read,
    /// or no process list at all. The remover asks again (`OpenFiles`).
    static func socketHold(_ c: Scanner.Candidate, live: LiveSockets?) -> (Tier, String)? {
        if let hold = liveSocket(c.path, live) { return hold }
        // Projects' build and package folders are judged by their own checks; a daemon there is a live socket above.
        guard c.rule.kind == .path else { return nil }
        switch socketFiles(c.path, maxFolders: Scanner.prunedCache(c.rule.id, c.path) ? prunedCacheMaxFolders : 2_000) {
        case .unreadable: return (.review, "could not check it for sockets a running program uses")
        case .tooMany: return (.review, "too many folders in it to check for sockets a running program uses")
        case .found(let sockets):
            let name = { (s: String) in (s as NSString).lastPathComponent }
            if live == nil { return (.review, "holds a socket (\(name(sockets[0]))), and which programs use it could not be read") }
            // The kernel reports at most 103 bytes of a socket's path: a longer one cannot be matched.
            if let long = sockets.first(where: { (Paths.real($0) ?? $0).utf8.count >= socketPathMax }) {
                return (.review, "holds a socket (\(name(long))) whose path is too long to check for a running program")
            }
            return (.review, "holds a socket (\(name(sockets[0]))) a system program may use, out of this app's sight")
        case .none:
            guard live == nil else { return nil }
            return (.review, "could not read which programs are running, so could not check it for sockets they use")
        }
    }

    /// A package cache pruned entry by entry (`Scanner.entryLayouts`) is read past 2,000 folders: held for review as too
    /// many to check, a bun cache of 12,000 packages would lose its pruning. One folder read per entry, as the pruning's
    /// own look reads them.
    static let prunedCacheMaxFolders = 100_000

    /// `sun_path` is 104 bytes with its terminating zero.
    static let socketPathMax = 104

    /// A socket a process has open, in or at `path`. nil when none, or when the process list cannot be read.
    private static func liveSocket(_ path: String, _ live: LiveSockets?) -> (Tier, String)? {
        guard let live, !live.isEmpty else { return nil }
        let folded = ((Processes.onNetworkVolume(path) ? nil : Paths.real(path)) ?? path).lowercased()
        guard let s = live.first(where: { $0.folded == folded || $0.folded.hasPrefix(folded + "/") }) else { return nil }
        return (.hot, "\(s.by) is running and uses a socket in it (\((s.path as NSString).lastPathComponent))")
    }

    enum Sockets: Equatable { case none, found([String]), unreadable, tooMany }

    /// The socket files at `path` or within two levels below it, as `find -maxdepth 2 -type s` reads. Links are not
    /// followed. A folder with more than `maxFolders` folders in it is not read further.
    static func socketFiles(_ path: String, maxFolders: Int = 2_000) -> Sockets {
        var st = stat()
        guard lstat(path, &st) == 0 else { return .none }
        if st.st_mode & S_IFMT == S_IFSOCK { return .found([path]) }
        guard st.st_mode & S_IFMT == S_IFDIR else { return .none }
        guard let top = Dir.read(path) else { return .unreadable }
        var found = top.filter(\.isSocket).map { path + "/" + $0.name }
        let dirs = top.filter { $0.isDir && !$0.isSymlink }
        if dirs.count > maxFolders { return .tooMany }
        for d in dirs {
            guard let inner = Dir.read(path + "/" + d.name) else { return .unreadable }
            found += inner.filter(\.isSocket).map { path + "/" + d.name + "/" + $0.name }
        }
        return found.isEmpty ? .none : .found(found)
    }

    // MARK: Mail attachment copies

    /// Mail writes each attachment it opens into a folder of its own under Mail Downloads. Only a copy nobody touched is
    /// Mail's to make again: a file saved over has a modification time later than its birth, and a file saved beside it
    /// (an export, a Save As, an Office lock file) is born after the folder or moves the folder's modification time.
    /// Either may be the only place an edit lives. Ported from another project (NOTICE): the same
    /// test with the same two seconds of slack; the age is the rule's.
    static func editedMailCopy(_ c: Scanner.Candidate) -> String? {
        guard c.rule.traits.mailCopy, !untouchedMailCopy(c.path) else { return nil }
        return "an attachment copy changed after Mail saved it, or with a file saved beside it: it may hold your only edit"
    }

    /// Whether `path` is one of Mail's folders as Mail left it: a folder, not hidden, unchanged since it was made, whose
    /// entries are files Mail wrote when it made it, each unchanged since, one link, owned by this account.
    public static func untouchedMailCopy(_ path: String) -> Bool {
        let slack: Int64 = 2
        var d = stat()
        guard !(path as NSString).lastPathComponent.hasPrefix("."), lstat(path, &d) == 0, d.st_mode & S_IFMT == S_IFDIR else {
            return false
        }
        let birth = Int64(d.st_birthtimespec.tv_sec)
        guard birth > 0, Int64(d.st_mtimespec.tv_sec) <= birth + slack, let entries = Dir.read(path) else { return false }
        return entries.allSatisfy { e in
            var f = stat()
            guard !e.name.hasPrefix("."), lstat(path + "/" + e.name, &f) == 0, f.st_mode & S_IFMT == S_IFREG, f.st_nlink == 1,
                f.st_uid == getuid()
            else { return false }
            let fileBirth = Int64(f.st_birthtimespec.tv_sec)
            return fileBirth > 0 && Int64(f.st_mtimespec.tv_sec) <= fileBirth + slack && fileBirth <= birth + slack
        }
    }

    private static func held(_ c: Scanner.Candidate, _ why: String) -> Scanner.Candidate { c.held(at: .review, because: why) }

    // MARK: Folders macOS writes into

    /// Folders macOS writes into that a rule may empty file by file but never take whole: without the folder the next
    /// crash report has nowhere to go. The imported `junk.crash-reports` (not edited) names the folder itself; the
    /// report files are taken by `clmfm.crash-reports` (`Rules/clmfm/logs.toml`).
    static func onlyFileByFile(_ path: String, home: String) -> Bool {
        let folded = path.lowercased()
        return onlyFileByFileFolders.contains { (home + "/" + $0).lowercased() == folded }
    }

    /// A folder right inside one of those folders (a `bundle.diag` folder matched by a report glob) is not a report file.
    static func folderInOnlyFileByFile(_ path: String, home: String) -> Bool {
        onlyFileByFile((path as NSString).deletingLastPathComponent, home: home) && Paths.isDir(path)
    }

    private static let onlyFileByFileFolders = ["Library/Logs/DiagnosticReports"]

    // MARK: Folders tagged as caches

    /// A `CACHEDIR.TAG` alone is no proof: people add one by hand to keep their own folder out of
    /// backups. Nor is a `.poo.json`: any script can leave one, and nothing checks what it says. Rules
    /// that match on the tag and nothing else count only where everything is a cache.
    /// Folders other rules recognise by their own evidence (cargo `target`, `.pytest_cache`) never get
    /// here: the first rule that matches a folder names it.
    static func onlyTagged(_ c: Scanner.Candidate, home: String) -> String? {
        guard let mark = c.rule.traits.tagMark, !inCacheFolder(c.path, home: home) else { return nil }
        return "marked as \(mark), but it may be your own files"
    }

    static func holdsTagged(_ name: String, as mark: String = "a cache") -> String {
        "holds \(name), marked as \(mark), but it may be your own files"
    }

    /// Whether a folder inside a build folder has a `CACHEDIR.TAG` that no tool we know wrote. The
    /// walk stops at the build folder, so no rule ever sees this one. What the tag says is no proof
    /// (people copy the file); what the tool keeps beside it is. `entries` are the folder's contents.
    static func taggedByHand(_ path: String, _ entries: [DirEntry]) -> Bool {
        guard entries.contains(where: { isTag($0.name, isDir: $0.isDir) }) else { return false }
        // The tag and nothing else: no data to lose.
        if entries.count == 1 || taggingTools.contains((path as NSString).lastPathComponent) { return false }
        // Vitest tags its own cache inside `node_modules/.vite`.
        if path.hasSuffix("/.vite/vitest") { return false }
        if entries.contains(where: { toolMarkers.contains($0.name) }) { return false }
        // Cargo tags `target/<triple>` too and keeps `.rustc_info.json` only in `target`: there the
        // proof is a profile folder (`debug`, `release`) with cargo's lock or fingerprints in it.
        return !entries.contains { e in
            e.isDir && !e.isSymlink && (Dir.read(path + "/" + e.name) ?? []).contains { cargoProfileMarkers.contains($0.name) }
        }
    }

    static func isTag(_ name: String, isDir: Bool) -> Bool {
        name.utf8.count == 12 && !isDir && name.uppercased() == "CACHEDIR.TAG"
    }

    /// Folders that get a tag from the tool they are named after.
    private static let taggingTools: Set<String> = [
        ".pytest_cache", ".mypy_cache", ".ruff_cache", ".tox", ".nox", ".vitest-cache", ".vitest",
    ]

    /// What tools that tag their folders keep beside the tag: cargo, virtualenv and uv environments,
    /// Meson, SwiftPM (SourceKit-LSP builds into `.build/index-build`).
    private static let toolMarkers: Set<String> = [".rustc_info.json", "pyvenv.cfg", "meson-private", "workspace-state.json"]

    private static let cargoProfileMarkers: Set<String> = [".cargo-lock", ".cargo-build-lock", ".cargo-artifact-lock", ".fingerprint"]

    /// Folders that hold only caches, by Apple's rules and by the XDG convention. The volume ignores
    /// case, so neither does this. Judged on the real path, so `..` or a link out of a cache folder
    /// never counts; a path that cannot be resolved is not in one.
    static func inCacheFolder(_ path: String, home: String) -> Bool {
        guard let real = Paths.real(path) else { return false }
        let folded = real.lowercased()
        let base = Paths.real(home) ?? home
        return [base + "/Library/Caches/", base + "/.cache/"].contains { folded.hasPrefix($0.lowercased()) }
    }

    // MARK: Installed tools inside a cache folder

    /// Some tools install into their cache folder: Coursier puts the JDKs `cs java` installs in `jvm/`
    /// and unpacks archives in `arc/` (`JAVA_HOME` may point into either); PDM's install cache in
    /// `packages/` is what environments link to; Poetry keeps its environments in `virtualenvs/`; Gradle
    /// unpacks the JDKs it builds with in `jdks/`. Whatever rule takes such a folder, one above it or
    /// something inside it (a rule may list the JDKs one by one), it waits for the user. The rest of
    /// the Coursier and PDM caches is offered by `Rules/clmfm/caches.toml`.
    static func holdsInstalledTools(_ path: String, home: String) -> String? {
        let folded = path.lowercased()
        for rel in installedTools {
            let inner = home + "/" + rel
            let f = inner.lowercased()
            if folded.hasPrefix(f + "/") { return "inside ~/\(rel), where tools you installed live" }
            guard f == folded || f.hasPrefix(folded + "/"), Paths.exists(inner) else { continue }
            return "holds ~/\(rel), where tools you installed live"
        }
        return nil
    }

    private static let installedTools = [
        "Library/Caches/Coursier/jvm", "Library/Caches/Coursier/arc", ".cache/coursier/jvm", ".cache/coursier/arc",
        "Library/Caches/pdm/packages", ".cache/pdm/packages",
        // Poetry's environments, when its cache folder is ~/.cache/pypoetry (`~/.cache` takes it whole).
        ".cache/pypoetry/virtualenvs",
        ".gradle/jdks",
    ]

    // MARK: Saved data inside a cache folder

    /// Deno keeps what programs saved beside its downloads: `location_data` is their localStorage, Deno KV and Cache API
    /// storage (`origin_data_folder_path` in Deno's deno_dir.rs), `deno_history.txt` what was typed in its prompt.
    /// Nothing makes those again. The rest of the cache is offered by `Rules/clmfm/caches.toml`.
    static func holdsSavedData(_ path: String, home: String) -> String? {
        for rel in savedData {
            guard let place = place(path, of: home + "/" + rel) else { continue }
            return "\(place) ~/\(rel), which Deno saved and cannot download again"
        }
        return nil
    }

    private static let savedData = ["Library/Caches/deno", ".cache/deno"].flatMap { [$0 + "/location_data", $0 + "/deno_history.txt"] }

    // MARK: Packages that projects link to

    /// A pnpm store is more than downloads when projects run from it. With the global virtual store (pnpm.io/global-virtual-store)
    /// a project's `node_modules` holds only links into `<store>/v<N>/links`, and newer releases keep Python environments
    /// and Cargo crates there that projects link to as well. So every store from v11 on waits for the user, and an older one
    /// when it has `links`. `pnpm store prune` is the safe way to shrink one: it removes only what no project uses.
    static func holdsLinkedPackages(_ path: String, home: String) -> String? {
        for base in pnpmStores {
            let store = home + "/" + base
            // Asked before reading anything: most candidates are nowhere near a pnpm store.
            guard place(path, of: store) != nil else { continue }
            guard let entries = Dir.read(store) else { return "could not read ~/\(base) to check which projects use it" }
            for name in entries.map(\.name).sorted() where name.hasPrefix("v") {
                // A name that is no plain number ("v11-rc") cannot be shown to be old, so it waits as well.
                guard (Int(name.dropFirst()) ?? .max) >= 11 || Paths.exists(store + "/" + name + "/links"),
                    let place = place(path, of: store + "/" + name)
                else { continue }
                return "\(place) ~/\(base)/\(name), and projects may run from it. pnpm store prune removes only what none uses"
            }
        }
        return nil
    }

    private static let pnpmStores = ["Library/pnpm/store", ".local/share/pnpm/store", ".pnpm-store"]

    /// "inside" when `path` is below `inner`, "holds" when it is `inner` or above it and `inner` exists, else nil.
    private static func place(_ path: String, of inner: String) -> String? {
        let p = path.lowercased()
        let i = inner.lowercased()
        if p.hasPrefix(i + "/") { return "inside" }
        guard p == i || i.hasPrefix(p + "/"), Paths.exists(inner) else { return nil }
        return "holds"
    }

    // MARK: What providers find

    /// Two providers can call data of the user's own safe. The database check below is not for the others:
    /// what they offer is a program's old version or a build, and those are often too deep for it to finish.
    static func providerFoundUserData(_ c: Scanner.Candidate) -> String? {
        // The remover keeps these too (browser profile data), so they must not count as "can be freed".
        if c.rule.traits.browserProfileCopy { return "a copy of your browser profile: bookmarks, history and passwords" }
        // A simulator the provider already left to the user, or found booted, needs no look inside.
        guard c.rule.providerTraits.contains(.mayHoldUserData), c.verdict?.tier?.autoCleanable == true,
            !neverUsed(simulator: c.path, neverBooted: c.verdict?.neverBooted == true)
        else {
            return nil
        }
        return "may hold apps, photos or files you put in it: installing its runtime again brings it back"
    }

    /// Whether a simulator was surely never used: its `device.plist` says it never booted (the provider read it), and it has no app
    /// containers (`data/Containers/<kind>/<type>/<app>`). Photos (`data/Media`) and other data need no look:
    /// a device that booted once is held whatever is in it. What cannot be read counts as used.
    private static func neverUsed(simulator path: String, neverBooted: Bool) -> Bool {
        guard neverBooted, Dir.read(path + "/data") != nil else { return false }
        let root = path + "/data/Containers"
        var st = stat()
        if lstat(root, &st) != 0 { return errno == ENOENT }
        // Empty folders down to `<type>` hold nothing; anything else is data.
        var level = [root]
        for depth in 0...2 {
            var next: [String] = []
            for dir in level {
                guard let entries = Dir.read(dir), entries.allSatisfy({ depth < 2 && $0.isDir && !$0.isSymlink }) else { return false }
                next += entries.map { dir + "/" + $0.name }
            }
            level = next
        }
        return true
    }

    /// What a rule found in a temporary or cache folder that is not this account's own, by the item's path: the imported Metal
    /// rule names every account's /private/var/folders. The remover refuses it, so it waits here and the app leaves it off
    /// Clean (`CleanModel.cannotTake`).
    static func inPerUserTemp(_ c: Scanner.Candidate, home: String) -> String? {
        Paths.inPerUserTemp(c.path, home: home) ? perUserTempReason : nil
    }

    public static let perUserTempReason = "in a temporary folder that is not your account's own, so Clean never touches it"

    /// Why something a path rule found in this account's temporary folder waits: it is or holds someone's project, which may
    /// be the only copy (a scratch checkout, a worktree an agent made). The rules there go by age alone, and what Clean
    /// takes is deleted after 7 days. A repository counts at any depth, a project's own file (`Package.swift`,
    /// `package.json`) at the top or up to two folders down. No git is asked: a clean checkout waits too. A look that
    /// could not finish holds as well.
    static func projectInTemp(_ c: Scanner.Candidate, home: String, maxFolders: Int = 20_000, seconds: Double = 5) -> String? {
        guard c.rule.kind == .path, !c.path.hasPrefix(home + "/"), Paths.isOwnTemp(c.path), Paths.isDir(c.path) else { return nil }
        return Dataless.offline {
            let deadline = Date().addingTimeInterval(seconds)
            var pending = [(path: c.path, depth: 0)]
            var next = 0
            while next < pending.count {
                let here = pending[next]
                next += 1
                if next > maxFolders || Date() > deadline { return "too much in it to check for a project" }
                guard let entries = Dir.list(here.path) else { return "could not check it for a project: a folder in it could not be read" }
                if BuildOutput.isBareRepo(entries) || entries.contains(where: { BuildOutput.repositories.contains($0.name.lowercased()) }) {
                    return "holds a project (a repository), which may be the only copy"
                }
                if here.depth <= 2,
                    let file = entries.first(where: { !$0.isDir && ($0.name == "package.json" || Artifacts.manifests.contains($0.name)) })
                {
                    return "holds a project (\(file.name)), which may be the only copy"
                }
                for e in entries where e.isDir && !e.isSymlink { pending.append((here.path + "/" + e.name, here.depth + 1)) }
            }
            return nil
        }
    }

    /// The remover refuses everything outside the home folder, so it must not count as "can be freed".
    static func outsideHome(_ path: String, home: String) -> String? {
        guard !path.hasPrefix(home + "/"), systemFolders.contains(where: path.hasPrefix) else { return nil }
        return "outside your home folder, so Clean never touches it"
    }

    /// Outside the home folder, but a place the remover reaches and a find that proved itself: Apple's installers for an
    /// older macOS (held at `review` by their provider), and versions of an app's framework older than the one in use.
    static func passesOutsideHome(_ c: Scanner.Candidate) -> Bool {
        if c.rule.providerTraits.contains(.provesItself) { return true }
        let dir = (c.path as NSString).deletingLastPathComponent
        return c.verdict?.olderThanInUse == true && c.path.hasPrefix("/Applications/") && Providers.isAppFrameworkVersions(dir)
    }

    private static let systemFolders = ["/Library/", "/System/", "/Applications/", "/opt/", "/usr/"]

    static func reason(_ path: String, home: String) -> String? {
        if isDiskImageOfTheUsers(path, home: home) {
            return "a disk image or package: it may hold your own files, so it is your call"
        }
        guard mayHoldAppData(path) else { return nil }
        switch holdsDatabase(path) {
        case .yes(let name): return "holds a database (\(name)): it may be the app's only copy"
        case .unknown: return "could not check all of it for databases"
        case .no: return nil
        }
    }

    // MARK: Disk images and packages

    /// Owner's decision (docs/v1.md): a disk image or package is never taken without asking. Package
    /// managers keep theirs under `~/Library`; those are downloads, not documents.
    static func isDiskImageOfTheUsers(_ path: String, home: String) -> Bool {
        guard path.hasPrefix(home + "/"), !path.hasPrefix(home + "/Library/"), !path.hasPrefix(home + "/.") else { return false }
        return images.contains((path as NSString).pathExtension.lowercased())
    }

    private static let images: Set<String> = [
        "dmg", "iso", "img", "cdr", "toast", "sparseimage", "sparsebundle", "pkg", "mpkg", "xip", "ipsw",
    ]

    // MARK: Databases in folders that are only named like a cache

    /// `~/Library/Caches` is a cache by Apple's rules. `Application Support/<app>/Cache` is one only if
    /// the app says so. Folder names only a browser engine makes are known caches. The volume ignores
    /// case, so neither does this.
    static func mayHoldAppData(_ path: String) -> Bool {
        let folded = path.lowercased()
        guard folded.contains("/library/application support/") || folded.contains("/library/group containers/") else { return false }
        return !engineCaches.contains((path as NSString).lastPathComponent)
    }

    private static let engineCaches: Set<String> = [
        "Code Cache", "GPUCache", "DawnCache", "DawnGraphiteCache", "DawnWebGPUCache", "GrShaderCache", "GraphiteDawnCache",
        "ShaderCache", "GPUPersistentCache", "CacheStorage", "ScriptCache",
    ]

    enum Found: Equatable { case yes(String), no, unknown }

    /// `storedata` is Core Data's XML and binary store; `ldb` is a LevelDB table (Chromium's IndexedDB
    /// and Local Storage, many Electron apps' own data). Chromium's caches (`Cache`, `Code Cache`,
    /// `GPUCache`, `Service Worker/CacheStorage`) use its disk cache format, never LevelDB.
    private static let databases: Set<String> = [
        "sqlite", "sqlite3", "sqlitedb", "db", "db3", "realm", "mdb", "fmp12", "store", "storedata", "duckdb", "couch", "kdbx",
        "ldb",
    ]

    /// Folders that are a database whatever their files are called.
    private static let databaseFolders: Set<String> = ["indexeddb"]

    static func isDatabase(_ name: String) -> Bool {
        databases.contains((name as NSString).pathExtension.lowercased()) || databaseFolders.contains(name.lowercased())
    }

    /// Looks for a database by name, a few levels down. Fails closed: a folder it cannot read, or too
    /// big to finish, is `unknown`.
    static func holdsDatabase(_ path: String, maxDepth: Int = 6, maxEntries: Int = 50_000) -> Found {
        if isDatabase((path as NSString).lastPathComponent) { return .yes((path as NSString).lastPathComponent) }
        guard Paths.isDir(path) else { return .no }
        var level = [path], seen = 0, depth = 0
        while !level.isEmpty {
            if depth > maxDepth { return .unknown }
            var next: [String] = []
            for dir in level {
                guard let entries = Dir.read(dir) else { return .unknown }
                seen += entries.count
                if let hit = entries.first(where: { isDatabase($0.name) }) { return .yes(hit.name) }
                if seen > maxEntries { return .unknown }
                next += entries.filter { $0.isDir && !$0.isSymlink }.map { dir + "/" + $0.name }
            }
            level = next
            depth += 1
        }
        return .no
    }
}
