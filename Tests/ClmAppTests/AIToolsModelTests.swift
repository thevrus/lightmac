// Clean > AI Tools: the page's model against the real remover on a temp home with its own Trash folder, a fake process
// list and a fake Ollama. Nothing here reaches the real home, the real Trash, `ollama` or `brew`.
import Darwin
import Foundation
import Synchronization
import Testing

@testable import CleanExec
@testable import CleanKit
@testable import ClmApp
import Uninstall

private let session = "0b9a5c4e-1111-4a5b-9c1d-2e3f4a5b6c7d"

private final class AIMac: @unchecked Sendable {
    let root = NSTemporaryDirectory() + "clmfm-ai-" + UUID().uuidString
    var home: String { root + "/home" }
    var trash: String { root + "/Trash" }
    let fm = FileManager.default

    var chat: String { home + "/.claude/projects/-Users-me-app/\(session).jsonl" }
    var chatFolder: String { home + "/.claude/projects/-Users-me-app/\(session)" }
    var memory: String { home + "/.claude/projects/-Users-me-app/memory/MEMORY.md" }
    var settings: String { home + "/.claude/settings.json" }
    let settingsText = """
        {
          "hooks": {
            "Stop": [ { "hooks": [ { "type": "command", "command": "~/.claude/hooks/gone.sh" }, { "type": "command", "command": "npx x" } ] } ]
          }
        }

        """

    init() throws {
        for (path, text, days) in [
            (chat, "chat", 400.0), (chatFolder + "/subagents/a.jsonl", "sub", 400), (memory, "memory", 400), (settings, settingsText, 5),
        ] {
            try fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            fm.createFile(atPath: path, contents: Data(text.utf8))
            age(path, days)
        }
        age(chatFolder + "/subagents", 400)
        age(chatFolder, 400)
        try fm.createDirectory(atPath: trash, withIntermediateDirectories: true)
    }
    deinit { try? fm.removeItem(atPath: root) }

    func age(_ path: String, _ days: Double) {
        let t = time(nil) - Int(days * 86400)
        var times = [timeval(tv_sec: t, tv_usec: 0), timeval(tv_sec: t, tv_usec: 0)]
        utimes(path, &times)
    }

    var ignoreStore: any IgnoreStore = MemoryIgnoreStore()

    var services: Services {
        let guardian = RemovalGuard(home: home, allowed: [], uid: getuid(), openFiles: { _ in OpenFiles(held: []) })
        let remover = TrashRemover(guardian: guardian, mover: FolderTrash(folder: trash))
        var services = Services.fakes(remover: remover, ignore: ignoreStore)
        services.uninstallRemover = UninstallRemover(inner: remover, caskrooms: [])
        let home = home
        let chats = AIChats(home: home)
        services.aiTools = AIToolsControl(
            chats: { chats.read() }, ollama: { OllamaReport() },
            removeModels: { _ in ([], []) }, leftovers: { LeftoverReport() }, configs: ToolConfigs(home: home, processes: { [] }),
            backups: home + "/Library/Application Support/LightMac/ConfigBackups")
        return services
    }

    func onDisk(_ path: String) -> Bool { lstatOf(path) != nil }
}

@MainActor @Test func chatsAreListedOnlyAfterAnAgeIsPicked() async throws {
    let mac = try AIMac()
    let model = AIToolsModel(services: mac.services, removals: Removals())
    await model.load()
    #expect(model.list(.claudeCode).units.count == 1)
    #expect(model.offered(.claudeCode).isEmpty, "Don’t list is the start")
    model.tickChats([mac.chat], true)
    #expect(model.tickedChats.isEmpty, "nothing to tick before an age is picked")
    model.setAge(.year, for: .claudeCode)
    #expect(model.offered(.claudeCode).map(\.id) == [mac.chat])
    #expect(model.tickedChats.isEmpty, "listed, never ticked for the user")
    model.tickChats([mac.chat], true)
    model.setAge(.none, for: .claudeCode)
    #expect(model.tickedChats.isEmpty && model.tickedBytes == 0, "a new age drops the ticks it no longer lists")
    // A fresh model (a new launch) starts at Don't list again.
    let again = AIToolsModel(services: mac.services, removals: Removals())
    await again.load()
    #expect(again.age(.claudeCode) == .none)
}

