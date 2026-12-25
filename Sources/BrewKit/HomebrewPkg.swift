import CoreServices
import CryptoKit
import Foundation

// "Install Homebrew for me" (owner decision 2026-12-10): download Homebrew's
// official installer package from its latest GitHub release, check who signed it, and hand it to
// Apple's Installer, which asks for the password itself. We never run `/usr/sbin/installer`, sudo
// or the curl script, and never see a password. On any doubt the download is deleted and the
// guide (download page, Terminal command) is what is left.

/// Where the package comes from, and who must have signed it.
public enum HomebrewPkgSource {
    /// GitHub's releases API for Homebrew's own repository. https://docs.brew.sh/Installation (read
    /// 2026-12-10) says the .pkg is on "Homebrew/brew's latest GitHub release".
    public static let latestRelease = URL(string: "https://api.github.com/repos/Homebrew/brew/releases/latest")!

    /// The Apple Developer team that signs Homebrew.pkg. Read from the real package on 2026-12-10:
    /// `pkgutil --check-signature` on Homebrew.pkg of release 7.0.20 prints
    /// "1. Developer ID Installer: Patrick Linnane (927JGANW46)" (a Homebrew maintainer; Homebrew's
    /// release workflow keeps the team in the secret PKG_APPLE_DEVELOPER_TEAM_ID), and
    /// `spctl --assess --type install -vv` prints the same origin with "source=Notarized Developer ID".
    /// If Homebrew ever changes its signing team, the check fails closed and the guide remains.
    public static let teamID = "927JGANW46"

    /// The most we download. Homebrew.pkg 7.0.20 is 157,567,723 bytes.
    public static let maxBytes: Int64 = 400_000_000

    /// The hosts GitHub serves a release from: its API, the download address a release names, and
    /// the host that address redirects to (seen 2026-12-10: 302 to release-assets.githubusercontent.com).
    static let hosts: Set<String> = ["api.github.com", "github.com", "release-assets.githubusercontent.com"]

    /// HTTPS to one of GitHub's release hosts, on the standard port, with no credentials in it.
    public static func allows(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host(percentEncoded: false), hosts.contains(host) else { return false }
        return url.port == nil && url.user == nil && url.password == nil
    }

    private struct Release: Decodable {
        var draft: Bool
        var prerelease: Bool
        var assets: [Asset]
    }

    private struct Asset: Decodable {
        var name: String
        var browser_download_url: String
        var size: Int64
        var state: String?
        var digest: String?
    }

    /// The release's one `.pkg`, or the reason there is none we can be sure of. Refuses a draft, a
    /// prerelease, none or several packages, an address outside
    /// `https://github.com/Homebrew/brew/releases/download/<tag>/<name>.pkg`, and a size over the cap.
    public static func asset(inRelease json: Data, maxBytes: Int64 = HomebrewPkgSource.maxBytes) throws(HomebrewPkgError) -> PkgAsset {
        guard let release = try? JSONDecoder().decode(Release.self, from: json) else { throw .lookupFailed }
        guard !release.draft, !release.prerelease else { throw .noInstaller }
        let packages = release.assets.filter { $0.name.lowercased().hasSuffix(".pkg") }
        guard packages.count == 1, let found = packages.first, found.state == "uploaded", found.size > 0 else {
            throw .noInstaller
        }
        guard let url = URL(string: found.browser_download_url), allows(url), url.host(percentEncoded: false) == "github.com",
            url.query == nil, url.fragment == nil
        else { throw .untrustedSource }
        let parts = url.pathComponents
        guard parts.count == 7, Array(parts[0..<5]) == ["/", "Homebrew", "brew", "releases", "download"],
            !parts.contains(".."), !parts.contains("."), parts[6].lowercased().hasSuffix(".pkg")
        else { throw .untrustedSource }
        guard found.size <= maxBytes else { throw .tooLarge }
        // No published hash, no download: what we open must be what GitHub says it published.
        guard let sha256 = found.digest.flatMap(sha256Hex) else { throw .noInstaller }
        return PkgAsset(url: url, size: found.size, sha256: sha256)
    }

