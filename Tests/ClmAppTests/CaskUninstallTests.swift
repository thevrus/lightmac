import Darwin
import Foundation
import Testing
import Uninstall

@testable import CleanExec
@testable import CleanKit
@testable import ClmApp

/// A fake Mac in the system temp folder: an app installed by a Homebrew cask, the cask's folder in a fake
/// prefix, and command links in the prefix's `bin`. Nothing here touches the real `/opt/homebrew`,
/// `/Applications` or Trash, and `brew` never runs.
private final class CaskMac: @unchecked Sendable {
    let root = NSTemporaryDirectory() + "clm-cask-" + UUID().uuidString
    let fm = FileManager.default
    var home: String { root + "/home" }
    var trash: String { root + "/Trash" }
    var prefix: String { root + "/opt/homebrew" }
    var app: String { root + "/Applications/Foo.app" }
    var room: String { prefix + "/Caskroom/foo" }
    var env: UninstallEnvironment { .fixture(root: root) }

    init() throws {
        try write(app + "/Contents/Info.plist", plist: ["CFBundleIdentifier": "com.acme.foo", "CFBundleShortVersionString": "1.0"])
        try write(app + "/Contents/MacOS/foo", Data(repeating: 7, count: 4096), mode: 0o755)
        try write(root + "/Applications/Other.app/Contents/Info.plist", plist: ["CFBundleIdentifier": "org.other.app"])
        try write(root + "/Applications/Other.app/Contents/MacOS/other", Data(repeating: 9, count: 64), mode: 0o755)
        try fm.createDirectory(atPath: home + "/Library", withIntermediateDirectories: true)

        // As `brew install --cask foo` leaves it: receipt, install file, a link to the moved app, a staged tool.
        let artifacts: [[String: Any]] = [
            ["app": ["Foo.app"]], ["binary": [app + "/Contents/MacOS/foo"]], ["binary": [room + "/1.0/tool", ["target": "footool"]]],
        ]
        try write(room + "/.metadata/INSTALL_RECEIPT.json", try JSONSerialization.data(withJSONObject: ["uninstall_artifacts": artifacts]))
        try write(room + "/.metadata/1.0/20260101000000.000/Casks/foo.json", Data(#"{"token":"foo"}"#.utf8))
        try write(room + "/1.0/tool", Data("#!/bin/sh\necho tool\n".utf8), mode: 0o755)
        try fm.createSymbolicLink(atPath: room + "/1.0/Foo.app", withDestinationPath: app)
        try fm.createDirectory(atPath: prefix + "/bin", withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: prefix + "/bin/foo", withDestinationPath: app + "/Contents/MacOS/foo")
        try fm.createSymbolicLink(atPath: prefix + "/bin/footool", withDestinationPath: room + "/1.0/tool")
        // Not this cask's: another cask's folder, another app's link, a formula's real file.
        try write(prefix + "/Caskroom/bar/.metadata/INSTALL_RECEIPT.json", Data("{}".utf8))
        try fm.createSymbolicLink(atPath: prefix + "/bin/other", withDestinationPath: root + "/Applications/Other.app/Contents/MacOS/other")
        try write(prefix + "/bin/plain", Data("plain".utf8), mode: 0o755)
    }
    deinit { try? fm.removeItem(atPath: root) }

    func write(_ path: String, _ data: Data, mode: Int = 0o644) throws {
        try fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        fm.createFile(atPath: path, contents: data, attributes: [.posixPermissions: mode])
    }
    func write(_ path: String, plist: [String: Any]) throws {
        try write(path, try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0))
    }

    func remover(allowed: [String]) -> TrashRemover {
        let guardian = RemovalGuard(home: home, allowed: allowed, uid: getuid(), openFiles: { _ in OpenFiles(held: []) })
        return TrashRemover(guardian: guardian, mover: FolderTrash(folder: trash))
    }

    /// The two removers as the app wires them (`Services.removers`), on this fake Mac and its Trash folder.
    func wired(sandboxed: Bool = false) -> (clean: TrashRemover, uninstall: UninstallRemover) {
        let clean = remover(allowed: sandboxed ? [] : [root + "/Applications"])
        return Services.removers(clean: clean, sandboxed: sandboxed, home: home, env: env, mover: FolderTrash(folder: trash))
    }

    var plan: UninstallPlan {
        get async {
            await LeftoverUninstaller(env: env).plan(
                for: InstalledApp(bundleID: "com.acme.foo", name: "Foo", path: app, version: "1.0", bytes: 0, cask: nil))
        }
    }

    func onDisk(_ path: String) -> Bool { lstatOf(path) != nil }

    /// Everything under the Applications folder and the prefix: each entry's kind, permissions and inode,
    /// a link's destination, a file's bytes. Links are read, never followed.
    func picture() throws -> [String] {
        var out: [String] = []
        for top in [root + "/Applications", prefix] {
            for rel in try fm.subpathsOfDirectory(atPath: top).sorted() {
                let path = top + "/" + rel
                let st = try #require(lstatOf(path))
                var line = "\(path) mode=\(String(st.st_mode, radix: 8)) ino=\(st.st_ino)"
                switch st.st_mode & S_IFMT {
                case S_IFLNK: line += " -> " + (try fm.destinationOfSymbolicLink(atPath: path))
                case S_IFREG: line += " bytes=" + (fm.contents(atPath: path) ?? Data()).base64EncodedString()
                default: break
                }
                out.append(line)
            }
        }
        return out
    }
}

@MainActor @Test func uninstallingACaskAppTrashesItsCaskFolderLeavesLinksAndUndoPutsEverythingBack() async throws {
    let mac = try CaskMac()
    let before = try mac.picture()
    let wired = mac.wired()
    var services = Services.fakes(remover: wired.clean, uninstaller: LeftoverUninstaller(env: mac.env))
    services.uninstallRemover = wired.uninstall
    let model = UninstallModel(services: services, removals: Removals())
    await model.load()
    model.selected = mac.app
    await model.planSelected()

    let plan = try #require(model.plan)
    #expect(plan.app.cask == "foo")
    #expect(plan.leftovers.map(\.path) == [mac.room], "the cask’s folder, and no link")
    #expect(model.removal?.items.map(\.path).sorted() == [mac.app, mac.room].sorted())
    #expect(model.removal?.refused.isEmpty == true)

    await model.uninstall()
    #expect(model.failure == nil)
    let record = try #require(model.removed[mac.app])
    #expect(record.moved.map(\.original).sorted() == [mac.app, mac.room].sorted())
    #expect(record.refused.isEmpty)
    // Homebrew lists every real folder in the Caskroom: with `foo` gone it lists only `bar`.
    #expect(try mac.fm.contentsOfDirectory(atPath: mac.prefix + "/Caskroom") == ["bar"])
    #expect(!mac.onDisk(mac.app))
    for moved in record.moved { #expect(mac.onDisk(moved.trashed), "in the Trash, not deleted") }
    // Links stay where they are (the Trash step refuses links); nothing else in the prefix moved.
    for name in ["foo", "footool", "other", "plain"] { #expect(mac.onDisk(mac.prefix + "/bin/" + name)) }
    #expect(!mac.fm.fileExists(atPath: mac.prefix + "/bin/foo"), "its target is in the Trash now")
    #expect(mac.fm.fileExists(atPath: mac.prefix + "/bin/other"))

    await model.undo(mac.app)
    #expect(model.undone[mac.app]?.failed.isEmpty == true)
    #expect(try mac.picture() == before, "the app, the cask’s folder and what the links point at, as they were")
    #expect(mac.fm.isExecutableFile(atPath: mac.prefix + "/bin/foo") && mac.fm.isExecutableFile(atPath: mac.prefix + "/bin/footool"))
}

@Test func onlyTheUninstallOfThatCaskMayTakeItsFolderAndNothingElseReachesIntoACaskroom() async throws {
    let mac = try CaskMac()
    let plan = await mac.plan
    let wired = mac.wired()
    let bar = mac.prefix + "/Caskroom/bar"
    func picked(_ path: String) -> Item { Item.picked(path: path, bytes: 1, name: "x", reason: "test") }
    func refuses(_ remover: any Remover, _ path: String) -> Bool {
        let p = remover.plan([picked(path)], maxTier: .idle, picked: [path])
        return p.items.isEmpty && p.refused.map(\.path) == [path]
    }

    // The remover behind Clean, the menu bar clean and unused dependencies (`Services.remover`): never a Caskroom.
    for path in [mac.room, bar, mac.prefix + "/Caskroom", mac.room + "/1.0/tool"] { #expect(refuses(wired.clean, path), "\(path)") }
    // Even an uninstall plan handed to it loses the cask's folder: only the app goes.
    let viaClean = wired.clean.plan(uninstall: plan, picked: [mac.room])
    #expect(viaClean.items.map(\.path) == [mac.app])
    #expect(viaClean.refused == [Refusal(path: mac.room, reason: "outside your home folder")])
    // `TrashRemover()` is what `clm clean` and `Services.live()` build: the same refusal on the real prefixes.
    for path in ["/opt/homebrew/Caskroom/clmfm-test-absent", "/usr/local/Caskroom/clmfm-test-absent"] {
        #expect(refuses(TrashRemover(), path), "\(path)")
    }

    // The uninstall remover: the folder of the cask being uninstalled, and nothing else in any Caskroom.
    let own = wired.uninstall.plan(uninstall: plan, picked: [mac.room])
    #expect(own.items.map(\.path).sorted() == [mac.app, mac.room].sorted())
    #expect(own.refused.isEmpty)
    // Another cask's folder, slipped into this app's plan as a leftover, stays.
    var crafted = plan
    crafted.leftovers.append(Leftover(path: bar, bytes: 1, confidence: .certain, reason: "crafted", preselected: true))
    crafted.leftovers.append(Leftover(path: mac.room + "/1.0/tool", bytes: 1, confidence: .certain, reason: "crafted", preselected: true))
    let other = wired.uninstall.plan(uninstall: crafted, picked: [mac.room, bar, mac.room + "/1.0/tool"])
    #expect(other.items.map(\.path).sorted() == [mac.app, mac.room].sorted())
    #expect(other.refused.map(\.path).sorted() == [bar, mac.room + "/1.0/tool"].sorted())
    #expect(other.refused.allSatisfy { $0.reason == UninstallRemover.notThisCask })
    // The same folder reached through another spelling of the Caskroom is still another cask's.
    try mac.fm.createSymbolicLink(atPath: mac.home + "/room", withDestinationPath: mac.prefix + "/Caskroom")
    var spelled = plan
    spelled.leftovers = [Leftover(path: mac.home + "/room/bar", bytes: 1, confidence: .certain, reason: "crafted", preselected: true)]
    let sneaky = wired.uninstall.plan(uninstall: spelled, picked: [mac.home + "/room/bar"])
    #expect(sneaky.items.map(\.path) == [mac.app])
    // An app that no cask installed gets no Caskroom folder at all, whatever its plan lists.
    var plain = plan
    plain.app.cask = nil
    let none = wired.uninstall.plan(uninstall: plain, picked: [mac.room])
    #expect(none.items.map(\.path) == [mac.app])
    #expect(none.refused == [Refusal(path: mac.room, reason: UninstallRemover.notThisCask)])
    // Leftovers picked outside an uninstall (an app already in the Trash): no Caskroom path either.
    let loose = wired.uninstall.plan(leftovers: [picked(mac.room), picked(bar)])
    #expect(loose.items.isEmpty && loose.refused.count == 2)

    // With `CLM_HOME` set, nothing outside that home moves, by either remover.
    let boxed = mac.wired(sandboxed: true)
    #expect(boxed.uninstall.plan(uninstall: plan, picked: [mac.room]).items.isEmpty)
    #expect(refuses(boxed.clean, mac.room))
}

@Test func undoPutsAJournaledCaskFolderBackThroughTheUninstallRemover() async throws {
    let mac = try CaskMac()
    let before = try mac.picture()
    let wired = mac.wired()
    let record = try await wired.uninstall.execute(wired.uninstall.plan(uninstall: await mac.plan, picked: [mac.room]))
    #expect(record.moved.count == 2)
    // The remover Clean uses cannot put it back into the Caskroom: Undo must go through the uninstall remover.
    let narrow = try wired.clean.undoNow(record.id)
    #expect(narrow.failed.map(\.path) == [mac.room])
    let back = try await wired.uninstall.undo(record.id)
    #expect(back.failed.isEmpty)
    #expect(try mac.picture() == before)
}

/// The one factory the app and `clm` build removers with. Clean reaches only the Applications folder outside the
/// home; Uninstall and Undo reach the roots they are given (Applications and each Caskroom); both reach this account's
/// own temporary and cache folders; a `CLM_HOME` run keeps either to that home and a Trash folder inside it. Nothing here touches the disk.
@Test func theRemoverFactoryScopesEachRemover() {
    let home = NSTemporaryDirectory() + "scopes-\(UUID().uuidString)"
    let trash = FolderTrash(folder: home + "/T")
    let roots = ["/Applications", "/opt/homebrew/Caskroom"]
    let clean = TrashRemover(scope: .clean, sandboxed: false, home: home, mover: trash)
    #expect(clean.guardian.allowed == ["/Applications"] + Paths.perUserFolders && clean.mover.trashFolders == [home + "/T"])
    let wide = TrashRemover(scope: .uninstall(roots: roots), sandboxed: false, home: home, mover: trash)
    #expect(wide.guardian.allowed == roots + Paths.perUserFolders && wide.guardian.home == home)
    for scope in [TrashRemover.Scope.clean, .uninstall(roots: roots)] {
        let sandboxed = TrashRemover(scope: scope, sandboxed: true, home: home, mover: trash)
        #expect(sandboxed.guardian.allowed.isEmpty)
        #expect(sandboxed.mover.trashFolders == [home + "/.Trash"])
    }
}

// MARK: The ignore list

/// An app with two leftovers the uninstaller ticks by itself, and the app's model on it.
@MainActor private struct Ignoring {
    let mac: CaskMac
    let store: FileIgnoreStore
    let model: UninstallModel
    let remover: TrashRemover
    var support: String { mac.home + "/Library/Application Support/com.acme.foo" }
    var caches: String { mac.home + "/Library/Caches/com.acme.foo" }

    init(_ ignored: ((CaskMac) -> String)? = nil) async throws {
        mac = try CaskMac()
        store = FileIgnoreStore(home: mac.home)
        try mac.write(mac.home + "/Library/Application Support/com.acme.foo/keep/state.json", Data("{}".utf8))
        try mac.write(mac.home + "/Library/Caches/com.acme.foo/cache.db", Data(repeating: 1, count: 4096))
        if let ignored { try store.add(ignored(mac)) }
        let wired = mac.wired()
        remover = wired.clean
        var services = Services.fakes(remover: wired.clean, uninstaller: LeftoverUninstaller(env: mac.env), ignore: store)
        services.uninstallRemover = wired.uninstall
        model = UninstallModel(services: services, removals: Removals())
        await model.load()
        model.selected = mac.app
        await model.planSelected()
    }

    /// What the buttons do: ticks everything offered, then removes.
    func tickAll() async {
        for leftover in model.plan?.leftovers ?? [] { model.tickConfirmed(leftover) }
        await model.planRemoval()
    }
    var moved: [String] { (model.removed[mac.app]?.moved ?? []).map(\.original) }
    func damage() throws { try Data("{ not json".utf8).write(to: IgnoreList.url(home: mac.home)) }
}

@MainActor @Test func anIgnoredLeftoverIsNamedNeverTickedAndStays() async throws {
    let t = try await Ignoring { $0.home + "/Library/Application Support/com.acme.foo/keep" }
    let plan = try #require(t.model.plan)
    // The folder around it is no row any more; it is named with the reason.
    #expect(!plan.leftovers.contains { $0.path == t.support })
    #expect(plan.kept.first { $0.path == t.support }?.reason.contains("which you chose to hide") == true)
    let row = Leftover(path: t.support, bytes: 1, confidence: .certain, reason: "", preselected: true)
    t.model.set(row, ticked: true)
    t.model.tickConfirmed(row)
    t.model.pendingHeld = row
    t.model.confirmHeld()
    #expect(!t.model.ticked.contains(t.support))
    await t.tickAll()
    #expect(t.model.appRefusal == nil)
    await t.model.uninstall()
    #expect(t.moved.contains(t.mac.app) && t.moved.contains(t.caches) && !t.moved.contains(t.support))
    #expect(t.mac.onDisk(t.support + "/keep/state.json") && !t.mac.onDisk(t.mac.app))
}

@MainActor @Test(arguments: ["", "/Contents/MacOS/foo"]) func anIgnoredAppIsRefused(_ inside: String) async throws {
    let t = try await Ignoring { $0.app + inside }
    await t.tickAll()
    #expect(t.model.appRefusal?.reason.contains("you chose to hide") == true)
    #expect(t.model.appRefusal?.reason.hasSuffix("Choose Show Again for it in Settings > Hidden first") == true)
    await t.model.uninstall()
    #expect(t.moved.isEmpty && t.mac.onDisk(t.mac.app) && t.mac.onDisk(t.caches))
    // Off the list again, it can go.
    try t.store.remove(t.mac.app + inside)
    await t.model.planRemoval()
    #expect(t.model.appRefusal == nil && t.model.removal?.items.contains { $0.path == t.mac.app } == true)
}

/// The question was answered with a yes, but the list changed while it was open.
@MainActor @Test(arguments: ["leftover", "app", "damaged"]) func whatIsIgnoredBeforeTheYesStays(_ what: String) async throws {
    let t = try await Ignoring()
    await t.tickAll()
    #expect(t.model.removal?.items.contains { $0.path == t.support } == true)
    switch what {
    case "leftover": try t.store.add(t.support + "/keep")
    case "app": try t.store.add(t.mac.app)
    default:
        try t.store.add("/elsewhere")
        try t.damage()
    }
    await t.model.uninstall()
    #expect(t.mac.onDisk(t.support + "/keep/state.json"))
    if what == "leftover" {
        #expect(t.moved.contains(t.mac.app) && t.moved.contains(t.caches))
        #expect(t.model.removed[t.mac.app]?.refused.contains { $0.path == t.support } == true)
    } else {
        #expect(t.moved.isEmpty && t.mac.onDisk(t.mac.app) && t.mac.onDisk(t.caches) && t.mac.onDisk(t.mac.room))
    }
}

@MainActor @Test func aListThatCannotBeReadRefusesTheUninstall() async throws {
    let t = try await Ignoring()
    try t.store.add("/elsewhere")
    try t.damage()
    await t.model.planRemoval()
    #expect(t.model.appRefusal?.reason == "your hidden list can't be read")
    #expect(t.model.ticked.isEmpty && t.model.plan?.leftovers.isEmpty == true)
    await t.model.uninstall()
    #expect(t.moved.isEmpty && t.mac.onDisk(t.mac.app))
}

/// An app already in the Trash: only its leftovers could go, and the same list holds them.
@Test func leftoversOfATrashedAppRespectTheListToo() async throws {
    let app = InstalledApp(bundleID: "com.acme.foo", name: "Foo", path: "/h/.Trash/Foo.app", version: nil, bytes: 0, cask: nil)
    let plan = UninstallPlan(
        app: app, leftovers: ["/h/a", "/h/b"].map { Leftover(path: $0, bytes: 1, confidence: .certain, reason: "r", preselected: true) },
        notes: [])
    let remover = UninstallRemover(inner: FakeRemover(trashFolders: ["/h/.Trash"]), caskrooms: [])
    let one = UninstallModel.removalPlan(plan, picked: ["/h/a", "/h/b"], remover: remover, ignore: IgnoreList(paths: ["/h/a/x"]))
    #expect(one.items.map(\.path) == ["/h/b"] && one.refused.map(\.path) == ["/h/a"])
    var damaged = IgnoreList()
    damaged.damaged = true
    #expect(UninstallModel.removalPlan(plan, picked: ["/h/a", "/h/b"], remover: remover, ignore: damaged).items.isEmpty)
}

/// Ticking looks nothing up again, but the press does: what an ignored rule covers may be new.
@MainActor @Test func whatAnIgnoredRuleCoversIsLookedUpAgainAtTheMove() async throws {
    let mac = try CaskMac()
    let support = mac.home + "/Library/Application Support/com.acme.foo"
    try mac.write(support + "/state.json", Data("{}".utf8))
    let rule = """
        [[rule]]
        id = "late"
        name = "Late"
        bucket = "caches"
        kind = "path"
        paths = ["\(support)/late*"]
        cost = "redownload"
        """
    try mac.write(mac.home + "/rules/test.toml", Data(rule.utf8))
    let wired = mac.wired()
    var services = Services.fakes(
        remover: wired.clean, uninstaller: LeftoverUninstaller(env: mac.env), ignore: MemoryIgnoreStore(IgnoreList(rules: ["late"])))
    services.uninstallRemover = wired.uninstall
    services.catalog = Catalog.load(from: URL(fileURLWithPath: mac.home + "/rules"))
    let model = UninstallModel(services: services, removals: Removals())
    await model.load()
    model.selected = mac.app
    await model.planSelected()
    for leftover in model.plan?.leftovers ?? [] { model.tickConfirmed(leftover) }
    await model.planRemoval()
    #expect(model.removal?.items.contains { $0.path == support } == true)
    try mac.write(support + "/later.json", Data("{}".utf8))
    await model.uninstall()
    #expect(model.removed[mac.app]?.refused.contains { $0.path == support && $0.reason.contains("ou chose to hide") } == true)
    #expect(mac.onDisk(support + "/later.json") && !mac.onDisk(mac.app))
}
