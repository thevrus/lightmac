// Pure parsers for the live facts: `top`'s log output, the power assertions macOS lists per
// process, and which app a process belongs to. Each takes text or plain values, so tests feed
// them captured samples.
import Foundation

/// One row of `top -l 2 -stats pid,cpu,mem,power,command`.
public struct TopRow: Sendable, Equatable {
    public var pid: Int32
    public var cpu: Double
    public var memoryBytes: UInt64
    public var power: Double?
    /// As `top` prints it: cut at 16 characters, may hold spaces.
    public var command: String
    /// From a `th` column, when asked for: "12" or "12/1" (all of them, then the running ones).
    public var threads: Int? = nil
}

public struct TopSample: Sendable, Equatable {
    public var rows: [TopRow]
    public var cpuBusy: Double?
    public var processCount: Int?
}

public enum TopParser {
    /// Reads the last sample of `top -l N`. The first sample's CPU numbers cover no time, so only the last counts.
    /// Rows that cannot be read are skipped, never guessed.
    public static func parse(_ text: String) -> TopSample {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let header = lines.lastIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("PID") }) else {
            return TopSample(rows: [], cpuBusy: cpuBusy(lines), processCount: processCount(lines))
        }
        let columns = lines[header].split(whereSeparator: \.isWhitespace).map { $0.uppercased() }
        var rows: [TopRow] = []
        for line in lines[(header + 1)...] {
            if let row = row(line, columns: columns) { rows.append(row) }
        }
        return TopSample(rows: rows, cpuBusy: cpuBusy(lines), processCount: processCount(lines))
    }

    /// One process line. Numbers come first; the command is the rest of the line, spaces and all.
    static func row(_ line: String, columns: [String]) -> TopRow? {
        let tokens = line.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let commandAt = columns.firstIndex(of: "COMMAND"), commandAt == columns.count - 1 else {
            return nil  // only the command-last layout is read: it is the one we ask for
        }
        guard tokens.count > commandAt, let pidAt = columns.firstIndex(of: "PID"), let pid = Int32(tokens[pidAt]) else { return nil }
        func value(_ name: String) -> String? { columns.firstIndex(of: name).map { tokens[$0] } }
        guard let cpuText = value("%CPU"), let cpu = Double(cpuText) else { return nil }
        let mem = value("MEM").flatMap(memory) ?? 0
        let power = value("POWER").flatMap { Double($0) }
        let command = tokens[commandAt...].joined(separator: " ")
        let threads = value("#TH").flatMap { Int($0.prefix { $0.isNumber }) }
        return TopRow(pid: pid, cpu: cpu, memoryBytes: mem, power: power, command: command, threads: threads)
    }

    /// "863M-", "6288K+", "1.2G", "512B", "0B" in bytes. The trailing sign is the change since the last sample.
    public static func memory(_ text: String) -> UInt64? {
        var t = text
        while let last = t.last, "+-*".contains(last) { t.removeLast() }
        guard let unit = t.last else { return nil }
        let scale: Double
        switch unit {
        case "B": scale = 1
        case "K": scale = 1024
        case "M": scale = 1024 * 1024
        case "G": scale = 1024 * 1024 * 1024
        case "T": scale = 1024 * 1024 * 1024 * 1024
        default:
            return Double(t).map { UInt64(max(0, $0)) }
        }
        guard let n = Double(t.dropLast()), n >= 0 else { return nil }
        return UInt64(n * scale)
    }

    /// "CPU usage: 3.71% user, 10.35% sys, 85.93% idle" → 0.1407.
    static func cpuBusy(_ lines: [String]) -> Double? {
        guard let line = lines.last(where: { $0.hasPrefix("CPU usage:") }),
            let idleRange = line.range(of: "% idle")
        else { return nil }
        let before = line[..<idleRange.lowerBound]
        guard let idle = before.split(separator: " ").last.flatMap({ Double($0) }), (0...100).contains(idle) else { return nil }
        return (100 - idle) / 100
    }

    static func processCount(_ lines: [String]) -> Int? {
        guard let line = lines.last(where: { $0.hasPrefix("Processes:") }) else { return nil }
        return line.dropFirst("Processes:".count).split(separator: " ").first.flatMap { Int($0) }
    }
}

