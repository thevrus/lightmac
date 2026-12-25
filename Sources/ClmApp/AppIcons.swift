import AppKit
import BrewKit
import CleanKit
import SwiftUI
import UniformTypeIdentifiers

/// An app's or tool's icon, the same way everywhere: the installed app's own, else the one we ship
/// (Catalog/icons), else the one we ship for the app or maker it belongs to (`looksLike`). With none of these, a
/// cask or a command-line tool shows the Terminal's picture, and only an app Homebrew does not know shows the
/// system's app picture. Never a letter tile, and macOS's blank placeholder is never taken for an app's own icon.
@MainActor
enum AppIcons {
    enum Source: Equatable { case own(String), shipped(String), letter }

    /// Which one it is. `hasIcon` and `ships` are asked in order, and only as far as needed.
    nonisolated static func source(path: String?, token: String?, name: String, hasIcon: (String) -> Bool, ships: (String) -> Bool)
        -> Source
    {
        if let path, hasIcon(path) { return .own(path) }
        // Homebrew's name for an app is its own in lower case: "Visual Studio Code" is "visual-studio-code". Another edition
        // looks like the app: "firefox@nightly" like "firefox".
        let guess = name.lowercased().replacingOccurrences(of: " ", with: "-")
        let base = token.map(Categories.base)
        return [token, base, base.flatMap { looksLike[$0] }, guess].compactMap { $0 }.first(where: ships).map(Source.shipped) ?? .letter
    }

    /// Casks with no icon of their own to ship that are the command line, or a part, of an app or maker we do ship one
    /// for: cask to the icon's file in Catalog/icons. An icon under the cask's own name comes first. Only a product's own
    /// brand is used: the Azure CLI does not wear Azure Storage Explorer's icon, as that says it is another app.
    nonisolated static let looksLike: [String: String] = [
        "1password-cli": "1password",
        "android-cli": "android-studio",
        "android-studio-preview": "android-studio",
        "anka-build-cloud-controller": "anka-virtualization",
        "anka-build-cloud-registry": "anka-virtualization",
        "antigravity-cli": "antigravity",
        "arm-performance-libraries": "gcc-arm-embedded",
        // For AI Tools, whose row asks for Claude as a tool: tools look only here, not at every shipped name.
        "claude": "claude",
        "claude-code": "claude",
        "cleanmymac-cli": "cleanmymac",
        "codeql": "github",
        "codeql-bundle": "github",
        // OpenAI's mark.
        "codex": "chatgpt",
        // HashiCorp's mark, which is what Vagrant's file holds.
        "consul": "vagrant",
        "copilot-cli": "github-copilot-app",
        "copilot-language-server": "github-copilot-app",
        "coterm": "datadog-agent",
        // Homebrew's grok-build-app is the app from cursor.com, under both names.
        "cursor-cli": "grok-build-app",
        "datadog-security-cli": "datadog-agent",
        "dda": "datadog-agent",
        "devin-cli": "devin-desktop",
        "doubao-cli": "doubao",
        "droid": "factory",
        "duplicacy-cli": "duplicacy-web-edition",
        // AWS's mark.
        "dynamodb-local": "session-manager-plugin",
        "figma-agent": "figma",
        "gcc-aarch64-embedded": "gcc-arm-embedded",
        "gitkraken-cli": "gitkraken",
        "ijhttp": "intellij-idea",
        "inso": "insomnia",
        "kotlin-native": "kotlin-lsp",
        "minecraft-server": "minecraft",
        "nordic-nrf-command-line-tools": "nrf-connect",
        "notion-cli": "notion",
        "nrfutil": "nrf-connect",
        "ollama-binary": "ollama-app",
        "oracle-jdk-javadoc": "oracle-jdk",
        "p4": "p4v",
        "perforce": "p4v",
        "postman-cli": "postman",
        "sentinel": "vagrant",
        "silnite": "silentknight",
        "slack-cli": "slack",
        "snowflake-odbc": "snowflake-snowsql",
        "soulver-cli": "soulver",
        "spotify-soloist": "spotify",
        // Oracle's mark.
        "sqlcl": "oracle-jdk",
        "steamcmd": "steam",
        "t3-code-cli": "t3-code",
        "trezor-bridge-app": "trezor-suite",
        "unity-cli": "unity",
        "unity-ios-support-for-editor": "unity",
        "unity-webgl-support-for-editor": "unity",
        "unity-windows-support-for-editor": "unity",
        "vox-preferences-pane": "vox",
        "warp-agent-cli": "warp",
    ]

    /// The faces last shown. Bounded: a person can scroll through thousands of apps. Shared with the
    /// off-main resolver below, which is why it is not main-actor isolated: `NSCache` is thread-safe.
    nonisolated(unsafe) private static let cache: NSCache<NSString, Known> = {
        let cache = NSCache<NSString, Known>()
        cache.countLimit = 1000
        return cache
    }()

