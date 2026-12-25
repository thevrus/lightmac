// Ported from another project (NOTICE, GPL-3.0),
// reduced to what our contract needs: evidence ranks, names, identifiers and rival apps.
import CleanKit
import Foundation

/// The kind of folder an item was found in; it decides how a file name becomes a key.
enum Kind: String, Sendable, CaseIterable {
    case support, caches, preferences, byHost, containers, groupContainers, savedState, logs, httpStorages, webKit, cookies
    case launchAgents, launchDaemons, applicationScripts, helpers
    /// `~/Library/Logs/DiagnosticReports`: one file per crash, named for the process that crashed.
    case crashReports
    /// A Finder alias in an Applications folder that opens the app.
    case aliases

    var isLaunchJob: Bool { self == .launchAgents || self == .launchDaemons }

    /// Folders where a maker keeps one folder for all its apps (`Application Support/Google/Chrome`).
    var holdsVendorFolders: Bool { self == .support || self == .caches || self == .logs || self == .httpStorages || self == .preferences }

    /// Only a GUI app makes these, so an orphan here is more surely an app's.
    var onlyApps: Bool { self == .containers || self == .savedState || self == .applicationScripts }

    /// What a leftover found right inside this folder is, in a person's words.
    var leftoverKind: LeftoverKind {
        switch self {
        case .support: .savedData
        case .caches: .caches
        case .preferences, .byHost: .settings
        case .containers, .groupContainers: .containers
        case .savedState: .openWindows
        case .logs, .crashReports: .logs
        case .httpStorages, .webKit, .cookies: .webData
        case .launchAgents: .startsAtLogin
        case .launchDaemons: .startsWithMac
        case .applicationScripts: .scripts
        case .helpers: .helperTool
        case .aliases: .alias
        }
    }
}

struct Evidence: Sendable {
    enum Family { case identifier, name, maker }
    var reason: String
    var confidence: Confidence
    var rank: Int
    var family: Family
}

struct Candidate {
    let key: String
    let normalized: String
    let withoutVersion: String?
    /// Apple's own name. Only an Apple app may claim it.
    let isApple: Bool

    init(_ key: String) {
        self.key = key.lowercased()
        normalized = Naming.normalized(key)
        withoutVersion = Naming.withoutAttachedVersion(key).map(Naming.normalized)
        isApple = Self.isApples(key) || Naming.macOSNames.contains(normalized)
    }

    /// Apple's own names, also behind a team ID or a group word, in any order:
    /// `74J34U3R6X.com.apple.iWork`, `243LU875E5.groups.com.apple.podcasts`, `systemgroup.com.apple.x`.
    static func isApples(_ name: String) -> Bool {
        var k = Substring(name)
        while true {
            if let t = Identifier.teamScoped(String(k)) {
                k = Substring(t.rest)
            } else if let word = ["group.", "groups.", "systemgroup."].first(where: { k.lowercased().hasPrefix($0) }) {
                k = k.dropFirst(word.count)
            } else {
                break
            }
        }
        let rest = k.lowercased()
        return rest == "com.apple"
            || ["com.apple.", Profile.appleTeam + ".", "is.workflow.", "tvappservices."].contains(where: rest.hasPrefix)
    }

    static func key(_ fileName: String, kind: Kind) -> String {
        func cut(_ s: String) -> String {
            fileName.lowercased().hasSuffix(s) && fileName.count > s.count ? String(fileName.dropLast(s.count)) : fileName
        }
        switch kind {
        case .preferences, .launchAgents, .launchDaemons: return cut(".plist")
        case .byHost: return withoutHost(cut(".plist"))
        case .savedState: return cut(".savedState".lowercased())
        case .cookies, .httpStorages: return cut(".binarycookies")
        case .logs: return cut(".log")
        case .crashReports: return crashedProcess(fileName) ?? fileName
        case .caches:
            // A WebKit process keeps a cache per client: `com.apple.WebKit.Networking+com.example.app`.
            if fileName.hasPrefix("com.apple.WebKit."), let plus = fileName.firstIndex(of: "+") {
                let client = String(fileName[fileName.index(after: plus)...])
                if Identifier.isValid(client) { return client }
            }
            return withoutLeadingDot(fileName)
        default: return withoutLeadingDot(fileName)
        }
    }

