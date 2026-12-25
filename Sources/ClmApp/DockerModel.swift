import CleanKit
import Foundation
import Observation

/// Developer > Docker: what Docker's own prune would give back, and one button that runs it after a question.
/// Permanent, so never part of Clean. Shown only while a Docker on this Mac answers.
@MainActor @Observable
final class DockerModel {
    /// The most the button frees, from `docker system df`. Nil: no local Docker running, so no row.
    private(set) var reclaimable: UInt64?
    private(set) var working = false
    /// After the button: what happened, in one sentence.
    private(set) var result: String?
    var question: ListedQuestion?

    private let docker: DockerCleanup
    init(docker: DockerCleanup) { self.docker = docker }

    var shows: Bool { (reclaimable ?? 0) > 0 || result != nil }
    var title: String { "Docker can free up to \((reclaimable ?? 0).bytesText)" }
    static let note = "Build cache unused for a week and untagged images. Can’t be undone. Docker downloads or rebuilds these."

    func load() async {
        guard !working else { return }
        let docker = docker
        reclaimable = await Background.run { docker.reclaimable() }
    }

    func ask() {
        guard !working, reclaimable != nil else { return }
        question = ListedQuestion(
            title: "Remove Docker’s Old Build Cache and Untagged Images?",
            message: "Can’t be undone. Docker downloads or rebuilds these. Containers, volumes and tagged images stay.",
            rows: [], button: "Remove"
        ) { [weak self] in Task { await self?.prune() } }
    }

    /// Runs `DockerCleanup.commands` and nothing else, then reads the number again. Says only what the Mac got back.
    func prune() async {
        guard !working else { return }
        working = true
        let docker = docker, before = reclaimable ?? 0
        let freeBefore = await Background.run { docker.measuredFree() }
        let done = await Background.run { docker.prune() }
        let freeAfter = await Background.run { docker.measuredFree() }
        reclaimable = await Background.run { docker.reclaimable() }
        working = false
        let freed = before > (reclaimable ?? 0) ? before - (reclaimable ?? 0) : 0
        result =
            done
            ? DockerCleanup.resultText(freedInside: freed, freeBefore: freeBefore, freeAfter: freeAfter)
            : "Docker did not finish. Nothing else was changed."
    }
}
