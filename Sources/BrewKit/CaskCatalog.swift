import CleanKit
import Foundation

/// The fields we read from one entry of `https://formulae.brew.sh/api/cask.json`.
public struct CaskRecord: Decodable, Sendable, Equatable {
    public var token: String
    public var name: [String]
    public var desc: String?
    public var homepage: String?
    public var version: String?
    /// The oldest macOS it runs on: the `>=` of `depends_on.macos`.
    public var minimumMacOS: String?
    public var deprecated: Bool
    public var disabled: Bool
    public var facts: CaskFacts

    enum CodingKeys: String, CodingKey {
        case token, name, desc, homepage, version, deprecated, disabled, url, caveats, artifacts, needs = "depends_on"
        case autoUpdates = "auto_updates", rosetta = "caveats_rosetta"
    }
    private struct Needs: Decodable {
        struct Arch: Decodable { var type: String }
        var macos: [String: [String]]?
        var arch: [Arch]?
    }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        token = try c.decode(String.self, forKey: .token)
        name = (try? c.decodeIfPresent([String].self, forKey: .name)) ?? []
        desc = try? c.decodeIfPresent(String.self, forKey: .desc)
        homepage = try? c.decodeIfPresent(String.self, forKey: .homepage)
        version = try? c.decodeIfPresent(String.self, forKey: .version)
        let needs = try? c.decodeIfPresent(Needs.self, forKey: .needs)
        minimumMacOS = needs?.macos?[">="]?.first
        let chips = Set((needs?.arch ?? []).map(\.type))
        let url = (try? c.decodeIfPresent(String.self, forKey: .url)).flatMap { $0 }.flatMap(URL.init(string:))
        facts = CaskFacts(
            updatesItself: ((try? c.decodeIfPresent(Bool.self, forKey: .autoUpdates)) ?? nil) ?? false,
            downloadHost: url?.host().map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 },
            onlyOn: chips.count == 1 ? CaskFacts.Chip(rawValue: chips.first!) : nil,
            needsRosetta: ((try? c.decodeIfPresent(Bool.self, forKey: .rosetta)) ?? nil) ?? false,
            caveats: ((try? c.decodeIfPresent(String.self, forKey: .caveats)) ?? nil)?.trimmingCharacters(in: .whitespacesAndNewlines),
            installs: Self.installs((try? c.decodeIfPresent([[String: Loose]].self, forKey: .artifacts)) ?? nil ?? []))
        deprecated = (try? c.decodeIfPresent(Bool.self, forKey: .deprecated)) ?? false
        disabled = (try? c.decodeIfPresent(Bool.self, forKey: .disabled)) ?? false
    }
}

extension CaskRecord {
    /// What a cask puts on the Mac, by name: apps, installers, commands, fonts counted.
    static func installs(_ artifacts: [[String: Loose]]) -> [String] {
        var out: [String] = []
        var fonts = 0
        for a in artifacts {
            for (kind, value) in a where kind != "target" {
                guard case .list(let items) = value, case .text(let first)? = items.first else { continue }
                let file = (first as NSString).lastPathComponent
                // The name it gets on the Mac: the target when it has one.
                var name = file
                for case .object(let o) in items.dropFirst() {
                    if case .text(let t)? = o["target"] { name = (t as NSString).lastPathComponent }
                }
                switch kind {
                case "app", "suite", "pkg", "qlplugin", "prefpane", "screen_saver", "service", "binary": out.append(name)
                case "font": fonts += 1
                default: break
                }
            }
        }
        if fonts > 0 { out.append(fonts == 1 ? "1 font" : "\(fonts) fonts") }
        // Once each: alacritty's terminfo binary lands under the same name as its own.
        var seen = Set<String>()
        return out.filter { seen.insert($0).inserted }
    }
}

/// Any JSON, read loosely: Homebrew's artifacts mix strings, lists and objects.
enum Loose: Decodable {
    case text(String), list([Loose]), object([String: Loose]), other
    init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if let s = try? c.decode(String.self) {
            self = .text(s)
        } else if let l = try? c.decode([Loose].self) {
            self = .list(l)
        } else if let o = try? c.decode([String: Loose].self) {
            self = .object(o)
        } else {
            self = .other
        }
    }
}

public enum CaskCatalog {
    public static let casksURL = URL(string: "https://formulae.brew.sh/api/cask.json")!
    public static let installsURL = URL(string: "https://formulae.brew.sh/api/analytics/cask-install/30d.json")!

    public static func parseCasks(_ data: Data) throws -> [CaskRecord] {
        try JSONDecoder().decode([CaskRecord].self, from: data)
    }

    /// 30-day install counts by token. Homebrew writes counts as strings with commas ("89,162").
    public static func parseInstalls(_ data: Data) throws -> [String: Int] {
        struct File: Decodable {
            struct Item: Decodable {
                var cask: String
                var count: String
            }
            var items: [Item]
        }
        var out: [String: Int] = [:]
        for i in try JSONDecoder().decode(File.self, from: data).items {
            out[i.cask, default: 0] += Int(i.count.filter(\.isNumber)) ?? 0
        }
        return out
    }

    /// Homebrew marks names in a few descriptions as Markdown does: "Launcher for *Epic Games* games".
    static func plain(_ text: String) -> String { text.replacing(/\*([^*]+)\*/) { $0.output.1 } }

    /// Catalog apps, most installed first. Deprecated and disabled casks are dropped: Homebrew
    /// refuses disabled ones and deprecated ones are on their way out.
    public static func build(
        casks: [CaskRecord], installs: [String: Int], pricing: [String: Pricing], installed: Set<String>,
        outside: [String: String] = [:], editions: [String: OtherEdition] = [:]
    ) -> [CatalogApp] {
        casks.filter { !$0.deprecated && !$0.disabled }
            .map {
                CatalogApp(
                    token: $0.token, name: $0.name.first ?? $0.token, summary: plain($0.desc ?? ""), homepage: $0.homepage ?? "",
                    pricing: pricing[$0.token] ?? .unknown, installs30d: installs[$0.token] ?? 0, installed: installed.contains($0.token),
                    version: $0.version, minimumMacOS: $0.minimumMacOS,
                    outsidePath: installed.contains($0.token) ? nil : outside[$0.token], edition: editions[$0.token],
                    facts: $0.facts)
            }
            .sorted { ($0.installs30d, $1.token) > ($1.installs30d, $0.token) }
    }
}
