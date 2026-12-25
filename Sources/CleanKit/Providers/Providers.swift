import Darwin
import Foundation

/// Provider rules: code, not a fixed path, finds what to report. A rule picks the provider with
/// `provider = "<name>"` and tunes it with `params.*` (the imported rules' schema).
///
/// Providers only read. The ones that ask a tool (`xcrun`, `brew`, `docker`) run it with a time
/// limit, only for read-only questions (`list`, `cleanup -n`, `system df`), and never when
/// `CLM_ISOLATED=1`. A tool that is missing, stopped or slow gives no items, not an error.
enum Providers {
    /// Every implemented provider, by the name a rule gives in `provider = "<name>"`: what it does to its rule's tier,
    /// what the general checks must know of it, and how it runs. Rules naming any other provider load but find nothing.
    ///
    /// The tiers let the safety page say the lowest tier an item of the rule can get. When that lowest tier is not a
    /// one-click one, the scan holds every one-click item of the rule at it (`Scanner.holdAtFloor`), so a row the page shows
    /// as never taken cannot be, even if a provider goes lower than it declares. A declared one-click tier is not
    /// enforced: there the page may only be more cautious than the scan.
    static let registry: [String: Provider] = [
        "versions": Provider(tiers: .ruleDecides, traits: .listsVersions) { rule, config, _, home, isolated in
            Expansion(candidates: versions(rule, config: config, home: home, isolated: isolated))
        },
        "app-models": Provider(tiers: .ruleDecides) { rule, _, _, home, _ in Expansion(candidates: appModels(rule, home: home)) },
        "xcode-derived-data": Provider(tiers: .mayLower(to: .junk, when: "Right away once its Xcode project no longer exists.")) {
            rule, _, _, home, isolated in
            Expansion(candidates: derivedData(rule, home: home, isolated: isolated))
        },
        "simulator-devices": Provider(
            tiers: .sets(
                lowest: .cold, when: "Only a simulator whose runtime was removed, so it can no longer start. Others wait for you."),
            traits: .mayHoldUserData
        ) { rule, config, options, home, isolated in
            // Isolated: the folders are still read, but no tool runs, so every device is `review`.
            Expansion(candidates: simulatorDevices(rule, runner: isolated ? .none : config.runner, home: home, now: options.now))
        },
        "simulator-system-data": Provider(
            tiers: ProviderTiers(
                effect: .ruleDecides, when: "Only in a simulator that is shut down, and never while Xcode or a simulator runs.")
        ) { rule, _, _, home, _ in
            Expansion(candidates: simulatorSystemData(rule, home: home))
        },
        "installers": Provider(
            tiers: .sets(
                lowest: .cold,
                when:
                    "Only a zipped app that is already installed, or a zip already unpacked next to itself, after 7 days. Other installers wait for you.",
                places: ["~/Downloads"])
        ) { rule, _, options, home, isolated in
            Expansion(candidates: installers(rule, home: home, isolated: isolated, now: options.now))
        },
        "rotated-logs": Provider(
            tiers: .sets(lowest: .junk, when: "Only rotated copies of logs, after 7 days, and never one a program has open.")
        ) { rule, _, options, home, _ in
            Expansion(candidates: rotatedLogs(rule, home: home, now: options.now))
        },
        "ios-backups": Provider(tiers: .sets(lowest: .review, places: ["~/Library/Application Support/MobileSync/Backup"])) {
            rule, _, _, home, _ in
            Expansion(candidates: iosBackups(rule, home: home))
        },
        "launch-items": Provider(
            tiers: .sets(
                lowest: .junk,
                when:
                    "Only the plist of your own launch agent, a week old, that runs a program by its full path in your home, /Applications, /Library, /usr/local or /opt, and that program is gone. The job stays loaded until you log out. One run through a script, from another disk, through a link or from Homebrew mid-upgrade, and the ones in /Library, wait for you."
            )
        ) { rule, _, options, home, isolated in
            Expansion(candidates: launchItems(rule, home: home, isolated: isolated, now: options.now))
        },
        // Its check proves more than the plain path rule that lists every installer, and it holds its finds at `review`.
        "macos-installers": Provider(tiers: .sets(lowest: .review), traits: .provesItself) { rule, config, _, home, isolated in
            let checks: InstallerChecks =
                isolated ? .init(runningMajor: { nil }, appleSigned: { _ in false }, running: { _ in true }) : .live(config.runner)
            return Expansion(candidates: macInstallers(rule, home: home, isolated: isolated, checks: checks))
        },
        "homebrew": Provider(tiers: .sets(lowest: .review)) { rule, config, options, home, isolated in
            isolated
                ? Expansion()
                : Expansion(items: homebrew(rule, runner: config.runner, home: home, now: options.now, memory: options.index.url))
        },
        "docker": Provider(tiers: .sets(lowest: .review)) { rule, config, options, _, isolated in
            isolated || !dockerHostIsLocal() ? Expansion() : Expansion(items: docker(rule, runner: config.runner, now: options.now))
        },
        "cargo-target-dir": Provider(tiers: .atLeast(.review)) { rule, config, _, home, isolated in
            // Isolated: no variable is read, only Cargo's config in the fixture home.
            let env = isolated ? { (_: String) -> String? in nil } : cargoEnvironment(runner: config.runner, home: home)
            return Expansion(candidates: cargoTargetDir(rule, home: home, env: env))
        },
        "container-caches": Provider(tiers: .ruleDecides) { rule, _, _, home, isolated in
            let installed = AppIndex.scan(home: home, isolated: isolated).map(\.bundleID)
            return Expansion(candidates: containerCaches(rule, home: home, installed: installed))
        },
        "go-modcache": Provider(tiers: .ruleDecides) { rule, _, _, home, _ in
            Expansion(candidates: goModCache(rule, home: home))
        },
        "chromium-models": Provider(tiers: .ruleDecides) { rule, _, _, home, isolated in
            Expansion(candidates: chromiumModels(rule, home: home, isolated: isolated))
        },
        "crashpad-pending": Provider(tiers: .ruleDecides) { rule, _, _, home, isolated in
            Expansion(candidates: crashpadPending(rule, home: home, isolated: isolated))
        },
        "editor-workspaces": Provider(
            tiers: .sets(
                lowest: .cold, when: "Only the saved state of a project whose folder no longer exists on this Mac, with no AI chats in it.")
        ) { rule, _, _, home, isolated in
            Expansion(candidates: editorWorkspaces(rule, home: home, isolated: isolated))
        },
        // Its finds are the user's own checkouts: never below `review`, whatever the rule says.
        "agent-worktrees": Provider(tiers: .sets(lowest: .review)) { rule, config, options, home, isolated in
            isolated
                ? Expansion()
                : Expansion(candidates: agentWorktrees(rule, config: config, home: home, now: options.now))
        },
        "editor-extensions": Provider(
            tiers: .sets(
                lowest: .junk,
                when: "Only versions no profile of the editor loads: replaced by a newer one, or already marked for removal.")
        ) { rule, _, _, home, isolated in
            Expansion(candidates: editorExtensions(rule, home: home, isolated: isolated))
        },
    ]

