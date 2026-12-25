// Each running process's working folder, from the shared reader (`OpenFilesReader`). Read-only.

extension Processes {
    /// Why a project stays when `workingDirectoriesOrNil` is nil.
    static let unreadable = "could not list the programs running"

    /// Every process whose working folder can be read (the user's own), with that folder. nil when the process list cannot be read: a caller that holds things while unsure must see that.
    public static func workingDirectoriesOrNil() -> [RunningProcess]? {
        guard let all = OpenFilesReader.read(programs: false, skippingSelf: false, includeFiles: false) else { return nil }
        return all.compactMap { p in
            guard let cwd = p.cwd, !cwd.isEmpty, p.name != "process \(p.pid)" else { return nil }
            return RunningProcess(pid: p.pid, name: p.name, cwd: cwd)
        }
    }
}
