import Foundation

/// Xcode or Apple's Command Line Tools. The same two paths the scanner already trusts,
/// so a missing install never looks like a developer Mac.
public enum DeveloperTools {
    public static var installed: Bool {
        FileManager.default.fileExists(atPath: "/Library/Developer/CommandLineTools/usr/bin")
            || FileManager.default.fileExists(atPath: "/Applications/Xcode.app/Contents/Developer/usr/bin")
    }
}
