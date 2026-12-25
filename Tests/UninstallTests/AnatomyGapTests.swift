import CleanKit
import Foundation
import Testing

@testable import Uninstall

// Leftovers App Anatomy finds and we did not: per-host preferences, an app's folder inside its maker's
// folder, what a background job runs from outside the app, privileged helpers by signature, and more of
// Apple's private folders. Every test is a fixture tree under a temp folder.

// MARK: - ByHost preferences

@Test func byHostPreferencesAreTheAppsForSure() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.app("/Applications/Bar.app", id: "org.bar.app")
    let uuid = try f.file("~/Library/Preferences/ByHost/com.acme.foo.0A1B2C3D-4E5F-6071-8293-A4B5C6D7E8F9.plist")
    let hex = try f.file("~/Library/Preferences/ByHost/com.acme.foo.001122aabbcc.plist")
    let bar = try f.file("~/Library/Preferences/ByHost/org.bar.app.0A1B2C3D-4E5F-6071-8293-A4B5C6D7E8F9.plist")
    let apple = try f.file("~/Library/Preferences/ByHost/com.apple.foo.0A1B2C3D-4E5F-6071-8293-A4B5C6D7E8F9.plist")

    let plan = await f.plan(app)
    for path in [uuid, hex] {
        let item = try #require(plan.item(path), "\(path)")
        #expect(item.confidence == .certain)
        #expect(item.preselected)
    }
    #expect(plan.item(bar) == nil)
    #expect(plan.item(apple) == nil)
    #expect(plan.item(f.path("~/Library/Preferences/ByHost")) == nil)
}

@Test func onlyAHostSuffixIsCutFromAByHostName() {
    #expect(Candidate.key("com.acme.foo.0A1B2C3D-4E5F-6071-8293-A4B5C6D7E8F9.plist", kind: .byHost) == "com.acme.foo")
    #expect(Candidate.key("com.acme.foo.001122AABBCC.plist", kind: .byHost) == "com.acme.foo")
    // Not a host: the name stays whole and is matched as it is.
    #expect(Candidate.key("com.acme.foo.helper.plist", kind: .byHost) == "com.acme.foo.helper")
}

// MARK: - The maker's folder

@Test func theAppsFolderInsideItsMakersFolderIsOfferedButNeverTheMakersFolder() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Google Chrome.app", id: "com.google.Chrome", name: "Google Chrome")
    let support = try f.dir("~/Library/Application Support/Google/Chrome")
    try f.file("~/Library/Application Support/Google/Chrome/Default/History")
    let cache = try f.dir("~/Library/Caches/Google/Chrome")
    try f.file("~/Library/Caches/Google/Chrome/x")
    let drive = try f.dir("~/Library/Application Support/Google/DriveFS")
    try f.file("~/Library/Application Support/Google/DriveFS/x")

    let plan = await f.plan(app)
    for path in [support, cache] {
        let item = try #require(plan.item(path), "\(path)")
        #expect(item.confidence == .likely)
        // Likely: offered, but only a certain match starts ticked.
        #expect(!item.preselected)
    }
    // The maker's folder holds every Google app's data: opened, never offered.
    #expect(plan.item(f.path("~/Library/Application Support/Google")) == nil)
    #expect(plan.item(f.path("~/Library/Caches/Google")) == nil)
    #expect(plan.item(drive) == nil)
}

@Test func aFolderAnotherAppOfTheSameMakerCouldOwnIsHeldBack() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Google Chrome.app", id: "com.google.Chrome", name: "Google Chrome")
    try f.app("/Applications/Chrome Remote.app", id: "com.google.chrome-remote", name: "Chrome")
    let support = try f.dir("~/Library/Application Support/Google/Chrome")
    try f.file("~/Library/Application Support/Google/Chrome/x")

    let plan = await f.plan(app)
    let item = try #require(plan.item(support))
    #expect(!item.preselected)
    #expect(item.reason.contains("also matches Chrome"))
}