@MainActor @Test func chatsStartAtSettingsAgeAndProtectedChatsStay() async throws {
    let mac = try AIMac()
    let services = mac.services
    let settings = AppSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-ai"))!)
    let model = AIToolsModel(services: services, removals: Removals(), settings: settings)
    await model.load()
    #expect(model.age(.claudeCode) == .days90, "Settings' 90 days is the start")
    #expect(model.offered(.claudeCode).map(\.id) == [mac.chat])
    #expect(model.tickedChats.isEmpty, "listed, never ticked for the user")
    // This page's own pick is per tool: it does not rewrite Settings, and other tools still follow Settings.
    model.setAge(.months6, for: .claudeCode)
    #expect(settings.aiSessionAge == .days90)
    #expect(model.age(.codex) == .days90)
    settings.aiSessionAge = .year
    #expect(model.age(.codex) == .year, "a Settings change takes effect at once")
    #expect(model.age(.claudeCode) == .months6, "the page's own pick still wins for its tool")
    // Protecting the chat takes it off the list.
    try services.ignore.add(mac.chatFolder)
    model.refreshHidden()
    #expect(model.offered(.claudeCode).isEmpty, "a protected chat is not offered")
}

@MainActor @Test func protectedFileInsideATickedLeftoverFolderStays() async throws {
    let mac = try AIMac()
    let folder = mac.home + "/OldTool/models"
    let keep = folder + "/keep.gguf"
    try mac.fm.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: nil)
    mac.fm.createFile(atPath: keep, contents: Data("keep".utf8))
    var services = mac.services
    var report = LeftoverReport()
    report.offered = [
        ToolLeftover(tool: "OldTool", folder: mac.home + "/OldTool", items: [PathSize(path: folder, bytes: 10)], modelBytes: 0)
    ]
    let leftoversReport = report
    services.aiTools.leftovers = { leftoversReport }
    let model = AIToolsModel(services: services, removals: Removals())
    await model.load()
    model.tickLeftovers([folder], true)
    #expect(model.tickedLeftovers == [folder], "ticked before it was protected")
    try services.ignore.add(keep)
    await model.remove([folder])
    #expect(mac.onDisk(keep) && mac.onDisk(folder), "the folder holding a protected file does not move")
    #expect(model.removed?.record == nil)
    #expect(model.removed?.refused.first?.reason == "hidden in Settings, so LightMac leaves it alone")
}

@MainActor @Test func protectedSettingsFileIsNotEdited() async throws {
    let mac = try AIMac()
    let model = AIToolsModel(services: mac.services, removals: Removals())
    await model.load()
    let entry = try #require(model.configs.offered.first)
    model.tickConfigs([entry.id], true)
    try mac.services.ignore.add(mac.settings)
    await model.remove([entry.id])
    let data = try #require(mac.fm.contents(atPath: mac.settings))
    #expect(data == Data(mac.settingsText.utf8), "a protected settings file is left byte for byte")
    #expect(model.removed?.configs.isEmpty == true)
    #expect(model.removed?.refused.first?.reason == "hidden in Settings, so LightMac leaves it alone")
}

@MainActor @Test func damagedHiddenListStopsRemoval() async throws {
    let mac = try AIMac()
    var damaged = IgnoreList()
    damaged.damaged = true
    mac.ignoreStore = MemoryIgnoreStore(damaged)
    let model = AIToolsModel(services: mac.services, removals: Removals())
    await model.load()
    model.setAge(.year, for: .claudeCode)
    await model.remove([mac.chat])
    #expect(mac.onDisk(mac.chat))
    #expect(model.removed?.record == nil)
    #expect(model.removed?.refused.first?.reason == "your hidden list can't be read, so nothing is offered")
}

