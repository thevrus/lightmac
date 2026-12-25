import Foundation

/// The rule `clm` runs Homebrew under: a job may put its own cask on the Mac, and nothing else. A queue that has it
///
/// 1. never runs a job for a formula;
/// 2. reads what Homebrew downloaded before Homebrew may open it, and stops when opening it takes an unpacker formula
///    (`Unpackers`), installed or not: the cask's declared `container type` decides, as in Homebrew, and the bytes when
///    it declares none;
/// 3. runs every step (the download, the question where the download is, and the step that changes the Mac) with
///    `homebrew/core` in `HOMEBREW_FORBIDDEN_TAPS`, so Homebrew itself refuses a cask with any formula to install
///    (`Cask::Installer#forbidden_tap_check`) and refuses to install one (`FormulaInstaller#forbidden_tap_check`),
///    whatever reason it finds that this code does not know. The lock is never lifted. Before each step it checks the
///    two things that would undo it (`lockProblem`): a `brew.env` file, which Homebrew reads over the environment it is
///    given, and a `homebrew/core` tap cloned from somewhere else, which Homebrew does not match by its name;
/// 4. lists the Cellar and the Caskroom before and after, and fails the job when anything else appeared, also when the
///    job was stopped.
///
/// Each one alone keeps a formula off the Mac in the cases it knows; the fourth tells the user when all three missed.
public struct CaskOnly: Sendable {
    public var homebrew: Homebrew
    /// Stands before `/etc/homebrew/brew.env`. Empty but in a test, which has a root of its own.
    public var systemRoot: String
    var read: @Sendable (String) -> DownloadedFile? = { DownloadedFile(path: $0) }

    public init(homebrew: Homebrew, systemRoot: String = "") { (self.homebrew, self.systemRoot) = (homebrew, systemRoot) }

    public static let toolLine = "clm never installs or updates a command line tool. Do that in Terminal with brew."

    /// Homebrew's own lock on every formula of its main tap, added to what the user already forbids.
    static func locked(_ environment: [String: String]) -> [String: String] {
        var env = environment
        let taps = (env["HOMEBREW_FORBIDDEN_TAPS"] ?? "").split(separator: " ").map(String.init)
        env["HOMEBREW_FORBIDDEN_TAPS"] = (taps.filter { $0 != "homebrew/core" } + ["homebrew/core"]).joined(separator: " ")
        return env
    }

    // MARK: The download

    /// Whether Homebrew may go on with what it downloaded for a cask.
    enum Verdict: Equatable {
        case go
        case stop(String)
    }

    static func unread(_ token: String) -> String {
        "clm could not read what Homebrew downloaded for \(token), and installs nothing it has not checked."
    }

    /// Asks Homebrew where it put the download (`brew --cache --cask`, which only prints) and reads the file itself.
    /// `declared`: what the catalog, as it is now, says of the cask's `container type` (see `verdict`). Nil when nobody
    /// said: then nothing is installed.
    func download(of token: String, declared: [String?]?, runner: BrewRunner) async throws -> Verdict {
        guard let declared else {
            return .stop("clm was not told what Homebrew's catalog says of \(token)'s download, and installs nothing it has not checked.")
        }
        let (status, output) = try await runner.capture(["--cache", "--cask", token])
        let path = String(decoding: output, as: UTF8.self).split(separator: "\n").last { $0.hasPrefix("/") }
        guard status == 0, let path, let file = read(String(path)) else { return .stop(Self.unread(token)) }
        return verdict(token, file, declared: declared)
    }

    /// `Cask::Download#primary_container` → `UnpackStrategy.detect(path, type: cask.container&.type)`: a declared type
    /// names the unpacker and the file is not looked at; with none, the first bytes decide, then the name.
    ///
    /// `declared` has one entry for each catalog entry that can be this Mac's (the main one, and its own variation): the
    /// type, or nil for none. Every one of them must pass, since Homebrew reads its own copy of the catalog.
    ///
    /// An unpacker that is a formula stops the job, installed or not: Homebrew runs with every formula of its main tap
    /// forbidden, and counts one that is already installed as forbidden too.
    func verdict(_ token: String, _ file: DownloadedFile, declared: [String?]) -> Verdict {
        var unpackers: [Unpacker] = []
        for type in declared.isEmpty ? [nil] : declared {
            if let type {
                guard let unpacker = Unpackers.named(type) else {
                    return .stop("\(token) declares a kind of download clm does not know (container type \(type)).")
                }
                unpackers.append(unpacker)
            } else {
                guard let unpacker = Unpackers.detect(file) else { return .stop(Self.unread(token)) }
                unpackers.append(unpacker)
            }
        }
        for unpacker in unpackers {
            switch unpacker.need {
            case nil: continue
            case .formula(let tool): return .stop(Self.needsTool(token, tool))
            case .cask(let app):
                guard homebrew.installedCasks().contains(app) else {
                    return .stop(
                        "To open \(token)'s download Homebrew would install the app \(app), which was not in the plan. "
                            + "Install it first with `clm install \(app)`.")
                }
            }
        }
        return .go
    }