@Test func aFolderNamedForPartOfAnotherSameMakerAppIsHeldBack() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Adobe Acrobat.app", id: "com.adobe.Acrobat.Pro", name: "Adobe Acrobat")
    try f.app("/Applications/Adobe AcrobatReader.app", id: "com.adobe.Reader", name: "Adobe AcrobatReader")
    let shared = try f.dir("~/Library/Application Support/Adobe/Acrobat")
    try f.file("~/Library/Application Support/Adobe/Acrobat/x")

    let plan = await f.plan(app)
    let item = try #require(plan.item(shared))
    #expect(!item.preselected)
    #expect(item.reason.contains("Adobe AcrobatReader"))
}

@Test func aMakerWordThatIsMacOSsOrPlainOpensNothing() async throws {
    let f = try Fixture()
    let knowledge = try f.app("/Applications/Notebook.app", id: "com.knowledge.notebook", name: "Notebook")
    let user = try f.app("/Applications/Diary.app", id: "com.user.diary", name: "Diary")
    let audio = try f.app("/Applications/Mixer.app", id: "com.audio.mixer", name: "Mixer")
    try f.file("~/Library/Application Support/Knowledge/Notebook/x")
    try f.file("~/Library/Application Support/User/Diary/x")
    try f.file("~/Library/Caches/Audio/Mixer/x")

    #expect(await f.plan(knowledge).leftovers.isEmpty)
    #expect(await f.plan(user).leftovers.isEmpty)
    #expect(await f.plan(audio).leftovers.isEmpty)
    // A real maker that is also a plain word keeps its folder.
    let docs = try f.app("/Applications/Docs.app", id: "com.google.docs", name: "Docs")
    let record = try #require(Apps.read(docs, f.env))
    #expect(Profile(record).vendorFolders == ["google"])
}

@Test func aMakersFolderNamedLikeTheAppIsTheAppsOwn() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Spotify.app", id: "com.spotify.client", name: "Spotify")
    let own = try f.dir("~/Library/Application Support/Spotify")
    try f.file("~/Library/Application Support/Spotify/prefs")

    let plan = await f.plan(app)
    #expect(plan.item(own)?.confidence == .likely)
}

// MARK: - What a background job runs

@Test func aProgramAJobRunsOutsideTheAppsFoldersIsNeverARow() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let agentBin = try f.file("~/Library/Application Support/FooAgent/agent")
    try f.plist(
        "~/Library/LaunchAgents/com.acme.foo.agent.plist",
        ["Label": "com.acme.foo.agent", "ProgramArguments": [agentBin, "--run"], "AssociatedBundleIdentifiers": ["com.acme.foo"]])
    // A privileged helper's job is the app's because it serves only the app.
    let helper = try f.file("/Library/PrivilegedHelperTools/com.acme.helperd")
    try f.plist(
        "/Library/LaunchDaemons/com.acme.helperd.plist",
        [
            "Label": "com.acme.helperd", "Program": helper,
            "SMAuthorizedClients": ["identifier \"com.acme.foo\" and anchor apple generic and certificate leaf[subject.OU] = ABCDE12345"],
        ])

    let plan = await f.plan(app)
    // A job names a path, not an owner: a program in no folder found to be the app's is left alone.
    #expect(plan.item(agentBin) == nil)
    #expect(plan.item(f.path("~/Library/LaunchAgents/com.acme.foo.agent.plist"))?.confidence == .certain)
    #expect(plan.item(f.path("/Library/LaunchDaemons/com.acme.helperd.plist"))?.confidence == .certain)
    // The job does not claim the helper; its maker's name does, and under /Library it is never ticked.
    let tool = try #require(plan.item(helper))
    #expect(!tool.preselected)
    #expect(tool.reason.contains(LeftoverUninstaller.needsAdmin))
    #expect(!tool.reason.contains("background job"))
    #expect(UninstallWords.kind(of: helper) == "Helper tool")
}