    /// `Preferences/ByHost` keeps one file per Mac: `<domain>.<hardware UUID>.plist`, or the older
    /// `<domain>.<12 hex digits>.plist`. The domain is what the file is for.
    static func withoutHost(_ s: String) -> String {
        guard let dot = s.lastIndex(of: ".") else { return s }
        let host = s[s.index(after: dot)...]
        let isHost = UUID(uuidString: String(host)) != nil || (host.count == 12 && host.allSatisfy(\.isHexDigit))
        return isHost && dot > s.startIndex ? String(s[..<dot]) : s
    }

    /// The process a crash report is about, or nil when the name is not a crash report's. macOS names a report
    /// `<process>-<yyyy-MM-dd-HHmmss>.ips` (older ones `<process>_<yyyy-MM-dd-HHmmss>_<Mac>.crash`). Only those
    /// two kinds count: spin, hang and resource reports (`.diag`, `.spin`, `.hang`) say less about whose they are.
    static func crashedProcess(_ fileName: String) -> String? {
        let lower = fileName.lowercased()
        guard let ext = [".ips", ".crash"].first(where: lower.hasSuffix) else { return nil }
        let chars = Array(fileName.dropLast(ext.count))
        // `-2026-12-15-101112`: a `-` or `_`, then digits in the shape 4-2-2-6.
        let shape = Array("0000-00-00-000000")
        guard chars.count > shape.count + 1 else { return nil }
        for sep in 1..<(chars.count - shape.count) where chars[sep] == "-" || chars[sep] == "_" {
            let fits = zip(chars[(sep + 1)...], shape).allSatisfy { c, s in s == "0" ? c.isASCII && c.isNumber : c == s }
            let rest = chars[(sep + 1 + shape.count)...]
            // Nothing after the time, or (older reports) `_<Mac name>`.
            guard fits, rest.isEmpty || rest.first == "_" else { continue }
            let process = String(chars[..<sep]).trimmingCharacters(in: .whitespaces)
            return process.isEmpty ? nil : process
        }
        return nil
    }

    /// `.com.example.app.backups` is an app hiding a folder of its own.
    private static func withoutLeadingDot(_ s: String) -> String {
        let rest = String(s.dropFirst())
        return s.hasPrefix(".") && Identifier.isReverseDNS(rest) ? rest : s
    }
}

struct Profile: Sendable {
    /// The team Apple signs some of its own apps with, Xcode among them.
    static let appleTeam = "59gab85efg"

    let path: String
    let display: String
    let identifier: String?
    let prefixes: [String]
    let groups: Set<String>
    /// Parts inside the bundle, lowercased; `true` when the part is the app's or its maker's.
    let embedded: [String: Bool]
    /// Framework bundle ids the app ships, lowercased. The orphan scan alone reads this.
    let frameworks: Set<String>
    /// Labels of the launch jobs the app carries in its bundle, lowercased. Never Apple's, unless the app is Apple's.
    let jobLabels: Set<String>
    let team: String?
    let vendorPrefix: String?
    let names: [String]
    let normalizedNames: Set<String>
    let channelNames: Set<String>
    let wordRuns: Set<String>
    let isApple: Bool
    /// Normalized names a maker's shared folder may carry (`google` for `com.google.Chrome`). A folder named
    /// for the app itself is never one: that folder is the app's own.
    let vendorFolders: Set<String>
    /// Normalized names the app's own folder may carry inside its maker's folder: its names, the names without
    /// the maker's word (`chrome` for Google Chrome), its bundle ID, and the bundle ID's last part.
    let subfolderNames: Set<String>