    private final class Known {
        let face: AppFace
        init(_ face: AppFace) { self.face = face }
    }

    /// `path` is where the app is; without one, what Homebrew installed for `token` is looked up. A
    /// `tool` is a command-line tool with no bundle: its app's or maker's picture, else the Terminal's.
    static func of(path: String? = nil, token: String? = nil, name: String, tool: Bool = false) -> AppFace {
        let id = key(path: path, token: token, name: name, tool: tool)
        if let known = cache.object(forKey: id) { return known.face }
        let face = resolveSync(path: path, token: token, name: name, tool: tool)
        cache.setObject(Known(face), forKey: id)
        return face
    }

    /// `of` for a view's body: the face when it is already known, else `.pending`, which `ItemIcon` resolves away
    /// from the main thread while the system's app picture stands in. Resolving reads the disk (the app's bundle,
    /// Homebrew's Caskroom, the shipped icons), so a page of rows never does it while it draws.
    static func face(path: String? = nil, token: String? = nil, name: String, tool: Bool = false) -> AppFace {
        known(path: path, token: token, name: name, tool: tool) ?? .pending(path: path, token: token, name: name, tool: tool)
    }

    /// The face in the cache, or nil when it has not been looked up yet.
    static func known(path: String?, token: String?, name: String, tool: Bool) -> AppFace? {
        cache.object(forKey: key(path: path, token: token, name: name, tool: tool))?.face
    }

    nonisolated private static func key(path: String?, token: String?, name: String, tool: Bool) -> NSString {
        "\(path ?? "")|\(token ?? "")|\(name)|\(tool)" as NSString
    }

    /// The picture of a command-line tool nothing more is known about: the Terminal's.
    static func tool() -> AppFace { .terminal }

    /// A Store app's picture: as `of` — a cask with no icon anywhere shows the Terminal's picture, never the blank one.
    static func store(path: String?, token: String, name: String) -> AppFace {
        of(path: path, token: token, name: name)
    }

    /// `of`, away from the main thread and through the same cache: a row's icon loading never holds up
    /// the scroll. A cache hit returns at once; a miss resolves off-main, then fills the cache.
    static func resolve(path: String? = nil, token: String? = nil, name: String, tool: Bool = false) async -> AppFace {
        let id = key(path: path, token: token, name: name, tool: tool)
        if let known = cache.object(forKey: id) { return known.face }
        let face = await Task.detached(priority: .userInitiated) {
            AppIcons.resolveSync(path: path, token: token, name: name, tool: tool)
        }.value
        cache.setObject(Known(face), forKey: id)
        return face
    }

    /// The resolution itself, on whatever thread asks: the installed app's own icon when it has one,
    /// else a shipped one, else the Terminal's for a cask or a tool and the system's app picture for any other app.
    nonisolated static func resolveSync(path: String?, token: String?, name: String, tool: Bool) -> AppFace {
        if tool {
            // A tool has no bundle of its own, but an app may stand behind its name (ollama is
            // Ollama.app, postgresql is Postgres.app): that app's picture, else the one we ship for its app
            // or maker, else the Terminal's.
            if let matched = appMatch(forFormula: name, token: token) {
                return .image(NSWorkspace.shared.icon(forFile: matched))
            }
            let like = [token, name].compactMap { $0 }.lazy.compactMap { looksLike[baseName($0)] }.first
            return like.flatMap(shipped).map(AppFace.file) ?? .terminal
        }
        switch source(path: path ?? token.flatMap(app), token: token, name: name, hasIcon: hasIcon, ships: { shipped($0) != nil }) {
        case .own(let path): return .image(NSWorkspace.shared.icon(forFile: path))
        case .shipped(let token): return shipped(token).map(AppFace.file) ?? .generic
        // macOS's app picture is a blank grid, which reads as an icon that failed to load.
        case .letter: return token == nil ? .generic : .terminal
        }
    }

    nonisolated private static func shipped(_ token: String) -> URL? {
        guard !token.contains("/"), let icons else { return nil }
        let file = icons.appendingPathComponent("\(token).heic")
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    nonisolated(unsafe) private static let icons = GroupsFile.defaultURL()?.deletingLastPathComponent().appendingPathComponent("icons")

    /// The app is there and has a picture of its own: macOS hands out the placeholder for one that has none.
    nonisolated private static func hasIcon(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: path) && pixels(NSWorkspace.shared.icon(forFile: path)) != placeholder
    }

    /// macOS's blank app picture: what an app without one of its own shows, and what a missing one is drawn as.
    nonisolated(unsafe) static let genericApp = NSWorkspace.shared.icon(for: .applicationBundle)

    nonisolated(unsafe) private static let placeholder = pixels(genericApp)

