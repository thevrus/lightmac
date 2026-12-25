// "Install Homebrew for me": finding, downloading, checking and opening Homebrew's installer
// package, against a pretend GitHub, pretend pkgutil/spctl and a pretend Installer. Nothing here
// touches the network, runs a tool or opens anything; files live in a temp fixture folder.
import Foundation
import Testing

@testable import BrewKit

// MARK: Fixtures

/// What the pretend GitHub serves, and the SHA-256 it publishes for it.
private let goodBody = Data(repeating: 7, count: 1000)
private let goodDigest = HomebrewPkgInstaller.sha256(of: goodBody)

private func assetJSON(
    name: String = "Homebrew.pkg", url: String = "https://github.com/Homebrew/brew/releases/download/7.0.20/Homebrew.pkg",
    size: Int = 1000, state: String = "uploaded", digest: String? = "sha256:" + goodDigest
) -> String {
    let d = digest.map { "\"\($0)\"" } ?? "null"
    return #"{"name": "\#(name)", "browser_download_url": "\#(url)", "size": \#(size), "state": "\#(state)", "digest": \#(d)}"#
}

private func releaseJSON(_ assets: [String], draft: Bool = false, prerelease: Bool = false) -> Data {
    Data(#"{"tag_name": "7.0.20", "draft": \#(draft), "prerelease": \#(prerelease), "assets": [\#(assets.joined(separator: ","))]}"#.utf8)
}

/// `pkgutil --check-signature` on the real Homebrew.pkg 7.0.20, read 2026-12-10.
private func pkgutilOutput(
    status: String = "signed by a developer certificate issued by Apple for distribution",
    signer: String = "Developer ID Installer: Patrick Linnane (927JGANW46)"
) -> String {
    """
    Package "Homebrew.pkg":
       Status: \(status)
       Notarization: trusted by the Apple notary service
       Signed with a trusted timestamp on: 2026-12-07 16:40:19 +0000
       Certificate Chain:
        1. \(signer)
           Expires: 2029-07-02 15:50:33 +0000
           SHA256 Fingerprint:
               3C 5D AA 66 55 A8 89 1F C1 E0 C0 60 8A EB 6B 3D 06 54 9E 05 A6 7C
               1D C9 03 CE A8 D5 21 20 AA C0
           ------------------------------------------------------------------------
        2. Developer ID Certification Authority
           Expires: 2031-09-17 00:00:00 +0000
        3. Apple Root CA
           Expires: 2035-02-09 21:40:36 +0000
    """
}

/// `spctl --assess --type install -vv` on the same package.
private let spctlAccepted = """
    /tmp/x/Homebrew.pkg: accepted
    source=Notarized Developer ID
    origin=Developer ID Installer: Patrick Linnane (927JGANW46)
    """

private let goodPkgutil = ToolResult(status: 0, output: pkgutilOutput())
private let goodSpctl = ToolResult(status: 0, output: spctlAccepted)

private final class FakeNetwork: PkgNetwork, @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [URL] = []
    var release: Result<Data, any Error>
    /// What the download hands over, in two buffers, or the error it throws after the first.
    var body = goodBody
    var downloadError: (any Error)?
    var hangs = false
    /// Runs while the release is looked up: after the folder was made, before the file is.
    var duringLookup: (@Sendable () -> Void)?

    init(_ release: Data) { self.release = .success(release) }

    var urls: [URL] { lock.withLock { asked } }

    func release(from url: URL) async throws -> Data {
        lock.withLock { asked.append(url) }
        duringLookup?()
        return try release.get()
    }

    func download(_ url: URL, maxBytes: Int64, receive: @escaping @Sendable (Data) throws -> Void) async throws {
        lock.withLock { asked.append(url) }
        let half = body.count / 2
        try receive(Data(body.prefix(half)))
        if hangs { try await Task.sleep(for: .seconds(60)) }
        if let downloadError { throw downloadError }
        try receive(Data(body.dropFirst(half)))
    }
}

private final class FakeTools: PkgTools, @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [[String]] = []
    var pkgutil = goodPkgutil
    var spctl = goodSpctl
    /// Runs when the last check (spctl) is asked for: between the checks and the opening.
    var duringLastCheck: (@Sendable (_ pkg: String) -> Void)?
    var ran: [[String]] { lock.withLock { calls } }

    func run(_ tool: String, _ arguments: [String]) async -> ToolResult {
        lock.withLock { calls.append([tool] + arguments) }
        guard tool.hasSuffix("spctl") else { return pkgutil }
        if let path = arguments.last { duringLastCheck?(path) }
        return spctl
    }
}

private final class FakeOpener: PkgOpener, @unchecked Sendable {
    private let lock = NSLock()
    private var files: [URL] = []
    var opens = true
    var running = false
    /// What was in the file when it was handed to the Installer.
    private(set) var contentWhenOpened: Data?
    var opened: [URL] { lock.withLock { files } }

    func open(_ pkg: URL) async -> Bool {
        lock.withLock {
            files.append(pkg)
            contentWhenOpened = try? Data(contentsOf: pkg)
        }
        return opens
    }

    func installerIsRunning() -> Bool { running }
}

private final class Steps: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [HomebrewPkgProgress] = []
    var seen: [HomebrewPkgProgress] { lock.withLock { all } }
    func add(_ p: HomebrewPkgProgress) { lock.withLock { all.append(p) } }
}

