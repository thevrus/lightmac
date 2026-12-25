import CleanKit
import Foundation
import Observation
import Uninstall

/// What the AI Tools page reads and runs. `none` reads nothing; `live` is this Mac.
struct AIToolsControl: Sendable {
    var chats: @Sendable () -> [ChatList]
    var ollama: @Sendable () -> OllamaReport
    /// `ollama rm`, one name at a time. Never the remover: models do not go to the Trash.
    var removeModels: @Sendable ([String]) -> (removed: [String], refused: [Refusal])
    var leftovers: @Sendable () -> LeftoverReport
    var configs: ToolConfigs
    /// Where a settings file is copied before it is changed; the copy then goes to the Trash.
    var backups: String
    var now: @Sendable () -> Date = { Date() }

    static let none = AIToolsControl(
        chats: { [] }, ollama: { OllamaReport() },
        removeModels: { names in ([], names.map { Refusal(path: $0, reason: "Ollama is not open") }) },
        leftovers: { LeftoverReport() }, configs: ToolConfigs(home: "/nonexistent-clmfm-home", processes: { nil }),
        backups: "/nonexistent-clmfm-home/backups")

    static func live(home: String) -> AIToolsControl {
        let ollama = OllamaModels.live(home: home)
        let chats = AIChats(home: home), leftovers = ToolLeftovers(home: home)
        return AIToolsControl(
            chats: { chats.read() }, ollama: { ollama.report() }, removeModels: { ollama.remove($0) }, leftovers: { leftovers.report() },
            configs: ToolConfigs(home: home), backups: home + "/Library/Application Support/LightMac/ConfigBackups")
    }

    /// For screenshots and the fakes: made-up chats and models, nothing on disk.
    static let demo: AIToolsControl = {
        let day: Int64 = 86_400
        let now = Int64(Date().timeIntervalSince1970)
        let home = "/Users/demo"
        func unit(_ source: ChatSource, _ path: String, _ mb: UInt64, _ days: Int64) -> ChatUnit {
            ChatUnit(source: source, paths: [home + path], bytes: mb << 20, newest: now - days * day)
        }
        let lists = [
            ChatList(
                source: .claudeCode,
                units: (0..<12).map {
                    unit(
                        .claudeCode, "/.claude/projects/-Users-demo-app/0b9a5c4e-1111-4a5b-9c1d-2e3f4a5b6c\($0 + 10).jsonl", 40,
                        20 + Int64($0) * 30)
                }),
            ChatList(
                source: .codex,
                units: (0..<5).map { unit(.codex, "/.codex/sessions/2025/0\($0 + 1)/01/rollout-\($0).jsonl", 12, 60 + Int64($0) * 40) }),
            ChatList(source: .claudeApp), ChatList(source: .cursor),
        ]
        var models = OllamaReport()
        models.models = [
            OllamaModel(name: "llama3.1:8b", manifest: "", blobs: ["a": 4_700_000_000], pulled: now - 120 * day),
            OllamaModel(name: "qwen2.5-coder:7b", manifest: "", blobs: ["b": 4_400_000_000], pulled: now - 90 * day),
            OllamaModel(name: "gemma3:4b", manifest: "", blobs: ["c": 3_300_000_000], pulled: now - 3 * day),
        ]
        models.offered = Array(models.models.prefix(2))
        models.kept = [Refusal(path: "gemma3:4b", reason: "Downloaded 3 days ago")]
        models.serverUp = true
        let report = models
        return AIToolsControl(
            chats: { lists }, ollama: { report }, removeModels: { ($0, []) }, leftovers: { LeftoverReport() },
            configs: ToolConfigs(home: "/nonexistent-clmfm-home", processes: { [] }), backups: "/nonexistent-clmfm-home/backups")
    }()
}

