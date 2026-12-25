import CleanKit
import Foundation

/// The three things LightMac may do to a Homebrew service, each as the user, never with sudo.
/// Not `run`, `kill` or `cleanup`, and nothing that removes a service.
public enum BrewServiceAction: String, Sendable, CaseIterable {
    case start, stop, restart

    public var title: String {
        switch self {
        case .start: "Start"
        case .stop: "Stop"
        case .restart: "Restart"
        }
    }
}

public enum BrewServiceOutcome: Sendable, Equatable {
    case done
    /// Not run at all: no command reached brew.
    case refused(String)
    case failed(String)
}

/// The brew calls behind the services list and its buttons. `BrewRunner` is the real one; tests script one.
public protocol BrewServicesBrew: Sendable {
    func capture(_ arguments: [String]) async throws -> (status: Int32, output: Data)
    func run(_ arguments: [String], onLine: @Sendable (String) -> Void) async throws -> Int32
}

extension BrewRunner: BrewServicesBrew {}

/// Reads Homebrew's services and stops, starts or restarts one user-level service. Every command is
/// `brew services <info|list|start|stop|restart> ...` with stdin from /dev/null and no password helper, so brew can
/// never ask for an admin password; a service started as admin is refused before any command.
public struct BrewServicesControl: Sendable {
    /// Nil: no Homebrew on this Mac.
    public var brew: (any BrewServicesBrew)?
    public var currentUser: String
    public var timeout: Duration
    public var actionTimeout: Duration

    public init(
        brew: (any BrewServicesBrew)?, currentUser: String, timeout: Duration = .seconds(20), actionTimeout: Duration = .seconds(120)
    ) {
        self.brew = brew
        self.currentUser = currentUser
        self.timeout = timeout
        self.actionTimeout = actionTimeout
    }

    /// The Homebrew on this Mac, looked up now, or the one given.
    public static func live(
        homebrew: Homebrew? = Homebrew.locate(), base: [String: String] = ProcessInfo.processInfo.environment
    ) -> BrewServicesControl {
        let runner = homebrew.map { BrewRunner(brew: $0.brew, environment: environment(homebrew: $0, base: base)) }
        return BrewServicesControl(brew: runner, currentUser: NSUserName())
    }

    /// brew's usual environment, with no password helper and no catalog refresh.
    static func environment(homebrew: Homebrew, base: [String: String]) -> [String: String] {
        var env = homebrew.environment(base: base, askpass: nil)
        env.removeValue(forKey: "HOMEBREW_FORCE_API_AUTO_UPDATE")
        env.removeValue(forKey: "SUDO_ASKPASS")
        return env
    }

    public static let infoArguments = ["services", "info", "--all", "--json"]
    /// Homebrew versions without `info --all` answer this one.
    public static let listArguments = ["services", "list", "--json"]

    // MARK: The list

    public func list() async -> BrewServicesState {
        guard let brew else { return .noHomebrew }
        var last = BrewServicesState.failed("Homebrew could not list its services.")
        for arguments in [Self.infoArguments, Self.listArguments] {
            let got: (status: Int32, output: Data)?
            do {
                got = try await within(timeout) { try await brew.capture(arguments) }
            } catch {
                return .failed("LightMac could not run Homebrew to read its services.")
            }
            guard let got else { return .failed("Homebrew did not answer in time, so its services are not shown.") }
            guard got.status == 0 else {
                last = .failed("Homebrew could not list its services.")
                continue
            }
            guard let services = try? BrewServiceParser.parse(got.output, currentUser: currentUser) else {
                last = .failed("Homebrew's list of services could not be read.")
                continue
            }
            return .loaded(services)
        }
        return last
    }

    // MARK: Actions

    /// The command for one action, or why there is none. Only a name from Homebrew's own list, not an option,
    /// and not a service started as admin.
    public static func arguments(_ action: BrewServiceAction, _ name: String, in services: [BrewService]) -> Result<[String], Refusal> {
        guard !name.isEmpty, !name.hasPrefix("-") else { return .failure(Refusal("That is not a Homebrew service.")) }
        guard let service = services.first(where: { $0.name == name }) else {
            return .failure(Refusal("\(name) is not in Homebrew's list of services."))
        }
        guard !service.asAdmin else { return .failure(Refusal("\(name): \(BrewService.adminNote)")) }
        return .success(["services", action.rawValue, name])
    }

    public struct Refusal: Error, Equatable {
        public var message: String
        init(_ message: String) { self.message = message }
    }

