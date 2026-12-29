// What keeps a disk from ejecting: the apps and tools of this account with a file or their working folder on it.
// Read-only. Processes of root (Spotlight, Time Machine) cannot be read, so an empty answer is not "nothing holds it".
import Darwin

/// One app, or one tool outside any app, that holds a disk.
public struct DiskHolder: Sendable, Equatable {
    /// "Photos", or the tool's own name: "zsh".
    public var name: String
    /// The app's bundle, when the app itself holds the disk. Nil for a tool: quitting the app it runs in would close
    /// far more than the tool.
    public var app: String?
    /// The app a tool runs in: "Terminal".
    public var inside: String?
    /// What it has open on the disk, or the folder it works in. Full paths, sorted, each once.
    public var paths: [String]

    public init(name: String, app: String?, inside: String? = nil, paths: [String]) {
        self.name = name
        self.app = app
        self.inside = inside
        self.paths = paths
    }
}

public enum DiskHolders {
    /// Everything of this account that holds the disk mounted at `mount`. Nil when the process list cannot be read.
    public static func read(on mount: String) -> [DiskHolder]? {
        guard let processes = OpenFilesReader.read(programs: true, skippingSelf: false) else { return nil }
        return make(processes, on: mount) { pid in
            let parent = ResponsiblePid.of(pid)
            return parent == pid ? nil : program(parent)
        }
    }

    /// `responsible`: the program of the process macOS holds responsible for another, nil when it is its own.
    static func make(
        _ processes: [ProcessOpenFiles], on mount: String, responsible: (pid_t) -> String?
    ) -> [DiskHolder] {
        let inside = mount.hasSuffix("/") ? mount : mount + "/"
        func isOn(_ path: String) -> Bool { path == mount || path.hasPrefix(inside) }

        var apps: [String: Set<String>] = [:]
        var tools: [(name: String, app: String?, paths: Set<String>)] = []
        for p in processes {
            // A watch (`O_EVTONLY`, as Finder keeps on open windows) does not stop an eject.
            var held = Set(p.files.filter { !$0.watchOnly && isOn($0.path) }.map(\.path))
            if let cwd = p.cwd, isOn(cwd) { held.insert(cwd) }
            if let program = p.program, isOn(program) { held.insert(program) }
            guard !held.isEmpty else { continue }

            if let own = p.program.flatMap(ProcessGroups.bundle(of:)) {
                if !isMacOSPart(own) { apps[own, default: []].formUnion(held) }
                continue
            }
            let parent = responsible(p.pid).flatMap(ProcessGroups.bundle(of:))
            if let program = p.program, isMacOSPart(program) {
                // macOS's helper working for an app counts as the app. On its own it lets go by itself.
                if let parent, !isMacOSPart(parent) { apps[parent, default: []].formUnion(held) }
                continue
            }
            if let i = tools.firstIndex(where: { $0.name == p.name && $0.app == parent }) {
                tools[i].paths.formUnion(held)
            } else {
                tools.append((p.name, parent, held))
            }
        }
        // An app that holds the disk itself has to go anyway, and what runs in it goes with it.
        var alone: [DiskHolder] = []
        for t in tools {
            if let app = t.app, apps[app] != nil {
                apps[app]?.formUnion(t.paths)
            } else {
                alone.append(DiskHolder(name: t.name, app: nil, inside: t.app.map(appName), paths: t.paths.sorted()))
            }
        }
        return (apps.map { DiskHolder(name: appName($0.key), app: $0.key, paths: $0.value.sorted()) } + alone)
            .sorted { ($0.name, $0.inside ?? "") < ($1.name, $1.inside ?? "") }
    }

    /// macOS's own services. Finder is not one of them here: a copy it is making is the person's to wait for.
    private static func isMacOSPart(_ path: String) -> Bool {
        path != "/System/Library/CoreServices/Finder.app"
            && (path.hasPrefix("/System/Library/") || path.hasPrefix("/usr/libexec/"))
    }

    private static func appName(_ bundle: String) -> String {
        String((bundle.split(separator: "/").last ?? "").dropLast(4))
    }

    private static func program(_ pid: pid_t) -> String? {
        var buf = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else { return nil }
        return String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
