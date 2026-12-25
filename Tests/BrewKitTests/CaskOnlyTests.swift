import Foundation
import Testing

@testable import BrewKit

/// What keeps a formula off the Mac when `clm` installs or updates a cask: Homebrew's table of unpackers, its tests for
/// "installed", and a catalog that is fresh or not used. The queue itself is tested through `clm` (`CLICaskOnlyTests`).
@Suite struct CaskOnlyTests {
    private func file(
        _ bytes: [UInt8], at offset: Int = 0, name: String = "download", tar: Bool = false, image: Bool = false, type: String = ""
    ) -> DownloadedFile {
        DownloadedFile(
            name: name, head: Data(repeating: 0x41, count: offset) + Data(bytes) + Data(repeating: 0x41, count: 8),
            listsAsTar: { tar }, isDiskImage: { image }, fileType: { type })
    }
    private func text(_ s: String) -> [UInt8] { Array(s.utf8) }
    private let xz: [UInt8] = [0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00]
    private let zstd: [UInt8] = [0x28, 0xB5, 0x2F, 0xFD]
    private let zip: [UInt8] = [0x50, 0x4B, 0x03, 0x04]

    /// Each archive Homebrew opens with a formula, known by its first bytes (unpack_strategy/*.rb at 9e3fd98).
    @Test func aDownloadIsKnownByItsBytesAsHomebrewKnowsIt() {
        let needy: [(String, DownloadedFile, UnpackNeed)] = [
            ("P7Zip", file([0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]), .formula("p7zip")),
            ("Rar", file(text("Rar!")), .formula("libarchive")),
            ("Sit", file(text("StuffIt")), .formula("unar")),
            ("Cab", file(text("MSCF")), .formula("cabextract")),
            ("Lha", file(text("-lh5-"), at: 2), .formula("lha")),
            ("Lzip", file(text("LZIP")), .formula("lzip")),
            ("Lzma", file([0x5D, 0x00, 0x00, 0x80, 0x00]), .formula("xz")),
            ("Xz", file(xz), .formula("xz")),
            ("Bzip2", file(text("BZh9")), .formula("bzip2")),
            // Homebrew looks for these four bytes anywhere in the first 262.
            ("Zstd", file(zstd, at: 100), .formula("zstd")),
            ("SelfExtractingExecutable", file(text("MZ"), type: "PE32 executable, RAR self-extracting archive"), .formula("unar")),
            ("Air", file(text("application/vnd.adobe.air-application-installer-package+zip"), at: 59), .cask("adobe-air")),
            // No bytes it knows: the name decides, as in Homebrew.
            ("P7Zip", file(text("????"), name: "Fonts.7z"), .formula("p7zip")),
            ("Sit", file(text("????"), name: "Old.SIT"), .formula("unar")),
        ]
        for (name, f, need) in needy {
            let found = Unpackers.detect(f)
            #expect(found?.name == name && found?.need == need, "\(name): \(found?.name ?? "unread")")
        }
        let plain: [(String, DownloadedFile)] = [
            ("Zip", file(zip)), ("Zip", file(zip, name: "really.7z")), ("Gzip", file([0x1F, 0x8B])), ("Xar", file(text("xar!"))),
            ("Tar", file(text("ustar"), at: 257)),
            // A compressed tar is opened by tar itself; Homebrew asks `tar --list` to tell.
            ("Tar", file(xz, tar: true)), ("Tar", file(zstd, tar: true)), ("Tar", file(text("BZh9"), tar: true)),
            // A disk image comes before the compressed kinds, whatever its first bytes look like.
            ("Dmg", file(xz, image: true)), ("Dmg", file(text("BZh9"), image: true)),
            ("Executable", file(text("MZ"), type: "PE32 executable")), ("Executable", file(text("#!/bin/sh"))),
            ("Otf", file(text("OTTO"))), ("Uncompressed", file(text("????"), name: "tool")),
            ("Uncompressed", file(text("????"), name: "tool.bin")), ("Dmg", file(text("????"), name: "App.dmg")),
        ]
        for (name, f) in plain {
            let found = Unpackers.detect(f)
            #expect(found?.name == name && found?.need == nil, "\(name): \(found?.name ?? "unread")")
        }
    }

