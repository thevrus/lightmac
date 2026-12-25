import Darwin
import Dispatch
import Foundation

// Rule expansion: how `artifact` and `provider` rules become scan candidates. `path` rules are
// expanded in Scanner.swift; everything else the rules can say lives here and in
// Artifacts.swift and Providers/, so Scanner and Walker stay about walking.

struct Expansion: Sendable {
    var candidates: [Scanner.Candidate] = []
    /// Things with no path on disk (Docker's build cache, Homebrew's old versions): already sized.
    var items: [Item] = []
    /// Project and git facts to save with the index. Nil when this expansion did not look for projects.
    var artifactCache: Artifacts.Cache?
}

extension Scanner {
    /// Runs every enabled artifact and provider rule. Read-only; with `CLM_ISOLATED=1` nothing
    /// outside `CLM_HOME` is read and no tool runs.
    func expand(
        progress: (@Sendable (ScanProgress) -> Void)? = nil, prep: MeasurePrep? = nil, replayed: JournalChanges? = nil,
        replayFailed: Bool = false
    ) -> Expansion {
        let rules = catalog.enabled
        let cfg = catalog.expansion
        let isolated = Paths.isolated, home = self.home
        let artifactRules = rules.filter { $0.kind == .artifact }
        let providerRules = rules.filter { $0.kind == .provider }
        // The walk of project roots and each provider are independent: run them side by side.
        let o = options
        progress?(ScanProgress(stage: .searching, foldersRead: 0, bytesFound: 0))
        let trace = Trace()
        let roots = cfg.existingRoots(home: home, isolated: isolated)
        let plan = artifactReuse(
            roots: roots, rules: artifactRules, depth: cfg.maxDepth, prep: prep, replayed: replayed, replayFailed: replayFailed)
        if Trace.enabled {
            let reused = plan.kept.reduce(0) { $0 + $1.projects.count }
            let line = "         projects: \(plan.full.count) roots walked whole, \(plan.walks.count) folders again, \(reused) reused\n"
            FileHandle.standardError.write(Data(line.utf8))
        }
        var results = [Expansion](repeating: Expansion(), count: providerRules.count)
        var artifacts = Expansion()
        results.withUnsafeMutableBufferPointer { out in
            let out = SendableBuffer(out)
            let providers = DispatchGroup()
            DispatchQueue.global(qos: .userInitiated).async(group: providers) {
                DispatchQueue.concurrentPerform(iterations: providerRules.count) { i in
                    out.value[i] = Providers.run(providerRules[i], config: cfg, options: o, home: home, isolated: isolated)
                }
            }
            // Here and not as one more provider: its own `concurrentPerform` inside another one
            // got about two threads on a ten-core Mac.
            let found = Artifacts.search(
                rules: artifactRules, config: cfg, options: o, home: home, isolated: isolated, progress: progress, roots: plan.full)
            let partial = Artifacts.refresh(
                plan.walks, rules: artifactRules, config: cfg, options: o, isolated: isolated, unchanged: plan.unchanged,
                progress: progress)
            // In path order whichever way they were found, so a rescan lists them as a full scan does.
            artifacts.candidates = (found.candidates + partial.candidates + Artifacts.restore(plan.kept, rules: artifactRules, options: o))
                .sorted { $0.path < $1.path }
            if !artifactRules.isEmpty {
                artifacts.artifactCache = Artifacts.mergedCache(
                    kept: plan.kept, partial: partial.cache.trees, full: found.cache.trees,
                    rules: Artifacts.rulesFingerprint(artifactRules), depth: cfg.maxDepth,
                    env: Artifacts.envStamp(isolated: isolated))
            }
            trace.mark("projects")
            providers.wait()
            trace.mark("providers")
        }
        return ([artifacts] + results).reduce(into: Expansion()) {
            $0.candidates += $1.candidates
            $0.items += $1.items
            if $0.artifactCache == nil { $0.artifactCache = $1.artifactCache }
        }
    }

