// Developer > Docker, on a fake runner. Nothing here runs docker.
import Foundation
import Testing

import CleanKit
@testable import ClmApp

@MainActor @Test func dockerAsksBeforeItPrunesAndSaysItCannotBeUndone() async {
    let calls = Locked<[[String]]>([])
    let runner = CommandRunner { argv, _ in
        calls.update { $0.append(argv) }
        let pruned = calls.get.contains { $0.contains("prune") }
        switch argv.prefix(3).joined(separator: " ") {
        case "docker context inspect": return CommandResult(status: 0, output: #"{"Endpoints":{"docker":{"Host":"unix:///d.sock"}}}"#)
        case "docker system df":
            return CommandResult(status: 0, output: #"{"Type":"Build Cache","Reclaimable":"\#(pruned ? "0B" : "2GB")"}"#)
        default: return CommandResult(status: 0, output: "")
        }
    }
    var services = Services.fakes
    let free = Locked<[UInt64]>([50_000_000_000, 50_500_000_000])
    services.docker = DockerCleanup(runner: runner, env: [:]) {
        var next: UInt64?
        free.update { next = $0.isEmpty ? nil : $0.removeFirst() }
        return next
    }
    let app = AppModel(services: services)
    await app.docker.load()
    #expect(app.docker.shows)
    #expect(app.docker.title == "Docker can free up to \(UInt64(2_000_000_000).bytesText)")
    #expect(DockerModel.note.contains("Can’t be undone. Docker downloads or rebuilds these."))
    #expect(!calls.get.contains { $0.contains("prune") }, "showing the number prunes nothing")
    app.docker.ask()
    #expect(app.docker.question?.button == "Remove")
    #expect(!calls.get.contains { $0.contains("prune") }, "asking prunes nothing")
    await app.docker.prune()
    #expect(calls.get.filter { $0.contains("prune") }.count == 2)
    #expect(free.get.isEmpty, "free space is read once before and once after")
    #expect(
        app.docker.result?.hasPrefix("Your Mac got back \(UInt64(500_000_000).bytesText) so far.") == true,
        "only the 0.5 GB macOS got back is claimed, not the 2 GB Docker freed inside its disk")
}

@MainActor @Test func noDockerNoRow() async {
    let app = AppModel(services: .fakes)
    await app.docker.load()
    #expect(!app.docker.shows)
}
