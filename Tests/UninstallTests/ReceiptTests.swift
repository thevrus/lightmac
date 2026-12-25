// Package receipts inside an app's uninstall list. `pkgutil` never runs here: every test feeds captured text
// through `CapturedPkgutil`, and every file is in the fixture's temp tree.
import CleanKit
import Foundation
import Testing

@testable import Uninstall

/// The lines a package that installs `/Applications/<name>.app` lists for the bundle itself.
private func bundle(_ name: String) -> [String] {
    ["Applications", "Applications/\(name).app", "Applications/\(name).app/Contents", "Applications/\(name).app/Contents/Info.plist"]
}

/// The lines for a file under the fixture home, with every folder on the way, as `pkgutil --files` prints them.
private func homeFile(_ rel: String) -> [String] {
    let parts = ("home/" + rel).split(separator: "/")
    return parts.indices.map { parts[...$0].joined(separator: "/") }
}

extension UninstallPlan {
    fileprivate func stays(_ path: String) -> String? { kept.first { $0.path == path }?.reason }
}

@Test func aPackageThatInstalledTheAppAddsItsFilesOutsideTheBundle() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let widgets = try f.dir("~/Library/Application Support/Widgets")
    try f.file("~/Library/Application Support/Widgets/tool.dat", bytes: 300)
    let tool = try f.file("/usr/local/bin/footool")
    let system = try f.file("/usr/bin/foo")
    let apple = try f.file("/Library/Apple/usr/libexec/foo")
    let framework = try f.file("/Library/Frameworks/Foo.framework/Foo")
    let kext = try f.file("/Library/Extensions/Foo.kext/Contents/Info.plist")
    f.receipt(
        "com.acme.pkg.foo",
        files: bundle("Foo") + homeFile("Library/Application Support/Widgets/tool.dat") + [
            "usr", "usr/local", "usr/local/bin", "usr/local/bin/footool", "usr/bin", "usr/bin/foo", "Library", "Library/Apple",
            "Library/Apple/usr", "Library/Apple/usr/libexec", "Library/Apple/usr/libexec/foo", "Library/Frameworks",
            "Library/Frameworks/Foo.framework", "Library/Frameworks/Foo.framework/Foo", "Library/Extensions",
            "Library/Extensions/Foo.kext", "Library/Extensions/Foo.kext/Contents", "Library/Extensions/Foo.kext/Contents/Info.plist",
            "Applications/._Foo.app", "Library/Gone/never-there",
        ])

    let plan = await f.plan(app)
    // The folder holds only what the package put there: one row, named for the package, never ticked for the user.
    let row = try #require(plan.item(widgets))
    #expect(row.reason.contains("com.acme.pkg.foo"))
    #expect(row.preselected == false)
    #expect(row.bytes > 0)
    // Outside the home folder nothing is a row: each is said to stay, with the reason.
    #expect(plan.stays(tool)?.contains("admin password") == true)
    #expect(plan.stays(system)?.contains("part of macOS") == true)
    #expect(plan.stays(apple)?.contains("part of macOS") == true)
    #expect(plan.stays(f.path("/Library/Frameworks/Foo.framework"))?.contains("shared framework") == true)
    #expect(plan.stays(f.path("/Library/Extensions/Foo.kext"))?.contains("system extension") == true)
    let bundles = [f.path("/Library/Frameworks/Foo.framework"), f.path("/Library/Extensions/Foo.kext")]
    for path in [tool, system, apple, framework, kext] + bundles {
        #expect(plan.item(path) == nil, "\(path) is never offered")
    }
    // No shared folder on the way, nothing that is gone, and nothing of the bundle itself.
    let named = Set(plan.leftovers.map(\.path) + plan.kept.map(\.path))
    for path in [f.home, f.home + "/Library", f.home + "/Library/Application Support", f.path("/Applications"), f.path("/usr/local/bin")] {
        #expect(!named.contains(path), "\(path)")
    }
    #expect(!named.contains { $0.hasPrefix(app) || $0.contains("never-there") || $0.contains("._Foo") })
    #expect(plan.notes.contains { $0.contains("com.acme.pkg.foo") })
}

