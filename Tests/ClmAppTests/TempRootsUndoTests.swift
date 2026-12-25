// Clean's Undo puts back what Clean took from this account's temporary folder. Clean takes it with the clean remover;
// Undo uses the uninstall remover `Services.removers` builds. A fixture inside `$TMPDIR`, with a fake home inside it, stands
// in: nothing here reaches the real home or Trash.
import Foundation
import Testing
import Uninstall

@testable import CleanExec
@testable import CleanKit
@testable import ClmApp

@Test func cleanUndoPutsBackAnItemFromThePerUserTempFolder() async throws {
    let fm = FileManager.default
    let root = Paths.perUserFolders[0] + "/clm-temp-undo-" + UUID().uuidString
    defer { try? fm.removeItem(atPath: root) }
    let home = root + "/home", cache = root + "/clang/ModuleCache"
    let trash = FolderTrash(folder: root + "/Trash")
    for dir in [home, root + "/Trash", cache] { try fm.createDirectory(atPath: dir, withIntermediateDirectories: true) }
    let bytes = Data(repeating: 7, count: 5000)
    fm.createFile(atPath: cache + "/a.pcm", contents: bytes)

    let wired = Services.removers(
        clean: TrashRemover(scope: .clean, sandboxed: false, home: home, mover: trash), sandboxed: false, home: home,
        env: .fixture(root: root), mover: trash)
    let item = Item(
        path: cache, rule: "t", name: "ModuleCache", group: "caches", bucket: "caches", cost: .rebuild, tier: .junk, reasons: [],
        rebuild: nil, measure: Walker.measure(cache))
    let plan = wired.clean.plan([item], maxTier: .junk, picked: [])
    #expect(plan.items.map(\.path) == [cache], "\(plan.refused)")
    let record = try wired.clean.executeNow(plan)
    #expect(record.moved.map(\.original) == [cache])
    #expect(!fm.fileExists(atPath: cache))

    let back = try await wired.uninstall.undo(record.id)
    #expect(back.failed.isEmpty, "\(back.failed)")
    #expect(back.restored == [cache])
    #expect(fm.contents(atPath: cache + "/a.pcm") == bytes)
}
