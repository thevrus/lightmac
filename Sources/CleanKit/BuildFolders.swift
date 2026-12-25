// Build folders in projects (Rust `target`, Swift `.build`, DerivedData, `.turbo`, Gradle, ...) for the Developer
// page, where the user picks each one. The one-click clean keeps its own, bounded look (`Artifacts`) and reads
// nothing from here. Read-only: it finds, checks and measures, nothing more.
import Darwin
import Dispatch
import Foundation
import Synchronization

public struct BuildFolder: Codable, Sendable, Identifiable, Equatable {
    public enum State: Codable, Sendable, Equatable {
        /// Nothing speaks against it yet, but it was not read in full. Not offered.
        case unchecked
        /// Read in full: nothing in it but build output.
        case offered
        /// It stays, and why.
        case held(String)
    }
    public var id: String { path }
    public var path: String
    /// "Rust target", from the rule that found it.
    public var kind: String
    /// The repository it is in, or the folder around it.
    public var project: String
    public var projectName: String
    public var rebuild: String
    /// Newest edit or git activity in the project, seconds since 1970. 0 when nothing dates it.
    public var lastWorked: Int64
    /// Taken before the folder was read, so a later change shows as newer than this.
    public var measure: Measure
    /// What to know before picking it.
    public var cautions: [String]
    public var state: State
    /// What removing it alone frees: blocks shared with a copy elsewhere are not in it.
    public var bytes: UInt64 { measure.bytes }

    public init(
        path: String, kind: String, project: String, projectName: String, rebuild: String, lastWorked: Int64, measure: Measure,
        cautions: [String] = [], state: State = .unchecked
    ) {
        self.path = path
        self.kind = kind
        self.project = project
        self.projectName = projectName
        self.rebuild = rebuild
        self.lastWorked = lastWorked
        self.measure = measure
        self.cautions = cautions
        self.state = state
    }
}

/// Stops a check from another thread.
public final class StopFlag: Sendable {
    private let on = Atomic(false)
    public init() {}
    public func stop() { on.store(true, ordering: .relaxed) }
    public var stopped: Bool { on.load(ordering: .relaxed) }
}

/// Finds the build folders, and checks the ones the user may want to remove.
public struct BuildFolderGroup: Sendable {
    var rules: [Rule]
    public var config: ExpansionConfig
    /// nil is the time of each call: a check made minutes after the list must not judge by the old time.
    public var now: Int64?
    /// What the user chose never to see. nil reads `ignore.json` in the home folder at each call.
    public var ignore: IgnoreList?
    public var home = Paths.home
    public var isolated = Paths.isolated
    public var minBytes: UInt64 = 1 << 20
    /// Running processes. nil reads them from the system (never when isolated).
    public var processes: (@Sendable () -> [RunningProcess]?)?

    public init(catalog: Catalog) {
        rules = catalog.enabled
        config = catalog.expansion
    }

    /// Output a build makes again. Not installed packages (`DependencyGroup` has those, with their lockfiles), and
    /// not what only a person can make again (archives, local databases).
    static func isBuildFolder(_ rule: Rule) -> Bool {
        rule.kind == .artifact && rule.cost == .rebuild && rule.tier == nil && ["build", "xcode"].contains(rule.bucket)
    }

    /// The build folders of every project. None is offered yet: each is either held, or waits for `check`.
    public func list() -> [BuildFolder] {
        let matcher = ArtifactMatcher(rules)
        let hits = config.existingRoots(home: home, isolated: isolated)
            .flatMap { Artifacts.walk(root: $0, matcher: matcher, maxDepth: config.maxDepth) }
        let byProject = Dictionary(grouping: hits, by: Artifacts.projectRoot)
        let projects = byProject.keys.sorted()
        let look = look()
        var out = [[BuildFolder]](repeating: [], count: projects.count)
        out.withUnsafeMutableBufferPointer { out in
            let out = SendableBuffer(out)
            DispatchQueue.concurrentPerform(iterations: projects.count) { i in
                out.value[i] = judge(byProject[projects[i]] ?? [], project: projects[i], look: look)
            }
        }
        return out.flatMap { $0 }.filter { $0.bytes >= minBytes }.sorted { ($0.bytes, $1.path) > ($1.bytes, $0.path) }
    }