    static func sha256Hex(_ digest: String) -> String? {
        let hex = digest.dropFirst("sha256:".count).lowercased()
        guard digest.hasPrefix("sha256:"), hex.count == 64, hex.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        return hex
    }
}

/// The package a release offers: where it is, how large, and the SHA-256 GitHub published for it.
/// There is always a hash: a release that names none is refused before anything is downloaded.
public struct PkgAsset: Sendable, Equatable {
    public var url: URL
    public var size: Int64
    public var sha256: String
}

/// Why Homebrew was not installed for the user. Each is one plain sentence on the guide.
public enum HomebrewPkgError: Error, Equatable, Sendable, CaseIterable {
    /// This setup has no Installer to open (`clm`, tests, the debug override): it never downloads.
    case notAvailable
    case alreadyInstalled
    case notForThisMac
    /// Apple's Installer still has an earlier download open.
    case installerOpen
    case lookupFailed
    /// The release has no package, several, or is not a finished release.
    case noInstaller
    case untrustedSource
    case tooLarge
    case downloadFailed
    /// Not the size or the SHA-256 GitHub published.
    case damaged
    /// The download's folder or file could not be made ours alone, could not be marked as a
    /// download, or was not the same file any more when it was about to be opened.
    case notSecured
    case wrongSigner
    case notNotarized
    case couldNotOpen
    case cancelled

    static let fallback = "use the download page or the Terminal command"

    public var sentence: String {
        switch self {
        case .notAvailable: "Installing Homebrew for you is not available here; \(Self.fallback)."
        case .alreadyInstalled: "Homebrew is already installed and works, so nothing was downloaded."
        case .notForThisMac: "Homebrew's installer is for Apple silicon Macs; on this Mac, use the Terminal command."
        case .installerOpen: "Apple's Installer is already open; finish or close it, then try again."
        case .lookupFailed:
            "LightMac could not reach GitHub to find Homebrew's installer; check your connection, or \(Self.fallback)."
        case .noInstaller: "Homebrew's latest release has no installer LightMac can be sure of; \(Self.fallback)."
        case .untrustedSource: "The installer's address was not Homebrew's own on GitHub, so nothing was kept; \(Self.fallback)."
        case .tooLarge: "The installer was larger than expected, so the download was stopped and deleted; \(Self.fallback)."
        case .downloadFailed: "The download did not finish and was deleted; try again, or \(Self.fallback)."
        case .damaged: "The download did not match what GitHub published, so it was deleted; try again, or \(Self.fallback)."
        case .notSecured:
            "LightMac could not keep the download safe from changes while checking it, so it was deleted and not opened; \(Self.fallback)."
        case .wrongSigner: "The download was not signed by Homebrew, so it was deleted and not opened; \(Self.fallback)."
        case .notNotarized:
            "macOS did not accept the download as checked by Apple, so it was deleted and not opened; \(Self.fallback)."
        case .couldNotOpen: "Apple's Installer did not open, so the download was deleted; \(Self.fallback)."
        case .cancelled: "Cancelled; nothing was installed and the download was deleted."
        }
    }
}

public struct ToolResult: Sendable, Equatable {
    public var status: Int32
    public var output: String
    public init(status: Int32, output: String) {
        self.status = status
        self.output = output
    }
}

/// Reads what `pkgutil --check-signature` and `spctl --assess --type install -vv` said. Both must
/// agree: an Apple-issued Developer ID Installer certificate of Homebrew's team, notarized.
public enum PkgSignature {
    static let signedLine = "Status: signed by a developer certificate issued by Apple for distribution"

    /// Nil when the package is Homebrew's; otherwise why it is refused. Anything unexpected refuses.
    public static func problem(pkgutil: ToolResult, spctl: ToolResult, teamID: String = HomebrewPkgSource.teamID) -> HomebrewPkgError? {
        let signed = lines(pkgutil.output)
        // The first certificate in the chain is the one that signed the package.
        let leaves = signed.filter { $0.hasPrefix("1. ") }
        guard pkgutil.status == 0, signed.contains(signedLine), leaves.count == 1,
            installerTeam(leaves[0].dropFirst(3)) == teamID
        else { return .wrongSigner }

        let assessed = lines(spctl.output)
        guard spctl.status == 0, assessed.contains(where: { $0.hasSuffix(": accepted") }),
            assessed.contains("source=Notarized Developer ID")
        else { return .notNotarized }
        let origins = assessed.filter { $0.hasPrefix("origin=") }
        guard origins.count == 1, installerTeam(origins[0].dropFirst("origin=".count)) == teamID else { return .wrongSigner }
        return nil
    }

