import CleanKit
import Darwin
import Foundation

/// Finds installed apps and what each leaves in the Library folders, with a confidence per
/// item, checked against every other installed app. Reads only; removal is stream C's
/// `Remover.plan(uninstall:picked:)`.
public struct LeftoverUninstaller: Uninstaller {
    public var env: UninstallEnvironment
    public init(env: UninstallEnvironment = .live()) { self.env = env }

    // MARK: Installed apps

    public func installedApps() async -> [InstalledApp] {
        let casks = Casks.installed(env)
        var apps = Apps.discover(env).map { r -> InstalledApp in
            var a = r.app
            a.cask = Casks.owner(of: a.path, in: casks, env: env)?.token
            return a
        }
        let sizes = apps.map { env.measure($0.path) }
        for i in apps.indices { apps[i].bytes = sizes[i].bytes }
        return apps
    }

    // MARK: Plan

    public func plan(for app: InstalledApp) async -> UninstallPlan { match(app, measuring: true) }

    /// The plan for `app`. `measuring: false` skips the sizes (all zero, nothing held for being unreadable):
    /// the recheck right before a move asks only what still matches, and must not walk large folders again.
    func match(_ app: InstalledApp, measuring: Bool) -> UninstallPlan {
        let measured = env.measure
        let measure = { (path: String) -> Measure in measuring ? measured(path) : Measure() }
        let records = Apps.discover(env)
        let record =
            records.first { $0.app.path == app.path } ?? Apps.read(app.path, env)
            ?? AppRecord(app: app, names: [app.name], signing: Signing())
        let target = Profile(record)
        let extensions = Apps.systemExtensions(env).map(Profile.init).filter { e in
            e.identifier != target.identifier && e.identifier.map { target.embedded[$0] == nil } ?? true
        }
        let others = records.filter { $0.app.path != app.path }.map(Profile.init) + extensions
        let casks = Casks.installed(env)
        let cask = Casks.owner(of: app.path, in: casks, env: env)
        let locations = Self.locations(env)

        var found: [String: Found] = [:]
        var jobs: [(plist: String, job: Job, ours: Bool)] = []
        var jobSharers: [String: [String]] = [:]
        for (dir, kind) in locations {
            for name in Self.entries(dir) {
                let path = dir + "/" + name
                guard !Paths.isAtOrInside(path, app.path) else { continue }
                // A folder named for the app's maker holds all its apps' folders. It is opened, never offered.
                if kind.holdsVendorFolders, target.vendorFolders.contains(Naming.normalized(name)), Apps.isDir(path) {
                    for (child, f) in vendorChildren(path, kind: kind, target: target, others: others) { found[child] = f }
                    continue
                }
                var forced: Evidence?
                var sharers: [String] = []
                if kind.isLaunchJob, let job = Job(path) {
                    let ours = job.belongs(to: target)
                    jobs.append((path, job, ours))
                    sharers = others.filter { !$0.isCopy(of: target) && $0.path != target.path && job.belongs(to: $0) }.map(\.display)
                    if ours {
                        forced = Evidence(reason: "a background job of the app", confidence: .certain, rank: 800, family: .identifier)
                        if !sharers.isEmpty { jobSharers[path] = sharers }
                    } else if !sharers.isEmpty {
                        continue
                    }
                }
                if kind == .helpers {
                    switch helperSignature(path, target: target, others: others) {
                    case .ours(let evidence): forced = evidence
                    case .theirs: continue
                    case .none: break
                    }
                }
                // A crash report names only the process that crashed: a report file, named exactly for the app.
                var process: String?
                if kind == .crashReports {
                    guard let p = Candidate.crashedProcess(name), !Apps.isDir(path) else { continue }
                    process = p
                }
                let c = Candidate(Self.key(at: path, kind: kind))
                guard var m = Matcher.match(c, target: target, others: others, forced: forced) else { continue }
                if let process {
                    // A guess (`Foo Helper` for Foo, a word of the name) is not enough for a file macOS names this plainly.
                    guard m.confidence <= .likely else { continue }
                    m.reason = "a crash report of \(process), " + m.reason
                }
                if !sharers.isEmpty { m.sharedWith = Array(Set(m.sharedWith + sharers)).sorted() }
                found[path] = Found(match: m, kind: kind, name: name)
            }
        }

        // A Finder alias in an Applications folder that opens this app: it opens nothing once the app is gone.
        for (path, name) in Self.aliases(to: app.path, env) where found[path] == nil {
            let m = Match(confidence: .certain, reason: "a Finder alias that opens the app", sharedWith: [])
            found[path] = Found(match: m, kind: .aliases, name: name)
        }

        // A cask can install several apps that share one zap list and one record in the Caskroom.
        // While another of them is installed, neither is this app's alone.
        let siblings = cask.map { Casks.siblings(of: $0, app: app.path, among: records) } ?? []
        // A different app of the same file name: the cask names a file, so its list and record may be that app's.
        let namesakes = cask == nil ? [] : Casks.namesakes(of: app, among: records, env: env)
        // The cask's zap stanza: Homebrew's own list of what the app leaves behind.
        if let cask {
            let stanza = cask.zap.isEmpty && cask.rmdir.isEmpty ? (Casks.cachedZap(token: cask.token, cache: env.caskCache) ?? cask) : cask
            func add(_ path: String, _ evidence: Evidence) {
                let parent = (path as NSString).deletingLastPathComponent
                let kind = locations.first { $0.dir == parent }?.kind ?? .support
                let name = (path as NSString).lastPathComponent
                guard var m = Matcher.match(Candidate(Self.key(at: path, kind: kind)), target: target, others: others, forced: evidence)
                else { return }
                m.sharedWith = Array(Set(m.sharedWith + (found[path]?.match.sharedWith ?? []))).sorted()
                var f = Found(match: m, kind: kind, name: name)
                if !siblings.isEmpty { f.held.append("the cask's other app \(siblings.joined(separator: ", ")) is still installed") }
                if let other = namesakes.first { f.held.append(Casks.namesake((app.path as NSString).lastPathComponent, at: other)) }
                // Homebrew lists dotfiles, sync folders and config folders too. Outside the
                // Library folders an app keeps its own files in, the user decides.
                if !locations.contains(where: { path.hasPrefix($0.dir + "/") }) { f.held.append("outside the usual Library folders") }
                found[path] = f
            }
            let listed = Evidence(reason: "listed in the cask's zap stanza", confidence: .certain, rank: 900, family: .identifier)
            for pattern in stanza.zap {
                for path in Self.expandZap(pattern, env) where !Paths.isAtOrInside(path, app.path) { add(path, listed) }
            }
            // `rmdir` folders go only when nothing but this app's leftovers is left in them.
            let emptied = Evidence(
                reason: "listed in the cask's zap stanza, holds only this app's files", confidence: .certain, rank: 900, family: .identifier
            )
            for pattern in stanza.rmdir {
                for dir in Self.expandZap(pattern, env) where Apps.isDir(dir) {
                    // A folder that cannot be listed is not an empty one.
                    guard case .entries(let names) = Self.list(dir), names.allSatisfy({ found[dir + "/" + $0] != nil }) else { continue }
                    add(dir, emptied)
                }
            }
        }

        // What the package that installed the app put outside the bundle. Only the receipt ties these to the
        // app, so none is ticked for the user; what must stay is said, never offered.
        let packaged = receiptFindings(app: app, target: target, others: others, found: Set(found.keys))
        var packageKept = packaged.kept
        for (path, package) in packaged.offered where found[path] == nil {
            let parent = (path as NSString).deletingLastPathComponent
            let kind = locations.first { $0.dir == parent }?.kind ?? .support
            let name = (path as NSString).lastPathComponent
            let evidence = Evidence(
                reason: "installed by the app's package (\(package))", confidence: .likely, rank: 850, family: .identifier)
            guard let m = Matcher.match(Candidate(Self.key(at: path, kind: kind)), target: target, others: others, forced: evidence),
                m.sharedWith.isEmpty
            else {
                packageKept.append(Refusal(path: path, reason: "another installed app has a claim on it"))
                continue
            }
            var f = Found(match: m, kind: kind, name: name)
            f.held.append("only the package ties it to the app")
            found[path] = f
        }

        // After every source of rows (names, the cask's zap list, the package receipt): what background jobs run is
        // never a row of its own. A job names a path, not an owner, so a program outside every
        // folder found to be the app's is left alone; one inside such a folder goes with that folder. Any other
        // installed app whose job runs it (alone or with this app) makes that folder shared, so it is not ticked,
        // whichever job comes first. Paths are compared as written and resolved, without case: a looser match only
        // shares more.
        for (plist, job, ours) in jobs {
            let claimers: [String]
            if ours {
                claimers = jobSharers[plist] ?? []
            } else {
                claimers = others.filter { !$0.isCopy(of: target) && $0.path != target.path && job.belongs(to: $0) }.map(\.display)
            }
            guard !claimers.isEmpty else { continue }
            for program in job.programs {
                for (path, f) in found where Self.mayHold(path, program) {
                    found[path]?.match.sharedWith = Array(Set(f.match.sharedWith + claimers)).sorted()
                }
            }
        }

        for (path, f) in found {
            // An app macOS knows outside the Applications folders (another disk, a build folder)
            // is a rival too: an item carrying its identifier is shared.
            let elsewhere = registeredElsewhere(Self.key(at: path, kind: f.kind), target: target, app: app.path)
            if !elsewhere.isEmpty { found[path]?.match.sharedWith = Array(Set(f.match.sharedWith + elsewhere)).sorted() }
            // A container can hold files the user made with the app, whether the item is the
            // container or something a cask lists inside one.
            if let container = Self.container(of: path, env) {
                switch Self.documents(in: container) {
                case .some: found[path]?.held.append("holds documents")
                case .unknown: found[path]?.held.append(Self.unreadable)
                case .none: break
                }
            }
            // A disk the app keeps its data in stays listed and starts unticked. So does a folder
            // the check could not finish. The same rule as orphans.
            if let hold = Self.vmHold(under: path) { found[path]?.held.append(hold.hold.phrase) }
        }

        // Another copy of the same app (a second Applications folder, or one LaunchServices knows
        // on this disk outside a build folder) uses the same files. Only the bundle goes; every leftover waits for the last copy.
        let copies = otherCopies(of: app, target: target, records: records)
        if let copy = copies.first {
            for path in found.keys { found[path]?.held.append("another copy is installed at \(copy)") }
        }

        // An item inside another one goes with it: list the outer one once, and keep it
        // unselected if anything inside is shared or held back.
        for path in found.keys.sorted() {
            guard let f = found[path] else { continue }
            var dir = (path as NSString).deletingLastPathComponent
            while dir.count > 1 {
                if let outer = found[dir] {
                    found[dir]?.match.sharedWith = Array(Set(outer.match.sharedWith + f.match.sharedWith)).sorted()
                    found[dir]?.held = Array(Set(outer.held + f.held)).sorted()
                    found[path] = nil
                    break
                }
                dir = (dir as NSString).deletingLastPathComponent
            }
        }

        let paths = found.keys.sorted()
        let sizes = paths.map(measure)
        // What could not be read could hold anything: never selected, and its size is not known.
        for (path, m) in zip(paths, sizes) where m.errors > 0 && found[path]?.held.contains(Self.unreadable) == false {
            found[path]?.held.append(Self.unreadable)
        }
        // The executor removes only what the user may remove without a password.
        for path in paths where needsAdmin(path) { found[path]?.held.append(Self.needsAdmin) }
        var leftovers = zip(paths, sizes).map { path, m in
            let f = found[path]!
            var l = Leftover(
                path: path, bytes: m.bytes, confidence: f.match.confidence, reason: f.reason, preselected: f.selected,
                sizeKnown: m.errors == 0)
            l.held = !f.clear
            l.disk = Self.diskID(path)
            l.kind = f.kind == .aliases ? .alias : Self.kind(at: path, locations)?.leftoverKind
            return l
        }

        // Homebrew's record of the install (`<prefix>/Caskroom/<token>`): while it is there, Homebrew lists
        // the cask as installed. It goes with the app only when it is clearly this app's alone.
        var brewRecord = cask.flatMap { Casks.record($0, app: app.path, siblings: siblings, namesakes: namesakes, env: env) }
        let recordSize = brewRecord.flatMap { $0.kept == nil ? measure($0.folder) : nil }
        // A folder the Trash step would refuse is not a row: a row can be ticked, and nothing may promise a move
        // that will not happen. Homebrew's folders belong to whoever installed it; anyone else's needs a password.
        if let r = brewRecord, r.kept == nil {
            if !env.ownedByUser(r.folder) {
                brewRecord?.kept = "it needs an admin password, which LightMac does not ask for"
            } else if (recordSize?.errors ?? 0) > 0 {
                brewRecord?.kept = "it " + Self.unreadable
            }
        }
        if let cask, let r = brewRecord, r.kept == nil, let m = recordSize {
            brewRecord?.offered = true
            // The one hold left on a listed folder: ticking it by hand does move it.
            var held: [String] = []
            if let copy = copies.first { held.append("another copy is installed at \(copy)") }
            var reason = "Homebrew's record of this install (cask \(cask.token)): in the Trash, Homebrew stops listing the app"
            if !held.isEmpty {
                reason += "; " + held.joined(separator: "; ") + ", so not selected"
                brewRecord?.kept = held.joined(separator: "; ")
            }
            var row = Leftover(
                path: r.folder, bytes: m.bytes, confidence: .certain, reason: reason, preselected: held.isEmpty,
                sizeKnown: m.errors == 0)
            row.disk = Self.diskID(r.folder)
            leftovers.append(row)
        }
        leftovers = Self.sorted(leftovers)

        var full = app
        if full.cask == nil { full.cask = cask?.token }
        if full.bytes == 0 { full.bytes = measure(app.path).bytes }
        var notes = notes(full, found: found, cask: cask, record: brewRecord)
        if let copy = copies.first {
            notes.append("Another copy of \(app.name) is installed at \(copy): its files stay, so no leftovers are selected.")
        }
        for (dir, _) in locations where Self.list(dir) == .unreadable { notes.append(accessNote(dir)) }
        if !packaged.packages.isEmpty {
            var note = "Installed by a package (\(packaged.packages.joined(separator: ", ")))."
            if !packaged.offered.isEmpty { note += " What it put outside the app is in the list, not selected." }
            if !packageKept.isEmpty { note += " Some of what it installed stays; each is named with the reason." }
            if packaged.more > 0 { note += " \(packaged.more) more of its files stay too." }
            notes.append(note)
        }
        // A row that ended up inside another row, or under a held one, is not also said to stay.
        let rows = Set(leftovers.map(\.path))
        packageKept.removeAll { rows.contains($0.path) }
        return UninstallPlan(app: full, leftovers: leftovers, notes: notes, kept: packageKept)
    }

