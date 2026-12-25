import Darwin
import Foundation
import Testing

@testable import CleanKit

// MARK: - Helpers

extension Tree {
    /// A file of its own random bytes, so nothing else on disk shares its blocks.
    @discardableResult
    func blob(_ rel: String, bytes: Int = 300_000) -> String {
        let p = root + "/" + rel
        try! FileManager.default.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        var data = Data(count: bytes)
        data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, bytes) }
        try! data.write(to: URL(fileURLWithPath: p))
        return p
    }
    /// An APFS clone of `from`: a new file that shares all its blocks.
    func clone(_ from: String, _ to: String) {
        dir((to as NSString).deletingLastPathComponent)
        #expect(clonefile(root + "/" + from, root + "/" + to, 0) == 0)
    }
    func hardLink(_ from: String, _ to: String) {
        dir((to as NSString).deletingLastPathComponent)
        #expect(link(root + "/" + from, root + "/" + to) == 0)
    }
    func allocated(_ rel: String) -> UInt64 {
        var st = stat()
        lstat(root + "/" + rel, &st)
        return UInt64(st.st_blocks) * 512
    }
    /// A project with sources, a lockfile and one installed package, last touched `days` ago.
    func project(_ rel: String, lock: String? = "package-lock.json", days: Double = 60, git: Bool = true) {
        if git { dir(rel + "/.git") }
        var made = [rel + "/package.json", rel + "/src/app.ts"]
        if let lock { made.append(rel + "/" + lock) }
        for f in made { file(f, "{}") }
        blob(rel + "/node_modules/left-pad/index.js")
        for f in made + [rel + "/src", rel + "/node_modules"] { age(f, days: days) }
        // The marker the package manager writes last, empty so it takes no blocks. Written now: what a
        // test adds to the folder next is within the hour an install may take. bun leaves none.
        let markers = ["package-lock.json": ".package-lock.json", "pnpm-lock.yaml": ".modules.yaml", "yarn.lock": ".yarn-integrity"]
        if let marker = lock.flatMap({ markers[$0] }) { file(rel + "/node_modules/" + marker, "") }
    }
    func group(git: FakeGit = FakeGit(), caches: [String] = [], running: [RunningProcess] = []) -> DependencyGroup {
        var config = ExpansionConfig(projectRoots: [root + "/code"])
        config.runner = git.runner
        var g = DependencyGroup(config: config)
        g.home = root
        g.isolated = false
        g.ignore = IgnoreList()
        g.caches = caches.map { root + "/" + $0 }
        g.processes = { running }
        return g
    }
}

// MARK: - Joint measure

@Test func twoClonesFreeNothingAloneAndTheirDataOnceTogether() {
    let t = Tree()
    t.blob("a/node_modules/pkg/big.js")
    t.clone("a/node_modules/pkg/big.js", "b/node_modules/pkg/big.js")
    let size = t.allocated("a/node_modules/pkg/big.js")
    let a = t.root + "/a/node_modules", b = t.root + "/b/node_modules"

    let alone = Walker.measureTogether([a])
    #expect(alone.freed == 0)
    #expect(alone.onDisk == size)
    #expect(alone.heldElsewhere == size)

    let both = Walker.measureTogether([a, b])
    #expect(both.freed == size)  // once, not twice
    #expect(both.onDisk == size)
    #expect(both.duBytes == 2 * size)  // what du reports for the two folders
    #expect(both.heldElsewhere == 0)
    #expect(both.each.map(\.bytes) == [0, 0])
    #expect(both.onDiskEach == [size, size])
    #expect(both.freedWithHolders == nil)
    #expect(both.errors == 0)
}

@Test func hardLinkHeldOutsideTheSetIsNotFreed() {
    let t = Tree()
    t.blob("store/files/aa")
    t.hardLink("store/files/aa", "a/node_modules/pkg/index.js")
    t.hardLink("store/files/aa", "b/node_modules/pkg/index.js")
    t.blob("a/node_modules/pkg/own.js", bytes: 50_000)
    let size = t.allocated("store/files/aa"), own = t.allocated("a/node_modules/pkg/own.js")
    let a = t.root + "/a/node_modules", b = t.root + "/b/node_modules"

    let set = Walker.measureTogether([a, b])
    #expect(set.freed == own)  // the store still holds the linked file
    #expect(set.onDisk == size + own)
    #expect(set.duBytes == size + own)  // du counts a hard link once
    #expect(set.heldElsewhere == size)

    let withStore = Walker.measureTogether([a, b, t.root + "/store"])
    #expect(withStore.freed == size + own)
}

@Test func cloneHeldByACacheCountsOnlyWithTheCache() {
    let t = Tree()
    t.blob("cache/pkg@1/big.js")
    t.blob("cache/other@2/unrelated.js", bytes: 80_000)
    t.clone("cache/pkg@1/big.js", "a/node_modules/pkg/big.js")
    t.clone("cache/pkg@1/big.js", "b/node_modules/pkg/big.js")
    let size = t.allocated("cache/pkg@1/big.js"), unrelated = t.allocated("cache/other@2/unrelated.js")
    let a = t.root + "/a/node_modules", b = t.root + "/b/node_modules", cache = t.root + "/cache"

    let j = Walker.measureTogether([a, b], holders: [cache, t.root + "/no-such-cache"])
    #expect(j.freed == 0)  // never more than is really freed
    #expect(j.onDisk == size)
    #expect(j.holders.first?.path == cache)
    #expect(j.holders.first?.shared == size)
    #expect(j.freedWithHolders == size)  // the set's data, not the cache's other packages
    #expect(j.holders.first?.alone.bytes == unrelated)
    // Too little is held elsewhere to be worth reading a whole cache.
    #expect(Walker.measureTogether([a, b], holders: [cache], holdersFrom: size + 1).holders.isEmpty)

    // A third clone nobody was asked about keeps the data alive whatever is removed.
    t.clone("cache/pkg@1/big.js", "elsewhere/big.js")
    let held = Walker.measureTogether([a, b], holders: [cache])
    #expect(held.freed == 0)
    #expect(held.freedWithHolders == 0)
}

@Test func overlappingFoldersAreMeasuredOnce() {
    let t = Tree()
    t.blob("a/node_modules/pkg/big.js")
    let size = t.allocated("a/node_modules/pkg/big.js")
    let a = t.root + "/a/node_modules"
    let j = Walker.measureTogether([a, a + "/pkg", a + "/"])
    #expect(j.freed == size)
    #expect(j.each.map(\.bytes) == [size, 0, 0])
}

