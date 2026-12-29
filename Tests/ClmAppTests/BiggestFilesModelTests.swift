import Foundation
import Testing

@testable import CleanExec
@testable import CleanKit
@testable import ClmApp

/// A home in the system temp folder, its own Trash folder, and the real remover.
@MainActor private final class BiggestTree {
    let root = NSTemporaryDirectory() + "clm-biggest-model-" + UUID().uuidString
    var home: String { root + "/home" }
    var iso: String { home + "/Downloads/big.iso" }

    init() throws {
        try FileManager.default.createDirectory(atPath: home + "/Downloads", withIntermediateDirectories: true)
        try Data(repeating: 1, count: 50_000).write(to: URL(fileURLWithPath: iso))
    }
    deinit { try? FileManager.default.removeItem(atPath: root) }

    func model(_ files: [BigFile]) -> BiggestFilesModel {
        var services = Services.fakes(
            remover: TrashRemover(
                guardian: RemovalGuard(home: home, allowed: [], uid: getuid(), openFiles: { _ in OpenFiles(held: []) }),
                mover: FolderTrash(folder: root + "/Trash")))
        services.biggestFiles = { _ in BiggestFilesReport(files: files) }
        let model = BiggestFilesModel(services: services, removals: Removals())
        model.mover.lastScan = { Report(scannedAt: Int64(Date().timeIntervalSince1970), seconds: 0, items: []) }
        return model
    }
}

@MainActor @Test func biggestFilesMovesOnlyAfterTheQuestionAndUndoBringsTheRowBack() async throws {
    let tree = try BiggestTree()
    let file = BigFile(path: tree.iso, bytes: 50_000, modified: Date())
    let model = tree.model([file])
    #expect(model.phase == .idle && model.files.isEmpty, "nothing is read before the button")
    await model.look()
    #expect(model.files == [file])

    model.ask(file)
    #expect(model.mover.question != nil && model.mover.moved == nil)
    #expect(FileManager.default.fileExists(atPath: tree.iso), "asking moves nothing")

    await model.mover.trash(FolderEntry(path: file.path, name: file.name, isFolder: false, bytes: file.bytes), warned: [])
    #expect(model.mover.failure == nil && model.files.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: tree.iso))

    await model.mover.undo()
    #expect(model.files == [file] && FileManager.default.fileExists(atPath: tree.iso))
}

@MainActor @Test func biggestFilesNeverAsksAboutAProtectedFile() async throws {
    let tree = try BiggestTree()
    let file = BigFile(path: tree.home + "/Movies/a.mov", bytes: 1, modified: Date(), movable: false)
    let model = tree.model([file])
    await model.look()
    model.ask(file)
    #expect(model.mover.question == nil && model.mover.moved == nil)
}

@MainActor @Test func biggestFilesSaysOnlyWhatMacOSKnows() {
    let now = Date()
    func note(_ opened: BigFile.Opened) -> String {
        BiggestFilesModel.note(BigFile(path: "/a", bytes: 1, modified: now.addingTimeInterval(-90 * 86_400), opened: opened), now: now)
    }
    #expect(note(.at(now.addingTimeInterval(-400 * 86_400))).hasPrefix(L10n.t("Last opened %@", "")))
    #expect(note(.never(arrived: nil)) == L10n.t("Never opened"))
    #expect(note(.unknown).hasPrefix(L10n.t("Last changed %@", "")))
}

@MainActor @Test func biggestFilesShowsTheHomeFolderAsATilde() {
    func place(_ rel: String) -> String { BiggestFilesModel.place(BigFile(path: Paths.home + "/" + rel, bytes: 1, modified: Date())) }
    #expect(place("a.zip") == "~")
    #expect(place("Downloads/a.zip") == "~/Downloads")
}
