import Foundation
import Testing

@testable import CleanKit

// Old projects: which dependency folders the one-click clean may take (OldProjects.swift). One test per condition.

private func dep(_ path: String, rule: String = "node.modules", bytes: UInt64 = 1000) -> Item {
    var m = Measure()
    m.bytes = bytes
    return Item(
        path: path, rule: rule, name: "node_modules", group: "Node", bucket: "deps", cost: .redownload, tier: .cold, reasons: [],
        rebuild: nil, measure: m)
}

/// A project last touched and last installed `days` ago.
private func old(_ t: Tree, _ rel: String, lock: String? = "package-lock.json", days: Double, git: Bool = true) {
    t.project(rel, lock: lock, days: days, git: git)
    installed(t, rel + "/node_modules", days: days)
}

/// Every file in a dependency folder dated `days` ago, the install marker included.
private func installed(_ t: Tree, _ rel: String, days: Double) {
    let files = FileManager.default.enumerator(atPath: t.root + "/" + rel)?.allObjects as? [String] ?? []
    for f in files where !Paths.isDir(t.root + "/" + rel + "/" + f) { t.age(rel + "/" + f, days: days) }
}

private func filter(
    _ t: Tree, _ rels: [String], git: FakeGit = FakeGit(), open: [(path: String, by: String)] = [], picked: Set<String> = []
) -> (plan: RemovalPlan, projects: [OldProject]) {
    var o = OldProjects()
    o.home = t.root
    o.runner = git.runner
    o.open = { open }
    let items = rels.map { dep(t.root + "/" + $0) } + [dep(t.root + "/Library/Caches/app", rule: "caches.user")]
    return o.filter(RemovalPlan(items: items, refused: []), picked: picked)
}

/// Why the one folder of `rel` was left out, or nil when it stayed in the plan.
private func left(_ r: (plan: RemovalPlan, projects: [OldProject]), _ t: Tree, _ rel: String) -> String? {
    r.plan.refused.first { $0.path == t.root + "/" + rel }?.reason
}

@Test func anOldCleanPushedProjectIsTakenWithItsCommand() {
    let t = Tree()
    old(t, "code/old", days: 400)
    let r = filter(t, ["code/old/node_modules"])
    #expect(r.plan.refused.isEmpty)
    #expect(r.plan.items.count == 2)  // the folder and the cache beside it
    let p = try! #require(r.projects.first)
    #expect(p.name == "old")
    #expect(p.folders == [t.root + "/code/old/node_modules"])
    #expect(p.restore.hasSuffix("/code/old && npm ci"))
    #expect(p.bytes == 1000)
    #expect(p.ageDays >= 399)
}

@Test func aProjectEditedWithin90DaysStays() {
    let t = Tree()
    old(t, "code/edge", days: 95)
    #expect(filter(t, ["code/edge/node_modules"]).projects.count == 1)
    old(t, "code/recent", days: 60)
    let r = filter(t, ["code/recent/node_modules"])
    #expect(r.projects.isEmpty)
    #expect(left(r, t, "code/recent/node_modules")?.contains("you worked in recent") == true)
    // Only dependency folders are judged: the cache stays in the plan.
    #expect(r.plan.items.map(\.path) == [t.root + "/Library/Caches/app"])
}

@Test func gitStateDoesNotMatterRemovingDependenciesNeverTouchesSource() {
    let t = Tree()
    old(t, "code/nogit", days: 400, git: false)
    old(t, "code/p", days: 400)
    #expect(filter(t, ["code/nogit/node_modules"]).projects.count == 1)
    // No remote, uncommitted and unpushed work: none of it is asked about.
    let git = FakeGit(status: " M src/app.ts\0?? notes.md\0", remotes: "", unpushed: "4b825dc\n")
    #expect(filter(t, ["code/p/node_modules"], git: git).projects.count == 1)
    // The `clm deps` check still asks git: a lockfile with changes, or a folder git tracks, keeps the project.
    let rel = "code/p/node_modules"
    #expect(left(filter(t, [rel], git: FakeGit(status: " M package-lock.json\0")), t, rel)?.contains("uncommitted changes") == true)
    #expect(left(filter(t, [rel], git: FakeGit(tracked: ["node_modules"])), t, rel)?.contains("git tracks files in it") == true)
    #expect(left(filter(t, [rel], git: FakeGit(fail: true)), t, rel) != nil)
}