// MARK: - Which projects qualify

@Test func unusedProjectWithALockfileIsOfferedWithItsRestoreCommand() {
    let t = Tree()
    t.project("code/shop")
    let r = t.group().report()
    #expect(r.skipped.isEmpty)
    let p = try! #require(r.projects.first)
    #expect(p.name == "shop")
    #expect(p.folders == [t.root + "/code/shop/node_modules"])
    #expect(p.manager == .npm)
    #expect(p.lockfile == "package-lock.json")
    #expect(p.restore == "cd \(Dependencies.shellQuoted(t.root + "/code/shop")) && npm ci")
    #expect(p.ageDays >= 59 && p.ageDays <= 60)
    #expect(p.sizeOnDisk == t.allocated("code/shop/node_modules/left-pad/index.js"))
    #expect(r.freed == p.sizeOnDisk)
    #expect(p.checked.contains { $0.contains("not read deeper") })
}

@Test func noLockfileIsNotOffered() {
    let t = Tree()
    t.project("code/scratch", lock: nil)
    let r = t.group().report()
    #expect(r.projects.isEmpty)
    #expect(r.skipped.map(\.reason) == ["no lockfile next to it: nothing could bring it back"])
    #expect(r.freed == 0)
}

@Test func recentProjectIsNotOffered() {
    let t = Tree()
    t.project("code/edited", days: 60)
    t.age("code/edited/src/app.ts", days: 3)  // an edit
    t.project("code/committed", days: 60)
    t.file("code/committed/.git/HEAD", "ref: refs/heads/main")  // git activity, now
    t.project("code/old", days: 15)
    // A build folder removed today changes the folder's date, not a file's: still unused.
    t.dir("code/old/src/new-empty-folder")
    let r = t.group().report()
    #expect(r.projects.map(\.name) == ["old"])
    #expect(r.skipped.count == 2)
    #expect(r.skipped.allSatisfy { $0.reason.hasPrefix("you worked in") })
}

@Test func dirtyProjectIsStillOfferedButADirtyLockfileIsNot() {
    let t = Tree()
    t.project("code/shop")
    // Uncommitted source changes: removing node_modules cannot lose them.
    let dirty = t.group(git: FakeGit(status: " M src/app.ts\0 M README.md\0")).report()
    #expect(dirty.projects.map(\.name) == ["shop"])
    #expect(dirty.projects.first?.checked.contains { $0.contains("2 uncommitted source changes") } == true)

    let lock = t.group(git: FakeGit(status: " M package-lock.json\0")).report()
    #expect(lock.projects.isEmpty)
    #expect(lock.skipped.map(\.reason) == ["package-lock.json has uncommitted changes"])
}

@Test func trackedFolderUnreadableGitAndRunningProcessAreLeftOut() {
    let t = Tree()
    t.project("code/shop")
    #expect(t.group(git: FakeGit(tracked: ["node_modules"])).report().skipped.map(\.reason) == ["git tracks files in it"])
    #expect(t.group(git: FakeGit(fail: true)).report().skipped.map(\.reason) == ["could not read the git state of shop"])

    let cwd = Paths.resolved(t.root + "/code/shop") + "/src"
    let server = t.group(running: [RunningProcess(pid: 1, name: "node", cwd: cwd)]).report()
    #expect(server.skipped.map(\.reason) == ["node is running in shop (pid 1)"])
    // A terminal open in the project holds it too (priorities 11e), in its own words.
    let terminal = t.group(running: [RunningProcess(pid: 1, name: "zsh", cwd: cwd)]).report()
    #expect(terminal.projects.isEmpty && terminal.skipped.map(\.reason) == ["a terminal is open in shop"])
}

@Test func folderHoldingUserWorkIsLeftOut() {
    let t = Tree()
    t.project("code/linked")
    t.dir("code/linked/node_modules/my-lib/.git")
    t.project("code/scoped")
    t.file("code/scoped/node_modules/@me/wallet/dev-keypair.json")
    t.project("code/plain")
    let r = t.group().report()
    #expect(r.projects.map(\.name) == ["plain"])
    let reasons: Set<String> = [
        "holds a .git in my-lib: not only installed packages",
        "holds a keypair file (dev-keypair.json) in @me/wallet: not only installed packages",
    ]
    #expect(Set(r.skipped.map(\.reason)) == reasons)
}

@Test func ignoredFolderIsNotShownAndOneHoldingAnIgnoredPathIsKept() {
    let t = Tree()
    t.project("code/hidden")
    t.project("code/holds")
    var g = t.group()
    g.ignore = IgnoreList(paths: [t.root + "/code/hidden/node_modules", t.root + "/code/holds/node_modules/left-pad"])
    let r = g.report()
    #expect(r.projects.isEmpty)
    #expect(r.skipped.map(\.path) == [t.root + "/code/holds/node_modules"])
}

@Test func workspacePackagesGoWithTheRootLockfile() {
    let t = Tree()
    t.project("code/mono", lock: "pnpm-lock.yaml")
    t.file("code/mono/pnpm-workspace.yaml", "packages: ['apps/*']")
    t.file("code/mono/apps/web/package.json", "{}")
    t.blob("code/mono/apps/web/node_modules/react/index.js")
    // Not a workspace package: a build copy with its own package.json and no lockfile.
    t.project("code/single", lock: "bun.lock")
    t.file("code/single/out/package.json", "{}")
    t.blob("code/single/out/node_modules/x/index.js")
    for f in [
        "code/mono/pnpm-workspace.yaml", "code/mono/apps", "code/mono/apps/web", "code/mono/apps/web/package.json",
        "code/mono/apps/web/node_modules", "code/single/out", "code/single/out/package.json", "code/single/out/node_modules",
    ] { t.age(f, days: 60) }
    // A workspace package's folder has no install marker of its own: nothing shows a change made in
    // it, so the whole workspace is left out. bun leaves no marker at all.
    let unmarked = t.group().report()
    #expect(unmarked.projects.isEmpty)
    let noMarker = unmarked.skipped.filter { $0.reason.contains("has no install marker") }.map(\.path)
    #expect(unmarked.skipped.contains { $0.reason.hasPrefix("apps/web/node_modules has no install marker") })
    #expect(
        noMarker == [
            t.root + "/code/mono/apps/web/node_modules", t.root + "/code/mono/node_modules", t.root + "/code/single/node_modules",
        ])
    #expect(unmarked.skipped.count == 4)

    // With a marker in every folder the workspace goes as one, with the root's command.
    t.file("code/mono/apps/web/node_modules/.modules.yaml", "")
    let r = t.group().report()
    let mono = try! #require(r.projects.first { $0.name == "mono" })
    #expect(mono.folders.count == 2)
    #expect(mono.restore.hasSuffix("/code/mono && pnpm install --frozen-lockfile"))
    #expect(r.projects.count == 1)
    let single = Dependencies.lock(for: Dependencies.Hit(path: t.root + "/code/single/node_modules", kind: "node_modules", repo: nil))
    #expect(single.map(Dependencies.restore)?.hasSuffix("&& bun install --frozen-lockfile") == true)
    #expect(r.skipped.map(\.path) == [t.root + "/code/single/node_modules", t.root + "/code/single/out/node_modules"])
}

