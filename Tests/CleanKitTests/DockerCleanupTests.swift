import Foundation
import Testing

@testable import CleanKit

/// Answers like a local Docker and records every command. Runs nothing.
final class FakeDocker: @unchecked Sendable {
    private let lock = NSLock()
    private var log: [[String]] = []
    var host = "unix:///Users/x/.docker/run/docker.sock"
    var pruneStatus: Int32 = 0
    var df = """
        {"Type":"Images","Reclaimable":"1.2GB (40%)"}
        {"Type":"Containers","Reclaimable":"300MB (10%)"}
        {"Type":"Local Volumes","Reclaimable":"5GB (90%)"}
        {"Type":"Build Cache","Reclaimable":"800MB"}
        """
    var calls: [[String]] { lock.withLock { log } }
    var runner: CommandRunner {
        CommandRunner { [self] argv, _ in
            lock.withLock { log.append(argv) }
            switch argv.prefix(3).joined(separator: " ") {
            case "docker context inspect": return CommandResult(status: 0, output: #"{"Endpoints":{"docker":{"Host":"\#(host)"}}}"#)
            case "docker system df": return CommandResult(status: 0, output: df)
            default: return CommandResult(status: pruneStatus, output: "")
            }
        }
    }
}

@Test func dockerCountsOnlyBuildCacheAndImages() {
    let d = FakeDocker()
    #expect(DockerCleanup(runner: d.runner, env: [:]).reclaimable() == 2_000_000_000, "volumes and containers are never counted")
}

@Test func dockerPruneRunsExactlyTheTwoCommands() {
    let d = FakeDocker()
    #expect(DockerCleanup(runner: d.runner, env: [:]).prune())
    let runs = d.calls.filter { $0.contains("prune") }
    #expect(runs == [["docker", "builder", "prune", "-f", "--filter", "until=168h"], ["docker", "image", "prune", "-f"]])
}

@Test func aRemoteDockerIsNeverAskedOrPruned() {
    let d = FakeDocker()
    #expect(DockerCleanup(runner: d.runner, env: ["DOCKER_HOST": "tcp://10.0.0.2:2376"]).reclaimable() == nil)
    #expect(!DockerCleanup(runner: d.runner, env: ["DOCKER_HOST": "ssh://box"]).prune())
    #expect(d.calls.isEmpty, "DOCKER_HOST elsewhere: no command at all")
    d.host = "tcp://10.0.0.2:2376"
    #expect(!DockerCleanup(runner: d.runner, env: [:]).prune())
    #expect(!d.calls.contains { $0.contains("prune") }, "a remote context: only the context was read")
}

@Test func dockerClaimsOnlyWhatTheMacGotBack() {
    let gb: UInt64 = 1_000_000_000
    #expect(DockerCleanup.resultText(freedInside: 3 * gb, freeBefore: 10 * gb, freeAfter: 13 * gb) == "Docker freed \((3 * gb).bytesText).")
    let partial = DockerCleanup.resultText(freedInside: 3 * gb, freeBefore: 10 * gb, freeAfter: 11 * gb)
    #expect(partial.hasPrefix("Your Mac got back \(gb.bytesText) so far."), "only the measured part is claimed")
    #expect(partial.contains("Docker freed \((3 * gb).bytesText) inside its disk"))
    let shrank = DockerCleanup.resultText(freedInside: 3 * gb, freeBefore: 10 * gb, freeAfter: 9 * gb)
    #expect(shrank.hasPrefix("Your Mac got back 0 bytes so far."), "other apps writing meanwhile never make it negative")
    #expect(DockerCleanup.resultText(freedInside: 3 * gb, freeBefore: nil, freeAfter: 13 * gb).hasPrefix("Docker reports freeing"))
    #expect(DockerCleanup.resultText(freedInside: 0, freeBefore: 10 * gb, freeAfter: 10 * gb) == "Docker had nothing old to remove.")
}
