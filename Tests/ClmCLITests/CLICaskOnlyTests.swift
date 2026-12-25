import Foundation
import Testing

@testable import CleanKit

/// `clm install` and `clm updates install` put a cask on the Mac and never a formula, against the stand-in brew: what the
/// catalog says, what the downloaded bytes say, what Homebrew is told, and what is found on the Mac afterwards.
@Suite struct CLICaskOnlyTests {
    private func ready() throws -> (CLIFixture, FakeBrew) {
        let fx = try CLIFixture()
        return (fx, try FakeBrew(fx))
    }
    static let both = [["install", "notes"], ["updates", "install", "figma"]]
    static func file(_ name: String) -> [String: Any] { ["url": "https://example.com/files/\(name)?v=1"] }

    /// Homebrew installs an unpacker for these, and `depends_on` never says so (Homebrew/brew unpack_strategy/*.rb).
    @Test func anAppWhoseDownloadNeedsAnUnpackerIsRefused() throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let needy = [
            ("seven", "Fonts.7z", "p7zip"), ("stuffed", "Old.sit", "unar"), ("rare", "App.rar", "libarchive"),
            ("cabinet", "App.cab", "cabextract"), ("lharc", "App.lha", "lha"), ("lzipped", "App.lz", "lzip"), ("bare", "App.xz", "xz"),
            ("zstandard", "App.zst", "zstd"), ("bzipped", "App.bz2", "bzip2"),
        ]
        var versions = ["tarball": "1.0", "typed": "1.0", "odd": "1.0", "airy": "1.0", "notes": "2.0"]
        var more: [String: [String: Any]] = [
            // A tar is opened by tar itself, whatever it is packed with.
            "tarball": Self.file("App.tar.xz"),
            // The declared type is what Homebrew goes by, not the name.
            "typed": Self.file("App.zip").merging(["container": ["type": "generic_unar"]]) { $1 },
            "odd": Self.file("App.zip").merging(["container": ["type": "zpaq"]]) { $1 },
            "airy": Self.file("App.air"),
        ]
        for (token, name, _) in needy {
            versions[token] = "1.0"
            more[token] = Self.file(name)
        }
        try brew.catalog(versions, more: more)
        for (token, words) in needy.map({ ($0.0, $0.2) }) + [("typed", "unar"), ("odd", "container type zpaq"), ("airy", "adobe-air")] {
            let bare = try brew.run(["install", token, "--json"])
            #expect(bare.failedCleanly(2, "refused") && bare.err.contains(words), "\(token): \(bare.err)")
            let shown = try brew.run(["install", token, "notes", "--dry-run", "--json"])
            #expect(shown.ids("subjects") == ["notes"] && shown.reasons("refused").contains(words), "\(token): \(shown.out)")
        }
        #expect(try brew.run(["install", "seven", "--json"]).err.contains("command line tool p7zip"))
        #expect((try brew.plan(["install", "tarball"]).plan["refused"] as? [Any])?.isEmpty == true)

