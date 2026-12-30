import Foundation

/// What the scan does differently for one rule, by rule id: every rule with special handling is listed here, so a rule's
/// exceptions are in one place. Imported rules (`Rules/poo/*.toml`) stay as they are; their ids are named here instead.
struct RuleTraits: Sendable {
    /// Our rules that offer the safe parts of a cache whose other parts must stay (`Rules/clmfm/caches.toml`): aged with
    /// the whole cache (`Scanner.agedWithWholeCache`).
    var partOfCache = false
    /// Mail's attachment copies: one changed after Mail saved it is held (`KeepSafe.editedMailCopy`).
    var mailCopy = false
    /// Shown on the safety page as the exception beside the mailbox (`SafetyPage.exceptions`).
    var mailException = false
    /// A rule that matches on a cache tag and nothing else, and what the tag calls the folder (`KeepSafe.onlyTagged`).
    var tagMark: String?
    /// A copy of a browser profile: bookmarks, history and passwords (`KeepSafe.providerFoundUserData`).
    var browserProfileCopy = false
    /// A cargo `target` folder the idle check looks at again (`Scanner.idleRustTargets`).
    var rustTarget = false
    /// The rule whose items this one's are part of: hiding or picking one of those stands for its parts too
    /// (`IgnoreList.hides(rule:)`, `Item.partsGoing`).
    var partOf: String?
    /// The way back, for an imported rule that names none.
    var wayBack: String?
    /// A Python environment, governed by the old-projects filter (`OldProjects.governs`).
    var pythonEnvironment = false

    static let byRule: [String: RuleTraits] = [
        "clmfm.coursier.downloads": RuleTraits(partOfCache: true),
        "clmfm.pdm.caches": RuleTraits(partOfCache: true),
        "clmfm.deno.caches": RuleTraits(partOfCache: true),
        "system.homebrew-cache": RuleTraits(wayBack: "Homebrew downloads what it needs at the next install"),
        "clmfm.simulator.system-data": RuleTraits(partOf: "simulator.devices"),
        "system.mail-downloads": RuleTraits(mailCopy: true, mailException: true),
        "app.mail-container-downloads": RuleTraits(mailCopy: true),
        "cache.cachedir-tag": RuleTraits(tagMark: "a cache"),
        "hint.folder": RuleTraits(tagMark: "build output"),
        "browser.chrome-snapshots": RuleTraits(browserProfileCopy: true),
        "rust.target": RuleTraits(rustTarget: true),
        "python.venv": RuleTraits(pythonEnvironment: true),
    ]

    static func of(_ rule: String) -> RuleTraits { byRule[rule] ?? RuleTraits() }
}

extension Item {
    /// The paths in `items` a hand pick of `picked` stands for as well: the parts of a picked item that have a rule of their
    /// own go along with it, whatever tier they have by themselves.
    public static func partsGoing(with picked: [Item], in items: [Item]) -> Set<String> {
        Set(
            items.filter { part in
                guard let whole = RuleTraits.of(part.rule).partOf else { return false }
                return picked.contains { $0.rule == whole && part.path.hasPrefix($0.path + "/") }
            }.map(\.path))
    }
}

extension Rule {
    var traits: RuleTraits { RuleTraits.of(id) }
}
