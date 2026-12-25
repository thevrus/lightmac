// "Left behind by deleted apps": the orphan finder's results (`orphans()`), grouped by the app they are named
// after and sorted into what may be offered and what stays. Reads only.
import CleanKit
import Darwin
import Foundation

public struct OrphanGroup: Codable, Sendable, Identifiable, Equatable {
    public var id: String { identifier }
    /// The identifier the files are named after, down to the app (`com.spotify.client`).
    public var identifier: String
    public var name: String
    /// The maker's part of the identifier (`com.spotify`), or nil when it names none.
    public var maker: String? { Identifier.vendor(of: identifier) }
    /// What may be moved to the Trash. `preselected` only where the proof is strong.
    public var items: [Leftover]
    /// What stays, each with the reason. Never offered.
    public var kept: [Refusal]
    public var bytes: UInt64 { items.reduce(0) { $0 + $1.bytes } }

    public init(identifier: String, name: String, items: [Leftover], kept: [Refusal]) {
        self.identifier = identifier
        self.name = name
        self.items = items
        self.kept = kept
    }
}

public struct OrphanReport: Codable, Sendable, Equatable {
    public var groups: [OrphanGroup]
    public var notes: [String]
    public var items: [Leftover] { groups.flatMap(\.items) }
    public var bytes: UInt64 { groups.reduce(0) { $0 + $1.bytes } }

    public init(groups: [OrphanGroup] = [], notes: [String] = []) {
        self.groups = groups
        self.notes = notes
    }
}

