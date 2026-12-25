// A problem report the user reads, then copies or opens in a browser. The app never sends it.
// Only fixed fields go in: versions, Mac model and chip, Full Disk Access, and the last clean as
// counts and sizes per category label. No paths, names, hosts or logs from the Mac. The only free
// text is the note the user types.
import Darwin
import Foundation

public enum ProblemReport {
    /// Whole GitHub issue URL, kept under this many bytes so the browser can open it.
    public static let issueURLByteLimit = 8192

    public struct Facts: Sendable {
        public var version: String
        public var build: String
        public var operatingSystem: String
        public var osBuild: String?
        public var model: String
        public var chip: String?
        public var diskAccess: DiskAccess
        public var lastClean: RemovalRecord?
        /// Used only to pick a category label for each cleaned path. Never written out.
        public var home: String
        public var note: String
        /// The item the user says should not be in the list. Its path is written as a shape only, unless `sharesPath`.
        public var item: ItemFacts?
        /// The user selected the box that adds the item's real path. Off by default.
        public var sharesPath: Bool

        public init(
            version: String, build: String, operatingSystem: String, osBuild: String? = nil, model: String, chip: String? = nil,
            diskAccess: DiskAccess, lastClean: RemovalRecord? = nil, home: String, note: String = "", item: ItemFacts? = nil,
            sharesPath: Bool = false
        ) {
            self.version = version
            self.build = build
            self.operatingSystem = operatingSystem
            self.osBuild = osBuild
            self.model = model
            self.chip = chip
            self.diskAccess = diskAccess
            self.lastClean = lastClean
            self.home = home
            self.note = note
            self.item = item
            self.sharesPath = sharesPath
        }
    }

    public struct IssueLink: Sendable, Equatable {
        public var url: String
        /// True when `body` was shortened so the URL stays under `issueURLByteLimit`.
        public var truncated: Bool
    }

    /// This Mac's versions and model, plus the clean the caller already read from the journal and the user's note.
    public static func make(lastClean: RemovalRecord?, diskAccess: DiskAccess, note: String = "") -> String {
        var f = facts(lastClean: lastClean, diskAccess: diskAccess)
        f.note = note
        return text(f)
    }

    /// The fixed fields for this Mac. The note starts empty.
    public static func facts(lastClean: RemovalRecord?, diskAccess: DiskAccess) -> Facts {
        let id = SystemMacHealth.identity()
        let versions = bundleVersion()
        return Facts(
            version: versions.version, build: versions.build, operatingSystem: id.macOSVersion ?? "unknown", osBuild: id.macOSBuild,
            model: id.modelID ?? "unknown", chip: id.chip, diskAccess: diskAccess, lastClean: lastClean, home: Paths.home)
    }

    public static func text(_ facts: Facts) -> String {
        let ask =
            facts.item.map {
                (itemSection($0, home: facts.home, sharesPath: facts.sharesPath) + ["", "Why it should not be here:"]).joined(
                    separator: "\n")
            } ?? "What happened:"
        let note = facts.note.trimmingCharacters(in: .whitespacesAndNewlines)
        return [summary(facts), ask, note.isEmpty ? "(not filled in)" : note].joined(separator: "\n")
    }

    /// The report without its question and the note: versions, this Mac, permissions and the last clean.
    public static func summary(_ facts: Facts) -> String {
        var os = facts.operatingSystem
        if let build = facts.osBuild, !build.isEmpty { os += " (\(build))" }
        var mac = facts.model
        if let chip = facts.chip, !chip.isEmpty { mac += " (\(chip))" }
        return [
            "LightMac problem report",
            "",
            "App: \(facts.version) (\(facts.build))",
            "macOS: \(os)",
            "Mac: \(mac)",
            "Full Disk Access: \(accessWord(facts.diskAccess))",
            "",
            cleanSection(facts.lastClean, home: facts.home),
            "",
        ].joined(separator: "\n")
    }

