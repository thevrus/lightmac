import ArgumentParser
import CleanExec
import CleanKit
import Foundation

struct Scan: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: ActionList.summary("scan"))
    @Flag(help: "Print JSON (default when piped).") var json = false
    @Option(help: "Which scan to total: quick (safest items only), stale (the saved scan, default) or deep (read everything, slower).")
    var plan: Plan = .stale
    @Option(help: "Hide items smaller than this many MB.") var minMB: UInt64 = 1
    @Flag(help: "List the items under each safety level instead of the table.") var items = false

    private struct Output: Encodable {
        var report: Report
        var fullDiskAccess: Bool?
        enum Key: String, CodingKey { case fullDiskAccess }

        func encode(to encoder: Encoder) throws {
            try report.encode(to: encoder)
            var c = encoder.container(keyedBy: Key.self)
            try c.encodeIfPresent(fullDiskAccess, forKey: .fullDiskAccess)
        }
    }

    func run() throws {
        let catalog = try loadRules()
        var options = ScanOptions()
        options.minBytes = minMB << 20
        let ignore = IgnoreList.load()
        options.ignore = ignore
        // One walk: `report` is what is shown and saved for the app and `clm ask`, `all` is what a plan needs.
        let scan = Scanner(catalog: catalog, options: options).runAll(progress: nil)
        if wantsJSON(json) { return try printJSON(Output(report: scan.report, fullDiskAccess: TerminalAccess.word)) }
        // The plan `clm clean` would make, so the number here is the number it asks about.
        let remover = TrashRemover(scope: .clean)
        let planner = CleanPlanner(ignore: ignore, trashFolders: remover.trashFolders)
        let planned = planner.plan(remover.plan(scan.all.items, maxTier: plan.maxTier, picked: [])).plan
        if items {
            list(scan.report, planned, rules: catalog.rules.count)
        } else {
            table(scan.all.items.filter { !planner.isOutOfReach($0) }, planned)
        }
        TerminalAccess.warn()
    }

    private func table(_ items: [Item], _ planned: RemovalPlan) {
        let table = ScanTable(items, going: planned.items, smallest: minMB << 20)
        print(table.text + "\n")
        if planned.items.isEmpty {
            print("Nothing to clean right now.")
        } else {
            let command = plan == .stale ? "clm clean" : "clm clean --plan \(plan.rawValue)"
            print("`\(command)` moves \(human(planned.bytes)) to the Trash.\(personAtTerminal() ? " It asks first." : "")")
        }
        if table.stays > 0 { print("The rest stays: in use, used lately, or for you to decide. See it with: clm scan --items") }
    }

    private func list(_ report: Report, _ planned: RemovalPlan, rules: Int) {
        for t in Tier.allCases {
            let items = report.items.filter { $0.tier == t }
            guard !items.isEmpty else { continue }
            print("\n\(t.rawValue)  \(human(items.reduce(0) { $0 + $1.bytes }))  (\(t.meaning))")
            for i in items.prefix(12) {
                let size = human(i.bytes).padding(toLength: 10, withPad: " ", startingAt: 0)
                print("  \(size) \(i.name)  \(Paths.tilde(i.path))  · \(i.reasons.joined(separator: "; "))")
            }
            if items.count > 12 { print("  … \(items.count - 12) more") }
        }
        print(
            "\n\(plan.rawValue) plan frees \(human(planned.bytes)) · \(report.items.count) items · \(String(format: "%.1f", report.seconds)) s · \(rules) rules"
        )
    }
}

/// One row for each category: what it holds, and how much of that a clean takes.
struct ScanTable {
    private typealias Row = (name: String, bytes: UInt64, goes: UInt64)
    private var rows: [Row]
    private var total: Row
    private var smallest: UInt64

    /// `items` is what could be cleaned at all; what is never cleaned is left out here.
    init(_ items: [Item], going: [Item], smallest: UInt64) {
        self.smallest = smallest
        var sums: [String: (bytes: UInt64, goes: UInt64)] = [:]
        for i in items where i.tier != .protected { sums[Self.name(i.bucket), default: (0, 0)].bytes += i.bytes }
        for i in going { sums[Self.name(i.bucket), default: (0, 0)].goes += i.bytes }
        rows = sums.map { ($0.key, $0.value.bytes, $0.value.goes) }.sorted { ($1.bytes, $0.name) < ($0.bytes, $1.name) }
        total = Self.sum(rows, "Total")
    }

    private static func sum(_ rows: [Row], _ name: String) -> Row {
        rows.reduce((name, 0, 0)) { ($0.name, $0.bytes + $1.bytes, $0.goes + $1.goes) }
    }

    var stays: UInt64 { total.bytes - min(total.goes, total.bytes) }

    var text: String {
        // Rows too small to list are one row, so the columns add up to the total.
        let small = Self.sum(rows.filter { $0.bytes < smallest }, "Smaller ones")
        let shown = rows.filter { $0.bytes >= smallest } + (small.bytes > 0 ? [small] : []) + [total]
        let lines =
            [("CATEGORY", "SIZE", "CLEAN TAKES")] + shown.map { ($0.name, human($0.bytes), $0.goes > 0 ? human($0.goes) : "–") }
        let wide = lines.map(\.0.count).max() ?? 0, size = lines.map(\.1.count).max() ?? 0, take = lines.map(\.2.count).max() ?? 0
        return lines.map { name, bytes, goes in
            name.padding(toLength: wide, withPad: " ", startingAt: 0) + "   " + Self.right(bytes, size) + "   " + Self.right(goes, take)
        }.joined(separator: "\n")
    }

    private static func right(_ s: String, _ width: Int) -> String { String(repeating: " ", count: max(0, width - s.count)) + s }

    /// The rules' own categories, in words. One a new rule brings is not lost: it counts under Other.
    static func name(_ bucket: String) -> String {
        switch bucket {
        case "caches": "Package and tool caches"
        case "system": "App caches"
        case "junk": "Logs and leftovers"
        case "build": "Build folders"
        case "deps": "Programming tools"
        case "xcode": "Xcode and simulators"
        case "android": "Android"
        case "containers": "Docker and containers"
        case "ai": "AI tools and models"
        case "worktrees": "Git worktrees"
        case "downloads": "Old installers"
        case "elsewhere": "Media, messages and system"
        default: "Other"
        }
    }
}