private func tempPath(_ name: String) -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("clm-pkg-\(name)-\(UUID().uuidString)")
}

private struct Rig {
    var folder = tempPath("test")
    var network = FakeNetwork(releaseJSON([assetJSON()]))
    var tools = FakeTools()
    var opener = FakeOpener()
    var steps = Steps()
    var quarantine: @Sendable (URL) throws -> Void = HomebrewPkgInstaller.markAsDownload

    var installer: HomebrewPkgInstaller {
        HomebrewPkgInstaller(
            network: network, tools: tools, opener: opener, folder: folder, maxBytes: 5000, quarantine: quarantine)
    }

    var pkg: URL { folder.appendingPathComponent("Homebrew.pkg") }

    static let missing = HomebrewState(status: .notInstalled, appleSilicon: true)

    /// Runs the install and hands back the error it ended with, if any.
    func install(_ state: HomebrewState = Rig.missing) async -> HomebrewPkgError? {
        do {
            try await installer.install(for: state) { [steps] in steps.add($0) }
            return nil
        } catch let error as HomebrewPkgError {
            return error
        } catch {
            Issue.record("an error that is not a HomebrewPkgError: \(error)")
            return nil
        }
    }

    /// Everything left at or under the download folder's path.
    var leftovers: [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    }

    var folderIsGone: Bool { (try? FileManager.default.attributesOfItem(atPath: folder.path)) == nil }

    func removeFixture() { try? FileManager.default.removeItem(at: folder) }
}

// MARK: Where the package comes from

@Test func theLatestReleaseIsAskedFromHomebrewsOwnRepo() {
    #expect(HomebrewPkgSource.latestRelease.absoluteString == "https://api.github.com/repos/Homebrew/brew/releases/latest")
    #expect(HomebrewPkgSource.teamID == "927JGANW46")
}

private let allowedURLs = [
    "https://api.github.com/repos/Homebrew/brew/releases/latest",
    "https://github.com/Homebrew/brew/releases/download/7.0.20/Homebrew.pkg",
    "https://release-assets.githubusercontent.com/github-production-release-asset/53238813/x?sig=1",
]

private let refusedURLs = [
    "http://github.com/Homebrew/brew/releases/download/7.0.20/Homebrew.pkg",
    "http://release-assets.githubusercontent.com/github-production-release-asset/53238813/x",
    "https://github.com.evil.example/Homebrew/brew/releases/download/7.0.20/Homebrew.pkg",
    "https://evil.example/Homebrew.pkg",
    "https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh",
    "https://release-assets.githubusercontent.com:8443/github-production-release-asset/53238813/x",
    "https://user@release-assets.githubusercontent.com/github-production-release-asset/53238813/x",
    "https://user:secret@github.com/Homebrew/brew/releases/download/7.0.20/Homebrew.pkg",
    "file:///tmp/Homebrew.pkg",
]