@Test func sharedDataIsFreedOnlyWhenEveryHolderIsUnused() {
    let t = Tree()
    t.project("code/old-a")
    t.project("code/old-b")
    t.project("code/active", days: 1)
    t.blob("cache/pkg/big.js")
    for p in ["old-a", "old-b", "active"] { t.clone("cache/pkg/big.js", "code/\(p)/node_modules/pkg/big.js") }
    t.blob("code/old-a/twin.js")
    t.clone("code/old-a/twin.js", "code/old-b/node_modules/twin/index.js")
    t.clone("code/old-a/twin.js", "code/old-a/node_modules/twin/index.js")
    try! FileManager.default.removeItem(atPath: t.root + "/code/old-a/twin.js")  // the fixture's own file
    for p in ["old-a", "old-b"] { t.age("code/\(p)/node_modules", days: 60) }
    t.age("code/old-a", days: 60)
    let own = t.allocated("code/old-a/node_modules/left-pad/index.js"), big = t.allocated("cache/pkg/big.js")

    var g = t.group(caches: ["cache"])
    g.cachesFrom = 0
    g.measureEverything = true
    let r = g.report()
    #expect(r.everything?.folders == 3)
    #expect(r.everything?.duBytes == 3 * own + 3 * big + 2 * own)
    #expect(Set(r.projects.map(\.name)) == ["old-a", "old-b"])
    // The twin is whole inside the two folders; the big file is also in the cache and in a project in use.
    #expect(r.freed == 2 * own + big)
    #expect(r.sizeOnDisk == 2 * own + 2 * big)
    #expect(r.heldElsewhere == big)
    #expect(r.caches.map(\.sharedBytes) == [big])
    #expect(r.freedWithCaches == r.freed)  // the project in use still holds it
}

