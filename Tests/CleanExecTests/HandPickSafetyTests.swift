import Foundation
import Testing

@testable import CleanExec
@testable import CleanKit

/// What a free hand pick (Analyze's Space map, `Item.handPicked`) may not take, judged by the remover's guard at plan time
/// and again right before the move. All in a temp fixture tree; git runs only inside it.
@Suite struct HandPickSafetyTests {
    /// Runs git in the fixture with no user or system settings, so a signing or hook setting cannot change the answer.
    static func git(_ dir: String, _ args: String...) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = ["git", "-C", dir, "-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false"] + args
        var env = ProcessInfo.processInfo.environment
        env["GIT_CONFIG_GLOBAL"] = "/dev/null"
        env["GIT_CONFIG_NOSYSTEM"] = "1"
        p.environment = env
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    static var hasGit: Bool { git(NSTemporaryDirectory(), "--version") == 0 }

    func remover(_ f: Fixture, allowed: [String] = []) -> TrashRemover {
        TrashRemover(
            guardian: RemovalGuard(home: f.home, allowed: allowed, openFiles: { _ in OpenFiles(held: []) }, git: .live),
            mover: FolderTrash(folder: f.trash))
    }

    func handPick(_ path: String) -> Item { Item.handPicked(path: path, bytes: 1, name: "x", reason: "picked in Analyze") }

    /// A project with a remote that has every commit: nothing in it exists only on this Mac.
    func project(_ f: Fixture) throws -> String {
        let app = f.home + "/Projects/work/app"
        f.file("Projects/work/app/src/main.swift", "print(1)")
        let remote = f.root + "/remote.git"
        try #require(Self.git(f.root, "init", "-q", "--bare", remote) == 0)
        try #require(Self.git(app, "init", "-q") == 0)
        try #require(Self.git(app, "add", "-A") == 0 && Self.git(app, "commit", "-q", "-m", "init") == 0)
        try #require(Self.git(app, "remote", "add", "origin", remote) == 0)
        try #require(Self.git(app, "push", "-q", "origin", "HEAD:refs/heads/main") == 0)
        try #require(Self.git(app, "fetch", "-q", "origin") == 0)
        return app
    }

    @Test func aProjectWithUnsavedChangesStaysAndASavedOneMayGo() throws {
        guard Self.hasGit else { return }
        let f = Fixture()
        let app = try project(f)
        let r = remover(f)
        // Every commit is on the remote, nothing changed: the user's pick may go.
        #expect(r.plan([handPick(app)], maxTier: .idle, picked: [app]).items.map(\.path) == [app])
        // An edit not committed: it stays, as a folder holding it does, and a folder inside the project with it.
        f.file("Projects/work/app/src/main.swift", "print(2)")
        for path in [app, f.home + "/Projects/work", app + "/src"] {
            let plan = r.plan([handPick(path)], maxTier: .idle, picked: [path])
            let why = f.reason(plan, path)
            #expect(plan.items.isEmpty && why?.hasPrefix("a project with unsaved changes") == true, "\(path) \(plan.refused)")
        }
        // Committed but never sent anywhere: still only on this Mac.
        #expect(Self.git(app, "commit", "-q", "-am", "two") == 0)
        let unsent = r.plan([handPick(app)], maxTier: .idle, picked: [app])
        #expect(unsent.items.isEmpty && f.reason(unsent, app)?.hasPrefix("a project with unsaved changes") == true)
        // The same folder found by a rule is the rule's to judge (it checks git itself): this check is for hand picks.
        #expect(r.plan([f.item("Projects/work/app", .junk)], maxTier: .junk, picked: []).items.count == 1)
    }

    @Test func aChangeMadeAfterThePlanStopsTheMove() throws {
        guard Self.hasGit else { return }
        let f = Fixture()
        let app = try project(f)
        let r = remover(f)
        let plan = r.plan([handPick(app)], maxTier: .idle, picked: [app])
        #expect(plan.items.count == 1)
        f.file("Projects/work/app/new.swift", "new")
        let record = try r.executeNow(plan)
        #expect(record.moved.isEmpty && f.fm.fileExists(atPath: app + "/src/main.swift"))
    }

