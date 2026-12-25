import CleanKit

/// What an uninstall may offer, the same for the app and `clm uninstall --dry-run`: the ignore list's leftovers stay,
/// and a trashed app's bundle is not part of it.
extension InstalledApp {
    /// An app the user dragged to the Trash: only its leftovers can go, the bundle is already in the Trash.
    /// In one of `folders`, or in this user's Trash on another volume (`/Volumes/X/.Trashes/<uid>`).
    /// A folder a project calls `.Trash` is not the Trash.
    public func isTrashed(in folders: [String]) -> Bool { AskTools.inTrash(path, folders: folders) }
}

extension UninstallPlan {
    public func offered(_ ignore: IgnoreList) -> UninstallPlan {
        var out = self
        out.leftovers = []
        for leftover in leftovers {
            if let why = ignore.refusal(path: leftover.path) {
                out.kept.append(Refusal(path: leftover.path, reason: why.sentence))
            } else {
                out.leftovers.append(leftover)
            }
        }
        return out
    }

    /// Why nothing of this uninstall may go: the ignore list covers the app itself. Nil for a trashed app, whose
    /// bundle is not part of the plan, and when the app is not hidden.
    public func appRefusal(_ ignore: IgnoreList, folders: [String] = [Paths.home + "/.Trash"]) -> String? {
        guard !app.isTrashed(in: folders), let why = ignore.refusal(path: app.path) else { return nil }
        return ignore.damaged ? why : "\(why). Choose Show Again for it in Settings > Hidden first"
    }
}