    static var implemented: Set<String> { Set(registry.keys) }

    /// What each implemented provider does to its rule's tier (`registry`).
    static var tiers: [String: ProviderTiers] { registry.mapValues(\.tiers) }

    /// Providers of the imported catalog left out for now, and why.
    static let notImplemented: [String: String] = [
        "app-leftovers": "leftovers of removed apps belong to the uninstaller (stream D)",
        "simulator-runtimes": "multi-GB runtimes are review-only and removed with simctl, not the Trash",
        "snapshots": "purgeable space and APFS snapshots need tmutil and are report-only",
        "git-ignored": "needs a full walk of every repository",
        "git-worktrees": "every linked worktree, the user's own too; LightMac offers finished agent ones (`agent-worktrees`)",
        "hints": "reads another tool's hint registry, which LightMac does not write",
        "exec": "runs mod programs; LightMac has no mods",
    ]

    static func run(_ rule: Rule, config: ExpansionConfig, options: ScanOptions, home: String, isolated: Bool) -> Expansion {
        guard let provider = rule.provider.flatMap({ registry[$0] }) else { return Expansion() }
        return provider.run(rule, config, options, home, isolated)
    }

    // MARK: Shared helpers

    /// An item that is not a path on disk. It is never above `review`, so no plan removes it by
    /// moving files: its owner's own command is the way, shown in `rebuild`.
    static func virtualItem(
        _ rule: Rule, path: String, name: String, bytes: UInt64, files: UInt64 = 0, tier: Tier, cost: Cost,
        reasons: [String], command: String?, now: Int64
    ) -> Item {
        var m = Measure()
        m.bytes = bytes
        m.files = files
        return Item(
            path: path, rule: rule.id, name: name, group: rule.group ?? "", bucket: rule.bucket, cost: cost,
            tier: max(tier, .review), reasons: reasons, rebuild: command ?? rule.rebuild, measure: m)
    }