@Test func onlyGitHubsReleaseHostsOverHTTPSAreAllowed() {
    for url in allowedURLs { #expect(HomebrewPkgSource.allows(URL(string: url)!), "\(url)") }
    for url in refusedURLs { #expect(!HomebrewPkgSource.allows(URL(string: url)!), "\(url)") }
}

@Test func theReleasesOnePkgIsPicked() throws {
    let notes = assetJSON(name: "notes.txt", url: "https://github.com/Homebrew/brew/releases/download/7.0.20/notes.txt")
    let json = releaseJSON([notes, assetJSON(digest: "sha256:" + goodDigest.uppercased())])
    let asset = try HomebrewPkgSource.asset(inRelease: json, maxBytes: 5000)
    #expect(asset.url.absoluteString == "https://github.com/Homebrew/brew/releases/download/7.0.20/Homebrew.pkg")
    #expect(asset.size == 1000 && asset.sha256 == goodDigest)
}

@Test func aReleaseWithoutExactlyOnePkgIsRefused() {
    let none = releaseJSON([assetJSON(name: "notes.txt")])
    #expect(throws: HomebrewPkgError.noInstaller) { try HomebrewPkgSource.asset(inRelease: none, maxBytes: 5000) }
    #expect(throws: HomebrewPkgError.noInstaller) { try HomebrewPkgSource.asset(inRelease: releaseJSON([]), maxBytes: 5000) }
    let two = releaseJSON([assetJSON(), assetJSON(name: "Other.pkg")])
    #expect(throws: HomebrewPkgError.noInstaller) { try HomebrewPkgSource.asset(inRelease: two, maxBytes: 5000) }
    // A draft, a prerelease, an asset still uploading, or something that is not a release at all.
    for json in [
        releaseJSON([assetJSON()], draft: true), releaseJSON([assetJSON()], prerelease: true),
        releaseJSON([assetJSON(state: "starter")]),
    ] {
        #expect(throws: HomebrewPkgError.noInstaller) { try HomebrewPkgSource.asset(inRelease: json, maxBytes: 5000) }
    }
    #expect(throws: HomebrewPkgError.lookupFailed) {
        try HomebrewPkgSource.asset(inRelease: Data(#"{"message": "API rate limit exceeded"}"#.utf8), maxBytes: 5000)
    }
    #expect(throws: HomebrewPkgError.lookupFailed) { try HomebrewPkgSource.asset(inRelease: Data("<html>".utf8), maxBytes: 5000) }
}

/// Finding 1: no published SHA-256, no download. The hash check can never be skipped.
@Test func aReleaseWithoutAUsableDigestDownloadsNothingAndOpensNothing() async {
    let digests: [String?] = [
        nil, "", "sha256:", goodDigest, "md5:" + goodDigest, "sha512:" + goodDigest + goodDigest,
        "sha256:" + String(goodDigest.dropLast()), "sha256:" + goodDigest + "0", "sha256:" + String(repeating: "zz", count: 32),
        "sha256: " + String(goodDigest.dropLast()),
    ]
    for digest in digests {
        #expect(throws: HomebrewPkgError.noInstaller, "\(digest ?? "null")") {
            try HomebrewPkgSource.asset(inRelease: releaseJSON([assetJSON(digest: digest)]), maxBytes: 5000)
        }
        var rig = Rig()
        rig.network = FakeNetwork(releaseJSON([assetJSON(digest: digest)]))
        #expect(await rig.install() == .noInstaller, "\(digest ?? "null")")
        #expect(rig.network.urls == [HomebrewPkgSource.latestRelease], "only the lookup ran")
        #expect(rig.opener.opened.isEmpty && rig.tools.ran.isEmpty && rig.folderIsGone)
    }
}

@Test func aPkgFromAnywhereButHomebrewsReleasesIsRefused() {
    let urls = [
        "https://evil.example/Homebrew/brew/releases/download/7.0.20/Homebrew.pkg",
        "http://github.com/Homebrew/brew/releases/download/7.0.20/Homebrew.pkg",
        "https://github.com/Someone/brew/releases/download/7.0.20/Homebrew.pkg",
        "https://github.com/Homebrew/brew/releases/download/../../../../evil/x/releases/download/1/Homebrew.pkg",
        "https://api.github.com/Homebrew/brew/releases/download/7.0.20/Homebrew.pkg",
        "not a url",
    ]
    for url in urls {
        #expect(throws: HomebrewPkgError.untrustedSource, "\(url)") {
            try HomebrewPkgSource.asset(inRelease: releaseJSON([assetJSON(url: url)]), maxBytes: 5000)
        }
    }
}

@Test func aPkgOverTheSizeCapIsRefusedBeforeAnyDownload() async {
    #expect(throws: HomebrewPkgError.tooLarge) {
        try HomebrewPkgSource.asset(inRelease: releaseJSON([assetJSON(size: 5001)]), maxBytes: 5000)
    }
    #expect(throws: HomebrewPkgError.noInstaller) {
        try HomebrewPkgSource.asset(inRelease: releaseJSON([assetJSON(size: 0)]), maxBytes: 5000)
    }
    var rig = Rig()
    rig.network = FakeNetwork(releaseJSON([assetJSON(size: 5001)]))
    #expect(await rig.install() == .tooLarge)
    #expect(rig.network.urls == [HomebrewPkgSource.latestRelease], "only the lookup ran")
    #expect(rig.folderIsGone && rig.opener.opened.isEmpty)
}

@Test func theRealCapFitsTodaysPackageAndNotMuchMore() {
    // Homebrew.pkg 7.0.20 is 157,567,723 bytes (GitHub release API, 2026-12-10).
    #expect(HomebrewPkgSource.maxBytes > 157_567_723 && HomebrewPkgSource.maxBytes <= 400_000_000)
}

// MARK: The signature check

@Test func homebrewsSignedAndNotarizedPackagePasses() {
    #expect(PkgSignature.problem(pkgutil: goodPkgutil, spctl: goodSpctl) == nil)
}

@Test func anotherTeamsPackageIsRefused() {
    let other = ToolResult(status: 0, output: pkgutilOutput(signer: "Developer ID Installer: Someone Else (ABCDE12345)"))
    #expect(PkgSignature.problem(pkgutil: other, spctl: goodSpctl) == .wrongSigner)
    // The team is also read from what Gatekeeper says.
    let otherOrigin = ToolResult(
        status: 0, output: spctlAccepted.replacingOccurrences(of: "927JGANW46", with: "ABCDE12345"))
    #expect(PkgSignature.problem(pkgutil: goodPkgutil, spctl: otherOrigin) == .wrongSigner)
    // Not an installer certificate, or the team only appears in the name.
    for signer in [
        "Developer ID Application: Patrick Linnane (927JGANW46)", "Developer ID Installer: 927JGANW46 (ABCDE12345)",
        "Developer ID Installer: Patrick Linnane (927JGANW46) (ABCDE12345)",
    ] {
        let r = ToolResult(status: 0, output: pkgutilOutput(signer: signer))
        #expect(PkgSignature.problem(pkgutil: r, spctl: goodSpctl) == .wrongSigner, "\(signer)")
    }
}