@Test func restoreCommandsDoNotChangeTheLockfile() {
    let t = Tree()
    let root = t.dir("p")
    let cmd = { (m: PackageManager, f: String) in Dependencies.command(Dependencies.Lock(root: root, file: f, manager: m)) }
    #expect(cmd(.yarn, "yarn.lock") == "yarn install --frozen-lockfile")
    t.file("p/.yarnrc.yml", "nodeLinker: node-modules")
    #expect(cmd(.yarn, "yarn.lock") == "yarn install --immutable")
    t.file("p/package.json", #"{"packageManager": "yarn@1.22.22"}"#)
    #expect(cmd(.yarn, "yarn.lock") == "yarn install --frozen-lockfile")
    #expect(cmd(.uv, "uv.lock") == "uv sync --frozen")
    // A Pipfile's dev packages are installed too, as `pipenv install --dev` made them.
    #expect(cmd(.pipenv, "Pipfile.lock") == "PIPENV_VENV_IN_PROJECT=1 pipenv sync --dev")
    #expect(Dependencies.shellQuoted("/a/it's here") == #"'/a/it'\''s here'"#)

    // Two managers' lockfiles: the one package.json names wins.
    t.file("p/yarn.lock")
    t.file("p/package-lock.json")
    #expect(Dependencies.lock(in: root, Dependencies.kinds["node_modules"]!)?.manager == .yarn)
}

// MARK: - Review fixes

/// Changes `count` bytes at the start of a file in place, so a clone of it shares all but one block.
private func overwrite(_ path: String, count: Int = 4) {
    let fd = open(path, O_WRONLY)
    #expect(fd >= 0)
    #expect(pwrite(fd, [UInt8](repeating: 0xAB, count: count), count, 0) == count)
    fsync(fd)
    close(fd)
}

@Test func hardLinksInsideTheSetDoNotFreeBlocksACloneOutsideHolds() {
    let t = Tree()
    t.blob("A/node_modules/p/f", bytes: 8 << 20)
    t.hardLink("A/node_modules/p/f", "A/node_modules/p/g")
    t.clone("A/node_modules/p/f", "Acopy/f")
    let size = t.allocated("A/node_modules/p/f")
    let a = t.root + "/A/node_modules"
    let j = Walker.measureTogether([a])
    #expect(j.freed == 0)
    #expect(j.each.map(\.bytes) == [0])
    #expect(j.onDisk == size)
    #expect(j.onDiskEach == [size])
    #expect(j.heldElsewhere == size)
    // The same measure sizes scan items for Clean.
    #expect(Walker.measure(a).bytes == 0)
    #expect(Walker.measure(t.root + "/A").bytes == 0)

    // With the clone changed in one block, only that block is the links' own.
    let u = Tree()
    u.blob("A/node_modules/p/f", bytes: 8 << 20)
    u.hardLink("A/node_modules/p/f", "A/node_modules/p/g")
    u.clone("A/node_modules/p/f", "Acopy/f")
    overwrite(u.root + "/A/node_modules/p/f")
    let own = Walker.measureTogether([u.root + "/A/node_modules"])
    #expect(own.freed > 0 && own.freed <= 64 << 10)
    #expect(own.onDisk == u.allocated("A/node_modules/p/f"))
}

@Test func aSmallPartlyChangedCloneCountsOnlyItsOwnBlocks() {
    let t = Tree()
    t.blob("outside/orig.js", bytes: 900_000)
    t.clone("outside/orig.js", "A/node_modules/p/c.js")
    overwrite(t.root + "/A/node_modules/p/c.js")
    let size = t.allocated("A/node_modules/p/c.js")
    let j = Walker.measureTogether([t.root + "/A/node_modules"])
    #expect(j.freed > 0 && j.freed <= 64 << 10)  // the one changed block, not 900 KB
    #expect(j.onDisk == size)
    #expect(j.heldElsewhere == size - j.freed)
}

@Test func aDeepRecentEditKeepsTheProjectInUse() {
    let t = Tree()
    t.project("code/mono")
    t.file("code/mono/apps/web/src/components/ui/button.tsx", "export {}")  // edited now, six levels down
    let r = t.group().report()
    #expect(r.projects.isEmpty)
    #expect(r.skipped.map(\.reason).allSatisfy { $0.hasPrefix("you worked in mono") })
    #expect(r.skipped.count == 1)
}

@Test func aProjectTooBigToDateIsLeftOut() {
    let t = Tree()
    t.project("code/huge")
    for i in 0..<30 {
        let f = "code/huge/src/d\(i % 3)/f\(i).ts"
        t.file(f)
        t.age(f, days: 60)
    }
    var g = t.group()
    g.editEntries = 10
    let r = g.report()
    #expect(r.projects.isEmpty)
    #expect(r.skipped.map(\.reason) == ["huge has too many files to tell when it was last edited"])
    // With room to read it all, the answer is its newest edit.
    #expect(t.group().report().projects.map(\.name) == ["huge"])
    // Build output written now is a sign of use: someone built or ran the project.
    t.file("code/huge/dist/bundle.js")
    t.file("code/huge/build/out.o")
    guard case .at(let newest) = Dependencies.lastFileEdit(t.root + "/code/huge", skipping: [], recent: .max) else {
        Issue.record("no answer")
        return
    }
    #expect(Int64(time(nil)) - newest < 86400)
}

// MARK: - Safety fixes

@Test func aSmallPartlyChangedHardLinkInACacheCountsOnlyItsOwnBlocks() throws {
    let t = Tree()
    // The cache's link is at its top and the project's link deep, so the cache is read first.
    t.blob("cache/f", bytes: 900_000)
    t.hardLink("cache/f", "A/node_modules/a/b/c/d/f")
    t.clone("cache/f", "elsewhere/f")
    overwrite(t.root + "/cache/f")
    let j = Walker.measureTogether([t.root + "/A/node_modules"], holders: [t.root + "/cache"], holdersFrom: 0)
    #expect(j.freed == 0)
    let withCache = try #require(j.freedWithHolders)
    #expect(withCache > 0 && withCache <= 64 << 10)  // the one changed block, not 900 KB
    #expect(j.holders.first?.shared == withCache)
    #expect(j.onDisk == t.allocated("cache/f"))
}

@Test func aNewFileInABuildFolderKeepsTheProjectInUse() {
    let t = Tree()
    // The only edit is in a source folder named like build output.
    t.project("code/monorepo")
    t.file("code/monorepo/packages/build/src/index.ts", "export {}")
    // Rebuilt today.
    t.project("code/bundled")
    t.file("code/bundled/dist/bundle.js")
    // A uv project run today: Python rewrote its bytecode.
    t.dir("code/tool/.git")
    for f in ["pyproject.toml", "uv.lock", "src/app/main.py", ".venv/pyvenv.cfg"] {
        t.file("code/tool/" + f)
        t.age("code/tool/" + f, days: 30)
    }
    t.blob("code/tool/.venv/lib/python3.13/site-packages/pkg/mod.py")
    t.age("code/tool/.venv/lib/python3.13/site-packages/pkg/mod.py", days: 30)
    t.file("code/tool/src/app/__pycache__/main.cpython-313.pyc")
    // Old build output hides nothing.
    t.project("code/quiet")
    for f in ["dist/bundle.js", "target/debug/app", "coverage/lcov.info", "src/__pycache__/x.pyc"] {
        t.file("code/quiet/" + f)
        t.age("code/quiet/" + f, days: 60)
    }
    let r = t.group().report()
    #expect(r.projects.map(\.name) == ["quiet"])
    let left = r.skipped.map { (($0.path as NSString).deletingLastPathComponent as NSString).lastPathComponent }
    #expect(Set(left) == ["monorepo", "bundled", "tool"])
    #expect(r.skipped.allSatisfy { $0.reason.hasPrefix("you worked in") })
}

@Test func aLinkNotSurelyInsideTheProjectIsLeftOut() {
    let t = Tree()
    let nm = { (p: String) in t.root + "/code/" + p + "/node_modules/" }
    // The target is gone: `npm ci` would not make the link again.
    t.project("code/gone")
    #expect(symlink(t.root + "/src/my-lib", nm("gone") + "my-lib") == 0)
    // Through a link in the project to a folder outside it.
    t.project("code/detour")
    t.file("elsewhere/my-lib/index.js")
    #expect(symlink(t.root + "/elsewhere/my-lib", t.root + "/code/detour/linked") == 0)
    #expect(symlink("../linked", nm("detour") + "my-lib") == 0)
    // A folder that only has a store's name in its path.
    t.project("code/lookalike", lock: "pnpm-lock.yaml")
    t.file("elsewhere/pnpm/store/my-lib/index.js")
    #expect(symlink(t.root + "/elsewhere/pnpm/store/my-lib", nm("lookalike") + "my-lib") == 0)
    // pnpm's own store: its install links there again. Another package manager's would not.
    t.file("Library/pnpm/store/v10/links/react/index.js")
    t.project("code/pnpm", lock: "pnpm-lock.yaml")
    #expect(symlink(t.root + "/Library/pnpm/store/v10/links/react", nm("pnpm") + "react") == 0)
    t.project("code/npm-into-store")
    #expect(symlink(t.root + "/Library/pnpm/store/v10/links/react", nm("npm-into-store") + "react") == 0)
    // Points into the project, at nothing.
    t.project("code/dangling")
    #expect(symlink("../packages/removed", nm("dangling") + "removed") == 0)

    let r = t.group().report()
    #expect(r.projects.map(\.name) == ["pnpm"])
    let reasons = Dictionary(
        uniqueKeysWithValues: r.skipped.map { ((($0.path as NSString).deletingLastPathComponent as NSString).lastPathComponent, $0.reason) }
    )
    #expect(reasons["gone"]?.hasPrefix("holds my-lib, a link to \(Paths.tilde(t.root + "/src/my-lib")) outside the project") == true)
    #expect(reasons["detour"]?.hasPrefix("holds my-lib, a link to ") == true)
    #expect(reasons["lookalike"]?.hasPrefix("holds my-lib, a link to ") == true)
    #expect(reasons["npm-into-store"]?.hasPrefix("holds react, a link to ") == true)
    #expect(reasons["dangling"]?.hasPrefix("could not check it for your own work (removed is a link to nothing") == true)
}

@Test func noFileChangedAfterTheInstallIsSaidOnlyWhenAMarkerWasCompared() throws {
    let t = Tree()
    t.project("code/marked")
    t.file("code/marked/node_modules/.package-lock.json", "{}")
    t.age("code/marked/node_modules/.package-lock.json", days: 30)
    t.age("code/marked/node_modules/left-pad/index.js", days: 30)
    t.project("code/bare", lock: "bun.lock")  // bun leaves no marker
    let r = t.group().report()
    #expect(r.projects.map(\.name) == ["marked"])
    #expect(r.projects.first?.checked.contains { $0.contains("no file changed after the install") } == true)
    #expect(r.skipped.map(\.path) == [t.root + "/code/bare/node_modules"])
}

@Test func aFolderWithNoInstallMarkerIsLeftOut() {
    let t = Tree()
    // bun leaves no marker, so this edit in a package cannot be told from an installed file.
    t.project("code/bun", lock: "bun.lock")
    t.file("code/bun/node_modules/left-pad/index.js", "patched by hand")
    // Composer leaves none either.
    for f in ["composer.json", "composer.lock", "src/index.php", "vendor/autoload.php", "vendor/acme/mypackage/composer.json"] {
        t.file("code/php/" + f)
        t.age("code/php/" + f, days: 60)
    }
    t.file("code/php/vendor/acme/mypackage/src/Foo.php", "<?php // edited today")
    let r = t.group().report()
    #expect(r.projects.isEmpty)
    #expect(r.skipped.map(\.path) == [t.root + "/code/bun/node_modules", t.root + "/code/php/vendor"])
    #expect(
        r.skipped.allSatisfy {
            $0.reason == "it has no install marker to compare its files with, so a change you made inside it could not be seen"
        })
}

