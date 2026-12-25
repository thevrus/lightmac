import AppKit
import CleanKit
import Foundation

enum Bucket {
    static func title(_ key: String) -> String {
        switch key {
        case "junk": L10n.t("Temporary app files")
        case "caches": L10n.t("Programming tool downloads")
        case "xcode": L10n.t("Xcode's temporary files")
        case "deps": L10n.t("Programming tools")
        case "ai": L10n.t("AI models")
        case "leftovers": L10n.t("Left behind")
        case "installers": L10n.t("Installers")
        case "vms": L10n.t("Virtual machines")
        case "archives": L10n.t("Old archives and exports")
        case "recent": L10n.t("Used recently")
        case "recentslow": L10n.t("Slow to come back")
        default: key.prefix(1).uppercased() + key.dropFirst()
        }
    }

    /// Groups whose reason is only "made again when needed", which the sentence over Ready to clean says for all of them.
    static func saidOnce(_ key: String) -> Bool { ["junk", "caches", "xcode"].contains(key) }

    /// Why a group may go, in plain words, under its title. Nil where the group has no one reason: its row names
    /// what is in it instead. The tools' own names and paths stay one click away, in the row's (i).
    static func reason(_ key: String) -> String? {
        switch key {
        case "junk": L10n.t("Apps make these again when they need them")
        case "caches": L10n.t("Downloaded again when needed")
        case "xcode": L10n.t("Xcode makes these again when it needs them")
        case "recent": L10n.t("Apps rebuild these, so the next start is a bit slower")
        case "recentslow": L10n.t("Not selected: they take long or a step of yours to come back")
        default: nil
        }
    }
}

extension Tier {
    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

/// What a tier means on screen, without the tier's name.
enum SafetyWords {
    static func of(_ tier: Tier) -> String {
        switch tier {
        case .junk: L10n.t("Safe to clean")
        case .cold: L10n.t("Not used in a while")
        case .idle: L10n.t("Not used for a few days")
        case .warm: L10n.t("Used this week")
        case .hot: L10n.t("In use")
        case .review: L10n.t("Needs your decision")
        case .protected: L10n.t("Your files, left alone")
        }
    }
}

extension Confidence {
    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

extension Pricing {
    var title: String {
        switch self {
        case .free: L10n.t("Free")
        case .openSource: L10n.t("Open source")
        case .paid: L10n.t("Paid")
        case .unknown: ""
        }
    }
}

enum Disk {
    /// Space the system can free up for the user, as Finder's "Available" shows it.
    static func freeBytes() -> UInt64? {
        let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage.map { UInt64(max(0, $0)) }
    }

    /// Free and total space of the startup disk, as About This Mac shows them. Nil when macOS does not say.
    static func read() -> (free: UInt64, total: UInt64)? {
        let total = (try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey]))?.volumeTotalCapacity
        guard let free = freeBytes(), let total, total > 0 else { return nil }
        return (free, UInt64(total))
    }

    /// The path is on the startup disk, whose space `read()` gives. A path under /Volumes is on another volume unless
    /// that name is the startup disk's own link to "/". Only such a path is looked at on disk, and only its volume's name.
    static func onStartupVolume(_ path: String) -> Bool {
        let full = Paths.expand(path)
        guard full.hasPrefix("/Volumes/") else { return true }
        let name = full.dropFirst("/Volumes/".count).prefix { $0 != "/" }
        guard !name.isEmpty else { return true }
        return URL(fileURLWithPath: "/Volumes/" + name).resolvingSymlinksInPath().path == "/"
    }
}

enum Finder {
    /// Selects the path in Finder. A path that is already gone reveals the nearest folder that still exists.
    static func reveal(_ path: String) {
        var url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        while !FileManager.default.fileExists(atPath: url.path), url.path != "/" {
            url.deleteLastPathComponent()
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

/// "1 item", "3 items".
func itemCount(_ n: Int) -> String { L10n.items(n) }

// `plural(_:_:_:)` and `andMore(_:rest:)` are in CleanKit (Words.swift), shared with `clm`.

// A tier in words has two renderings, on purpose: `SafetyWords` (above) says what a tier means on the safety page;
// `plainHold` says in a word or two why Details' Kept list holds an item.
extension CleanModel {
    nonisolated static func plainHold(_ item: Item) -> String {
        if item.isProjectDependency { return L10n.t("Projects") }
        switch item.tier {
        case .hot: return L10n.t("In use")
        case .warm: return L10n.t("Used this week")
        case .review: return L10n.t("Your decision")
        case .protected: return L10n.t("Yours")
        case .junk, .cold, .idle: return L10n.t("Could not move")
        }
    }
}

/// A list's search field: what it holds, and whether a row matches it. One rule for every list and the command bar.
enum Search {
    /// The words typed, trimmed; nil when there are none, so the list shows everything.
    static func needle(_ text: String) -> String? {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? nil : words
    }

    /// Whether any of `texts` holds `needle`, case and accents ignored.
    static func hit(_ needle: String, _ texts: String...) -> Bool {
        texts.contains { $0.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}