@Test func anUnsignedOrUntrustedPackageIsRefused() {
    let unsigned = ToolResult(status: 1, output: "Package \"Homebrew.pkg\":\n   Status: no signature\n")
    #expect(PkgSignature.problem(pkgutil: unsigned, spctl: goodSpctl) == .wrongSigner)
    // A home-made certificate that carries Homebrew's name.
    let selfSigned = ToolResult(status: 0, output: pkgutilOutput(status: "signed by untrusted certificate"))
    #expect(PkgSignature.problem(pkgutil: selfSigned, spctl: goodSpctl) == .wrongSigner)
    // The right words but pkgutil failed, or said nothing.
    #expect(PkgSignature.problem(pkgutil: ToolResult(status: 1, output: pkgutilOutput()), spctl: goodSpctl) == .wrongSigner)
    #expect(PkgSignature.problem(pkgutil: ToolResult(status: 0, output: ""), spctl: goodSpctl) == .wrongSigner)
}

@Test func aPackageGatekeeperRejectsIsRefused() {
    let said = spctlAccepted.replacingOccurrences(of: ": accepted", with: ": rejected")
        .replacingOccurrences(of: "Notarized Developer ID", with: "Unnotarized Developer ID")
    let rejected = ToolResult(status: 3, output: said)
    #expect(PkgSignature.problem(pkgutil: goodPkgutil, spctl: rejected) == .notNotarized)
    // Accepted, but not as a notarized Developer ID package.
    let plain = spctlAccepted.replacingOccurrences(of: "Notarized Developer ID", with: "Developer ID")
    let unnotarized = ToolResult(status: 0, output: plain)
    #expect(PkgSignature.problem(pkgutil: goodPkgutil, spctl: unnotarized) == .notNotarized)
    #expect(PkgSignature.problem(pkgutil: goodPkgutil, spctl: ToolResult(status: 1, output: spctlAccepted)) == .notNotarized)
    #expect(PkgSignature.problem(pkgutil: goodPkgutil, spctl: ToolResult(status: 0, output: "")) == .notNotarized)
}

// MARK: The whole run

@Test func aGoodPackageIsDownloadedCheckedAndHandedToTheInstaller() async throws {
    let rig = Rig()
    defer { rig.removeFixture() }
    #expect(await rig.install() == nil)

    #expect(
        rig.network.urls == [
            HomebrewPkgSource.latestRelease, URL(string: "https://github.com/Homebrew/brew/releases/download/7.0.20/Homebrew.pkg")!,
        ])
    #expect(rig.opener.opened == [rig.pkg] && rig.opener.contentWhenOpened == goodBody)
    // Checked with Apple's own tools by absolute path, before it was opened. Nothing else ran.
    #expect(
        rig.tools.ran == [
            ["/usr/sbin/pkgutil", "--check-signature", rig.pkg.path],
            ["/usr/sbin/spctl", "--assess", "--type", "install", "-vv", rig.pkg.path],
        ])
    #expect(rig.steps.seen.first == .finding && rig.steps.seen.last == .opening)
    #expect(rig.steps.seen.contains(.downloading(received: 1000, total: 1000)) && rig.steps.seen.contains(.checking))
    // The folder and the file are this user's alone, and the file is marked as a download.
    let folderMode = try FileManager.default.attributesOfItem(atPath: rig.folder.path)[.posixPermissions] as? Int
    let fileMode = try FileManager.default.attributesOfItem(atPath: rig.pkg.path)[.posixPermissions] as? Int
    #expect(folderMode == 0o700 && fileMode == 0o600)
    #expect(try rig.pkg.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties != nil)
}

@Test func thePackageStaysWhileTheInstallerRunsAndIsDeletedOnceItHasQuit() async {
    let rig = Rig()
    defer { rig.removeFixture() }
    #expect(await rig.install() == nil)
    rig.opener.running = true
    rig.installer.tidy()
    #expect(rig.leftovers == ["Homebrew.pkg"], "the Installer reads the file while it installs")
    rig.opener.running = false
    rig.installer.tidy()
    #expect(rig.folderIsGone)
}

/// Finding 6: "an Installer is running" has an end. After a day the package goes at the next tidy.
@Test func aDayOldPackageIsDeletedEvenWhileAnInstallerRuns() async {
    let rig = Rig()
    defer { rig.removeFixture() }
    #expect(await rig.install() == nil)
    rig.opener.running = true
    rig.installer.tidy(now: Date().addingTimeInterval(23 * 3600))
    #expect(rig.leftovers == ["Homebrew.pkg"])
    #expect(await rig.install() == .installerOpen, "a fresh package is still protected")
    rig.installer.tidy(now: Date().addingTimeInterval(25 * 3600))
    #expect(rig.folderIsGone)
}

@Test func aSecondInstallWaitsForTheOpenInstaller() async {
    let rig = Rig()
    defer { rig.removeFixture() }
    #expect(await rig.install() == nil)
    rig.opener.running = true
    #expect(await rig.install() == .installerOpen)
    #expect(rig.leftovers == ["Homebrew.pkg"] && rig.opener.opened.count == 1)
}

