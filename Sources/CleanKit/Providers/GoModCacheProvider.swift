import Darwin
import Foundation

extension Providers {
    /// A Go module cache outside `~/go`: the rule's own `params.paths`, and where Go is told to keep it.
    static func goModCache(
        _ rule: Rule, home: String, environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> [Scanner.Candidate] {
        var paths = rule.paramList("paths").map { $0.hasPrefix("~/") ? home + $0.dropFirst() : $0 }
        if let set = configuredModCache(home: home, environment: environment) { paths.append(set) }
        guard let realHome = Paths.real(home) else { return [] }
        // The imported rule has the default place, by whatever name it is reached.
        var seen = Set([Paths.real(home + "/go/pkg/mod")].compactMap { $0 })
        return paths.compactMap { raw in
            // Not `standardizingPath`: it drops a leading "/private", and a home under it would hold nothing.
            let path = "/" + raw.split(separator: "/").filter { $0 != "." }.joined(separator: "/")
            // Only a real folder inside the home that looks like a module cache: the setting can say anything.
            guard path.hasPrefix(home + "/"), !path.split(separator: "/").contains(".."), Paths.isDir(path),
                Paths.isDir(path + "/cache/download"), let real = Paths.real(path), real.hasPrefix(realHome + "/"),
                seen.insert(real).inserted
            else { return nil }
            let why = "Go makes these files read-only; moving the folder to the Trash still works"
            return Scanner.Candidate(path: path, rule: rule, fromEach: false, verdict: Verdict(reasons: [why]))
        }
    }

    /// GOMODCACHE, or `pkg/mod` under the first GOPATH folder: a variable set in the environment wins over Go's env
    /// file, key by key. `go` itself is never run: it may be a version manager's shim, or use the network.
    static func configuredModCache(home: String, environment: [String: String]) -> String? {
        // Read as `go` reads it: `KEY=value` to the end of the line, no quoting, other lines ignored.
        var vars: [String: String] = [:]
        for line in goEnvFile(home: home, environment: environment).split(separator: "\n") {
            guard let eq = line.firstIndex(of: "=") else { continue }
            vars[String(line[..<eq])] = String(line[line.index(after: eq)...])
        }
        for key in ["GOMODCACHE", "GOPATH"] where !(environment[key] ?? "").isEmpty { vars[key] = environment[key] }
        if let v = vars["GOMODCACHE"], v.hasPrefix("/") { return v }
        guard let first = vars["GOPATH"]?.split(separator: ":").first, first.hasPrefix("/") else { return nil }
        return first + "/pkg/mod"
    }

    /// The text of the file `GOENV` names, or of the default one. Empty for `GOENV=off`, and for a file that is not a
    /// regular one inside the home.
    private static func goEnvFile(home: String, environment: [String: String]) -> String {
        let set = environment["GOENV"] ?? ""
        let file = set.isEmpty ? home + "/Library/Application Support/go/env" : set
        var st = stat()
        guard file.hasPrefix("/"), let real = Paths.real(file), let realHome = Paths.real(home), real.hasPrefix(realHome + "/"),
            stat(real, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG
        else { return "" }
        return Dataless.offline { try? String(contentsOfFile: real, encoding: .utf8) } ?? ""
    }
}