@Test func sharedAndSystemProgramsAJobRunsAreNeverLeftovers() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.app("/Applications/Bar.app", id: "org.bar.app")
    let system = try f.file("/usr/bin/caffeinate")
    let brew = try f.file("/opt/homebrew/bin/node")
    let shared = try f.file("~/Library/Application Support/SharedTool/tool")
    try f.plist(
        "~/Library/LaunchAgents/com.acme.foo.a.plist",
        ["Label": "com.acme.foo.a", "ProgramArguments": [system], "AssociatedBundleIdentifiers": ["com.acme.foo"]])
    try f.plist(
        "~/Library/LaunchAgents/com.acme.foo.b.plist",
        ["Label": "com.acme.foo.b", "Program": brew, "AssociatedBundleIdentifiers": ["com.acme.foo"]])
    try f.plist(
        "~/Library/LaunchAgents/com.acme.foo.c.plist",
        ["Label": "com.acme.foo.c", "Program": shared, "AssociatedBundleIdentifiers": ["com.acme.foo"]])
    // Another app's job runs the same tool.
    try f.plist(
        "~/Library/LaunchAgents/org.bar.app.c.plist",
        ["Label": "org.bar.app.c", "Program": shared, "AssociatedBundleIdentifiers": ["org.bar.app"]])

    let plan = await f.plan(app)
    #expect(plan.item(f.path("~/Library/LaunchAgents/com.acme.foo.a.plist")) != nil)
    #expect(plan.item(system) == nil)
    #expect(plan.item(brew) == nil)
    #expect(plan.item(shared) == nil)
}

@Test func aProgramInsideTheAppsOwnFolderGoesWithIt() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let own = try f.dir("~/Library/Application Support/com.acme.foo")
    let bin = try f.file("~/Library/Application Support/com.acme.foo/agent")
    try f.plist(
        "~/Library/LaunchAgents/com.acme.foo.agent.plist",
        ["Label": "com.acme.foo.agent", "Program": bin, "AssociatedBundleIdentifiers": ["com.acme.foo"]])

    let plan = await f.plan(app)
    #expect(plan.item(own)?.preselected == true)
    // Inside a folder that is the app's: it goes with that folder, not as a row of its own.
    #expect(plan.item(bin) == nil)
}

@Test func aProgramInAnotherAppsContainerOrAProjectFolderIsNeverTicked() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.app("/Applications/Bar.app", id: "org.bar.app")
    let contained = try f.file("~/Library/Containers/org.bar.app/Data/agent")
    let grouped = try f.file("~/Library/Group Containers/group.org.bar/agent")
    let updater = try f.file("~/Library/Application Support/Acme/Updater/updater")
    let project = try f.file("~/Projects/foo/run.sh")
    // iCloud Drive is the user's own files: never a row.
    let synced = try f.file("~/Library/Mobile Documents/com~apple~CloudDocs/agent")
    for (i, program) in [contained, grouped, updater, project, synced].enumerated() {
        try f.plist(
            "~/Library/LaunchAgents/com.acme.foo.job\(i).plist",
            ["Label": "com.acme.foo.job\(i)", "Program": program, "AssociatedBundleIdentifiers": ["com.acme.foo"]])
    }

    let plan = await f.plan(app)
    // Another app's container, or user data: left out, so it cannot be ticked by hand either.
    for program in [contained, grouped, synced] {
        #expect(plan.item(program) == nil, "\(program)")
    }
    // Unclaimed, or in a project folder: left out too.
    for program in [updater, project] {
        #expect(plan.item(program) == nil, "\(program)")
    }
    #expect(plan.item(f.path("~/Library/Containers/org.bar.app")) == nil)
    #expect(plan.item(f.path("~/Library/Group Containers/group.org.bar")) == nil)
}

@Test func aJobTwoInstalledAppsNameIsNeitherOnesToTick() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.app("/Applications/Bar.app", id: "org.bar.app")
    let own = try f.dir("~/Library/Application Support/com.acme.foo")
    let bin = try f.file("~/Library/Application Support/com.acme.foo/agent")
    let plist = f.path("~/Library/LaunchAgents/com.acme.shared.agent.plist")
    try f.plist(
        "~/Library/LaunchAgents/com.acme.shared.agent.plist",
        ["Label": "com.acme.shared.agent", "Program": bin, "AssociatedBundleIdentifiers": ["com.acme.foo", "org.bar.app"]])
    // In the home folder, so no admin-password hold: only the other app's claim keeps these unticked.
    let daemon = try f.file("~/Library/Application Support/SharedD/sharedd")
    let daemonPlist = f.path("~/Library/LaunchAgents/com.acme.sharedd.plist")
    try f.plist(
        "~/Library/LaunchAgents/com.acme.sharedd.plist",
        [
            "Label": "com.acme.sharedd", "Program": daemon,
            "SMAuthorizedClients": ["identifier \"com.acme.foo\" or identifier \"org.bar.app\""],
        ])

    let plan = await f.plan(app)
    let job = try #require(plan.item(plist))
    #expect(!job.preselected)
    #expect(job.reason.contains("Bar"))
    let shared = try #require(plan.item(daemonPlist))
    #expect(!shared.preselected)
    #expect(shared.reason.contains("Bar"))
    #expect(plan.item(daemon) == nil, "in no folder found to be the app's")
    // The job's program sits in the app's own folder: it goes with that folder, which is not ticked either.
    #expect(plan.item(bin) == nil)
    let folder = try #require(plan.item(own))
    #expect(!folder.preselected)
    #expect(folder.reason.contains("Bar"))
}

