import CleanKit
import Foundation

extension BuildFolderControl {
    /// Build folders of a believable set of projects, for the screenshots. `check` answers at once, except for
    /// `CLM_DEMO=deps:checking`, where the biggest one is never done.
    static func demo(slow: Bool = false) -> BuildFolderControl {
        let all = demoFolders()
        return BuildFolderControl(
            list: {
                all.map { f in
                    var f = f
                    if f.state == .offered { f.state = .unchecked }
                    return f
                }
            },
            check: { paths, project, stop in
                if slow, project.hasSuffix("/engine") || project.hasSuffix("/weather-app") {
                    while !stop.stopped { try? await Task.sleep(for: .milliseconds(100)) }
                    return all.filter { paths.contains($0.path) }.map { f in
                        var f = f
                        f.state = .unchecked
                        return f
                    }
                }
                return all.filter { paths.contains($0.path) }
            })
    }

    private static func demoFolders(now: Date = Date()) -> [BuildFolder] {
        func folder(
            _ project: String, _ name: String, _ kind: String, _ rebuild: String, days: Int, gb: Double, cautions: [String] = [],
            _ state: BuildFolder.State = .offered
        ) -> BuildFolder {
            var m = Measure()
            m.bytes = UInt64(gb * 1e9)
            let root = Paths.home + "/Developer/" + project
            return BuildFolder(
                path: root + "/" + name, kind: kind, project: root, projectName: project, rebuild: rebuild,
                lastWorked: Int64(now.timeIntervalSince1970) - Int64(days) * 86400, measure: m, cautions: cautions, state: state)
        }
        let stays = "uncommitted changes in this project stay where they are"
        return [
            folder("engine", "target", "Rust target", "cargo build", days: 23, gb: 41.2),
            folder("engine", "bindings/target", "Rust target", "cargo build", days: 23, gb: 0.6, .held("git tracks files in it")),
            folder("sync-server", "target", "Rust target", "cargo build", days: 9, gb: 21.8, cautions: [stays]),
            folder("weather-app", ".build", "SwiftPM .build", "swift build", days: 61, gb: 2.4),
            folder("weather-app", "DerivedData", "DerivedData", "Build again in Xcode", days: 61, gb: 3.1),
            folder("blog", ".next", "Next.js output", "next build", days: 96, gb: 0.8),
            folder("ios-client", "android/app/build", "Gradle output", "./gradlew build", days: 330, gb: 1.2),
            folder(
                "studio", "target", "Rust target", "cargo build", days: 12, gb: 5.4, .held("holds a key (debug/certs/id_ed25519)")),
            folder(
                "notes", "target", "Rust target", "cargo build", days: 0, gb: 1.9, .held("you were working in notes 12 min ago")),
            folder("recorder", "build", "Gradle output", "./gradlew build", days: 40, gb: 0.7, .held("holds a database (app/data.sqlite)")),
        ]
    }
}

extension DependencyReport {
    static var demo: DependencyReport {
        var r = Fakes.dependencies
        func here(_ text: String) -> String { text.replacingOccurrences(of: "/Users/demo", with: Paths.home) }
        for i in r.projects.indices {
            r.projects[i].root = here(r.projects[i].root)
            r.projects[i].folders = r.projects[i].folders.map(here)
            r.projects[i].restore = here(r.projects[i].restore)
        }
        for i in r.skipped.indices { r.skipped[i].path = here(r.skipped[i].path) }
        return r
    }
}
