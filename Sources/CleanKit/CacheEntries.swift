// Old entries inside a package cache that is in use.
//
// A scan judges a folder by its newest write, so one package installed today keeps a 20 GB cache whole. For the
// caches below, a package entry nobody wrote or unpacked for 14 days, and that no copy outside the cache uses,
// goes on its own and the rest stays. Owner ruling (2026-12-13): bun and npx
// entries 30 days old are `cold`, and only when deleting them frees space.
//
// What this can see is writes and change times (`LastUse`). It cannot see reads: on macOS a read moves a file's
// access time only while that is older than its last write. So only caches with a real sign of use are pruned:
// - bun clones (or hard-links) each package into node_modules. A live copy shares the entry's blocks, and an
//   entry that shares blocks with anything outside it stays (`LastUse.shared`). Deleting it would free nothing.
// - Homebrew's downloads are bottles and installers already installed or superseded; brew fetches them again.
// - npx (`~/.npm/_npx/<hash>`): read in place, so the only sign of use is a write or unpack. The ruling takes an
//   entry after 30 days without one; a running npx, or a process inside the cache, still holds every entry. The
//   folder as a whole stays `review` (the keep rule in `Rules/clmfm/keep.toml`): its entries are pruned under it.
//   An entry holding a package an AI tool's settings start with npx (an MCP server, a hook) is never offered: a
//   server started every day writes nothing there, so its age is its install age (`NpxConfigs`).
// - bun and npx: an entry an AI tool starts with bunx (bun), or that a path in its settings points into, stays too.
//   bunx installs a package's dependencies beside it, so the bun entries a started package depends on stay as well,
//   transitively; a dependency list that cannot be read holds every bun entry (`NpxConfigs.bunHeld`).
// - bun and Homebrew (`judgedByTool`): when an entry that must stay holds the whole cache, its other entries of
//   `DeepClean.smallest` or more are offered however new, as `warm`: what the whole cache would have been. Never by
//   themselves in the one-click tiers, and never while the tool runs or a file in the cache is open.
// Every pruned cache: an entry a login item uses, or that holds a candidate which must be kept, stays.
// - Cargo: a crate in registry/src goes after 30 days unchanged since it was unpacked. Cargo reads crates in place and
//   records no use where we can see it, so a crate unpacked long ago and built today can go; the next build unpacks it
//   again offline from registry/cache. A crate with a file changed after its `.cargo-ok` (edited in place) stays, and so
//   does one with no `.cargo-ok`: Cargo would never notice the edit was gone.
// Not here, until there is a use signal: npm's `_cacache` (its index would point at missing content), pnpm's store
// and Gradle.
//
// bun keeps an index beside its entries: `<name>/<version>@@@1`, a link to `<name>@<version>@@@1` (bun's
// `create_index_link`, best effort, for auto-install). Installs never read it: they look for the entry's own
// `package.json` and download what is missing, and an entry unpacked again at the same path makes the link whole.
// So a link of exactly that shape does not hold its entry. Any other link still does.
//
// An entry goes whole or not at all, and only when it is at least 1 MB: the remover checks every item it moves,
// so thousands of tiny entries would make a clean slow for little gain.
import Darwin
import Dispatch
import Foundation

struct CacheEntryLayout: Sendable {
    var rule: String
    var suffix: String
    /// Children named `@scope` hold entries one level down (npm-style scoped packages).
    var scoped = false
    /// While one of these runs (by its name or the script it runs), or a process names the cache in its
    /// arguments or works inside it, nothing is taken.
    var tools: [String]
    /// A write in the last hour does not make the cache `hot`: one of `tools` running or an open file in it does
    /// (`Scanner.holdWholeCaches`), and its size alone does not leave it unticked (`DeepClean`).
    var judgedByTool = false
    /// The same, for a tool run as another one's subcommand: `npm exec` is npx.
    var subcommands: [String: [String]] = [:]
    /// An entry unused this long is offered at `idle`; nil offers none at `idle`.
    var idleDays: Int? = Scanner.entryUnusedDays
    /// An entry unused this long is offered at `cold`; nil offers none at `cold`.
    var coldDays: Int? = nil
    /// The cache as a whole may be held for review and its entries still go one by one.
    var underReview = false
    /// bun's `<name>/<version>` index of links to its entries.
    var versionIndex = false
    /// Entries sit one level down, in a folder per source: Cargo's `registry/src/<registry>/<crate>-<version>`.
    var nested = false
    /// An entry holding a package an AI tool's settings start with this runner, or that a path in them points into,
    /// stays (`NpxConfigs`).
    var started: NpxConfigs.Runner? = nil
}