@MainActor @Test func protectedOllamaModelIsNotRemoved() async throws {
    let root = "/tmp/clmfm-models"
    let manifest = root + "/manifests/registry.ollama.ai/library/llama3/latest"
    var report = OllamaReport()
    report.models = [OllamaModel(name: "llama3:latest", manifest: manifest, blobs: ["sha256:abc": 10], pulled: 0)]
    report.offered = report.models
    report.serverUp = true
    let fixed = report
    let calls = Mutex<[[String]]>([])
    var services = Services.fakes()
    services.aiTools = AIToolsControl(
        chats: { [] }, ollama: { fixed },
        removeModels: { names in
            calls.withLock { $0.append(names) }
            return (names, [])
        }, leftovers: { LeftoverReport() }, configs: ToolConfigs(home: "/nonexistent-ai", processes: { [] }), backups: "/nonexistent-ai")
    let model = AIToolsModel(services: services, removals: Removals())
    await model.load()
    model.pickModels(["llama3:latest"], true)
    #expect(model.pickedModels == ["llama3:latest"], "picked before its blob was protected")
    try services.ignore.add(root + "/blobs/sha256-abc")
    await model.removeModels(["llama3:latest"])
    #expect(calls.withLock { $0 }.isEmpty, "ollama rm is never asked for a protected model")
    #expect(model.modelsLine?.hasPrefix("Nothing was removed") == true)
}

/// Protected after the press, while the page looks at the disk again: that still counts.
@MainActor @Test func aFolderProtectedDuringTheSecondLookStays() async throws {
    let mac = try AIMac()
    var services = mac.services
    let chats = AIChats(home: mac.home), store = services.ignore, chat = mac.chat
    let looks = Mutex(0)
    services.aiTools.chats = {
        let look = looks.withLock {
            $0 += 1
            return $0
        }
        if look == 2 { try? store.add(chat) }
        return chats.read()
    }
    let model = AIToolsModel(services: services, removals: Removals())
    await model.load()
    model.setAge(.year, for: .claudeCode)
    model.tickChats([mac.chat], true)
    await model.remove([mac.chat])
    #expect(looks.withLock { $0 } >= 2)
    #expect(mac.onDisk(mac.chat), "protected before anything moved, so it stays")
    #expect(model.removed?.refused.first?.reason == "hidden in Settings, so LightMac leaves it alone")
}

/// `ollama rm` cannot be undone: a model protected while an earlier one is being removed stays.
@MainActor @Test func aModelProtectedWhileAnotherIsRemovedStays() async throws {
    let root = "/tmp/clmfm-models", tags = root + "/manifests/registry.ollama.ai/library/"
    var report = OllamaReport()
    report.models = ["a", "b"].map {
        OllamaModel(name: $0 + ":latest", manifest: tags + $0 + "/latest", blobs: ["sha256:" + $0: 10], pulled: 0)
    }
    report.offered = report.models
    report.serverUp = true
    let fixed = report
    let calls = Mutex<[[String]]>([])
    var services = Services.fakes()
    let store = services.ignore
    services.aiTools = AIToolsControl(
        chats: { [] }, ollama: { fixed },
        removeModels: { names in
            calls.withLock { $0.append(names) }
            // The second layout's copy of `b`, which the report does not name.
            try? store.add(root + "/manifests-v2/registry.ollama.ai/library/b/latest")
            return (names, [])
        }, leftovers: { LeftoverReport() }, configs: ToolConfigs(home: "/nonexistent-ai", processes: { [] }), backups: "/nonexistent-ai")
    let model = AIToolsModel(services: services, removals: Removals())
    await model.load()
    model.pickModels(["a:latest", "b:latest"], true)
    await model.removeModels(["a:latest", "b:latest"])
    #expect(calls.withLock { $0 } == [["a:latest"]], "b was protected before its turn")
}

/// A model or a folder above it may itself be called "manifests": its files are still found.
@Test func aModelCalledManifestsIsStillProtected() {
    let root = "/tmp/manifests/models"
    let model = OllamaModel(
        name: "manifests:latest", manifest: root + "/manifests/registry.ollama.ai/library/manifests/latest", blobs: ["sha256:abc": 10],
        pulled: 0)
    var list = IgnoreList()
    #expect(!AIToolsModel.modelProtected(model, list))
    list.paths = [root + "/blobs/sha256-abc"]
    #expect(AIToolsModel.modelProtected(model, list))
    list.paths = [root + "/manifests-v2/registry.ollama.ai/library/manifests/latest"]
    #expect(AIToolsModel.modelProtected(model, list))
}