public enum ProcessGroups {
    /// The app a process belongs to, by its executable's path ("…/Google Chrome.app/…/Google Chrome
    /// Helper.app/…" → "Google Chrome"; "…/Xcode.app/Contents/Developer/Applications/Simulator.app/…"
    /// → "Simulator"). Without a path, or outside any app, the process's own name.
    public static func owner(path: String?, command: String) -> String {
        guard let path, !path.isEmpty else { return command }
        if let bundle = bundle(of: path) { return String((bundle as NSString).lastPathComponent.dropLast(4)) }
        return path.split(separator: "/").last.map(String.init) ?? command
    }

    /// The path of the app bundle a process belongs to, or nil outside any app. An app inside
    /// another app's parts (Frameworks, Helpers, XPCServices, PlugIns, LoginItems) is a helper of
    /// that app; one in `Contents/Applications` or `Contents/Developer/Applications` is an app of its own.
    public static func bundle(of path: String) -> String? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        var owner: Int?
        for (i, part) in parts.enumerated() where part.hasSuffix(".app") && i < parts.count - 1 {
            guard let outer = owner else {
                owner = i
                continue
            }
            let between = parts[(outer + 1)..<i].joined(separator: "/")
            if between == "Contents/Applications" || between == "Contents/Developer/Applications" { owner = i }
        }
        return owner.map { parts[0...$0].joined(separator: "/") }
    }

    public static func rollUp(_ rows: [TopRow], path: (Int32) -> String?) -> [ProcessRow] {
        var byName: [String: ProcessRow] = [:]
        var order: [String] = []
        // `top` itself is the sampler, not something the user runs.
        for r in rows where r.command != "top" {
            let name = owner(path: path(r.pid), command: r.command)
            if var g = byName[name] {
                g.processes += 1
                g.cpu += r.cpu
                g.memoryBytes += r.memoryBytes
                if let p = r.power { g.energy = (g.energy ?? 0) + p }
                byName[name] = g
            } else {
                byName[name] = ProcessRow(name: name, cpu: r.cpu, memoryBytes: r.memoryBytes, energy: r.power)
                order.append(name)
            }
        }
        return order.compactMap { byName[$0] }
    }
}

public enum SleepBlockers {
    /// Assertion types that keep the Mac or its display awake.
    static let kinds: [String: String] = [
        "PreventUserIdleSystemSleep": "system sleep", "PreventSystemSleep": "system sleep", "NoIdleSleepAssertion": "system sleep",
        "PreventUserIdleDisplaySleep": "display sleep", "NoDisplaySleepAssertion": "display sleep",
    ]

    /// From `IOPMCopyAssertionsByProcess`: process id → that process's assertions. `name` gives a
    /// process's name. macOS's own "keep awake while the display is on" (powerd) is left out: it is
    /// how every Mac works, not something keeping this one awake.
    /// `app` names the app bundle a process runs from (nil outside any app); `me` is LightMac's own process.
    public static func from(
        _ byPID: [Int32: [[String: Any]]], name: (Int32) -> String?, app: (Int32) -> String? = { _ in nil }, me: Int32 = -1
    ) -> [SleepBlocker] {
        var out: [SleepBlocker] = []
        for pid in byPID.keys.sorted() {
            let process = name(pid) ?? "process \(pid)"
            if process == "powerd" { continue }
            for a in byPID[pid] ?? [] {
                guard let type = a["AssertType"] as? String, let what = kinds[type] else { continue }
                if let level = (a["AssertLevel"] as? NSNumber)?.intValue, level == 0 { continue }
                let reason = (a["AssertName"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                let behalfPID = (a["AssertionOnBehalfOfPID"] as? NSNumber).map { Int32(truncatingIfNeeded: $0.intValue) }
                let behalf = behalfPID.flatMap(name)
                let owner = behalfPID.flatMap(app) ?? app(pid)
                let b = SleepBlocker(
                    process: process, what: what, reason: reason, onBehalfOf: behalf, app: owner, isSelf: pid == me || behalfPID == me)
                if !out.contains(b) { out.append(b) }
            }
        }
        // System sleep matters more than the display.
        return out.sorted { ($0.what == "system sleep" ? 0 : 1) < ($1.what == "system sleep" ? 0 : 1) }
    }
}