extension Scanner {
    static let entryUnusedDays = 14
    /// Smaller entries are left for the cache's own tool to prune.
    static let entryMinBytes: UInt64 = 1 << 20

    static let entryLayouts: [CacheEntryLayout] = [
        CacheEntryLayout(
            rule: "bun.cache", suffix: "/.bun/install/cache", scoped: true, tools: ["bun", "bunx"], judgedByTool: true,
            coldDays: oldEntryDays, versionIndex: true, started: .bunx),
        CacheEntryLayout(rule: "system.homebrew-cache", suffix: "/Library/Caches/Homebrew/downloads", tools: ["brew"], judgedByTool: true),
        CacheEntryLayout(
            rule: "npm.cache", suffix: "/.npm/_npx", tools: ["npx"], subcommands: ["npm": ["exec", "x"]], idleDays: nil,
            coldDays: oldEntryDays, underReview: true, started: .npx),
        // Each crate Cargo unpacked, after 30 days unchanged since unpacking. Cargo unpacks it again from registry/cache,
        // or downloads it, when a build needs it (doc.rust-lang.org/cargo/guide/cargo-home.html); since Rust 1.88 it
        // deletes on its own what it can recreate offline after a month unused, counted from its own last-use record
        // (doc.rust-lang.org/cargo/reference/config.html), which is not a stable format, so unpack time stands in.
        CacheEntryLayout(
            rule: "rust.cargo-registry", suffix: "/.cargo/registry/src", tools: ["cargo", "rustc", "rust-analyzer"],
            idleDays: nil, coldDays: oldEntryDays, nested: true),
    ]

    /// Days after which a bun, npx or Cargo entry is `cold` (owner ruling, 2026-12-13).
    static let oldEntryDays = 30

    /// Rules whose caches go whole only after `entryUnusedDays` without a change. Cargo's registry/cache and index
    /// are never pruned one by one, but a recent sign of use still holds them whole.
    static let readAwareRules = Set(entryLayouts.map(\.rule))

    /// Package caches in use only while their tool is (`CacheEntryLayout.judgedByTool`).
    static let toolJudgedRules = Set(entryLayouts.filter(\.judgedByTool).map(\.rule))

    /// What an app holds is judged before the checks that only look at one-click items (agent worktrees, open projects,
    /// recent reads): with the app quit they could still keep it. Such an item names no app to quit.
    static func dropUnsureHolds(_ items: inout [Item], checkedLater: Set<String>) {
        for i in items.indices where items[i].appHold != nil {
            if checkedLater.contains(items[i].path) || readAwareRules.contains(items[i].rule) { items[i].appHold = nil }
        }
    }

    /// A pruned cache goes whole only when nothing in it was written, unpacked or (as far as access times tell)
    /// touched for `entryUnusedDays`: otherwise it is warm, and its old entries go one by one. A look that could
    /// not finish raises it too. Change times are left out here: copying a cache in place sets them all to now.
    func heldByReads(_ items: inout [Item]) {
        for i in items.indices where Self.readAwareRules.contains(items[i].rule) && items[i].tier <= .idle && items[i].tier != .junk {
            let line = options.now - Int64(Self.entryUnusedDays) * 86400
            let use = UseProbe.read(items[i].path, ctime: false, enough: line)
            if use.unusedSince(line) || (use.complete && use.newest == 0) { continue }
            items[i].tier = .warm
            // The look stops early once it sees a recent change: that change is the reason.
            if use.complete || use.newest >= line {
                items[i].reasons = ["changed \(Self.span(max(0, options.now - use.newest))) ago"]
            } else {
                let why = "could not check all of it for recent changes"
                items[i].projectHold = .unsure(why)
                items[i].reasons = [why]
            }
        }
    }