@Test func aFolderHoldingMoreThanThePackageInstalledIsNeverARow() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let widgets = try f.dir("~/Library/Application Support/Widgets")
    let listed = try f.file("~/Library/Application Support/Widgets/tool.dat")
    let mine = try f.file("~/Library/Application Support/Widgets/my-notes.txt")
    f.receipt("com.acme.foo", files: bundle("Foo") + homeFile("Library/Application Support/Widgets/tool.dat"))

    let plan = await f.plan(app)
    #expect(plan.item(widgets) == nil, "the folder holds a file the package never installed")
    #expect(plan.item(mine) == nil)
    #expect(plan.item(listed)?.preselected == false, "only the file the package lists")
}

@Test func aFileListedByTwoReceiptsIsNeverOffered() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let widgets = try f.dir("~/Library/Application Support/Widgets")
    let shared = try f.file("~/Library/Application Support/Widgets/tool.dat")
    let own = try f.file("~/Library/Application Support/Gadgets/only-mine.dat")
    f.receipt(
        "com.acme.pkg.foo",
        files: bundle("Foo") + homeFile("Library/Application Support/Widgets/tool.dat")
            + homeFile("Library/Application Support/Gadgets/only-mine.dat"))
    // Another maker's package lists the same file, and the shared folders on the way like every package does.
    f.receipt("org.other.pkg", files: homeFile("Library/Application Support/Widgets/tool.dat"))

    let plan = await f.plan(app)
    #expect(plan.item(widgets) == nil && plan.item(shared) == nil)
    #expect(plan.stays(widgets)?.contains("org.other.pkg") == true)
    // What only this app's package lists is still a row.
    #expect(plan.item((own as NSString).deletingLastPathComponent) != nil)
}

@Test func aReceiptThatCannotBeReadKeepsEveryPackageFile() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let widgets = try f.dir("~/Library/Application Support/Widgets")
    try f.file("~/Library/Application Support/Widgets/tool.dat")
    f.receipt("com.acme.pkg.foo", files: bundle("Foo") + homeFile("Library/Application Support/Widgets/tool.dat"))
    // Listed by `--pkgs`, but its file list cannot be read: nobody can say it does not list the same file.
    f.pkgutil["--pkgs", default: ""] += "org.silent.pkg\n"

    let plan = await f.plan(app)
    #expect(plan.item(widgets) == nil)
    #expect(plan.stays(widgets)?.contains("could not") == true)
}

@Test func aReceiptMatchesByBundleIDAndByListingThisBundle() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.app("/Applications/Bar.app", id: "com.acme.bar")
    let fooData = try f.file("~/Library/Application Support/FooData/a.dat")
    let barData = try f.file("~/Library/Application Support/BarData/b.dat")
    let elseData = try f.file("~/Library/Application Support/ElseData/c.dat")
    // The same maker's package for another app: it does not list this bundle.
    f.receipt("com.acme.pkg.bar", files: bundle("Bar") + homeFile("Library/Application Support/BarData/b.dat"))
    // Another maker's package that once put an app at this very path: the bundle ID does not match.
    f.receipt("org.else.thing", files: bundle("Foo") + homeFile("Library/Application Support/ElseData/c.dat"))
    // Named after the app's bundle ID and lists this bundle: this app's.
    f.receipt("com.acme.foo", files: bundle("Foo") + homeFile("Library/Application Support/FooData/a.dat"))

    let plan = await f.plan(app)
    let named = Set(plan.leftovers.map(\.path) + plan.kept.map(\.path))
    #expect(plan.item((fooData as NSString).deletingLastPathComponent)?.reason.contains("com.acme.foo") == true)
    for path in [barData, elseData] {
        #expect(!named.contains(path) && !named.contains((path as NSString).deletingLastPathComponent), "\(path)")
    }
    #expect(!plan.notes.contains { $0.contains("org.else.thing") || $0.contains("com.acme.pkg.bar") })
}

@Test func aPackageThatAlsoInstalledAnAppStillHereOffersNothing() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.app("/Applications/Foo Companion.app", id: "com.acme.companion")
    let shared = try f.dir("~/Library/Application Support/Widgets")
    try f.file("~/Library/Application Support/Widgets/tool.dat")
    f.receipt(
        "com.acme.pkg.suite",
        files: bundle("Foo") + bundle("Foo Companion") + homeFile("Library/Application Support/Widgets/tool.dat"))

    let plan = await f.plan(app)
    #expect(plan.item(shared) == nil)
    #expect(plan.stays(shared)?.contains("Foo Companion") == true)
}

