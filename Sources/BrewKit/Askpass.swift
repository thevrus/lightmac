import Foundation

/// The password prompt for casks that run a `.pkg` installer with sudo. Homebrew passes `-A` to
/// sudo when `SUDO_ASKPASS` is set, and sudo runs this helper, which shows a native dialog and
/// prints what the user typed. The password goes from the dialog to sudo; we never see it.
/// Always set, even with Touch ID for sudo: pam_tid runs first, and the helper is the fallback
/// when Touch ID fails or is unavailable (lid closed, no terminal for sudo to ask on).
public enum Askpass {
    /// JavaScript for Automation. sudo clears the helper's environment, so the text is fixed.
    /// Cancel exits non-zero so sudo stops instead of retrying with an empty password.
    public static let script = #"""
        #!/usr/bin/osascript -l JavaScript
        ObjC.import('stdlib')
        const app = Application.currentApplication()
        app.includeStandardAdditions = true
        try {
          app.displayDialog('An app you chose needs administrator rights to install or update it.\n\nEnter your Mac password to allow it:', {
            defaultAnswer: '', hiddenAnswer: true, buttons: ['Cancel', 'OK'], defaultButton: 'OK', withIcon: 'caution'
          }).textReturned
        } catch (e) {
          $.exit(1)
        }
        """#

    /// Gives sudo no password, so it stops instead of waiting for one.
    static let never = "/usr/bin/false"

    /// Writes the helper (owner-only, rewritten every time so a stale or edited copy is never run)
    /// and returns its path. The folder must be a real folder owned by this user; it is set to
    /// 0700 so no one else can swap the helper.
    public static func install(in dir: URL) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var st = stat()
        guard lstat(dir.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR, st.st_uid == getuid() else {
            throw AskpassError.unsafeFolder(dir.path)
        }
        guard chmod(dir.path, 0o700) == 0 else { throw AskpassError.unsafeFolder(dir.path) }
        let url = dir.appendingPathComponent("askpass.js")
        try Data((script + "\n").utf8).write(to: url, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }
}

public enum AskpassError: Error, Equatable {
    /// Not a folder, a symlink, or owned by someone else.
    case unsafeFolder(String)
}