    /// Why a cache may be in use by a running process, or nil. Matches the process's name, the scripts it runs
    /// (`node …/npm-cli.js`, `ruby …/brew.rb`), a path into the cache in its arguments, or a working folder inside.
    static func toolUsing(_ root: String, _ layout: CacheEntryLayout, _ processes: [ProcessCommand]) -> String? {
        let real = Paths.resolved(root)
        func stem(_ s: String) -> String { ((s as NSString).lastPathComponent as NSString).deletingPathExtension }
        for p in processes {
            // npm sets its process title: a running `npx -y some-mcp` reads `node` with `["npm exec some-mcp", "", "", ""]`.
            // The words of the first argument count as arguments too.
            let words = p.args.first.map { $0.split(separator: " ").map(String.init) } ?? []
            let args = p.args + (words.count > 1 ? words : [])
            // Every argument: brew runs as `ruby -W1 --disable=gems,rubyopt …/brew.rb upgrade`.
            let names = [p.name] + args.map(stem)
            if let t = layout.tools.first(where: { t in names.contains { $0 == t || $0 == t + "-cli" } }) { return "\(t) is running" }
            for (tool, subs) in layout.subcommands where names.contains(where: { $0 == tool || $0 == tool + "-cli" }) {
                if let sub = args.first(where: subs.contains) { return "\(tool) \(sub) is running" }
            }
            let inside = { (s: String) in [root, real].contains { s == $0 || s.hasPrefix($0 + "/") || s.contains($0 + "/") } }
            if inside(p.cwd) || args.contains(where: inside) { return "\(p.name) is using it" }
        }
        return nil
    }

    static func prunedCache(_ rule: String, _ path: String) -> Bool {
        entryLayouts.contains { $0.rule == rule && path.hasSuffix($0.suffix) }
    }

    /// Why a cache may be in use by a file a process holds open or a folder it works in, inside it, or nil. A node
    /// server npx started reads its files from `_npx/<hash>` and may keep one open.
    static func heldOpen(_ root: String, _ open: [(path: String, by: String)]) -> String? {
        let roots = [root, Paths.resolved(root)]
        guard let h = open.first(where: { h in roots.contains { IgnoreList.inside(h.path, $0) } }) else { return nil }
        return "\(h.by) has a file in it open"
    }

    /// Whether an entry may hold a socket a program uses: a socket file in it within two levels (as `KeepSafe` reads a
    /// cache), a live one at any depth, or a folder that could not be read for them. `socketFree` is the first look,
    /// when it was made already.
    static func holdsSocket(_ entry: String, live: [(path: String, by: String)]?, socketFree: Bool? = nil) -> Bool {
        guard socketFree ?? (KeepSafe.socketFiles(entry) == .none), let live else { return true }
        let roots = [entry, Paths.resolved(entry)]
        return live.contains { s in roots.contains { IgnoreList.inside(s.path, $0) } }
    }

    /// Why an entry stays whatever its age says, or nil: a login item runs from or uses something in it (or the login
    /// items cannot be read), a candidate that must be kept sits in it, or (npx, bun) an AI tool's settings start a
    /// package it holds or name a path inside it (or they, or the entry, cannot be read).
    /// `keptAbove` holds each candidate that must be kept and every folder above it (`keptAndAbove`). `configs` is
    /// nil when not read, `.some(nil)` when they could not be; `paths` are their paths into this cache.
    static func entryKept(
        _ entry: String, _ layout: CacheEntryLayout, keptAbove: Set<String>, agents: [(path: String, by: String)]?,
        configs: ConfigStarts??, paths: [String] = []
    ) -> String? {
        if keptAbove.contains(entry) || keptAbove.contains(Paths.resolved(entry)) { return "holds something that must be kept" }
        guard let agents else { return LaunchAgentRefs.unreadable }
        if let a = LaunchAgentRefs.first(in: agents, inside: entry) { return "\(a.by) uses it" }
        guard let runner = layout.started, let configs else { return nil }
        guard let c = configs else { return "an AI tool's settings could not be read" }
        if NpxConfigs.pathInside(entry, paths) { return "an AI tool's settings name a path inside it" }
        switch runner {
        case .npx:
            guard let named = c.npx else { return "an AI tool starts a package with npx that cannot be told apart" }
            guard let held = NpxConfigs.entryPackages(entry) else { return "its packages could not be read" }
            if let n = held.intersection(named).sorted().first { return "an AI tool starts \(n) with npx" }
        case .bunx:
            guard let named = c.bunx else {
                return "an AI tool starts a package with bunx that cannot be told apart, or whose dependencies cannot be read"
            }
            guard let n = NpxConfigs.bunPackage(entry) else {
                return c.bunUnnamed ? "a package an AI tool starts with bunx depends on a git or tarball package" : nil
            }
            if named.contains(n) { return "an AI tool starts \(n) with bunx" }
        }
        return nil
    }