/// Clean > AI Tools beyond caches and old versions: chats listed only after an age is picked, Ollama models, folders of
/// tools that are gone, and hooks or MCP servers that run something gone. All of it is the user's pick, nothing starts
/// ticked, and all of it is read again at the press. Chats and leftovers go to the Trash as hand picks of tier `review`;
/// a settings file is copied to the Trash first, then edited. Ollama's models go only through `ollama rm`.
@MainActor @Observable
final class AIToolsModel {
    enum Phase: Equatable { case idle, loading, loaded }

    struct ConfigChange: Equatable {
        var file: String
        /// The removal that moved the copy to the Trash.
        var recordID: String
        /// Where the copy was before it went to the Trash, and where Undo puts it back.
        var backup: String
        var trashed: String
        /// Hash of what was written: Undo writes only over that.
        var written: String
        var entries: Int
    }

    struct Removal: Equatable {
        var record: RemovalRecord?
        var configs: [ConfigChange] = []
        var refused: [Refusal] = []
        static func == (a: Removal, b: Removal) -> Bool {
            a.record?.id == b.record?.id && a.configs == b.configs && a.refused == b.refused
        }
        var changedSomething: Bool { record?.moved.isEmpty == false || !configs.isEmpty }
    }

    private(set) var phase: Phase = .idle
    private(set) var chats: [ChatList] = []
    /// The age picked per tool on this page. A tool with no pick here starts at Settings' "AI sessions
    /// count as old after" (see `age(_:)`); without settings (tests) it starts at "Don't list".
    private(set) var ages: [ChatSource: ChatAge] = [:]
    /// The hidden list as last read: protected chats and leftovers are not offered, and nothing protected
    /// is moved even if it was ticked before it was protected.
    private(set) var hidden = IgnoreList()
    /// Ids of the chats that hold, or sit in, something protected.
    private var protectedChats: Set<String> = []
    private(set) var ollama = OllamaReport()
    private(set) var leftovers = LeftoverReport()
    private(set) var configs = ToolConfigReport()

    private(set) var tickedChats: Set<String> = []
    private(set) var tickedLeftovers: Set<String> = []
    private(set) var tickedConfigs: Set<String> = []
    private(set) var pickedModels: Set<String> = []

    private(set) var working = false
    /// The last removal this page made, until the next one or until the user looks again.
    private(set) var removed: Removal?
    /// What Undo puts back: the last removal that changed something. A later one that did not leaves it standing.
    private var undoable: Removal?
    /// What the last press could not move. After Undo its notes stand instead.
    private(set) var stayed: [Refusal] = []
    /// How many things the last Undo put back.
    private var putBack = 0
    /// After Undo: one line per thing that could not go back.
    private(set) var undoNotes: [String]?
    /// Copies left in the Trash because their file changed since: shown in Finder on request.
    private(set) var keptCopies: [String] = []
    /// After Ollama's button.
    private(set) var modelsLine: String?
    var failure: String?

    /// Clean's side of the page's one button: the scan's safe AI items are ticked, moved and counted by Clean.
    struct CleanHook {
        var isTicked: @MainActor (Item) -> Bool = { _ in false }
        var isBusy: @MainActor () -> Bool = { false }
        var clean: @MainActor (Set<String>) async -> Void = { _ in }
    }
    @ObservationIgnored var clean = CleanHook()

    private let services: Services
    private let removals: Removals
    /// Settings > Scanning & Safety's "AI sessions count as old after", read live as the age for tools with
    /// no pick of their own. Nil in tests: no age is picked, so nothing is listed, as before.
    private let settings: AppSettings?
    init(services: Services, removals: Removals, settings: AppSettings? = nil) {
        self.services = services
        self.removals = removals
        self.settings = settings
    }

    /// The hidden list changed in Settings: read it again and drop ticks it no longer offers.
    func refreshHidden() {
        hidden = services.ignore.list()
        protectedChats = Self.protectedChats(chats, hidden)
        tickedChats.formIntersection(Set(ChatSource.allCases.flatMap { offered($0).map(\.id) }))
        tickedLeftovers.formIntersection(tickableLeftovers)
        tickedConfigs.formIntersection(tickableConfigs)
        pickedModels.formIntersection(tickableModels)
    }