    /// Parses sizes the tools print: `1.2GB`, `512MB`, `13.5kB`, `0B`, `4.2 GiB`. Docker and Homebrew
    /// use powers of 1000 for KB/MB/GB; KiB/MiB/GiB are powers of 1024.
    static func parseSize(_ s: String) -> UInt64 {
        let t = s.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
        guard let i = t.firstIndex(where: { $0.isLetter }) else { return UInt64(Double(t) ?? 0) }
        let n = Double(t[..<i]) ?? 0
        let mult: Double
        switch t[i...].uppercased() {
        case "B", "": mult = 1
        case "KB": mult = 1e3
        case "MB": mult = 1e6
        case "GB": mult = 1e9
        case "TB": mult = 1e12
        case "KIB": mult = 1024
        case "MIB": mult = 1024 * 1024
        case "GIB": mult = 1024 * 1024 * 1024
        default: mult = 1
        }
        return UInt64(max(0, n * mult))
    }
}

struct Provider: Sendable {
    var tiers: ProviderTiers
    var traits: ProviderTraits = []
    var run: @Sendable (Rule, ExpansionConfig, ScanOptions, _ home: String, _ isolated: Bool) -> Expansion

    init(
        tiers: ProviderTiers, traits: ProviderTraits = [],
        run: @escaping @Sendable (Rule, ExpansionConfig, ScanOptions, _ home: String, _ isolated: Bool) -> Expansion
    ) {
        self.tiers = tiers
        self.traits = traits
        self.run = run
    }
}

/// What the general checks must know of a provider's finds.
struct ProviderTraits: OptionSet, Sendable {
    let rawValue: Int
    /// Its check proves more than a plain path rule naming the same path (`Scanner.dedupe`), and its finds may be outside
    /// the home folder (`KeepSafe.passesOutsideHome`).
    static let provesItself = ProviderTraits(rawValue: 1 << 0)
    /// What it offers may hold the user's own files (a simulator's apps and photos): `KeepSafe.providerFoundUserData`.
    static let mayHoldUserData = ProviderTraits(rawValue: 1 << 1)
    /// Lists a tool's versions in one folder, so the Fresh Mac check can ask it about toolchains (`Fresh.Toolchains`).
    static let listsVersions = ProviderTraits(rawValue: 1 << 2)
}

extension Rule {
    /// What the general checks must know of this rule's provider; none for any other rule.
    var providerTraits: ProviderTraits { provider.flatMap { Providers.registry[$0]?.traits } ?? [] }
}

/// How a provider changes its rule's own tier call (`Providers.tiers`).
public struct ProviderTiers: Sendable, Equatable {
    public enum Effect: Sendable, Equatable {
        case ruleDecides
        /// The provider gives every item its tier itself; this is the lowest it gives.
        case sets(Tier)
        /// The rule's call stands, but some items go as low as this.
        case mayLower(Tier)
        /// Never below this, whatever the rule says.
        case atLeast(Tier)
    }
    public var effect: Effect
    /// When an item goes lower than the rule's own call, in a sentence for the safety page.
    public var when: String?
    public var places: [String] = []

    static let ruleDecides = ProviderTiers(effect: .ruleDecides)
    static func sets(lowest: Tier, when: String? = nil, places: [String] = []) -> ProviderTiers {
        ProviderTiers(effect: .sets(lowest), when: when, places: places)
    }
    static func mayLower(to t: Tier, when: String) -> ProviderTiers { ProviderTiers(effect: .mayLower(t), when: when) }
    static func atLeast(_ t: Tier) -> ProviderTiers { ProviderTiers(effect: .atLeast(t)) }
}