    /// `https://github.com/thevrus/lightmac/issues/new?title=…&body=…`, percent-encoded and under 8 KB.
    public static func issueURL(title: String = "LightMac problem report", body: String, limit: Int = issueURLByteLimit) -> IssueLink {
        let prefix = "https://github.com/thevrus/lightmac/issues/new"
        func assemble(_ body: String) -> String {
            prefix + "?title=" + encodeQuery(title) + "&body=" + encodeQuery(body)
        }
        let full = assemble(body)
        if full.utf8.count < limit { return IssueLink(url: full, truncated: false) }

        let marker = "\n[truncated]"
        var low = 0
        var high = body.count
        var best = 0
        while low <= high {
            let mid = low + (high - low) / 2
            if assemble(String(body.prefix(mid)) + marker).utf8.count < limit {
                best = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        var prefixText = String(body.prefix(best))
        if let nl = prefixText.lastIndex(of: "\n"), prefixText.distance(from: prefixText.startIndex, to: nl) >= 40 {
            let snapped = String(prefixText[..<nl])
            if assemble(snapped + marker).utf8.count < limit { prefixText = snapped }
        }
        var payload = prefixText.isEmpty ? String(marker.drop(while: \.isNewline)) : prefixText + marker
        var result = assemble(payload)
        while result.utf8.count >= limit, !prefixText.isEmpty {
            prefixText.removeLast()
            payload = prefixText.isEmpty ? String(marker.drop(while: \.isNewline)) : prefixText + marker
            result = assemble(payload)
        }
        if result.utf8.count >= limit { result = assemble("") }
        return IssueLink(url: result, truncated: true)
    }

    /// What the report says about access: only what the probe saw.
    static func accessWord(_ access: DiskAccess) -> String {
        switch access {
        case .granted: "on"
        case .denied: "off"
        case .unknown: "unknown"
        }
    }

    /// Whether a folder macOS protects could be listed: yes, no, or no folder to tell by.
    public enum DiskAccess: Sendable, Equatable { case granted, denied, unknown }

    /// Same check the app uses: a protected folder that exists but cannot be listed means no access. Only one that
    /// opened means yes; with none to try, or another error, it is not known.
    public static func diskAccess(home: String) -> DiskAccess {
        let probes = ["Library/Safari", "Library/Containers/com.apple.Safari", "Library/Mail", "Library/Messages"]
        for probe in probes {
            let path = home + "/" + probe
            var st = stat()
            guard lstat(path, &st) == 0 else { continue }
            guard let dir = opendir(path) else { return errno == EPERM || errno == EACCES ? .denied : .unknown }
            closedir(dir)
            return .granted
        }
        return .unknown
    }

    /// False only when access is surely off: unknown counts as on, so nothing nags without a reason.
    public static func fullDiskAccess(home: String) -> Bool { diskAccess(home: home) != .denied }

    // MARK: - Clean summary

    /// Counts and sizes only. The path is used to pick a fixed label and is never written out.
    static func cleanSection(_ record: RemovalRecord?, home: String) -> String {
        guard let record, !record.moved.isEmpty else { return "Last clean: none" }
        var lines = ["Last clean: \(dateText(record.date))"]
        var groups: [String: (count: Int, bytes: UInt64)] = [:]
        for item in record.moved {
            let label = category(of: item.original, home: home)
            var group = groups[label] ?? (0, 0)
            group.count += 1
            group.bytes += item.bytes
            groups[label] = group
        }
        let ordered = groups.sorted { a, b in
            a.value.bytes == b.value.bytes ? a.key < b.key : a.value.bytes > b.value.bytes
        }
        for (label, group) in ordered {
            let noun = group.count == 1 ? "item" : "items"
            lines.append("\(label): \(group.count) \(noun), \(size(group.bytes))")
        }
        if !record.refused.isEmpty { lines.append("Kept: \(record.refused.count)") }
        if record.undone { lines.append("Undone: yes") }
        return lines.joined(separator: "\n")
    }

    static func category(of path: String, home: String) -> String {
        var p = path
        let home = home.trimmingSuffix("/")
        if !home.isEmpty, p == home || p.hasPrefix(home + "/") { p = "~" + p.dropFirst(home.count) }
        let l = p.lowercased()
        if l.contains("deriveddata") || l.contains("/library/developer/xcode") || l.contains("coresimulator") { return "Xcode" }
        if l.contains("/library/developer") { return "Developer" }
        if l.contains("/.cargo") || l.contains("/.npm") || l.contains("node_modules") || l.contains("/.gradle") {
            return "Developer caches"
        }
        if l.contains("/library/caches") { return "App caches" }
        if l.contains("/library/logs") { return "Logs" }
        if l.contains("/library/application support") { return "Application support" }
        if l.contains("/downloads/") || l.hasSuffix("/downloads") { return "Downloads" }
        if l.contains("/var/folders") || l.hasPrefix("/tmp") || l.hasPrefix("/private/tmp") { return "Temporary files" }
        if l.hasSuffix(".dmg") || l.hasSuffix(".pkg") { return "Installers" }
        return "Other"
    }

    static func dateText(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: date)
    }

    static func size(_ bytes: UInt64) -> String {
        let units = ["bytes", "KB", "MB", "GB", "TB"]
        var value = Double(bytes)
        var unit = 0
        while value >= 999.5, unit < units.count - 1 {
            value /= 1000
            unit += 1
        }
        if unit == 0 { return "\(bytes) bytes" }
        let digits = value < 100 ? 1 : 0
        let scale = pow(10, Double(digits))
        let rounded = (value * scale).rounded() / scale
        let shown =
            rounded == rounded.rounded()
            ? String(Int(rounded))
            : String(format: "%.\(digits)f", locale: Locale(identifier: "en_US_POSIX"), rounded)
        return "\(shown) \(units[unit])"
    }

    static func bundleVersion() -> (version: String, build: String) {
        let info = Bundle.main.infoDictionary ?? [:]
        func value(_ key: String) -> String {
            guard let s = info[key] as? String, !s.isEmpty else { return "dev" }
            return s
        }
        return (value("CFBundleShortVersionString"), value("CFBundleVersion"))
    }

    static func encodeQuery(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }
}
