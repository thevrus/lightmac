import CleanKit
import Foundation
import Observation

/// Analyze > System Data: the parts macOS lumps into System Data, measured on this Mac, sorted into what the user can
/// free (each with the screen that already handles it) and what macOS manages. Read-only: it deletes nothing; its only
/// buttons open another screen or System Settings.
@MainActor @Observable
final class SystemDataModel {
    enum Phase: Equatable { case idle, measuring, done }

    struct Row: Identifiable, Equatable {
        var id: SpaceKind
        var title: String
        /// Rounded: "50 GB", "22 GB+", "—".
        var size: String
        /// Why a size ends in "+" or is "—". Nil for a plain size.
        var sizeHelp: String?
        var what: String
        var growsBack: String
        /// The step in words, for groups no screen here handles. Nil when there is an action.
        var advice: String?
        /// The screen that handles it. Never set for your data or for anything no screen here handles.
        var action: Action?
        var entries: [Line]
        /// Bytes read, for sorting and totals.
        var bytes: UInt64
        var blocked: Bool
    }

    struct Line: Identifiable, Equatable {
        var id: String
        var name: String
        var size: String
        var note: String?
        /// What stands before it: the app that owns it, a symbol for what it is, or Finder's picture.
        var picture = EntryPicture.symbol("folder")
    }

    /// A screen that already handles a group. This screen only opens it.
    enum Action: Equatable, CaseIterable {
        case clean, uninstall, aiTools, developer, oldVersions

        /// The short word on a row.
        var verb: String {
            switch self {
            case .clean: "Clean"
            case .uninstall: "Remove Apps"
            case .aiTools, .developer: "Review"
            case .oldVersions: "Clean up"
            }
        }

        /// The words on the one button on top.
        var title: String {
            switch self {
            case .clean: "Open Clean"
            case .uninstall: "Open Apps"
            case .aiTools: "Review AI models"
            case .developer: "Open Developer"
            case .oldVersions: "Remove old versions"
            }
        }

        /// Where it goes, for the button's help.
        var help: String {
            switch self {
            case .clean: "Opens Clean, which moves the safe ones to the Trash with Undo."
            case .uninstall: "Opens Uninstall: removing an app removes its files too."
            case .aiTools: "Opens AI Tools, where you choose which models to remove."
            case .developer: "Opens Developer, where Docker can remove what it no longer uses."
            case .oldVersions: "Opens Updates, where Homebrew removes its old versions."
            }
        }
    }

    /// The one thing on top: a verdict and, when there is one, its action.
    struct Hero: Equatable {
        enum Act: Equatable { case fullDiskAccess, open(Action) }
        var title: String
        var line: String
        var act: Act?

        var buttonTitle: String? {
            switch act {
            case .fullDiskAccess?: "Give Full Disk Access"
            case .open(let a)?: a.title
            case nil: nil
            }
        }
    }

    /// The disk in one bar: used (purgeable left out), purgeable, free.
    struct Capacity: Equatable {
        var used: UInt64
        var purgeable: UInt64
        var free: UInt64
        var total: UInt64
    }

    private(set) var phase = Phase.idle
    /// Groups shown open when the screen appears. Empty but for a demo that shows what is in them.
    var opened: Set<SpaceKind> = []
    private(set) var volume: VolumeSpace?
    private(set) var groups: [SpaceGroup] = []
    private(set) var report: SpaceReport?

    @ObservationIgnored var scanItems: @MainActor () -> [Item] = { [] }
    /// Opens the screen for an action. The app decides how.
    @ObservationIgnored var onOpen: @MainActor (Action) -> Void = { _ in }
    /// Whether that screen is offered now (AI Tools and Developer can be hidden in Settings).
    @ObservationIgnored var canOpen: @MainActor (Action) -> Bool = { _ in true }
    /// Opens System Settings > Privacy & Security > Full Disk Access. Grants nothing by itself.
    @ObservationIgnored var onOpenAccessSettings: @MainActor () -> Void = {}

    private let services: Services
    init(services: Services) { self.services = services }