    /// The app's own folder inside its maker's folder: only a child named exactly for the app
    /// (`Application Support/Google/Chrome` for Google Chrome). Another installed app from the same maker
    /// that could keep a folder of that name holds it back.
    private func vendorChildren(_ dir: String, kind: Kind, target: Profile, others: [Profile]) -> [(String, Found)] {
        let maker = Naming.normalized((dir as NSString).lastPathComponent)
        var out: [(String, Found)] = []
        for child in Self.entries(dir) where !child.hasPrefix(".") {
            let key = Candidate.key(child, kind: kind)
            let c = Candidate(key)
            guard !c.isApple, target.subfolderNames.contains(c.normalized) else { continue }
            let evidence = Evidence(
                reason: "the app's own folder in its maker's folder \((dir as NSString).lastPathComponent)", confidence: .likely,
                rank: 400 + c.normalized.count, family: .name)
            guard var m = Matcher.match(c, target: target, others: others, forced: evidence) else { continue }
            // `Acrobat` is also Acrobat Reader's (`acrobatreader`): a name either way round counts.
            let rivals = others.filter { other in
                !other.isCopy(of: target) && other.path != target.path
                    && (other.vendorFolders.contains(maker) || other.isSibling(of: target))
                    && other.subfolderNames.contains { $0.hasPrefix(c.normalized) || c.normalized.hasPrefix($0) }
            }
            m.sharedWith = Array(Set(m.sharedWith + rivals.map(\.display))).sorted()
            out.append((dir + "/" + child, Found(match: m, kind: kind, name: child)))
        }
        return out
    }

