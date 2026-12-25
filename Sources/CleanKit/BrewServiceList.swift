// Homebrew services: what Homebrew keeps running in the background, read from `brew services info --all --json`
// (or `brew services list --json`). Values and words only; running brew is BrewKit's job.
import Foundation

public struct BrewService: Sendable, Equatable, Codable, Identifiable {
    public var id: String { name }
    public var name: String
    /// Homebrew's own word: started, scheduled, stopped, none, error, unknown, or one this version does not know.
    public var status: String
    public var running: Bool
    /// Registered with launchd, so it starts again at login (or at boot for a root service).
    public var startsAtLogin: Bool
    /// Who it runs as. Nil: not started, so nobody yet.
    public var user: String?
    public var file: String?
    public var pid: Int?
    public var exitCode: Int?
    /// Started with sudo (root, another user, or a plist in /Library/LaunchDaemons). LightMac never touches it.
    public var asAdmin: Bool

    public init(
        name: String, status: String, running: Bool, startsAtLogin: Bool, user: String? = nil, file: String? = nil, pid: Int? = nil,
        exitCode: Int? = nil, asAdmin: Bool = false
    ) {
        self.name = name
        self.status = status
        self.running = running
        self.startsAtLogin = startsAtLogin
        self.user = user
        self.file = file
        self.pid = pid
        self.exitCode = exitCode
        self.asAdmin = asAdmin
    }

    // MARK: Words

    public static let adminNote = "Started as admin; LightMac will not change it."

    public var stateWords: String {
        if running { return "Running" }
        switch status {
        case "scheduled": return "Runs on a schedule, not running now"
        case "error": return "Stopped with an error" + (exitCode.map { " (exit code \($0))" } ?? "")
        case "unknown": return "State unknown"
        default: return "Not running"
        }
    }

    public var loginWords: String {
        guard startsAtLogin else { return "does not start by itself" }
        return asAdmin ? "starts with the Mac" : "starts at login"
    }

    /// Nil when Homebrew names no user: then the words say nothing about one.
    public var userWords: String? { user.map { asAdmin ? "runs as \($0)" : "runs as you" } }

    /// "Running · starts at login · runs as you"; without the last part when no user is named.
    public var detail: String { ([stateWords, loginWords] + (userWords.map { [$0] } ?? [])).joined(separator: " · ") }
}

public enum BrewServicesState: Sendable, Equatable {
    case noHomebrew
    /// One plain sentence: brew failed, timed out or wrote something that is not the list.
    case failed(String)
    case loaded([BrewService])

    public var services: [BrewService] {
        if case .loaded(let s) = self { return s }
        return []
    }

    /// The one line on My Mac. Nil hides it (no Homebrew).
    public var line: String? {
        switch self {
        case .noHomebrew: return nil
        case .failed(let why): return why
        case .loaded(let s):
            if s.isEmpty { return "Homebrew services: none" }
            let n = s.filter(\.running).count
            return n == 0 ? "Homebrew services: none running" : "Homebrew services: \(n) running"
        }
    }
}

/// Reads Homebrew's JSON. Tolerant: unknown fields are ignored, missing ones get a safe value, an entry without a
/// name is skipped, and an unknown status is kept as it is.
public enum BrewServiceParser {
    public struct NotAList: Error {}

    /// `currentUser` tells a service run as this account from one started as admin.
    public static func parse(_ data: Data, currentUser: String) throws -> [BrewService] {
        guard let list = try? JSONSerialization.jsonObject(with: json(data)) as? [Any] else { throw NotAList() }
        return list.compactMap { entry -> BrewService? in
            guard let e = entry as? [String: Any], let name = e["name"] as? String, !name.isEmpty else { return nil }
            let status = (e["status"] as? String) ?? "unknown"
            let user = e["user"] as? String
            let file = e["file"] as? String
            let loadedFile = e["loaded_file"] as? String
            // `list --json` has no `running` or `registered`: the status says it.
            let running = (e["running"] as? Bool) ?? (status == "started")
            let registered = (e["registered"] as? Bool) ?? ["started", "scheduled", "error"].contains(status)
            let daemon = [file, loadedFile].contains { $0?.hasPrefix("/Library/LaunchDaemons/") == true }
            let admin = user == "root" || (user != nil && !(user ?? "").isEmpty && user != currentUser) || daemon
            return BrewService(
                name: name, status: status, running: running, startsAtLogin: registered, user: user, file: file,
                pid: number(e["pid"]), exitCode: number(e["exit_code"]), asAdmin: admin)
        }
    }

    static func number(_ v: Any?) -> Int? {
        if let n = v as? Int { return n }
        if let s = v as? String { return Int(s) }
        return nil
    }

    /// The JSON array in brew's output: anything brew printed before it is dropped.
    static func json(_ data: Data) -> Data {
        if data.first == UInt8(ascii: "[") { return data }
        guard let start = data.firstRange(of: Data("\n[".utf8)) else { return data }
        return data.subdata(in: data.index(after: start.lowerBound)..<data.endIndex)
    }
}
