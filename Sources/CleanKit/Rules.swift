import Foundation
import TOMLDecoder

/// A value in a rule's `params` table: provider settings such as `params.keep = 2`.
public enum ParamValue: Decodable, Sendable, Equatable {
    case string(String), int(Int), bool(Bool), list([String])

    public init(from decoder: Decoder) throws {
        // A TOML array is not a single value to the decoder: it is read as an unkeyed list.
        if let c = try? decoder.singleValueContainer() {
            if let v = try? c.decode(Bool.self) { self = .bool(v); return }
            if let v = try? c.decode(Int.self) { self = .int(v); return }
            if let v = try? c.decode(String.self) { self = .string(v); return }
        }
        var list = try decoder.unkeyedContainer()
        var out: [String] = []
        while !list.isAtEnd { out.append(try list.decode(String.self)) }
        self = .list(out)
    }
}

/// A rule names something on disk, says what it is and what removing it costs.
/// The TOML schema is that of `Rules/poo` (see NOTICE), so those files load as they are.
public struct Rule: Decodable, Sendable {
    public enum Kind: String, Decodable, Sendable { case path, artifact, provider, process, terminal, url }

    public var id: String
    public var name: String
    public var bucket: String
    public var group: String?
    public var kind: Kind
    public var description: String?
    public var recommend: String?
    public var tags: [String]?
    public var stacks: [String]?
    public var paths: [String]?
    public var each: Bool?
    public var files: Bool?
    public var extensions: [String]?
    public var exclude: [String]?
    public var cost: Cost
    public var tier: Tier?
    public var rebuild: String?
    public var warm_days: Int?
    public var idle_days: Int?
    public var min_age_days: Int?
    public var running_apps: [String]?
    public var enabled: Bool?
    public var system: Bool?

    // artifact rules: a build folder is matched by its own name and what sits around it.
    public var names: [String]?
    public var parent_any: [String]?
    public var parent_all: [String]?
    public var parent_none: [String]?
    public var children_any: [String]?
    public var children_all: [String]?
    public var children_none: [String]?
    public var path_contains: [String]?
    public var path_excludes: [String]?
    /// Files inside the folder that must start with this text.
    public var contains: [String: String]?
    /// Only match when git ignores the folder (for generic names like `dist` or `build`).
    public var ignored: Bool?

    // provider rules: code, not paths, finds the items.
    public var provider: String?
    public var params: [String: ParamValue]?
    public var action: String?
    public var min_bytes: Int?
    public var report_only: Bool?

    /// Where the rule came from upstream, for ported rules: `upstream:<file>:<line>`.
    public var provenance: String?
    /// Why we believe the rule is safe: what was checked, when, and where (`[rule.verification]`). Optional.
    public var verification: Verification?
    public var source: String = ""
    public var pack: String = ""

    enum CodingKeys: String, CodingKey {
        case id, name, bucket, group, kind, description, recommend, tags, stacks, paths, each, files, extensions, exclude
        case cost, tier, rebuild, warm_days, idle_days, min_age_days, running_apps, enabled, system
        case names, parent_any, parent_all, parent_none, children_any, children_all, children_none
        case path_contains, path_excludes, contains, ignored
        case provider, params, action, min_bytes, report_only
        case provenance = "source"
        case verification
    }

    public func param(_ key: String) -> ParamValue? { params?[key] }
    public func paramString(_ key: String) -> String? {
        if case .string(let s)? = param(key) { return s }
        return nil
    }
    public func paramInt(_ key: String) -> Int? {
        if case .int(let n)? = param(key) { return n }
        return nil
    }
    /// A list parameter. A single string counts as a list of one.
    public func paramList(_ key: String) -> [String] {
        switch param(key) {
        case .list(let l)?: return l
        case .string(let s)?: return [s]
        default: return []
        }
    }
}

/// A rule's evidence, written in its file as
///
///     [rule.verification]
///     evidence = "What the tool's own source or docs say about the folder."
///     checked = "2026-12-11"
///     reference = "https://..."
///
/// `clm explain` prints it. A table with no evidence, a date that is not YYYY-MM-DD, or a reference that is
/// not an https link is a load problem: evidence nobody can follow up is not evidence.
public struct Verification: Decodable, Sendable, Equatable {
    public var evidence: String
    /// The day someone last checked the evidence, YYYY-MM-DD. A string: TOML's own date type is not read.
    public var checked: String
    public var reference: String?

    enum CodingKeys: String, CodingKey { case evidence, checked, reference }