extension LeftoverUninstaller {
    /// Leftovers of apps that are gone, by app. An item is offered only when nothing says it is in use:
    /// no installed app, system extension or LaunchServices record claims its identifier (`orphans()`), no
    /// running program or background job uses it, no package that still has a program here installed it,
    /// its app is not on a disk that is away, it holds no documents, all of it could be read, and it can
    /// move without a password. Anything else stays, with the reason. Ticked for the user only when the
    /// kind of file is one only an app makes, or it is a background job whose program is gone.
    /// A virtual-machine disk is listed and left unticked.
    public func orphanReport() async -> OrphanReport {
        let claims = installedClaims()
        let installed = claims.profiles
        let finds = await orphanFinds(claimedBy: installed, appsUnread: !claims.unread.isEmpty)
        let locations = Self.locations(env)
        let runningNow = env.runningPaths()
        let running = runningNow.map(Paths.resolved)
        let runningApps = Self.runningApps(runningNow + running)
        // An app that runs from anywhere (a download, a simulator, a build folder) holds what an installed one would.
        let inPlace = installed.map { Paths.resolved($0.path) }
        let holders = runningApps.map(\.path).filter { bundle in
            !Paths.isAtOrInside(bundle, "/System") && !inPlace.contains { Paths.isAtOrInside(Paths.resolved(bundle), $0) }
        }
        .compactMap { Apps.read($0, env) }.map(Profile.init)
        var answers: [String: [String]] = [:]
        var unanswered = Set<String>()
        let book = ReceiptBook(env.pkgutil)
        var jobs: [(plist: String, label: String, program: String)] = []
        for (dir, kind) in locations where kind.isLaunchJob {
            for name in Self.entries(dir) {
                let plist = dir + "/" + name
                guard let job = Job(plist), let program = job.program, Paths.exists(program) else { continue }
                jobs.append((plist, job.label ?? name, Paths.resolved(program)))
            }
        }
        let orphanPaths = finds.map(\.leftover.path)

        var groups: [String: OrphanGroup] = [:]
        for find in finds {
            let leftover = find.leftover
            let kind = find.kind, id = find.id
            let key = Self.appIdentifier(id)
            var group = groups[key.lowercased()] ?? OrphanGroup(identifier: key, name: Self.appName(key), items: [], kept: [])
            let real = Paths.resolved(leftover.path)
            let named = Candidate(find.key)
            let carried = Candidate(id)

            var stays: String?
            if Paths.isSymlink(leftover.path) {
                stays = "a link: LightMac never moves links"
            } else if let hold = Self.staying(find.holds, sizeKnown: leftover.sizeKnown) {
                stays = hold.phrase
            } else if needsAdmin(leftover.path) {
                stays = Self.adminStays
            } else if Self.looksLikeATool(id) {
                stays = "may belong to a command-line tool, which no Applications folder shows"
            } else if running.isEmpty {
                stays = "could not check which programs are running"
            } else if running.contains(where: { Paths.isAtOrInside($0, real) }) {
                stays = "a program inside it is running"
            } else if let app = runningApps.first(where: { ReceiptBook.sameApp($0.id, id) || ReceiptBook.sameApp($0.id, key) }) {
                stays = "an app with this identifier is running (\(app.path))"
            } else if let app = holders.first(where: {
                $0.evidence(for: named) != nil || $0.evidence(for: carried) != nil
                    || $0.identifier?.hasPrefix(id.lowercased() + ".") == true
            }) {
                stays = "a running app has a claim on it (\(app.path))"
            } else if kind.isLaunchJob, let program = Job(leftover.path)?.program, Paths.exists(program) {
                stays = "its program is still on this Mac (\(program))"
            } else if let job = jobs.first(where: { $0.plist != leftover.path && Paths.isAtOrInside($0.program, real) }) {
                stays = "a background job runs a program inside it (\(job.label))"
            } else if let disk = awayDisk(id) {
                stays = "its app may be on a disk that is not connected (\(disk))"
            } else if let package = packageHolding(leftover.path, id: id, key: key, book: book, orphans: orphanPaths) {
                stays = package
            }
            // Last, Spotlight: a bundle with this identifier anywhere it indexes is an app that is not gone.
            var binned = false
            var unknown = false
            var stub = find.stub
            if stays == nil {
                for prefix in Self.prefixes(id) {
                    let asked = prefix.lowercased()
                    if answers[asked] == nil, !unanswered.contains(asked) {
                        if let paths = env.bundleSearch(prefix) { answers[asked] = paths } else { unanswered.insert(asked) }
                    }
                    guard let paths = answers[asked] else {
                        unknown = true
                        continue
                    }
                    // A bundle inside the leftovers themselves is not the app; one that is gone is no app at all.
                    let there = paths.filter { path in Paths.exists(path) && !orphanPaths.contains { Paths.isAtOrInside(path, $0) }
                    }
                    if stub == nil { stub = there.first(where: isPlaceholder) }
                    if let path = there.first(where: { !$0.contains("/.Trash/") && !isPlaceholder($0) }) {
                        stays = "an app with this identifier is still on this Mac (\(path))"
                        break
                    }
                    if there.contains(where: { $0.contains("/.Trash/") }) { binned = true }
                }
            }
            if let stays {
                group.kept.append(Refusal(path: leftover.path, reason: stays))
            } else {
                var item = leftover
                if kind.onlyApps, item.confidence == .likely { item.reason += "; only an app makes this kind of folder" }
                let inBin = binned || inTrash(id)
                // One the finder knew is marked already.
                if stub != nil, find.stub == nil { item.markPlaceholder() }
                if inBin || unknown { item.unsure = true }
                if inBin {
                    item.preselected = false
                    item.reason += "; its app is still in the Trash, so not selected"
                } else if unknown, stub == nil {
                    item.preselected = false
                    item.reason += "; could not ask Spotlight whether its app is somewhere else, so not selected"
                } else if stub == nil, !item.preselected, !find.holds.contains(where: Self.unticksOnly) {
                    item.reason += "; its name is the only proof, so not selected"
                }
                group.items.append(item)
            }
            if let name = stub.flatMap(Self.placeholderName) { group.name = name }
            groups[key.lowercased()] = group
        }

        var notes: [String] = []
        for dir in claims.unread + locations.map(\.dir) where Self.list(dir) == .unreadable { notes.append(accessNote(dir)) }
        let sorted = groups.values.map { g -> OrphanGroup in
            var g = g
            g.items = Self.sorted(g.items)
            g.kept.sort { $0.path < $1.path }
            return g
        }
        .sorted { ($1.bytes, $0.name, $0.identifier) < ($0.bytes, $1.name, $1.identifier) }
        return OrphanReport(groups: sorted, notes: notes)
    }

    /// The hold that keeps an orphan off the list, or nil. What could not be read, or holds documents, stays; so
    /// does everything while an app folder could not be read. A disk or an unfinished check only starts unticked.
    static func staying(_ holds: [Hold], sizeKnown: Bool) -> Hold? {
        if !sizeKnown || holds.contains(.unreadable) { return .unreadable }
        if holds.contains(.documents) { return .documents }
        if holds.contains(.appsUnread) { return .appsUnread }
        return nil
    }