    /// What is offered and not protected. The lists keep what was read; the hidden list can change after that.
    private var tickableLeftovers: Set<String> {
        let paths = leftovers.offered.flatMap(\.items).map(\.path)
        return Set(paths).subtracting(hidden.refused(paths))
    }
    private var tickableConfigs: Set<String> {
        let refused = hidden.refused(configs.offered.map(\.file))
        return Set(configs.offered.filter { !refused.contains($0.file) }.map(\.id))
    }
    private var tickableModels: Set<String> {
        Set(ollama.offered.filter { !Self.modelProtected($0, hidden) }.map(\.name))
    }

    // MARK: Reading

    func load() async {
        guard phase == .idle else { return }
        phase = .loading
        await read()
        phase = .loaded
    }

    func reload() async {
        guard phase != .loading, !working else { return }
        removed = nil
        undoable = nil
        stayed = []
        undoNotes = nil
        keptCopies = []
        modelsLine = nil
        phase = .loading
        await read()
        phase = .loaded
    }

    private func read() async {
        let control = services.aiTools
        let store = services.ignore
        let (c, o, l, k) = await Background.run { (control.chats(), control.ollama(), control.leftovers(), control.configs.report()) }
        let list = store.list()
        let kept = await Background.run { Self.protectedChats(c, list) }
        hidden = list
        chats = c
        protectedChats = kept
        // Protected models, leftovers and settings entries are not offered at all. A path counts as
        // protected when the list refuses it: inside it, holding it, or the list itself unreadable.
        var freshOllama = o
        freshOllama.offered = o.offered.filter { !Self.modelProtected($0, hidden) }
        ollama = freshOllama
        var freshLeftovers = l
        freshLeftovers.offered = l.offered.compactMap { group in
            let keptItems = group.items.filter { hidden.refusal(path: $0.path) == nil }
            guard !keptItems.isEmpty else { return nil }
            var keptGroup = group
            keptGroup.items = keptItems
            return keptGroup
        }
        leftovers = freshLeftovers
        var freshConfigs = k
        freshConfigs.offered = k.offered.filter { hidden.refusal(path: $0.file) == nil }
        configs = freshConfigs
        // A tick stays only on what is still offered, and not protected.
        tickedChats.formIntersection(Set(ChatSource.allCases.flatMap { offered($0).map(\.id) }))
        tickedLeftovers.formIntersection(Set(freshLeftovers.offered.flatMap(\.items).map(\.path)))
        tickedConfigs.formIntersection(Set(freshConfigs.offered.map(\.id)))
        pickedModels.formIntersection(Set(freshOllama.offered.map(\.name)))
    }

    // MARK: Chats

    func list(_ source: ChatSource) -> ChatList { chats.first { $0.source == source } ?? ChatList(source: source) }

    /// The age in force for a tool: this page's own pick, else Settings', else "Don't list". Read live, so
    /// changing Settings takes effect here at once; the page's per-tool pick never rewrites Settings.
    func age(_ source: ChatSource) -> ChatAge { ages[source] ?? settings?.aiSessionAge ?? .none }

    /// Chats old enough to list and not protected. A chat with any part protected, or holding something
    /// protected, is not listed.
    func offered(_ source: ChatSource) -> [ChatUnit] {
        list(source).older(than: age(source), now: services.aiTools.now())
            .filter { !protectedChats.contains($0.id) }
    }

    /// Worked out when the chats or the hidden list are read, never while drawing: each path is resolved on disk.
    nonisolated static func protectedChats(_ chats: [ChatList], _ list: IgnoreList) -> Set<String> {
        let units = chats.flatMap(\.units)
        let refused = list.refused(units.flatMap(\.paths))
        guard !refused.isEmpty else { return [] }
        return Set(units.filter { $0.paths.contains(where: refused.contains) }.map(\.id))
    }