    @Test func aProjectGitCannotCheckStays() throws {
        guard Self.hasGit else { return }
        let f = Fixture()
        let app = try project(f)
        // Git cannot run (an isolated run): the pick that holds a project stays.
        let r = TrashRemover(
            guardian: RemovalGuard(home: f.home, allowed: [], openFiles: { _ in OpenFiles(held: []) }, git: .none),
            mover: FolderTrash(folder: f.trash))
        let plan = r.plan([handPick(app)], maxTier: .idle, picked: [app])
        #expect(plan.items.isEmpty && f.reason(plan, app)?.hasPrefix("could not check it") == true)
        // A folder with no project inside needs no git.
        f.file("Library/Caches/plain/a")
        let plain = f.home + "/Library/Caches/plain"
        #expect(r.plan([handPick(plain)], maxTier: .idle, picked: [plain]).items.count == 1)
    }

    @Test func aWholeAppDataFolderIsNotAHandPickButUninstallMayTakeIt() throws {
        let f = Fixture()
        let apps = f.root + "/Applications"
        f.file("Applications/Foo.app/Contents/Info.plist", "x", outside: true)
        let r = remover(f, allowed: [apps])
        for rel in ["Library/Containers/com.acme.foo", "Library/Group Containers/ABC.com.acme.foo", "Library/Application Support/Foo"] {
            let path = f.home + "/" + rel
            f.file(rel + "/content")
            let plan = r.plan([handPick(path)], maxTier: .idle, picked: [path])
            #expect(plan.items.isEmpty && f.reason(plan, path)?.hasPrefix("all of an app’s saved data") == true, "\(rel)")
        }
        // Inside one, a cache folder is still the user's to pick.
        f.file("Library/Containers/com.acme.foo/Data/Library/Caches/c")
        let cache = f.home + "/Library/Containers/com.acme.foo/Data/Library/Caches"
        #expect(r.plan([handPick(cache)], maxTier: .idle, picked: [cache]).items.count == 1)
        // Uninstall plans the same folder for its app, and it goes.
        let support = f.home + "/Library/Application Support/Foo"
        let plan = r.plan(
            uninstall: UninstallPlan(
                app: InstalledApp(bundleID: "com.acme.foo", name: "Foo", path: apps + "/Foo.app", version: nil, bytes: 1, cask: nil),
                leftovers: [Leftover(path: support, bytes: 1, confidence: .certain, reason: "the app's folder", preselected: true)],
                notes: []),
            picked: [support])
        #expect(Set(plan.items.map(\.path)) == [apps + "/Foo.app", support], "\(plan.refused)")
    }

    @Test func anAppIsNotAHandPick() throws {
        let f = Fixture()
        let apps = f.root + "/Applications"
        try f.fm.createDirectory(atPath: apps + "/Foo.app/Contents", withIntermediateDirectories: true)
        try f.fm.createDirectory(atPath: apps + "/Suite/Bar.app/Contents", withIntermediateDirectories: true)
        f.file("Downloads/Old.app/Contents/x")
        let r = remover(f, allowed: [apps])
        for path in [apps + "/Foo.app", apps + "/Foo.app/Contents", f.home + "/Downloads/Old.app"] {
            let plan = r.plan([handPick(path)], maxTier: .idle, picked: [path])
            #expect(plan.items.isEmpty && f.reason(plan, path) == RemovalGuard.isAnApp, "\(path)")
        }
        let suite = r.plan([handPick(apps + "/Suite")], maxTier: .idle, picked: [apps + "/Suite"])
        #expect(suite.items.isEmpty && f.reason(suite, apps + "/Suite")?.hasPrefix("holds an app") == true)
    }

    @Test func aProjectDeepInsideOrAroundThePickStays() throws {
        guard Self.hasGit else { return }
        let f = Fixture()
        let app = try project(f)
        let r = remover(f)
        // Six levels below the pick: the look has no depth limit, only its budget and clock.
        let deep = f.home + "/Projects/work/a/b/c/d/e"
        try f.fm.createDirectory(atPath: deep, withIntermediateDirectories: true)
        try f.fm.moveItem(atPath: app, toPath: deep + "/app")
        f.file("Projects/work/a/b/c/d/e/app/src/main.swift", "changed")
        let top = f.home + "/Projects/work/a"
        let plan = r.plan([handPick(top)], maxTier: .idle, picked: [top])
        #expect(plan.items.isEmpty && f.reason(plan, top)?.hasPrefix("a project with unsaved changes") == true, "\(plan.refused)")
        // A folder inside the project, spelled in another case: the project around it is still found.
        let variant = deep + "/app/SRC"
        let inside = r.plan([handPick(variant)], maxTier: .idle, picked: [variant])
        #expect(inside.items.isEmpty && f.reason(inside, variant)?.hasPrefix("a project with unsaved changes") == true, "\(inside.refused)")
        // The same folder reached through a link: the project around it is found where the disk has it.
        try f.fm.createSymbolicLink(atPath: f.home + "/Link", withDestinationPath: top)
        let linked = f.home + "/Link/b/c/d/e/app/src"
        #expect(UnsavedWork.check(linked, home: f.home, runner: .live) == .unsaved(project: Paths.resolved(deep + "/app")))
    }

