// Which files other programs hold open, read with proc_pidinfo(2).
// Only this account's processes can be read; another account's files are refused by the ownership check.
import CleanKit
import Darwin
import Foundation

struct OpenFiles: Sendable {
    /// Each regular file a process holds open, each program that runs, each working folder and each UNIX socket in use,
    /// with the process name. Paths are folded.
    var held: [(path: String, by: String)]

    /// The process holding `path` or something inside it, if any. `path` is as the disk locates it.
    func holder(of path: String) -> String? {
        let p = Paths.fold(path)
        if let h = held.first(where: { $0.path == p || Paths.isInside($0.path, p) }) { return h.by }
        // A running simulator uses all of its device folder, whichever files it has open this moment.
        guard let device = Self.simulatorDevice(p) else { return nil }
        return held.first { Paths.isInside($0.path, device) }?.by
    }

    /// The device folder a folded path is inside, or nil.
    static func simulatorDevice(_ path: String) -> String? {
        let mark = "/library/developer/coresimulator/devices/"
        guard let r = path.range(of: mark), let udid = path[r.upperBound...].split(separator: "/").first else { return nil }
        return String(path[..<r.upperBound]) + udid
    }

    /// A reading that is made again once it is older than a second: a clean of many items takes a while.
    static func cached() -> @Sendable (_ fresh: Bool) -> OpenFiles? {
        let box = Box()
        return { box.current(fresh: $0) }
    }

    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var reading: OpenFiles?
        private var at = Date.distantPast
        func current(fresh: Bool) -> OpenFiles? {
            lock.withLock {
                if fresh || Date().timeIntervalSince(at) > 1 {
                    reading = OpenFiles.read()
                    at = Date()
                }
                return reading
            }
        }
    }

    /// Reads every process this account may look at. nil when the process list cannot be read.
    static func read() -> OpenFiles? {
        guard let processes = OpenFilesReader.read(programs: true, skippingSelf: false) else { return nil }
        var held: [(path: String, by: String)] = []
        for p in processes {
            if let program = p.program { held.append((Paths.fold(program), p.name)) }
            if let cwd = p.cwd, cwd.count > 1 { held.append((Paths.fold(cwd), p.name)) }
            // Regular files only. A watch (`O_EVTONLY`, as Finder keeps) is not a hold.
            for f in p.files where f.regular && !f.watchOnly { held.append((Paths.fold(f.path), p.name)) }
        }
        // A socket a running daemon listens on holds its folder at removal too, as `KeepSafe.socketHold` does at the scan.
        guard let sockets = Processes.unixSockets() else { return nil }
        held += sockets.map { (Paths.fold($0.path), $0.by) }
        return OpenFiles(held: held)
    }
}