    /// Each path and every folder above it: a folder is in it when it is one of the paths or holds one.
    static func keptAndAbove(_ kept: [String]) -> Set<String> {
        var out = Set<String>()
        for k in kept { IndexedMeasure.addAncestors(k, to: &out) }
        return out
    }

    /// What decides whether a package cache may go as a whole, whatever its age says.
    /// - An entry that must stay (`entryKept`: a login item, an AI tool's bunx or npx server, a candidate to keep) holds the whole
    ///   cache: it stays at `warm` with a hold, and only its other entries go one by one (`oldCacheEntries`).
    /// - A cache judged by its tool (`CacheEntryLayout.judgedByTool`) is `hot` while that tool runs or a file in it is open,
    ///   and when either cannot be read. Only while it was written lately: a cache quiet for longer goes as before.
    func holdWholeCaches(
        _ items: inout [Item], processes: [ProcessCommand]?, open: () -> [(path: String, by: String)]?, kept: [String],
        agents: () -> [(path: String, by: String)]?, configs: (() -> ConfigStarts?)? = nil, guards: EntryGuards = EntryGuards()
    ) {
        for i in items.indices where items[i].tier <= .warm && items[i].projectHold == nil {
            guard let layout = Self.entryLayouts.first(where: { $0.rule == items[i].rule }) else { continue }
            if items[i].tier == .warm, layout.judgedByTool,
                let why = Self.usedNow(items[i].path, layout, processes, open)
            {
                items[i].tier = .hot
                items[i].reasons = [why]
                continue
            }
            guard items[i].path.hasSuffix(layout.suffix) else { continue }
            let cache = guards.of(items[i].path, layout, home: home, kept: kept, agents: agents, configs: configs)
            let why = cache.entries.lazy.compactMap(cache.keeps).first
            guard let why else { continue }
            items[i].tier = .warm
            items[i].projectHold = .unsure("part of it stays: " + why)
            guards.heldWhole.insert(items[i].path)
            items[i].reasons = ["part of it stays: " + why]
        }
    }

    /// Why a cache is in use this moment, or nil. What cannot be read counts as in use.
    static func usedNow(
        _ path: String, _ layout: CacheEntryLayout, _ processes: [ProcessCommand]?, _ open: () -> [(path: String, by: String)]?
    ) -> String? {
        guard let processes, !processes.isEmpty else { return "could not read which programs are running" }
        if let why = toolUsing(path, layout, processes) { return why }
        guard let files = open() else { return "could not read which files are open" }
        return heldOpen(path, files)
    }