    /// Which projects to walk again, from the one journal replay the scan already did.
    func artifactReuse(
        roots: [String], rules: [Rule], depth: Int, prep: MeasurePrep?, replayed: JournalChanges?, replayFailed: Bool
    ) -> Artifacts.Partial {
        let everything = Artifacts.Partial(full: roots, kept: [], walks: [])
        guard !replayFailed, var changes = replayed, !changes.lost, !changes.overflow, !roots.isEmpty, !rules.isEmpty,
            let saved = prep?.old?.artifacts, saved.rules == Artifacts.rulesFingerprint(rules), saved.depth == depth,
            saved.env == Artifacts.envStamp(isolated: Paths.isolated)
        else { return everything }
        // The scan's own index and marker: written by every scan, never a project.
        changes.folders = changes.folders.filter { !options.index.isOwnFolder($0) }
        changes.rescan = changes.rescan.filter { !options.index.isOwnFolder($0) }
        return Artifacts.schedule(roots: roots, saved: saved, changes: changes)
    }

    /// The report line for one measured candidate: the rule's own tier call, then whatever the
    /// expansion that found it knows (a project with uncommitted work, a nested repository).
    func item(for c: Candidate, measure m: Measure, running: Set<String>) -> Item {
        var aged = m
        aged.newest = max(m.newest, c.verdict?.usedAt ?? 0)
        var (tier, reasons) = classify(c.rule, aged, running: running)
        if let v = c.verdict { (tier, reasons) = v.apply(to: (tier, reasons)) }
        // Held by one running app only: the same call without it says what quitting that app would let go.
        var hold: AppHold?
        if let apps = c.rule.running_apps?.filter(running.contains), apps.count == 1 {
            var without = classify(c.rule, aged, running: [])
            if let v = c.verdict { without = v.apply(to: without) }
            hold = AppHold(app: apps[0], tier: without.0)
        }
        var item = Item(
            path: c.path, rule: c.rule.id, name: c.verdict?.label ?? c.rule.name, group: c.verdict?.group ?? c.rule.group ?? "",
            bucket: c.rule.bucket, cost: c.verdict?.cost ?? c.rule.cost, tier: tier, reasons: reasons,
            // The rule's way back does not cover what the finder says nothing brings back.
            rebuild: c.verdict?.cost == .data ? nil : c.rule.rebuild ?? c.rule.traits.wayBack, measure: m, appHold: hold)
        item.projectHold = c.verdict?.neverTick
        return item
    }
}

extension Scanner {
    /// Whether a candidate must be kept whatever its age says: cleaning a folder that holds it
    /// would move it too.
    /// `running` nil: the list of open apps could not be read, so any rule that names one counts as open.
    static func mustKeep(_ c: Candidate, running: Set<String>?) -> Bool {
        let floor = max(c.verdict?.floor ?? .junk, c.verdict?.tier ?? .junk, c.rule.tier ?? .junk)
        return floor >= .hot || c.rule.cost == .data || c.rule.report_only == true || appMayBeOpen(c.rule, running: running)
    }

    /// Whether an app the rule names is open, or may be: nil `running` is a list that could not be read.
    static func appMayBeOpen(_ rule: Rule, running: Set<String>?) -> Bool {
        guard let apps = rule.running_apps, !apps.isEmpty else { return false }
        return running.map { r in apps.contains(where: r.contains) } ?? true
    }

    /// A folder that holds an item which must be kept is raised to review: cleaning the folder
    /// would move what is inside it. The inner item is still reported on its own.
    static func guardParents(_ found: [Candidate], running: Set<String>?) -> [Candidate] {
        var out = found
        let key = found.map { $0.path.replacingOccurrences(of: "/", with: "\u{1}") }
        let order = found.indices.sorted { key[$0] < key[$1] }
        var stack: [Int] = []
        for i in order {
            while let top = stack.last, !found[i].path.hasPrefix(found[top].path + "/") { stack.removeLast() }
            if mustKeep(found[i], running: running) {
                let name = (found[i].path as NSString).lastPathComponent
                // Every folder above is marked, even one held already (`review` ranks above `hot`): no later pass may
                // lift its hold.
                for p in stack {
                    var v = out[p].verdict ?? Verdict()
                    if !mustKeep(out[p], running: running), (v.floor ?? .junk) < .review {
                        v.floor = .review
                        v.reasons.insert("holds \(name), which must be kept: cleaning this would move it", at: 0)
                    }
                    v.guarded = true
                    out[p].verdict = v
                }
            }
            stack.append(i)
        }
        return out
    }
}