    /// The whole list of what a download can make Homebrew install. A change here is a change to Homebrew's table: read
    /// its source again before editing this.
    @Test func theTableNamesEveryToolHomebrewInstallsForADownload() {
        let needs = Dictionary(grouping: Unpackers.all.filter { $0.need != nil }, by: { $0.need! }).mapValues { Set($0.map(\.name)) }
        #expect(
            needs == [
                .formula("xz"): ["Lzma", "Xz"], .formula("zstd"): ["Zstd"], .formula("lzip"): ["Lzip"], .formula("bzip2"): ["Bzip2"],
                .formula("cabextract"): ["Cab"], .formula("p7zip"): ["P7Zip"], .formula("libarchive"): ["Rar"],
                .formula("lha"): ["Lha"], .formula("unar"): ["Sit", "SelfExtractingExecutable", "GenericUnar"],
                .cask("adobe-air"): ["Air"],
            ])
        #expect(Unpackers.ordered.count == 32, "Homebrew's `strategies` has 32")
        #expect(Set(Unpackers.all.map(\.name)).count == Unpackers.all.count)
    }

    @Test func aDeclaredTypeAndAURLSayWhatTheCatalogCan() {
        for (type, name) in [
            ("seven_zip", "P7Zip"), ("p7zip", "P7Zip"), ("naked", "Uncompressed"), ("nounzip", "Uncompressed"),
            ("generic_unar", "GenericUnar"), ("self_extracting_executable", "SelfExtractingExecutable"), ("lua_rock", "LuaRock"),
            ("microsoft_office_xml", "MicrosoftOfficeXml"), ("bzip2", "Bzip2"), ("dmg", "Dmg"), ("zip", "Zip"), ("tar", "Tar"),
        ] { #expect(Unpackers.named(type)?.name == name, "\(type)") }
        #expect(Unpackers.named("zpaq") == nil && Unpackers.declared(type: "zpaq", url: "https://x.y/a.zip") == nil)

        func need(_ url: String, type: String? = nil) -> UnpackNeed? { Unpackers.declared(type: type, url: url)?.need }
        for (ending, tool) in [
            ("7z", "p7zip"), ("sit", "unar"), ("rar", "libarchive"), ("cab", "cabextract"), ("lha", "lha"), ("lzh", "lha"),
            ("lz", "lzip"), ("xz", "xz"), ("lzma", "xz"), ("zst", "zstd"), ("bz2", "bzip2"), ("7Z", "p7zip"),
        ] { #expect(need("https://example.com/dl/App-1.0.\(ending)?token=1") == .formula(tool), "\(ending)") }
        #expect(need("https://example.com/App.air") == .cask("adobe-air"))
        for name in [
            "App.dmg", "App.zip", "App.pkg", "App.tar.xz", "App.tar.bz2", "App.tar.zst", "App.txz", "App.tbz", "App.tgz", "App.tar.gz",
            "download", "get.php", "App.exe", "",
        ] { #expect(need("https://example.com/\(name)") == nil, "\(name)") }
        // The declared type is what Homebrew goes by, whatever the URL ends in.
        #expect(need("https://example.com/App.zip", type: "generic_unar") == .formula("unar"))
        #expect(need("https://example.com/App.7z", type: "naked") == nil)
    }

    @Test func theCatalogEntrySaysWhichUnpackerACaskNeeds() throws {
        let entries: [[String: Any]] = [
            ["token": "fonts", "version": "1", "url": "https://example.com/Fonts.7z"],
            ["token": "typed", "version": "1", "url": "https://example.com/a.zip", "container": ["type": "generic_unar"]],
            ["token": "nested", "version": "1", "url": "https://example.com/a.zip", "container": ["nested": "a/b.dmg"]],
            ["token": "odd", "version": "1", "url": "https://example.com/a.zip", "container": ["type": "zpaq"]],
            ["token": "air", "version": "1", "url": "https://example.com/a.air", "depends_on": ["cask": ["helper"]]],
            // Only this Mac's own download is a rar.
            [
                "token": "varied", "version": "1", "url": "https://example.com/a.dmg",
                "variations": ["arm64_sequoia": ["url": "https://example.com/a.rar"]],
            ],
            ["token": "plain", "version": "1", "url": "https://example.com/a.tar.xz", "container": NSNull()],
        ]
        let data = try JSONSerialization.data(withJSONObject: entries), mac = MacPlatform(major: 15, appleSilicon: true)
        let needs = Dictionary(uniqueKeysWithValues: try CaskCatalog.parseVersions(data, platform: mac).map { ($0.token, $0.needs) })
        #expect(needs["fonts"] == CaskNeeds(unpackers: ["p7zip"]))
        #expect(needs["typed"] == CaskNeeds(unpackers: ["unar"]))
        #expect(needs["nested"] == CaskNeeds())
        #expect(needs["odd"] == CaskNeeds(unknown: ["container type zpaq"]))
        #expect(needs["air"] == CaskNeeds(casks: ["adobe-air", "helper"]))
        #expect(needs["varied"] == CaskNeeds(unpackers: ["libarchive"]))
        #expect(needs["plain"] == CaskNeeds())
    }

    /// The declared type goes with the cask to the moment its download is judged: the main entry's, and this Mac's own
    /// when that says another.
    @Test func theCatalogEntrySaysWhichContainerTypesACaskDeclares() throws {
        let entries: [[String: Any]] = [
            ["token": "none", "version": "1", "url": "https://example.com/a.7z"],
            ["token": "typed", "version": "1", "container": ["type": "naked"]],
            ["token": "nested", "version": "1", "container": ["nested": "a/b.dmg"]],
            ["token": "same", "version": "1", "container": ["type": "zip"], "variations": ["arm64_sequoia": ["version": "2"]]],
            ["token": "varied", "version": "1", "variations": ["arm64_sequoia": ["container": ["type": "seven_zip"]]]],
            ["token": "number", "version": "1", "container": ["type": 7]],
        ]
        let data = try JSONSerialization.data(withJSONObject: entries), mac = MacPlatform(major: 15, appleSilicon: true)
        let all = Dictionary(uniqueKeysWithValues: try CaskCatalog.parseVersions(data, platform: mac).map { ($0.token, $0) })
        #expect(all["none"]?.containers == [nil] && all["nested"]?.containers == [nil])
        #expect(all["typed"]?.containers == ["naked"] && all["same"]?.containers == ["zip"])
        #expect(all["varied"]?.containers == [nil, "seven_zip"])
        #expect(all["number"]?.needs.unknown == ["container type"], "a type that is not a name is not passed over")
    }

    private func prefix() throws -> (Homebrew, URL) {
        let root = try tempDir()
        return (Homebrew(brew: root.appendingPathComponent("bin/brew")), root)
    }
    private func put(_ root: URL, _ path: String, _ text: String = "{}") throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    /// `Cask::Caskroom.cask_installed_caskfile`: the newest metadata folder holds the caskfile, or it is not installed.
    @Test func aCaskIsInstalledWhenHomebrewsCaskfileIsThere() throws {
        let (brew, root) = try prefix()
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        try put(root, "Caskroom/json/.metadata/1.0/20260101000000.000/Casks/json.json")
        try put(root, "Caskroom/ruby/.metadata/1.0/20260101000000.000/Casks/ruby.rb")
        try put(root, "Caskroom/internal/.metadata/1.0/20260101000000.000/Casks/internal.internal.json")
        // A folder a failed install left, a receipt alone, and a caskfile under another cask's name.
        try put(root, "Caskroom/halfway/1.0/App.app/x")
        try put(root, "Caskroom/receipt/.metadata/INSTALL_RECEIPT.json")
        try put(root, "Caskroom/other/.metadata/1.0/20260101000000.000/Casks/json.json")
        // Only the newest counts, by its timestamp, across versions.
        try put(root, "Caskroom/stale/.metadata/1.0/20260101000000.000/Casks/stale.json")
        try fm.createDirectory(
            at: root.appendingPathComponent("Caskroom/stale/.metadata/0.9/20270101000000.000/Casks"), withIntermediateDirectories: true)
        try put(root, "Caskroom/newer/.metadata/1.0/20260101000000.000/Casks/x")
        try put(root, "Caskroom/newer/.metadata/2.0/20270101000000.000/Casks/newer.json")
        // A link to another cask's folder is not a cask.
        try fm.createSymbolicLink(atPath: root.path + "/Caskroom/linked", withDestinationPath: root.path + "/Caskroom/json")
        #expect(brew.installedCasks() == ["json", "ruby", "internal", "newer"])
        #expect(brew.installedCaskfile("newer")?.hasSuffix(".metadata/2.0/20270101000000.000/Casks/newer.json") == true)
        #expect(brew.caskTap("receipt") == nil)
        try put(root, "Caskroom/json/.metadata/INSTALL_RECEIPT.json", #"{"source": {"tap": "acme/tools"}}"#)
        #expect(brew.caskTap("json") == "acme/tools" && brew.caskTap("absent") == nil)
    }

    /// The lock is never lifted, so a download that takes an unpacker formula stops, with the tool installed or not.
    @Test func aDownloadThatNeedsAToolStopsAlsoWhenTheToolIsThere() throws {
        let (brew, root) = try prefix()
        defer { try? FileManager.default.removeItem(at: root) }
        let rule = CaskOnly(homebrew: brew, systemRoot: root.path), sevenZip = file([0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C])
        #expect(rule.verdict("app", file(zip), declared: [nil]) == .go)
        #expect(rule.verdict("app", sevenZip, declared: [nil]) == .stop(CaskOnly.needsTool("app", "p7zip")))
        let air = file(text("application/vnd.adobe.air-application-installer-package+zip"), at: 59)
        guard case .stop(let why) = rule.verdict("app", air, declared: [nil]) else {
            Issue.record("an app nobody planned")
            return
        }
        #expect(why.contains("clm install adobe-air"))
        // Installed and linked, as Homebrew counts it.
        try put(root, "Cellar/p7zip/1.0/INSTALL_RECEIPT.json")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("opt"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: root.path + "/opt/p7zip", withDestinationPath: "../Cellar/p7zip/1.0")
        try put(root, "Caskroom/adobe-air/.metadata/1/2/Casks/adobe-air.json")
        #expect(rule.verdict("app", sevenZip, declared: [nil]) == .stop(CaskOnly.needsTool("app", "p7zip")))
        #expect(CaskOnly.needsTool("app", "p7zip").contains("already installed"))
        #expect(rule.verdict("app", air, declared: [nil]) == .go, "an app it needs is not a formula")
    }

    /// `UnpackStrategy.detect(path, type:)`: a declared type names the unpacker and the bytes are not asked; the bytes
    /// decide only where no type is declared.
    @Test func aDeclaredContainerTypeDecidesAndTheBytesOnlyWithoutOne() throws {
        let (brew, root) = try prefix()
        defer { try? FileManager.default.removeItem(at: root) }
        let rule = CaskOnly(homebrew: brew, systemRoot: root.path), sevenZip = file([0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C])
        // Homebrew leaves a `naked` download as it is, whatever it holds.
        #expect(rule.verdict("app", sevenZip, declared: ["naked"]) == .go)
        // A zip by its bytes, opened with unar because the cask says so.
        #expect(rule.verdict("app", file(zip), declared: ["generic_unar"]) == .stop(CaskOnly.needsTool("app", "unar")))
        #expect(rule.verdict("app", file(zip), declared: ["seven_zip"]) == .stop(CaskOnly.needsTool("app", "p7zip")))
        guard case .stop(let odd) = rule.verdict("app", file(zip), declared: ["zpaq"]) else {
            Issue.record("a type nobody knows")
            return
        }
        #expect(odd.contains("container type zpaq"))
        // With a type declared the file's tools are never run: one that gives no answer does not matter.
        let silent = DownloadedFile(name: "a", head: Data(xz), listsAsTar: { nil })
        #expect(rule.verdict("app", silent, declared: ["zip"]) == .go)
        #expect(rule.verdict("app", silent, declared: [nil]) == .stop(CaskOnly.unread("app")), "no answer in time: not read")
        // The main entry and this Mac's own say different things: both must pass.
        #expect(rule.verdict("app", sevenZip, declared: [nil, "naked"]) == .stop(CaskOnly.needsTool("app", "p7zip")))
        #expect(rule.verdict("app", file(zip), declared: [nil, "naked"]) == .go)
        #expect(rule.verdict("app", file(zip), declared: []) == .go && rule.verdict("app", sevenZip, declared: []) != .go)
    }

    @Test func whatAppearedIsToldApartFromTheJobsOwnCask() throws {
        let (brew, root) = try prefix()
        defer { try? FileManager.default.removeItem(at: root) }
        let rule = CaskOnly(homebrew: brew, systemRoot: root.path)
        try put(root, "Cellar/xz/5.8.1/x")
        try put(root, "Caskroom/figma/1.0/x")
        let before = rule.inventory()
        #expect(before == ["Cellar/xz", "Cellar/xz/5.8.1", "Caskroom/figma", "Caskroom/figma/1.0"])
        try put(root, "Caskroom/figma/2.0/x")
        try put(root, "Caskroom/notes/1.0/x")
        #expect(rule.unplanned(since: before, token: "figma") == ["the app notes"])
        #expect(rule.unplanned(since: before, token: "notes") == ["the app figma"])
        try put(root, "Cellar/p7zip/17.05/x")
        try put(root, "Cellar/xz/5.8.2/x")
        #expect(rule.unplanned(since: rule.inventory(), token: "notes").isEmpty)
        #expect(
            rule.unplanned(since: before, token: "notes") == ["the app figma", "the command line tool p7zip", "the command line tool xz"])
    }

    @Test func theLockAddsHomebrewsMainTapToWhatTheUserForbids() {
        #expect(CaskOnly.locked(["A": "b"]) == ["A": "b", "HOMEBREW_FORBIDDEN_TAPS": "homebrew/core"])
        #expect(
            CaskOnly.locked(["HOMEBREW_FORBIDDEN_TAPS": "acme/tools homebrew/core"])["HOMEBREW_FORBIDDEN_TAPS"]
                == "acme/tools homebrew/core")
    }

    /// With `mustBeFresh` the saved copy never stands in, however young it is.
    @Test func aCatalogThatMustBeFreshIsAskedForAndNeverTakenFromTheSavedCopy() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = URL(string: "https://formulae.brew.sh/api/cask.json")!,
            text: @Sendable (Data) -> String = { String(decoding: $0, as: UTF8.self) }
        struct Down: Error {}
        let fetcher = FakeFetcher([
            .success(.fresh(Data("one".utf8), etag: "a")), .success(.fresh(Data("two".utf8), etag: "b")), .success(.notModified),
            .failure(Down()), .failure(BrewError.badResponse(url: url.absoluteString, status: 503)),
            .success(.fresh(Data("not a catalog".utf8), etag: "c")),
        ])
        var cache = APICache(dir: dir, fetcher: fetcher)
        #expect(try await cache.get(url, key: "cask", decode: text) == "one")
        #expect(try await cache.get(url, key: "cask", decode: text) == "one", "young enough: not asked")
        cache.mustBeFresh = true
        #expect(try await cache.get(url, key: "cask", decode: text) == "two", "asked, though the copy is seconds old")
        #expect(try await cache.get(url, key: "cask", decode: text) == "two", "the server says it has not changed")
        #expect(fetcher.seenETags == [nil, "a", "b"])
        for _ in 0..<2 {
            await #expect(throws: NotFresh.self) { try await cache.get(url, key: "cask", decode: text) }
        }
        // An answer that is not a catalog is no answer.
        await #expect(throws: NotFresh.self) {
            try await cache.get(url, key: "cask") { data -> String in
                guard text(data) != "not a catalog" else { throw CocoaError(.propertyListReadCorrupt) }
                return text(data)
            }
        }
        cache.mustBeFresh = false
        #expect(try await cache.get(url, key: "cask", decode: text) == "two", "for looking, the saved copy still does")
    }

    /// The check `clm` asks about Homebrew runs `brew --prefix` with the environment it was handed, not the process's own.
    @Test func theStateCheckRunsWithTheEnvironmentItIsGiven() {
        let setup = HomebrewSetups.live(environment: ["HOME": "/x", "HOMEBREW_FORBIDDEN_CASKS": "evil"]) as? SystemHomebrewSetup
        #expect(setup?.baseEnvironment == ["HOME": "/x", "HOMEBREW_FORBIDDEN_CASKS": "evil"])
    }
}