    /// The entries of warm and hot package caches (and of a cache held for review whose layout allows it) that nobody
    /// wrote or unpacked for long enough, as items of their own: `idle` after the layout's `idleDays`, `cold` after its
    /// `coldDays`. Each cache item's size drops by what its entries take. No process list, nothing taken.
    /// In a cache judged by its tool that `holdWholeCaches` held for an entry that must stay (`EntryGuards.heldWhole`),
    /// the newer entries of `DeepClean.smallest` or more are items too, at `warm`.
    /// `open` lists the files processes hold open and the folders they work in (`OldProjects.openByProcesses`), read
    /// once when a cache qualifies; nil (could not be read) takes nothing. `sockets` lists the live UNIX sockets.
    /// `memo` holds the reads the last scan saved that still stand, and takes this scan's. `kept` are the candidates
    /// that must be kept (`Scanner.mustKeep`), `agents` what the login items use (`LaunchAgentRefs.read`), `configs` what
    /// AI tools start with npx or bunx (`NpxConfigs.read`); each is read once, when a cache qualifies.
    /// A saved read is taken only when it says keep (`SavedEntry.keeps`): an entry that may be offered is read again
    /// every scan, its shared blocks too, so a clone made where the journal does not look, or an access time moved by a
    /// read, holds it.
    func oldCacheEntries(
        _ items: inout [Item], processes: [ProcessCommand]?, open: () -> [(path: String, by: String)]? = { [] },
        sockets: () -> [(path: String, by: String)]? = Processes.unixSockets, memo: EntryMemo = EntryMemo(), kept: [String] = [],
        agents: () -> [(path: String, by: String)]? = { [] }, configs: (() -> ConfigStarts?)? = nil, guards: EntryGuards = EntryGuards()
    ) -> [Item] {
        guard let processes, !processes.isEmpty else { return [] }
        var out: [Item] = []
        var live: [(path: String, by: String)]?? = nil
        let trace = Trace()
        for i in items.indices {
            guard let layout = Self.entryLayouts.first(where: { $0.rule == items[i].rule && items[i].path.hasSuffix($0.suffix) }),
                items[i].tier == .warm || items[i].tier == .hot || (layout.underReview && items[i].tier == .review),
                let days = [layout.idleDays, layout.coldDays].compactMap({ $0 }).min(),
                Self.usedNow(items[i].path, layout, processes, open) == nil
            else { continue }
            let line = options.now - Int64(days) * 86400
            let coldLine = layout.coldDays.map { options.now - Int64($0) * 86400 }
            let root = Paths.resolved(items[i].path)
            let cache = guards.of(items[i].path, layout, home: home, kept: kept, agents: agents, configs: configs)
            let entries = cache.entries, topLinks = cache.links
            trace.mark("\(items[i].rule): \(entries.count) entries listed, guards read")
            let takesRecent = layout.judgedByTool && items[i].tier == .warm && guards.heldWhole.contains(items[i].path)
            // Being recent is no reason to keep an entry then, so a saved read stands only when it says shared or small.
            let keepLine = takesRecent ? Int64.max : line
            // A saved read that still stands is taken only when it says keep; the rest are read now. A fresh read that
            // finds nothing changed since the saved one keeps its measure.
            var uses = [LastUse](repeating: LastUse(), count: entries.count)
            var reads = [SavedEntry?](repeating: nil, count: entries.count)
            var reused = [Bool](repeating: false, count: entries.count)
            uses.withUnsafeMutableBufferPointer { buf in
                reads.withUnsafeMutableBufferPointer { rbuf in
                    reused.withUnsafeMutableBufferPointer { fbuf in
                        let slots = SendableSlots(buf), rslots = SendableSlots(rbuf), flags = SendableSlots(fbuf)
                        DispatchQueue.concurrentPerform(iterations: entries.count) { k in
                            let saved = memo.reuse(entries[k])
                            if let saved, saved.keeps(since: keepLine) {
                                slots.base[k] = saved.use
                                rslots.base[k] = saved
                                flags.base[k] = true
                                return
                            }
                            let id = SavedEntry.identity(of: entries[k])
                            let use = UseProbe.read(entries[k], ctime: true, links: true)
                            var read = id.map { SavedEntry($0, use) }
                            if let saved, read?.identity == saved.identity, saved.use == use { read?.measure = saved.measure }
                            slots.base[k] = use
                            rslots.base[k] = read
                        }
                    }
                }
            }
            trace.mark("\(items[i].rule): \(reused.filter { $0 }.count) reads reused")
            // A link and what it points at stay together: an entry a link points into stays, and so does the
            // entry that holds a link into another one.
            let reals = entries.map(Paths.resolved)
            func owner(_ target: String) -> Int? { reals.firstIndex { target == $0 || target.hasPrefix($0 + "/") } }
            var held = Set<Int>()
            for link in topLinks { if let o = owner(Paths.resolved(link)) { held.insert(o) } }
            for (k, use) in uses.enumerated() {
                for link in use.links {
                    let target = Paths.resolved(link)
                    guard target != link, target.hasPrefix(root + "/"), owner(target) != k else { continue }
                    held.insert(k)
                    if let o = owner(target) { held.insert(o) }
                }
            }
            let parent = items[i]
            let old = entries.indices.filter {
                !held.contains($0) && uses[$0].unusedSince(keepLine) && !uses[$0].shared && cache.keeps(entries[$0]) == nil
                    && !(layout.nested && Self.editedAfterUnpack(entries[$0]))
            }
            trace.mark("\(items[i].rule): links, \(old.count) may go")
            if !old.isEmpty, live == nil { live = .some(sockets()) }
            let liveNow = live ?? nil
            // What deleting each frees: a block a clone or hard link shares with anything outside is not counted. The
            // cache as a whole may be `hot` for a live socket in it: an entry holding one stays (nil). A saved measure
            // and socket-file look stand with the rest of the entry's read.
            let least = old.map { uses[$0].unusedSince(line) ? Self.entryMinBytes : DeepClean.smallest }
            var sizes = [Measure?](repeating: nil, count: old.count)
            sizes.withUnsafeMutableBufferPointer { buf in
                reads.withUnsafeMutableBufferPointer { rbuf in
                    let slots = SendableSlots(buf), rslots = SendableSlots(rbuf)
                    DispatchQueue.concurrentPerform(iterations: old.count) { j in
                        let k = old[j]
                        // A fresh read, or a reused memo under the size floor (dropped just below); socket files are
                        // looked at again either way.
                        let m = rslots.base[k]?.measure ?? Walker.measure(entries[k])
                        let free = KeepSafe.socketFiles(entries[k]) == .none
                        rslots.base[k]?.measure = m
                        rslots.base[k]?.socketFree = free
                        guard m.bytes >= least[j], m.errors == 0, !Self.holdsSocket(entries[k], live: liveNow, socketFree: free)
                        else { return }
                        slots.base[j] = m
                    }
                }
            }
            trace.mark("\(items[i].rule): measured")
            for (k, e) in entries.enumerated() { memo.record(e, reads[k]) }
            for (j, k) in old.enumerated() {
                guard let m = sizes[j] else { continue }
                let ago = Self.span(max(0, options.now - uses[k].newest))
                let recent = !uses[k].unusedSince(line)
                let e = Item(
                    path: entries[k], rule: parent.rule, name: parent.name + (recent ? ", entry" : ", unused entry"), group: parent.group,
                    bucket: parent.bucket, cost: parent.cost,
                    tier: recent ? .warm : coldLine.map { uses[k].unusedSince($0) } == true ? .cold : .idle,
                    reasons: [
                        recent
                            ? "changed \(ago) ago, and no copy of it is in use; the rest of the cache stays"
                            : "not written or unpacked for \(ago), and no copy of it is in use; the rest of the cache stays"
                    ],
                    rebuild: parent.rebuild, measure: m)
                items[i].measure.bytes -= min(items[i].measure.bytes, e.bytes)
                items[i].measure.files -= min(items[i].measure.files, e.measure.files)
                out.append(e)
            }
        }
        return out
    }