@Test func withoutALockfileNoOneCommandBringsItBack() {
    let t = Tree()
    old(t, "code/nolock", lock: nil, days: 400)
    let r = filter(t, ["code/nolock/node_modules"])
    #expect(left(r, t, "code/nolock/node_modules")?.contains("no lockfile") == true)
}

@Test func aProjectOpenInATerminalAProcessOrAnEditorStays() {
    let t = Tree()
    old(t, "code/old", days: 400)
    let rel = "code/old/node_modules"
    // A shell sitting in the project is a terminal open on it.
    #expect(left(filter(t, [rel], open: [(t.root + "/code/old/src", "zsh")]), t, rel)?.contains("a terminal is open in old") == true)
    #expect(left(filter(t, [rel], open: [(t.root + "/" + rel + "/left-pad/index.js", "node")]), t, rel) != nil)
    // Elsewhere, or a process in a folder above the project, does not hold it.
    #expect(filter(t, [rel], open: [(t.root + "/code/other", "zsh"), (t.root + "/code", "zsh")]).projects.count == 1)
    // VS Code reopens the folder that holds the project: open in an editor.
    t.file(
        "Library/Application Support/Code/User/globalStorage/storage.json",
        #"{"windowsState":{"lastActiveWindow":{"folder":"file:///nowhere"},"openedWindows":[{"folder":"file://\#(t.root)/code"}]}}"#)
    #expect(left(filter(t, [rel]), t, rel)?.contains("an editor window of Code has old open") == true)
}

@Test func aFileChangedAfterTheInstallKeepsTheProject() {
    let t = Tree()
    old(t, "code/patched", days: 400)
    t.file("code/patched/node_modules/left-pad/fix.js", "// by hand")
    t.age("code/patched/node_modules/left-pad/fix.js", days: -2)
    let r = filter(t, ["code/patched/node_modules"])
    #expect(left(r, t, "code/patched/node_modules")?.contains("changed after the install") == true)
}

@Test func anNpmWorkspacePackageIsComparedWithTheRootMarker() {
    let t = Tree()
    old(t, "code/mono", days: 400)
    t.file("code/mono/package.json", #"{"workspaces":["apps/*"]}"#)
    t.file("code/mono/apps/web/package.json", "{}")
    t.blob("code/mono/apps/web/node_modules/vite/index.js")
    installed(t, "code/mono/apps/web/node_modules", days: 400)
    for f in ["code/mono/package.json", "code/mono/apps/web/package.json"] { t.age(f, days: 400) }
    let rels = ["code/mono/node_modules", "code/mono/apps/web/node_modules"]
    let r = filter(t, rels)
    #expect(r.projects.map(\.folders) == [rels.map { t.root + "/" + $0 }])
    // Edited by hand in the package's folder after the workspace's install: both stay.
    t.age("code/mono/apps/web/node_modules/vite/index.js", days: -2)
    let edited = filter(t, rels)
    #expect(edited.projects.isEmpty)
    #expect(left(edited, t, "code/mono/apps/web/node_modules")?.contains("changed after the install") == true)
}

@Test func aPickedFolderAndPythonEnvironments() {
    let t = Tree()
    old(t, "code/nogit", days: 400, git: false)
    let picked = t.root + "/code/nogit/node_modules"
    #expect(filter(t, ["code/nogit/node_modules"], picked: [picked]).plan.items.contains { $0.path == picked })
    // `venv` is no Developer page folder, yet the rule finds a Python environment: governed, and with no
    // install marker never taken.
    #expect(OldProjects.governs(dep("/p/venv", rule: "python.venv")))
    #expect(!OldProjects.governs(dep("/p/target", rule: "rust.target")))
    old(t, "code/py", lock: nil, days: 400)
    t.file("code/py/uv.lock", "")
    t.file("code/py/venv/pyvenv.cfg", "")
    t.age("code/py/uv.lock", days: 400)
    var o = OldProjects()
    o.home = t.root
    o.runner = FakeGit().runner
    o.open = { [] }
    let r = o.filter(RemovalPlan(items: [dep(t.root + "/code/py/venv", rule: "python.venv")], refused: []))
    #expect(r.plan.items.isEmpty && r.projects.isEmpty)
}

@Test func whenWhatHasAProjectOpenCannotBeReadEveryProjectStays() {
    let t = Tree()
    old(t, "code/old", days: 400)
    let rel = "code/old/node_modules"
    var o = OldProjects()
    o.home = t.root
    o.runner = FakeGit().runner
    o.open = { nil }
    let items = [dep(t.root + "/" + rel), dep(t.root + "/Library/Caches/app", rule: "caches.user")]
    let r = o.filter(RemovalPlan(items: items, refused: []))
    #expect(r.projects.isEmpty)
    #expect(left(r, t, rel)?.contains("could not check what has it open") == true)
    #expect(r.plan.items.map(\.path) == [t.root + "/Library/Caches/app"])
}

@Test func anEditorStateThatCannotBeReadKeepsEveryProject() {
    let t = Tree()
    old(t, "code/old", days: 400)
    let rel = "code/old/node_modules"
    let storage = "Library/Application Support/Cursor/User/globalStorage/storage.json"
    t.file(storage, "{ not json")
    #expect(left(filter(t, [rel]), t, rel)?.contains("could not check what has it open") == true)
    t.file(storage, #"{"theme":"dark"}"#)
    #expect(left(filter(t, [rel]), t, rel)?.contains("could not check what has it open") == true)
    // An empty window holds nothing.
    t.file(storage, #"{"windowsState":{"openedWindows":[{"backupPath":"/x"}]}}"#)
    #expect(filter(t, [rel]).projects.count == 1)
}

@Test func aMultiRootWorkspaceHoldsEachOfItsFolders() {
    let t = Tree()
    old(t, "code/old", days: 400)
    let rel = "code/old/node_modules"
    let storage = "Library/Application Support/Code/User/globalStorage/storage.json"
    t.file(
        storage,
        #"{"windowsState":{"openedWindows":[{"workspaceIdentifier":{"id":"1","configURIPath":"file://\#(t.root)/ws/all.code-workspace"}}]}}"#
    )
    // Relative to the workspace file, with a comment and a trailing comma as VS Code writes them.
    t.file("ws/all.code-workspace", #"{"folders":[{"path":"../code/old"},], // mine\#n}"#)
    #expect(left(filter(t, [rel]), t, rel)?.contains("an editor window of Code has old open") == true)
    t.file("ws/all.code-workspace", #"{"folders":[{"path":"../code/other"}]}"#)
    #expect(filter(t, [rel]).projects.count == 1)
    // A workspace file that cannot be read keeps everything.
    t.file("ws/all.code-workspace", "{ broken")
    #expect(left(filter(t, [rel]), t, rel)?.contains("could not check what has it open") == true)
}

@Test func aRecentInstallIsUseEvenWithOldSources() {
    let t = Tree()
    t.project("code/reinstalled", days: 400)
    installed(t, "code/reinstalled/node_modules", days: 2)
    let rel = "code/reinstalled/node_modules"
    let r = filter(t, [rel])
    #expect(r.projects.isEmpty)
    #expect(left(r, t, rel)?.contains("installed 2 days ago") == true)
}

@Test func anOldProjectALoginItemRunsFromStays() {
    let t = Tree()
    old(t, "code/old", days: 400)
    t.launchAgent("com.me.old.plist", ["Label": "old", "WorkingDirectory": t.root + "/code/old"])
    let r = filter(t, ["code/old/node_modules"])
    #expect(r.projects.isEmpty)
    #expect(left(r, t, "code/old/node_modules") == OldProjects.reason("the login item com.me.old.plist runs from old"))
}