    enum HelperSignature { case ours(Evidence), theirs, none }

    // Rule from App Anatomy (https://github.com/laszlo-farkas/app-anatomy, 10d4e9f) SigningOwnership.swift and
    // RelatedFileScanner.swift (vendor folders, launch job programs, per-host preferences), rebuilt here.
    // BSD-3-Clause, Copyright (c) 2026 Laszlo Farkas. See NOTICE.
    /// A privileged helper's code signature names the code itself: a signing identifier equal to the bundle ID,
    /// or under it, is the app's. The longest such bundle ID among the installed apps wins. A Team ID alone never
    /// claims a helper: it names a maker, and a maker ships many apps.
    func helperSignature(_ path: String, target: Profile, others: [Profile]) -> HelperSignature {
        guard let signed = env.codeIdentifier(path)?.lowercased(), !signed.isEmpty else { return .none }
        func claim(_ p: Profile) -> Int? {
            guard let id = p.identifier, signed == id || signed.hasPrefix(id + ".") else { return nil }
            return id.count
        }
        let ours = claim(target)
        let theirs = others.filter { !$0.isCopy(of: target) && $0.path != target.path }.compactMap(claim).max()
        if let theirs, theirs > (ours ?? 0) { return .theirs }
        guard let ours else { return .none }
        let exact = ours == signed.count
        return .ours(
            Evidence(
                reason: exact ? "its code signature names the app's bundle ID" : "its code signature names a part of the app (\(signed))",
                confidence: exact ? .certain : .likely, rank: 780, family: .identifier))
    }

    /// Where other copies of the app are: same bundle ID in an Applications folder, or known
    /// to LaunchServices anywhere outside the Trash.
    private func otherCopies(of app: InstalledApp, target: Profile, records: [AppRecord]) -> [String] {
        guard let id = target.identifier else { return [] }
        let own = Paths.urlResolved(app.path)
        var paths = records.filter { $0.app.path != app.path && $0.app.bundleID.lowercased() == id }.map(\.app.path)
        // Any copy LaunchServices knows holds the leftovers, on any volume. The exceptions, while not running:
        // a build product below the home folder, and a copy on a read-only volume (the installer disk image
        // still open after the app was copied out, a backup). Neither is an install the files are kept for.
        let home = Paths.resolved(env.home)
        var running: [String]?
        paths += env.registered(app.bundleID).filter { copy in
            guard !copy.contains("/.Trash/"), Paths.exists(copy) else { return false }
            // Unresolvable (a link into a folder we cannot read): unknown, so it holds.
            guard let path = Paths.real(copy) else { return true }
            guard Self.isBuildProduct(path, home: home) || env.readOnlyVolume(copy) else { return true }
            if running == nil { running = env.runningPaths().map(Paths.resolved) }
            // No process list at all (the call failed): assume it may be running, so it holds.
            return Self.mayRun(path, running: running ?? [])
        }
        var seen = Set<String>()
        return paths.filter { !Paths.isAtOrInside(Paths.urlResolved($0), own) && seen.insert(Paths.urlResolved($0)).inserted }.sorted()
    }

    /// Below the home folder, where Xcode and SwiftPM put what they build: `DerivedData`,
    /// `.build`, `Build/Products`, `build/Release` or `build/Debug`. Both paths must be
    /// resolved (`resolved`). Names are compared exactly: anything else is not a build
    /// product, so it counts as a copy and holds the leftovers.
    static func isBuildProduct(_ path: String, home: String) -> Bool {
        guard path.hasPrefix(home + "/") else { return false }
        let parts = path.dropFirst(home.count).split(separator: "/")
        if parts.contains(where: { $0 == "DerivedData" || $0 == ".build" }) { return true }
        // A plain loop: the one-expression form times out the type checker on CI's Xcode.
        for (a, b) in zip(parts, parts.dropFirst()) {
            if a == "Build", b == "Products" { return true }
            if a == "build", b == "Release" || b == "Debug" { return true }
        }
        return false
    }

    private struct Found {
        var match: Match
        var kind: Kind
        var name: String
        /// Why it is not selected although the match is strong, in plain words.
        var held: [String] = []

        /// Nothing keeps it from being ticked: no other app claims it, nothing holds it.
        var clear: Bool { match.sharedWith.isEmpty && held.isEmpty }
        /// Only a certain match starts ticked; a likely one is listed for the user to tick.
        var selected: Bool { match.confidence == .certain && clear }

        var reason: String {
            var why = match.sharedWith.isEmpty ? [] : ["also matches \(match.sharedWith.joined(separator: ", "))"]
            why += held
            return why.isEmpty ? match.reason : match.reason + "; " + why.joined(separator: "; ") + ", so not selected"
        }
    }

    private static let unreadNote = "Could not read"
    /// A note about a folder that is closed to us, not about the app: a screen says that once for all apps.
    public static func isAboutAccess(_ note: String) -> Bool { note.hasPrefix(unreadNote + " ") }

    /// The one note for a folder that is closed to us, `~` for the home folder. `isAboutAccess` knows it.
    func accessNote(_ dir: String) -> String {
        let shown = dir.hasPrefix(env.home + "/") ? "~" + dir.dropFirst(env.home.count) : dir
        return "\(Self.unreadNote) \(shown): grant Full Disk Access to check it."
    }

    private func notes(_ app: InstalledApp, found: [String: Found], cask: CaskInfo?, record: CaskRecord?) -> [String] {
        var notes: [String] = []
        if env.runningPaths().contains(where: { Paths.isAtOrInside($0, app.path) }) { notes.append("Quit \(app.name) first.") }
        var background: [String] = []
        for (path, f) in found.sorted(by: { $0.key < $1.key }) where (f.kind.isLaunchJob || f.kind == .helpers) && f.selected {
            background.append(Job(path)?.label ?? (path as NSString).lastPathComponent)
        }
        background += cask?.launchctl ?? []
        for sub in ["LoginItems", "LaunchAgents", "LaunchDaemons"] {
            let dir = app.path + "/Contents/Library/" + sub
            for n in Self.entries(dir) { background.append("\((n as NSString).deletingPathExtension) (inside the app)") }
        }
        var seen = Set<String>()
        for b in background where seen.insert(b).inserted { notes.append("Stop background item \(b) first.") }
        if let token = cask?.token ?? app.cask { notes += Self.caskNotes(token: token, record: record) }
        return notes
    }