    public static func needsTool(_ token: String, _ tool: String) -> String {
        "To open \(token)'s download Homebrew uses the command line tool \(tool). clm runs Homebrew with every command line "
            + "tool forbidden, one that is already installed too, so it does not install \(token). "
            + "Install \(token) in Terminal with brew (`brew install --cask \(token)`)."
    }

    // MARK: What would undo the lock

    /// Why Homebrew must not be run now, or nil: a `brew.env` file or the `homebrew/core` tap would undo the lock.
    /// `environment` is the one brew is about to get.
    public func lockProblem(environment: [String: String]) -> String? {
        envFileProblem(environment: environment) ?? coreTapProblem()
    }

    /// `HOMEBREW_*` settings that only make Homebrew refuse more, as its manpage and `env_config.rb` say them
    /// (Homebrew/brew 9e3fd98). `clm` passes these on from the user's environment, and a `brew.env` file may set them.
    ///
    /// - `HOMEBREW_FORBIDDEN_CASKS`, `_FORMULAE`, `_LICENSES`, `_TAPS`, `_CASK_ARTIFACTS`: lists of what Homebrew
    ///   refuses to install. `_OWNER` and `_OWNER_CONTACT` only word that refusal.
    /// - `HOMEBREW_FORBID_CASKS`: "refuse to install any casks".
    /// - `HOMEBREW_ALLOWED_TAPS`: "refuse to install … unless … in an official tap or in a tap on this list".
    /// - `HOMEBREW_NO_INSECURE_REDIRECT`: no redirect from HTTPS to plain HTTP.
    /// - `HOMEBREW_CASK_OPTS_REQUIRE_SHA`: "require all casks to have a checksum". Disabled in favour of
    ///   `HOMEBREW_CASK_OPTS`, which clm does not pass on, but still read by `EnvConfig.cask_opts_require_sha?`.
    /// - `HOMEBREW_REQUIRE_TAP_TRUST`: require `brew trust` for other taps; now the default.
    /// - `HOMEBREW_FORBID_PACKAGES_FROM_PATHS`: "No-op. Loading formulae and casks from paths is always disabled."
    public static let restrictOnly: Set<String> = [
        "HOMEBREW_FORBIDDEN_CASKS", "HOMEBREW_FORBIDDEN_FORMULAE", "HOMEBREW_FORBIDDEN_LICENSES", "HOMEBREW_FORBIDDEN_TAPS",
        "HOMEBREW_FORBIDDEN_OWNER", "HOMEBREW_FORBIDDEN_OWNER_CONTACT", "HOMEBREW_NO_INSECURE_REDIRECT",
        "HOMEBREW_FORBID_CASKS", "HOMEBREW_ALLOWED_TAPS", "HOMEBREW_FORBIDDEN_CASK_ARTIFACTS", "HOMEBREW_CASK_OPTS_REQUIRE_SHA",
        "HOMEBREW_REQUIRE_TAP_TRUST", "HOMEBREW_FORBID_PACKAGES_FROM_PATHS",
    ]

    /// `base` without the `HOMEBREW_*` settings clm does not pass on: only those in `restrictOnly` stay. Every other one
    /// is left out of what clm runs: some change where a download or the catalog comes from (`HOMEBREW_API_DOMAIN`,
    /// `HOMEBREW_ARTIFACT_DOMAIN`, `HOMEBREW_BOTTLE_DOMAIN`), how an app is put in place (`HOMEBREW_CASK_OPTS`), which
    /// programs fetch it (`HOMEBREW_CURL_PATH`, `HOMEBREW_CURLRC`) or what is checked (`HOMEBREW_NO_INSTALL_FROM_API`),
    /// and the plan the user agreed to showed none of that.
    public static func passedEnvironment(_ base: [String: String]) -> [String: String] {
        base.filter { !$0.key.hasPrefix("HOMEBREW_") || restrictOnly.contains($0.key) }
    }

