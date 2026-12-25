// `homebrew` and `docker` are ported from another project: see NOTICE.
import Foundation

extension Providers {
    // MARK: Homebrew

    /// What `brew cleanup` would remove, sized from its dry run (`brew cleanup -n --prune=all`).
    /// Downloads in Homebrew's cache folder are skipped: a path rule already reports them.
    /// One item, review tier: Homebrew removes old versions with its own command, not by moving files.
    static func homebrew(
        _ rule: Rule, runner: CommandRunner, home: String, now: Int64, memory: URL? = nil,
        prefixes: [String] = Paths.homebrewPrefixes
    ) -> [Item] {
        // The dry run takes about 6 s. Its answer is kept beside the index until something is installed
        // or removed, or the day changes.
        let key = homebrewState(prefixes) + " day \(now / 86400)"
        let file = memory?.deletingLastPathComponent().appendingPathComponent("brew-cleanup.json")
        let known = file.flatMap { try? JSONDecoder().decode(BrewAnswer.self, from: Data(contentsOf: $0)) }
        let output: String
        if let known, known.key == key {
            output = known.output
        } else {
            guard let r = runner.run(["brew", "cleanup", "-n", "--prune=all"], 90), r.status == 0 else { return [] }
            output = r.output
            if let file, let data = try? JSONEncoder().encode(BrewAnswer(key: key, output: output)) {
                try? data.write(to: file, options: .atomic)
            }
        }
        let (bytes, count) = parseBrewCleanup(output, skipUnder: home + "/Library/Caches/Homebrew")
        guard bytes > 0 else { return [] }
        return [
            virtualItem(
                rule, path: "brew://cleanup", name: "Old Homebrew versions (\(count) entries)", bytes: bytes, files: UInt64(count),
                tier: .review, cost: Cost.none, reasons: ["superseded formula and cask versions"],
                command: "brew cleanup --prune=all", now: now)
        ]
    }

    struct BrewAnswer: Codable {
        var key: String
        var output: String
    }

    /// Changes whenever a formula or cask version is added or removed, linked or pinned.
    static func homebrewState(_ prefixes: [String]) -> String {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325  // FNV-1a
        func add(_ s: String) { for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 } }
        for prefix in prefixes {
            for folder in ["Cellar", "Caskroom", "var/homebrew/linked", "var/homebrew/pinned"] {
                let dir = prefix + "/" + folder
                add("\(dir) \(Dir.mtime(dir) ?? 0)\n")
                for name in (Dir.read(dir) ?? []).map(\.name).sorted() {
                    add("\(name) \(Dir.mtime(dir + "/" + name) ?? 0)\n")
                }
            }
        }
        return String(h, radix: 16)
    }

    /// Total size and entry count of the `Would remove: <path> (<n> files, <size>)` lines.
    static func parseBrewCleanup(_ output: String, skipUnder cache: String) -> (bytes: UInt64, count: Int) {
        var bytes: UInt64 = 0, count = 0
        for line in output.split(separator: "\n") {
            guard line.hasPrefix("Would remove: ") else { continue }
            let rest = String(line.dropFirst("Would remove: ".count))
            let path = rest.components(separatedBy: " (").first ?? ""
            if path == cache || path.hasPrefix(cache + "/") { continue }
            guard let size = rest.components(separatedBy: ", ").last?.trimmingCharacters(in: CharacterSet(charactersIn: ")")) else {
                continue
            }
            bytes += parseSize(size)
            count += 1
        }
        return (bytes, count)
    }

    // MARK: Docker

    /// Reclaimable space from `docker system df`, only when the daemon is a socket on this Mac
    /// (never a remote one, which would be a network call) and already running (the CLI never
    /// starts it). Review tier: pruning is Docker's own command, and volumes are data.
    static func docker(_ rule: Rule, runner: CommandRunner, now: Int64) -> [Item] {
        guard let ctx = runner.run(["docker", "context", "inspect", "--format", "{{json .}}"], 5), ctx.status == 0,
            isLocalSocket(contextJSON: ctx.output),
            let df = runner.run(["docker", "system", "df", "--format", "{{json .}}"], 15), df.status == 0
        else { return [] }
        return dockerItems(rule, dfOutput: df.output, now: now)
    }

    /// `DOCKER_HOST` overrides the context: when it names anything but a unix socket, the daemon
    /// is elsewhere and asking it would be a network call.
    static func dockerHostIsLocal(_ env: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        guard let host = env["DOCKER_HOST"], !host.isEmpty else { return true }
        return host.hasPrefix("unix://")
    }

    /// The docker context's endpoint is a unix socket (this Mac), not a TCP or SSH address.
    static func isLocalSocket(contextJSON: String) -> Bool {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(contextJSON.utf8)) as? [String: Any],
            let endpoints = obj["Endpoints"] as? [String: Any], let docker = endpoints["docker"] as? [String: Any],
            let host = docker["Host"] as? String
        else { return false }
        return host.hasPrefix("unix://")
    }

    static func dockerItems(_ rule: Rule, dfOutput: String, now: Int64) -> [Item] {
        var out: [Item] = []
        for line in dfOutput.split(separator: "\n") {
            guard let v = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                let type = v["Type"] as? String
            else { continue }
            let reclaim = parseSize(v["Reclaimable"] as? String ?? "0B")
            guard reclaim > 0 else { continue }
            let slug = type.lowercased().replacingOccurrences(of: " ", with: "-")
            let name: String, tier: Tier, cost: Cost, command: String?, why: String
            switch type {
            case "Build Cache":
                (name, tier, cost, command, why) = (
                    "Docker build cache", .review, .rebuild, "docker builder prune -f --filter until=168h",
                    "keeps build cache used in the last week"
                )
            case "Images":
                (name, tier, cost, command, why) = (
                    "Unused Docker images", .review, .redownload, "docker image prune -a -f", "images no container uses"
                )
            case "Containers":
                (name, tier, cost, command, why) = (
                    "Stopped Docker containers", .review, .data, "docker container prune -f", "may hold data in their layers"
                )
            case "Local Volumes":
                (name, tier, cost, command, why) = (
                    "Unused Docker volumes", .protected, .data, nil, "volumes hold databases: remove them yourself with docker volume rm"
                )
            default: continue
            }
            out.append(
                virtualItem(
                    rule, path: "docker://\(slug)", name: name, bytes: reclaim, tier: tier, cost: cost,
                    reasons: [why], command: command, now: now))
        }
        return out
    }
}
