import CleanKit
import Foundation

/// A brew that answers `brew services` from a list in memory, for tests, fakes and screenshots. It records every
/// command it is given and changes its list the way Homebrew's help says each action does. It runs nothing.
public final class ScriptedServicesBrew: BrewServicesBrew, @unchecked Sendable {
    private let lock = NSLock()
    private var _calls: [[String]] = []
    private var services: [BrewService]

    public var listStatus: Int32 = 0
    public var listOutput: Data?
    /// The list never answers (until cancelled).
    public var hang = false
    /// brew cannot be started at all.
    public var spawnFails = false
    public var actionStatus: Int32 = 0
    public var actionLines: [String] = []

    public init(services: [BrewService]) { self.services = services }

    public var calls: [[String]] { lock.withLock { _calls } }

    /// The list changes outside LightMac (a service started with sudo, a formula uninstalled).
    public func replace(_ services: [BrewService]) { lock.withLock { self.services = services } }

    public func capture(_ arguments: [String]) async throws -> (status: Int32, output: Data) {
        lock.withLock { _calls.append(arguments) }
        if spawnFails { throw POSIXError(.ENOENT) }
        if hang { try await Task.sleep(for: .seconds(3600)) }
        if let listOutput { return (listStatus, listOutput) }
        let entries = lock.withLock { services }.map(Self.entry)
        return (listStatus, try JSONSerialization.data(withJSONObject: entries))
    }

    public func run(_ arguments: [String], onLine: @Sendable (String) -> Void) async throws -> Int32 {
        lock.withLock { _calls.append(arguments) }
        if spawnFails { throw POSIXError(.ENOENT) }
        for line in actionLines { onLine(line) }
        guard actionStatus == 0, arguments.count == 3, let action = BrewServiceAction(rawValue: arguments[1]) else { return actionStatus }
        lock.withLock {
            guard let i = services.firstIndex(where: { $0.name == arguments[2] }) else { return }
            let on = action != .stop
            services[i].running = on
            services[i].startsAtLogin = on
            services[i].status = on ? "started" : "none"
            services[i].pid = on ? 4242 : nil
        }
        return 0
    }

    /// One service in the shape of `brew services info --json`.
    static func entry(_ s: BrewService) -> [String: Any] {
        [
            "name": s.name, "status": s.status, "running": s.running, "registered": s.startsAtLogin, "user": s.user ?? NSNull(),
            "file": s.file ?? NSNull(), "pid": s.pid ?? NSNull(), "exit_code": s.exitCode ?? NSNull(),
        ]
    }
}