@Test func aBuildInAHiddenFolderKeepsTheProjectInUse() {
    let t = Tree()
    let fresh = [
        "next": ".next/server/pages/index.js", "turbo": ".turbo/cache/abc-meta.json", "gradle": ".gradle/8.5/fileHashes/fileHashes.bin",
        "swiftpm": ".build/debug/.swiftmodule-cache/App.swiftmodule", "env": ".env",
        // Settings written by hand are work on the project too.
        "idea": ".idea/workspace.xml", "github": ".github/workflows/ci.yml", "vscode": ".vscode/settings.json",
        "storybook": ".storybook/main.ts",
    ]
    for (name, file) in fresh {
        t.project("code/" + name)
        t.file("code/\(name)/\(file)")
    }
    // Finder's file is not a build or an edit.
    t.project("code/quiet")
    t.file("code/quiet/.DS_Store")
    for f in [".next/server/pages/index.js", ".env"] {
        t.file("code/quiet/" + f)
        t.age("code/quiet/" + f, days: 60)
    }
    let r = t.group().report()
    #expect(r.projects.map(\.name) == ["quiet"])
    #expect(r.skipped.count == fresh.count)
    #expect(r.skipped.allSatisfy { $0.reason.hasPrefix("you worked in") })
}

@Test func aToolCacheWrittenInNodeModulesKeepsTheProjectInUse() {
    let t = Tree()
    t.project("code/babel")
    t.file("code/babel/node_modules/.cache/babel-loader/abc.json")
    t.project("code/vite")
    t.file("code/vite/node_modules/.vite/deps/react.js")
    t.project("code/quiet")
    t.file("code/quiet/node_modules/.cache/babel-loader/abc.json")
    t.age("code/quiet/node_modules/.cache/babel-loader/abc.json", days: 60)
    let r = t.group().report()
    #expect(r.projects.map(\.name) == ["quiet"])
    #expect(r.skipped.count == 2)
    #expect(r.skipped.allSatisfy { $0.reason.hasPrefix("you worked in") })
}

@Test func aProjectXcodeBuildsIsLeftOut() {
    let t = Tree()
    // Xcode writes its builds to DerivedData in the Library, so nothing in the project dates one.
    t.project("code/mobile")
    t.file("code/mobile/ios/App.xcodeproj/project.pbxproj")
    t.age("code/mobile/ios/App.xcodeproj/project.pbxproj", days: 60)
    let r = t.group().report()
    #expect(r.projects.isEmpty)
    #expect(
        r.skipped.map(\.reason) == [
            "mobile holds an Xcode project (ios/App.xcodeproj): Xcode builds outside the project, so its last use is not known (no Xcode build folder of it in DerivedData dates it)"
        ])
}

/// An old CocoaPods project at `code/<name>`, as `pod install` leaves it.
private func podsProject(_ t: Tree, _ name: String = "phone", podfile: String = "pod 'Alamofire'\n") {
    let files = ["Podfile", "Podfile.lock", "Phone.xcodeproj/project.pbxproj", "Phone/App.swift", "Pods/Alamofire/Source/AF.swift"]
    for f in files { t.file("code/\(name)/" + f, f == "Podfile" ? podfile : "x") }
    t.file("code/\(name)/Pods/Manifest.lock", "PODS:\n")
    for f in files + ["Pods/Manifest.lock"] { t.age("code/\(name)/" + f, days: 120) }
}

/// A DerivedData folder for `workspace`, its files written `days` ago; `plist` replaces its info.plist.
private func derived(
    _ t: Tree, _ folder: String, workspace: String, days: Double, lastAccessed: Double? = nil, plist: [String: Any]? = nil
) {
    let dd = "Library/Developer/Xcode/DerivedData/" + folder
    var info: [String: Any] = plist ?? ["WorkspacePath": workspace]
    if let lastAccessed { info["LastAccessedDate"] = Date(timeIntervalSinceNow: -lastAccessed * 86400) }
    t.file(dd + "/info.plist")
    let data = try! PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
    try! data.write(to: URL(fileURLWithPath: t.root + "/" + dd + "/info.plist"))
    t.file(dd + "/Build/Products/Phone.o")
    for f in ["/info.plist", "/Build/Products/Phone.o"] { t.age(dd + f, days: days) }
}

private func offered(_ t: Tree) -> [String] { t.group().report().projects.flatMap(\.folders) }
private func reasons(_ t: Tree) -> [String] { t.group().report().skipped.map(\.reason) }