    /// What is said about Homebrew's side of the uninstall. Never a command that deletes: `brew uninstall`
    /// (with `--zap` or `--force`) removes for good, past the Trash and past what was held back here.
    /// `brew list --cask` only reads.
    static func caskNotes(token: String, record: CaskRecord?) -> [String] {
        let check = "`brew list --cask`"
        guard let record else { return ["Installed by Homebrew cask \(token). To see what Homebrew lists as installed: \(check)."] }
        var notes: [String] = []
        let said = "Installed by Homebrew cask \(token). Its Homebrew record (\(record.folder))"
        // The note is written once and shown while the user ticks and unticks: a listed folder is spoken of
        // both ways, so the note is true whichever way its tick ends up.
        if let why = record.kept, record.offered {
            notes.append(
                "\(said) is in the list, not selected at first, because \(why): while it is not selected Homebrew still "
                    + "lists \(token); if you select it, it goes to the Trash with the app. To check: \(check).")
        } else if let why = record.kept {
            notes.append("\(said) stays, because \(why): Homebrew will still list \(token). To check: \(check).")
        } else {
            notes.append(
                "\(said) is in the list, selected at first: if it stays selected it goes to the Trash with the app and "
                    + "Homebrew stops listing \(token), and Undo puts it back unless the Trash was emptied or Homebrew made "
                    + "the folder again; if you deselect it, it stays and Homebrew still lists \(token). To check: \(check).")
        }
        // A link breaks only when what it points into goes. The app always goes; the folder only if it is ticked.
        if !record.appLinks.isEmpty {
            notes.append(
                "Homebrew links into this app stay where they are and will point at nothing once the app is in the Trash: "
                    + record.appLinks.joined(separator: ", ")
                    + ". LightMac never moves links; Undo makes them work again, unless the Trash was emptied.")
        }
        if record.offered, !record.folderLinks.isEmpty {
            notes.append(
                "Homebrew links into its Homebrew folder stay where they are and will point at nothing if that folder goes to "
                    + "the Trash too: " + record.folderLinks.joined(separator: ", ") + ". Deselect the folder to keep them working.")
        }
        return notes
    }

    // MARK: Orphans

    /// Leftovers whose app is gone: named like an app's bundle ID, claimed by no installed app
    /// or active system extension, and unknown to LaunchServices. The matcher run in reverse.
    public func orphans() async -> [Leftover] {
        let claims = installedClaims()
        return await orphanFinds(claimedBy: claims.profiles, appsUnread: !claims.unread.isEmpty).map(\.leftover)
    }

    func installedProfiles() -> [Profile] { installedClaims().profiles }

    /// What installed apps and system extensions claim, and the folders that could not be read for them: while
    /// one is unread the claims are incomplete, and no orphan can be proven to be one.
    func installedClaims() -> (profiles: [Profile], unread: [String]) {
        var unread: [String] = []
        let records = Apps.discover(env, unread: &unread) + Apps.systemExtensions(env, unread: &unread)
        return (records.map(Profile.init), unread)
    }

    /// A name several apps can share: an app group (`group.`), a team's (`ABCDE12345.`), or anything in
    /// Group Containers. It names no single app, so it is never proof that one app is gone.
    static func isSharedName(_ key: String, kind: Kind) -> Bool {
        kind == .groupContainers || key.lowercased().hasPrefix("group.") || Identifier.teamScoped(key) != nil
    }

    func orphans(claimedBy profiles: [Profile]) async -> [Leftover] { await orphanFinds(claimedBy: profiles).map(\.leftover) }

    /// An orphan, what holds it back (decisions branch on `holds`, never on the words in `reason`) and where it sits.
    struct Orphan {
        var leftover: Leftover
        var holds: [Hold]
        var kind: Kind
        /// What it is matched by (`key(at:kind:)`), and the app identifier that carries.
        var key: String
        var id: String
        /// The App Store's placeholder for its app that LaunchServices knows, if any.
        var stub: String?
    }

    /// The orphans, sorted. `appsUnread`: an Applications or system extensions folder could not be read, so
    /// any of them may still be claimed; each is held.
    func orphanFinds(claimedBy profiles: [Profile], appsUnread: Bool = false) async -> [Orphan] {
        var found: [(path: String, kind: Kind, key: String, id: String, confidence: Confidence, reason: String, holds: [Hold])] = []
        // A crash report names a process, not an app: it is never proof that an app is gone.
        for (dir, kind) in Self.locations(env) where kind != .crashReports {
            for name in Self.entries(dir) {
                let path = dir + "/" + name
                let key = Self.key(at: path, kind: kind)
                let c = Candidate(key)
                guard !c.isApple, let id = Self.carriedIdentifier(key), !Self.isSystems(id) else { continue }
                // Owned when an installed app or extension has any claim on the name or the identifier
                // it carries, or its own identifier extends that one (an extension outliving its app).
                // A framework the app ships claims a file named exactly for that framework, and only here.
                let carried = Candidate(id)
                let extended = id.lowercased() + "."
                let frameworkID = id.lowercased()
                // A guess by maker alone (`com.raycast.` for Raycast) does not claim it: the maker's other app
                // is gone. Listed, unticked, with the app it also matches.
                var makers: [String] = []
                guard
                    !profiles.contains(where: { p in
                        if p.identifier?.hasPrefix(extended) == true || p.frameworks.contains(c.key) || p.frameworks.contains(frameworkID) {
                            return true
                        }
                        let claims = [p.evidence(for: c), p.evidence(for: carried)].compactMap { $0 }
                        if claims.isEmpty { return false }
                        if Self.onlyMaker(claims) {
                            makers.append(p.display)
                            return false
                        }
                        return true
                    })
                else { continue }
                guard !isRegistered(id) else { continue }
                var confidence: Confidence = kind.onlyApps ? .likely : .possible
                var reason =
                    Self.isUUIDContainer(name, kind: kind)
                    ? "the container of \(id), which is not installed" : "named after \(id), which is not installed"
                var holds: [Hold] = []
                if kind.isLaunchJob, let job = Job(path) {
                    if job.associated.contains(where: { isRegistered($0) || placeholder(for: $0) != nil }) { continue }
                    if let program = job.program {
                        // A tool's job whose program is still there is the tool's, not an app's leftover.
                        if Paths.exists(program), !program.contains("/PrivilegedHelperTools/") { continue }
                        if !Paths.exists(program) {
                            confidence = .likely
                            reason = "background job whose program is gone (\(program))"
                        }
                    }
                }
                // Only an exact single bundle ID can be strong proof; a shared name is a guess wherever it sits.
                if Self.isSharedName(key, kind: kind) {
                    confidence = .possible
                    reason =
                        kind.isLaunchJob
                        ? reason + "; carries a group or team name, not one app's"
                        : "shared group folder named after \(id), which is not installed"
                }
                // A command-line tool is not in an Applications folder; its files are not an app's leftovers.
                if Self.looksLikeATool(id) {
                    confidence = .possible
                    reason += "; may belong to a command-line tool"
                }
                if let container = Self.container(of: path, env) {
                    switch Self.documents(in: container) {
                    case .some:
                        holds.append(.documents)
                        reason += "; \(Hold.documents.phrase), so not selected"
                    case .unknown:
                        holds.append(.unreadable)
                        reason += "; \(Hold.unreadable.phrase), so not selected"
                    case .none: break
                    }
                }
                // Listed either way. A virtual-machine disk, or a folder too large to finish checking, starts unticked.
                if let hold = Self.vmHold(under: path)?.hold {
                    holds.append(hold)
                    reason += "; " + hold.phrase
                }
                if appsUnread {
                    holds.append(.appsUnread)
                    reason += "; \(Hold.appsUnread.phrase), so not selected"
                }
                // Last, so no reason rewritten above drops it.
                if !makers.isEmpty {
                    holds.append(.makerOnly)
                    let names = Array(Set(makers)).sorted().joined(separator: ", ")
                    reason += "; also matches \(names) \(Hold.makerOnly.phrase), so not selected"
                }
                found.append((path, kind, key, id, confidence, reason, holds))
            }
        }
        let sizes = found.map { env.measure($0.path) }
        var byPath: [String: Orphan] = [:]
        for (f, m) in zip(found, sizes) {
            var reason = f.reason
            var holds = f.holds
            let unread = m.errors > 0
            if unread && !holds.contains(.unreadable) {
                holds.append(.unreadable)
                reason += "; \(Hold.unreadable.phrase), so not selected"
            }
            let admin = needsAdmin(f.path)
            if admin { reason += "; \(Self.needsAdmin), so not selected" }
            var l = Leftover(
                path: f.path, bytes: m.bytes, confidence: f.confidence, reason: reason,
                preselected: f.confidence <= .likely && f.holds.isEmpty && !unread && !admin, sizeKnown: !unread)
            l.kind = f.kind.leftoverKind
            // The App Store's stub is no app, but it is also there while the app downloads again.
            let stub = placeholder(for: f.id)
            if stub != nil { l.markPlaceholder() }
            // Something holds it (documents, another maker's app, a folder that could not be read): it
            // goes only by a tick of its own on the app's screen (`OrphanReport.selection`).
            l.held = !holds.isEmpty || admin
            byPath[f.path] = Orphan(leftover: l, holds: holds, kind: f.kind, key: f.key, id: f.id, stub: stub)
        }
        return Self.sorted(byPath.values.map(\.leftover)).compactMap { byPath[$0.path] }
    }