    init(_ r: AppRecord) {
        path = r.app.path
        display = r.app.name
        let id = r.app.bundleID.lowercased()
        identifier = id.isEmpty ? nil : id
        // A name continues an identifier after a dot, a dash or an underscore. Two-part
        // identifiers (`md.obsidian`) are too close to a maker's domain to extend.
        let vendor = identifier.flatMap(Identifier.vendor(of:))
        var parts: [String: Bool] = [:]
        for e in r.embedded.map({ $0.lowercased() }) where e != identifier {
            parts[e] = identifier.map { e.hasPrefix($0 + ".") } == true || (vendor != nil && Identifier.vendor(of: e) == vendor)
        }
        embedded = parts
        frameworks = Set(r.frameworks.map { $0.lowercased() }.filter { !$0.isEmpty })
        jobLabels = Set(r.jobLabels.map { $0.lowercased() }.filter { r.isApple || !$0.hasPrefix("com.apple.") })
        prefixes = ([identifier].compactMap(\.self) + parts.keys.sorted()).filter { Identifier.componentCount(of: $0) >= 3 }
            .flatMap { [$0 + ".", $0 + "-", $0 + "_"] }
        groups = Set(r.signing.groups.map { $0.lowercased() })
        team = r.signing.teamID?.lowercased()
        vendorPrefix = (identifier.flatMap(Identifier.vendor(of:)) ?? identifier.flatMap(Identifier.twoPartDomain)).map { $0 + "." }
        var names = r.names.filter(Naming.isSignificant).map { $0.lowercased() }
        names += names.compactMap(Naming.withoutTrailingVersion)
        self.names = names
        normalizedNames = Set(names.map(Naming.normalized))
        channelNames = Set(names.compactMap(Naming.withoutChannel).map(Naming.normalized)).subtracting(normalizedNames)
        isApple = r.isApple
        let maker = vendor.flatMap { $0.split(separator: ".").last.map { Naming.normalized(String($0)) } }
        // A maker word that is macOS's folder (`knowledge`, `audio`) or a plain word (`user`) names no maker's folder.
        vendorFolders = Set(
            [maker].compactMap(\.self).filter {
                $0.count >= 3 && $0 != "apple" && !Candidate($0).isApple
                    && (!Naming.genericNames.contains($0) || Naming.makerNames.contains($0))
            }
        ).subtracting(normalizedNames)
        var own = normalizedNames
        if let id = identifier {
            own.insert(Naming.normalized(id))
            if let tail = id.split(separator: ".").last.map(String.init), Naming.isSignificant(tail),
                !Naming.channelWords.contains(Naming.normalized(tail))
            {
                own.insert(Naming.normalized(tail))
            }
        }
        if let maker {
            for name in names {
                let words = name.split { Naming.separators.contains($0) }
                if words.count >= 2, Naming.normalized(String(words[0])) == maker {
                    let rest = words.dropFirst().joined(separator: " ")
                    if Naming.isSignificant(rest) { own.insert(Naming.normalized(rest)) }
                }
            }
        }
        subfolderNames = own
        wordRuns =
            isApple
            ? []
            : Set(
                names.flatMap { name -> [String] in
                    let words = name.split { !$0.isLetter && !$0.isNumber }.map(String.init)
                    return words.indices.flatMap { s in words.indices[s...].map { words[s...$0].joined() } }
                }
                .map(Naming.normalized).filter { $0.count >= 4 && !Naming.genericNames.contains($0) }
            ).subtracting(normalizedNames)
    }

    func isCopy(of other: Profile) -> Bool { identifier != nil && identifier == other.identifier }

    func isSibling(of other: Profile) -> Bool {
        if let vendorPrefix, vendorPrefix == other.vendorPrefix { return true }
        if let team, team == other.team { return true }
        return false
    }

    /// The start of the reason for a guess by the maker's identifier prefix alone.
    static let makerReason = "from the app's maker"
    static let prefixReason = "starts with the app's bundle ID"