@Test func aSharedJobHoldsTheFolderWhicheverJobComesFirst() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.app("/Applications/Bar.app", id: "org.bar.app")
    let own = try f.dir("~/Library/Application Support/com.acme.foo")
    let bin = try f.file("~/Library/Application Support/com.acme.foo/agent")
    // Job a (Foo's alone) sorts before job b (Foo's and Bar's); both run the same program.
    try f.plist(
        "~/Library/LaunchAgents/com.acme.foo.a.plist",
        ["Label": "com.acme.foo.a", "Program": bin, "AssociatedBundleIdentifiers": ["com.acme.foo"]])
    try f.plist(
        "~/Library/LaunchAgents/com.acme.foo.b.plist",
        ["Label": "com.acme.foo.b", "Program": bin, "AssociatedBundleIdentifiers": ["com.acme.foo", "org.bar.app"]])

    let plan = await f.plan(app)
    #expect(plan.item(bin) == nil)
    let folder = try #require(plan.item(own))
    #expect(!folder.preselected)
    #expect(folder.reason.contains("Bar"))
}

@Test func anotherAppsJobRunningAProgramInTheAppsFolderHoldsThatFolder() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.app("/Applications/Bar.app", id: "org.bar.app")
    let own = try f.dir("~/Library/Application Support/com.acme.foo")
    let bin = try f.file("~/Library/Application Support/com.acme.foo/helper")
    // Bar's job alone, and written with a doubled slash and other case.
    let written = bin.replacingOccurrences(of: "/Application Support/", with: "//application support/")
    try f.plist(
        "~/Library/LaunchAgents/org.bar.app.helper.plist",
        ["Label": "org.bar.app.helper", "Program": written, "AssociatedBundleIdentifiers": ["org.bar.app"]])

    let plan = await f.plan(app)
    let folder = try #require(plan.item(own))
    #expect(!folder.preselected)
    #expect(folder.reason.contains("Bar"))
}

@Test func aProgramUnderAFolderMacOSOrAnotherAppOwnsIsLeftOut() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.app("/Applications/Bar.app", id: "org.bar.app")
    let theirs = try f.file("~/Library/Application Support/org.bar.app/agent")
    let apple = try f.file("~/Library/Application Support/CloudKit/agent")
    for (i, program) in [theirs, apple].enumerated() {
        try f.plist(
            "~/Library/LaunchAgents/com.acme.foo.job\(i).plist",
            ["Label": "com.acme.foo.job\(i)", "Program": program, "AssociatedBundleIdentifiers": ["com.acme.foo"]])
    }

    let plan = await f.plan(app)
    #expect(plan.item(theirs) == nil)
    #expect(plan.item(apple) == nil)
}

@Test func requirementIdentifiersAreReadWholeAndOnlyAsTheKeyword() {
    #expect(Job.identifiers(in: "identifier \"com.acme.foo\" and anchor apple generic") == ["com.acme.foo"])
    #expect(
        Job.identifiers(in: "anchor apple generic and (identifier com.acme.foo or identifier \"com.acme.bar\")") == [
            "com.acme.foo", "com.acme.bar",
        ])
    #expect(Job.identifiers(in: "certificate leaf[subject.identifier] = x").isEmpty)
}

// MARK: - Privileged helpers by signature