@Test func everyFailureDeletesTheDownloadAndOpensNothing() async {
    struct Case {
        var name: String
        var expect: HomebrewPkgError
        var change: (inout Rig) -> Void
    }
    let cases: [Case] = [
        Case(name: "lookup fails", expect: .lookupFailed) { $0.network.release = .failure(URLError(.notConnectedToInternet)) },
        Case(name: "no pkg", expect: .noInstaller) { $0.network = FakeNetwork(releaseJSON([])) },
        Case(name: "wrong host", expect: .untrustedSource) {
            $0.network = FakeNetwork(releaseJSON([assetJSON(url: "https://evil.example/Homebrew.pkg")]))
        },
        Case(name: "download fails", expect: .downloadFailed) { $0.network.downloadError = URLError(.networkConnectionLost) },
        Case(name: "download says too large", expect: .tooLarge) { $0.network.downloadError = HomebrewPkgError.tooLarge },
        Case(name: "a redirect was refused", expect: .untrustedSource) {
            $0.network.downloadError = HomebrewPkgError.untrustedSource
        },
        Case(name: "more bytes than the cap", expect: .tooLarge) { $0.network.body = Data(repeating: 1, count: 5001) },
        Case(name: "not the size GitHub named", expect: .damaged) { $0.network.body = Data(repeating: 7, count: 999) },
        Case(name: "not the bytes GitHub named", expect: .damaged) { $0.network.body = Data(repeating: 8, count: 1000) },
        Case(name: "not the digest GitHub named", expect: .damaged) {
            $0.network = FakeNetwork(releaseJSON([assetJSON(digest: "sha256:" + String(repeating: "00", count: 32))]))
        },
        Case(name: "wrong team", expect: .wrongSigner) {
            $0.tools.pkgutil = ToolResult(status: 0, output: pkgutilOutput(signer: "Developer ID Installer: Someone Else (ABCDE12345)"))
        },
        Case(name: "unsigned", expect: .wrongSigner) { $0.tools.pkgutil = ToolResult(status: 1, output: "Status: no signature") },
        Case(name: "spctl rejects", expect: .notNotarized) { $0.tools.spctl = ToolResult(status: 3, output: "x: rejected") },
        Case(name: "the Installer does not open", expect: .couldNotOpen) { $0.opener.opens = false },
    ]
    for c in cases {
        var rig = Rig()
        c.change(&rig)
        #expect(await rig.install() == c.expect, "\(c.name)")
        #expect(rig.folderIsGone, "\(c.name): the download is deleted")
        if c.expect != .couldNotOpen { #expect(rig.opener.opened.isEmpty, "\(c.name): nothing is opened") }
        rig.removeFixture()
    }
}

@Test func theHashIsSHA256() {
    #expect(HomebrewPkgInstaller.sha256(of: Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
}

// MARK: Finding 2: the file that is opened is the file that was checked

@Test func aLinkPlantedWhereThePackageGoesIsRefusedAndNotWrittenThrough() async throws {
    let rig = Rig()
    defer { rig.removeFixture() }
    let outside = tempPath("outside")
    try Data("mine".utf8).write(to: outside)
    defer { try? FileManager.default.removeItem(at: outside) }
    rig.network.duringLookup = { [pkg = rig.pkg] in
        try? FileManager.default.createSymbolicLink(at: pkg, withDestinationURL: outside)
    }
    #expect(await rig.install() == .notSecured)
    #expect(try Data(contentsOf: outside) == Data("mine".utf8), "nothing was written through the link")
    #expect(rig.opener.opened.isEmpty && rig.tools.ran.isEmpty && rig.folderIsGone)
}

@Test func aFileAlreadyWaitingWhereThePackageGoesIsRefused() async {
    let rig = Rig()
    defer { rig.removeFixture() }
    rig.network.duringLookup = { [pkg = rig.pkg] in try? Data("planted".utf8).write(to: pkg) }
    #expect(await rig.install() == .notSecured)
    #expect(rig.opener.opened.isEmpty && rig.tools.ran.isEmpty && rig.folderIsGone)
}

@Test func aLinkWhereTheFolderGoesIsReplacedByARealFolderOfOurOwn() async throws {
    let rig = Rig()
    defer { rig.removeFixture() }
    let elsewhere = tempPath("elsewhere")
    try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: elsewhere) }
    try FileManager.default.createSymbolicLink(at: rig.folder, withDestinationURL: elsewhere)
    #expect(await rig.install() == nil)
    #expect(try FileManager.default.contentsOfDirectory(atPath: elsewhere.path).isEmpty, "nothing went through the link")
    #expect(try FileManager.default.attributesOfItem(atPath: rig.folder.path)[.type] as? FileAttributeType == .typeDirectory)
}

@Test func aFolderThatCannotBeMadeIsRefused() async throws {
    // The folder's parent is a plain file: there is nowhere of our own to download to.
    let blocker = tempPath("blocker")
    try Data().write(to: blocker)
    defer { try? FileManager.default.removeItem(at: blocker) }
    var rig = Rig()
    rig.folder = blocker.appendingPathComponent("folder")
    #expect(await rig.install() == .notSecured)
    #expect(rig.network.urls.isEmpty && rig.opener.opened.isEmpty)
}