    func load() async {
        guard phase != .measuring else { return }
        phase = .measuring
        groups = []
        report = nil
        let items = scanItems().map { (path: $0.path, bytes: $0.bytes) }
        let r = await services.space(items) { [weak self] p in
            Task { @MainActor in self?.arrived(p) }
        }
        finish(r)
    }

    func adopt(_ r: SpaceReport) {
        guard phase != .measuring else { return }
        finish(r)
    }

    private func finish(_ r: SpaceReport) {
        report = r
        volume = r.volume
        groups = r.groups
        phase = .done
    }

    private func arrived(_ p: SpaceProgress) {
        guard phase == .measuring else { return }
        switch p {
        case .volume(let v): volume = v
        case .group(let g):
            guard !groups.contains(where: { $0.kind == g.kind }) else { return }
            groups.append(g)
            groups.sort { ($0.size.known ?? 0) > ($1.size.known ?? 0) }
        case .systemDataDone: break
        }
    }

    func open(_ action: Action) { onOpen(action) }
    func openAccessSettings() { onOpenAccessSettings() }

    /// The hero's button.
    func act() {
        switch hero.act {
        case .fullDiskAccess?: openAccessSettings()
        case .open(let a)?: open(a)
        case nil: break
        }
    }

    // MARK: Words

    /// Every group that has something to show, biggest first. "None" and absent ones are left out.
    var rows: [Row] { groups.filter(Self.isShown).map(row).sorted { $0.bytes > $1.bytes } }
    /// System Data the user can free, each with the screen that handles it.
    var freeRows: [Row] { systemRows.filter { $0.action != nil } }
    /// System Data macOS clears itself, or that is the user's own (mail, messages): no action here.
    var managedRows: [Row] { systemRows.filter { $0.action == nil } }
    /// The rest of the disk, shown so the parts add up to the space used. Not System Data.
    var restRows: [Row] { rows.filter { !$0.id.isSystemData } }
    private var systemRows: [Row] { rows.filter(\.id.isSystemData) }

    var freeTotal: UInt64 { freeRows.reduce(0) { $0 + $1.bytes } }

    /// The one biggest thing a person can free here, by its own name ("Simulator runtimes"), and the group it is in.
    /// Status's Storage tile names it. Folded lines ("12 more", "Other developer files") and file names are left out;
    /// a group with no named line is its own pick.
    var biggestFree: (name: String, bytes: UInt64, kind: SpaceKind)? {
        let rows = freeRows
        let kinds = Set(rows.map(\.id))
        let named = groups.filter { kinds.contains($0.kind) }.flatMap { g in
            g.entries.compactMap { e -> (name: String, bytes: UInt64, kind: SpaceKind)? in
                guard let bytes = e.size.known, bytes > 0, Self.isNamed(e) else { return nil }
                return (e.name, bytes, g.kind)
            }
        }
        let unnamed = rows.filter { row in row.bytes > 0 && !named.contains { $0.kind == row.id } }
        let whole = unnamed.map { (name: $0.title, bytes: $0.bytes, kind: $0.id) }
        return (named + whole).max { $0.bytes < $1.bytes }
    }

    /// A line a person would call by name: not a fold, a volume, a snapshot, the shared line or a file name.
    nonisolated static func isNamed(_ e: SpaceEntry) -> Bool {
        !e.path.contains("/…") && !e.path.hasPrefix("volume:") && !e.path.hasPrefix("snapshot:")
            && e.name != SystemDataBreakdown.sharedRow && (e.name.contains(" ") || !e.name.contains("."))
    }
    var managedTotal: UInt64 { managedRows.reduce(0) { $0 + $1.bytes } }
    var restTotal: UInt64 { restRows.reduce(0) { $0 + $1.bytes } }

    static let managedWhy = "LightMac leaves these alone: macOS clears its own as space runs low, and mail and messages are yours."
    static let restWhy = "Not System Data. Shown so the parts add up to the space used."