@Test func podsOfAnOldXcodeProjectAreDatedByItsDerivedData() {
    let t = Tree()
    podsProject(t)
    derived(t, "Phone-abcd", workspace: t.root + "/code/phone/Phone.xcodeproj", days: 120)
    // Shared folders hold no info.plist and name no project; a build folder of a project that is gone names another.
    t.file("Library/Developer/Xcode/DerivedData/SDKExplicitPrecompiledModules/a.pcm")
    t.file("Library/Developer/Xcode/DerivedData/PrecompiledHeaders/b.pch")
    derived(t, "Gone-ffff", workspace: t.root + "/code/gone/Gone.xcodeproj", days: 1)
    let r = t.group().report()
    #expect(r.skipped.map(\.reason) == [])
    #expect(r.projects.map(\.folders) == [[t.root + "/code/phone/Pods"]])
    #expect(r.projects.first?.restore.hasSuffix("&& pod install") == true)
}

@Test func podsStayWhenAnyBuildFolderOfTheProjectIsRecent() {
    let t = Tree()
    podsProject(t)
    derived(t, "Phone-old", workspace: t.root + "/code/phone/Phone.xcodeproj", days: 200)
    // Spelled with other case, as Xcode may record it: still this project.
    derived(t, "Phone-new", workspace: t.root + "/CODE/phone/Phone.xcodeproj", days: 2)
    #expect(reasons(t).first?.hasPrefix("you worked in phone") == true)
    // Opened yesterday (Xcode records it), with every built file old.
    let opened = Tree()
    podsProject(opened)
    derived(opened, "Phone-abcd", workspace: opened.root + "/code/phone/Phone.xcodeproj", days: 120, lastAccessed: 1)
    #expect(reasons(opened).first?.hasPrefix("you worked in phone") == true)
}

@Test func aSiblingProjectsBuildFolderDoesNotDateThisOne() {
    let t = Tree()
    podsProject(t)
    t.dir("code/phone2/Phone.xcodeproj")
    derived(t, "Phone-abcd", workspace: t.root + "/code/phone2/Phone.xcodeproj", days: 120)
    #expect(offered(t).isEmpty)
    #expect(reasons(t).first?.contains("no Xcode build folder of it in DerivedData") == true)
}

@Test func aBuildFolderReachedThroughALinkDatesTheProject() {
    let t = Tree()
    podsProject(t)
    #expect(symlink(t.root + "/code/phone", t.root + "/phone-link") == 0)
    derived(t, "Phone-abcd", workspace: t.root + "/phone-link/Phone.xcodeproj", days: 2)
    #expect(reasons(t).first?.hasPrefix("you worked in phone") == true)
    // The link is gone: a build folder for a workspace of the same name may still be this project's.
    let gone = Tree()
    podsProject(gone)
    derived(gone, "Phone-abcd", workspace: gone.root + "/old-link/Phone.xcodeproj", days: 2)
    #expect(offered(gone).isEmpty)
}

@Test func podsWithNoBuildFolderOrAnUnreadableOneStay() {
    let never = Tree()
    podsProject(never)
    #expect(offered(never).isEmpty)
    let unreadable = Tree()
    podsProject(unreadable)
    derived(unreadable, "Phone-abcd", workspace: unreadable.root + "/code/phone/Phone.xcodeproj", days: 120)
    derived(unreadable, "Other-abcd", workspace: "", days: 120, plist: ["Nothing": 1])
    #expect(offered(unreadable).isEmpty)
    let missing = Tree()
    podsProject(missing)
    derived(missing, "Phone-abcd", workspace: missing.root + "/code/phone/Phone.xcodeproj", days: 120)
    missing.file("Library/Developer/Xcode/DerivedData/Odd-abcd/Build/x")
    #expect(offered(missing).isEmpty)
}

@Test func podsStayWhenXcodeBuildsSomewhereElse() {
    let custom = Tree()
    podsProject(custom)
    derived(custom, "Phone-abcd", workspace: custom.root + "/code/phone/Phone.xcodeproj", days: 120)
    let prefs = try! PropertyListSerialization.data(
        fromPropertyList: ["IDECustomDerivedDataLocation": "/Volumes/Fast/DD"], format: .xml, options: 0)
    custom.file("Library/Preferences/com.apple.dt.Xcode.plist")
    try! prefs.write(to: URL(fileURLWithPath: custom.root + "/Library/Preferences/com.apple.dt.Xcode.plist"))
    #expect(offered(custom).isEmpty)
    // The project's own workspace settings move its builds.
    let project = Tree()
    podsProject(project)
    derived(project, "Phone-abcd", workspace: project.root + "/code/phone/Phone.xcodeproj", days: 120)
    let rel = "code/phone/Phone.xcodeproj/project.xcworkspace/xcuserdata/me.xcuserdatad/WorkspaceSettings.xcsettings"
    project.file(rel)
    let settings = try! PropertyListSerialization.data(
        fromPropertyList: ["BuildLocationStyle": "UseTargetSettings"], format: .xml, options: 0)
    try! settings.write(to: URL(fileURLWithPath: project.root + "/" + rel))
    project.age(rel, days: 120)
    #expect(offered(project).isEmpty)
    #expect(reasons(project).first?.hasPrefix("the Xcode settings of phone (Phone.xcodeproj/") == true)
}

@Test func podsChangedAfterTheirInstallStay() {
    let t = Tree()
    podsProject(t)
    derived(t, "Phone-abcd", workspace: t.root + "/code/phone/Phone.xcodeproj", days: 120)
    t.age("code/phone/Pods/Manifest.lock", days: 130)
    #expect(reasons(t).first?.hasPrefix("a file in it changed after the install") == true)
}

@Test func reactNativePodsStayWhileThePodfileReadsNodeModules() {
    let t = Tree()
    t.project("code/app", days: 120)
    let podfile = "require_relative '../node_modules/react-native/scripts/react_native_pods'\n"
    podsProject(t, "app/ios", podfile: podfile)
    derived(t, "Phone-abcd", workspace: t.root + "/code/app/ios/Phone.xcodeproj", days: 120)
    #expect(!offered(t).contains(t.root + "/code/app/ios/Pods"))
    #expect(reasons(t).contains("its Podfile reads from node_modules: pod install alone would not bring it back"))
}