    /// Judges the folders again from the disk as it is now, and reads each one in full. A folder that is no longer
    /// one of the project's build folders is not in the answer. One that `stop` cut short stays `unchecked`.
    public func check(_ paths: Set<String>, project: String, stop: StopFlag = StopFlag()) -> [BuildFolder] {
        let roots = config.existingRoots(home: home, isolated: isolated)
        guard let root = roots.first(where: { IgnoreList.inside(project, $0) }) else { return [] }
        // All of the project's folders: one that git does not ignore is no change of the user's.
        let matcher = ArtifactMatcher(rules)
        let all = Artifacts.walk(entry: project, root: root, matcher: matcher, maxDepth: config.maxDepth)
        let hits = all.filter { Artifacts.projectRoot($0) == project }
        // The last edit at every depth, without what any build or package tool wrote, here or in a folder beside it.
        let edits = Artifacts.lastEdit(
            project, skipping: Set(all.map(\.path)), budget: Self.editBudget, matcher: matcher, stop: stop)
        let look = look()
        return judge(hits, project: project, look: look, only: paths, besides: all.map(\.path), lastEdit: edits.newest).map { folder in
            // A project too big to look through, or a stop, leaves the folder unchecked: never offered.
            guard folder.state == .unchecked, edits.complete else { return folder }
            var folder = folder
            switch BuildOutput(root: folder.path, git: look.git, rule: hits.first { $0.path == folder.path }?.rule.id ?? "").read(stop) {
            case .onlyOutput: folder.state = .offered
            case .holds(let why): folder.state = .held(why)
            case .stopped: break
            }
            return folder
        }
    }

    // MARK: Judging

    /// What every folder is judged with.
    private struct Look: Sendable {
        var git: Git
        /// nil when the list could not be read: then every folder stays.
        var running: [RunningProcess]?
        /// What the user's LaunchAgents run from (`LaunchAgentRefs`); nil when they could not be read.
        var agents: [(path: String, by: String)]?
        var ignore: IgnoreList
        var hidden: [(path: String, forms: Set<String>)]
        var now: Int64
    }

    private func look() -> Look {
        let ignore = ignore ?? IgnoreList.load(home: home)
        return Look(
            git: Git(runner: isolated ? .none : config.runner),
            running: isolated ? [] : (processes ?? Processes.workingDirectoriesOrNil)(), agents: LaunchAgentRefs.read(home: home),
            ignore: ignore,
            hidden: ignore.paths.map { ($0, IgnoreList.forms($0)) }, now: now ?? Int64(Date().timeIntervalSince1970))
    }

    /// Entries a check reads for the project's last edit before it gives up and leaves the folders unchecked.
    static let editBudget = 300_000

    /// `besides`: every build and package folder under the project, also another project's, so none of them dates it.
    /// `lastEdit` is a check's look at every depth, not only the few levels the list and the shared scan read, so a
    /// file edited deep inside still holds the folder.
    private func judge(
        _ hits: [Artifacts.Hit], project: String, look: Look, only: Set<String>? = nil, besides: [String] = [], lastEdit: Int64 = 0
    ) -> [BuildFolder] {
        let wanted = hits.filter {
            Self.isBuildFolder($0.rule) && only?.contains($0.path) ?? true && !look.ignore.hides(path: $0.path, rule: $0.rule.id)
        }
        guard !wanted.isEmpty else { return [] }
        let isRepo = hits.contains { $0.repo != nil }
        var facts = Artifacts.project(project, isRepo: isRepo, artifacts: hits.map(\.path) + besides, git: look.git)
        facts.activity = max(facts.activity, lastEdit)
        // A linked worktree keeps its git files outside the project.
        if let git = Dependencies.gitDir(project) {
            for f in ["index", "HEAD", "logs/HEAD"] { facts.activity = max(facts.activity, Dir.mtime(git + "/" + f) ?? 0) }
        }
        let name = (project as NSString).lastPathComponent
        let real = Paths.resolved(project)
        let busy = look.running?.first { $0.pid != getpid() && IgnoreList.inside($0.cwd, real) }
        // A LaunchAgent has no process while it waits for its next start.
        let agent =
            look.agents.map { LaunchAgentRefs.first(in: $0, inside: project).map { "\($0.by) runs from \(name)" } }
            ?? LaunchAgentRefs.unreadable
        return wanted.compactMap { hit in
            // A name like `dist` counts only when git ignores the folder.
            if hit.rule.ignored == true, look.git.isIgnored(hit.repo ?? project, hit.path) != true { return nil }
            var folder = BuildFolder(
                path: hit.path, kind: hit.rule.name, project: project, projectName: name,
                rebuild: hit.rule.rebuild ?? "Made again by the next build", lastWorked: facts.activity, measure: Walker.measure(hit.path))
            if let why = whyHeld(hit, facts: facts, name: name, busy: busy, agent: agent, measure: folder.measure, look: look) {
                folder.state = .held(why)
                return folder
            }
            if facts.dirty != nil { folder.cautions.append("uncommitted changes in this project stay where they are") }
            let age = max(0, look.now - facts.activity)
            if facts.activity > 0, age < Int64(Artifacts.activeProjectDays) * 86400 {
                folder.cautions.append("you worked in \(name) \(Scanner.span(age)) ago, so the next build starts from nothing")
            }
            if BuildOutput.isWeb(hit.rule.id) {
                folder.cautions.append("JavaScript you wrote into this folder yourself looks like its output and goes with it")
            }
            return folder
        }
    }