    /// A folder `<name>` of bun's index: nothing in it but links `<version>` to the entry `<name>@<version>` beside it.
    /// An empty folder is not one.
    static func isVersionIndex(_ dir: String) -> Bool {
        // Entries are named `<name>@<version>`: only a name without `@` can be an index folder.
        guard !(dir as NSString).lastPathComponent.contains("@"), Paths.isDir(dir),
            let names = Dir.read(dir)?.map(\.name), !names.isEmpty
        else { return false }
        let real = Paths.resolved(dir)
        return names.allSatisfy { n in
            let link = dir + "/" + n
            guard Paths.isSymlink(link), let to = try? FileManager.default.destinationOfSymbolicLink(atPath: link) else { return false }
            // bun writes the absolute path. One whose entry is gone (dangling) is still an index link.
            let target = to.hasPrefix("/") ? to : dir + "/" + to
            return [dir + "@" + n, real + "@" + n].contains(target) || Paths.resolved(target) == real + "@" + n
        }
    }

    /// `@types` is a scope that holds entries; `@T@522a931ba63b2c65@@@1` (bun's name for a tarball or git package)
    /// is an entry itself.
    static func isScope(_ name: String) -> Bool { name.hasPrefix("@") && !name.dropFirst().contains("@") }

    /// Whether an unpacked crate was changed after Cargo unpacked it: a file written after its `.cargo-ok`, which Cargo
    /// writes last (unpacked files keep the archive's times). No `.cargo-ok`, or a walk that fails, counts as changed.
    static func editedAfterUnpack(_ crate: String) -> Bool {
        var ok = stat()
        guard lstat(crate + "/.cargo-ok", &ok) == 0 else { return true }
        let unpacked = ok.st_mtimespec
        func later(_ t: timespec) -> Bool { t.tv_sec > unpacked.tv_sec || (t.tv_sec == unpacked.tv_sec && t.tv_nsec > unpacked.tv_nsec) }
        let paths = [strdup(crate), nil]
        defer { free(paths[0]) }
        guard let fts = fts_open(paths, FTS_PHYSICAL | FTS_NOCHDIR, nil) else { return true }
        defer { fts_close(fts) }
        while let e = fts_read(fts) {
            switch Int32(e.pointee.fts_info) {
            case FTS_ERR, FTS_DNR, FTS_NS: return true
            case FTS_F, FTS_SL, FTS_DEFAULT:
                if e.pointee.fts_level == 1 && String(cString: e.pointee.fts_path).hasSuffix("/.cargo-ok") { continue }
                if let st = e.pointee.fts_statp, later(st.pointee.st_mtimespec) { return true }
            default: continue
            }
        }
        return false
    }

