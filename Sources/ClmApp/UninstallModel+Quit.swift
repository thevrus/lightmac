import AppKit
import CleanKit
import Uninstall

extension UninstallModel {
    /// Asks it to quit, never forces it, and looks again once it is gone.
    func quit(_ running: NSRunningApplication) {
        running.terminate()
        Task {
            for _ in 0..<50 where !running.isTerminated { try? await Task.sleep(for: .milliseconds(100)) }
            await quitApp()
        }
    }

    /// Without Full Disk Access every app would repeat the same line: the page says it once, on top.
    static func notes(_ notes: [String], fullDiskAccess: Bool?) -> [String] {
        fullDiskAccess == false ? notes.filter { !LeftoverUninstaller.isAboutAccess($0) } : notes
    }
}
