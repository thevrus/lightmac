import Darwin
import Foundation

extension Providers {
    /// Crash dumps a Chromium or Electron app kept to send and never sent: `<app>/Crashpad/pending/*.dmp`, one item per
    /// file, each held while the app that wrote it runs. The folder and anything else in it stay.
    /// A provider and not a path rule, because one rule's `running_apps` would hold every app's dumps while any one runs.
    static func crashpadPending(_ rule: Rule, home: String, isolated: Bool) -> [Scanner.Candidate] {
        let support = home + "/Library/Application Support/"
        guard let realHome = Paths.real(home), let volume = device(realHome) else { return [] }
        let except = rule.paramList("except").flatMap { Paths.glob(Baseline.expand($0, home: home)) }
        lazy var apps = AppIndex(AppIndex.scan(home: home, isolated: isolated))
        var seen = Set<String>()
        var out: [Scanner.Candidate] = []
        for raw in rule.paramList("paths") {
            for folder in Paths.glob(Baseline.expand(raw, home: home)) where folder.hasPrefix(support) {
                if except.contains(where: { Paths.isAtOrInside(folder, $0) }) { continue }
                // A link may lead anywhere: the folder must really be where its path says, on the home's volume.
                guard Paths.isDir(folder), let real = Paths.real(folder), real == realHome + folder.dropFirst(home.count),
                    device(real) == volume, seen.insert(real).inserted
                else { continue }
                let dumps = (Dir.read(folder) ?? []).map(\.name).filter { $0.hasSuffix(".dmp") && isRegularFile(folder + "/" + $0) }
                guard !dumps.isEmpty else { continue }

                // "Slack", "Foo/User Data", "Figma/DesktopProfile/v45": the app's folder is one of these.
                let folders = folder.dropFirst(support.count).split(separator: "/").map(String.init).dropLast(2)
                    .filter { $0 != "User Data" }
                let owners = folders.compactMap { apps.owner(of: $0, vendor: false) }
                var owned = rule
                owned.running_apps = processNames(folders: folders, owners: owners)
                let app = owners.last?.name ?? folders.first ?? "App"
                var verdict = Verdict(label: "\(app) crash reports not sent")
                // And whatever its process is called, an open Chromium or Electron profile holds a lock.
                if profileFolders(above: folder, under: support).contains(where: profileIsOpen) {
                    verdict.floor = .hot
                    verdict.reasons = ["\(app) is open"]
                }
                out += dumps.sorted().map {
                    Scanner.Candidate(path: folder + "/" + $0, rule: owned, fromEach: false, verdict: verdict)
                }
            }
        }
        return out
    }

    /// The folders from the one that holds `Crashpad` up to the app's own in Application Support.
    private static func profileFolders(above pending: String, under support: String) -> [String] {
        var out: [String] = []
        var dir = ((pending as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent
        while dir.hasPrefix(support) {
            out.append(dir)
            dir = (dir as NSString).deletingLastPathComponent
        }
        return out
    }

    /// What the app's process may be called: like its executable, its name, or its folders ("discord" runs as "Discord",
    /// "maestro-studio" as "Maestro Studio").
    private static func processNames(folders: [String], owners: [InstalledApp]) -> [String] {
        let named = (folders + [folders.joined(separator: " ")]).flatMap { [$0, $0.replacingOccurrences(of: "-", with: " ")] }
        let all = named + named.map(\.capitalized) + owners.map(\.name) + owners.compactMap(executable)
        var seen = Set<String>()
        return all.filter { seen.insert($0).inserted }
    }
}