        // A tool that is already installed and linked changes nothing: Homebrew runs with its command line tools
        // forbidden, and counts an installed one as forbidden too.
        try brew.formula("p7zip")
        try brew.put("Cellar/unar/1.0/INSTALL_RECEIPT.json", "{}")
        let later = try brew.run(["install", "seven", "stuffed", "--dry-run", "--json"])
        #expect(later.ids("subjects").isEmpty, "\(later.out)")
        for words in ["p7zip", "unar", "already installed", "brew install --cask seven"] {
            #expect(later.reasons("refused").contains(words), "\(words): \(later.out)")
        }
        // The plan says what clm does not install, and which settings it cannot keep out.
        let notes = (later.json as? [String: Any])?["notes"] as? [String] ?? []
        #expect(notes.contains { $0.contains("never a command line tool") } && notes.contains { $0.contains("brew.env") })
        #expect(brew.changes.isEmpty)
    }

    /// The catalog said a zip, or said nothing; what Homebrew downloaded is a 7z archive. It is read before Homebrew may
    /// open it.
    @Test(arguments: both) func theDownloadedBytesDecideNotTheCatalog(_ args: [String]) throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let token = args.last!, step = args[0] == "install" ? "install" : "upgrade"
        try brew.download(token, FakeBrew.sevenZip)
        let r = try brew.apply(args, try brew.plan(args).id)
        #expect(r.failedCleanly(1, "error") && r.ids("failed") == [token], "\(r.out)")
        #expect(r.reasons("failed").contains("command line tool p7zip"), "\(r.out)")
        #expect(brew.changes == ["fetch --cask \(token)"], "the download, and nothing that changes the Mac")
        #expect(!FileManager.default.fileExists(atPath: brew.root.appendingPathComponent("Cellar").path))

        // With p7zip installed and linked it is the same: the lock is never lifted for a job.
        try brew.formula("p7zip")
        let again = try brew.apply(args, try brew.plan(args).id)
        #expect(again.failedCleanly(1, "error") && again.reasons("failed").contains("already installed"), "\(again.out)")
        #expect(brew.changes == ["fetch --cask \(token)", "fetch --cask \(token)"])
        #expect(!FileManager.default.fileExists(atPath: brew.root.appendingPathComponent("env-" + step).path))
    }

    /// `UnpackStrategy.detect(path, type:)`: a cask that declares its container type is opened by that type, whatever
    /// the file is. The catalog asked for at the yes is where the type comes from.
    @Test(arguments: both) func aDeclaredContainerTypeDecidesNotTheBytes(_ args: [String]) throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let token = args.last!, step = args[0] == "install" ? "install" : "upgrade"
        try brew.catalog(FakeBrew.apps, more: [token: ["container": ["type": "naked"]]])
        // Homebrew leaves a `naked` download as it is: no unpacker, though the bytes are a 7z archive's.
        try brew.download(token, FakeBrew.sevenZip)
        let done = try brew.apply(args, try brew.plan(args).id)
        #expect(done.status == 0 && done.ids("done") == [token], "\(done.out) \(done.err)")
        #expect(brew.changes == ["fetch --cask \(token)", "\(step) --cask \(token)"])
        // Planned as a zip; by the yes the cask says it is opened with unar. The file is a zip all along.
        let other = token == "notes" ? ["install", "firefox"] : args
        if token != "notes" { try brew.put("../Applications/Figma.app/Contents/Info.plist", FakeBrew.plist("1.0")) }
        try brew.catalog(FakeBrew.apps)
        let id = try brew.plan(other).id
        try brew.catalog(FakeBrew.apps, more: [other.last!: ["container": ["type": "generic_unar"]]], keepSaved: true)
        let r = try brew.apply(other, id)
        #expect(r.failedCleanly(1, "error") && r.reasons("failed").contains("command line tool unar"), "\(r.out)")
        #expect(brew.changes.count == 2, "nothing more was asked of brew: \(brew.changes)")
    }

    static let envFiles = ["../etc/homebrew/brew.env", "etc/homebrew/brew.env", "../.homebrew/brew.env"]

    /// Homebrew reads its `brew.env` files itself, over the environment clm gives it (bin/brew:128-176): the system's,
    /// the prefix's and the user's. One that takes `homebrew/core` out of the forbidden taps, or sets what clm keeps
    /// out, and there is no plan and nothing is installed; the plan made before is not spent on it.
    @Test(arguments: both, envFiles) func aBrewEnvFileThatWouldUndoTheLockIsRefused(_ args: [String], _ file: String) throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        // What only forbids more, and what clm sets anyway, is fine there.
        try brew.put(
            file, "# mine\nHOMEBREW_NO_ANALYTICS=1\nHOMEBREW_FORBIDDEN_TAPS=homebrew/core acme/tools\nHOMEBREW_FORBIDDEN_CASKS=evil\n")
        let id = try brew.plan(args).id
        for (line, words) in [
            ("HOMEBREW_FORBIDDEN_TAPS=acme/tools", "HOMEBREW_FORBIDDEN_TAPS without homebrew/core"),
            ("HOMEBREW_CASK_OPTS=--appdir=/tmp/elsewhere", "HOMEBREW_CASK_OPTS"),
            ("HOMEBREW_API_DOMAIN=https://mirror.example", "HOMEBREW_API_DOMAIN"),
        ] {
            try brew.put(file, "HOMEBREW_NO_ANALYTICS=1\n\(line)\n")
            for r in [try brew.run(args + ["--dry-run", "--json"]), try brew.run(args + ["--json"]), try brew.apply(args, id)] {
                #expect(r.failedCleanly(2, "refused") && r.err.contains(words) && r.err.contains("brew.env"), "\(line): \(r.err)")
                #expect(r.err.contains("Nothing changed"))
            }
        }
        #expect(brew.changes.isEmpty)
        try brew.take(file)
        let done = try brew.apply(args, id)
        #expect(done.status == 0 && done.ids("done") == [args.last!], "the plan was not spent: \(done.out) \(done.err)")
    }

    /// `Tap#matches_reference?` (tap.rb:1022): the name `homebrew/core` in the forbidden taps matches the tap only on
    /// its default GitHub remote. With that tap cloned from a mirror the lock would not hold, so nothing is installed.
    @Test(arguments: both) func aCoreTapClonedFromAMirrorIsRefused(_ args: [String]) throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let config = "Library/Taps/homebrew/homebrew-core/.git/config"
        func origin(_ url: String) -> String { "[core]\n\tbare = false\n[remote \"origin\"]\n\turl = \(url)\n" }
        try brew.put(config, origin("https://github.com/Homebrew/homebrew-core"))
        let id = try brew.plan(args).id
        try brew.put(config, origin("https://mirrors.example.edu/git/homebrew-core.git"))
        for r in [try brew.run(args + ["--dry-run", "--json"]), try brew.apply(args, id)] {
            #expect(
                r.failedCleanly(2, "refused") && r.err.contains("is a copy from https://mirrors.example.edu/git/homebrew-core.git"),
                "\(r.err)")
        }
        #expect(brew.changes.isEmpty)
        try brew.put(config, origin("git@github.com:Homebrew/homebrew-core.git"))
        #expect(try brew.apply(args, id).status == 0)
    }

    @Test(arguments: both) func aDownloadThatCannotBeReadIsNotInstalled(_ args: [String]) throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let token = args.last!, id = try brew.plan(args).id
        // Homebrew does not say where the file is.
        try brew.put("bin/brew", FakeBrew.script.replacingOccurrences(of: #"echo "$root/downloads/$3""#, with: "echo Warning"))
        let r = try brew.apply(args, id)
        #expect(r.failedCleanly(1, "error") && r.reasons("failed").contains("could not read what Homebrew downloaded"), "\(r.out)")
        #expect(brew.changes == ["fetch --cask \(token)"])
    }

    /// Homebrew itself is told to refuse every formula of its main tap, on top of what the user forbids, in every step:
    /// the download and the question where it is load the cask as the install does.
    @Test(arguments: both) func everyStepRunsWithHomebrewsFormulaeForbidden(_ args: [String]) throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        #expect(try brew.apply(args, try brew.plan(args).id, env: ["HOMEBREW_FORBIDDEN_TAPS": "acme/tools"]).status == 0)
        for step in ["fetch", "--cache", args[0] == "install" ? "install" : "upgrade"] {
            #expect(
                try brew.environment(step).split(separator: "\n").contains("HOMEBREW_FORBIDDEN_TAPS=acme/tools homebrew/core"), "\(step)")
        }
    }

    /// The last line of defence: whatever the reason, something that was not in the plan is on the Mac. It is said, it is
    /// left where it is, and nothing more is started.
    @Test(arguments: ["Cellar/unar/1.7", "Caskroom/helper/1.0"]) func whatHomebrewInstalledUnaskedIsReportedAndStopsTheRest(
        _ extra: String
    ) throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let args = ["install", "firefox", "notes"], id = try brew.plan(args).id
        try brew.put(
            "bin/brew",
            FakeBrew.script.replacingOccurrences(of: #"put_cask "$3" ;;"#, with: #"put_cask "$3"; mkdir -p "$root/\#(extra)" ;;"#))
        let r = try brew.apply(args, id)
        let name = extra.split(separator: "/")[1], kind = extra.hasPrefix("Cellar") ? "the command line tool" : "the app"
        #expect(r.failedCleanly(1, "error") && r.ids("failed") == ["firefox", "notes"] && r.ids("done").isEmpty, "\(r.out)")
        let why = (r.json as? [String: Any])?["failed"] as? [[String: String]] ?? []
        #expect(why.first?["reason"]?.contains("Homebrew also installed \(kind) \(name), which was not in the plan") == true, "\(why)")
        #expect(why.first?["reason"]?.contains("removed nothing") == true && why.last?["reason"]?.hasPrefix("Not started.") == true)
        #expect(brew.changes == ["fetch --cask firefox", "install --cask firefox"])
        #expect(FileManager.default.fileExists(atPath: brew.root.appendingPathComponent(extra).path), "never removed for the user")
    }

    /// Between the plan and the yes the catalog is asked for again. A copy saved minutes ago is not enough to install by.
    @Test(arguments: both) func withoutTheCatalogAsItIsNowNothingIsInstalled(_ args: [String]) throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let id = try brew.plan(args).id
        try brew.offline()
        #expect(fx.exists(brew.root.appendingPathComponent(FakeBrew.saved)), "the saved copy is there, and young")
        #expect(try brew.run(args + ["--dry-run", "--json"]).status == 0, "enough to look and to plan")
        let r = try brew.apply(args, id)
        #expect(r.failedCleanly(1, "error") && r.err.contains("could not be read") && r.err.contains("Nothing changed"), "\(r.err)")
        #expect(brew.changes.isEmpty)
        // An answer that is not a catalog is no answer either.
        try brew.put(FakeBrew.server, "<html>Sign in to this network</html>")
        #expect(try brew.apply(args, id).failedCleanly(1, "error"))
        #expect(brew.changes.isEmpty)
        // The plan was not spent on it.
        try brew.catalog(FakeBrew.apps, keepSaved: true)
        let done = try brew.apply(args, id)
        #expect(done.status == 0 && done.ids("done") == [args.last!], "\(done.out) \(done.err)")
    }

    /// The catalog is Homebrew's own. A cask of the same name from another tap can need anything.
    @Test func anAppFromAnotherTapIsNotUpdated() throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let args = ["updates", "install", "figma"], receipt = "Caskroom/figma/.metadata/INSTALL_RECEIPT.json"
        let own = #"{"source": {"tap": "homebrew/cask", "version": "1.0"}}"#
        for (text, words) in [
            (#"{"source": {"tap": "acme/tools", "version": "1.0"}}"#, "the tap acme/tools"),
            (#"{"source": {"version": "1.0"}}"#, "does not name"),
            ("not json", "does not name"),
        ] {
            try brew.put(receipt, text)
            let shown = try brew.run(args + ["--dry-run", "--json"])
            #expect(shown.status == 0 && shown.ids("subjects").isEmpty, "\(shown.out)")
            #expect(shown.reasons("refused").contains(words) && shown.reasons("refused").contains("not from Homebrew's own catalog"))
            #expect(try brew.run(args + ["--json"]).failedCleanly(2, "refused"))
        }
        // Reinstalled from a tap after the plan was shown.
        try brew.put(receipt, own)
        let id = try brew.plan(args).id
        try brew.put(receipt, #"{"source": {"tap": "acme/tools", "version": "1.0"}}"#)
        let r = try brew.apply(args, id)
        #expect(r.failedCleanly(1, "error") && r.reasons("failed").contains("acme/tools"), "\(r.out)")
        #expect(brew.changes.isEmpty)
    }

    /// Homebrew's own test: the caskfile it keeps. A folder in the Caskroom alone is what a failed install leaves.
    @Test func installedMeansHomebrewKeptTheCaskfile() throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        try brew.put("Caskroom/notes/2.0/Notes.app/x")
        let plan = try brew.run(["install", "notes", "--dry-run", "--json"])
        #expect(plan.ids("subjects") == ["notes"], "not taken for installed: \(plan.out)")
        #expect((try brew.run(["store", "info", "notes", "--json"]).json as? [String: Any])?["installed"] as? Bool == false)
        // `brew upgrade` on a cask Homebrew does not count as installed would be an install. The list of updates goes
        // by the same test, so there is no update to ask for.
        try brew.take("Caskroom/figma/.metadata/1.0")
        let update = try brew.run(["updates", "install", "figma", "--dry-run", "--json"])
        #expect(update.failedCleanly(1, "error") && update.err.contains("No update found for \\\"figma\\\""), "\(update.err)")
        let listed = try brew.run(["updates", "--json"])
        #expect(
            listed.status == 0 && !listed.out.contains(#""token":"figma""#) && !listed.out.contains(#""token" : "figma""#), "\(listed.out)")
        #expect(brew.changes.isEmpty)
    }

    /// Reading Homebrew's state runs brew too, and with the same environment as everything else.
    @Test func readingHomebrewsStateKeepsTheUsersSettingsOut() throws {
        let (fx, brew) = try ready()
        defer { fx.remove() }
        let mine = [
            "HOMEBREW_CASK_OPTS": "--appdir=/tmp/elsewhere", "HOMEBREW_API_DOMAIN": "https://mirror.example", "HOMEBREW_DEVELOPER": "1",
            "HOMEBREW_FORBIDDEN_CASKS": "evil",
        ]
        let r = try brew.run(["updates", "--homebrew", "--json"], env: mine)
        #expect(r.status == 0 && (r.json as? [String: Any])?["casks"] as? Int == 0, "\(r.err)")
        for step in ["--version", "info", "outdated", "cleanup"] {
            let env = try brew.environment(step)
            #expect(
                !env.contains("HOMEBREW_CASK_OPTS") && !env.contains("mirror.example") && !env.contains("HOMEBREW_DEVELOPER"), "\(step)")
            #expect(env.contains("HOMEBREW_FORBIDDEN_CASKS=evil"), "\(step)")
        }
        #expect(brew.changes.allSatisfy { ["--version", "info", "cleanup -n"].contains(where: $0.hasPrefix) }, "\(brew.changes)")
    }

    /// The rules above hold because one file hands out Homebrew. Another file that builds its own runner, cache or
    /// environment would be outside them.
    @Test func onlyOneFileOfClmReachesHomebrew() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/clm")
            .standardizedFileURL
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".swift") }
        try #require(files.contains("Brew.swift") && files.count >= 15)
        let direct = [
            "HomebrewSetups", "HomebrewUpkeep.read", "HomebrewInstaller(", "AppUpdater(", "AppUpdates(", "BrewServicesControl.live",
            "Homebrew.locate", "Homebrew(brew:", "BrewRunner(", "BrewQueue(", "APICache(", "URLSessionFetcher", "CLM_BREW_PATH",
            "HOMEBREW_",
        ]
        for name in files where name != "Brew.swift" {
            let text = try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
            for word in direct { #expect(!text.contains(word), "\(name) uses \(word): go through Brew.swift") }
        }
        // The variable that names a stand-in brew is read only in a debug build.
        var debug = 0, read = 0
        for line in try String(contentsOf: dir.appendingPathComponent("Brew.swift"), encoding: .utf8).split(separator: "\n") {
            let code = line.trimmingCharacters(in: .whitespaces)
            if code.hasPrefix("#if DEBUG") { debug += 1 } else if code.hasPrefix("#else") || code.hasPrefix("#endif") { debug = 0 }
            if !code.hasPrefix("//"), code.contains(#""CLM_BREW_PATH""#) {
                read += 1
                #expect(debug == 1, "\(code)")
            }
        }
        #expect(read == 1)
    }
}
