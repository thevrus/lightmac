// Files and folders whose contents are only in iCloud ("dataless"). Reading one, or listing
// such a folder, downloads it by default. A scan must never do that: it would fill the disk
// it is trying to free and can take minutes. See setiopolicy_np(3) and getattrlist(2).
import Darwin

enum Dataless {
    /// st_flags (and ATTR_CMN_FLAGS) bit of a dataless file or folder.
    static let flag = UInt32(SF_DATALESS)

    /// Tests only: another st_flags bit a walk started on this task also takes for "in iCloud", since
    /// a real dataless folder cannot be made in a test. Task-local, so parallel tests are not affected.
    @TaskLocal static var testFlag: UInt32 = 0

    /// Runs `body` with this thread refusing to download: a read of a dataless file fails
    /// (EDEADLK) instead. The thread's old policy goes back after, since the thread may be
    /// pooled. Thread scope, not process: the app may download on purpose elsewhere.
    static func offline<T>(_ body: () throws -> T) rethrows -> T {
        let old = getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD)
        setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        defer { if old >= 0 { setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, old) } }
        return try body()
    }

    static func at(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0 && st.st_flags & flag != 0
    }
}