@Test func aPackageSwappedBetweenTheCheckAndTheOpeningIsRefused() async throws {
    // Another file put in its place: a new inode with the same name, size and content.
    let swapped = Rig()
    defer { swapped.removeFixture() }
    swapped.tools.duringLastCheck = { path in
        try? FileManager.default.removeItem(atPath: path)
        FileManager.default.createFile(atPath: path, contents: goodBody)
    }
    #expect(await swapped.install() == .notSecured)
    #expect(swapped.opener.opened.isEmpty && swapped.folderIsGone)

    // The same file rewritten in place: same inode, same size, other bytes.
    let rewritten = Rig()
    defer { rewritten.removeFixture() }
    rewritten.tools.duringLastCheck = { path in
        guard let handle = FileHandle(forWritingAtPath: path) else { return }
        try? handle.write(contentsOf: Data(repeating: 9, count: 1000))
        try? handle.close()
    }
    #expect(await rewritten.install() == .notSecured)
    #expect(rewritten.opener.opened.isEmpty && rewritten.folderIsGone)

    // A link in its place, pointing at a file with the same bytes.
    let linked = Rig()
    defer { linked.removeFixture() }
    let other = tempPath("other")
    try goodBody.write(to: other)
    defer { try? FileManager.default.removeItem(at: other) }
    linked.tools.duringLastCheck = { path in
        try? FileManager.default.removeItem(atPath: path)
        try? FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: other.path)
    }
    #expect(await linked.install() == .notSecured)
    #expect(linked.opener.opened.isEmpty && linked.folderIsGone)
}

@Test func aPackageThatCannotBeMarkedAsADownloadIsRefused() async {
    struct NoMark: Error {}
    var rig = Rig()
    defer { rig.removeFixture() }
    rig.quarantine = { _ in throw NoMark() }
    #expect(await rig.install() == .notSecured)
    #expect(rig.opener.opened.isEmpty && rig.tools.ran.isEmpty && rig.folderIsGone)
}

@Test func cancellingStopsTheDownloadAndDeletesIt() async {
    let rig = Rig()
    defer { rig.removeFixture() }
    rig.network.hangs = true
    let task = Task { await rig.install() }
    while !rig.steps.seen.contains(where: { if case .downloading(let got, _) = $0 { got > 0 } else { false } }) {
        try? await Task.sleep(for: .milliseconds(5))
    }
    task.cancel()
    #expect(await task.value == .cancelled)
    #expect(rig.folderIsGone && rig.opener.opened.isEmpty && rig.tools.ran.isEmpty)
}

@Test func nothingIsDownloadedWhenHomebrewWorksOrThePackageDoesNotFitThisMac() async {
    let rig = Rig()
    defer { rig.removeFixture() }
    let ready = HomebrewState(status: .ready, found: Homebrew(brew: URL(fileURLWithPath: "/opt/homebrew/bin/brew")), appleSilicon: true)
    #expect(await rig.install(ready) == .alreadyInstalled)
    #expect(await rig.install(HomebrewState(status: .notInstalled, appleSilicon: false)) == .notForThisMac)
    #expect(await rig.install(HomebrewState(status: .needsCommandLineTools, appleSilicon: false)) == .notForThisMac)
    #expect(rig.network.urls.isEmpty && rig.opener.opened.isEmpty)
    // A Homebrew that is there but broken may be installed again.
    let broken = HomebrewState(status: .notRunnable, found: ready.found, appleSilicon: true)
    #expect(await rig.install(broken) == nil)
}

@Test func tidyOnlyEverRemovesItsOwnFolder() async throws {
    let rig = Rig()
    defer { rig.removeFixture() }
    let neighbour = tempPath("neighbour")
    try Data("keep".utf8).write(to: neighbour)
    defer { try? FileManager.default.removeItem(at: neighbour) }
    #expect(await rig.install() == nil)
    rig.installer.tidy()
    #expect(FileManager.default.fileExists(atPath: neighbour.path) && rig.folderIsGone)
}

@Test func everyErrorIsOnePlainSentence() {
    for error in HomebrewPkgError.allCases {
        let s = error.sentence
        #expect(!s.isEmpty && !s.contains("\n") && s.hasSuffix("."), "\(error)")
        #expect(s.dropLast().filter { $0 == "." }.isEmpty, "\(error): one sentence")
        #expect(!s.contains("clm") && !s.lowercased().contains("clmfm"), "\(error)")
    }
}

// MARK: The setup seam

@Test func theCommandLineSetupNeverDownloads() async {
    // `clm` uses `HomebrewSetups.live()` with no Installer to open: there is nothing to download with.
    let setup = SystemHomebrewSetup()
    #expect(!setup.installsForUser)
    await #expect(throws: HomebrewPkgError.notAvailable) { try await setup.installForUser { _ in } }
    let fixed = FixedHomebrewSetup(HomebrewState(status: .notInstalled, appleSilicon: true))
    #expect(!fixed.installsForUser)
    await #expect(throws: HomebrewPkgError.notAvailable) { try await fixed.installForUser { _ in } }
    #expect(!HomebrewSetups.live(environment: [:]).installsForUser)
}

@Test func theAppsSetupInstallsOnAppleSiliconOnly() {
    let rig = Rig()
    #expect(HomebrewSetups.live(environment: [:], opener: rig.opener).installsForUser == BootstrapPlan.isAppleSilicon)
    #expect(SystemHomebrewSetup(appleSilicon: true, pkg: rig.installer).installsForUser)
    #expect(!SystemHomebrewSetup(appleSilicon: false, pkg: rig.installer).installsForUser)
}

// MARK: Findings 4 and 5: the real URLSession code, against a GitHub that never leaves this process