    /// Picking an age lists the chats older than it, unticked. A different age drops the ticks of chats it no longer lists.
    func setAge(_ age: ChatAge, for source: ChatSource) {
        guard !working else { return }
        ages[source] = age
        let gone = Set(list(source).units.map(\.id)).subtracting(offered(source).map(\.id))
        tickedChats.subtract(gone)
    }

    // MARK: Ticking

    func tickChats(_ ids: [String], _ on: Bool) {
        guard !working else { return }
        let allowed = Set(ChatSource.allCases.flatMap { offered($0).map(\.id) })
        let ids = Set(ids).intersection(allowed)
        if on { tickedChats.formUnion(ids) } else { tickedChats.subtract(ids) }
    }

    func tickLeftovers(_ paths: [String], _ on: Bool) {
        guard !working else { return }
        let ids = tickableLeftovers.intersection(paths)
        if on { tickedLeftovers.formUnion(ids) } else { tickedLeftovers.subtract(ids) }
    }

    func tickConfigs(_ ids: [String], _ on: Bool) {
        guard !working else { return }
        let ids = tickableConfigs.intersection(ids)
        if on { tickedConfigs.formUnion(ids) } else { tickedConfigs.subtract(ids) }
    }

    func pickModels(_ names: [String], _ on: Bool) {
        guard !working else { return }
        let ids = tickableModels.intersection(names)
        if on { pickedModels.formUnion(ids) } else { pickedModels.subtract(ids) }
    }

    // MARK: What is ticked

    var tickedChatUnits: [ChatUnit] { ChatSource.allCases.flatMap(offered).filter { tickedChats.contains($0.id) } }
    var tickedLeftoverParts: [PathSize] { leftovers.offered.flatMap(\.items).filter { tickedLeftovers.contains($0.path) } }
    var tickedConfigEntries: [ToolConfigEntry] { configs.offered.filter { tickedConfigs.contains($0.id) } }

    /// Things ticked here (not counting caches and old versions, which Clean moves). Chats count by what
    /// the live age still lists, so raising the age in Settings lowers the count with it.
    var tickedCount: Int { tickedChatUnits.count + tickedLeftovers.count + tickedConfigs.count }

    var tickedBytes: UInt64 {
        let folders = Set(tickedLeftoverParts.map(\.path))
        let chats = tickedChatUnits.filter { u in !u.paths.contains { Paths.isIn(folders, $0) } }
        return chats.reduce(0) { $0 + $1.bytes } + tickedLeftoverParts.reduce(0) { $0 + $1.bytes }
    }

    // MARK: Moving to the Trash

