import Darwin
import Foundation

public enum Paths {
    /// The user's home folder. `CLM_HOME` overrides it so tests and the smoke run never read the real one.
    /// A `CLM_HOME` that names no folder stops the program: a script that lost a variable must not get the real home.
    /// Read once: `CLM_HOME` is set when the process starts and never changes under it, and reading the environment
    /// copies all of it, which a list paid for on every row (`tilde`).
    public static var home: String { resolvedHome }

    private static let resolvedHome: String = {
        guard let h = ProcessInfo.processInfo.environment["CLM_HOME"] else { return NSHomeDirectory() }
        if let why = homeProblem(h) {
            FileHandle.standardError.write(Data("Error: \(why)\n".utf8))
            exit(1)
        }
        return h.trimmingSuffix("/")
    }()

    private static let homeSlash = home + "/"

    /// Why `CLM_HOME` cannot be used, or nil when it can or is not set.
    public static func homeProblem(_ value: String? = ProcessInfo.processInfo.environment["CLM_HOME"]) -> String? {
        guard let value, !value.hasPrefix("/") else { return nil }
        return value.isEmpty
            ? "CLM_HOME is set but empty. Set it to a test folder, or unset it to use your home folder."
            : "CLM_HOME must be a full path, not \"\(value)\"."
    }

    /// Why nothing may move now, or nil: a variable that only tests set is there, but the home is the account's real one
    /// (or a folder that holds it). The real one comes from the password database, since a test also changes `HOME`.
    /// `CLM_TEST_REAL_HOME` names one more folder to treat as real, so a test can reach this; it can only refuse more.
    public static func moveProblem(
        env: [String: String] = ProcessInfo.processInfo.environment, home: String = Paths.home, account: String? = accountHome
    ) -> String? {
        guard let name = testVariables.first(where: { env[$0] != nil }) else { return nil }
        guard let account else { return "\(name) is set, for tests, and your real home folder could not be looked up. Nothing moved." }
        let holdsReal = [account, env["CLM_TEST_REAL_HOME"]].compactMap { $0 }.contains { holds(home, $0) }
        return holdsReal ? "\(name) is set, for tests, but the home is your real one (\(home)). Nothing moved." : nil
    }

    /// The variables only tests set. With one of them set, nothing may move from the real home (`moveProblem`) and
    /// `clm` uses no Homebrew.
    public static let testVariables = ["CLM_HOME", "CLM_ISOLATED", "CLM_NO_INDEX"]

    /// The app's own folder below a home folder: `~/<this>`. The journal, ignore list, index, plans and samples live in it.
    public static let supportFolderRelative = "Library/Application Support/clmfm"

    /// The app's own folder in `home`. Under `CLM_HOME` in tests, so a test never touches the real one.
    public static func supportFolder(in home: String) -> String { home + "/" + supportFolderRelative }

    /// The app's own folder in `Paths.home`.
    public static var supportFolder: String { supportFolder(in: home) }

    /// This account's home folder in the password database, whatever the environment says.
    public static var accountHome: String? { getpwuid(getuid()).flatMap { $0.pointee.pw_dir }.map { String(cString: $0) } }

    /// Whether `folder` is `path` or a folder above it, judged by file id: links, case and `..` do not hide it.
    private static func holds(_ folder: String, _ path: String) -> Bool {
        func id(_ p: String) -> (dev_t, ino_t)? {
            var st = stat()
            return stat(p, &st) == 0 ? (st.st_dev, st.st_ino) : nil
        }
        guard let want = id(folder) else { return folder == path }
        var up = resolved(path)
        while true {
            if let here = id(up), here == want { return true }
            guard up.count > 1 else { return false }
            up = (up as NSString).deletingLastPathComponent
        }
    }

    /// With `CLM_ISOLATED=1`, rules only look inside `home` (no system or temp folders).
    public static var isolated: Bool { ProcessInfo.processInfo.environment["CLM_ISOLATED"] == "1" }

    static var darwinUserCacheDir: String? { confstrFolder(_CS_DARWIN_USER_CACHE_DIR) }

    /// macOS's temporary and cache folders for this account (`_CS_DARWIN_USER_TEMP_DIR`, `_CS_DARWIN_USER_CACHE_DIR`,
    /// both under /var/folders), as `confstr` names them.
    public static var perUserFolders: [String] {
        [_CS_DARWIN_USER_TEMP_DIR, _CS_DARWIN_USER_CACHE_DIR].compactMap(confstrFolder)
    }

