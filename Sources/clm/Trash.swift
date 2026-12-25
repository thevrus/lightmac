import ArgumentParser
import CleanExec
import CleanKit
import Darwin
import Foundation

/// `rm` for AI coding agents, with a way back: the paths named go to the Trash through the same remover and journal as
/// a clean, so `clm undo` and the app's History put them back. Nothing is ever deleted here.
///
/// It shows no plan first, unlike every other command that moves files: the caller named each path, and the other thing
/// it would have run is `rm`. The remover's guard still decides where: a place it never cleans (`SafetyPage.neverHome`,
/// macOS, another disk, a file in use) stays where it is, with the reason. What a free pick in the app is also refused
/// for (`RemovalGuard.handPickRefusal`: unsaved work in a project, an `.app`, a `.git`) is not refused here: a build's
/// app and a file git never saved are just what an agent deletes, and the Trash is what makes that safe.
struct Trash: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "trash", abstract: ActionList.summary("trash"),
        discussion: "For AI coding agents, in place of rm. Undo with: clm undo <id>. To have an agent use it by itself: clm guard --help")

    @Argument(help: "Files or folders to move to the Trash. A folder goes whole.") var paths: [String]
    @Flag(
        name: [.customShort("r"), .customShort("R"), .customLong("recursive")],
        help: "Taken so `rm -r` can be rewritten word for word. A folder always goes whole.")
    var recursive = false
    @Flag(name: [.customShort("f"), .customLong("force")], help: "A path that is not there is not an error.") var force = false
    @Flag(help: "Print JSON (default when piped).") var json = false

    struct Output: Encodable {
        /// For `clm undo`. Absent when nothing moved.
        var id: String?
        var date: Date
        var count: Int
        var totalBytes: UInt64
        var moved: [MovedItem]
        /// Named, but still where it was, each with the reason. Any entry makes the command exit 1, or 2 when nothing moved.
        var failed: [Refusal]
        /// The command that puts everything back.
        var undo: String?
        /// What to do about `failed`.
        var note: String?
    }

    static let stayed =
        "Nothing was deleted. What is in `failed` is still where it was: tell the user which paths and why, and do not remove them another way."
    static let temporary = " Files under /tmp are temporary: `rm` with their full path is allowed."

    /// Why an agent's delete never takes this path, or nil when the remover's guard may judge it. Judged as written and
    /// as the disk locates its folder. It only narrows what that guard allows:
    /// - Clean's remover also reaches Applications; an agent's delete stays in the home folder and this account's own
    ///   temporary folders.
    /// - LightMac's own folder holds the journal: without it nothing here could be put back.
    /// - One app's whole data folder goes through Uninstall, as for a free pick in the app
    ///   (`RemovalGuard.handPickRefusal`, whose other refusals are not taken over: see `Trash`).
    static func keptReason(_ path: String) -> String? {
        func both(_ p: String) -> [String] { Array(Set([p, Paths.real(p) ?? p].map(Paths.fold))) }
        let parent = (path as NSString).deletingLastPathComponent
        let names = [path, (Paths.real(parent) ?? parent) + "/" + (path as NSString).lastPathComponent].map(Paths.fold)
        let homes = both(Paths.home)
        let roots = homes + (TrashRemover.sandboxed ? [] : Paths.perUserFolders.flatMap(both))
        guard names.allSatisfy({ n in roots.contains { n.hasPrefix($0 + "/") } }) else { return "outside your home folder" }
        let own = both(Paths.supportFolder)
        for n in names {
            if own.contains(where: { n == $0 || n.hasPrefix($0 + "/") }) {
                return "LightMac's own folder, which holds the record that makes Undo work"
            }
            for h in homes where n.hasPrefix(h + "/") {
                let parts = n.dropFirst(h.count + 1).split(separator: "/").map(String.init)
                let above = parts.dropLast().joined(separator: "/")
                let wholeApp = ["library/containers", "library/group containers", "library/application support"].contains(above)
                // A sandboxed app keeps everything in its container's `Data`.
                let inside: [[String]] = [[], ["documents"], ["library"], ["library", "application support"]]
                let wholeData =
                    parts.count >= 4 && parts[0] == "library" && parts[1] == "containers" && parts[3] == "data"
                    && inside.contains(Array(parts.dropFirst(4)))
                if wholeApp || wholeData { return "all of an app's saved data. To remove an app with its data, use Uninstall in LightMac" }
            }
        }
        return nil
    }

    static func item(_ path: String, bytes: UInt64) -> Item {
        Item.picked(path: path, bytes: bytes, name: (path as NSString).lastPathComponent, reason: "an agent removed it")
    }

    func run() throws {
        try CLIError.checkMayMove()
        // As root the Trash and the journal would be root's, and the user's own Undo could not reach them.
        guard geteuid() != 0 else { throw CLIError.refused("clm trash does not run as root. Run it as yourself, without sudo.") }
        var failed: [Refusal] = []
        var items: [Item] = []
        var seen = Set<String>()
        for raw in paths {
            let parts = raw.split(separator: "/")
            // As `rm` does: the folder you are in is never named by a dot. And no `..` anywhere: after a link it names
            // another file than the one the words spell, and the path is tidied by its words.
            guard !raw.isEmpty, parts.last != ".", !parts.contains("..") else {
                failed.append(Refusal(path: raw, reason: "name the file or folder itself, with no \"..\" in the path"))
                continue
            }
            let path = Clean.pickPath(raw)
            guard path.hasPrefix("/"), seen.insert(path).inserted else { continue }
            var st = stat()
            guard lstat(path, &st) == 0 else {
                if !force { failed.append(Refusal(path: path, reason: "no such file or folder")) }
                continue
            }
            if let why = Self.keptReason(path) {
                failed.append(Refusal(path: path, reason: why))
                continue
            }
            items.append(Self.item(path, bytes: 0))
        }
        let remover = TrashRemover(scope: .clean)
        // Planned twice: what the guard keeps is never measured (a whole `~/Library` would take minutes), and what
        // goes is recorded with its size.
        let going = remover.plan(items, maxTier: .idle, picked: Set(items.map(\.path)))
        failed += going.refused
        items = going.items.map { Self.item($0.path, bytes: Walker.measure($0.path).bytes) }
        let plan = remover.plan(items, maxTier: .idle, picked: Set(items.map(\.path)))
        let record = try remover.executeNow(plan)
        failed += record.refused
        let id = record.moved.isEmpty ? nil : record.id
        var note = failed.isEmpty ? nil : Self.stayed
        if failed.contains(where: { $0.path.hasPrefix("/tmp/") || $0.path.hasPrefix("/private/tmp/") }) { note? += Self.temporary }
        if wantsJSON(json) {
            try printJSON(
                Output(
                    id: id, date: record.date, count: record.moved.count, totalBytes: record.bytes, moved: record.moved, failed: failed,
                    undo: id.map { "clm undo \($0)" }, note: note))
        } else {
            print("Moved \(human(record.bytes)) in \(record.moved.count) items to the Trash.")
            if let id { print("Undo with: clm undo \(id)") }
            printReasons("still where it was", failed)
            if let note { print("\n" + note) }
        }
        guard !failed.isEmpty else { return }
        let said = "\(failed.count) of the named paths stayed where they were. `failed` says why for each."
        if record.moved.isEmpty { throw CLIError.refused("Nothing moved. " + said) }
        throw CLIError.failed("Moved \(record.moved.count) items; " + said)
    }
}