    /// The button. Reads everything again and moves only what is still offered, ticked, and in `named` (what the
    /// question listed). Chats and leftovers go to the Trash in one removal. Each settings file: a copy to the Trash
    /// first, then the edit; a file that changed since it was read is left alone.
    func remove(_ named: Set<String>) async {
        guard !working, !named.isEmpty else { return }
        working = true
        defer { working = false }
        let control = services.aiTools, remover = services.uninstallRemover, store = services.ignore
        // The ages in force, Settings' included, so the re-read below lists exactly what the page listed.
        let ages = Dictionary(uniqueKeysWithValues: ChatSource.allCases.map { ($0, age($0)) })
        let picks = (chats: tickedChats, leftovers: tickedLeftovers, configs: tickedConfigs)
        let result: Removal = await removals.exclusive(name: "aiTools") {
            var out = Removal()
            let now = control.now()
            let (chatsNow, leftNow, configsNow) = await Background.run { (control.chats(), control.leftovers(), control.configs.report()) }
            // Protected means protected here too, whatever was ticked before it was protected: read after the slow
            // look above, so what was protected meanwhile counts. An unreadable hidden list stops everything: what
            // it covers is unknown.
            let hiddenList = store.list()
            if let why = hiddenList.damagedRefusal {
                out.refused = named.sorted().map {
                    Refusal(path: $0.components(separatedBy: "#").first ?? $0, reason: why)
                }
                return out
            }
            let (items, refused) = Self.items(
                chats: chatsNow, ages: ages, leftovers: leftNow, ticked: picks.chats.union(picks.leftovers), named: named, now: now,
                hidden: { hiddenList.refusal(path: $0) != nil })
            out.refused = refused
            if !items.isEmpty {
                do {
                    let plan = await Background.run { remover.plan(leftovers: items) }
                    out.record = try await remover.execute(plan)
                } catch {
                    out.refused += items.map { Refusal(path: $0.path, reason: error.localizedDescription) }
                }
            }
            let namedEntries = configsNow.offered.filter { named.contains($0.id) && picks.configs.contains($0.id) }
            // Read again: the move above can take a while.
            let hiddenForEdits = store.list()
            let entries = namedEntries.filter { hiddenForEdits.refusal(path: $0.file) == nil }
            out.refused += namedEntries.filter { hiddenForEdits.refusal(path: $0.file) != nil }.map {
                Refusal(path: $0.file, reason: Refusal.hidden)
            }
            out.refused += named.intersection(picks.configs).subtracting(Set(namedEntries.map(\.id))).map {
                Refusal(
                    path: $0.components(separatedBy: "#").first ?? $0, reason: "no longer offered: something changed since it was listed")
            }
            for (file, group) in Dictionary(grouping: entries, by: \.file).sorted(by: { $0.key < $1.key }) {
                switch await Self.edit(file, Set(group.map(\.id)), control: control, remover: remover, now: now) {
                case .success(let change): out.configs.append(change)
                case .failure(let why): out.refused.append(Refusal(path: file, reason: why.localizedDescription))
                }
            }
            return out
        }
        tickedChats = []
        tickedLeftovers = []
        tickedConfigs = []
        // The list is read before the result is told, so the toast's Undo never lands while this still works.
        await read()
        removed = result
        stayed = result.refused
        // A press that moved nothing leaves the last Undo's notes, and the old copies they point at, where they are.
        guard result.changedSomething else { return }
        undoable = result
        undoNotes = nil
        keptCopies = []
    }

    /// The picked items for the remover, and what is refused before it is asked. `hidden` is the protected
    /// list: a protected part or chat is refused with its reason, never picked.
    nonisolated static func items(
        chats: [ChatList], ages: [ChatSource: ChatAge], leftovers: LeftoverReport, ticked: Set<String>, named: Set<String>, now: Date,
        hidden: (String) -> Bool = { _ in false }
    ) -> (items: [Item], refused: [Refusal]) {
        var items: [Item] = []
        var found = Set<String>()
        var folders = Set<String>()
        var refused: [Refusal] = []
        var kept = Set<String>()
        for left in leftovers.offered {
            for part in left.items where ticked.contains(part.path) && named.contains(part.path) {
                if hidden(part.path) {
                    kept.insert(part.path)
                    refused.append(Refusal(path: part.path, reason: Refusal.hidden))
                    continue
                }
                found.insert(part.path)
                folders.insert(part.path)
                items.append(.picked(path: part.path, bytes: part.bytes, name: left.tool, reason: "left by \(left.tool), which is gone"))
            }
        }
        for list in chats {
            let age = ages[list.source] ?? .none
            for unit in list.older(than: age, now: now) where ticked.contains(unit.id) && named.contains(unit.id) {
                if unit.paths.contains(where: hidden) {
                    kept.insert(unit.id)
                    refused.append(Refusal(path: unit.id, reason: Refusal.hidden))
                    continue
                }
                found.insert(unit.id)
                for (i, p) in unit.paths.enumerated() where !Paths.isIn(folders, p) {
                    items.append(
                        .picked(path: p, bytes: i == 0 ? unit.bytes : 0, name: list.source.title, reason: "a chat older than \(age.phrase)")
                    )
                }
            }
        }
        let unfound = named.intersection(ticked).subtracting(found.union(kept)).sorted().map {
            Refusal(path: $0, reason: "no longer offered: something changed since it was listed")
        }
        return (items, refused + unfound)
    }