    nonisolated private static func pixels(_ image: NSImage) -> Data? {
        guard
            let small = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 128, bitsPerPixel: 32),
            let context = NSGraphicsContext(bitmapImageRep: small), let bytes = small.bitmapData
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        image.draw(in: NSRect(x: 0, y: 0, width: 32, height: 32))
        context.flushGraphics()
        return Data(bytes: bytes, count: 128 * 32)
    }

    /// Where an installed app answers to a formula's name, offline, in order: the app Homebrew's
    /// caskroom holds for the token, then an app in the usual places whose name matches the formula
    /// (version suffix aside) or a known alias. Nil when nothing answers (go, for instance). The
    /// directories are a parameter so tests can point at a fixture tree.
    nonisolated static func appMatch(
        forFormula name: String, token: String? = nil,
        dirs: [String] = ["/Applications", "/Applications/Utilities", "/System/Applications", "~/Applications"]
    ) -> String? {
        if let token, let installed = app(token: token) { return installed }
        let bases = [name, token].compactMap { $0 }.map { baseName($0) }
        var candidates = Set(bases)
        for base in bases {
            if let aliases = formulaAliases[base] { candidates.formUnion(aliases) }
        }
        let wanted = Set(candidates.map { $0.lowercased() })
        for dir in dirs {
            let expanded = (dir as NSString).expandingTildeInPath
            guard let entries = try? FileManager.default.contentsOfDirectory(atPath: expanded) else { continue }
            for entry in entries where entry.hasSuffix(".app") {
                if wanted.contains(String(entry.dropLast(4)).lowercased()) {
                    return (expanded as NSString).appendingPathComponent(entry)
                }
            }
        }
        return nil
    }

    /// A formula's name without its version suffix: `postgresql@16` is `postgresql`.
    nonisolated private static func baseName(_ name: String) -> String {
        String(name.split(separator: "@", maxSplits: 1).first ?? Substring(name))
    }

    /// Formulae whose app goes by another name.
    nonisolated private static let formulaAliases: [String: [String]] = [
        "postgresql": ["postgres"],
        "postgres": ["postgres"],
    ]

    nonisolated static func app(token: String) -> String? {
        for root in Paths.homebrewPrefixes.map({ $0 + "/Caskroom" }) {
            guard let link = appBundle(in: (root as NSString).appendingPathComponent(token)) else { continue }
            let path = (link as NSString).resolvingSymlinksInPath
            if FileManager.default.fileExists(atPath: path) { return path }
        }
        return nil
    }

    nonisolated private static func appBundle(in dir: String, depth: Int = 0) -> String? {
        guard depth < 3, let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return nil }
        if let app = names.first(where: { $0.hasSuffix(".app") && !$0.hasPrefix(".") }) {
            return (dir as NSString).appendingPathComponent(app)
        }
        for name in names where !name.hasPrefix(".") && !name.hasSuffix(".app") {
            var isDir: ObjCBool = false
            let sub = (dir as NSString).appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: sub, isDirectory: &isDir), isDir.boolValue else { continue }
            if let found = appBundle(in: sub, depth: depth + 1) { return found }
        }
        return nil
    }
}

/// Shipped icons that are a plain square to the very edge (Android's, AWS's), given the size and corners every other
/// Mac icon has. An icon with a shape or a margin of its own is returned as it is.
enum SquareIcons {
    /// Apple's icon grid: the tile is 824 of 1024 points, its corners 185.4.
    static let tile = 824.0 / 1024
    static let corner = 185.4 / 1024

    static func shaped(_ image: CGImage) -> CGImage {
        guard isFullSquare(image), let context = canvas(image.width, image.height, space: image.colorSpace) else { return image }
        let side = Double(image.width)
        let rect = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: side * (1 - tile) / 2, dy: side * (1 - tile) / 2)
        context.addPath(RoundedRectangle(cornerRadius: side * corner, style: .continuous).path(in: rect).cgPath)
        context.clip()
        context.interpolationQuality = .high
        context.draw(image, in: rect)
        return context.makeImage() ?? image
    }

    /// Solid along all four edges, corners included. Read two pixels in, as a few files fade at the last one. A rounded
    /// icon that fills its file is clear at the corners, at least 2% of an edge, so it is not one.
    static func isFullSquare(_ image: CGImage) -> Bool {
        let side = image.width, inset = 2
        guard side == image.height, side > 32 else { return false }
        if [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) { return true }
        guard let context = canvas(side, side, space: nil) else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        func solid(_ x: Int, _ y: Int) -> Bool { pixels[y * context.bytesPerRow + x * 4 + 3] > 127 }
        let far = side - 1 - inset
        let edges: [(Int) -> Bool] = [{ solid($0, inset) }, { solid($0, far) }, { solid(inset, $0) }, { solid(far, $0) }]
        return edges.allSatisfy { edge in (0..<side).count(where: edge) * 100 >= side * 99 }
    }

    private static func canvas(_ width: Int, _ height: Int, space: CGColorSpace?) -> CGContext? {
        let own = space.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
        guard let space = own ?? CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }
}