/// Answers every request of a session from a table. A URL that is not in the table fails; nothing
/// is ever sent anywhere.
private final class StubGitHub: URLProtocol, @unchecked Sendable {
    enum Answer {
        case body(Data, sayLength: Bool = true)
        /// `refused`: the test expects the redirect to be refused, so this load must end itself.
        case redirect(String, refused: Bool = false)
        case status(Int)
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var table: [String: Answer] = [:]
    nonisolated(unsafe) private static var asked: [String] = []

    static func serve(_ url: String, _ answer: Answer) { lock.withLock { table[url] = answer } }
    static func wasAsked(_ url: String) -> Bool { lock.withLock { asked.contains(url) } }

    static var network: URLSessionPkgNetwork {
        URLSessionPkgNetwork(configuration: {
            let config = URLSessionPkgNetwork.plain()
            config.protocolClasses = [StubGitHub.self]
            return config
        })
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let answer = Self.lock.withLock {
            Self.asked.append(url.absoluteString)
            return Self.table[url.absoluteString]
        }
        func response(_ status: Int, _ headers: [String: String]) -> HTTPURLResponse {
            HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        }
        switch answer {
        case nil:
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
        case .redirect(let to, let refused):
            let moved = response(302, ["Location": to])
            // A redirect that is followed gets a new load of its own, and URLSession stops this one. Ending
            // it here as well races that hand-over: about 1 hop in 100 the error reached the task first
            // and the download failed. A refused redirect has nothing to hand over to, so it ends here.
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: URL(string: to)!), redirectResponse: moved)
            if refused { client?.urlProtocol(self, didFailWithError: CocoaError(.userCancelled)) }
        case .status(let code):
            client?.urlProtocol(self, didReceive: response(code, [:]), cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data("no".utf8))
            client?.urlProtocolDidFinishLoading(self)
        case .body(let data, let sayLength):
            let headers = sayLength ? ["Content-Length": "\(data.count)"] : [:]
            client?.urlProtocol(self, didReceive: response(200, headers), cacheStoragePolicy: .notAllowed)
            // In a few buffers, as a real server sends it.
            var rest = data[...]
            while !rest.isEmpty {
                client?.urlProtocol(self, didLoad: Data(rest.prefix(64 * 1024)))
                rest = rest.dropFirst(64 * 1024)
            }
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}

private final class Received: @unchecked Sendable {
    private let lock = NSLock()
    private var buffers: [Data] = []
    var count: Int { lock.withLock { buffers.count } }
    var data: Data { lock.withLock { buffers.reduce(Data(), +) } }
    func add(_ buffer: Data) { lock.withLock { buffers.append(buffer) } }
}

private func download(_ url: String, maxBytes: Int64 = 1_000_000, into received: Received) async -> HomebrewPkgError? {
    do {
        try await StubGitHub.network.download(URL(string: url)!, maxBytes: maxBytes) { received.add($0) }
        return nil
    } catch {
        return (error as? HomebrewPkgError) ?? .downloadFailed
    }
}

@Test func aRedirectIsFollowedOnlyToGitHubsReleaseHostsOverHTTPS() {
    for url in allowedURLs {
        let request = URLRequest(url: URL(string: url)!)
        #expect(ReleaseDownload.follow(request)?.url == request.url, "\(url)")
    }
    for url in refusedURLs {
        #expect(ReleaseDownload.follow(URLRequest(url: URL(string: url)!)) == nil, "\(url)")
    }
}

@Test(.timeLimit(.minutes(1))) func theRealHopFromGitHubToItsAssetHostIsFollowedAndReadInBuffers() async {
    let from = "https://github.com/Homebrew/brew/releases/download/hop/Homebrew.pkg"
    let to = "https://release-assets.githubusercontent.com/github-production-release-asset/53238813/hop?sig=1"
    let body = Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0) })
    StubGitHub.serve(from, .redirect(to))
    StubGitHub.serve(to, .body(body))
    let received = Received()
    #expect(await download(from, into: received) == nil)
    #expect(received.data == body)
    // Finding 5: handed on in the buffers that arrive, not byte by byte.
    #expect(received.count >= 1 && received.count <= 64, "\(received.count) buffers for 300,000 bytes")
}

@Test(.timeLimit(.minutes(1))) func aRedirectAnywhereElseIsNotFollowedAndDeliversNothing() async {
    let targets = [
        "https://evil.example/Homebrew.pkg",
        "http://release-assets.githubusercontent.com/github-production-release-asset/53238813/plain",
        "https://release-assets.githubusercontent.com:8443/github-production-release-asset/53238813/port",
        "https://user@release-assets.githubusercontent.com/github-production-release-asset/53238813/user",
        "https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh",
    ]
    for (n, to) in targets.enumerated() {
        let from = "https://github.com/Homebrew/brew/releases/download/refused\(n)/Homebrew.pkg"
        StubGitHub.serve(from, .redirect(to, refused: true))
        StubGitHub.serve(to, .body(goodBody))
        let received = Received()
        #expect(await download(from, into: received) == .untrustedSource, "\(to)")
        #expect(received.count == 0 && !StubGitHub.wasAsked(to), "\(to): never asked, nothing handed on")

        // And through the whole installer: no file is left and nothing is opened.
        var rig = Rig()
        rig.network = FakeNetwork(releaseJSON([assetJSON(url: from)]))
        let installer = HomebrewPkgInstaller(
            network: Hybrid(lookup: rig.network), tools: rig.tools, opener: rig.opener, folder: rig.folder, maxBytes: 5000)
        await #expect(throws: HomebrewPkgError.untrustedSource, "\(to)") { try await installer.install(for: Rig.missing) { _ in } }
        #expect(rig.folderIsGone && rig.opener.opened.isEmpty && rig.tools.ran.isEmpty, "\(to)")
    }
}

