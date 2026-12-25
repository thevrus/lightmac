import Foundation

/// One LightMac run changes Homebrew at a time: a lock on `brew.lock` beside BrewKit's other files, held until this goes
/// away or the program ends. The file stays, empty. It does not know about a `brew` the user runs in Terminal; Homebrew has
/// locks of its own for that.
public final class BrewBusy: Sendable {
    private let lock: Int32

    /// Nil when another run holds it.
    public init?(in dir: URL = BrewKitPaths.support) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Closed on exec: a service that brew starts must not keep the lock for as long as it runs.
        let fd = open(dir.appendingPathComponent("brew.lock").path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        lock = fd
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { return nil }
    }

    deinit { close(lock) }
}