    /// Why a folder stays, as far as can be told without reading it in full. nil when nothing speaks against it.
    private func whyHeld(
        _ hit: Artifacts.Hit, facts: Artifacts.Project, name: String, busy: RunningProcess?, agent: String?, measure: Measure,
        look: Look
    ) -> String? {
        let forms = IgnoreList.forms(hit.path)
        if let why = look.ignore.damagedRefusal { return why }
        if let kept = look.hidden.first(where: { $0.forms.contains { r in forms.contains { IgnoreList.inside(r, $0) } } }) {
            return "holds \(Paths.tilde(kept.path)), which you chose to hide"
        }
        if hit.nestedRepo { return "holds its own git repository: a checkout, not build output" }
        let found = Scanner.Candidate(path: hit.path, rule: hit.rule, fromEach: false)
        if let why = KeepSafe.outsideHome(hit.path, home: home) ?? KeepSafe.onlyTagged(found, home: home) { return why }
        if let repo = hit.repo {
            let rel = Artifacts.relative(hit.path, to: repo)
            switch facts.tracked[rel] ?? look.git.hasTrackedFiles(repo, rel) {
            case true?: return "git tracks files in it"
            case nil: return "could not ask git whether it tracks files here"
            case false?: break
            }
            if facts.gitUnknown { return "could not read the git state of \(name)" }
            // With changes in the project, git itself has to say that the folder is none of them.
            if let dirty = facts.dirty, look.git.isIgnored(repo, hit.path) != true {
                return "\(name) has uncommitted changes (\(dirty)), and git does not ignore this folder"
            }
        }
        let hour: Int64 = 3600
        if facts.activity > 0, look.now - facts.activity < hour {
            return "you were working in \(name) \(Scanner.span(max(0, look.now - facts.activity))) ago"
        }
        guard look.running != nil else { return Processes.unreadable }
        if let busy { return Dependencies.busy(busy, in: name) }
        if let agent { return agent }
        if measure.errors > measure.inCloud { return "could not read everything inside it" }
        if measure.inCloud > 0 { return "part of it is in iCloud and was not read" }
        if measure.newest > 0, look.now - measure.newest < hour {
            return "a build wrote to it \(Scanner.span(max(0, look.now - measure.newest))) ago"
        }
        return nil
    }
}

// MARK: - Reading a build folder in full

/// Reads every folder in a build folder, at any depth and with no limit, for anything a build did not make: keys, a
/// database, source files, a folder tagged by hand, a repository. Links are never followed. Fails closed: what cannot
/// be read, or is not known as a tool's own, keeps the whole folder.
struct BuildOutput {
    enum Answer: Equatable { case onlyOutput, holds(String), stopped }

    let root: String
    let git: Git
    let rule: String

    /// A folder to read, and what is known of it from the ones above.
    private struct Place {
        var path: String
        /// From the build folder, "" for itself.
        var rel: String
        /// A tool writes source files here.
        var made = false
        /// SwiftPM's bare clones sit right in here.
        var clones = false
        var isClone = false
    }