    private static func edit(
        _ path: String, _ ids: Set<String>, control: AIToolsControl, remover: UninstallRemover, now: Date
    ) async -> Result<ConfigChange, Error> {
        do {
            let configs = control.configs
            guard let file = configs.files().first(where: { $0.path == path }) else { throw ToolConfigError.changed(path) }
            let edit = try await Background.run { Result { try configs.prepare(file, entries: ids, now: now) } }.get()
            let stamp = Self.stamp(now)
            let parent = ((path as NSString).deletingLastPathComponent as NSString).lastPathComponent
            let backup = try ToolConfigs.backup(edit, into: control.backups + "/" + stamp + "/" + parent)
            let name = (path as NSString).lastPathComponent
            let item = Item.picked(
                path: backup, bytes: UInt64(edit.original.count), name: "Copy of \(name)",
                reason: "\(Paths.tilde(path)) before LightMac changed it")
            let plan = await Background.run { remover.plan(leftovers: [item]) }
            let record = try await remover.execute(plan)
            guard let moved = record.moved.first(where: { $0.original == backup }) else {
                throw ToolConfigError.cannotEdit(path)
            }
            let written = try ToolConfigs.write(edit, scratch: control.backups + "/.scratch")
            return .success(
                ConfigChange(
                    file: path, recordID: record.id, backup: backup, trashed: moved.trashed, written: written, entries: edit.removed.count))
        } catch {
            return .failure(error)
        }
    }