extension AgentGuard.Agent: ExpressibleByArgument {}

/// The hook an AI coding agent calls before it runs a shell command (`AgentGuard`). It reads the agent's JSON on stdin
/// and answers in that agent's own format. It moves nothing and changes no file: `--setup` only prints.
struct Guard: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "guard",
        abstract: "For an AI coding agent's hook: stop a shell command that deletes files for good, and point the agent to clm trash.",
        discussion: """
            An agent calls it before each shell command, with the command as JSON on stdin. rm, find -delete and
            git clean -f are stopped, and the agent is told to use `clm trash`, which `clm undo` can put back.
            Deletes inside temporary folders run as they are. Reads only: it moves nothing.

            To turn it on, add what `clm guard --agent <name> --setup` prints to that agent's hook file.
            """)

    @Option(help: "Whose hook format to speak: claude, codex or cursor.") var agent: AgentGuard.Agent
    @Flag(help: "Print the lines to add to the agent's hook file, and where it is. Changes nothing.") var setup = false

    /// How an agent should call this program: by name when the shell finds it, else by its full path.
    static func callName() -> String {
        let here = URL(fileURLWithPath: binary).resolvingSymlinksInPath().path
        for dir in (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":") {
            let found = URL(fileURLWithPath: String(dir) + "/clm").resolvingSymlinksInPath().path
            if FileManager.default.isExecutableFile(atPath: found) { return found == here ? "clm" : AgentGuard.shellWord(here) }
        }
        return AgentGuard.shellWord(here)
    }

    func run() throws {
        if setup {
            let s = AgentGuard.setup(agent: agent, binary: URL(fileURLWithPath: binary).resolvingSymlinksInPath().path)
            print("Add this to \(s.file) (merge it with what is there):\n")
            print(s.json)
            if let note = s.note { print("\n" + note) }
            return
        }
        let input = FileHandle.standardInput.readDataToEndOfFile()
        let reply = AgentGuard.respond(agent: agent, input: input, clm: Self.callName())
        if !reply.isEmpty { print(reply) }
    }
}
