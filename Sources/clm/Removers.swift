import CleanExec
import CleanKit
import Foundation
import Uninstall

/// The one file of `clm` that builds the wide remover behind Uninstall, as the app builds it (`Services.removers`):
/// it may reach the Applications folder and, for the app being uninstalled, only that app's own `Caskroom/<token>`.
/// With `CLM_HOME` set, `TrashRemover` keeps to that home and its own Trash folder whatever the scope.
enum Removers {
    static func uninstall(_ env: UninstallEnvironment) -> UninstallRemover {
        UninstallRemover(inner: TrashRemover(scope: .uninstall(roots: env.removalRoots)), caskrooms: env.caskrooms)
    }

    /// What the uninstaller reads. With `CLM_ISOLATED=1` (a test run) only the home's folders are read: no system
    /// folders, signatures, LaunchServices, Spotlight or package receipts of the real Mac. The list of running programs
    /// is the real one: an empty list would hold every leftover as "could not check".
    static func environment() -> UninstallEnvironment {
        guard Paths.isolated else { return .live() }
        var env = UninstallEnvironment.fixture(root: Paths.home + "/.clm-isolated-system")
        env.home = Paths.home
        env.runningPaths = Live.runningPaths
        return env
    }
}