    /// The folder `confstr` names, without a trailing slash; nil when it names none.
    private static func confstrFolder(_ name: Int32) -> String? {
        var buf = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard confstr(name, &buf, buf.count) > 0 else { return nil }
        return String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self).trimmingSuffix("/")
    }

    /// Inside one of this account's own temporary and cache folders, where the remover may take things
    /// (`TrashRemover.Scope`). Never the folder itself. Rules write both `/var/...` and `/private/var/...`. A `CLM_HOME` run
    /// reaches nothing outside that home, so there it is never true. Nor for a path with a `.` or `..`, which can lead out.
    public static func isOwnTemp(
        _ path: String, sandboxed: Bool = !(ProcessInfo.processInfo.environment["CLM_HOME"] ?? "").isEmpty
    ) -> Bool {
        !sandboxed && ownTempPrefixes.contains { path.hasPrefix($0) } && !path.split(separator: "/").contains { $0 == "." || $0 == ".." }
    }

    private static let ownTempPrefixes: [String] = perUserFolders.filter { $0.count > 1 }.flatMap { [$0 + "/", "/private" + $0 + "/"] }

    /// Whether `path` is in a temporary or cache folder (`/var/folders`, `$TMPDIR`) the remover refuses: not in `home`, and
    /// not in this account's own (`isOwnTemp`): another account's, or a `$TMPDIR` set to somewhere else. Test homes live
    /// under /var/folders: the home comes first.
    public static func inPerUserTemp(_ path: String, home: String = Paths.home) -> Bool {
        guard !path.hasPrefix(home + "/"), !isOwnTemp(path) else { return false }
        if path.hasPrefix("/private/var/folders/") || path.hasPrefix("/var/folders/") { return true }
        return (perUserFolders + [tmpDir]).contains { $0.count > 1 && path.hasPrefix($0 + "/") }
    }

    static var tmpDir: String {
        (ProcessInfo.processInfo.environment["TMPDIR"] ?? "/tmp").trimmingSuffix("/")
    }

    /// What `$TMPDIR` means in a rule: this account's own temporary folder, in either spelling. A shell may set it to a
    /// folder of the user's own, whose files are no temp files: then, or with none set, a folder that does not exist.
    static func ruleTmpDir(env: [String: String] = ProcessInfo.processInfo.environment) -> String {
        guard let dir = env["TMPDIR"]?.trimmingSuffix("/"), let own = confstrFolder(_CS_DARWIN_USER_TEMP_DIR),
            dir == own || dir == "/private" + own
        else { return "/nonexistent-tmpdir" }
        return dir
    }

    /// Expands `~`, `$HOME`, `$TMPDIR` and `$DARWIN_USER_CACHE_DIR` at the start of a path.
    public static func expand(_ p: String) -> String {
        if p == "~" { return home }
        if p.hasPrefix("~/") { return home + p.dropFirst(1) }
        if p.hasPrefix("$HOME") { return home + p.dropFirst(5) }
        if p.hasPrefix("$TMPDIR") { return ruleTmpDir() + p.dropFirst(7) }
        if p.hasPrefix("$DARWIN_USER_CACHE_DIR") {
            guard let c = darwinUserCacheDir else { return "/nonexistent-darwin-user-cache-dir" }
            return c + p.dropFirst(22)
        }
        return p
    }

    public static func tilde(_ p: String) -> String {
        p.hasPrefix(homeSlash) ? "~" + p.dropFirst(homeSlash.count - 1) : p
    }

    static func hasGlob(_ s: String) -> Bool { s.contains { "*?[{".contains($0) } }

    /// Paths matching a glob (no `**`), without following a symlinked final component.
    static func glob(_ pattern: String) -> [String] {
        var g = glob_t()
        defer { globfree(&g) }
        // A folder in iCloud is not listed (that would download its listing): it matches nothing inside.
        guard Dataless.offline({ Darwin.glob(pattern, GLOB_BRACE | GLOB_NOSORT, nil, &g) }) == 0 else { return [] }
        return (0..<Int(g.gl_pathc)).compactMap { g.gl_pathv[$0].map { String(cString: $0) } }
    }

    public static func exists(_ p: String) -> Bool {
        var st = stat()
        return lstat(p, &st) == 0
    }

    /// `lstat` says a link, even one whose target is gone. A path that is not there is not a link.
    public static func isSymlink(_ p: String) -> Bool {
        var st = stat()
        return lstat(p, &st) == 0 && (st.st_mode & S_IFMT) == S_IFLNK
    }

    static func isDir(_ p: String) -> Bool {
        var st = stat()
        return lstat(p, &st) == 0 && (st.st_mode & S_IFMT) == S_IFDIR
    }
}

extension String {
    func trimmingSuffix(_ s: String) -> String {
        hasSuffix(s) && count > s.count ? String(dropLast(s.count)) : self
    }
}
