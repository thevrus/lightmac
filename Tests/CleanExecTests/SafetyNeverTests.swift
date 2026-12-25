import Foundation
import Testing

@testable import CleanExec
@testable import CleanKit

/// The safety page's never list (`SafetyPage.neverHome`, `neverSuffixes`) is the list the remover's guard reads. These
/// check each place, and each place a rule's row calls "never", against the guard itself.
@Suite struct SafetyNeverTests {
    static let rulesFolder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Rules")
        .standardized
    static let rules = Catalog.load(from: rulesFolder)

    let home = NSTemporaryDirectory() + "clmfm-never-" + UUID().uuidString
    var guardian: RemovalGuard {
        TrashRemover(scope: .clean, sandboxed: false, home: home, mover: FolderTrash(folder: home + "/T")).guardian
    }

    /// A path the remover would be asked about for a place as a rule writes it: globs filled in, one item inside.
    func sample(_ place: String) -> String {
        var p = place.hasPrefix("~/") ? home + place.dropFirst(1) : place
        if p.hasPrefix("$TMPDIR") { p = Paths.perUserFolders[0] + p.dropFirst(7) }
        if p.hasPrefix("$") { p = Paths.expand(p) }
        // A rule for every account's folder: this account's is the one that may go.
        p = p.replacingOccurrences(of: "/private/var/folders/*/*/C", with: "/private" + Paths.perUserFolders[1])
        p = p.replacingOccurrences(of: #"\{([^,}]*)[^}]*\}"#, with: "$1", options: .regularExpression)
        p = p.replacingOccurrences(of: "*", with: "x")
        return p + "/x"
    }

    @Test func theGuardRefusesEveryNeverPlace() {
        try? FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: home) }
        for (place, _) in SafetyPage.neverHome {
            #expect(guardian.placeRefusal(sample("~/" + place), mustExist: false) != nil, "\(place)")
        }
        for s in SafetyPage.neverSuffixes {
            #expect(guardian.placeRefusal(sample("~/Somewhere/A" + s), mustExist: false) != nil, "\(s)")
        }
        // Every place the page marks "never" is one the guard refuses.
        for row in SafetyPage.rows(Self.rules) {
            for p in row.neverPlaces ?? [] {
                #expect(guardian.placeRefusal(sample(p), mustExist: false) != nil, "\(row.id): \(p)")
            }
        }
    }

    /// No place the page says one click may take from is one the guard refuses for being on the never list.
    @Test func noOneClickPlaceIsUnderTheGuardsNeverList() {
        try? FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: home) }
        let never = ["in ~/", "a photo, music or video library", "outside your home folder", "part of macOS", "a system folder"]
        for row in SafetyPage.rows(Self.rules) where row.autoClean {
            for p in row.places {
                guard !(row.neverPlaces ?? []).contains(p) else { continue }
                let why = guardian.placeRefusal(sample(p), mustExist: false) ?? ""
                #expect(!never.contains { why.hasPrefix($0) }, "\(row.id): \(p): \(why)")
            }
        }
    }
}