/// The pretend release lookup with the real (stubbed) URLSession download.
private struct Hybrid: PkgNetwork {
    var lookup: FakeNetwork
    func release(from url: URL) async throws -> Data { try await lookup.release(from: url) }
    func download(_ url: URL, maxBytes: Int64, receive: @escaping @Sendable (Data) throws -> Void) async throws {
        try await StubGitHub.network.download(url, maxBytes: maxBytes, receive: receive)
    }
}

@Test(.timeLimit(.minutes(1))) func aBodyOverTheCapIsStoppedWhileItStreams() async {
    let body = Data(repeating: 3, count: 400_000)
    // The server says how long it is: refused before a byte is read.
    let honest = "https://github.com/Homebrew/brew/releases/download/big1/Homebrew.pkg"
    StubGitHub.serve(honest, .body(body))
    let none = Received()
    #expect(await download(honest, maxBytes: 100_000, into: none) == .tooLarge)
    #expect(none.count == 0)
    // The server does not say: stopped as soon as the cap is passed.
    let silent = "https://github.com/Homebrew/brew/releases/download/big2/Homebrew.pkg"
    StubGitHub.serve(silent, .body(body, sayLength: false))
    let some = Received()
    #expect(await download(silent, maxBytes: 100_000, into: some) == .tooLarge)
    #expect(some.data.count <= 100_000)
}

@Test(.timeLimit(.minutes(1))) func onlyAPlain200IsRead() async {
    let missing = "https://github.com/Homebrew/brew/releases/download/gone/Homebrew.pkg"
    StubGitHub.serve(missing, .status(404))
    let received = Received()
    #expect(await download(missing, into: received) == .downloadFailed)
    #expect(received.count == 0)
    // A host outside the list is not even asked.
    #expect(await download("https://evil.example/Homebrew.pkg", into: received) == .untrustedSource)
    #expect(!StubGitHub.wasAsked("https://evil.example/Homebrew.pkg"))
}

@Test(.timeLimit(.minutes(1))) func theReleaseLookupReadsA200AndRefusesTheRest() async throws {
    let ok = URL(string: "https://api.github.com/repos/Homebrew/brew/releases/ok")!
    StubGitHub.serve(ok.absoluteString, .body(releaseJSON([assetJSON()])))
    #expect(try await StubGitHub.network.release(from: ok) == releaseJSON([assetJSON()]))
    let limited = URL(string: "https://api.github.com/repos/Homebrew/brew/releases/limited")!
    StubGitHub.serve(limited.absoluteString, .status(403))
    await #expect(throws: HomebrewPkgError.lookupFailed) { try await StubGitHub.network.release(from: limited) }
    let moved = URL(string: "https://api.github.com/repos/Homebrew/brew/releases/moved")!
    StubGitHub.serve(moved.absoluteString, .redirect("https://evil.example/latest", refused: true))
    await #expect(throws: HomebrewPkgError.untrustedSource) { try await StubGitHub.network.release(from: moved) }
    #expect(!StubGitHub.wasAsked("https://evil.example/latest"))
}

/// The real thing, without the last step: downloads Homebrew's package from GitHub, runs the real
/// pkgutil and spctl on it, hands it to a pretend Installer, then deletes it. Off unless
/// `CLM_LIVE_PKG_DRYRUN=1`; never part of a normal test run.
@Test(.enabled(if: ProcessInfo.processInfo.environment["CLM_LIVE_PKG_DRYRUN"] == "1"))
func liveDryRunDownloadsAndVerifiesTheRealPackage() async throws {
    let folder = tempPath("live")
    defer { try? FileManager.default.removeItem(at: folder) }
    let opener = FakeOpener()
    let steps = Steps()
    let installer = HomebrewPkgInstaller(network: URLSessionPkgNetwork(), tools: ProcessPkgTools(), opener: opener, folder: folder)
    try await installer.install(for: Rig.missing) { steps.add($0) }
    let pkg = try #require(opener.opened.first)
    let quarantine = try pkg.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties
    #expect(quarantine != nil, "marked as a download, so Gatekeeper checks it again when it is opened")
    print("LIVE DRY RUN: quarantine \(quarantine ?? [:])")
    print("LIVE DRY RUN: verified and handed over \(pkg.lastPathComponent), \(opener.contentWhenOpened?.count ?? 0) bytes")
    for line in [
        await ProcessPkgTools().run("/usr/sbin/pkgutil", ["--check-signature", pkg.path]),
        await ProcessPkgTools().run("/usr/sbin/spctl", ["--assess", "--type", "install", "-vv", pkg.path]),
    ] { print("LIVE DRY RUN: exit \(line.status)\n\(line.output)") }
    installer.tidy()
    #expect(!FileManager.default.fileExists(atPath: pkg.path))
    print("LIVE DRY RUN: deleted, \(steps.seen.count) progress steps")
}
