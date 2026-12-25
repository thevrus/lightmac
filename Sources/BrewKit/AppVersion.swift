import Foundation

public struct BundleVersions: Sendable, Equatable {
    /// `CFBundleShortVersionString`, the one people see.
    public var short: String?
    /// `CFBundleVersion`, the build number.
    public var build: String?
    public init(short: String?, build: String?) {
        self.short = short
        self.build = build
    }
}

/// Compares an app on disk with a version Homebrew lists.
///
/// A wrong "update available" is worse than a missed one, so the answer is `outdated` only when
/// the numbers prove it. Anything written in two different ways is `unknown`, and is never listed.
public enum AppVersion {
    public enum Verdict: Sendable, Equatable { case outdated, current, unknown }

    /// `cask` is a cask version: `1.2.3`, `1.2,345` (version, then build or download id), `latest`.
    public static func verdict(installed: BundleVersions, cask: String) -> Verdict {
        let cask = cask.trimmingCharacters(in: .whitespaces)
        guard cask.lowercased() != "latest" else { return .unknown }
        let short = meaningful(installed.short), build = meaningful(installed.build)
        guard short != nil || build != nil else { return .unknown }

        var same = [short, build].compactMap(\.self)
        if let short, let build { same += [",", "-"].map { short + $0 + build } + ["\(short) (\(build))"] }
        if same.contains(cask) { return .current }
        // "1.0 (1)" is what an app says when its maker never sets a version.
        if isTemplate(short), isTemplate(build) { return .unknown }

        let parts = cask.split(separator: ",").map(String.init)
        guard let first = parts.first else { return .unknown }
        var listed = Parsed(first)
        var listedBuilds = Array(parts.dropFirst())
        guard !listed.numbers.isEmpty else { return .unknown }
        let s = Parsed(short ?? ""), b = Parsed(build ?? "")
        // `2.61-2057`: version and build in one, when the app keeps them apart.
        if s.suffix.isEmpty, let n = listed.numericSuffix {
            listedBuilds.insert(n, at: 0)
            listed.suffix = ""
        }

        guard !s.numbers.isEmpty else {
            // Only a build to go by: it must be numbered like a version, and like this one.
            let alike = b.numbers.count > 1 && b.numbers.count == listed.numbers.count && b.numbers[0] == listed.numbers[0]
            return alike ? compare(b, listed) : .unknown
        }
        if listed.numbers.count == 1, s.numbers.count > 1 {
            // A lone number is a build number, not a version.
            return b.isPlain && sameScale(b.numbers, listed.numbers) ? compare(b, listed) : .unknown
        }
        if s.numbers[0] != listed.numbers[0], b.numbers.count > 1, b.numbers.count == listed.numbers.count,
            b.numbers[0] == listed.numbers[0]
        {
            // The app's build follows the cask's numbering and its short version does not.
            return compare(b, listed)
        }
        switch order(s.numbers, listed.numbers) {
        case .same where !listedBuilds.isEmpty && s.suffix == listed.suffix:
            return buildVerdict(installed: b.withoutProductCode, listed: listedBuilds)
        case .undecided:
            // `7.2.5` on disk, `7.2.5.90525` listed: the build is the whole version, or the missing
            // end of it, or we cannot tell.
            if b.numbers.count == listed.numbers.count, b.numbers.starts(with: s.numbers) { return compare(b, listed) }
            let missing = Array(listed.numbers.dropFirst(s.numbers.count))
            // `2026.1 (1)` against `2026.1.1`: a short number is a patch level, not a build.
            guard b.isPlain, let first = missing.first, first.count >= 3, sameScale(b.numbers, missing) else { return .unknown }
            return compare(Parsed(numbers: s.numbers + b.numbers, suffix: ""), listed)
        default:
            return compare(s, listed)
        }
    }