    func read(_ stop: StopFlag = StopFlag()) -> Answer {
        var top = stat()
        guard lstat(root, &top) == 0, (top.st_mode & S_IFMT) == S_IFDIR else { return .holds("could not be read") }
        var stack = [Place(path: root, rel: "")]
        while let here = stack.popLast() {
            if stop.stopped { return .stopped }
            let shown = here.rel.isEmpty ? "it" : here.rel
            guard let entries = Dir.read(here.path) else { return .holds("could not check all of it: \(shown) could not be read") }
            if !here.isClone, Self.isBareRepo(entries) { return .holds("holds a git repository (\(shown))") }
            if KeepSafe.taggedByHand(here.path, entries) {
                return .holds(KeepSafe.holdsTagged((here.path as NSString).lastPathComponent))
            }
            // SwiftPM's and Xcode's package folder: the file that says which revision each checkout is at.
            let packages = entries.contains { $0.name == "workspace-state.json" && !$0.isDir && !$0.isSymlink }
            for e in entries {
                let rel = here.rel.isEmpty ? e.name : here.rel + "/" + e.name
                if Self.repositories.contains(e.name.lowercased()) { return .holds("holds a repository (\(shown))") }
                if e.isSymlink { continue }
                let path = here.path + "/" + e.name
                guard e.isDir else {
                    if let what = key(e.name, path) { return .holds("holds \(what) (\(rel))") }
                    if KeepSafe.isDatabase(e.name), !isToolDatabase(e.name, in: here.rel, packages: packages) {
                        return .holds("holds a database (\(rel))")
                    }
                    if !here.made, isSource(e.name) { return .holds("holds a file that may be your own work (\(rel))") }
                    continue
                }
                if KeepSafe.isDatabase(e.name) { return .holds("holds a database (\(rel))") }
                var st = stat()
                guard lstat(path, &st) == 0, st.st_dev == top.st_dev else { return .holds("holds another disk (\(rel))") }
                if packages, e.name == "checkouts" {
                    if let why = changedCheckout(path, state: here.path + "/workspace-state.json", stop) { return .holds(why) }
                    continue
                }
                stack.append(
                    Place(
                        path: path, rel: rel, made: here.made || isMade(e.name, in: here.rel, entries, packages: packages),
                        clones: packages && e.name == "repositories", isClone: here.clones))
            }
        }
        // Stopped during the last step: not everything was read.
        return stop.stopped ? .stopped : .onlyOutput
    }

    // MARK: What is the user's

    /// The folder a version control system keeps its history in: whatever holds one is a checkout, not output.
    static let repositories: Set<String> = [".git", ".hg", ".svn", ".jj", ".bzr"]

    static func isBareRepo(_ entries: [DirEntry]) -> Bool {
        func has(_ name: String, dir: Bool) -> Bool { entries.contains { $0.name == name && $0.isDir == dir } }
        return has("HEAD", dir: false) && has("objects", dir: true) && has("refs", dir: true)
    }

    private static let keyNames: Set<String> = ["id_rsa", "id_dsa", "id_ecdsa", "id_ed25519", ".netrc", ".npmrc", ".pypirc"]
    private static let keyExtensions: Set<String> = ["p12", "pfx", "p8", "jks", "keystore", "ppk", "gpg"]

    private func key(_ name: String, _ path: String) -> String? {
        let low = name.lowercased()
        if low.hasSuffix("keypair.json") { return "a keypair file" }
        if Self.keyNames.contains(low) || Self.keyExtensions.contains(Self.ext(low)) { return "a key" }
        if low == ".env" || low.hasPrefix(".env.") { return "settings with secrets" }
        // Both are also used for public certificates and other things: the file itself says.
        guard ["pem", "key"].contains(Self.ext(low)) else { return nil }
        return Dataless.offline {
            let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { return "a key that could not be read" }
            let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            guard let start = try? file.read(upToCount: 1 << 20) else { return "a key that could not be read" }
            return start.range(of: Data("PRIVATE KEY".utf8)) == nil ? nil : "a private key"
        }
    }

    private static let sources: Set<String> = [
        "swift", "rs", "m", "mm", "c", "cc", "cpp", "cxx", "h", "hh", "hpp", "hxx", "java", "kt", "kts", "scala", "go", "py", "rb",
        "php", "cs", "fs", "ex", "exs", "erl", "hs", "ml", "elm", "dart", "ts", "tsx", "jsx", "vue", "svelte", "sol", "sql", "lua",
        "jl", "pl", "sh", "zig", "nim", "proto", "graphql", "tf", "metal", "glsl", "wgsl", "xib", "storyboard", "ipynb", "md", "js",
        "mjs", "cjs",
        // Documents no build writes.
        "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "psd", "sketch", "fig", "blend",
    ]
    /// What a web build writes by the thousand.
    private static let webOutput: Set<String> = ["js", "mjs", "cjs", "md"]

    static func isWeb(_ rule: String) -> Bool { rule.hasPrefix("node.") }

    private func isSource(_ name: String) -> Bool {
        let low = name.lowercased()
        let ext = Self.ext(low)
        guard Self.sources.contains(ext) || Artifacts.manifests.contains(name) else { return false }
        if Self.isWeb(rule), Self.webOutput.contains(ext) || [".d.ts", ".d.mts", ".d.cts"].contains(where: low.hasSuffix) { return false }
        // The header the Swift compiler writes for Objective-C.
        if name.hasSuffix("-Swift.h") { return false }
        if rule.hasPrefix("dotnet."), [".assemblyinfo.cs", ".assemblyattributes.cs", ".g.cs"].contains(where: low.hasSuffix) {
            return false
        }
        return true
    }

