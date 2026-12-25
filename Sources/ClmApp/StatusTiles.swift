import CleanKit
import Observation
import SwiftUI

/// The apps nobody opens, for Ask. The storage split comes from the Space report; the Storage tile starts that
/// measurement itself when nothing has measured the disk yet.
@MainActor @Observable
final class StatusTilesModel {
    private(set) var unused: UnusedApps?
    /// The read finished and no record dated any app: the tile says so instead of showing nothing.
    private(set) var unreadable = false
    private(set) var loaded = false

    private let services: Services
    /// Settings > Scanning & Safety's "Apps count as unused after". Nil counts by the 90 days Ask counts by.
    private let settings: AppSettings?
    init(services: Services, settings: AppSettings? = nil) {
        self.services = services
        self.settings = settings
    }

    /// The warm-up and the page share one read.
    private let reading = SharedRead()

    /// `known`: the installed apps when another page already read them, so the list is not read again.
    func load(known: [InstalledApp]? = nil) async {
        await reading.run(until: { loaded }) { [self] in await read(known) }
    }

    private var lastFacts: AppFacts?

    private func read(_ known: [InstalledApp]?) async {
        let facts = await services.macFacts(known).apps()
        lastFacts = facts
        loaded = true
        recompute()
    }

    /// Settings' unused span changed: recount from the facts already read, no new read.
    func recompute() {
        guard loaded, let lastFacts else { return }
        unused = UnusedApps.find(lastFacts, days: settings?.unusedAppsDays ?? FactsAnswerer.unusedDays)
        unreadable = unused == nil
    }
}

extension StorageSplit.Part {
    /// Named by what a person calls it. Space's rows wear the same hues; `other` is the bar's neutral.
    var title: String {
        switch self {
        case .macOS: L10n.t("macOS")
        case .apps: L10n.t("Apps")
        case .yourFiles: L10n.t("Your files")
        case .developer: L10n.t("Developer")
        case .caches: L10n.t("Caches")
        case .other: L10n.t("Other")
        }
    }

    var tone: Color {
        switch self {
        case .macOS: Look.warmMuted
        case .apps: Hue.blue
        case .yourFiles: Hue.teal
        case .developer: Hue.lime
        case .caches: Hue.pink
        case .other: Look.barOther
        }
    }
}