    /// What to show for each side: the plain version, with the build only when the versions are the same.
    static func display(installed: BundleVersions, cask: String) -> (installed: String, available: String) {
        let parts = cask.split(separator: ",").map(String.init)
        let main = parts.first ?? cask
        let short = installed.short ?? installed.build ?? ""
        guard order(Parsed(short).numbers, Parsed(main).numbers) == .same, parts.count > 1, let build = installed.build else {
            return (short, main)
        }
        return ("\(short) (\(build))", "\(main) (\(parts[1]))")
    }

    /// The same for two cask versions, when the version on disk says nothing useful.
    static func display(recorded: String, cask: String) -> (installed: String, available: String) {
        let a = recorded.split(separator: ",").first.map(String.init) ?? recorded
        let b = cask.split(separator: ",").first.map(String.init) ?? cask
        return a == b ? (recorded, cask) : (a, b)
    }

    /// Whether the app on disk is past the version Homebrew recorded for it: it updated itself, so
    /// what Homebrew concludes from that record is no longer about this copy.
    static func isPast(_ installed: BundleVersions, recorded: String) -> Bool {
        let main = recorded.split(separator: ",").first.map(String.init) ?? recorded
        let onDisk = Parsed(meaningful(installed.short) ?? "").numbers
        return !onDisk.isEmpty && order(onDisk, Parsed(main).numbers) == .newer
    }

    // MARK: - Parts

    /// Leading dotted numbers and whatever follows them. Numbers stay text: builds such as
    /// `202608231648` or longer must not overflow.
    struct Parsed: Equatable {
        var numbers: [String]
        var suffix: String

        init(numbers: [String], suffix: String) {
            self.numbers = numbers
            self.suffix = suffix
        }

        init(_ text: String) {
            var t = Substring(text.trimmingCharacters(in: .whitespaces).lowercased())
            if t.hasSuffix(")"), let open = t.lastIndex(of: "("), open != t.startIndex { t = t[..<open] }
            while t.last?.isWhitespace == true { t.removeLast() }
            for p in ["version ", "v"] where t.hasPrefix(p) && t.dropFirst(p.count).first.map(Self.isDigit) == true {
                t = t.dropFirst(p.count)
                break
            }
            numbers = []
            while let c = t.first, Self.isDigit(c) {
                let run = t.prefix(while: Self.isDigit)
                let bare = run.drop { $0 == "0" }
                numbers.append(bare.isEmpty ? "0" : String(bare))
                t = t.dropFirst(run.count)
                guard t.first == ".", t.dropFirst().first.map(Self.isDigit) == true else { break }
                t = t.dropFirst()
            }
            suffix = String(t)
        }

        static func isDigit(_ c: Character) -> Bool { c.isASCII && c.isNumber }

        var isPlain: Bool { !numbers.isEmpty && suffix.isEmpty }

        /// `-2057` → `2057`.
        var numericSuffix: String? {
            guard let c = suffix.first, "-_".contains(c) else { return nil }
            let rest = suffix.dropFirst()
            return !rest.isEmpty && rest.allSatisfy(Self.isDigit) ? String(rest) : nil
        }

        /// JetBrains writes `IU-243.22562.218`; the cask lists only the numbers.
        var withoutProductCode: Parsed {
            guard numbers.isEmpty, let dash = suffix.firstIndex(of: "-"), suffix[..<dash].allSatisfy(\.isLetter) else { return self }
            return Parsed(String(suffix[suffix.index(after: dash)...]))
        }
    }

    private enum Order { case older, same, newer, undecided }

    /// `undecided` when one is the start of the other (`1.2` and `1.2.4`): the shorter one may
    /// only be shortened. Trailing zeros do not count (`2.0` is `2.0.0`).
    private static func order(_ a: [String], _ b: [String]) -> Order {
        for (x, y) in zip(a, b) where x != y { return less(x, y) ? .older : .newer }
        let rest = a.count > b.count ? a.dropFirst(b.count) : b.dropFirst(a.count)
        return rest.allSatisfy { $0 == "0" } ? .same : .undecided
    }