    func evidence(for c: Candidate) -> Evidence? {
        let key = c.key
        if c.isApple && !isApple { return nil }
        if let id = identifier, key == id {
            return Evidence(reason: "named after the app's bundle ID", confidence: .certain, rank: 700 + key.count, family: .identifier)
        }
        if groups.contains(key) {
            return Evidence(reason: "an app group the app declares", confidence: .certain, rank: 700 + key.count, family: .identifier)
        }
        if let own = embedded[key] {
            return Evidence(
                reason: "named after a part inside the app", confidence: own ? .certain : .likely, rank: 650 + key.count,
                family: .identifier)
        }
        if let id = identifier, key == "group." + id {
            return Evidence(reason: "an app group named after the bundle ID", confidence: .likely, rank: 600, family: .identifier)
        }
        if c.isApple { return nil }
        let ungrouped = key.hasPrefix("group.") ? String(key.dropFirst(6)) : key
        if let p = prefixes.filter({ ungrouped.hasPrefix($0) }).max(by: { $0.count < $1.count }) {
            // Only a guess: a longer identifier is as often another app's (`com.google.chrome.for.testing`
            // beside Chrome). Parts the app really ships are matched exactly above.
            return Evidence(reason: Self.prefixReason, confidence: .possible, rank: 500 + p.count, family: .identifier)
        }
        if normalizedNames.contains(c.normalized) || c.withoutVersion.map(normalizedNames.contains) == true {
            return Evidence(reason: "named after the app", confidence: .likely, rank: 400 + c.normalized.count, family: .name)
        }
        if let team, key.hasPrefix(team + ".") {
            // A maker signs many apps with one team ID (`UBF8T346G9.Office` is all of Office's).
            // Only a name that goes on with this app's own identifier is likely this app's.
            let rest = key.dropFirst(team.count + 1)
            let own = identifier.map { rest == $0 || rest.hasPrefix($0 + ".") } ?? false
            return Evidence(
                reason: "carries the app's team ID (\(team.uppercased()))", confidence: own ? .likely : .possible, rank: 300,
                family: .maker)
        }
        if let v = vendorPrefix, key.hasPrefix(v) {
            return Evidence(reason: Self.makerReason + " (\(v.dropLast()))", confidence: .possible, rank: 200, family: .maker)
        }
        // `com.expressvpn.ExpressVPN` for ExpressVPN, whose own identifier is `com.express.vpn`,
        // and `com.dropbox.client.crashpad` for Dropbox (`com.getdropbox.dropbox`).
        if Identifier.isReverseDNS(key),
            key.split(separator: ".").dropFirst().contains(where: { normalizedNames.contains(Naming.normalized(String($0))) })
        {
            return Evidence(reason: "an identifier with the app's name in it", confidence: .possible, rank: 150, family: .name)
        }
        if let n = names.filter({ Naming.hasNamePrefix(key, name: $0) }).max(by: { $0.count < $1.count }) {
            return Evidence(reason: "name starts with the app's name", confidence: .possible, rank: 100 + n.count, family: .name)
        }
        if channelNames.contains(c.normalized) || c.withoutVersion.map(channelNames.contains) == true {
            return Evidence(reason: "named after the app without its channel", confidence: .possible, rank: 90, family: .name)
        }
        if c.normalized.count >= 4, wordRuns.contains(c.normalized) {
            return Evidence(reason: "a word of the app's name", confidence: .possible, rank: 50, family: .name)
        }
        return nil
    }
}

/// An item's owner among the installed apps.
struct Match: Sendable {
    var confidence: Confidence
    var reason: String
    /// Other installed apps with a claim on it. A shared item is never preselected.
    var sharedWith: [String]
}

