// "What is Homebrew running in the background", "is postgres running": the answer from Homebrew's services list,
// written by code. It lists and points to My Mac > Homebrew services; Ask itself never starts or stops anything.
import Foundation

enum BrewServicesAnswer {
    /// Services people ask about by name, one word each. "php-fpm" is asked as "php fpm"; "php" alone is the language.
    static let serviceWords: Set<String> = [
        "postgres", "postgresql", "redis", "mysql", "mariadb", "mongodb", "mongo", "nginx", "httpd", "apache", "memcached",
        "rabbitmq", "elasticsearch", "opensearch", "dnsmasq", "unbound", "valkey", "kafka", "zookeeper", "influxdb", "minio", "caddy",
        "traefik", "ollama",
    ]
    /// Homebrew updating or installing itself is not about its services.
    static let homebrewWork = [
        "update", "updates", "updated", "updating", "upgrade", "upgrades", "upgraded", "upgrading", "install", "installs",
        "installed", "installing",
    ]
    static let fillers: [[String]] = [
        ["please"], ["how", "do", "i"], ["how", "can", "i"], ["can", "you"], ["can", "i"], ["should", "i"],
    ]
    static let closers: [[String]] = [
        ["at", "the", "moment"], ["right", "now"], ["on", "my", "mac"], ["now"], ["yet"], ["again"], ["currently"], ["still"],
    ]
    static let states: [[String]] = [
        ["running", "or", "not"], ["on", "or", "off"], ["up", "or", "down"], ["running"], ["up"], ["down"], ["on"], ["off"],
        ["started"], ["stopped"],
    ]

    /// `q` is `AskRouter.padded`. A miss keeps the question's old route; only these shapes are services questions:
    /// (a) the phrase "homebrew service(s)" or "brew service(s)", unless Homebrew is updating or installing;
    /// (b) after fillers and closers are trimmed, exactly "[is|are|has|did|was] [my|the|the installed]? <service> [still]?
    ///     <state>" or "[stop|start|restart] [my|the]? <service>", with nothing after.
    static func asked(_ q: String) -> Bool {
        func has(_ words: [String]) -> Bool { words.contains { q.contains(" \($0) ") } }
        if has(["homebrew services", "brew services", "homebrew service", "brew service"]) && !has(homebrewWork) { return true }
        return runState(trimmed(q.split(separator: " ").map(String.init)))
    }

    static func trimmed(_ words: [String]) -> [String] {
        var w = words[...]
        var changed = true
        while changed {
            changed = false
            for f in fillers where w.starts(with: f) {
                w = w.dropFirst(f.count)
                changed = true
            }
            for c in closers where w.count > c.count && Array(w.suffix(c.count)) == c {
                w = w.dropLast(c.count)
                changed = true
            }
        }
        return Array(w)
    }

    /// The index just after a service name starting at `i`, or nil when none starts there.
    static func service(_ w: [String], at i: Int) -> Int? {
        guard i < w.count else { return nil }
        if w[i] == "php", i + 1 < w.count, w[i + 1] == "fpm" { return i + 2 }
        return serviceWords.contains(w[i]) ? i + 1 : nil
    }

    static func runState(_ w: [String]) -> Bool {
        guard let first = w.first else { return false }
        var i = 1
        if ["stop", "start", "restart"].contains(first) {
            if i < w.count, ["my", "the"].contains(w[i]) { i += 1 }
            return service(w, at: i) == w.count
        }
        guard ["is", "are", "has", "did", "was"].contains(first) else { return false }
        if i < w.count, w[i] == "my" {
            i += 1
        } else if i < w.count, w[i] == "the" {
            i += 1
            if i < w.count, w[i] == "installed" { i += 1 }
        }
        guard var j = service(w, at: i) else { return false }
        if j < w.count, w[j] == "still" { j += 1 }
        return states.contains { Array(w[j...]) == $0 }
    }

    static func answer(_ state: BrewServicesState?, question: String) -> AskAnswer {
        AskAnswer(text: text(state, question: question), items: [], source: .rules)
    }

    static let whereToAct = "To stop, start or restart one, open Status > About This Mac > Homebrew services."

    static func text(_ state: BrewServicesState?, question: String) -> String {
        guard let state else { return "Status > About This Mac > Homebrew services lists what Homebrew keeps running in the background." }
        let all: [BrewService]
        switch state {
        case .noHomebrew: return "Homebrew is not installed on this Mac, so it runs no services."
        case .failed(let why): return why
        case .loaded(let s): all = s
        }
        guard !all.isEmpty else { return "Homebrew has no services on this Mac, so it runs nothing in the background." }
        var out: [String] = []
        // "Is postgres running": the service the question names, first. "postgres" names "postgresql@16", "php-fpm" names
        // "php-fpm" (asked as "php fpm"), "mongodb" names "mongodb-community@7.0".
        let words = AskRouter.padded(question).split(separator: " ").map(String.init).filter { $0.count >= 3 }
        let named = all.filter { s in
            let base = s.name.lowercased().split(separator: "@").first.map(String.init) ?? s.name.lowercased()
            let parts = base.split { !$0.isLetter && !$0.isNumber }.map(String.init)
            return words.contains { base == $0 || parts.contains($0) || (base.hasPrefix($0) && $0.count >= 5) }
        }
        for s in named.prefix(3) {
            out.append("\(s.name): \(s.stateWords.lowercased()), \(s.loginWords).")
        }
        let running = all.filter(\.running)
        let n = all.count
        if running.isEmpty {
            out.append(n == 1 ? "Homebrew has 1 service and it is not running." : "Homebrew has \(n) services and none is running.")
        } else {
            let names = running.prefix(6).map(\.name).joined(separator: ", ") + (running.count > 6 ? " and \(running.count - 6) more" : "")
            let verb = running.count == 1 ? "is" : "are"
            out.append("\(running.count) of \(n) Homebrew service\(n == 1 ? "" : "s") \(verb) running: \(names).")
        }
        let atLogin = all.filter { $0.startsAtLogin && !$0.running }
        if !atLogin.isEmpty {
            out.append(
                "\(atLogin.count == 1 ? "1 more is" : "\(atLogin.count) more are") set to start at login: "
                    + atLogin.prefix(4).map(\.name).joined(separator: ", ") + ".")
        }
        let admin = all.filter(\.asAdmin)
        if !admin.isEmpty {
            out.append(
                "\(admin.count == 1 ? "1 was" : "\(admin.count) were") started as admin (\(admin.prefix(3).map(\.name).joined(separator: ", "))); "
                    + "LightMac will not change \(admin.count == 1 ? "it" : "them").")
        }
        out.append(whereToAct)
        return out.joined(separator: " ")
    }
}
