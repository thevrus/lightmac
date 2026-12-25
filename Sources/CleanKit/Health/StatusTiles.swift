// The two facts Status adds under its cards: how the startup disk is split, and which apps have sat unused.
// Both are read from what is already measured (the Space report, the installed apps); nothing here reads a disk.
import Foundation

/// The startup disk in six parts that add up to what is used. Built only from a finished Space report: while the
/// rest of the disk is not measured, "Apps" and "macOS" would be zero and the split would lie.
public struct StorageSplit: Sendable, Equatable {
    public enum Part: String, CaseIterable, Sendable {
        case macOS, apps, yourFiles, developer, caches, other
    }

    public struct Slice: Sendable, Equatable, Identifiable {
        public var part: Part
        public var bytes: UInt64
        public var id: Part { part }

        public init(part: Part, bytes: UInt64) {
            self.part = part
            self.bytes = bytes
        }
    }

    /// In `Part` order, `other` last. A part with nothing in it is left out.
    public var slices: [Slice]
    public var free: UInt64
    public var total: UInt64

    public var used: UInt64 { total - min(total, free) }

    /// Nil without a volume, or while the report is only the System Data groups.
    public init?(_ report: SpaceReport) {
        guard report.complete, let volume = report.volume, volume.capacity > 0 else { return nil }
        var named: [Part: UInt64] = [:]
        for group in report.groups {
            guard let part = Self.part(of: group.kind), let bytes = group.size.known else { continue }
            named[part, default: 0] += bytes
        }
        // Free as Finder and the rest of LightMac count it: purgeable space is free.
        let free = volume.availableWithPurgeable
        let used = volume.capacity - min(volume.capacity, free)
        let sum = named.values.reduce(0, +)
        // Groups can overlap a little; never draw more than the disk holds.
        let scale = sum > used && sum > 0 ? Double(used) / Double(sum) : 1
        var slices = Part.allCases.filter { $0 != .other }.compactMap { part -> Slice? in
            guard let bytes = named[part], bytes > 0 else { return nil }
            return Slice(part: part, bytes: UInt64(Double(bytes) * scale))
        }
        let rest = used - min(used, slices.reduce(0) { $0 + $1.bytes })
        if rest > 0 { slices.append(Slice(part: .other, bytes: rest)) }
        self.slices = slices
        self.free = free
        self.total = volume.capacity
    }

    /// Which part of the split a Space group belongs to. Nil: it is counted in `other`.
    static func part(of kind: SpaceKind) -> Part? {
        switch kind {
        case .macOS: .macOS
        case .apps: .apps
        case .yourFiles, .iCloud, .mail, .messages, .backups: .yourFiles
        case .developer, .docker, .homebrew, .aiModels: .developer
        case .caches, .systemCaches: .caches
        default: nil
        }
    }
}

/// Apps nobody has opened for a while: how many, how much room they take, the biggest by name.
public struct UnusedApps: Sendable, Equatable {
    public var count: Int
    public var bytes: UInt64
    /// The biggest first, at most three.
    public var biggest: [String]
    public var days: Int

    /// Nil when no record dated any app (Spotlight off or still indexing): "none unused" would be a guess then.
    /// An app that is running, or has no date, is never counted: no record is not "old".
    public static func find(_ facts: AppFacts, days: Int = FactsAnswerer.unusedDays) -> UnusedApps? {
        guard facts.anyDated else { return nil }
        let cutoff = facts.takenAt.addingTimeInterval(-Double(days) * 86_400)
        let old = facts.apps.filter { app in
            if !app.running, case .date(let used) = app.lastUsed { return used < cutoff }
            return false
        }.sorted { ($0.bytes ?? 0) > ($1.bytes ?? 0) }
        return UnusedApps(
            count: old.count, bytes: old.reduce(0) { $0 + ($1.bytes ?? 0) }, biggest: old.prefix(3).map(\.name), days: days)
    }
}