@Test func aPrivilegedHelperIsClaimedByItsSigningIdentifierNeverByTeam() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo", team: "ABCDE12345")
    try f.app("/Applications/Foo Pro.app", id: "com.acme.foo.pro", team: "ABCDE12345")
    let exact = try f.file("/Library/PrivilegedHelperTools/fooexact")
    let under = try f.file("/Library/PrivilegedHelperTools/foohelperd")
    let team = try f.file("/Library/PrivilegedHelperTools/acmeupdated")
    let pro = try f.file("/Library/PrivilegedHelperTools/prohelperd")
    f.codeIDs = [
        exact: "com.acme.foo", under: "com.acme.foo.helper",
        // Same maker and team, another app's identifier: not Foo's.
        team: "com.acme.updater",
        // Under Foo's identifier, but Foo Pro's is longer: Foo Pro's.
        pro: "com.acme.foo.pro.helper",
    ]

    let plan = await f.plan(app)
    let e = try #require(plan.item(exact))
    #expect(e.confidence == .certain)
    #expect(!e.preselected)
    #expect(e.reason.contains(LeftoverUninstaller.needsAdmin))
    #expect(plan.item(under)?.confidence == .likely)
    #expect(plan.item(under)?.preselected == false)
    #expect(plan.item(team) == nil)
    #expect(plan.item(pro) == nil)
}

// MARK: - Apple's private folders

@Test func appleOwnPrivateFoldersAreNeverClaimed() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Biome.app", id: "com.example.biome", name: "Biome")
    let cloud = try f.app("/Applications/CloudKit.app", id: "com.example.cloudkit", name: "CloudKit")
    try f.file("~/Library/Application Support/Biome/x")
    try f.file("~/Library/Caches/CloudKit/x")
    try f.file("~/Library/Application Support/Personalization Portrait/x")

    let plan = await f.plan(app)
    #expect(plan.item(f.path("~/Library/Application Support/Biome")) == nil)
    #expect(plan.item(f.path("~/Library/Application Support/Personalization Portrait")) == nil)
    let cloudPlan = await f.plan(cloud)
    #expect(cloudPlan.item(f.path("~/Library/Caches/CloudKit")) == nil)
    for name in ["Biome", "Suggestions", "Personalization Portrait", "CloudKit", "DifferentialPrivacy", "familycircled"] {
        #expect(Candidate(name).isApple, "\(name)")
    }
}

// MARK: - Orphans

@Test func anOrphanByHostFileIsOnlyAGuess() async throws {
    let f = try Fixture()
    try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let gone = try f.file("~/Library/Preferences/ByHost/com.gone.app.0A1B2C3D-4E5F-6071-8293-A4B5C6D7E8F9.plist")

    let orphan = try #require(await f.uninstaller.orphans().first { $0.path == gone })
    #expect(orphan.confidence == .possible)
    #expect(!orphan.preselected)
}

@Test func aZapListedFolderHoldingAProgramAnotherAppsJobRunsIsNotTicked() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.app("/Applications/Bar.app", id: "org.bar.app")
    try f.json(
        "/opt/homebrew/Caskroom/foo/.metadata/INSTALL_RECEIPT.json",
        [
            "uninstall_artifacts": [
                ["app": ["Foo.app"]],
                ["zap": [["trash": ["~/Library/Application Support/ZapOnly", "~/Library/Application Support/ZapShared"]]]],
            ]
        ])
    let alone = try f.dir("~/Library/Application Support/ZapOnly")
    let aloneBin = try f.file("~/Library/Application Support/ZapOnly/run")
    let shared = try f.dir("~/Library/Application Support/ZapShared")
    let sharedBin = try f.file("~/Library/Application Support/ZapShared/run")
    // Bar's job alone, and a job Foo and Bar both name.
    try f.plist(
        "~/Library/LaunchAgents/org.bar.app.run.plist",
        ["Label": "org.bar.app.run", "Program": aloneBin, "AssociatedBundleIdentifiers": ["org.bar.app"]])
    try f.plist(
        "~/Library/LaunchAgents/com.acme.shared.run.plist",
        ["Label": "com.acme.shared.run", "Program": sharedBin, "AssociatedBundleIdentifiers": ["com.acme.foo", "org.bar.app"]])

    let plan = await f.plan(app)
    for folder in [alone, shared] {
        let row = try #require(plan.item(folder), "\(folder)")
        #expect(!row.preselected, "\(folder)")
        #expect(row.reason.contains("Bar"), "\(folder)")
    }
}
