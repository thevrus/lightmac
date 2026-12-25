// One reader of what this account's processes have open, with proc_pidinfo(2): each process's name, program, working
// folder and open files. Callers pick what counts as a hold. Read-only.
import Darwin

public struct ProcessOpenFiles: Sendable {
    public var pid: pid_t
    /// `proc_name`, or "process <pid>" when it has none.
    public var name: String
    /// The program's own file, when asked for and readable.
    public var program: String?
    /// The working folder, nil when it could not be read.
    public var cwd: String?
    public var files: [OpenFile]
}

public struct OpenFile: Sendable {
    public var path: String
    /// Opened with `O_EVTONLY`: a watch (as Finder keeps), not a read or a write.
    public var watchOnly: Bool
    public var regular: Bool
}

public enum OpenFilesReader {
    /// Every process this account may look at (`pid > 0`), but this one when `skippingSelf`. nil when the process list
    /// cannot be read. With `includeFiles` false, open files are not listed (the working-folder-only caller).
    public static func read(programs: Bool, skippingSelf: Bool, includeFiles: Bool = true) -> [ProcessOpenFiles]? {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return nil }
        var pids = [pid_t](repeating: 0, count: Int(count) + 256)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard n > 0 else { return nil }
        var out: [ProcessOpenFiles] = []
        var nameBuf = [CChar](repeating: 0, count: 256)
        var pathBuf = [CChar](repeating: 0, count: programs ? 4 * Int(MAXPATHLEN) : 0)
        let me = getpid()
        for pid in pids.prefix(Int(n)) where pid > 0 && !(skippingSelf && pid == me) {
            let name = proc_name(pid, &nameBuf, UInt32(nameBuf.count)) > 0 ? String(cString: nameBuf) : "process \(pid)"
            var p = ProcessOpenFiles(pid: pid, name: name, program: nil, cwd: nil, files: [])
            if programs, proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count)) > 0 { p.program = String(cString: pathBuf) }
            var dirs = proc_vnodepathinfo()
            let want = Int32(MemoryLayout<proc_vnodepathinfo>.size)
            if proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &dirs, want) == want {
                p.cwd = withUnsafeBytes(of: dirs.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            }
            if includeFiles { p.files = files(openBy: pid) }
            out.append(p)
        }
        return out
    }

    /// The vnodes `pid` has open. Empty when its descriptors cannot be read.
    static func files(openBy pid: pid_t) -> [OpenFile] {
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return [] }
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / MemoryLayout<proc_fdinfo>.size + 16)
        let filled = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * MemoryLayout<proc_fdinfo>.size))
        guard filled > 0 else { return [] }
        return fds.prefix(Int(filled) / MemoryLayout<proc_fdinfo>.size).compactMap { fd in
            guard fd.proc_fdtype == PROX_FDTYPE_VNODE else { return nil }
            var info = vnode_fdinfowithpath()
            let want = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, want) == want else { return nil }
            let path = withUnsafeBytes(of: info.pvip.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            return OpenFile(
                path: path, watchOnly: info.pfi.fi_openflags & UInt32(O_EVTONLY) != 0,
                regular: mode_t(info.pvip.vip_vi.vi_stat.vst_mode) & S_IFMT == S_IFREG)
        }
    }
}
