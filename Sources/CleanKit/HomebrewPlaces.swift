import Foundation

extension Paths {
    /// Where Homebrew lives, Apple silicon first, then Intel. These are the only prefixes it supports for casks.
    public static let homebrewPrefixes = ["/opt/homebrew", "/usr/local"]

    /// The saved copy of Homebrew's cask list, below the home folder: `~/<this>`. Written by BrewKit, read by the uninstaller.
    public static let homebrewCaskCacheRelative = supportFolderRelative + "/homebrew-api/cask.json"
}