    /// One shared note for every "—", instead of the reason on each row.
    var blockedNote: String? {
        guard rows.contains(where: { $0.blocked && $0.size == Self.dash }) else { return nil }
        return services.hasFullDiskAccess()
            ? "— means macOS lets only an admin read its size."
            : "— means its size needs Full Disk Access or an admin."
    }

    /// Folders that could not be read, fully or partly, so far.
    var unreadableFolders: Int { groups.reduce(0) { $0 + $1.unreadableFolders } }

    /// True when Full Disk Access is off and some folders could not be read.
    var offersAccessSettings: Bool { unreadableFolders > 0 && !services.hasFullDiskAccess() }

    /// What nothing here accounts for, once everything is measured.
    var notExplained: UInt64? { phase == .done ? report?.notExplained : nil }

    var hero: Hero {
        if groups.isEmpty {
            return Hero(title: "Measuring System Data", line: "Each part appears as soon as it is read.", act: nil)
        }
        let top = freeRows.first
        // Most of the disk unseen, and Full Disk Access would show it: that comes first.
        if offersAccessSettings, let rest = notExplained, rest > (top?.bytes ?? 0) {
            return Hero(
                title: "\(Self.rough(rest)) can’t be seen yet",
                line: "macOS keeps some folders private. With Full Disk Access, LightMac can show what fills this space.",
                act: .fullDiskAccess)
        }
        if let top, let action = top.action {
            // The number is every part's, the button only the biggest one's: the line says so, and what to do next.
            let next = freeRows.count > 1 ? "Start with \(top.title), or pick another part below." : top.what
            let line =
                capacity.map { "\(Self.rough($0.total - min($0.total, $0.free))) used, \(Self.rough($0.free)) free. \(next)" } ?? next
            return Hero(title: "\(Self.rough(freeTotal)) here can be freed", line: line, act: .open(action))
        }
        if phase == .measuring {
            return Hero(title: "Measuring System Data", line: "Each part appears as soon as it is read.", act: nil)
        }
        return Hero(
            title: "Nothing here to free", line: "What is left is managed by macOS or is yours. You do not need to do anything.", act: nil)
    }

    /// The quiet line under the bar: what is not explained, when the hero does not say it already.
    var remainder: String? {
        guard let rest = notExplained, rest > 0, hero.act != .fullDiskAccess else { return nil }
        return "\(Self.rough(rest)) not explained yet"
    }

    /// How the remainder is worked out, with this run's numbers: the remainder's help.
    var remainderNote: String? {
        guard phase == .done, let r = report else { return nil }
        return "Used space minus every part listed here and the items of your last scan. "
            + SpaceWords.remainder(r, fullDiskAccess: services.hasFullDiskAccess())
            + " Apple does not publish how it counts System Data, so no number here is Apple’s."
    }

    var capacity: Capacity? {
        guard let v = volume, v.capacity > 0 else { return nil }
        return Capacity(used: v.used - min(v.used, v.purgeable), purgeable: v.purgeable, free: v.free, total: v.capacity)
    }

    /// "424 GB used · 9.0 GB purgeable · 61 GB free of 494 GB", in the rows' rounding.
    static func capacityLine(_ c: Capacity) -> String {
        "\(rough(c.used)) used · \(rough(c.purgeable)) purgeable · \(rough(c.free)) free of \(rough(c.total))"
    }

    static let purgeableHelp = "Purgeable: space macOS frees by itself when it is needed."

    // MARK: Rows

    nonisolated static func isShown(_ g: SpaceGroup) -> Bool { isShown(g.size) }

    nonisolated static func isShown(_ s: SpaceSize) -> Bool {
        switch s {
        case .absent, .bytes(0, false): false
        default: true
        }
    }

    /// The screen for a group, if one handles it and is offered now.
    func action(for g: SpaceGroup) -> Action? {
        guard !g.kind.isYourData else { return nil }
        let wanted: Action? =
            switch g.kind {
            case .aiModels: .aiTools
            case .docker: .developer
            case .homebrew: .oldVersions
            default:
                switch g.next {
                case .clean: .clean
                case .uninstall: .uninstall
                case .manual, .yourData: nil
                }
            }
        guard let wanted else { return nil }
        if canOpen(wanted) { return wanted }
        // Homebrew's downloads are in Clean too.
        if wanted == .oldVersions, g.next == .clean { return .clean }
        return nil
    }