enum Matcher {
    /// `target`'s claim on the item, weighed against every other installed app. Nil when the
    /// target has no claim, or another app's claim is plainly stronger (the item is theirs).
    static func match(_ c: Candidate, target: Profile, others: [Profile], forced: Evidence? = nil) -> Match? {
        guard let ours = forced ?? target.evidence(for: c) else { return nil }
        var shared = Set<String>()
        for other in others where !other.isCopy(of: target) && other.path != target.path {
            guard let theirs = other.evidence(for: c) else {
                // Siblings from one maker (Firefox and Firefox Nightly) share files named for either.
                if ours.family != .identifier, target.isSibling(of: other),
                    other.normalizedNames.contains(where: { $0.hasPrefix(c.normalized) || c.normalized.hasPrefix($0) }),
                    c.normalized.count >= 4
                {
                    shared.insert(other.display)
                }
                continue
            }
            // A more specific claim of the same kind, or a stronger kind of proof, wins outright:
            // `com.foo.app.pro.helper` is Foo Pro's, not Foo's.
            if theirs.rank > ours.rank && (theirs.family == ours.family || theirs.confidence < ours.confidence) { return nil }
            // A guess by name or maker does not undo an identifier match.
            if ours.confidence == .certain && theirs.confidence == .possible { continue }
            shared.insert(other.display)
        }
        return Match(confidence: ours.confidence, reason: ours.reason, sharedWith: shared.sorted())
    }
}

// Ported: see the top of this file.
enum Naming {
    static let separators: Set<Character> = [" ", "-", "_", "."]

    static let genericNames: Set<String> = [
        "adobe", "agent", "app", "apple", "application", "applications", "backup", "backups", "browser",
        "byhost", "cache", "caches", "cloud", "common", "config", "crashpad", "crashreporter", "data",
        "default", "documents", "downloads", "editor", "electron", "extension", "extensions", "files",
        "google", "helper", "helpers", "installer", "jetbrains", "launcher", "library", "logs", "manager",
        "microsoft", "mozilla", "player", "plugin", "plugins", "preferences", "reader", "service",
        "services", "settings", "setup", "shared", "support", "sync", "temp", "tmp", "tools",
        "uninstaller", "update", "updater", "updates", "user", "viewer",
    ]

    /// Generic words that are also real makers, each with one folder for all its apps.
    static let makerNames: Set<String> = ["adobe", "google", "jetbrains", "microsoft", "mozilla"]

    /// Folders a clean macOS keeps at the top of the Library folders we search, normalized.
    /// No third-party app may claim them by name.
    static let macOSNames: Set<String> = [
        "addressbook", "callhistorydb", "callhistorytransactions", "clouddocs", "crashreporter",
        "dock", "familycircle", "fileprovider", "icdd", "knowledge", "mobilesync", "networkserviceproxy",
        "syncservices", "ubiquity", "animoji", "accounts", "assistants", "audio", "colorsync", "contextstoredaemon",
        "dmd", "facetime", "games", "homeenergyd", "locationaccessstored", "messages", "quicklook", "safari",
        "stickers", "videoconference", "spotlight", "siri",
        // Apple's private stores, after App Anatomy's list (RelatedFileScanner.swift `privateAppleStores`, BSD-3-Clause).
        // Its `com.apple.` names are Apple's already.
        "differentialprivacy", "homekit", "familycircled", "cloudkit", "suggestions", "personalizationportrait", "biome",
        "assistant",
        // The folder macOS writes crash reports into, inside Logs.
        "diagnosticreports", "retired",
    ]

    static func normalized(_ s: String) -> String { String(s.lowercased().filter { $0.isLetter || $0.isNumber }) }

    static func isSignificant(_ name: String) -> Bool {
        let n = normalized(name)
        return n.count >= 3 && !genericNames.contains(n)
    }

    static func withoutTrailingVersion(_ name: String) -> String? {
        guard let space = name.lastIndex(of: " ") else { return nil }
        let v = name[name.index(after: space)...]
        guard !v.isEmpty, v.allSatisfy({ $0.isNumber || $0 == "." }), v.contains(where: \.isNumber) else { return nil }
        let base = String(name[..<space]).trimmingCharacters(in: .whitespaces)
        return isSignificant(base) ? base : nil
    }