@Test func whatAnotherInstalledAppClaimsOrARunningProgramUsesStays() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.app("/Applications/Paint.app", id: "org.paint.app", name: "Paint")
    // Named after another installed app: that app's, whatever the package lists.
    let paint = try f.dir("~/Library/Application Support/Paint")
    try f.file("~/Library/Application Support/Paint/brushes.dat")
    // A program inside it runs right now.
    let live = try f.dir("~/Library/Application Support/Engine")
    let daemon = try f.file("~/Library/Application Support/Engine/engined")
    f.running.append(daemon)
    f.receipt(
        "com.acme.pkg.foo",
        files: bundle("Foo") + homeFile("Library/Application Support/Paint/brushes.dat")
            + homeFile("Library/Application Support/Engine/engined"))

    let plan = await f.plan(app)
    #expect(plan.item(paint) == nil && plan.item(live) == nil)
    #expect(plan.stays(paint)?.contains("Paint") == true)
    #expect(plan.stays(live)?.contains("running") == true)
}

@Test func whatAPackagePutAmongTheUsersOwnFoldersIsNeverARow() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let template = try f.file("~/Documents/Foo Templates/letter.doc")
    let dotfile = try f.file("~/.foorc")
    f.receipt("com.acme.pkg.foo", files: bundle("Foo") + homeFile("Documents/Foo Templates/letter.doc") + homeFile(".foorc"))

    let plan = await f.plan(app)
    for path in [template, dotfile] {
        #expect(plan.item(path) == nil, "\(path)")
        #expect(plan.stays(path)?.contains("yours to decide") == true, "\(path)")
    }
}

@Test func aReceiptWithPathsThatClimbOutIsIgnored() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    let victim = try f.file("~/Library/Application Support/Victim/x.dat")
    f.receipt("com.acme.pkg.foo", files: bundle("Foo") + ["Applications/../home/Library/Application Support/Victim/x.dat"])

    let plan = await f.plan(app)
    let named = Set(plan.leftovers.map(\.path) + plan.kept.map(\.path))
    #expect(!named.contains(victim) && !named.contains((victim as NSString).deletingLastPathComponent))
}

@Test func anAppNoPackageInstalledGetsNoPackageRows() async throws {
    let f = try Fixture()
    let app = try f.app("/Applications/Foo.app", id: "com.acme.foo")
    try f.file("~/Library/Application Support/Widgets/tool.dat")
    let plan = await f.plan(app)
    #expect(plan.kept.isEmpty)
    #expect(!plan.leftovers.contains { $0.reason.contains("package") })
}

@Test func pkgutilOnlyEverReads() {
    #expect(Pkgutil.allows(["--pkgs"]))
    #expect(Pkgutil.allows(["--pkg-info", "com.acme.pkg.foo"]))
    #expect(Pkgutil.allows(["--files", "net.temurin.17.jdk"]))
    for bad in [
        ["--forget", "com.acme.pkg.foo"], ["--files", "--forget"], ["--pkgs", "--forget", "x"], ["--unlink", "x"], ["--expand", "a", "b"],
        ["--files", "com.acme.foo", "--forget"], ["--files", "a b; rm"], [], ["--volume", "/", "--forget", "x"],
    ] {
        #expect(!Pkgutil.allows(bad), "\(bad)")
        #expect(Pkgutil().output(bad) == nil)
        #expect(CapturedPkgutil(text: [bad.joined(separator: " "): "x"]).output(bad) == nil)
    }
}

@Test func receiptTextIsReadAsPkgutilPrintsIt() {
    let info = "package-id: us.zoom.pkg.videomeeting\nversion: 7.2.5\nvolume: /\nlocation: Applications\ninstall-time: 1793814988\n"
    #expect(ReceiptBook.location(info) == "Applications")
    #expect(ReceiptBook.location("package-id: x.y.z\nvolume: /\nlocation: \n") == "")
    #expect(ReceiptBook.location("package-id: x.y.z\nvolume: /Volumes/Other\nlocation: \n") == nil, "another disk is not read")
    #expect(ReceiptBook.absolute("zoom.us.app/Contents/", location: "Applications") == "/Applications/zoom.us.app/Contents")
    #expect(ReceiptBook.absolute("./usr/local/bin/x", location: "/") == "/usr/local/bin/x")
    #expect(ReceiptBook.absolute("a/../../etc/passwd", location: "") == nil)
}