    private static func less(_ a: String, _ b: String) -> Bool { a.count == b.count ? a < b : a.count < b.count }

    private static func compare(_ installed: Parsed, _ listed: Parsed) -> Verdict {
        switch order(installed.numbers, listed.numbers) {
        case .newer: .current
        case .undecided: .unknown
        // `5.1` against `2026.1`: two numberings, not an update.
        case .older: installed.numbers[0].count <= 3 && listed.numbers[0].count >= 4 ? .unknown : .outdated
        case .same: compareSuffixes(installed.suffix, listed.suffix)
        }
    }

    private static let testWords: Set<String> = ["alpha", "a", "beta", "b", "rc", "pre", "preview", "eap"]
    private static let channelWords = testWords.union(["nightly", "dev", "canary", "snapshot", "build", "r"])

    /// Same numbers: a test build of a version is older than the version itself, and two builds of
    /// one channel are ordered by their numbers. Other endings (`-arm64`, a commit) prove nothing.
    private static func compareSuffixes(_ installed: String, _ listed: String) -> Verdict {
        if installed == listed { return .current }
        let a = tokens(installed), b = tokens(listed)
        // A lone letter (`1.10.0b`) is often a corrected release, not a beta; `2.0b3` is a beta.
        func isTest(_ t: (words: [String], numbers: [String])) -> Bool {
            t.words.first.map { testWords.contains($0) && ($0.count > 1 || !t.numbers.isEmpty) } == true
        }
        if listed.isEmpty { return isTest(a) ? .outdated : .unknown }
        if installed.isEmpty { return isTest(b) ? .current : .unknown }
        guard a.words == b.words, a.words.allSatisfy(channelWords.contains), !a.numbers.isEmpty, !b.numbers.isEmpty else { return .unknown }
        return order(a.numbers, b.numbers) == .older ? .outdated : .current
    }

    private static func tokens(_ suffix: String) -> (words: [String], numbers: [String]) {
        var words: [String] = [], numbers: [String] = []
        var rest = suffix[...]
        while let c = rest.first {
            if Parsed.isDigit(c) {
                let run = rest.prefix(while: Parsed.isDigit)
                let bare = run.drop { $0 == "0" }
                numbers.append(bare.isEmpty ? "0" : String(bare))
                rest = rest.dropFirst(run.count)
            } else if c.isLetter {
                let run = rest.prefix(while: \.isLetter)
                words.append(String(run))
                rest = rest.dropFirst(run.count)
            } else {
                rest = rest.dropFirst()
            }
        }
        return (words, numbers)
    }

    /// Same version, so only the build can differ. The part after the comma may also be a download
    /// id, and a number that does not look like the app's build could be either: no answer then. A
    /// commit or other text is no build at all, and the versions are the same.
    private static func buildVerdict(installed: Parsed, listed: [String]) -> Verdict {
        let numbered = listed.map { Parsed($0) }.filter(\.isPlain)
        guard !numbered.isEmpty else { return .current }
        let builds = numbered.filter { installed.isPlain && sameScale(installed.numbers, $0.numbers) }
        guard !builds.isEmpty else { return .unknown }
        return builds.allSatisfy { order(installed.numbers, $0.numbers) == .older } ? .outdated : .current
    }

    /// As many numbers, and first numbers as long and starting with the same digit.
    private static func sameScale(_ a: [String], _ b: [String]) -> Bool {
        a.count == b.count && a.first?.count == b.first?.count && a.first?.first == b.first?.first
    }

    private static func meaningful(_ version: String?) -> String? {
        guard let v = version?.trimmingCharacters(in: .whitespaces), !v.isEmpty, !["0", "0.0", "0.0.0"].contains(v) else { return nil }
        return v
    }

    private static func isTemplate(_ version: String?) -> Bool { version.map { ["1", "1.0", "1.0.0"].contains($0) } ?? true }
}
