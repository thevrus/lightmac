import Foundation

/// `~/.m2/repository` is a cache of downloads and the only copy of what `mvn install` or Gradle's `publishToMavenLocal`
/// put there: no server has those, and the source may be gone. Both tools leave `maven-metadata-local.xml` beside them.
/// Maven writes `_remote.repositories` beside what it downloads, so a library without one came some other way: kept too.
enum MavenLocal {
    static let marker = "maven-metadata-local.xml"
    static let downloaded = "_remote.repositories"

    static func held(_ found: [Scanner.Candidate]) -> [Scanner.Candidate] {
        found.map { c in
            guard c.rule.id == "maven.repo", let why = reason(c.path) else { return c }
            return c.held(at: .review, because: why)
        }
    }

    /// Why the repository waits for the person, or nil when all of it can be downloaded again. A folder that cannot be read may hold one.
    static func reason(_ root: String) -> String? {
        var folders = [root]
        while let folder = folders.popLast() {
            guard let entries = Dir.read(folder) else { return "a folder in it could not be read" }
            let names = Set(entries.map(\.name))
            if names.contains(marker) || (names.contains { $0.hasSuffix(".pom") || $0.hasSuffix(".jar") } && !names.contains(downloaded)) {
                return "may hold libraries built on this Mac, which no server has"
            }
            for e in entries {
                if e.isDir { folders.append(folder + "/" + e.name) }
            }
        }
        return nil
    }
}