    private static func ext(_ name: String) -> String {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return "" }
        return String(name[name.index(after: dot)...])
    }

    // MARK: What is a tool's

    /// Where a tool writes source files of its own. Known by the tool's other files beside it where it leaves any.
    private func isMade(_ name: String, in rel: String, _ beside: [DirEntry], packages: Bool) -> Bool {
        func has(_ n: String) -> Bool { beside.contains { $0.name == n } }
        // Xcode and SwiftPM: sources made during the build, module maps, finished products, binary packages, plugins.
        if name == "DerivedSources" || name == "GeneratedModuleMaps" || name == "CMakeFiles" { return true }
        if [".app", ".appex", ".framework", ".xcframework", ".bundle", ".xctest", ".derived"].contains(where: name.hasSuffix) {
            return true
        }
        if packages, name == "artifacts" { return true }
        if name == "outputs", rel == "plugins" || rel.hasSuffix("/plugins") { return true }
        if name == "include", rel.split(separator: "/").contains("Products") { return true }
        let top = rel.isEmpty
        switch rule {
        case _ where rule.hasPrefix("rust."):
            // A build script's own folder, rustdoc's pages, an installer made by Tauri.
            return (name == "out" && has("invoked.timestamp") && has("root-output"))
                || (name == "doc" && (Dir.read(root + (top ? "" : "/" + rel) + "/doc") ?? []).contains { $0.name == "static.files" })
                || (name == "bundle" && (has(".cargo-lock") || has(".fingerprint")))
        case _ where rule.hasPrefix("gradle."):
            return (top && ["generated", "reports", "kspCaches"].contains(name)) || (rel == "tmp" && name == "kapt3")
        case _ where rule.hasPrefix("xcode."): return top && name == "generated"
        case "maven.target": return top && ["generated-sources", "generated-test-sources"].contains(name)
        case "dart.tool": return top && ["flutter_build", "build"].contains(name) && has("package_config.json")
        case "node.next": return name == "types" && (top || rel == "dev")
        default: return false
        }
    }

    /// The build system's own records: llbuild's, and the index of the code that the editor searches.
    private func isToolDatabase(_ name: String, in rel: String, packages: Bool) -> Bool {
        if name == "build.db" { return packages || rel == "XCBuildData" || rel.hasSuffix("/XCBuildData") }
        guard name == "data.mdb" || name == "lock.mdb" else { return false }
        let path = "/" + rel + "/"
        return path.contains("/index/db/") || path.contains("/Index.noindex/")
    }

    /// Package checkouts are whole repositories. One is the tool's own only while git finds every file in it as the
    /// recorded revision has it, with nothing added, not even a file git ignores.
    private func changedCheckout(_ path: String, state: String, _ stop: StopFlag) -> String? {
        guard let entries = Dir.read(path), let data = FileManager.default.contents(atPath: state) else {
            return "could not check its package checkouts"
        }
        let record = String(decoding: data, as: UTF8.self)
        for e in entries where e.name != ".DS_Store" && !stop.stopped {
            guard e.isDir, !e.isSymlink else { return "holds a file that may be your own work (checkouts/\(e.name))" }
            let dir = path + "/" + e.name
            guard Paths.exists(dir + "/.git") else { return "holds a package checkout without its git state (\(e.name))" }
            guard let head = git.head(dir), let clean = git.isPristine(dir) else {
                return "could not ask git about the package checkout \(e.name)"
            }
            guard clean, !head.isEmpty, record.contains(head) else { return "holds a package checkout that was changed (\(e.name))" }
        }
        return nil
    }
}

extension Git {
    func head(_ repo: String) -> String? {
        guard let r = runner.run(["git", "-C", repo, "-c", "core.fsmonitor=false", "rev-parse", "HEAD"], timeout), r.status == 0 else {
            return nil
        }
        return r.output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// No changed, new or ignored file in `repo`. nil when git cannot say.
    func isPristine(_ repo: String) -> Bool? {
        let ask = ["status", "--porcelain=v1", "-z", "--untracked-files=all", "--ignored"]
        guard let r = runner.run(["git", "-C", repo, "-c", "core.fsmonitor=false"] + ask, timeout), r.status == 0 else { return nil }
        return r.output.isEmpty
    }
}