    /// "IntelliJIdea2026.2" → "IntelliJIdea". A bare number is kept, it is as often part of a name.
    static func withoutAttachedVersion(_ name: String) -> String? {
        guard let last = name.lastIndex(where: { !$0.isNumber && $0 != "." }), name[last].isLetter else { return nil }
        let v = name[name.index(after: last)...]
        guard v.contains("."), v.first?.isNumber == true, v.last?.isNumber == true, !v.contains("..") else { return nil }
        let base = String(name[...last])
        return isSignificant(base) ? base : nil
    }

    static let channelWords: Set<String> = ["alpha", "beta", "canary", "dev", "nightly", "preview", "insiders", "ptb", "rc"]

    static func withoutChannel(_ name: String) -> String? {
        guard let sep = name.lastIndex(where: separators.contains) else { return nil }
        guard channelWords.contains(normalized(String(name[name.index(after: sep)...]))) else { return nil }
        var base = String(name[..<sep])
        while let l = base.last, separators.contains(l) { base.removeLast() }
        return isSignificant(base) ? base : nil
    }

    /// `tide-pool-sdk` begins with Tide Pool and goes on; `tide-pooling` does not. Lowercased input.
    static func hasNamePrefix(_ key: String, name: String) -> Bool {
        let whole = normalized(name)
        let words = key.split(whereSeparator: separators.contains)
        var read = ""
        for (i, w) in words.enumerated() {
            read += normalized(String(w))
            if read == whole { return i < words.count - 1 }
            guard whole.hasPrefix(read) else { return false }
        }
        return false
    }
}

// Ported: see the top of this file.
enum Identifier {
    private static let sharedDomains: Set<String> = [
        "com.github", "io.github", "com.gitlab", "io.gitlab", "org.sourceforge", "net.sourceforge", "com.googlecode",
        "uk.co", "uk.org", "uk.ac", "au.com", "au.net", "au.org", "jp.co", "jp.ne", "jp.or", "nz.co", "kr.co",
        "za.co", "il.co", "in.co", "br.com", "cn.com", "tw.com", "hk.com", "sg.com", "mx.com", "ar.com", "tr.com",
        "com.electron", "com.yourcompany", "com.todesktop", "com.install4j",
    ]

    static func componentCount(of id: String) -> Int { id.split(separator: ".").count }

    static func isValid(_ id: String) -> Bool {
        let parts = id.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, !id.hasPrefix("-") else { return false }
        return parts.allSatisfy { p in !p.isEmpty && p.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") } }
    }

    /// Reads as an app's identifier: three parts or more, a lowercase top-level domain, and a
    /// part that is not only digits.
    static func isReverseDNS(_ id: String) -> Bool {
        let parts = id.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3, let d = parts.first, (2...6).contains(d.count), d.allSatisfy({ $0.isASCII && $0.isLowercase }),
            parts.dropFirst().contains(where: { $0.contains { !$0.isNumber } })
        else { return false }
        return isValid(id)
    }

    static func teamScoped(_ name: String) -> (team: String, rest: String)? {
        guard let dot = name.firstIndex(of: ".") else { return nil }
        let team = name[..<dot], rest = name[name.index(after: dot)...]
        guard team.count == 10, team.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }), !rest.isEmpty else { return nil }
        return (String(team), String(rest))
    }

    static func twoPartDomain(_ id: String) -> String? {
        let d = id.lowercased()
        guard componentCount(of: d) == 2, isValid(d), !sharedDomains.contains(d) else { return nil }
        return d
    }

    /// The maker's part of an identifier: `com.foo` of `com.foo.app`, three parts on a shared host.
    static func vendor(of id: String) -> String? {
        let parts = id.lowercased().split(separator: ".")
        guard parts.count >= 3 else { return nil }
        let d = parts.prefix(2).joined(separator: ".")
        guard sharedDomains.contains(d) else { return d }
        return parts.count >= 4 ? parts.prefix(3).joined(separator: ".") : nil
    }
}