    /// What holds an orphan back. The words come from here; no decision reads them back.
    enum Hold: Hashable, Sendable {
        /// Its container holds files the user made.
        case documents
        /// It, or its container's documents, could not be read.
        case unreadable
        /// It holds a virtual-machine disk.
        case vmDisk(docker: Bool)
        /// The disk check stopped at its cap.
        case tooLarge
        /// The disk check could not read everything inside.
        case incomplete
        /// An Applications or system extensions folder could not be read, so an installed app may claim it.
        case appsUnread
        /// An installed app matches it by its maker's identifier prefix alone (`LeftoverUninstaller.onlyMaker`).
        case makerOnly

        var phrase: String {
            switch self {
            case .documents: "holds documents"
            case .unreadable: LeftoverUninstaller.unreadable
            case .vmDisk(docker: true): "holds a virtual machine disk that may contain your data; open Docker to remove it"
            case .vmDisk(docker: false): "holds a virtual machine disk that may contain your data"
            case .tooLarge: "too large to check; look before removing"
            case .incomplete: "could not check everything inside; look before removing"
            case .appsUnread: "an app folder could not be read, so an app there may still use it"
            case .makerOnly: "by its maker"
            }
        }
    }

    /// The Library folder a path sits right inside, if it is one the finder looks in.
    static func kind(at path: String, _ locations: [(dir: String, kind: Kind)]) -> Kind? {
        let parent = (path as NSString).deletingLastPathComponent
        return locations.first { $0.dir == parent }?.kind
    }

    /// Every claim is a guess from the maker's identifier prefix (`com.raycast.`), nothing stronger. A shared
    /// team ID is proof: only that team signs into those folders.
    static func onlyMaker(_ claims: [Evidence]) -> Bool {
        claims.allSatisfy { $0.family == .maker && $0.confidence == .possible && $0.reason.hasPrefix(Profile.makerReason) }
    }

    /// Identifiers of macOS's own services and developer tools that are not `com.apple.`.
    static func isSystems(_ id: String) -> Bool {
        let id = id.lowercased()
        return ["com.apple.", "org.cups.", "org.swift.", "org.llvm."].contains(where: id.hasPrefix)
    }

    static func looksLikeATool(_ id: String) -> Bool {
        let id = id.lowercased()
        return toolSuffixes.contains(where: id.hasSuffix) || toolParts.contains(where: id.contains)
            || toolPrefixes.contains(where: id.hasPrefix)
    }

    /// Identifier shapes of command-line tools and their runtimes, lowercased.
    static let toolSuffixes = [".cli", "-cli"]
    static let toolParts = [".cli.", "playwright"]
    static let toolPrefixes = ["org.python.", "org.nodejs.", "org.webkit.", "org.chromium."]

    /// Said of an item whose contents, or whose container's documents, could not be listed.
    public static let unreadable = "could not be read (grant Full Disk Access to check)"

    enum Listing: Equatable { case entries([String]), missing, unreadable }

    /// A folder's entries, telling "not there" from "there but may not be read".
    static func list(_ dir: String) -> Listing {
        if let names = try? FileManager.default.contentsOfDirectory(atPath: dir) {
            return .entries(names.filter { $0 != ".DS_Store" && $0 != ".localized" }.sorted())
        }
        var st = stat()
        if lstat(dir, &st) != 0 { return errno == ENOENT || errno == ENOTDIR ? .missing : .unreadable }
        return (st.st_mode & S_IFMT) == S_IFDIR ? .unreadable : .missing
    }

    /// The sandbox or group container a path is, or is inside.
    static func container(of path: String, _ env: UninstallEnvironment) -> String? {
        for base in [env.home + "/Library/Containers", env.home + "/Library/Group Containers"] where path.hasPrefix(base + "/") {
            guard let first = path.dropFirst(base.count + 1).split(separator: "/").first else { return nil }
            return base + "/" + first
        }
        return nil
    }

    enum Documents { case none, some, unknown }

    /// Whether a container holds files the user made: a non-empty `Documents` or iCloud folder,
    /// under `Data` in a sandbox container, at the top in a group container. A symlinked folder
    /// points outside the container and is not counted. Anything that cannot be read is
    /// `unknown`, never "none".
    static func documents(in container: String) -> Documents {
        guard case .entries = list(container) else { return .unknown }
        var unknown = false
        for sub in ["Data/Documents", "Data/Library/Mobile Documents", "Documents", "Library/Mobile Documents"] {
            var dir = container
            var there = true
            for part in sub.split(separator: "/") {
                dir += "/" + part
                var st = stat()
                if lstat(dir, &st) != 0 {
                    if errno != ENOENT && errno != ENOTDIR { unknown = true }
                    there = false
                    break
                }
                if (st.st_mode & S_IFMT) != S_IFDIR {
                    there = false
                    break
                }
                // A folder on the way that cannot be opened hides what is below it.
                if list(dir) == .unreadable {
                    unknown = true
                    there = false
                    break
                }
            }
            if there, case .entries(let names) = list(dir), !names.isEmpty { return .some }
        }
        return unknown ? .unknown : .none
    }

    /// Why a leftover that holds a virtual-machine disk starts unticked.
    private enum VMDisk {
        case docker, other
    }

    /// A disk, or a check that stopped early. Either way the row starts unticked.
    private enum VMHold {
        case disk(VMDisk)
        case truncated
        case unread

        var hold: Hold {
            switch self {
            case .disk(let disk): .vmDisk(docker: disk == .docker)
            case .truncated: .tooLarge
            case .unread: .incomplete
            }
        }
    }