@Test func modernReactNativeAndExpoPodsStayWithoutNamingNodeModules() {
    // React Native 0.72+ and Expo find their scripts with `require.resolve`; a package.json above the Podfile says the same.
    let modern = Tree()
    let line =
        #"pods = Pod::Executable.execute_command('node', ['-p', 'require.resolve("react-native/scripts/react_native_pods.rb")'])"#
    podsProject(modern, podfile: line + "\n")
    derived(modern, "Phone-abcd", workspace: modern.root + "/code/phone/Phone.xcodeproj", days: 120)
    #expect(offered(modern).isEmpty)
    let expo = Tree()
    expo.file("code/app/package.json", "{}")
    expo.age("code/app/package.json", days: 120)
    podsProject(expo, "app/ios")
    derived(expo, "Phone-abcd", workspace: expo.root + "/code/app/ios/Phone.xcodeproj", days: 120)
    #expect(!offered(expo).contains(expo.root + "/code/app/ios/Pods"))
    #expect(reasons(expo).contains("its Podfile reads from node_modules: pod install alone would not bring it back"))
}

@Test func anOrphanBuildFolderOfASwiftPackageWithTheProjectsNameKeepsItOut() {
    let t = Tree()
    podsProject(t)
    derived(t, "Phone-abcd", workspace: t.root + "/code/phone/Phone.xcodeproj", days: 120)
    derived(t, "phone-ffff", workspace: t.root + "/old-place/phone", days: 2)
    #expect(offered(t).isEmpty)
}

@Test func aProjectWithNoDateIsLeftOut() {
    let t = Tree()
    t.project("code/undated", git: false)
    for f in ["package.json", "package-lock.json", "src/app.ts"] {
        var times = [timeval(tv_sec: 0, tv_usec: 0), timeval(tv_sec: 0, tv_usec: 0)]
        utimes(t.root + "/code/undated/" + f, &times)
    }
    let r = t.group().report()
    #expect(r.projects.isEmpty)
    #expect(r.skipped.map(\.reason) == ["nothing in undated shows when it was last used"])
}

@Test func aLinkedPackageOutsideTheProjectIsLeftOut() {
    let t = Tree()
    t.file("code/my-lib/index.js")
    t.file("code/ui-kit/index.js")
    t.project("code/linked")
    #expect(symlink(t.root + "/code/my-lib", t.root + "/code/linked/node_modules/my-lib") == 0)
    t.project("code/scoped")
    t.dir("code/scoped/node_modules/@me")
    #expect(symlink("../../../ui-kit", t.root + "/code/scoped/node_modules/@me/ui-kit") == 0)
    // pnpm's own links, and a workspace package, point inside the project.
    t.project("code/pnpm", lock: "pnpm-lock.yaml")
    t.file("code/pnpm/node_modules/.pnpm/react@18.0.0/node_modules/react/index.js")
    #expect(symlink(".pnpm/react@18.0.0/node_modules/react", t.root + "/code/pnpm/node_modules/react") == 0)
    t.file("code/pnpm/packages/shared/package.json")
    t.dir("code/pnpm/node_modules/@mono")
    #expect(symlink("../../packages/shared", t.root + "/code/pnpm/node_modules/@mono/shared") == 0)
    for p in ["code/pnpm/packages/shared/package.json", "code/pnpm/node_modules/.pnpm/react@18.0.0/node_modules/react/index.js"] {
        t.age(p, days: 60)
    }
    let r = t.group().report()
    #expect(r.projects.map(\.name) == ["pnpm"])
    let reasons = Dictionary(
        uniqueKeysWithValues: r.skipped.map { ((($0.path as NSString).deletingLastPathComponent as NSString).lastPathComponent, $0.reason) }
    )
    #expect(
        reasons["linked"]
            == "holds my-lib, a link to \(Paths.tilde(t.root + "/code/my-lib")) outside the project: the restore command would not bring it back"
    )
    #expect(reasons["scoped"]?.hasPrefix("holds @me/ui-kit, a link to ") == true)
}

@Test func aFolderChangedAfterItsInstallIsLeftOut() {
    let t = Tree()
    for (name, lock, marker) in [
        ("npm", "package-lock.json", ".package-lock.json"), ("pnpm", "pnpm-lock.yaml", ".modules.yaml"),
        ("yarn", "yarn.lock", ".yarn-integrity"), ("tools", "package-lock.json", ".package-lock.json"),
    ] {
        t.project("code/\(name)", lock: lock)
        t.file("code/\(name)/node_modules/\(marker)", "{}")
        t.age("code/\(name)/node_modules/\(marker)", days: 30)
        t.age("code/\(name)/node_modules/left-pad/index.js", days: 30)
    }
    // Patched by hand after the install.
    for name in ["npm", "pnpm", "yarn"] { t.file("code/\(name)/node_modules/left-pad/patched.js") }
    // Build tools write their caches there; that is not the user's work. (Written lately, it is a
    // sign of use: `aToolCacheWrittenInNodeModulesKeepsTheProjectInUse`.)
    for f in ["code/tools/node_modules/.cache/babel/x.json", "code/tools/node_modules/.vite/deps/react.js"] {
        t.file(f)
        t.age(f, days: 20)
    }
    let r = t.group().report()
    #expect(r.projects.map(\.name) == ["tools"])
    #expect(r.skipped.count == 3)
    #expect(r.skipped.allSatisfy { $0.reason.hasPrefix("a file in it changed after the install (left-pad/patched.js") })
}

// MARK: - Second review

@Test func aSwiftPackageXcodeBuildsIsLeftOut() {
    let t = Tree()
    // Xcode keeps a package's workspace in `.swiftpm` and builds it into DerivedData.
    t.project("code/pkg")
    for f in ["Package.swift", ".swiftpm/xcode/package.xcworkspace/contents.xcworkspacedata"] {
        t.file("code/pkg/" + f)
        t.age("code/pkg/" + f, days: 60)
    }
    let r = t.group().report()
    #expect(r.projects.isEmpty)
    #expect(
        r.skipped.map(\.reason) == [
            "pkg holds an Xcode project (.swiftpm): Xcode builds outside the project, so its last use is not known (no Xcode build folder of it in DerivedData dates it)"
        ])
}

@Test func moreHiddenBuildFoldersKeepTheProjectInUse() {
    let t = Tree()
    t.project("code/nx")
    t.file("code/nx/.nx/cache/run.json")
    t.project("code/worker")
    t.file("code/worker/.wrangler/state/v3/cache/x.sqlite")
    let r = t.group().report()
    #expect(r.projects.isEmpty)
    #expect(r.skipped.count == 2)
    #expect(r.skipped.allSatisfy { $0.reason.hasPrefix("you worked in") })
}