    func row(_ g: SpaceGroup) -> Row {
        let action = action(for: g)
        var advice: String?
        if action == nil, case .manual(let w) = g.next { advice = w }
        if case .yourData(let w) = g.next { advice = w }
        let entries = g.entries.filter { Self.isShown($0.size) }.map { e in
            var note = e.note
            if let logical = e.logical, logical > (e.size.known ?? 0) {
                note = note ?? "Length \(logical.bytesText); only what it holds uses the disk."
            }
            return Line(
                id: e.path, name: e.name, size: Self.size(e.size), note: note,
                picture: EntryPicture.of(path: e.path, name: e.name, kind: g.kind))
        }
        return Row(
            id: g.kind, title: g.title, size: Self.size(g.size), sizeHelp: Self.sizeHelp(g.size), what: g.what,
            growsBack: g.growsBack, advice: advice, action: action, entries: entries, bytes: g.size.known ?? 0,
            blocked: g.size.isBlocked)
    }

    nonisolated static let dash = "—"

    /// Rounded, as a person says it: "50 GB", "22 GB+" (more than was read), "—" (nothing could be read).
    nonisolated static func size(_ s: SpaceSize) -> String {
        switch s {
        case .bytes(0, false): "None"
        case .bytes(let b, let partial): rough(b) + (partial ? "+" : "")
        case .partlyReadable(0), .unreadable: dash
        case .partlyReadable(let b): rough(b) + "+"
        case .absent: "Not on this Mac"
        }
    }

    nonisolated static func sizeHelp(_ s: SpaceSize) -> String? {
        switch s {
        case .bytes(_, true): "At least this much: it holds more folders than LightMac reads at once."
        case .partlyReadable(0): "macOS did not let LightMac read it."
        case .partlyReadable(let b): "\(b.bytesText) could be read; some folders inside are private, so it holds more."
        case .unreadable(let why): why.prefix(1).uppercased() + why.dropFirst() + "."
        case .bytes, .absent: nil
        }
    }

    /// One rule everywhere on this screen: whole gigabytes from 1 GB up, Finder's text below 1 GB and from 1 TB.
    nonisolated static func rough(_ b: UInt64) -> String {
        let gb = Double(b) / 1e9
        guard gb >= 1, gb < 999.5 else { return b.bytesText }
        return "\(Int(gb.rounded())) GB"
    }
}