    nonisolated static func stamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: date)
    }

    // MARK: Undo

    /// Puts back what the button moved. A settings file goes back only if it is still what this page wrote; otherwise it
    /// is left alone and its old copy stays in the Trash.
    func undo() async {
        guard let done = undoable, !working else { return }
        working = true
        defer { working = false }
        let remover = services.uninstallRemover, scratch = services.aiTools.backups + "/.scratch"
        var notes: [String] = []
        var kept: [String] = []
        var restored: [String] = []
        var count = 0
        if let record = done.record, !record.moved.isEmpty {
            do {
                let result = try await removals.undo(record.id, with: remover, name: "aiTools")
                count += result.restored.count
                notes += result.failed.map { "\(Paths.tilde($0.path)) could not go back: \($0.reason)." }
            } catch {
                notes.append(error.localizedDescription)
            }
        }
        for change in done.configs {
            let name = (change.file as NSString).lastPathComponent
            let current = await Background.run { FileManager.default.contents(atPath: change.file).map(ToolConfigs.hash) }
            guard current == change.written else {
                notes.append("\(name) changed since, so it was left alone. The old copy is in the Trash.")
                kept.append(change.trashed)
                continue
            }
            do {
                let back = try await removals.undo(change.recordID, with: remover, name: "aiTools")
                guard back.failed.isEmpty else {
                    notes.append("\(name) was left alone: its old copy could not come back from the Trash.")
                    continue
                }
                let putBack = try await Background.run {
                    Result { try ToolConfigs.restore(change.file, from: change.backup, written: change.written, scratch: scratch) }
                }.get()
                if putBack {
                    restored.append(change.backup)
                    count += 1
                } else {
                    notes.append("\(name) changed since, so it was left alone. The old copy is in \(Paths.tilde(change.backup)).")
                }
            } catch {
                notes.append("\(name): \(error.localizedDescription)")
            }
        }
        if let left = await Self.trashCopies(restored, backups: services.aiTools.backups, remover: remover) {
            let why = left.why.map { " (\($0))" } ?? ""
            notes.append("The old copies of your settings could not go back to the Trash. They are in \(Paths.tilde(left.folder))\(why).")
        }
        await read()
        putBack = count
        stayed = []
        undoNotes = notes
        keptCopies = kept
        undoable = nil
    }

    /// The copies of settings files that went back: they came out of the Trash for the restore and are not needed now.
    /// Back to the Trash through the remover, never deleted. A press's folder goes whole when it holds only those
    /// copies; otherwise only the copies go, and a copy kept for the user stays where the note says.
    /// Returns the backups folder when any copy stayed there, so Undo can say so; nil when all went.
    @discardableResult
    private static func trashCopies(
        _ copies: [String], backups: String, remover: UninstallRemover
    ) async -> (folder: String, why: String?)? {
        guard !copies.isEmpty else { return nil }
        let paths = await Background.run { () -> [String] in
            var out: [String] = []
            let byPress = Dictionary(grouping: copies) { copy -> String in
                var dir = copy
                while (dir as NSString).deletingLastPathComponent != backups, dir.count > backups.count {
                    dir = (dir as NSString).deletingLastPathComponent
                }
                return dir
            }
            for (press, mine) in byPress {
                let files = (FileManager.default.subpaths(atPath: press) ?? []).map { press + "/" + $0 }.filter {
                    (try? FileManager.default.attributesOfItem(atPath: $0)[.type] as? FileAttributeType) != .typeDirectory
                }
                if press.hasPrefix(backups + "/"), Set(files) == Set(mine) { out.append(press) } else { out += mine }
            }
            return out.sorted()
        }
        let items = paths.map {
            Item.picked(path: $0, bytes: 0, name: "Copy of a settings file", reason: "Put back by Undo, so the copy is not needed")
        }
        let plan = await Background.run { remover.plan(leftovers: items) }
        if let refused = plan.refused.first { return (backups, refused.reason) }
        do {
            let record = try await remover.execute(plan)
            guard record.refused.isEmpty, record.moved.count == items.count else { return (backups, record.refused.first?.reason) }
            return nil
        } catch {
            return (backups, error.localizedDescription)
        }
    }

    // MARK: Ollama

    /// A model is protected when its manifest, or any blob it needs, is refused by the list. Blobs live at
    /// `<root>/blobs/sha256-<hex>` beside the manifests folder, one file per digest (the colon becomes a dash).
    nonisolated static func modelProtected(_ model: OllamaModel, _ list: IgnoreList) -> Bool {
        if !model.manifest.isEmpty, list.refusal(path: model.manifest) != nil { return true }
        let parts = model.manifest.components(separatedBy: "/")
        // Always `<layout>/<host>/<namespace>/<model>/<tag>`: counted from the end, so a model called "manifests" is no trap.
        let at = parts.count - 5
        guard at > 0, ["manifests", "manifests-v2"].contains(parts[at]) else { return false }
        let root = parts[..<at].joined(separator: "/")
        // Ollama can keep a model in both layouts and `rm` takes both, while the report names only the first.
        let rest = parts[(at + 1)...].joined(separator: "/")
        for layout in ["manifests", "manifests-v2"] where list.refusal(path: root + "/" + layout + "/" + rest) != nil { return true }
        return model.blobs.keys.contains {
            list.refusal(path: root + "/blobs/" + $0.replacingOccurrences(of: ":", with: "-")) != nil
        }
    }

    /// Ollama's own button: `ollama rm` for each picked model that a fresh look still offers. Not the Trash, no Undo.
    /// `ollama rm` cannot be undone, so a protected model is refused here, inside the gate, by name.
    func removeModels(_ names: Set<String>) async {
        guard !working, !names.isEmpty else { return }
        working = true
        defer { working = false }
        let control = services.aiTools, store = services.ignore
        let picked = Array(names.intersection(pickedModels)).sorted()
        let result: (removed: [String], refused: [Refusal]) = await removals.exclusive(name: "aiTools") {
            let fresh = await Background.run { control.ollama() }
            var out: (removed: [String], refused: [Refusal]) = ([], [])
            // One model at a time, the hidden list read before each: a removal takes a while and cannot be undone,
            // so what is protected meanwhile still stays.
            for name in picked {
                let hiddenList = store.list()
                if let why = hiddenList.damagedRefusal {
                    out.refused.append(Refusal(path: name, reason: why))
                    continue
                }
                guard let model = fresh.models.first(where: { $0.name == name }) else {
                    out.refused.append(Refusal(path: name, reason: "no longer there"))
                    continue
                }
                if Self.modelProtected(model, hiddenList) {
                    out.refused.append(Refusal(path: name, reason: Refusal.hidden))
                    continue
                }
                let one = await Background.run { control.removeModels([name]) }
                out.removed += one.removed
                out.refused += one.refused
            }
            return out
        }
        pickedModels = []
        if result.removed.isEmpty {
            modelsLine = "Nothing was removed. " + (result.refused.first.map { "\($0.path): \($0.reason)." } ?? "")
        } else {
            let n = result.removed.count
            modelsLine = "Removed \(n == 1 ? "1 model" : "\(n) models"). Not in the Trash."
        }
        let control2 = control
        var fresh = await Background.run { control2.ollama() }
        fresh.offered = fresh.offered.filter { !Self.modelProtected($0, hidden) }
        ollama = fresh
    }

    var pickedModelBytes: UInt64 { ollama.freed(pickedModels) }

    // MARK: Words

    var canUndo: Bool { undoable != nil && !working }

    /// The toast after the button. Nil when nothing moved: the list then says what stayed.
    var movedLine: String? {
        guard let removed, removed.changedSomething else { return nil }
        let entries = removed.configs.reduce(0) { $0 + $1.entries }
        let cut = entries == 0 ? nil : entries == 1 ? "1 entry" : "\(entries) entries"
        guard let record = removed.record, !record.moved.isEmpty else { return cut.map { "Removed \($0)" } }
        return "Moved \(record.bytes.bytesText) to the Trash" + (cut.map { ", removed \($0)" } ?? "")
    }

    /// The toast after Undo. Nil when nothing came back: the notes over the list say why.
    var undoneLine: String? {
        guard let undoNotes, putBack > 0 else { return nil }
        return undoNotes.isEmpty ? "Put back \(itemCount(putBack))" : "Partly put back"
    }
}

