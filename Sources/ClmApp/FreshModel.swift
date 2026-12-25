import CleanKit
import Foundation
import Observation

/// Fresh Mac: how far this Mac is from a clean install. A report only; nothing here moves anything.
@MainActor @Observable
final class FreshModel {
    struct Group: Identifiable {
        var id: FreshKind { kind }
        var kind: FreshKind
        var findings: [FreshFinding]
        var bytes: UInt64 { findings.reduce(0) { $0 + $1.bytes } }
    }

    enum Phase { case idle, loading, loaded, unavailable }

    private(set) var phase: Phase = .idle
    private(set) var findings: [FreshFinding] = []
    /// The one number: certain and likely findings nothing owns. Guesses and AI models are never in it.
    private(set) var score: FreshScore?

    private let services: Services
    init(services: Services) { self.services = services }

    var groups: [Group] {
        Dictionary(grouping: findings.filter { $0.owner == .none && $0.kind != .aiModel && $0.confidence != .possible }, by: \.kind)
            .map { Group(kind: $0.key, findings: $0.value.sorted { $0.bytes > $1.bytes }) }
            .sorted { $0.bytes > $1.bytes }
    }

    /// Nothing seems to own them, but only a name says so: "you might check".
    var guesses: [FreshFinding] {
        findings.filter { $0.owner == .none && $0.kind != .aiModel && $0.confidence == .possible }.sorted { $0.bytes > $1.bytes }
    }

    /// Listed with their size, never counted: models are the user's call.
    var aiModels: [FreshFinding] { findings.filter { $0.kind == .aiModel }.sorted { $0.bytes > $1.bytes } }

    /// The score with its biggest sure findings, for Ask. Nil until the findings are read.
    var summary: FreshSummary? {
        guard phase == .loaded, let score else { return nil }
        return FreshSummary(score: score, top: Array(groups.flatMap(\.findings).sorted { $0.bytes > $1.bytes }.prefix(5)))
    }

    func load() async {
        guard phase == .idle else { return }
        // Without every rule, folders a tool owns would count as owned by nothing.
        guard services.rulesProblem == nil, let finder = services.fresh else {
            phase = .unavailable
            return
        }
        phase = .loading
        let found = await Task.detached { await finder.findings() }.value
        findings = found
        score = finder.score(found)
        phase = .loaded
    }

    /// The ignore list changed: drop what it hides, and count again.
    func applyIgnores(_ list: IgnoreList) {
        guard phase == .loaded, let finder = services.fresh else { return }
        findings = list.apply(findings)
        score = finder.score(findings)
    }

    func reload() async {
        guard phase != .loading else { return }
        phase = .idle
        await load()
    }
}

extension FreshKind {
    var title: String {
        switch self {
        case .appLeftover: L10n.t("Left behind by deleted apps")
        case .launchItem: L10n.t("Background items")
        case .loginItem: L10n.t("Login Items")
        case .toolchain: L10n.t("Old programming tools")
        case .dotfile: L10n.t("Settings files of old tools")
        case .aiModel: L10n.t("AI models")
        case .other: L10n.t("Other")
        }
    }
}