enum FakeSpace {
    static let report: SpaceReport = {
        let gb: UInt64 = 1_000_000_000
        let groups = [
            SpaceGroup(
                kind: .docker, title: "Docker and Linux VMs",
                what: "One big disk file holding all your containers, images and build cache.",
                growsBack: "It grows as you pull images and build.", next: .manual("Prune inside Docker (`docker system prune`)."),
                size: .bytes(38 * gb, partial: false),
                entries: [
                    SpaceEntry(
                        name: "Docker Desktop disk", path: "/h/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw",
                        size: .bytes(38 * gb, partial: false), logical: 494 * gb)
                ]),
            SpaceGroup(
                kind: .caches, title: "App caches", what: "Files apps keep to start and load faster.",
                growsBack: "Yes: apps make them again as you use them.", next: .clean, size: .bytes(12 * gb, partial: false),
                entries: [
                    SpaceEntry(name: "com.apple.Safari", path: "/h/Library/Caches/com.apple.Safari", size: .bytes(5 * gb, partial: false)),
                    SpaceEntry(name: "com.apple.Music", path: "/h/Library/Caches/com.apple.Music", size: .bytes(4 * gb, partial: false)),
                    SpaceEntry(name: "node-gyp", path: "/h/Library/Caches/node-gyp", size: .bytes(2 * gb, partial: false)),
                    SpaceEntry(name: "12 more", path: "/h/Library/Caches/…more", size: .bytes(1 * gb, partial: false)),
                ]),
            SpaceGroup(
                kind: .developer, title: "Xcode and simulators",
                what: "Build files, device symbols and simulators Xcode makes as you work.",
                growsBack: "Yes: the next build or device connection makes them again.", next: .clean,
                size: .bytes(41 * gb, partial: false),
                entries: [
                    SpaceEntry(
                        name: "iOS 26.5 simulator runtime", path: "simruntime:iOS-26-5", size: .bytes(18 * gb, partial: false),
                        note: "Installed by Xcode; remove it in Xcode > Settings > Components."),
                    SpaceEntry(
                        name: "Simulator devices", path: "/h/Library/Developer/CoreSimulator/Devices", size: .bytes(11 * gb, partial: false)
                    ),
                    SpaceEntry(
                        name: "Xcode build files (DerivedData)", path: "/h/Library/Developer/Xcode/DerivedData",
                        size: .bytes(8 * gb, partial: false)),
                    SpaceEntry(
                        name: "watchOS 26.2 simulator runtime", path: "simruntime:watchOS-26-2", size: .bytes(3 * gb, partial: false)),
                    SpaceEntry(name: "Other developer files", path: "/h/Library/Developer/…", size: .bytes(1 * gb, partial: false)),
                ]),
            SpaceGroup(
                kind: .aiModels, title: "Local AI models",
                what: "Models downloaded to run AI on this Mac. Each is large and slow to download again.",
                growsBack: "Only if you download the model again.", next: .manual("Remove a model in the tool that downloaded it."),
                size: .bytes(50 * gb, partial: false),
                entries: [
                    SpaceEntry(name: "Ollama", path: "/h/.ollama/models", size: .bytes(42 * gb, partial: false)),
                    SpaceEntry(name: "LM Studio", path: "/h/.lmstudio/models", size: .bytes(6 * gb, partial: false)),
                    SpaceEntry(name: "Hugging Face cache", path: "/h/.cache/huggingface/hub", size: .bytes(2 * gb, partial: false)),
                ]),
            SpaceGroup(
                kind: .snapshots, title: "Local Time Machine snapshots (3)", what: "Copies of the disk macOS keeps for a while.",
                growsBack: "Yes, while Time Machine is on.", next: .manual("Disk Utility, View > Show APFS Snapshots."),
                size: .unreadable("size not readable without admin")),
            SpaceGroup(
                kind: .mail, title: "Mail", what: "Your mail and its attachments.", growsBack: "It grows with your mail.",
                next: .yourData("Your data, never cleaned."), size: .bytes(4 * gb, partial: false)),
            SpaceGroup(
                kind: .macOS, title: "macOS itself", what: "The sealed system volume and the volumes macOS starts up from.",
                growsBack: "It changes with each macOS update.", next: .manual("macOS manages it."), size: .bytes(26 * gb, partial: false)),
            SpaceGroup(
                kind: .yourFiles, title: "Your files", what: "Your folders.", growsBack: "They grow with what you keep.",
                next: .yourData("Your data, never cleaned."), size: .bytes(310 * gb, partial: false)),
        ]
        let volume = VolumeSpace(capacity: 494 * gb, free: 61 * gb, availableWithPurgeable: 70 * gb)
        return SystemDataBreakdown.report(volume: volume, groups: groups, scanItems: [], seconds: 2.4)
    }()
}

extension FakeSpace {
    /// The System Data groups plus the rest of the disk, complete, so a screen that splits the disk has something to split.
    static let wholeDisk: SpaceReport = {
        let gb: UInt64 = 1_000_000_000
        let rest = [
            (SpaceKind.apps, 61 * gb), (.yourFiles, 210 * gb),
        ].map { kind, bytes in
            SpaceGroup(kind: kind, title: "", what: "", growsBack: "", next: .manual(""), size: .bytes(bytes, partial: false))
        }
        return SpaceReport(
            volume: VolumeSpace(capacity: 995 * gb, free: 67 * gb, availableWithPurgeable: 76 * gb),
            groups: report.groups + rest, fromLastScan: 0, notExplained: nil, seconds: 0, complete: true)
    }()
}