    @Test func aStashIsUnsavedWork() throws {
        guard Self.hasGit else { return }
        let f = Fixture()
        let app = try project(f)
        f.file("Projects/work/app/src/main.swift", "stashed")
        #expect(Self.git(app, "stash", "-q") == 0)
        let plan = remover(f).plan([handPick(app)], maxTier: .idle, picked: [app])
        #expect(plan.items.isEmpty && f.reason(plan, app)?.hasPrefix("a project with unsaved changes") == true, "\(plan.refused)")
    }

    /// A rebase that set edits aside and stopped halfway: git calls the project clean, and no stash names the edits.
    @Test func editsARebaseSetAsideAreUnsavedWork() throws {
        guard Self.hasGit else { return }
        let f = Fixture()
        let app = try project(f)
        f.file("Projects/work/app/two.swift", "two")
        #expect(Self.git(app, "add", "-A") == 0 && Self.git(app, "commit", "-q", "-m", "two") == 0)
        #expect(Self.git(app, "push", "-q", "origin", "HEAD:refs/heads/main") == 0 && Self.git(app, "fetch", "-q", "origin") == 0)
        #expect(judged(f, app).0 == .none)
        let main = app + "/src/main.swift"
        f.file("Projects/work/app/src/main.swift", "set aside")
        #expect(Self.git(app, "rebase", "--autostash", "--exec", "false", "HEAD~1") != 0)
        #expect(try String(contentsOfFile: main, encoding: .utf8) == "print(1)", "the edit is out of the way")
        #expect(judged(f, app).1?.hasPrefix("a project with unsaved changes") == true)
        #expect(Self.git(app, "rebase", "--abort") == 0)
        #expect(try String(contentsOfFile: main, encoding: .utf8) == "set aside")
    }

    /// The verdict on the project, and what the remover says of it.
    func judged(_ f: Fixture, _ app: String) -> (UnsavedWork.Verdict, String?) {
        let plan = remover(f).plan([handPick(app)], maxTier: .idle, picked: [app])
        return (UnsavedWork.check(app, home: f.home, runner: .live), plan.items.isEmpty ? f.reason(plan, app) : nil)
    }

    @Test func aCommitOnNoBranchIsUnsavedWork() throws {
        guard Self.hasGit else { return }
        let f = Fixture()
        let app = try project(f)
        #expect(Self.git(app, "checkout", "-q", "--detach") == 0)
        #expect(judged(f, app).0 == .none, "on no branch, but the remote has the commit")
        f.file("Projects/work/app/late.swift", "late")
        #expect(Self.git(app, "add", "-A") == 0 && Self.git(app, "commit", "-q", "-m", "late") == 0)
        #expect(judged(f, app).1?.hasPrefix("a project with unsaved changes") == true)
        // Only a tag holds it now.
        #expect(Self.git(app, "tag", "keep") == 0 && Self.git(app, "checkout", "-q", "-") == 0)
        #expect(judged(f, app).1?.hasPrefix("a project with unsaved changes") == true)
        try f.fm.removeItem(atPath: app + "/.git/logs")
        #expect(judged(f, app).0 == .unknown("git could not say"), "no log to say where the tag came from")
    }