    /// A missing or mistyped field reads as empty and becomes a load problem for this table alone: it must never cost
    /// the rest of the file.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        evidence = ((try? c.decodeIfPresent(String.self, forKey: .evidence)) ?? nil) ?? ""
        checked = ((try? c.decodeIfPresent(String.self, forKey: .checked)) ?? nil) ?? ""
        reference = (try? c.decodeIfPresent(String.self, forKey: .reference)) ?? nil
        if reference == nil, c.contains(.reference) { reference = "" }
    }

    public init(evidence: String, checked: String, reference: String? = nil) {
        self.evidence = evidence
        self.checked = checked
        self.reference = reference
    }

    var problem: String? {
        if evidence.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "verification has no evidence" }
        if Self.day(checked) == nil { return "verification.checked must be a date written YYYY-MM-DD, not \"\(checked)\"" }
        if let reference, URL(string: reference)?.scheme != "https" || URL(string: reference)?.host == nil {
            return "verification.reference must be an https link, not \"\(reference)\""
        }
        return nil
    }

    /// The date, when `text` is a real day written YYYY-MM-DD.
    static func day(_ text: String) -> Date? {
        guard text.utf8.count == 10 else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        f.isLenient = false
        return f.date(from: text).flatMap { f.string(from: $0) == text ? $0 : nil }
    }
}

private struct RuleFile: Decodable {
    var rule: [Rule]?
    var bucket: [BucketFile]?
}

/// A `[[bucket]]` table: only what changes what may be cleaned is read.
private struct BucketFile: Decodable {
    var id: String
    /// The imported rules: "Every rule in a report-only bucket is report-only: shown and sized, never in plans, refused by clean."
    var report_only: Bool?
}

public struct Catalog: Sendable {
    public var rules: [Rule]
    public var problems: [String]
    /// How artifact and provider rules look around the machine (roots, commands). Not part of the rule files.
    public var expansion = ExpansionConfig()

    public init(rules: [Rule], problems: [String] = []) {
        self.rules = rules
        self.problems = problems
    }

    /// Loads every `*.toml` under `dir`, then every rule pack folder inside it (`poo` first, the
    /// rest by name), so `Rules/` loads whole and `Rules/poo` still loads alone.
    public static func load(from dir: URL) -> Catalog {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else {
            return Catalog(rules: [], problems: ["cannot read \(dir.path)"])
        }
        var rules: [Rule] = [], problems: [String] = [], seen = Set<String>(), reportOnly = Set<String>()
        func loadFiles(in folder: URL, pack: String, prefix: String) {
            guard let files = try? fm.contentsOfDirectory(atPath: folder.path) else {
                problems.append("cannot read \(folder.path)")
                return
            }
            for name in files.sorted() where name.hasSuffix(".toml") {
                let url = folder.appendingPathComponent(name)
                do {
                    let data = try Data(contentsOf: url)
                    let file = try TOMLDecoder().decode(RuleFile.self, from: data)
                    for b in file.bucket ?? [] where b.report_only == true { reportOnly.insert(b.id) }
                    for var r in file.rule ?? [] {
                        r.source = prefix + name
                        r.pack = pack
                        if !seen.insert(r.id).inserted { problems.append("\(prefix + name): duplicate rule id \(r.id)"); continue }
                        if let why = r.problem { problems.append("\(prefix + name): rule \(r.id): \(why)"); continue }
                        // Bad evidence costs the evidence, not the rule: what the rule cleans does not depend on it.
                        if let why = r.verification?.problem {
                            problems.append("\(prefix + name): rule \(r.id): \(why)")
                            r.verification = nil
                        }
                        rules.append(r)
                    }
                } catch {
                    problems.append("\(prefix + name): \(error)")
                }
            }
        }
        loadFiles(in: dir, pack: dir.lastPathComponent, prefix: "")
        let packs = names.filter { !$0.hasPrefix(".") && Paths.isDir(dir.appendingPathComponent($0).path) }
            .sorted { ($0 == "poo" ? "" : $0) < ($1 == "poo" ? "" : $1) }
        for p in packs { loadFiles(in: dir.appendingPathComponent(p), pack: p, prefix: p + "/") }
        // A report-only bucket makes its rules report-only, wherever the bucket or the rule is declared. Only ever set,
        // never cleared: a rule cannot opt out of its bucket.
        for i in rules.indices where reportOnly.contains(rules[i].bucket) { rules[i].report_only = true }
        return Catalog(rules: rules, problems: problems)
    }

    public var enabled: [Rule] { rules.filter { $0.enabled ?? true } }

    /// The providers that have code behind them. A provider rule naming another one loads but finds nothing.
    public static var implementedProviders: Set<String> { Providers.implemented }

    public func counts(by key: (Rule) -> String) -> [(key: String, count: Int)] {
        var n: [String: Int] = [:]
        for r in rules { n[key(r), default: 0] += 1 }
        return n.sorted { $0.key < $1.key }.map { (key: $0.key, count: $0.value) }
    }
}

extension Rule {
    /// Why a rule can never match anything, or nil. A rule that cannot work is a load problem,
    /// not a silent no-op.
    var problem: String? {
        switch kind {
        case .artifact where (names ?? []).isEmpty: return "artifact rule has no names"
        case .provider where (provider ?? "").isEmpty: return "provider rule has no provider"
        case .path where (paths ?? []).isEmpty: return "path rule has no paths"
        default: return nil
        }
    }
}