    public func perform(_ action: BrewServiceAction, _ name: String, in services: [BrewService]) async -> BrewServiceOutcome {
        let arguments: [String]
        switch Self.arguments(action, name, in: services) {
        case .failure(let refusal): return .refused(refusal.message)
        case .success(let a): arguments = a
        }
        guard let brew else { return .refused("Homebrew is not installed.") }
        let output = ActionOutput()
        let status: Int32?
        do {
            status = try await within(actionTimeout) { try await brew.run(arguments) { output.read($0) } }
        } catch {
            return .failed("LightMac could not run Homebrew to \(action.rawValue) \(name).")
        }
        guard let status else {
            return .failed("Homebrew did not finish in time, so LightMac stopped waiting. Read the list again to see where \(name) is.")
        }
        let said = output.result
        if said.password {
            return .failed("Homebrew asked for an admin password to \(action.rawValue) \(name), and LightMac never gives one.")
        }
        if let error = said.error { return .failed("Homebrew could not \(action.rawValue) \(name): \(error)") }
        guard status == 0 else { return .failed("Homebrew could not \(action.rawValue) \(name) (it stopped with status \(status)).") }
        return .done
    }
}

/// Runs `work`, or gives up after `limit` and returns nil. Giving up cancels it, which stops brew's process group.
func within<T: Sendable>(_ limit: Duration, _ work: @escaping @Sendable () async throws -> T) async throws -> T? {
    try await withThrowingTaskGroup(of: T?.self) { group in
        group.addTask { try await work() }
        group.addTask {
            try await Task.sleep(for: limit)
            return nil
        }
        defer { group.cancelAll() }
        return try await group.next() ?? nil
    }
}

/// What one action's brew wrote: Homebrew's last error, and whether sudo wanted a password.
private final class ActionOutput: @unchecked Sendable {
    private let lock = NSLock()
    private var error: String?
    private var password = false

    func read(_ line: String) {
        lock.withLock {
            if let e = BrewOutput.error(in: line) { error = e }
            if BrewOutput.passwordFailed(line) { password = true }
        }
    }

    var result: (error: String?, password: Bool) { lock.withLock { (error, password) } }
}

// MARK: - Words

/// The question asked before an action: what it does and, in plain words, what stops working.
public struct BrewServiceConfirm: Sendable, Equatable {
    public var action: BrewServiceAction
    public var name: String
    public var title: String
    public var message: String
    public var button: String

    public init(_ action: BrewServiceAction, _ name: String) {
        self.action = action
        self.name = name
        title = "\(action.title) \(name)?"
        button = action.title
        switch action {
        case .stop: message = "It stops now and no longer starts at login. " + Self.impact(name)
        case .restart: message = "It stops and starts again right away, and starts at login from now on. " + Self.impact(name)
        case .start: message = "It starts now and every time you log in, and runs in the background until you stop it."
        }
    }

    /// What stops working while the service is down. A generic sentence for a service not named here.
    public static func impact(_ name: String) -> String {
        let base = name.split(separator: "@").first.map(String.init)?.lowercased() ?? name.lowercased()
        let connection: [String: String] = [
            "postgresql": "PostgreSQL", "postgres": "PostgreSQL", "mysql": "MySQL", "mariadb": "MariaDB", "redis": "Redis",
            "valkey": "Valkey", "mongodb-community": "MongoDB", "mongodb": "MongoDB", "rabbitmq": "RabbitMQ",
            "memcached": "memcached", "elasticsearch": "Elasticsearch", "opensearch": "OpenSearch", "kafka": "Kafka",
            "zookeeper": "ZooKeeper", "influxdb": "InfluxDB", "minio": "MinIO",
        ]
        if let product = connection[base] { return "Apps using \(product) will lose their connection." }
        let sites: [String: String] = ["nginx": "nginx", "httpd": "Apache (httpd)", "caddy": "Caddy", "traefik": "Traefik"]
        if let server = sites[base] { return "Sites served by \(server) will stop loading." }
        switch base {
        case "php": return "Sites that run PHP through php-fpm will stop loading."
        case "dnsmasq", "unbound": return "Names \(base) answers for will stop resolving."
        case "ollama": return "Apps using Ollama's local models will stop getting answers."
        default: return "Anything that uses \(name) will stop working until it runs again."
        }
    }
}

/// `clm services`: one line per service. Read-only.
public enum BrewServiceLines {
    public static func lines(_ state: BrewServicesState) -> [String] {
        switch state {
        case .noHomebrew: return ["Homebrew is not installed, so there are no Homebrew services."]
        case .failed(let why): return [why]
        case .loaded(let services):
            guard !services.isEmpty else { return ["Homebrew has no services on this Mac."] }
            let n = services.count, running = services.filter(\.running).count
            var out = ["\(n) Homebrew service\(n == 1 ? "" : "s"), \(running) running."]
            for s in services {
                out.append("  \(s.name) · \(s.detail)" + (s.asAdmin ? " · \(BrewService.adminNote)" : ""))
            }
            out.append(
                "Nothing was started or stopped. To stop, start or restart one, open Status > About This Mac > Homebrew services in LightMac."
            )
            return out
        }
    }
}