    /// Disk files, and the bundles that are the disk (`Something.utm`, a Parallels `.pvm`).
    private static let vmSuffixes = [
        ".raw", ".qcow2", ".img", ".vmdk", ".vdi", ".hdd", ".utm", ".pvm", ".sparseimage", ".sparsebundle", ".dmg",
    ]
    /// Bundles are directories: the name is the disk, and the bytes live inside.
    private static let vmBundleSuffixes = [".utm", ".pvm", ".sparsebundle", ".hdd"]
    /// Over this logical size a disk file is data, not a leftover installer. `Docker.raw` counts at any size.
    private static let vmMinBytes: Int64 = 100 * 1024 * 1024
    /// How deep under the leftover a disk may sit. Docker's file is `Data/vms/0/data/Docker.raw`.
    private static let vmMaxDepth = 12
    /// Entries the walk may look at, in every folder, including one reached through `vms`. Past this it stops.
    private static let vmMaxEntries = 20_000

    /// A virtual-machine disk under `root`, or `.truncated` when the entry cap cut the walk short.
    /// Symlinks are not followed. One `getattrlistbulk` pass per folder, stopped mid-folder at the cap;
    /// nothing already queued is opened after that.
    private static func vmHold(under root: String) -> VMHold? {
        var st = stat()
        // Gone is fine; any other failure hides what is there.
        guard lstat(root, &st) == 0 else { return errno == ENOENT ? nil : .unread }
        let kind = st.st_mode & S_IFMT
        if kind == S_IFLNK { return nil }
        if kind == S_IFREG {
            return vmKind(name: (root as NSString).lastPathComponent, isDir: false, length: Int64(st.st_size)).map { .disk($0) }
        }
        guard kind == S_IFDIR else { return nil }

        var seen = 0
        var stack: [(path: String, depth: Int)] = [(root, 0)]
        while let frame = stack.popLast() {
            if seen >= vmMaxEntries { return .truncated }
            if let hold = vmRead(frame.path, depth: frame.depth, seen: &seen, stack: &stack) { return hold }
        }
        return nil
    }

    private static func vmKind(name: String, isDir: Bool, length: Int64) -> VMDisk? {
        let n = name.lowercased()
        if n == "docker.raw", !isDir { return .docker }
        guard let suffix = vmSuffixes.first(where: { n.hasSuffix($0) && n.count > $0.count }) else { return nil }
        if isDir { return vmBundleSuffixes.contains(suffix) ? .other : nil }
        return length > vmMinBytes ? .other : nil
    }