/// The disk: what is free, how the rest is split, what Clean can take and the largest thing to look at. Two columns
/// wide in Status's grid, one where the grid is narrow. The one disk card: free space is not said twice on the page.
struct StorageCard: View {
    /// The live reading, so the free space shows before the split is measured.
    var card: ActivityCard
    /// Two columns wide: six rows side by side instead of three.
    var wide: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        let split = app.systemData.report.flatMap(StorageSplit.init)
        let named = split.map { Self.named($0, room: (wide ? 6 : 3) - 1) } ?? []
        // Before the first live reading, the measured disk already knows what is free.
        let known = card.unit.isEmpty ? split.map { ActivityCards.split($0.free.bytesText) } : nil
        StatusCard(
            symbol: "internaldrive", title: L10n.t("Storage"), subtitle: subtitle, number: known?.0 ?? card.number,
            unit: known.map { L10n.t("%@ free", $0.1) } ?? card.unit,
            tone: card.warns ? Look.bad : Look.warmInk, hue: card.hue, details: details(split), link: clean,
            // Free space and Clean never wait for the split: only its rows do.
            busy: known == nil && card.unit.isEmpty
        ) {
            if let split {
                StorageStrip(parts: Self.parts(split, named: named), total: split.total)
            } else if measuring {
                SkeletonBar(height: Look.storageBar)
            } else if case .meter(let used) = card.chart {
                Meter(value: used, tone: card.hue)
            }
        } rows: {
            if let split {
                rows(Self.sized(named, split))
            } else if measuring {
                StatusSkeletonRows()
            } else {
                StatusRowLine(name: L10n.t("Not measured yet"), value: "", link: open) { Image(systemName: "chart.pie") }
            }
        }
        // Nobody should have to press Measure: the first time Status shows and no report is held, read the disk.
        .task { if app.systemData.report == nil && app.systemData.phase == .idle { await app.systemData.load() } }
    }

    /// The largest parts, largest first, as many as there are rows for. Whatever has no row is one grey piece of the bar:
    /// when it is large enough to see, the last row names it.
    static func named(_ split: StorageSplit, room: Int) -> [StorageSplit.Slice] {
        let seen = split.slices.filter { $0.bytes > split.total / 500 }
        let kinds = seen.filter { $0.part != .other }.sorted { $0.bytes > $1.bytes }
        let shown = Array(kinds.prefix(room))
        let rest = split.used - min(split.used, shown.reduce(0) { $0 + $1.bytes })
        guard rest > split.total / 500 else { return shown }
        return kinds.prefix(room - 1) + [StorageSplit.Slice(part: .other, bytes: rest)]
    }

    /// The rows as the bar draws them: Other is all that has no row, so the row and its piece say one amount.
    static func sized(_ named: [StorageSplit.Slice], _ split: StorageSplit) -> [StorageBar.Part] {
        let parts = parts(split, named: named)
        return named.contains { $0.part == .other } ? parts : parts.dropLast()
    }

    /// Everything the rows have no room for: the disk's size, then every part of the split.
    private func details(_ split: StorageSplit?) -> [StatusDetail] {
        (card.badge.isEmpty ? [] : [StatusDetail(L10n.t("Capacity"), card.badge)]) + card.details
            + (split?.slices ?? []).map { StatusDetail($0.part.title, $0.bytes.bytesText) }
    }

    /// The bar's pieces: one for each row, in its colour, and what has no row as one neutral piece.
    static func parts(_ split: StorageSplit, named: [StorageSplit.Slice]) -> [StorageBar.Part] {
        let kinds = named.filter { $0.part != .other }
        let rest = split.used - min(split.used, kinds.reduce(0) { $0 + $1.bytes })
        return kinds.map { .init(name: $0.part.title, bytes: $0.bytes, tone: $0.part.tone) }
            + [.init(name: StorageSplit.Part.other.title, bytes: rest, tone: StorageSplit.Part.other.tone)]
    }

    @ViewBuilder private func rows(_ parts: [StorageBar.Part]) -> some View {
        if wide {
            HStack(alignment: .top, spacing: Space.section) {
                VStack(spacing: 0) { ForEach(parts.prefix(3)) { row($0) } }.frame(maxWidth: .infinity)
                VStack(spacing: 0) {
                    ForEach(parts.dropFirst(3)) { row($0) }
                    biggest
                }
                .frame(maxWidth: .infinity)
            }
        } else {
            ForEach(parts) { row($0) }
            biggest
        }
    }

    private func row(_ part: StorageBar.Part) -> some View {
        StatusRowLine(name: part.name ?? "", value: part.bytes.bytesText) {
            Circle().fill(part.tone).frame(width: Look.legendDot, height: Look.legendDot)
        }
    }

    /// "Can free: Simulator runtimes": the one thing to look at first, and the way to it. The way to Space stays when
    /// there is no such thing.
    private var biggest: some View {
        let top = app.systemData.biggestFree
        return StatusRowLine(
            name: top.map { L10n.t("Can free: %@", $0.name) } ?? L10n.t("Everything on the disk"), value: top?.bytes.bytesText ?? "",
            help: top.map { L10n.t("Largest you can free: %@", $0.name) } ?? "", link: open
        ) {
            Image(systemName: "arrow.down.right")
        }
    }

    private var measuring: Bool { app.systemData.phase == .measuring }

    /// What Clean can free.
    private var reclaimable: UInt64? { app.keep.reclaimable ?? app.clean.previousBytes }

    private var subtitle: String {
        guard let bytes = reclaimable else { return L10n.t("Junk not checked") }
        return bytes == 0 ? L10n.t("Nothing to clean") : L10n.t("%@ can go safely", bytes.bytesText)
    }

    private var clean: StatusLink? {
        guard reclaimable != 0 else { return nil }
        return StatusLink(title: L10n.t("Clean"), help: L10n.t("Opens Clean")) {
            app.go(.clean)
            if case .idle = app.clean.phase { Task { await app.clean.scan() } }
        }
    }

    /// Details with the largest thing's group open; Measure before there is a split. Either opens Space, which reads the disk.
    private var open: StatusLink {
        let top = app.systemData.biggestFree
        let measured = app.systemData.report.flatMap(StorageSplit.init) != nil
        return StatusLink(
            title: measured ? L10n.t("Details") : L10n.t("Measure"),
            help: measured ? L10n.t("Opens Space") : L10n.t("Opens Space and measures the disk")
        ) {
            if let top { app.systemData.opened.insert(top.kind) }
            app.go(.systemData)
        }
    }
}
