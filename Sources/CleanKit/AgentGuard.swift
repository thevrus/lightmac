// What LightMac's hook says about a shell command an AI coding agent is about to run: let it run, or stop it
// because it deletes files for good, and say what to run instead (`clm trash`, which the journal can undo).
// It only reads the command's text and never runs or moves anything. A seat belt, not a wall: a command it cannot
// read runs as it would without the hook.
import Darwin
import Foundation

public enum AgentGuard {
    public enum Verdict: Equatable, Sendable {
        case allow
        /// Only the person can decide: it deletes for good in a place `clm trash` never takes, so there is no way back
        /// to offer. An agent whose hooks cannot ask gets a denial that says to leave it to the user (`respond`).
        case ask(String)
        case deny(String)
    }

    /// The agents whose hook formats `respond` speaks.
    public enum Agent: String, CaseIterable, Sendable { case claude, codex, cursor }

    /// One word of a command. `plain` is false when the shell fills part of it in (`$x`, `$(…)`, backticks).
    struct Word: Equatable {
        var text = ""
        var plain = true
    }

    static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "ksh"]
    static let keywords: Set<String> = ["if", "then", "else", "elif", "do", "while", "until", "!", "{", "}", "time", "fi", "done"]
    /// Programs that delete what they are given.
    static let deleters: Set<String> = ["unlink", "rm"]
    static let maxDepth = 4

    // MARK: - The verdict

    /// Where a delete needs no undo: temporary folders macOS clears by itself. Both spellings of each. The account's
    /// own one is asked of macOS (`confstr`), never of `TMPDIR`, which anything can set; its cache folder is not one.
    public static func tempRoots() -> [String] {
        var out = ["/tmp", "/private/tmp"]
        for f in Paths.perUserFolders where f.hasSuffix("/T") {
            out.append(f)
            out.append(f.hasPrefix("/private/") ? String(f.dropFirst(8)) : "/private" + f)
        }
        return out
    }

    /// `cwd` is where the command starts; `clm` is how the agent should call this program in the advice.
    public static func verdict(
        command: String, cwd: String? = nil, tempRoots: [String] = tempRoots(), home: String = Paths.home, clm: String = "clm"
    ) -> Verdict {
        verdict(command, Context(cwd: cwd, tempRoots: tempRoots, home: home, clm: clm), depth: 0)
    }

    struct Context {
        var cwd: String?
        var tempRoots: [String]
        var home: String
        var clm: String
    }

    private static func verdict(_ command: String, _ context: Context, depth: Int) -> Verdict {
        guard depth <= maxDepth else { return .allow }
        let lexer = Lexer(withoutHeredocBodies(command))
        lexer.read()
        var context = context
        // After a `cd` a relative path no longer starts at `cwd`. Any word counts (`if cd …`, `{ cd …`, `builtin cd`),
        // and so does a flag that starts a program elsewhere (`env -C`, `sudo -D`).
        let moves: Set<String> = ["cd", "chdir", "pushd", "popd", "-C", "-D"]
        if lexer.commands.contains(where: { $0.contains { moves.contains($0.text) } }) { context.cwd = nil }
        // One command that must stop stops the line; else one the person must decide makes it a question.
        var question: Verdict?
        for words in lexer.commands {
            switch judge(words, context, depth: depth) {
            case .allow: continue
            case .deny(let why): return .deny(why)
            case .ask(let why): question = question ?? .ask(why)
            }
        }
        return question ?? .allow
    }

    private static func base(_ text: String) -> String { (text as NSString).lastPathComponent }

    private static func isAssignment(_ text: String) -> Bool {
        guard let eq = text.firstIndex(of: "="), eq != text.startIndex else { return false }
        return text[..<eq].allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" } && !(text.first?.isNumber ?? true)
    }

    /// Drops flags from the front; a flag in `taking` also drops the word after it.
    private static func dropFlags(_ w: inout ArraySlice<Word>, taking: Set<String> = []) {
        while let f = w.first, f.text.hasPrefix("-"), f.text != "-" {
            w = w.dropFirst()
            if f.text == "--" { return }
            if taking.contains(f.text) { w = w.dropFirst() }
        }
    }

    private static func judge(_ words: [Word], _ context: Context, depth: Int) -> Verdict {
        guard depth <= maxDepth else { return .allow }
        var w = ArraySlice(words)
        var viaXargs = false
        // What stands before the program: `FOO=1`, `sudo`, `env`, `xargs`, `then`.
        strip: while let first = w.first {
            if isAssignment(first.text) || keywords.contains(first.text) {
                w = w.dropFirst()
                // `time -p rm x`: the flag is time's.
                if first.text == "time" { dropFlags(&w) }
                continue
            }
            guard first.plain else { return .allow }
            switch base(first.text) {
            case "sudo", "doas":
                w = w.dropFirst()
                dropFlags(&w, taking: ["-u", "-g", "-h", "-p", "-C", "-U", "-D", "-R", "-T", "-r", "-t"])
            case "command", "builtin", "exec", "nohup", "noglob", "nocorrect", "stdbuf":
                w = w.dropFirst()
                dropFlags(&w, taking: ["-a"])
            case "timeout", "gtimeout":
                // After its flags comes how long, then the program.
                w = w.dropFirst()
                dropFlags(&w, taking: ["-s", "-k", "--signal", "--kill-after"])
                w = w.dropFirst()
            case "nice":
                w = w.dropFirst()
                dropFlags(&w, taking: ["-n"])
            case "env":
                w = w.dropFirst()
                dropFlags(&w, taking: ["-u", "-C", "-P", "-S"])
            case "xargs":
                viaXargs = true
                w = w.dropFirst()
                dropFlags(&w, taking: ["-n", "-I", "-P", "-L", "-s", "-E", "-d", "-R", "-S", "-J"])
            default: break strip
            }
        }
        guard let program = w.first, program.plain else { return .allow }
        let args = Array(w.dropFirst())
        let name = base(program.text)
        if shells.contains(name) {
            // `bash -lc '…'`: the words after the flag that holds `c` are a script.
            var skip = false
            for (i, a) in args.enumerated() {
                if skip {
                    skip = false
                    continue
                }
                if a.text.hasPrefix("--") { continue }
                guard a.text.hasPrefix("-") || a.text.hasPrefix("+") else { break }
                // `-o pipefail` takes a word of its own.
                if a.text == "-o" || a.text == "+o" {
                    skip = true
                } else if a.text.hasPrefix("-"), a.text.contains("c"), i + 1 < args.count {
                    return verdict(args[i + 1].text, context, depth: depth + 1)
                }
            }
            return .allow
        }
        switch name {
        case "eval":
            return verdict(args.map(\.text).joined(separator: " "), context, depth: depth + 1)
        case _ where deleters.contains(name):
            var operands: [Word] = []
            var onlyPaths = false
            for a in args {
                if !onlyPaths, a.text == "--" {
                    onlyPaths = true
                } else if onlyPaths || !a.text.hasPrefix("-") || a.text == "-" {
                    operands.append(a)
                }
            }
            // Through xargs the paths come from another program: nothing here says where they are.
            if viaXargs { return .deny(rmAdvice(context.clm)) }
            if operands.isEmpty || operands.allSatisfy({ isTemporary($0, context) }) { return .allow }
            // `clm trash` would keep every one of them, so sending the agent there leads nowhere.
            if operands.allSatisfy({ isKeptPlace($0, context) }) { return .ask(keptNotice) }
            return .deny(rmAdvice(context.clm))
        case "find", "gfind":
            // Where it looks comes first. All of it temporary: whatever it deletes there needs no undo, and
            // `clm trash` would not take it.
            // Not when it is told to follow links: then it deletes wherever they lead. Nor with `-f`, which names
            // one more place to look after the flags.
            let starts = args.prefix { !$0.text.hasPrefix("-") && !["(", "!"].contains($0.text) }
            let follows = args.contains { ["-follow", "-L", "-H", "-f"].contains($0.text) }
            if !follows, !starts.isEmpty, starts.allSatisfy({ isTemporary($0, context) }) { return .allow }
            if args.contains(where: { $0.text == "-delete" }) { return .deny(findAdvice(context.clm)) }
            for (i, a) in args.enumerated() where ["-exec", "-execdir", "-ok", "-okdir"].contains(a.text) {
                // What it runs for each file is a command of its own: `rm {}`, or `sh -c 'rm …'`.
                let run = args[(i + 1)...].prefix { $0.text != ";" && $0.text != "+" }
                if judge(Array(run), context, depth: depth + 1) != .allow { return .deny(findAdvice(context.clm)) }
            }
            return .allow
        case "git":
            var rest = ArraySlice(args)
            dropFlags(&rest, taking: ["-C", "-c", "--git-dir", "--work-tree", "--namespace"])
            guard rest.first?.text == "clean" else { return .allow }
            let flags = rest.dropFirst().map(\.text).filter { $0.hasPrefix("-") }
            func has(_ long: String, _ short: Character) -> Bool {
                flags.contains { $0 == long || (!$0.hasPrefix("--") && $0.contains(short)) }
            }
            // A dry run only lists; `-i` asks; without `-f` git itself refuses.
            if has("--dry-run", "n") || has("--interactive", "i") || !has("--force", "f") { return .allow }
            return .deny(gitCleanAdvice(context.clm))
        default:
            return .allow
        }
    }

    /// The path a word names, when the command spells it out: full, or from a known `cwd`, or from `~/` when `tilde`.
    /// nil when the shell fills it in or can make several paths of it (`$x`, `{a,b}`), and for any `..`: after a link
    /// that leaves the folder the words name.
    private static func spelledPath(_ word: Word, _ context: Context, tilde: Bool = false) -> String? {
        guard word.plain, !word.text.isEmpty, !word.text.contains("{") else { return nil }
        var text = word.text
        if text.hasPrefix("~") {
            guard tilde, text == "~" || text.hasPrefix("~/") else { return nil }
            text = context.home + text.dropFirst()
        } else if !text.hasPrefix("/") {
            guard let cwd = context.cwd, cwd.hasPrefix("/") else { return nil }
            text = cwd + "/" + text
        }
        let parts = text.split(separator: "/").filter { $0 != "." }
        return parts.contains("..") ? nil : "/" + parts.joined(separator: "/")
    }

    /// The path with every folder that exists named as the disk names it, links followed, and the rest as written.
    private static func located(_ path: String) -> String {
        var head = path
        var tail: [String] = []
        while head.count > 1 {
            if let real = Paths.real(head) { return ([real == "/" ? "" : real] + tail.reversed()).joined(separator: "/") }
            tail.append((head as NSString).lastPathComponent)
            head = (head as NSString).deletingLastPathComponent
        }
        return path
    }

    /// Spelled out in the command and inside a temporary folder, by its words and on the disk: a link on the way,
    /// or the path itself when a closing slash makes the shell follow it, may lead into the home folder.
    private static func isTemporary(_ word: Word, _ context: Context) -> Bool {
        guard let path = spelledPath(word, context) else { return false }
        func inside(_ p: String) -> Bool { context.tempRoots.contains { p.hasPrefix($0 + "/") } }
        guard inside(path) else { return false }
        // A closing `/` or `/.` makes the shell go through the name, link or not. So does `.`: the folder the
        // command runs in, which may itself be a link.
        let through = word.text.hasSuffix("/") || word.text.hasSuffix("/.") || word.text == "."
        // A pattern stands for names nobody can read here: only in the last part, where each match is just a name
        // in a folder that was checked, and never gone through.
        let isPattern: (Substring) -> Bool = { $0.contains { "*?[".contains($0) } }
        let parts = path.split(separator: "/")
        if parts.contains(where: isPattern), through || parts.dropLast().contains(where: isPattern) { return false }
        let folder = located((path as NSString).deletingLastPathComponent)
        guard inside(folder) || context.tempRoots.contains(folder) else { return false }
        if through, let real = Paths.real(path), !inside(real) { return false }
        return true
    }

    /// Spelled out in the command, and in a place `clm trash` keeps whatever the file: outside the home folder, a loose
    /// file right in it, in a folder LightMac never cleans (`SafetyPage.neverHome`), or on another disk. A plain no
    /// stays a plain no: the home folder itself, anything that holds it, macOS's own top folders, a folder right in the
    /// home (`~/Developer`, `~/Library`), and patterns (`*`), which are not judged.
    private static func isKeptPlace(_ word: Word, _ context: Context) -> Bool {
        guard !word.text.contains(where: { "*?[".contains($0) }), let path = spelledPath(word, context, tilde: true) else { return false }
        let homes = Set([context.home, Paths.real(context.home) ?? context.home].map(Paths.fold))
        // The same disk under its other name, which `realpath` leaves as it is: `/System/Volumes/Data/Users` is `/Users`.
        let data = "/system/volumes/data"
        let names = Set(
            [path, located(path)].map(Paths.fold).map { n in
                n == data ? "/" : n.hasPrefix(data + "/") ? String(n.dropFirst(data.count)) : n
            })
        let never: Set<String> = ["/", "/system", "/system/volumes"]
        if names.contains(where: { n in never.contains(n) || homes.contains { $0 == n || Paths.isInside($0, n) } }) { return false }
        // This account's own temporary and cache folders: `clm trash` takes what is in them.
        let own = Paths.perUserFolders.flatMap { [$0, Paths.real($0) ?? $0] }.map(Paths.fold)
        func inHome(_ n: String) -> Bool { homes.contains { Paths.isInside(n, $0) } }
        if names.contains(where: { n in !inHome(n) && own.contains { Paths.isInside(n, $0) } }) { return false }
        var there = stat()
        let found = lstat(path, &there) == 0
        for n in names {
            guard let home = homes.first(where: { Paths.isInside(n, $0) }) else { return true }
            let rel = String(n.dropFirst(home.count + 1))
            if !rel.contains("/") { return !(found && there.st_mode & S_IFMT == S_IFDIR) }
            if SafetyPage.neverHome.contains(where: { rel == Paths.fold($0.place) || Paths.isInside(rel, Paths.fold($0.place)) }) {
                return true
            }
        }
        var here = stat()
        return found && lstat(context.home, &here) == 0 && here.st_dev != there.st_dev
    }

    // MARK: - What the agent is told

    static func rmAdvice(_ clm: String) -> String {
        "Stopped by LightMac: this would delete files for good. Run it again with `\(clm) trash` in place of `rm`, with the same "
            + "paths (-r and -f are accepted) and without sudo. The files go to the Trash, and `\(clm) undo <id>` puts them back. If `\(clm) trash` "
            + "keeps a path, leave it where it is and tell the user why; do not delete it another way."
    }

    /// What the person reads when asked, and the agent with it.
    static let keptNotice =
        "LightMac cannot move this to the Trash: it is in a place it never touches (Documents, Desktop and the like, keys, "
        + "another disk, or outside your home folder). If you allow it, the files are deleted for good and cannot be put back."

    /// For an agent whose hooks cannot ask the person.
    static let keptAdvice =
        "Stopped by LightMac: this would delete files for good, and they are in a place `clm trash` never takes (Documents, "
        + "Desktop and the like, keys, another disk, or outside the home folder). Do not delete them another way. Ask the user "
        + "to remove them themselves."

    static func findAdvice(_ clm: String) -> String {
        "Stopped by LightMac: this find would delete files for good. Move them to the Trash instead, where they can be put back: "
            + "replace `-delete` or `-exec rm …` with `-print0 | xargs -0 \(clm) trash`. `\(clm) undo <id>` puts them back."
    }

    static func gitCleanAdvice(_ clm: String) -> String {
        "Stopped by LightMac: git clean deletes files git never saved, for good. List them with `git clean -n` and the same "
            + "options, then move the ones that should go with `\(clm) trash <paths>`. `\(clm) undo <id>` puts them back."
    }

    // MARK: - The agents' hook formats

    /// What to print for the agent's hook call `input` (its JSON on stdin). Empty means print nothing: the command runs.
    /// Anything that cannot be read lets the command run.
    public static func respond(
        agent: Agent, input: Data, tempRoots: [String] = tempRoots(), home: String = Paths.home, clm: String = "clm"
    ) -> String {
        let call = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any] ?? [:]
        let command: String?
        switch agent {
        case .claude, .codex:
            // Only the shell tool. A hook set without a matcher is asked about every tool.
            let tool = call["tool_name"] as? String
            command = tool == nil || tool == "Bash" ? (call["tool_input"] as? [String: Any])?["command"] as? String : nil
        case .cursor:
            command = call["command"] as? String
        }
        // Codex's `cwd` is the session's: where this one command starts counts first, when it says so.
        let tool = agent == .codex ? call["tool_input"] as? [String: Any] : nil
        let cwd = tool?["workdir"] as? String ?? tool?["cwd"] as? String ?? call["cwd"] as? String
        var verdict = command.map { verdict(command: $0, cwd: cwd, tempRoots: tempRoots, home: home, clm: clm) } ?? .allow
        // Codex reads "ask" and then runs the command anyway (its docs: "parsed but not supported yet").
        if agent == .codex, case .ask = verdict { verdict = .deny(keptAdvice) }
        let reply: [String: Any]
        switch (agent, verdict) {
        // Nothing printed lets the command go on to the agent's own approval. An explicit "allow" is never sent:
        // Cursor's documentation does not rule out that it answers the question in the person's place.
        case (_, .allow): return ""
        case (.claude, .deny(let why)), (.codex, .deny(let why)):
            reply = [
                "hookSpecificOutput": [
                    "hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": why,
                ]
            ]
        case (.claude, .ask(let why)), (.codex, .ask(let why)):
            reply = [
                "hookSpecificOutput": [
                    "hookEventName": "PreToolUse", "permissionDecision": "ask", "permissionDecisionReason": why,
                ]
            ]
        case (.cursor, .ask(let why)): reply = ["permission": "ask", "agent_message": why, "user_message": why]
        case (.cursor, .deny(let why)):
            reply = [
                "permission": "deny", "agent_message": why,
                "user_message": "LightMac stopped a delete that could not be undone and asked the agent to use the Trash.",
            ]
        }
        let data = try? JSONSerialization.data(withJSONObject: reply, options: [.sortedKeys, .withoutEscapingSlashes])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    /// Where the agent keeps its hooks, the lines to put there, and what else it needs. `binary` is this program's full path.
    public static func setup(agent: Agent, binary: String) -> (file: String, json: String, note: String?) {
        let run = shellWord(binary) + " guard --agent \(agent.rawValue)"
        let object: [String: Any]
        let file: String
        var note: String?
        switch agent {
        case .claude, .codex:
            // Codex reads the matcher as a pattern; Claude Code as the tool's name.
            let matcher = agent == .codex ? "^Bash$" : "Bash"
            object = ["hooks": ["PreToolUse": [["matcher": matcher, "hooks": [["type": "command", "command": run]]]]]]
            file = agent == .claude ? "~/.claude/settings.json" : "~/.codex/hooks.json"
            if agent == .codex { note = "Codex skips a new hook until you approve it: run /hooks in Codex once." }
        case .cursor:
            object = ["version": 1, "hooks": ["beforeShellExecution": [["command": run]]]]
            file = "~/.cursor/hooks.json"
            note = "Not yet tried inside Cursor. If it then stops every command, take the lines out again."
        }
        let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return (file, data.map { String(decoding: $0, as: UTF8.self) } ?? "", note)
    }

    /// `text` as one word of a shell command: quoted when it holds anything a shell would read.
    public static func shellWord(_ text: String) -> String {
        let safe = !text.isEmpty && text.allSatisfy { $0.isLetter || $0.isNumber || "/._-".contains($0) }
        return safe ? text : "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    // MARK: - Reading the command

    /// The text without what a here-document feeds a program, so a script being written to a file is not read as
    /// commands. What is fed to a shell (`bash <<EOF`) stays: those lines run.
    static func withoutHeredocBodies(_ text: String) -> String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        var out: [Substring] = []
        var i = 0
        while i < lines.count {
            let line = lines[i]
            out.append(line)
            i += 1
            guard let mark = line.range(of: "<<"), !line[mark.upperBound...].hasPrefix("<"), !line[..<mark.lowerBound].hasSuffix("<")
            else { continue }
            var rest = line[mark.upperBound...]
            if rest.hasPrefix("-") { rest = rest.dropFirst() }
            rest = rest.drop { $0 == " " || $0 == "\t" }
            let word: String
            if let q = rest.first, q == "'" || q == "\"" {
                word = String(rest.dropFirst().prefix { $0 != q })
            } else {
                word = String(rest.prefix { !" \t;&|<>()".contains($0) })
            }
            // Only a here-document when its closing line is there: `1 << n` is arithmetic, and hides nothing.
            guard !word.isEmpty, let end = lines[i...].firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == word }) else {
                continue
            }
            let before = Lexer(String(line[..<mark.lowerBound]))
            before.read()
            let feedsShell = before.commands.last.map { words in words.contains { shells.contains(base($0.text)) } } ?? false
            if feedsShell { out.append(contentsOf: lines[i..<end]) }
            i = end + 1
        }
        return out.joined(separator: "\n")
    }

    /// Splits a command line into its commands and their words, the way a shell would before it fills anything in.
    final class Lexer {
        private let s: [Character]
        private var i = 0
        private(set) var commands: [[Word]] = []

        init(_ text: String) { s = Array(text) }

        private func peek(_ ahead: Int = 0) -> Character? { i + ahead < s.count ? s[i + ahead] : nil }

        /// Reads commands up to `end` (the `)` or backtick that closes a substitution) or to the end of the text.
        func read(until end: Character? = nil) {
            var words: [Word] = []
            var word: Word?
            // The next word says where output goes or input comes from: not an argument.
            var redirect = false
            func endWord() {
                guard let w = word else { return }
                word = nil
                if redirect { redirect = false } else { words.append(w) }
            }
            func endCommand() {
                endWord()
                redirect = false
                if !words.isEmpty { commands.append(words) }
                words = []
            }
            func add(_ c: Character) {
                var w = word ?? Word()
                w.text.append(c)
                word = w
            }
            func filled() {
                var w = word ?? Word()
                w.plain = false
                word = w
            }
            while let c = peek() {
                if let end, c == end {
                    i += 1
                    endCommand()
                    return
                }
                switch c {
                case "\\":
                    i += 1
                    if let n = peek() {
                        if n != "\n" { add(n) }
                        i += 1
                    }
                case "'":
                    i += 1
                    word = word ?? Word()
                    while let n = peek(), n != "'" {
                        add(n)
                        i += 1
                    }
                    i += 1
                case "\"":
                    i += 1
                    word = word ?? Word()
                    while let n = peek(), n != "\"" {
                        if n == "\\", let m = peek(1) {
                            if "\\\"$`".contains(m) { add(m) } else if m != "\n" { add(n); add(m) }
                            i += 2
                        } else if n == "$", peek(1) == "(" {
                            filled()
                            i += 2
                            read(until: ")")
                        } else if n == "`" {
                            filled()
                            i += 1
                            read(until: "`")
                        } else {
                            if n == "$" { filled() }
                            add(n)
                            i += 1
                        }
                    }
                    i += 1
                case "$":
                    filled()
                    if peek(1) == "(" {
                        i += 2
                        read(until: ")")
                    } else {
                        add(c)
                        i += 1
                    }
                case "`":
                    filled()
                    i += 1
                    read(until: "`")
                case " ", "\t":
                    endWord()
                    i += 1
                case "&" where peek(1) == ">", "<", ">":
                    // A number right before it names a stream, not a file.
                    if let w = word, !w.text.isEmpty, w.text.allSatisfy(\.isNumber) { word = nil } else { endWord() }
                    while let n = peek(), "<>&|".contains(n) { i += 1 }
                    redirect = true
                case "\n", ";", "&", "|", "(", ")":
                    // Right after a word, `(` opens a pattern the shell fills in: `work/(link|real)/`.
                    if c == "(", word != nil { filled() }
                    endCommand()
                    i += 1
                case "#" where word == nil:
                    while let n = peek(), n != "\n" { i += 1 }
                default:
                    add(c)
                    i += 1
                }
            }
            endCommand()
        }
    }
}
