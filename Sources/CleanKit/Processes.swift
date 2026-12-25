import Darwin

public enum Processes {
    /// Names of running processes (as `proc_name` reports them), for "is the app open" checks. Empty when the list
    /// cannot be read: callers that must hold something when unsure use `runningNamesOrNil`.
    public static func runningNames() -> Set<String> { runningNamesOrNil() ?? [] }

    public static func runningNamesOrNil() -> Set<String>? {
        guard let pids = allPids() else { return nil }
        var names = Set<String>()
        var buf = [CChar](repeating: 0, count: 256)
        for pid in pids where proc_name(pid, &buf, UInt32(buf.count)) > 0 { names.insert(String(cString: buf)) }
        return names
    }

    static func allPids() -> [pid_t]? {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return nil }
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard n > 0 else { return nil }
        return pids.prefix(Int(n)).filter { $0 > 0 }
    }

    /// Each UNIX socket a process of this account has open, by the path it is bound to or connected to, with the
    /// process name: a daemon listening on `~/Library/Caches/cua-driver/cua-driver.sock` and its clients. A path bound
    /// relative to the process's working folder is read from that folder. Paths are real where the file exists.
    /// nil when the process list cannot be read. It says which sockets are live, not only which socket files exist.
    public static func unixSockets() -> [(path: String, by: String)]? {
        guard let pids = allPids() else { return nil }
        var out: [(path: String, by: String)] = []
        var name = [CChar](repeating: 0, count: 256)
        for pid in pids {
            let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
            guard size > 0 else { continue }
            var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / MemoryLayout<proc_fdinfo>.size + 16)
            let filled = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * MemoryLayout<proc_fdinfo>.size))
            guard filled > 0 else { continue }
            var cwd: String?
            var by: String?
            for fd in fds.prefix(Int(filled) / MemoryLayout<proc_fdinfo>.size) where fd.proc_fdtype == PROX_FDTYPE_SOCKET {
                var info = socket_fdinfo()
                let want = Int32(MemoryLayout<socket_fdinfo>.size)
                guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &info, want) == want,
                    info.psi.soi_family == AF_UNIX, info.psi.soi_kind == SOCKINFO_UN
                else { continue }
                let un = info.psi.soi_proto.pri_un
                for raw in [un.unsi_addr.ua_sun.sun_path, un.unsi_caddr.ua_sun.sun_path] {
                    var path = withUnsafeBytes(of: raw) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
                    guard !path.isEmpty else { continue }
                    if !path.hasPrefix("/") {
                        if cwd == nil { cwd = workingFolder(pid) ?? "" }
                        guard let cwd, !cwd.isEmpty else { continue }
                        path = cwd + "/" + path
                    }
                    if by == nil {
                        by =
                            proc_name(pid, &name, UInt32(name.count)) > 0
                            ? name.withUnsafeBufferPointer { String(cString: $0.baseAddress!) } : "process \(pid)"
                    }
                    // A socket on a dead network mount would block `realpath`: kept as the kernel reports it.
                    out.append(((onNetworkVolume(path) ? nil : Paths.real(path)) ?? path, by ?? "process \(pid)"))
                }
            }
        }
        return out
    }

    /// What running processes were started from, work in or were given as arguments (full paths only). nil when the
    /// process list cannot be read.
    static func usedPaths() -> [String]? {
        guard let pids = allPids() else { return nil }
        var out: [String] = []
        var exe = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        for pid in pids {
            var paths = arguments(pid)?.filter { $0.hasPrefix("/") } ?? []
            if proc_pidpath(pid, &exe, UInt32(exe.count)) > 0 {
                paths.append(exe.withUnsafeBufferPointer { String(cString: $0.baseAddress!) })
            }
            if let cwd = workingFolder(pid), cwd.count > 1 { paths.append(cwd) }
            out += paths.map { (onNetworkVolume($0) ? nil : Paths.real($0)) ?? $0 }
        }
        return out
    }

    /// Regular files this account's processes hold open, by lowercased path, with the process name. A watch
    /// (`O_EVTONLY`) is not a hold. nil when the process list cannot be read. The remover asks again (`OpenFiles`).
    static func openFiles() -> [String: String]? {
        guard let pids = allPids() else { return nil }
        var out: [String: String] = [:]
        var name = [CChar](repeating: 0, count: 256)
        for pid in pids {
            let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
            guard size > 0 else { continue }
            var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / MemoryLayout<proc_fdinfo>.size + 16)
            let filled = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * MemoryLayout<proc_fdinfo>.size))
            guard filled > 0 else { continue }
            for fd in fds.prefix(Int(filled) / MemoryLayout<proc_fdinfo>.size) where fd.proc_fdtype == PROX_FDTYPE_VNODE {
                var info = vnode_fdinfowithpath()
                let want = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
                guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, want) == want,
                    info.pfi.fi_openflags & UInt32(O_EVTONLY) == 0
                else { continue }
                let path = withUnsafeBytes(of: info.pvip.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
                out[path.lowercased()] =
                    proc_name(pid, &name, UInt32(name.count)) > 0
                    ? name.withUnsafeBufferPointer { String(cString: $0.baseAddress!) } : "process \(pid)"
            }
        }
        return out
    }

    private static func workingFolder(_ pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafeBytes(of: info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    /// Under `/Volumes` or `/Network`, where a disk or server that went away makes `lstat` and `realpath` wait.
    static func onNetworkVolume(_ path: String) -> Bool {
        let folded = path.lowercased()
        return ["/volumes/", "/network/"].contains { folded.hasPrefix($0) } || folded == "/volumes" || folded == "/network"
    }

    /// The user's own processes with their arguments and working folder, or nil when the list cannot be read.
    /// npm and npx run as `node`, brew as `ruby`: their arguments say which tool it is.
    public static func commands() -> [ProcessCommand]? {
        guard let pids = allPids() else { return nil }
        var out: [ProcessCommand] = []
        var name = [CChar](repeating: 0, count: 256)
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        for pid in pids {
            guard let args = arguments(pid) else { continue }
            var info = proc_vnodepathinfo()
            var cwd = ""
            if proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size {
                cwd = withUnsafePointer(to: &info.pvi_cdir.vip_path) {
                    $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
                }
            }
            let n = proc_name(pid, &name, UInt32(name.count)) > 0 ? String(cString: name) : ""
            out.append(ProcessCommand(pid: pid, name: n, args: args, cwd: cwd))
        }
        return out
    }

    /// A process's arguments (`KERN_PROCARGS2`), nil when they cannot be read (another user's process).
    static func arguments(_ pid: pid_t) -> [String]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return nil }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0, size > 4 else { return nil }
        let argc = Int(buf.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        var i = 4
        while i < size && buf[i] != 0 { i += 1 }  // the executable's path
        while i < size && buf[i] == 0 { i += 1 }
        var out: [String] = []
        while out.count < argc && i < size {
            let start = i
            while i < size && buf[i] != 0 { i += 1 }
            out.append(String(decoding: buf[start..<i], as: UTF8.self))
            i += 1
        }
        return out
    }
}

public struct ProcessCommand: Sendable, Equatable {
    public var pid: Int32
    public var name: String
    public var args: [String]
    public var cwd: String
    public init(pid: Int32, name: String, args: [String], cwd: String = "") {
        self.pid = pid
        self.name = name
        self.args = args
        self.cwd = cwd
    }
}