    @Test func aTagThatCameWithACloneIsNotUnsavedWork() throws {
        guard Self.hasGit else { return }
        let f = Fixture()
        let app = try project(f)
        // An old release on the remote: a tag whose commit is on no branch there.
        f.file("Projects/work/app/old.swift", "old")
        #expect(Self.git(app, "checkout", "-q", "--detach") == 0 && Self.git(app, "add", "-A") == 0)
        #expect(Self.git(app, "commit", "-q", "-m", "release") == 0 && Self.git(app, "tag", "v1") == 0)
        #expect(Self.git(app, "push", "-q", "origin", "v1") == 0)
        let clone = f.home + "/Projects/clone"
        #expect(Self.git(f.root, "clone", "-q", "-b", "main", f.root + "/remote.git", clone) == 0)
        #expect(judged(f, clone).0 == .none)
        #expect(Self.git(clone, "checkout", "-q", "v1") == 0)
        #expect(judged(f, clone).0 == .none, "looking at the release makes nothing new")
        // Nor does a worktree made from it, whose log starts with a line that says nothing.
        let release = f.home + "/Projects/release"
        #expect(Self.git(clone, "worktree", "add", "-q", "--detach", release, "v1") == 0)
        #expect(judged(f, release).0 == .none)
        // A log line with no commits in it is passed over.
        f.file("Projects/clone/.git/logs/HEAD", "\t\n")
        #expect(judged(f, release).0 == .none)
    }

    @Test func aFileGitWasToldNotToLookAtKeepsTheProject() throws {
        guard Self.hasGit else { return }
        let f = Fixture()
        let app = try project(f)
        for (mark, unmark) in [("--assume-unchanged", "--no-assume-unchanged"), ("--skip-worktree", "--no-skip-worktree")] {
            #expect(Self.git(app, "update-index", mark, "src/main.swift") == 0)
            f.file("Projects/work/app/src/main.swift", "an edit git does not report")
            for path in [app, app + "/src"] {
                #expect(judged(f, path).1?.contains("git was told not to look at some files in app") == true, "\(mark) \(path)")
            }
            f.file("Projects/work/app/src/main.swift", "print(1)")
            #expect(Self.git(app, "update-index", unmark, "src/main.swift") == 0)
        }
        // A sparse checkout: the marked file is not on disk, so no edit can hide in it.
        #expect(Self.git(app, "update-index", "--skip-worktree", "src/main.swift") == 0)
        try f.fm.removeItem(atPath: app + "/src/main.swift")
        #expect(judged(f, app).0 == .none)
    }

    @Test func aProjectAnotherCheckoutNeedsStays() throws {
        guard Self.hasGit else { return }
        let f = Fixture()
        let app = try project(f)
        let other = f.home + "/Projects/other"
        #expect(Self.git(app, "worktree", "add", "-q", "--detach", other) == 0)
        #expect(judged(f, app).1?.contains("the checkout other outside it needs its git history") == true)
        #expect(judged(f, other).0 == .none, "the checkout itself may go")
        #expect(judged(f, f.home + "/Projects").0 == .none, "both go together")
        // Its folder is gone: only a lock (a drive that is not connected) still speaks for it.
        #expect(Self.git(app, "worktree", "lock", other) == 0)
        try f.fm.removeItem(atPath: other)
        #expect(judged(f, app).1 != nil)
        #expect(Self.git(app, "worktree", "unlock", "other") == 0)
        #expect(judged(f, app).0 == .none)
    }

    @Test func aProjectWithItsOwnFilterStaysAndTheFilterNeverRuns() throws {
        guard Self.hasGit else { return }
        let f = Fixture()
        let app = try project(f)
        let ran = f.root + "/ran"
        #expect(Self.git(app, "config", "filter.x.clean", "touch '\(ran)'; cat") == 0)
        f.file("Projects/work/app/.git/info/attributes", "* filter=x")
        f.file("Projects/work/app/src/main.swift", "print(3)")
        #expect(judged(f, app).1?.hasPrefix("could not check it") == true)
        #expect(!f.fm.fileExists(atPath: ran))
    }

    @Test func aLookThatCannotFinishKeepsTheFolder() throws {
        let f = Fixture()
        let top = f.home + "/Library/Caches/tree"
        for d in ["a/x", "b/y", "c/z"] { f.file("Library/Caches/tree/" + d + "/f") }
        func unknown(_ v: UnsavedWork.Verdict) -> Bool { if case .unknown = v { true } else { false } }
        #expect(UnsavedWork.check(top, home: f.home, runner: .none) == .none)
        #expect(unknown(UnsavedWork.check(top, home: f.home, runner: .none, budget: 2)))
        // Two projects, one allowed: never checked, never taken.
        try f.fm.createDirectory(atPath: top + "/a/.git", withIntermediateDirectories: true)
        try f.fm.createDirectory(atPath: top + "/b/.git", withIntermediateDirectories: true)
        #expect(unknown(UnsavedWork.check(top, home: f.home, runner: .none, maxProjects: 1)))
        // A clock that has run past the deadline by the first folder.
        var t = Date()
        let late = UnsavedWork.check(top, home: f.home, runner: .none, seconds: 5) {
            defer { t += 10 }
            return t
        }
        #expect(late == .unknown("checking took too long"))
    }