    /// Reads `dir` until it ends, a disk is found, the entry cap is hit, a child sits past the depth
    /// limit, or a read fails. A queued child is not opened here. nil when this folder was read to
    /// the end and held no disk.
    private static func vmRead(_ dir: String, depth: Int, seen: inout Int, stack: inout [(path: String, depth: Int)]) -> VMHold? {
        let fd = open(dir, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if fd < 0 {
            // Gone, or a symlink we refused to follow. Anything else hides what is inside.
            if errno == ENOENT || errno == ELOOP || errno == ENOTDIR { return nil }
            return .unread
        }
        defer { close(fd) }
        var al = attrlist()
        al.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        al.commonattr =
            attrgroup_t(ATTR_CMN_RETURNED_ATTRS) | attrgroup_t(ATTR_CMN_ERROR) | attrgroup_t(ATTR_CMN_NAME)
            | attrgroup_t(ATTR_CMN_OBJTYPE)
        al.dirattr = attrgroup_t(ATTR_DIR_MOUNTSTATUS)
        al.fileattr = attrgroup_t(ATTR_FILE_DATALENGTH)
        let size = 64 * 1024
        let buf = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        defer { buf.deallocate() }
        while true {
            let n = getattrlistbulk(fd, &al, buf, size, 0)
            if n < 0 && errno == EINTR { continue }
            if n < 0 { return .unread }
            if n == 0 { return nil }
            var entry = UnsafeRawPointer(buf)
            for _ in 0..<n {
                let len = Int(entry.loadUnaligned(as: UInt32.self))
                defer { entry += len }
                var q = entry + 4
                let returned = q.loadUnaligned(as: attribute_set_t.self)
                q += MemoryLayout<attribute_set_t>.size
                if returned.commonattr & attrgroup_t(ATTR_CMN_ERROR) != 0 {
                    let err = q.loadUnaligned(as: UInt32.self)
                    q += 4
                    if err != 0 { return .unread }
                }
                let wanted = attrgroup_t(ATTR_CMN_NAME) | attrgroup_t(ATTR_CMN_OBJTYPE)
                // An entry without a name or type cannot be checked.
                guard returned.commonattr & wanted == wanted else { return .unread }
                seen += 1
                if seen > vmMaxEntries { return .truncated }
                let nameRef = q
                q += MemoryLayout<attrreference_t>.size
                let type = q.loadUnaligned(as: fsobj_type_t.self)
                q += MemoryLayout<fsobj_type_t>.size
                var mount = false
                if returned.dirattr & attrgroup_t(ATTR_DIR_MOUNTSTATUS) != 0 {
                    mount = q.loadUnaligned(as: UInt32.self) & UInt32(DIR_MNTSTATUS_MNTPOINT) != 0
                    q += 4
                }
                var length: Int64?
                if returned.fileattr & attrgroup_t(ATTR_FILE_DATALENGTH) != 0 {
                    length = Int64(q.loadUnaligned(as: off_t.self))
                }
                let name = String(
                    cString: (nameRef + Int(nameRef.loadUnaligned(as: Int32.self))).assumingMemoryBound(to: CChar.self))
                let isDir = type == fsobj_type_t(VDIR.rawValue)
                let isLink = type == fsobj_type_t(VLNK.rawValue)
                // Not followed: trashing the link leaves its target alone.
                if isLink { continue }
                if let disk = vmKind(name: name, isDir: isDir, length: length ?? 0) { return .disk(disk) }
                // A regular file whose size did not come back may be a large disk.
                if type == fsobj_type_t(VREG.rawValue), length == nil { return .unread }
                // Another volume mounted here, or a directory past the depth limit: contents we did not read.
                if isDir, mount || depth >= vmMaxDepth { return .unread }
                if isDir { stack.append((dir + "/" + name, depth + 1)) }
            }
        }
    }

    /// Said of an item the executor will refuse: outside the home folder or not the user's.
    public static let needsAdmin = "needs an admin password (not supported yet)"

    /// Outside the home folder, or owned by someone else: removing it needs an admin password.
    func needsAdmin(_ path: String) -> Bool {
        guard path.hasPrefix(env.home + "/") else { return true }
        var st = stat()
        return lstat(path, &st) == 0 && st.st_uid != geteuid()
    }

    static func sorted(_ l: [Leftover]) -> [Leftover] {
        l.sorted { ($0.confidence, $1.bytes, $0.path) < ($1.confidence, $0.bytes, $1.path) }
    }

    /// macOS names an iPhone or iPad app's container with a UUID, which says nothing about whose it is.
    static func isUUIDContainer(_ name: String, kind: Kind) -> Bool { kind == .containers && UUID(uuidString: name) != nil }

    /// What `Candidate.key` makes of the item's name. A container named with a UUID goes by the identifier macOS wrote in
    /// its metadata instead; without one that can be read it keeps its UUID, which matches no app and is never offered.
    static func key(at path: String, kind: Kind) -> String {
        let name = (path as NSString).lastPathComponent
        if isUUIDContainer(name, kind: kind), let id = containerIdentifier(path) { return id }
        return Candidate.key(name, kind: kind)
    }

    /// The bundle ID in a container's metadata, or nil when it is missing, unreadable, a link, or not one app's ID.
    static func containerIdentifier(_ container: String) -> String? {
        let file = container + "/.com.apple.containermanagerd.metadata.plist"
        var st = stat()
        guard Apps.isDir(container),
            lstat(file, &st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_size <= 1_000_000,
            let id = Plist.dictionary(at: file)?["MCMMetadataIdentifier"] as? String, Identifier.isReverseDNS(id)
        else { return nil }
        return id
    }

    /// A stub the App Store keeps while it downloads an app, and can leave after the app is deleted
    /// (`~/Library/Daemon Containers/<id>/Data/Library/Caches/Placeholders…/<id>/Foo.app`). Nothing can open it,
    /// so it is not an installed app.
    func isPlaceholder(_ path: String) -> Bool {
        guard path.contains("/Library/Daemon Containers/") else { return false }
        for home in Set([env.home, Paths.resolved(env.home)]) {
            let base = home + "/Library/Daemon Containers/"
            guard path.hasPrefix(base) else { continue }
            let parts = path.dropFirst(base.count).split(separator: "/")
            return parts.count > 5 && parts[1...3].elementsEqual(["Data", "Library", "Caches"]) && parts[4].hasPrefix("Placeholders")
                && !parts.contains("..")
        }
        return false
    }

    /// The placeholder LaunchServices knows for the identifier or one of its prefixes, or nil.
    func placeholder(for id: String) -> String? {
        Self.prefixes(id).lazy.flatMap { env.registered($0) }.first { isPlaceholder($0) && Paths.exists($0) }
    }

    /// The app's own name from a placeholder, or nil when it has none fit to show.
    static func placeholderName(_ path: String) -> String? {
        guard let info = Apps.info(path)?.info else { return nil }
        for key in ["CFBundleDisplayName", "CFBundleName"] {
            let name = (info[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if (1...60).contains(name.count), !name.contains(where: \.isNewline) { return name }
        }
        return nil
    }

    /// The app identifier a name carries: itself, after `group.`, or after a team ID.
    static func carriedIdentifier(_ key: String) -> String? {
        if key.hasPrefix("group.") { return carriedIdentifier(String(key.dropFirst(6))) }
        if let t = Identifier.teamScoped(key), Identifier.isReverseDNS(t.rest) { return t.rest }
        return Identifier.isReverseDNS(key) ? key : nil
    }

    /// Identifiers the name carries (itself and its prefixes of three parts or more) that
    /// LaunchServices knows an app for outside `app`. The target's own identifier and the
    /// parts it ships are not rivals.
    private func registeredElsewhere(_ key: String, target: Profile, app: String) -> [String] {
        guard let id = Self.carriedIdentifier(key) else { return [] }
        let parts = id.split(separator: ".")
        guard parts.count >= 3 else { return [] }
        return (3...parts.count).compactMap { n in
            let prefix = parts.prefix(n).joined(separator: ".")
            guard prefix.lowercased() != target.identifier, target.embedded[prefix.lowercased()] == nil else { return nil }
            let paths = env.registered(prefix).filter {
                !$0.contains("/.Trash/") && !Paths.isAtOrInside($0, app) && Paths.exists($0)
            }
            return paths.isEmpty ? nil : prefix
        }
    }

    /// LaunchServices knows an app for the identifier or one of its prefixes (three parts or
    /// more), outside the Trash and the App Store's placeholders. A copy on a read-only volume (the installer disk
    /// image left open) counts only while it may be running: run from the image, the files are its own.
    private func isRegistered(_ id: String) -> Bool {
        var running: [String]?
        for prefix in Self.prefixes(id) {
            for copy in env.registered(prefix) where !copy.contains("/.Trash/") && !isPlaceholder(copy) && Paths.exists(copy) {
                guard env.readOnlyVolume(copy), let path = Paths.real(copy) else { return true }
                if running == nil { running = env.runningPaths().map(Paths.resolved) }
                if Self.mayRun(path, running: running ?? []) { return true }
            }
        }
        return false
    }

    /// Whether the app at `path` may be running: something runs from inside it, or the process list could not
    /// be read (empty), so nobody can say it does not.
    static func mayRun(_ path: String, running: [String]) -> Bool {
        running.isEmpty || running.contains { Paths.isAtOrInside($0, path) }
    }

    // MARK: Recheck before the move

    // Each leftover is checked again right before it goes (NOTICE has the credit for the idea).
    /// Which of the picked leftovers may no longer go, each with the reason. Run right before the move: matches the
    /// app again against every app installed now, and reads each item from the disk. A leftover stays when it is
    /// gone, is a symbolic link, is another item than the one listed (other device or inode), no longer matches
    /// the app, matches it more weakly, or was selected and now would not be (another app claims it, it is held).
    public func recheck(_ plan: UninstallPlan, picked: Set<String>) async -> [Refusal] {
        let chosen = plan.leftovers.filter { picked.contains($0.path) }
        guard !chosen.isEmpty else { return [] }
        let now = match(plan.app, measuring: false).leftovers
        let byPath = Dictionary(now.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        return chosen.compactMap { was in
            Self.recheckRefusal(was, now: byPath[was.path], app: plan.app.name).map { Refusal(path: was.path, reason: $0) }
        }
    }

    static func recheckRefusal(_ was: Leftover, now: Leftover?, app: String) -> String? {
        var st = stat()
        guard lstat(was.path, &st) == 0 else { return "no longer there" }
        guard let disk = was.disk else { return "it could not be identified when it was listed" }
        let same = disk == DiskID(dev: Int64(st.st_dev), ino: UInt64(st.st_ino))
        if st.st_mode & S_IFMT == S_IFLNK {
            return same ? "it is a symbolic link, and a link is never moved" : "it is a symbolic link now"
        }
        // A file saved in one step (a plist, cookies) gets a new inode every time: the name matching again proves it.
        // A folder is never replaced that way, so a new one is another item.
        if !same && st.st_mode & S_IFMT == S_IFDIR { return "a different folder is there now than the one listed" }
        guard let now else { return "it no longer matches \(app)" }
        if now.confidence > was.confidence { return "it now matches \(app) less surely: \(now.reason)" }
        // Ticked by default or by the user while nothing held it, and now something does.
        if (was.preselected || was.held == false) && (now.held == true || was.preselected && !now.preselected) {
            return "changed since it was listed: \(now.reason)"
        }
        return nil
    }

    static func diskID(_ path: String) -> DiskID? {
        var st = stat()
        guard lstat(path, &st) == 0 else { return nil }
        return DiskID(dev: Int64(st.st_dev), ino: UInt64(st.st_ino))
    }

    // MARK: Where to look

    static func locations(_ env: UninstallEnvironment) -> [(dir: String, kind: Kind)] {
        let home = env.home + "/Library/"
        let sys = env.system("/Library/")
        return [
            (home + "Application Support", .support), (home + "Caches", .caches), (home + "Preferences", .preferences),
            (home + "Preferences/ByHost", .byHost),
            (home + "Containers", .containers), (home + "Group Containers", .groupContainers),
            (home + "Saved Application State", .savedState), (home + "Logs", .logs),
            (home + "Logs/DiagnosticReports", .crashReports), (home + "HTTPStorages", .httpStorages),
            (home + "WebKit", .webKit), (home + "Cookies", .cookies), (home + "LaunchAgents", .launchAgents),
            (home + "Application Scripts", .applicationScripts),
            (sys + "Application Support", .support), (sys + "Caches", .caches), (sys + "Preferences", .preferences),
            (sys + "LaunchAgents", .launchAgents), (sys + "LaunchDaemons", .launchDaemons),
            (sys + "PrivilegedHelperTools", .helpers),
        ]
    }

    /// Finder alias files at the top of the Applications folders whose target is `app`. Symbolic links are
    /// not aliases (the executor refuses links). Resolving never mounts a disk or shows a dialog.
    static func aliases(to app: String, _ env: UninstallEnvironment) -> [(path: String, name: String)] {
        let target = URL(fileURLWithPath: app).standardizedFileURL.resolvingSymlinksInPath().path
        var out: [(String, String)] = []
        for dir in [env.system("/Applications"), env.home + "/Applications"] {
            for name in entries(dir) {
                let url = URL(fileURLWithPath: dir + "/" + name)
                guard let v = try? url.resourceValues(forKeys: [.isAliasFileKey, .isSymbolicLinkKey]), v.isAliasFile == true,
                    v.isSymbolicLink != true,
                    let resolved = try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting])
                else { continue }
                if resolved.standardizedFileURL.resolvingSymlinksInPath().path == target { out.append((url.path, name)) }
            }
        }
        return out
    }

    static func entries(_ dir: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0 != ".DS_Store" && $0 != ".localized" }.sorted()
    }

    /// Whether `program` may sit inside `folder`: as written or resolved, case ignored. Used only to share more.
    static func mayHold(_ folder: String, _ program: String) -> Bool {
        let f = folder.lowercased(), resolvedF = (folder as NSString).resolvingSymlinksInPath.lowercased()
        let p = (program as NSString).standardizingPath.lowercased()
        let resolvedP = (program as NSString).resolvingSymlinksInPath.lowercased()
        return [p, resolvedP].contains { q in [f, resolvedF].contains { q == $0 || q.hasPrefix($0 + "/") } }
    }

    /// Synced folders and keychains: live user data, never a leftover, whatever a cask lists.
    /// Trashing a File Provider root can delete the files in the cloud too.
    /// Each is also on `SafetyPage.neverHome`, which the remover refuses; a test keeps it so.
    static let userData = ["Library/CloudStorage", "Library/Mobile Documents", "Library/Keychains"]

    /// Folders right in the home folder a zap pattern never names: the top-level places of the one never list
    /// (`SafetyPage.neverHome`) without the key stores a zap may never reach anyway, and the folders that only hold
    /// other things.
    static let zapHomeKept: Set<String> = Set(SafetyPage.neverHome.map(\.place).filter { !$0.contains("/") })
        .subtracting([".password-store", ".aws", ".kube"])
        .union(["Library", "Downloads", "Applications", ".config", ".local", ".cache"])

    /// At or inside one of the `userData` folders, also when reached through a symlink (`~/Dropbox`).
    static func isUserData(_ path: String, _ env: UninstallEnvironment) -> Bool {
        return userData.contains { sub in
            let dir = env.home + "/" + sub
            return Paths.isAtOrInside(path, dir) || Paths.isAtOrInside(Paths.urlResolved(path), Paths.urlResolved(dir))
        }
    }

    /// Zap paths that exist, expanded. Only below the home folder, `/Library` or
    /// `/Users/Shared`, never one of the shared folders themselves.
    static func expandZap(_ pattern: String, _ env: UninstallEnvironment) -> [String] {
        let p = env.expand(pattern)
        guard p.hasPrefix("/"), !p.split(separator: "/").contains(".."), !p.contains("**") else { return [] }
        let paths = Paths.globNoFollow(p)
        let shared = Set(locations(env).map(\.dir) + [env.home + "/Library", env.system("/Library")])
        return paths.filter { path in
            guard !shared.contains(path), !isUserData(path, env) else { return false }
            if path.hasPrefix(env.home + "/") {
                let rel = path.dropFirst(env.home.count + 1).split(separator: "/")
                if rel.count == 1 && zapHomeKept.contains(String(rel[0])) { return false }
                return rel.first != "Library" || rel.count >= 3 || (rel.count == 2 && !shared.contains(path))
            }
            for base in [env.system("/Library"), env.system("/Users/Shared")] where path.hasPrefix(base + "/") {
                return path.dropFirst(base.count + 1).split(separator: "/").count >= (base.hasSuffix("Library") ? 2 : 1)
            }
            return false
        }
    }
}

/// A launchd job definition: what it runs and which app it says it belongs to.
struct Job {
    var label: String?
    var program: String?
    /// Every absolute path the job runs: `Program`, `ProgramArguments[0]` and `BundleProgram`.
    var programs: [String]
    var associated: [String]
    /// Requirement strings from `SMAuthorizedClients`: the apps a privileged helper serves.
    var authorizedClients: [String]

    init?(_ path: String) {
        guard let d = LaunchJobs.read(path)
        else { return nil }
        label = d["Label"] as? String
        program = LaunchJobs.program(d, allStrings: true)
        if program?.hasPrefix("/") != true { program = nil }
        var programs: [String] = []
        for p in [d["Program"] as? String, (d["ProgramArguments"] as? [Any])?.first as? String, d["BundleProgram"] as? String] {
            if let p, p.hasPrefix("/"), !programs.contains(p) { programs.append(p) }
        }
        self.programs = programs
        authorizedClients = (d["SMAuthorizedClients"] as? [String]) ?? (d["SMAuthorizedClients"] as? String).map { [$0] } ?? []
        associated = (d["AssociatedBundleIdentifiers"] as? [String]) ?? (d["AssociatedBundleIdentifiers"] as? String).map { [$0] } ?? []
    }

    /// Runs a program inside the app, carries the label of a job the app ships in its bundle, or names the app as its owner.
    func belongs(to p: Profile) -> Bool {
        if let program, Paths.isAtOrInside(program, p.path) { return true }
        if let label, p.jobLabels.contains(label.lowercased()) { return true }
        guard let id = p.identifier else { return false }
        return associated.contains { $0.lowercased() == id } || authorizedClients.contains { Self.identifiers(in: $0).contains(id) }
    }

    /// The identifiers a code requirement names: `identifier "com.foo.app" and anchor apple generic`.
    static func identifiers(in requirement: String) -> [String] {
        var out: [String] = []
        var rest = Substring(requirement)
        while let r = rest.range(of: "identifier") {
            rest = rest[r.upperBound...]
            // A word that only ends in "identifier" (`subject.identifier`) is not the keyword.
            let before = requirement[..<r.lowerBound].last
            guard before == nil || before == " " || before == "(" || before == "\t" else { continue }
            let value = rest.drop { $0 == " " || $0 == "\t" }
            guard !value.hasPrefix("=") else { continue }
            let quoted = value.hasPrefix("\"")
            let body = quoted ? value.dropFirst() : value
            let id = body.prefix { quoted ? $0 != "\"" : !($0 == " " || $0 == ")" || $0 == "\t") }
            if !id.isEmpty { out.append(id.lowercased()) }
        }
        return out
    }
}

extension Paths {
    static func globNoFollow(_ pattern: String) -> [String] {
        guard pattern.contains(where: { "*?[{".contains($0) }) else { return exists(pattern) ? [pattern] : [] }
        var g = glob_t()
        defer { globfree(&g) }
        guard glob(pattern, GLOB_BRACE | GLOB_NOSORT, nil, &g) == 0 else { return [] }
        return (0..<Int(g.gl_pathc)).compactMap { g.gl_pathv[$0].map { String(cString: $0) } }.sorted()
    }
}

extension Leftover {
    /// Its app has only an App Store placeholder: listed, and taken only by a pick of its own.
    mutating func markPlaceholder() {
        unsure = true
        preselected = false
        reason += "; the App Store still keeps a placeholder for its app, so not selected"
    }
}
