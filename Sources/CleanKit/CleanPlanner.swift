import Foundation

/// What one-click Clean takes, decided once for `clm clean`, `clm free`, `clm explain` and the app's Clean.
/// From the remover's plan: only an old project's dependency folders (OldProjects), nothing the ignore list
/// hides or holds, and nothing already in the Trash or in a place the remover cannot take. Moves nothing.
/// The caller presents what was left out: the CLI lists ignored items as kept, the app drops them.
public struct CleanPlanner: Sendable {
    public var oldProjects: OldProjects
    public var ignore: IgnoreList
    /// This user's Trash folders. The Trash rule lists what is in them; it is thrown away already.
    public var trashFolders: [String]

    public init(oldProjects: OldProjects = OldProjects(), ignore: IgnoreList, trashFolders: [String] = [Paths.home + "/.Trash"]) {
        self.oldProjects = oldProjects
        self.ignore = ignore
        self.trashFolders = trashFolders
    }

    public struct Result: Sendable {
        public var plan: RemovalPlan
        public var projects: [OldProject]
        public var ignored: [Refusal]
        /// In the Trash already, or where the remover cannot take it: never offered, never counted.
        public var outOfReach: [Item]
        /// The dependency folders of old projects: the only ones one click may take.
        public var oldFolders: Set<String> { Set(projects.flatMap(\.folders)) }
    }

    /// The plan as one-click Clean carries it out. A `picked` dependency folder stays, as OldProjects says.
    public func plan(_ planned: RemovalPlan, picked: Set<String> = []) -> Result {
        // What the user hid is unknown, so anything could be it: nothing goes, each item kept with the reason.
        if let why = ignore.damagedRefusal {
            let kept = planned.items.map { Refusal(path: $0.path, reason: why) }
            return Result(plan: RemovalPlan(items: [], refused: planned.refused), projects: [], ignored: kept, outOfReach: [])
        }
        let (old, projects) = oldProjects.filter(planned, picked: picked)
        // A pick lets an item through that the ignore list only marked: what holds an ignored path stays whole.
        let (allowed, ignored) = ignore.allowed(old.items)
        var items: [Item] = []
        var out: [Item] = []
        for item in allowed {
            if isOutOfReach(item) { out.append(item) } else { items.append(item) }
        }
        return Result(plan: RemovalPlan(items: items, refused: old.refused), projects: projects, ignored: ignored, outOfReach: out)
    }

    /// The one way a clean is planned from a fresh scan, for `clm clean`, `clm free`, `clm explain` and `clm report`:
    /// the ignore list is read once (the scan and the planner judge against the same copy), the remover plans from every
    /// item, and this planner decides what one click takes. `trashFolders` are the remover's own. Moves nothing.
    public static func plan(
        scanning catalog: Catalog, with remover: some ScanningRemover, options: ScanOptions = .init(), maxTier: Tier,
        picked: Set<String> = [], oldProjects: OldProjects = OldProjects(), ignore: IgnoreList? = nil
    ) -> (report: Report, result: Result) {
        var options = options
        let ignore = ignore ?? options.ignore ?? IgnoreList.load()
        options.ignore = ignore
        let (report, planned) = remover.plan(scanning: catalog, options: options, maxTier: maxTier, picked: picked)
        let planner = CleanPlanner(oldProjects: oldProjects, ignore: ignore, trashFolders: remover.trashFolders)
        return (report, planner.plan(planned, picked: picked))
    }

    public func isOutOfReach(_ item: Item) -> Bool { Self.inTrash(item, folders: trashFolders) || Self.cannotTake(item) }

    /// In one of `folders`, or in this user's Trash on another volume (`/Volumes/X/.Trashes/<uid>`).
    public static func inTrash(_ item: Item, folders: [String] = [Paths.home + "/.Trash"]) -> Bool {
        let path = Paths.expand(item.path)
        return Paths.isIn(Set(folders), path) || AskTools.inTrash(path, folders: folders)
    }

    /// Items in a temporary folder that is not this account's own (`Paths.inPerUserTemp`). The remover refuses them as
    /// outside the home folder, so Clean never counts or lists them.
    public static func cannotTake(_ item: Item) -> Bool {
        item.reasons.contains(KeepSafe.perUserTempReason) || Paths.inPerUserTemp(Paths.expand(item.path))
    }
}

/// A remover that scans and plans in one step (`TrashRemover`), and names the Trash folders it moves into.
public protocol ScanningRemover: Sendable {
    func plan(scanning catalog: Catalog, options: ScanOptions, maxTier: Tier, picked: Set<String>) -> (report: Report, plan: RemovalPlan)
    /// The Trash folders an item could land in: what is in them is thrown away already.
    var trashFolders: [String] { get }
}