    @Test func otherSpellingsAndLinksAreJudgedTheSame() throws {
        let f = Fixture()
        f.file("Downloads/Foo.APP/Contents/x")
        f.file("Library/Containers/com.acme.foo/Data/Library/Caches/c")
        f.file("Library/Containers/com.acme.foo/Data/Documents/d")
        f.file("Library/Containers/com.acme.foo/Data/Library/Application Support/s")
        f.file("Projects/work/app/.git/HEAD", "ref")
        try f.fm.createSymbolicLink(atPath: f.home + "/Box", withDestinationPath: f.home + "/Library/Containers")
        let r = remover(f)
        let container = "Library/Containers/com.acme.foo"
        let refused: [(String, String)] = [
            ("Downloads/Foo.APP", RemovalGuard.isAnApp),
            ("library/containers/COM.acme.foo", "all of an app’s saved data"),
            ("Box/com.acme.foo", "all of an app’s saved data"),
            (container + "/Data", "all of an app’s saved data"),
            (container + "/DATA/Documents", "all of an app’s saved data"),
            (container + "/Data/Library", "all of an app’s saved data"),
            (container + "/Data/library/Application Support", "all of an app’s saved data"),
            ("Projects/work/app/.git", "a project’s history"),
        ]
        for (rel, why) in refused {
            let path = f.home + "/" + rel
            let plan = r.plan([handPick(path)], maxTier: .idle, picked: [path])
            #expect(plan.items.isEmpty && f.reason(plan, path)?.hasPrefix(why) == true, "\(rel): \(plan.refused)")
        }
        // The caches inside a container stay the user's to pick.
        let caches = f.home + "/" + container + "/Data/Library/Caches"
        #expect(r.plan([handPick(caches)], maxTier: .idle, picked: [caches]).items.count == 1)
    }

    @Test func notesRemindersVoiceMemosAndStickiesAreNeverRemoved() {
        let f = Fixture()
        let r = remover(f)
        for rel in [
            "Library/Group Containers/group.com.apple.notes", "Library/Containers/com.apple.Notes/Data/Library/Notes",
            "Library/Group Containers/group.com.apple.reminders", "Library/Group Containers/group.com.apple.VoiceMemos.shared",
            "Library/Containers/com.apple.Stickies",
        ] {
            f.file(rel + "/store")
            let path = f.home + "/" + rel
            // Not by hand, not by Uninstall's kind of pick, not by a rule.
            for item in [handPick(path), Item.picked(path: path, bytes: 1, name: "x", reason: "y"), f.item(rel, .junk)] {
                let plan = r.plan([item], maxTier: .idle, picked: [path])
                #expect(plan.items.isEmpty && f.reason(plan, path)?.contains("never cleaned") == true, "\(rel)")
            }
        }
    }
}

/// Emptying the Trash after a clean keeps it whole while it holds anything else LightMac moved in the last 7 days.
@Test func theTrashIsKeptAfterACleanWhileItHoldsRecentMoves() throws {
    let f = Fixture()
    let r = f.remover()
    f.file("Library/Caches/earlier/a")
    f.file("Library/Caches/now/a")
    let earlier = try r.executeNow(r.plan([f.item("Library/Caches/earlier")], maxTier: .junk, picked: []))
    let clean = try r.executeNow(r.plan([f.item("Library/Caches/now")], maxTier: .junk, picked: []))
    #expect(r.recentInTrash() == 2 && r.recentInTrash(except: clean.id) == 1)
    let emptier = CountingEmptier()
    let why = try r.emptyTrash(TrashPolicy(emptyWhenCleaning: true, afterClean: clean.id), confirmed: true, with: emptier)
    #expect(why?.contains("Undo still works") == true && emptier.calls == 0)
    // Put back: nothing recent but the clean itself, which was confirmed as "Clean and Empty Trash".
    _ = try r.undoNow(earlier.id)
    #expect(try r.emptyTrash(TrashPolicy(emptyWhenCleaning: true, afterClean: clean.id), confirmed: true, with: emptier) == nil)
    #expect(emptier.calls == 1)
    // After 7 days a move is no longer recent.
    #expect(r.recentInTrash(now: Date().addingTimeInterval(8 * 86_400)) == 0)
}