    /// Whole entries (folders and files, never a hidden name or a download still running), and the symbolic links
    /// beside them, which are never entries. A bun index folder is neither: its links do not hold their entries.
    static func entries(of root: String, _ layout: CacheEntryLayout) -> (entries: [String], links: [String]) {
        var links: [String] = []
        func children(_ dir: String) -> [String] {
            // The entry kinds come with the names: no stat per entry (`Dir.read`).
            let all = (Dir.read(dir) ?? []).filter {
                !$0.name.hasPrefix(".") && !$0.name.hasSuffix(".incomplete") && !$0.name.hasSuffix(".lock")
            }
            links += all.filter(\.isSymlink).map { dir + "/" + $0.name }
            return all.filter { !$0.isSymlink }.map { dir + "/" + $0.name }.filter { !(layout.versionIndex && isVersionIndex($0)) }
        }
        guard Paths.isDir(root) else { return ([], []) }
        let level = children(root)
        if layout.nested { return (level.filter(Paths.isDir).flatMap(children), links) }
        guard layout.scoped else { return (level, links) }
        let out = level.flatMap { p in isScope((p as NSString).lastPathComponent) && Paths.isDir(p) ? children(p) : [p] }
        return (out, links)
    }
}

/// What must stay in each package cache, read once a scan and asked by both looks at it: whether the cache may go whole
/// (`holdWholeCaches`) and which entries may go (`oldCacheEntries`). What could not be read is remembered as unread.
final class EntryGuards {
    struct Cache {
        var layout: CacheEntryLayout
        var entries: [String] = []
        var links: [String] = []
        var keptAbove: Set<String> = []
        var agents: [(path: String, by: String)]? = []
        var configs: ConfigStarts?? = nil
        var paths: [String] = []

        func keeps(_ entry: String) -> String? {
            Scanner.entryKept(entry, layout, keptAbove: keptAbove, agents: agents, configs: configs, paths: paths)
        }
    }

    /// Caches that may not go whole for an entry that must stay (`holdWholeCaches`), by path.
    var heldWhole = Set<String>()
    private var keptAbove: Set<String>?
    private var configs: ConfigStarts?? = nil
    private var caches: [String: Cache] = [:]

    func of(
        _ path: String, _ layout: CacheEntryLayout, home: String, kept: [String], agents: () -> [(path: String, by: String)]?,
        configs given: (() -> ConfigStarts?)?
    ) -> Cache {
        if let known = caches[path] { return known }
        var cache = Cache(layout: layout)
        (cache.entries, cache.links) = Scanner.entries(of: path, layout)
        if !cache.entries.isEmpty {
            let above = keptAbove ?? Scanner.keptAndAbove(kept)
            keptAbove = above
            cache.keptAbove = above
            cache.agents = agents()
            if layout.started != nil { readStarts(&cache, path, home: home, given) }
        }
        caches[path] = cache
        return cache
    }

    private func readStarts(_ cache: inout Cache, _ path: String, home: String, _ given: (() -> ConfigStarts?)?) {
        let rule = cache.layout.rule
        if configs == nil {
            var unreadable: String?
            configs = .some(given.map { $0() } ?? NpxConfigs.read(home: home, unreadable: &unreadable))
            if case .some(nil) = configs {
                // Every npx and bunx entry stays: say which file, so the missing share can be explained.
                Trace().mark("\(rule): AI tool settings unreadable, every started entry held: \(unreadable ?? "a test's configs")")
            }
        }
        cache.configs = configs
        guard case .some(.some(var c)) = configs else { return }
        cache.paths = NpxConfigs.paths(c, into: path)
        // bunx: what the started packages depend on stays with them. A list that cannot be read makes `bunx` nil.
        guard cache.layout.started == .bunx, let named = c.bunx else { return }
        let held = NpxConfigs.bunHeld(named, entries: cache.entries)
        c.bunx = held?.names
        c.bunUnnamed = held?.unnamed ?? false
        if c.bunx == nil { Trace().mark("\(rule): a bunx package's dependencies unreadable, every bun entry held") }
        cache.configs = .some(c)
    }
}

private struct SendableSlots<T>: @unchecked Sendable {
    let base: UnsafeMutableBufferPointer<T>
    init(_ b: UnsafeMutableBufferPointer<T>) { base = b }
}