    /// A hold that leaves the item listed and unticked, and already says why.
    static func unticksOnly(_ hold: Hold) -> Bool {
        switch hold {
        case .vmDisk, .tooLarge, .incomplete, .makerOnly: true
        case .documents, .unreadable, .appsUnread: false
        }
    }

    /// The identifier down to the app: the maker and one more part (`com.spotify.client` of
    /// `com.spotify.client.helper`), so an app's helpers are listed with it.
    static func appIdentifier(_ id: String) -> String {
        let parts = id.split(separator: ".")
        let maker = Identifier.vendor(of: id).map { Identifier.componentCount(of: $0) } ?? 2
        return parts.prefix(max(3, maker + 1)).joined(separator: ".")
    }

    /// Words an identifier ends in that say what kind of program it is, not which.
    static let kindWords: Set<String> = [
        "app", "application", "mac", "macos", "osx", "desktop", "client", "helper", "agent", "daemon", "launcher", "updater", "main",
        "ios", "stable", "beta", "production", "id",
    ]

    /// A name for the app, from its identifier: the last part that names it, a part without digits when
    /// there is one (`com.pake.8d2303` is Pake). A guess, shown beside the identifier.
    static func appName(_ id: String) -> String {
        let parts = id.split(separator: ".").dropFirst().map(String.init)
        let naming = parts.filter { !kindWords.contains($0.lowercased()) && $0.contains(where: \.isLetter) }
        let named = naming.last { !$0.contains(where: \.isNumber) } ?? naming.last ?? parts.last ?? id
        return named == named.lowercased() ? named.prefix(1).uppercased() + named.dropFirst() : named
    }

    /// Bundle IDs of the app bundles that running programs sit in, wherever those bundles are.
    static func runningApps(_ running: [String]) -> [(id: String, path: String)] {
        var seen = Set<String>()
        var out: [(id: String, path: String)] = []
        for path in running {
            let parts = path.split(separator: "/")
            for i in parts.indices where parts[i].lowercased().hasSuffix(".app") {
                let bundle = "/" + parts[...i].joined(separator: "/")
                // `Apps.info` also reads a bundle laid out the iOS way: `Info.plist` right inside, or in `Wrapper`.
                guard seen.insert(bundle).inserted, let id = Apps.info(bundle)?.info["CFBundleIdentifier"] as? String, !id.isEmpty
                else { continue }
                out.append((id, bundle))
            }
        }
        return out
    }

    /// Where LaunchServices knows an app for the identifier on a disk that is not there now.
    private func awayDisk(_ id: String) -> String? {
        for prefix in Self.prefixes(id) {
            if let path = env.registered(prefix).first(where: { $0.hasPrefix("/Volumes/") && !Paths.exists($0) }) {
                return path
            }
        }
        return nil
    }

    /// LaunchServices still knows the app, in the Trash.
    private func inTrash(_ id: String) -> Bool {
        Self.prefixes(id).contains { env.registered($0).contains { $0.contains("/.Trash/") && Paths.exists($0) } }
    }

    static func prefixes(_ id: String) -> [String] {
        let parts = id.split(separator: ".")
        guard parts.count >= 2 else { return [] }
        return stride(from: parts.count, through: min(3, parts.count), by: -1).map { parts.prefix($0).joined(separator: ".") }
    }

    /// Why a package holds the item, or nil: a package named for the same app, or one from the same maker
    /// that lists the item, still has a program on this Mac. Receipts that cannot be read hold everything.
    private func packageHolding(_ path: String, id: String, key: String, book: ReceiptBook, orphans: [String]) -> String? {
        guard let ids = book.ids else { return "could not read the package receipts" }
        let item = Paths.fold(listed(path))
        for package in ids where !package.lowercased().hasPrefix("com.apple.") {
            let named = ReceiptBook.sameApp(package, id) || ReceiptBook.sameApp(package, key)
            guard named || ReceiptBook.related(package, to: id) else { continue }
            guard let receipt = book.receipt(package) else { return "could not read package \(package), which may have installed it" }
            let files = book.paths(receipt)
            guard named || files.contains(item) || files.contains(where: { $0.hasPrefix(item + "/") }) else { continue }
            // What it left in the leftovers themselves is not a program in use.
            let program = book.liveProgram(receipt) { listedPath in
                let onDisk = disk(listedPath)
                return orphans.contains { Paths.isAtOrInside(onDisk, $0) } ? nil : onDisk
            }
            if let program { return "package \(package) still has files on this Mac (\(program))" }
        }
        return nil
    }
}