/// The list form gives what asking path by path gives.
@Test func manyPathsAreRefusedAsOneByOne() {
    var list = IgnoreList()
    list.paths = ["/h/keep", "/h/box/inner"]
    let paths = ["/h/keep", "/h/keep/a", "/h/box", "/h/other", "/h/keeper"]
    #expect(list.refused(paths) == Set(paths.filter { list.refusal(path: $0) != nil }))
    #expect(list.refused(paths) == ["/h/keep", "/h/keep/a", "/h/box"])
    #expect(IgnoreList().refused(paths).isEmpty)
    list.damaged = true
    #expect(list.refused(paths) == Set(paths), "a list that cannot be read refuses everything")
}

@MainActor @Test func chatsAndHooksGoToTheTrashAndUndoPutsEveryByteBack() async throws {
    let mac = try AIMac()
    let model = AIToolsModel(services: mac.services, removals: Removals())
    await model.load()
    model.setAge(.months6, for: .claudeCode)
    model.tickChats([mac.chat], true)
    let entry = try #require(model.configs.offered.first)
    #expect(model.configs.offered.count == 1 && entry.missing == mac.home + "/.claude/hooks/gone.sh")
    model.tickConfigs([entry.id], true)

    await model.remove([mac.chat, entry.id])
    #expect(model.failure == nil)
    let done = try #require(model.removed)
    #expect(done.refused.isEmpty, "\(done.refused)")
    #expect(Set(done.record?.moved.map(\.original) ?? []) == [mac.chat, mac.chatFolder])
    #expect(!mac.onDisk(mac.chat) && !mac.onDisk(mac.chatFolder))
    #expect(mac.onDisk(mac.memory), "memory/ never goes")
    for m in done.record?.moved ?? [] { #expect(mac.onDisk(m.trashed), "in the Trash, not deleted") }

    // The hook is gone from the file; its old copy is in the Trash.
    let change = try #require(done.configs.first)
    let edited = String(decoding: try #require(mac.fm.contents(atPath: mac.settings)), as: UTF8.self)
    #expect(!edited.contains("gone.sh") && edited.contains("npx x"))
    #expect(mac.fm.contents(atPath: change.trashed) == Data(mac.settingsText.utf8))
    #expect(!mac.onDisk(change.backup), "the copy moved to the Trash")
    #expect(model.movedLine?.hasSuffix("to the Trash, removed 1 entry") == true)

    await model.undo()
    #expect(model.undoNotes == [] && model.undoneLine == "Put back 3 items" && !model.canUndo)
    #expect(mac.fm.contents(atPath: mac.chat) == Data("chat".utf8) && mac.onDisk(mac.chatFolder + "/subagents/a.jsonl"))
    #expect(mac.fm.contents(atPath: mac.settings) == Data(mac.settingsText.utf8), "every byte back")
}

@MainActor @Test func undoLeavesASettingsFileThatChangedSince() async throws {
    let mac = try AIMac()
    let model = AIToolsModel(services: mac.services, removals: Removals())
    await model.load()
    let entry = try #require(model.configs.offered.first)
    model.tickConfigs([entry.id], true)
    await model.remove([entry.id])
    let change = try #require(model.removed?.configs.first)
    let later = Data(#"{"hooks":{}}"#.utf8)
    try later.write(to: URL(fileURLWithPath: mac.settings))

    await model.undo()
    #expect(model.undoNotes == ["settings.json changed since, so it was left alone. The old copy is in the Trash."])
    #expect(mac.fm.contents(atPath: mac.settings) == later, "the user’s newer file stays")
    #expect(model.keptCopies == [change.trashed] && mac.onDisk(change.trashed))

    // A press that moves nothing says so, and leaves where the old copy is on the page.
    await model.remove([mac.chat])
    #expect(model.movedLine == nil && model.undoNotes?.count == 1 && model.keptCopies == [change.trashed])
}

@MainActor @Test func onlyWhatTheQuestionNamedAndIsStillOfferedMoves() async throws {
    let mac = try AIMac()
    let model = AIToolsModel(services: mac.services, removals: Removals())
    await model.load()
    model.setAge(.months6, for: .claudeCode)
    model.tickChats([mac.chat], true)
    // Written to since it was listed: no longer old, so it stays and says why.
    mac.fm.createFile(atPath: mac.chat, contents: Data("resumed".utf8))
    await model.remove([mac.chat])
    #expect(mac.fm.contents(atPath: mac.chat) == Data("resumed".utf8))
    #expect(model.removed?.record == nil)
    #expect(model.movedLine == nil && !model.canUndo, "never \"Moved to the Trash\" when nothing did")
    #expect(model.stayed.map(\.path) == [mac.chat])
    #expect(model.removed?.refused.map(\.path) == [mac.chat])
}

@MainActor @Test func ollamaModelsGoOnlyThroughTheirOwnButton() async {
    var report = OllamaReport()
    report.models = [OllamaModel(name: "llama3:latest", manifest: "/m", blobs: ["a": 10], pulled: 0)]
    report.offered = report.models
    report.serverUp = true
    let fixed = report
    let calls = Mutex<[[String]]>([])
    var services = Services.fakes()
    services.aiTools = AIToolsControl(
        chats: { [] }, ollama: { fixed },
        removeModels: { names in
            calls.withLock { $0.append(names) }
            return (names, [])
        }, leftovers: { LeftoverReport() }, configs: ToolConfigs(home: "/nonexistent-ai", processes: { [] }), backups: "/nonexistent-ai")
    let model = AIToolsModel(services: services, removals: Removals())
    await model.load()
    model.pickModels(["llama3:latest"], true)
    #expect(model.tickedCount == 0 && model.tickedBytes == 0, "never part of the Trash button")
    await model.removeModels(["llama3:latest", "not-picked:1b"])
    #expect(calls.withLock { $0 } == [["llama3:latest"]])
    #expect(model.modelsLine == "Removed 1 model. Not in the Trash.")
}

/// Clean's own button is narrowed to the AI page's items: a chat or a settings file handed to it moves nothing, since
/// one click may take only what the plan offers (CleanModel.clean(only:)).
@MainActor @Test func aChatHandedToCleanMovesNothing() async throws {
    let remover = FakeRemover()
    let model = CleanModel(
        services: .fakes(remover: remover), removals: Removals(),
        settings: AppSettings(defaults: UserDefaults(suiteName: testSuite("clmfm-ai"))!))
    await model.scan()
    let chat = "/Users/me/.claude/projects/x/\(session).jsonl"
    await model.clean(only: [chat, "/Users/me/.claude/settings.json"])
    if case .cleaned = model.phase { Issue.record("Clean moved something") }
    #expect(remover.history().isEmpty)
}

/// After Undo puts a settings file back, the copy it came out of the Trash for goes back to the Trash, its folder too.
@MainActor @Test func undoSendsTheBackupFolderBackToTheTrash() async throws {
    let mac = try AIMac()
    let model = AIToolsModel(services: mac.services, removals: Removals())
    await model.load()
    let entry = try #require(model.configs.offered.first)
    model.tickConfigs([entry.id], true)
    await model.remove([entry.id])
    let change = try #require(model.removed?.configs.first)
    let backups = mac.home + "/Library/Application Support/LightMac/ConfigBackups"
    let press = ((change.backup as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent
    #expect((press as NSString).deletingLastPathComponent == backups)

    await model.undo()
    #expect(model.undoNotes == [])
    #expect(mac.fm.contents(atPath: mac.settings) == Data(mac.settingsText.utf8))
    #expect(!mac.onDisk(change.backup) && !mac.onDisk(press), "the copy and its folder left the backups folder")
    let left = (try? mac.fm.contentsOfDirectory(atPath: backups))?.filter { !$0.hasPrefix(".") } ?? []
    #expect(left.isEmpty)
    // In the Trash, not deleted: the press folder with the copy inside it.
    let inTrash = (mac.fm.subpaths(atPath: mac.trash) ?? []).map { mac.trash + "/" + $0 }
    #expect(inTrash.contains { mac.fm.contents(atPath: $0) == Data(mac.settingsText.utf8) })
    #expect(inTrash.contains { ($0 as NSString).lastPathComponent == (press as NSString).lastPathComponent })
}