@Test func markersOfTwoPackageManagersLeaveTheProjectOut() {
    let t = Tree()
    // A pnpm project where npm also ran: which of them wrote a file is not known.
    t.project("code/both", lock: "pnpm-lock.yaml")
    t.file("code/both/node_modules/.package-lock.json", "")
    let r = t.group().report()
    #expect(r.projects.isEmpty)
    #expect(
        r.skipped.map(\.reason) == [
            "it holds the install markers of two package managers (.modules.yaml and .package-lock.json), so which install "
                + "wrote its files is not known"
        ])
}

@Test func anNpmFolderInstalledInStepsIsLeftOut() throws {
    let t = Tree()
    // A file patched by hand ten days ago, then `npm install` of something else wrote the marker again.
    for (name, lock) in [("npm", "package-lock.json"), ("pnpm", "pnpm-lock.yaml")] {
        t.project("code/" + name, lock: lock)
        t.age("code/\(name)/node_modules/left-pad/index.js", days: 40)
        t.file("code/\(name)/node_modules/left-pad/patched.js")
        t.age("code/\(name)/node_modules/left-pad/patched.js", days: 10)
    }
    let r = t.group().report()
    #expect(r.skipped.map(\.path) == [t.root + "/code/npm/node_modules"])
    #expect(r.skipped.first?.reason.hasPrefix("a file in it is older than its last install (left-pad/") == true)
    // pnpm's files keep the dates of its store, so the same cannot be told there. It is said, not hidden.
    let pnpm = try #require(r.projects.first)
    #expect(pnpm.name == "pnpm")
    #expect(pnpm.checked.contains { $0.contains("changed by hand inside it before the last install would not be seen") })
    #expect(r.check.contains("a reinstall does not bring those changes back"))
}

@Test func aProjectWhoseHandChangesCannotBeSeenSaysWhatIsLost() throws {
    let t = Tree()
    t.project("code/a-npm")
    t.project("code/b-pnpm", lock: "pnpm-lock.yaml")
    t.project("code/c-yarn", lock: "yarn.lock")
    let r = t.group().report()
    let checked = Dictionary(uniqueKeysWithValues: r.projects.map { ($0.name, $0.checked) })
    #expect(checked.count == 3)
    let lost = { (command: String) in
        "A file you changed by hand inside it before the last install would not be seen; it goes to the Trash with the folder "
            + "and `\(command)` does not bring it back."
    }
    #expect(try #require(checked["b-pnpm"]).contains(lost("pnpm install --frozen-lockfile")))
    #expect(try #require(checked["c-yarn"]).contains(lost("yarn install --frozen-lockfile")))
    #expect(try !#require(checked["a-npm"]).contains { $0.contains("does not bring it back") })
}

/// A folder of the user's, tagged as a cache to keep it out of backups, may sit among the packages.
@Test func aProjectWhoseDependenciesHoldAFolderTaggedByHandIsLeftOut() {
    let t = Tree()
    let tag = "Signature: 8a477f597d28d172789f06886806bc55\n"
    let mine = ["top": "my-data", "scoped": "@me/my-data", "deep": "left-pad/a/b/my-data"]
    for (name, folder) in mine {
        t.project("code/" + name)
        t.file("code/\(name)/node_modules/\(folder)/cachedir.tag", tag)
        t.file("code/\(name)/node_modules/\(folder)/photo.raw")
    }
    // Tags that say nothing about the user's files: on the folder itself, in a tool's cache, or left by a tool.
    t.project("code/plain")
    for f in ["CACHEDIR.TAG", ".cache/CACHEDIR.TAG", "native/target/CACHEDIR.TAG"] { t.file("code/plain/node_modules/" + f, tag) }
    t.file("code/plain/node_modules/.cache/x")
    t.file("code/plain/node_modules/native/target/.rustc_info.json")
    for f in [".cache/CACHEDIR.TAG", ".cache/x"] { t.age("code/plain/node_modules/" + f, days: 60) }
    let r = t.group().report()
    #expect(r.projects.map(\.name) == ["plain"])
    let why = Dictionary(uniqueKeysWithValues: r.skipped.map { ($0.path, $0.reason) })
    for (name, folder) in mine { #expect(why[t.root + "/code/\(name)/node_modules"] == KeepSafe.holdsTagged(folder), "\(name)") }
}

/// A Python environment has no install marker, so none is offered here; the look inside must still tell
/// a tagged folder from a normal environment, which uv and virtualenv tag at its top.
@Test func aPythonEnvironmentIsToldFromAFolderTaggedInIt() {
    let t = Tree()
    let tag = "Signature: 8a477f597d28d172789f06886806bc55\n"
    for f in ["CACHEDIR.TAG", "pyvenv.cfg", "bin/python", "lib/python3.12/site-packages/a/a.py"] { t.file("app/.venv/" + f, tag) }
    #expect(Dependencies.userWork(t.root + "/app/.venv") == nil)
    for f in ["CACHEDIR.TAG", "photo.raw"] { t.file("app/.venv/my-data/" + f, tag) }
    #expect(Dependencies.userWork(t.root + "/app/.venv") == .tagged("my-data"))
    // A repository in it is stronger evidence, wherever it comes.
    t.dir("app/.venv/zz/.git")
    #expect(Dependencies.userWork(t.root + "/app/.venv") == .authored("a .git in zz"))
}

@Test func aProjectALoginItemRunsFromIsLeftOut() {
    let t = Tree()
    t.project("code/shop")
    t.project("code/other")
    // An idle agent has no process: its plist still names the project.
    t.launchAgent("com.me.shop.plist", ["Label": "shop", "ProgramArguments": ["/usr/local/bin/node", t.root + "/code/shop/server.js"]])
    let r = t.group().report()
    #expect(r.projects.map(\.name) == ["other"])
    #expect(r.skipped.map(\.reason) == ["the login item com.me.shop.plist runs from shop"])
    // Its working folder, written with ~, counts too.
    t.launchAgent("com.me.shop.plist", ["Label": "shop", "Program": "/usr/bin/true", "WorkingDirectory": "~/code/other"])
    #expect(t.group().report().skipped.map(\.reason) == ["the login item com.me.shop.plist runs from other"])
    // One that cannot be read may run from any project.
    let locked = t.launchAgent("com.root.plist", ["Label": "x"])
    chmod(locked, 0)
    defer { chmod(locked, 0o644); withExtendedLifetime(t) {} }
    #expect(t.group().report().projects.isEmpty)
}