    /// Settings a `brew.env` file may repeat with the value brew gets from this code anyway. Not
    /// `HOMEBREW_FORCE_API_AUTO_UPDATE`: the step that changes the Mac runs without it, so that it installs the
    /// version that was downloaded and read.
    static let sameAsOurs: [String: String] = Homebrew.fixedEnvironment.merging(AppUpdater.extraEnvironment) { a, _ in a }
        .merging(["HOMEBREW_NO_EMOJI": "1"]) { a, _ in a }.filter { $0.key != "HOMEBREW_FORCE_API_AUTO_UPDATE" }

    /// One variable a `brew.env` file sets, as `bin/brew` exports it: `NAME=value`, or `NAME+=value`, which bash's
    /// `export` appends.
    struct EnvSetting: Equatable {
        var name: String
        var adds = false
        var value: String
    }

    /// The lines of a `brew.env` file that `bin/brew` exports (`export_homebrew_env_file`, Homebrew/brew 9e3fd98
    /// bin/brew:128): read with `read -r`, so spaces and tabs around a line are dropped; only `HOMEBREW_*`,
    /// `SUDO_ASKPASS` and the lower-case proxies; never the five variables bin/brew sets itself, nor
    /// `HOMEBREW_EXPERIMENTAL_RUST_FRONTEND`. A bare `NAME` exports what is already set and changes nothing.
    ///
    /// Nil for a line this cannot tell from one that sets something. Stricter than bash in two places, both towards
    /// refusing: a last line without a newline counts (`read` drops it), and so does anything after a valid name.
    static func settings(in text: String) -> [EnvSetting]? {
        var out: [EnvSetting] = []
        let fixed = ["HOMEBREW_BREW_FILE", "HOMEBREW_PREFIX", "HOMEBREW_REPOSITORY", "HOMEBREW_LIBRARY", "HOMEBREW_USER_CONFIG_HOME"]
        // bash drops NUL bytes from what `read` reads.
        // Split on the newline byte, as bash does: Swift reads `\r\n` as one character, which would hide every line
        // of a file with Windows line endings. A `\r` left at the end of a value stays in it, as bash keeps it.
        for raw in lines(text.replacingOccurrences(of: "\0", with: ""), omittingEmpty: true) {
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
            guard line.prefixMatch(of: /HOMEBREW_|SUDO_ASKPASS=|(all|no|ftp|https?)_proxy=/) != nil else { continue }
            if fixed.contains(where: { line == $0 || line.hasPrefix($0 + "=") }) { continue }
            if line.hasPrefix("HOMEBREW_EXPERIMENTAL_RUST_FRONTEND=") { continue }
            let name = String(line.prefix { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") })
            let rest = line.dropFirst(name.count)
            if rest.isEmpty { continue }
            if rest.hasPrefix("+=") {
                out.append(EnvSetting(name: name, adds: true, value: String(rest.dropFirst(2))))
            } else if rest.hasPrefix("=") {
                out.append(EnvSetting(name: name, value: String(rest.dropFirst())))
            } else {
                return nil
            }
        }
        return out
    }

    /// The `brew.env` files `bin/brew` reads, in its order (bin/brew:156-176): the system's, the prefix's, the user's.
    /// The user's is under `XDG_CONFIG_HOME`, else `HOMEBREW_XDG_CONFIG_HOME`, else `~/.homebrew`, each as brew will
    /// see it. bin/brew takes the prefix from where its file really is, so that folder is asked as well as the stated one.
    func envFiles(environment: [String: String]) -> [String] {
        var files = [systemRoot + "/etc/homebrew/brew.env"]
        let physical = homebrew.brew.deletingLastPathComponent().resolvingSymlinksInPath().deletingLastPathComponent()
        files += [homebrew.prefix, physical].map { $0.appendingPathComponent("etc/homebrew/brew.env").path }
        let config = [environment["XDG_CONFIG_HOME"], environment["HOMEBREW_XDG_CONFIG_HOME"]].compactMap { $0 }.first { !$0.isEmpty }
        files.append(config.map { $0 + "/homebrew/brew.env" } ?? (environment["HOME"] ?? "") + "/.homebrew/brew.env")
        var seen: Set<String> = []
        return files.filter { seen.insert($0).inserted }
    }

    /// Homebrew reads its `brew.env` files itself and exports what they set over the environment it was given, so one of
    /// them can take `homebrew/core` out of `HOMEBREW_FORBIDDEN_TAPS`, or bring back a setting clm keeps out
    /// (`HOMEBREW_CASK_OPTS`, `HOMEBREW_API_DOMAIN`, …). Any file that does stops the job, whichever of them Homebrew
    /// would read last.
    func envFileProblem(environment: [String: String]) -> String? {
        let fm = FileManager.default
        for path in envFiles(environment: environment) {
            var isFolder: ObjCBool = false
            // bin/brew skips a file it cannot read, and reads nothing from a folder.
            guard fm.fileExists(atPath: path, isDirectory: &isFolder), !isFolder.boolValue, fm.isReadableFile(atPath: path) else {
                continue
            }
            let unread = "clm could not read Homebrew's settings file \(path), which Homebrew reads before it installs anything. "
            let size = (try? fm.attributesOfItem(atPath: path))?[.size] as? Int ?? .max
            guard size <= 1 << 20, let data = fm.contents(atPath: path),
                let settings = Self.settings(in: String(decoding: data, as: UTF8.self))
            else { return unread + Self.envAdvice }
            for s in settings {
                if s.name == "HOMEBREW_FORBIDDEN_TAPS" {
                    // As Homebrew splits the list (`String#split`), and by the name it knows its main tap by.
                    let taps = s.value.split(whereSeparator: { " \t\n\r\u{0B}\u{0C}".contains($0) }).map { $0.lowercased() }
                    if s.adds || !taps.contains("homebrew/core") {
                        return "Homebrew's settings file \(path) sets HOMEBREW_FORBIDDEN_TAPS without homebrew/core, and Homebrew "
                            + "reads that file over what clm tells it. clm installs apps only with Homebrew's command line tools "
                            + "forbidden. " + Self.envAdvice
                    }
                    continue
                }
                if !s.name.hasPrefix("HOMEBREW_"), s.name != "SUDO_ASKPASS" { continue }
                if Self.restrictOnly.contains(s.name) || (!s.adds && Self.sameAsOurs[s.name] == s.value) { continue }
                return "Homebrew's settings file \(path) sets \(s.name), which clm does not run Homebrew with: it can change what "
                    + "is installed, from where or how, and the plan showed none of that. " + Self.envAdvice
            }
        }
        return nil
    }

    static let envAdvice = "Take that line out, or install the app in Terminal with brew."

    /// Where `Library/Taps` can be: `bin/brew` takes Homebrew's repository from where its own file is, following one
    /// link (bin/brew:83-99). The stated prefix, that, and the file with every link followed.
    func repositories() -> [URL] {
        let brew = homebrew.brew, folder = brew.deletingLastPathComponent().resolvingSymlinksInPath()
        var all = [homebrew.prefix, brew.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()]
        if let to = try? FileManager.default.destinationOfSymbolicLink(atPath: folder.appendingPathComponent(brew.lastPathComponent).path) {
            let target = URL(fileURLWithPath: to, relativeTo: folder).deletingLastPathComponent().resolvingSymlinksInPath()
            all.append(target.deletingLastPathComponent())
        }
        var seen: Set<String> = []
        return all.map(\.standardizedFileURL).filter { seen.insert($0.path).inserted }
    }

    static let coreRemote = "https://github.com/homebrew/homebrew-core"

    /// `Tap#matches_reference?` (Homebrew/brew 9e3fd98, tap.rb:1022): the name `homebrew/core` in
    /// `HOMEBREW_FORBIDDEN_TAPS` matches the tap only while its Git origin is the default GitHub one. A clone from a
    /// mirror must be named by its URL, so the lock would not hold. Such a tap stops the job, and so does one whose
    /// origin this cannot read the way Homebrew does: that is safer than naming the mirror.
    ///
    /// No tap folder (Homebrew reads its formulae from the API) and a folder that is not a Git checkout are matched by
    /// name, and pass.
    func coreTapProblem() -> String? {
        let fm = FileManager.default
        for repository in repositories() {
            let tap = repository.appendingPathComponent("Library/Taps/homebrew/homebrew-core").path
            var isFolder: ObjCBool = false
            guard fm.fileExists(atPath: tap, isDirectory: &isFolder), isFolder.boolValue else { continue }
            // Any `.git`, also a file or a dead link: Homebrew then asks Git.
            guard (try? fm.attributesOfItem(atPath: tap + "/.git")) != nil else { continue }
            let origin = fm.contents(atPath: tap + "/.git/config").flatMap { Self.originURL(config: String(decoding: $0, as: UTF8.self)) }
            guard let origin else {
                return "clm could not tell where Homebrew's tap of command line tools (\(tap)) was copied from. "
                    + "Only for a copy from GitHub does Homebrew's lock on command line tools hold, so clm installs nothing. "
                    + "Install the app in Terminal with brew."
            }
            guard Self.normalized(origin) == Self.coreRemote else {
                return "Homebrew's tap of command line tools (\(tap)) is a copy from \(origin), not from GitHub. "
                    + "Homebrew's lock on command line tools does not hold for such a copy, so clm installs nothing. "
                    + "Install the app in Terminal with brew."
            }
        }
        return nil
    }

    /// Lines split on the newline byte only, never on Swift's `\r\n` character.
    static func lines(_ text: String, omittingEmpty: Bool) -> [String] {
        text.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: omittingEmpty).map { String(String.UnicodeScalarView($0)) }
    }

    /// `GitRepository#origin_url_from_config` (git_repository.rb:148): the one `url` of `[remote "origin"]` in
    /// `.git/config`. Nil where Homebrew gives up and asks Git instead: an include, a section header written another
    /// way, no `url` or more than one, a value with quotes, comments or escapes.
    static func originURL(config: String) -> String? {
        var urls: [String] = [], inOrigin = false
        for raw in lines(config, omittingEmpty: false) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.lowercased().hasPrefix("[include") { return nil }
            if line.hasPrefix("[") {
                inOrigin = line == #"[remote "origin"]"#
                continue
            }
            guard inOrigin, !line.isEmpty, !line.hasPrefix("#"), !line.hasPrefix(";"), let eq = line.firstIndex(of: "=") else { continue }
            guard line[..<eq].trimmingCharacters(in: .whitespaces).lowercased() == "url" else { continue }
            urls.append(line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces))
        }
        guard urls.count == 1, let url = urls.first, !url.isEmpty, !url.contains(where: { "\"#;\\".contains($0) }) else { return nil }
        return url
    }

    /// `Tap.normalize_remote` (tap.rb:172) for a GitHub remote: any scheme and user, or `user@github.com:`, is the same
    /// repository, and so are a trailing `/` and `.git`.
    static func normalized(_ remote: String) -> String {
        var r = remote.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let prefix = r.prefixMatch(of: /[a-z][a-z0-9+.\-]*:\/\/(?:[^@\/]+@)?github\.com\/|(?:[^@\/]+@)?github\.com:/) else {
            return r
        }
        r = "https://github.com/" + r[prefix.range.upperBound...]
        while r.hasSuffix("/") { r.removeLast() }
        if r.hasSuffix(".git") { r.removeLast(4) }
        return r
    }

    // MARK: What is on the Mac

    /// What is in the Cellar and the Caskroom, two levels deep: `Cellar/xz` and `Cellar/xz/5.8.1`.
    func inventory() -> Set<String> {
        let fm = FileManager.default
        var all: Set<String> = []
        for room in ["Cellar", "Caskroom"] {
            let dir = homebrew.prefix.appendingPathComponent(room).path
            for name in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where !name.hasPrefix(".") {
                all.insert("\(room)/\(name)")
                for version in (try? fm.contentsOfDirectory(atPath: "\(dir)/\(name)")) ?? [] where !version.hasPrefix(".") {
                    all.insert("\(room)/\(name)/\(version)")
                }
            }
        }
        return all
    }

    /// What Homebrew put there since `before` that is not the job's own cask, in words: a formula, another cask, or a
    /// new version of either.
    func unplanned(since before: Set<String>, token: String) -> [String] {
        let new = inventory().subtracting(before).map { $0.split(separator: "/").map(String.init) }
        let names = new.filter { !($0[0] == "Caskroom" && $0[1] == token) }.map {
            ($0[0] == "Cellar" ? "the command line tool " : "the app ") + $0[1]
        }
        return Set(names).sorted()
    }

    static func breach(_ what: [String]) -> String {
        "Homebrew also installed \(what.joined(separator: ", ")), which was not in the plan and nobody agreed to. "
            + "clm has stopped and removed nothing: look at it, and remove it yourself with `brew uninstall` if you do not want it."
    }
}