    private static func lines(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// The team in "Developer ID Installer: Name (TEAMID1234)": the last parentheses, ten capitals or digits.
    static func installerTeam(_ signer: Substring) -> String? {
        let prefix = "Developer ID Installer: "
        guard signer.hasPrefix(prefix), signer.hasSuffix(")"), let open = signer.lastIndex(of: "("),
            open > signer.index(signer.startIndex, offsetBy: prefix.count)
        else { return nil }
        let team = signer[signer.index(after: open)..<signer.index(before: signer.endIndex)]
        guard team.count == 10, team.allSatisfy({ $0.isASCII && ($0.isNumber || $0.isUppercase) }) else { return nil }
        return String(team)
    }
}

// MARK: - Seams. Tests replace all three; nothing below them is reached without the app.

/// GitHub, as far as we use it: the release's JSON and one file.
public protocol PkgNetwork: Sendable {
    func release(from url: URL) async throws -> Data
    /// Hands the body at `url` to `receive`, buffer by buffer and in order, stopping past `maxBytes`.
    /// It writes nothing itself: the installer owns the file. An error thrown by `receive` stops
    /// the download and is thrown on.
    func download(_ url: URL, maxBytes: Int64, receive: @escaping @Sendable (Data) throws -> Void) async throws
}

/// Runs one of Apple's checking tools and hands back what it printed.
public protocol PkgTools: Sendable {
    func run(_ tool: String, _ arguments: [String]) async -> ToolResult
}

/// Apple's Installer: opening a package in it, and whether any Installer is running. We never
/// look inside it or stop it.
public protocol PkgOpener: Sendable {
    func open(_ pkg: URL) async -> Bool
    func installerIsRunning() -> Bool
}

public enum HomebrewPkgProgress: Sendable, Equatable {
    case finding
    case downloading(received: Int64, total: Int64)
    case checking
    case opening
}

/// Finds, downloads, checks and opens Homebrew's installer package. Installs nothing itself.
public struct HomebrewPkgInstaller: Sendable {
    static let pkgutil = "/usr/sbin/pkgutil"
    static let spctl = "/usr/sbin/spctl"

    var network: any PkgNetwork
    var tools: any PkgTools
    var opener: any PkgOpener
    /// Our own folder in the user's private temp folder. Everything in it is a download of ours.
    var folder: URL
    var maxBytes: Int64
    var quarantine: @Sendable (URL) throws -> Void

    /// A package nobody finished installing is deleted after this long, even if an Installer runs:
    /// "an Installer is running" may be some other package, for days.
    static let keepAtMost: TimeInterval = 24 * 3600

    public init(
        network: any PkgNetwork, tools: any PkgTools, opener: any PkgOpener,
        folder: URL = FileManager.default.temporaryDirectory.appendingPathComponent("LightMac-Homebrew-Installer"),
        maxBytes: Int64 = HomebrewPkgSource.maxBytes,
        quarantine: @escaping @Sendable (URL) throws -> Void = HomebrewPkgInstaller.markAsDownload
    ) {
        self.network = network
        self.tools = tools
        self.opener = opener
        self.folder = folder
        self.maxBytes = maxBytes
        self.quarantine = quarantine
    }

    /// Throws only `HomebrewPkgError`. Returns once Apple's Installer has the package; the install
    /// itself is the user's, in the Installer. Every failure deletes the download first.
    public func install(for state: HomebrewState, progress: @escaping @Sendable (HomebrewPkgProgress) -> Void) async throws {
        guard !state.isUsable else { throw HomebrewPkgError.alreadyInstalled }
        guard state.status != .needsCommandLineTools, HomebrewGuide.installerFits(appleSilicon: state.appleSilicon) else {
            throw HomebrewPkgError.notForThisMac
        }
        // The Installer reads the package while it installs: never pull an earlier one from under it.
        if hasDownload, opener.installerIsRunning(), !isStale(at: Date()) { throw HomebrewPkgError.installerOpen }
        removeFolder()
        do {
            try await run(progress)
        } catch {
            removeFolder()
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                throw HomebrewPkgError.cancelled
            }
            throw (error as? HomebrewPkgError) ?? .downloadFailed
        }
    }