// MARK: The page's one button, with Clean's items

extension AIToolsModel {
    /// What the scan offers for review in the `ai` bucket, less what this page lists better itself: chats by age,
    /// Ollama's models by name.
    /// By path as well as by rule: the models folder is shown here by name, whatever its rule is called.
    static func reviewed(_ items: [Item]) -> [Item] {
        items.filter { !shownHere.contains($0.rule) && !$0.path.hasSuffix("/.ollama/models") }
    }

    /// Clean's ticked safe items, and the size and count with this page's own ticks.
    func selection(safe: [Item]) -> (cleanItems: [Item], bytes: UInt64, count: Int) {
        let ticked = safe.filter(clean.isTicked)
        return (ticked, ticked.reduce(UInt64(0)) { $0 + $1.bytes } + tickedBytes, ticked.count + tickedCount)
    }

    /// This page or Clean is at work.
    var busyWithClean: Bool { working || clean.isBusy() }

    /// Only Clean's items ticked: Clean moves them with its own question already answered on this page's bar.
    /// Returns true when this page's own ticks need the question first.
    func press(cleanItems: [Item]) async -> Bool {
        guard tickedCount == 0 else { return true }
        await clean.clean(Set(cleanItems.map(\.path)))
        return false
    }

    /// What the question names from this page: chats, leftover parts and config entries.
    var tickedNames: Set<String> {
        Set(tickedChatUnits.map(\.id) + tickedLeftoverParts.map(\.path) + tickedConfigEntries.map(\.id))
    }

    /// After the question: Clean's items first, then this page's.
    func confirm(cleanPaths: Set<String>, named: Set<String>) async {
        if !cleanPaths.isEmpty { await clean.clean(cleanPaths) }
        await remove(named)
    }
}
