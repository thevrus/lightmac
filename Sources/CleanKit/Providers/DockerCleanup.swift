import Foundation

/// Docker's own prune, run only from the Developer page's button after a question. It is permanent (no Trash), so it is
/// never part of one-click Clean. These are Docker's
/// documented flags.
public struct DockerCleanup: Sendable {
    /// Exactly what the button runs, in this order: build cache unused for a week, then images no tag and no container
    /// points at. Never `-a`, never volumes or containers.
    public static let commands: [[String]] = [
        ["docker", "builder", "prune", "-f", "--filter", "until=168h"],
        ["docker", "image", "prune", "-f"],
    ]

    var runner: CommandRunner
    var env: [String: String]
    /// Really free space on the volume that holds Docker's disk, read before and after the prune. Nil: unreadable.
    var freeSpace: @Sendable () -> UInt64?

    public init(
        runner: CommandRunner, env: [String: String] = ProcessInfo.processInfo.environment,
        freeSpace: @escaping @Sendable () -> UInt64? = DockerCleanup.homeVolumeFree
    ) {
        self.runner = runner
        self.env = env
        self.freeSpace = freeSpace
    }

    public static let none = DockerCleanup(runner: .none, env: [:], freeSpace: { nil })

    /// Free space now, not counting what macOS could purge. Docker Desktop keeps its disk in the home folder's Library.
    public static let homeVolumeFree: @Sendable () -> UInt64? = {
        let v = try? FileManager.default.homeDirectoryForCurrentUser.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        return v?.volumeAvailableCapacity.map { UInt64(max(0, $0)) }
    }

    public func measuredFree() -> UInt64? { freeSpace() }

    /// One sentence after a finished prune. Docker frees space inside its own disk image, and macOS gets it back only
    /// when that image shrinks, so the Mac's free space is measured before and after and only what came back is
    /// claimed. `freedInside` is what `docker system df` stopped counting.
    public static func resultText(freedInside: UInt64, freeBefore: UInt64?, freeAfter: UInt64?) -> String {
        guard freedInside > 0 else { return "Docker had nothing old to remove." }
        guard let before = freeBefore, let after = freeAfter else {
            return "Docker reports freeing \(freedInside.bytesText). Free space could not be measured."
        }
        let back = after > before ? after - before : 0
        if back >= freedInside { return "Docker freed \(freedInside.bytesText)." }
        return "Your Mac got back \(back.bytesText) so far. Docker freed \(freedInside.bytesText) inside its disk, "
            + "and macOS may get the rest back later, when Docker shrinks its disk."
    }

    /// Only a daemon on this Mac: `DOCKER_HOST` unset or a unix socket, and the context's endpoint a unix socket.
    /// A remote daemon would be a network call, and its disk is not this Mac's.
    public func isLocal() -> Bool {
        guard Providers.dockerHostIsLocal(env),
            let ctx = runner.run(["docker", "context", "inspect", "--format", "{{json .}}"], 5), ctx.status == 0
        else { return false }
        return Providers.isLocalSocket(contextJSON: ctx.output)
    }

    /// What `docker system df` says the build cache and the images could give back. It counts every unused image, and the
    /// button takes only untagged ones, so this is the most it frees. Nil when Docker is not local or not running.
    public func reclaimable() -> UInt64? {
        guard isLocal(), let df = runner.run(["docker", "system", "df", "--format", "{{json .}}"], 15), df.status == 0 else { return nil }
        return Self.reclaimable(dfOutput: df.output)
    }

    static func reclaimable(dfOutput: String) -> UInt64 {
        var total: UInt64 = 0
        for line in dfOutput.split(separator: "\n") {
            guard let v = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                let type = v["Type"] as? String, type == "Build Cache" || type == "Images"
            else { continue }
            total += Providers.parseSize(v["Reclaimable"] as? String ?? "0B")
        }
        return total
    }

    /// Checks the daemon is still this Mac's, then runs the two commands. False when it did not run or one failed.
    public func prune() -> Bool {
        guard isLocal() else { return false }
        for command in Self.commands {
            guard let r = runner.run(command, 600), r.status == 0 else { return false }
        }
        return true
    }
}