    private func run(_ progress: @escaping @Sendable (HomebrewPkgProgress) -> Void) async throws {
        progress(.finding)
        try makeFolder()
        let json: Data
        do {
            json = try await network.release(from: HomebrewPkgSource.latestRelease)
        } catch let error as HomebrewPkgError {
            throw error
        } catch {
            try Task.checkCancellation()
            throw HomebrewPkgError.lookupFailed
        }
        let asset = try HomebrewPkgSource.asset(inRelease: json, maxBytes: maxBytes)

        // A file name of our own choosing, made new: never one that is already there, never through a link.
        let file = folder.appendingPathComponent("Homebrew.pkg")
        let sink = try PkgSink(path: file.path, maxBytes: maxBytes)
        defer { sink.close() }

        progress(.downloading(received: 0, total: asset.size))
        try await network.download(asset.url, maxBytes: maxBytes) { buffer in
            progress(.downloading(received: try sink.write(buffer), total: asset.size))
        }
        try Task.checkCancellation()

        // What we wrote ourselves is what GitHub published: the hash was taken while writing.
        let written = try sink.finish()
        guard written.file.size == asset.size else { throw HomebrewPkgError.damaged }
        guard written.sha256 == asset.sha256 else { throw HomebrewPkgError.damaged }
        progress(.checking)
        // Marked as a download, like a browser's, so Gatekeeper looks at it again when it is opened.
        // A package that cannot be marked is not opened.
        do { try quarantine(file) } catch { throw HomebrewPkgError.notSecured }

        try Self.require(file, is: written.file)
        let signature = await tools.run(Self.pkgutil, ["--check-signature", file.path])
        let assessment = await tools.run(Self.spctl, ["--assess", "--type", "install", "-vv", file.path])
        if let problem = PkgSignature.problem(pkgutil: signature, spctl: assessment) { throw problem }
        try Task.checkCancellation()

        progress(.opening)
        // The path handed over must still be the very file that was written and checked.
        try Self.require(file, is: written.file)
        guard await opener.open(file) else { throw HomebrewPkgError.couldNotOpen }
    }

    /// Deletes the download once no Installer runs. While one runs it may still be reading the
    /// file, so it stays, but never longer than `keepAtMost`. Cheap: looks only at our own folder.
    public func tidy(now: Date = Date()) {
        guard hasDownload else { return }
        if opener.installerIsRunning(), !isStale(at: now) { return }
        removeFolder()
    }

    private var hasDownload: Bool {
        var info = stat()
        return lstat(folder.path, &info) == 0
    }

    private func isStale(at now: Date) -> Bool {
        var info = stat()
        guard lstat(folder.path, &info) == 0 else { return false }
        return now.timeIntervalSince1970 - TimeInterval(info.st_mtimespec.tv_sec) > Self.keepAtMost
    }

