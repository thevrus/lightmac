import CleanKit
import Darwin
import Foundation

/// Settings > Developers: puts `clm` where Terminal finds it, and LightMac's skill where coding agents look for theirs.
/// Each is one symbolic link into the app, so both are always this app's own version. Nothing that is not our link is
/// ever replaced or removed, and nothing asks for a password.
struct AgentTools: Sendable {
    enum Part: CaseIterable, Sendable {
        case command
        /// Claude Code's own folder, `~/.claude/skills`.
        case claude
        /// `~/.agents/skills`, which Codex, Gemini and OpenCode read.
        case agents
    }

    enum State: Equatable, Sendable {
        case missing, added(String)
        /// Something of the person's own has the place.
        case taken(String)
        /// This copy of LightMac does not hold it (a bare build from source).
        case unavailable
    }

    struct Problem: Error, Equatable { var message: String }

    var home: String
    /// The `clm` and the skill folder inside this app.
    var command: String?
    var skill: String?
    /// Folders Terminal already looks in, best first. The first that can be written gets the link, else `~/.local/bin`.
    var folders: [String]

    /// Ends of a link made by any copy of LightMac, so one left by a moved app is known as ours.
    static let commandEnd = "LightMac.app/Contents/MacOS/clm"
    static let skillEnd = "LightMac.app/Contents/Resources/Skills/lightmac"

    static func live(home: String, sandboxed: Bool) -> AgentTools {
        let files = FileManager.default
        let command = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent().appendingPathComponent("clm").path
        let bundled = Bundle.main.resourceURL?.appendingPathComponent("Skills/lightmac").path
        return AgentTools(
            home: home,
            command: command.flatMap { files.isExecutableFile(atPath: $0) ? $0 : nil },
            skill: bundled.flatMap { files.fileExists(atPath: $0 + "/SKILL.md") ? $0 : nil } ?? SourceTree.locate("skills/lightmac")?.path,
            folders: sandboxed ? [] : ["/opt/homebrew/bin", "/usr/local/bin"])
    }

    /// The fakes': real links, in a temporary home of their own, in the state `CLM_AGENTS` asks for.
    static func fake(_ wanted: String? = nil) -> AgentTools {
        var tools = AgentTools(
            home: NSTemporaryDirectory() + "clmfm-agents-\(UUID().uuidString)", command: "/Applications/" + commandEnd,
            skill: "/Applications/" + skillEnd, folders: [])
        let files = FileManager.default
        switch wanted {
        case "added", "path":
            if wanted == "added" {
                tools.folders = [tools.home + "/bin"]
                try? files.createDirectory(atPath: tools.folders[0], withIntermediateDirectories: true)
            }
            for part in Part.allCases { try? tools.add(part) }
        case "taken":
            for place in Part.allCases.map({ tools.places($0)[0] }) {
                try? files.createDirectory(atPath: place, withIntermediateDirectories: true)
            }
        case "fails": tools.home = "/System"
        case "none": (tools.command, tools.skill) = (nil, nil)
        default: break
        }
        return tools
    }

    private var ownFolder: String { home + "/.local/bin" }

    func state(_ part: Part) -> State {
        guard source(part) != nil else { return .unavailable }
        let places = places(part)
        if let ours = places.first(where: { isCurrent($0, part) }) { return .added(ours) }
        // Another `clm` anywhere Terminal looks would run in place of ours, or ours in place of it.
        if let other = places.first(where: { Paths.exists($0) && !isOurs($0, part) }) { return .taken(other) }
        return .missing
    }

    /// Terminal does not look in `~/.local/bin` until told to.
    func needsPath(_ command: State?) -> Bool { command == .added(ownFolder + "/clm") }
    static let pathLine = #"export PATH="$HOME/.local/bin:$PATH""#

    /// Adds one part. A skill is no use without `clm`, so it brings that along.
    func add(_ part: Part) throws {
        if part != .command {
            // Another `clm` is there: the skill would have agents run that one.
            if case .taken(let path) = state(.command) { throw Problem(message: taken(path)) }
            if state(.command) == .missing { try add(.command) }
        }
        guard let source = source(part) else { throw Problem(message: L10n.t("This copy of LightMac does not include it.")) }
        // Opened from the disk image or straight from Downloads, the app's path is gone the next time.
        if source.hasPrefix("/Volumes/") || source.contains("/AppTranslocation/") {
            throw Problem(message: L10n.t("Move LightMac to Applications first, then open it and try again."))
        }
        switch state(part) {
        case .added, .unavailable: return
        case .taken(let path): throw Problem(message: taken(path))
        case .missing: break
        }
        let place = target(part)
        let folder = folder(part)
        do {
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        } catch {
            throw Problem(message: L10n.t("LightMac could not write to %@.", short(folder)))
        }
        // An old link of ours, from where the app was before.
        if isOurs(place, part) { takeAway(place, part) }
        // Fails when something took the place meanwhile, so nothing is ever written over.
        guard symlink(source, place) == 0 else {
            throw Problem(message: errno == EEXIST ? taken(place) : L10n.t("LightMac could not write to %@.", short(folder)))
        }
    }

    /// Takes away our links to one part. What they lead to stays.
    func remove(_ part: Part) throws {
        for place in places(part) where isOurs(place, part) {
            guard takeAway(place, part) else {
                throw Problem(
                    message: L10n.t("LightMac could not write to %@.", short((place as NSString).deletingLastPathComponent)))
            }
        }
    }

    /// The one place a link goes. Looked at again right here: only a link of ours, and `unlink` never follows one.
    @discardableResult private func takeAway(_ ownLink: String, _ part: Part) -> Bool { isOurs(ownLink, part) && unlink(ownLink) == 0 }

    func taken(_ path: String) -> String { L10n.t("Something else is already at %@. Move it away first.", short(path)) }

    /// `~` for the tools' own home, which for the fakes is not this Mac's.
    func short(_ path: String) -> String { path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path }

    private func source(_ part: Part) -> String? { part == .command ? command : skill }

    /// The folder a part goes in, for the row before it is added.
    func folder(_ part: Part) -> String { (target(part) as NSString).deletingLastPathComponent }

    private func places(_ part: Part) -> [String] {
        switch part {
        case .command: (folders + [ownFolder]).map { $0 + "/clm" }
        case .claude: [home + "/.claude/skills/lightmac"]
        case .agents: [home + "/.agents/skills/lightmac"]
        }
    }

    private func target(_ part: Part) -> String {
        guard part == .command else { return places(part)[0] }
        return (folders.first { access($0, W_OK) == 0 } ?? ownFolder) + "/clm"
    }

    private func leads(_ path: String) -> String? { try? FileManager.default.destinationOfSymbolicLink(atPath: path) }

    private func isCurrent(_ path: String, _ part: Part) -> Bool { leads(path).map { $0 == source(part) } ?? false }

    private func isOurs(_ path: String, _ part: Part) -> Bool {
        guard let to = leads(path) else { return false }
        return to == source(part) || to.hasSuffix("/" + (part == .command ? Self.commandEnd : Self.skillEnd))
    }
}