    /// A new folder of our own: whatever was at the path is removed first (a link is removed, not
    /// followed), and the result must be a real directory, ours, open to nobody else.
    private func makeFolder() throws {
        removeFolder()
        guard mkdir(folder.path, 0o700) == 0 else { throw HomebrewPkgError.notSecured }
        var info = stat()
        guard lstat(folder.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid(),
            info.st_mode & 0o7777 == 0o700
        else { throw HomebrewPkgError.notSecured }
    }

    /// Refuses unless `file` is still the regular file we wrote: same volume and inode, same size,
    /// not written since, one name, ours. Looks at the path itself, never through a link.
    static func require(_ file: URL, is written: FileIdentity) throws {
        var info = stat()
        guard lstat(file.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1, info.st_uid == getuid(),
            FileIdentity(info) == written
        else { throw HomebrewPkgError.notSecured }
    }

    public static func markAsDownload(_ file: URL) throws {
        var values = URLResourceValues()
        values.quarantineProperties = [
            kLSQuarantineAgentNameKey as String: "LightMac",
            kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload as String,
        ]
        var marked = file
        try marked.setResourceValues(values)
        marked.removeAllCachedResourceValues()
        guard try marked.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties != nil else {
            throw HomebrewPkgError.notSecured
        }
    }

    /// Our own temp folder of downloads: not a user file, so it is removed, not moved to the Trash.
    private func removeFolder() {
        guard folder.pathComponents.count > 2 else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    static func sha256(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

}

/// What `lstat` says identifies one file on disk and shows whether it was written since.
struct FileIdentity: Equatable, Sendable {
    var device: Int32
    var inode: UInt64
    var size: Int64
    var modifiedSeconds: Int
    var modifiedNanoseconds: Int

    init(_ info: stat) {
        device = info.st_dev
        inode = info.st_ino
        size = info.st_size
        modifiedSeconds = info.st_mtimespec.tv_sec
        modifiedNanoseconds = info.st_mtimespec.tv_nsec
    }
}

/// The one file a download is written to. Made new by us (never an existing file, never through a
/// link), written only here, hashed while it is written, and capped.
final class PkgSink: @unchecked Sendable {
    private let lock = NSLock()
    private var descriptor: Int32
    private var hasher = SHA256()
    private var written: Int64 = 0
    private let maxBytes: Int64

    init(path: String, maxBytes: Int64) throws {
        self.maxBytes = maxBytes
        // O_EXCL: fails if anything is at the path. O_NOFOLLOW: never through a link.
        descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        var info = stat()
        guard descriptor >= 0, fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
            close()
            throw HomebrewPkgError.notSecured
        }
    }

    deinit { close() }

    /// Appends one buffer and returns the bytes written so far. Refuses to pass the cap.
    func write(_ buffer: Data) throws -> Int64 {
        try lock.withLock {
            guard descriptor >= 0 else { throw HomebrewPkgError.downloadFailed }
            guard written + Int64(buffer.count) <= maxBytes else { throw HomebrewPkgError.tooLarge }
            try buffer.withUnsafeBytes { bytes in
                var offset = 0
                while offset < bytes.count {
                    let n = Darwin.write(descriptor, bytes.baseAddress! + offset, bytes.count - offset)
                    if n < 0, errno == EINTR { continue }
                    guard n > 0 else { throw HomebrewPkgError.downloadFailed }
                    offset += n
                }
            }
            hasher.update(data: buffer)
            written += Int64(buffer.count)
            return written
        }
    }

    func finish() throws -> (file: FileIdentity, sha256: String) {
        try lock.withLock {
            var info = stat()
            guard descriptor >= 0, fsync(descriptor) == 0, fstat(descriptor, &info) == 0, info.st_size == written else {
                throw HomebrewPkgError.downloadFailed
            }
            Darwin.close(descriptor)
            descriptor = -1
            return (FileIdentity(info), hasher.finalize().map { String(format: "%02x", $0) }.joined())
        }
    }

    func close() {
        lock.withLock {
            if descriptor >= 0 { Darwin.close(descriptor) }
            descriptor = -1
        }
    }
}

// MARK: - The real network and tools

/// One GET from GitHub. Follows a redirect only to GitHub's release hosts over HTTPS, accepts only
/// a plain 200 from one of them, and hands the body on in the buffers URLSession delivers, counting
/// them against the cap as they arrive.
final class ReleaseDownload: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let maxBytes: Int64
    private let receive: @Sendable (Data) throws -> Void
    private var received: Int64 = 0
    private var failure: (any Error)?
    private var done: CheckedContinuation<Void, any Error>?

    init(maxBytes: Int64, receive: @escaping @Sendable (Data) throws -> Void) {
        self.maxBytes = maxBytes
        self.receive = receive
    }

    /// The redirect decision: the request to follow, or nil to refuse it.
    static func follow(_ request: URLRequest) -> URLRequest? {
        guard let url = request.url, HomebrewPkgSource.allows(url) else { return nil }
        return request
    }

    /// Why an answer is refused before any of its body is read. Nil when it may be read.
    static func problem(with response: URLResponse, maxBytes: Int64) -> HomebrewPkgError? {
        guard let http = response as? HTTPURLResponse, let url = http.url else { return .downloadFailed }
        guard HomebrewPkgSource.allows(url) else { return .untrustedSource }
        guard http.statusCode == 200 else { return .downloadFailed }
        return http.expectedContentLength > maxBytes ? .tooLarge : nil
    }

    /// Starts the task and returns when it has finished. Cancelling the caller cancels the task.
    func wait(for task: URLSessionDataTask) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { finished in
                lock.withLock { done = finished }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    private func fail(_ error: any Error) { lock.withLock { failure = failure ?? error } }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        let next = Self.follow(request)
        if next == nil { fail(HomebrewPkgError.untrustedSource) }
        completionHandler(next)
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        guard let problem = Self.problem(with: response, maxBytes: maxBytes) else { return completionHandler(.allow) }
        fail(problem)
        completionHandler(.cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let stop = lock.withLock {
            guard failure == nil else { return true }
            received += Int64(data.count)
            guard received <= maxBytes else {
                failure = HomebrewPkgError.tooLarge
                return true
            }
            do {
                try receive(data)
                return false
            } catch {
                failure = error
                return true
            }
        }
        if stop { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let (finished, problem) = lock.withLock {
            let finished = done
            done = nil
            return (finished, failure ?? error)
        }
        if let problem { finished?.resume(throwing: problem) } else { finished?.resume() }
    }
}

private final class Collected: @unchecked Sendable {
    private let lock = NSLock()
    private var bytes = Data()
    var data: Data { lock.withLock { bytes } }
    func append(_ more: Data) { lock.withLock { bytes.append(more) } }
}

/// GitHub over HTTPS with URLSession: no cookies, no cache, nothing sent but the request itself.
public struct URLSessionPkgNetwork: PkgNetwork {
    /// Tests hand in a configuration whose requests never leave the process.
    var configuration: @Sendable () -> URLSessionConfiguration

    public init() { configuration = { Self.plain() } }
    init(configuration: @escaping @Sendable () -> URLSessionConfiguration) { self.configuration = configuration }

    static func plain() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 1800
        config.httpAdditionalHeaders = ["User-Agent": "LightMac"]
        return config
    }

    private func fetch(_ request: URLRequest, maxBytes: Int64, receive: @escaping @Sendable (Data) throws -> Void) async throws {
        guard let url = request.url, HomebrewPkgSource.allows(url) else { throw HomebrewPkgError.untrustedSource }
        try Task.checkCancellation()
        let download = ReleaseDownload(maxBytes: maxBytes, receive: receive)
        let session = URLSession(configuration: configuration(), delegate: download, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        try await download.wait(for: session.dataTask(with: request))
    }

    public func release(from url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let body = Collected()
        do {
            try await fetch(request, maxBytes: 2_000_000) { body.append($0) }
        } catch HomebrewPkgError.untrustedSource {
            throw HomebrewPkgError.untrustedSource
        } catch {
            try Task.checkCancellation()
            throw HomebrewPkgError.lookupFailed
        }
        return body.data
    }

    public func download(_ url: URL, maxBytes: Int64, receive: @escaping @Sendable (Data) throws -> Void) async throws {
        try await fetch(URLRequest(url: url), maxBytes: maxBytes, receive: receive)
    }
}

/// Runs Apple's `pkgutil` and `spctl` by absolute path, and nothing else. Both only read the file.
public struct ProcessPkgTools: PkgTools {
    public init() {}

    public func run(_ tool: String, _ arguments: [String]) async -> ToolResult {
        guard tool == HomebrewPkgInstaller.pkgutil || tool == HomebrewPkgInstaller.spctl else {
            return ToolResult(status: -1, output: "")
        }
        return await withCheckedContinuation { c in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: tool)
                p.arguments = arguments
                p.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C"]
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = pipe
                p.standardInput = FileHandle.nullDevice
                do {
                    try p.run()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    p.waitUntilExit()
                    c.resume(returning: ToolResult(status: p.terminationStatus, output: String(decoding: data, as: UTF8.self)))
                } catch {
                    c.resume(returning: ToolResult(status: -1, output: ""))
                }
            }
        }
    }
}
