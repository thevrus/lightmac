import ArgumentParser
import CleanKit
import Foundation

/// The exit-code contract of every `clm` command (documented in `skills/lightmac/SKILL.md`):
///
///   0   ok
///   1   error: the command could not do its job, or only part of it
///   2   refused: the command shows a plan or declines, and moved nothing; the action needs the user's yes
///   64  usage: ArgumentParser rejected the arguments (unknown flag, missing or bad value)
///
/// With JSON output every failure prints one `ErrorReport` on stderr and no other text there. stdout is empty, except
/// that `clean`, `undo` and every command in `Approval.swift` print their plan or result first, so the caller can see what did and did not move.
///
/// Only `clean` asks a question, and only a person: `personAtTerminal`, and none of `--json`, `--yes` and `--dry-run`
/// was given. No answer, the end of input and Ctrl-C all mean no. Only `fresh --login-items` can make macOS ask for a password.
///
/// Throw `CLIError` from `run()`, never from `validate()`: ArgumentParser wraps what `validate()` throws, and the status
/// is lost.
///
/// The JSON of `scan` and of a clean's plan has `fullDiskAccess: false` when macOS kept folders from this process, and no
/// such key otherwise. It is read by opening a folder, which never makes macOS ask.
enum ExitStatus {
    static let ok: Int32 = 0
    static let error: Int32 = 1
    static let refused: Int32 = 2
    static let usage: Int32 = 64
}

/// Both ends are a real terminal, and nothing says that a CI job or a coding agent holds it: some run commands on a
/// terminal of their own. Those get the plan and its id, as a script does.
func personAtTerminal() -> Bool {
    let env = ProcessInfo.processInfo.environment
    let machines = ["CI", "CLAUDECODE", "CODEX_SANDBOX", "CODEX_CI", "CURSOR_AGENT", "GEMINI_CLI"]
    return isatty(STDIN_FILENO) != 0 && isatty(STDOUT_FILENO) != 0 && !machines.contains { env[$0]?.isEmpty == false }
}

/// In a terminal macOS goes by the terminal app's Full Disk Access, not LightMac's.
enum TerminalAccess {
    static var isOff: Bool { !ProblemReport.fullDiskAccess(home: Paths.home) }
    /// For JSON: false, or absent.
    static var word: Bool? { isOff ? false : nil }

    static func warn() {
        guard isOff else { return }
        print(
            """

            Some folders could not be read, so there may be more: this terminal app has no Full Disk Access.
            LightMac's own access does not count here. Turn it on for the terminal app in
            System Settings > Privacy & Security > Full Disk Access, then open the terminal again.
            """)
    }
}

struct CLIError: Error {
    var status: Int32
    var message: String

    /// Exit 1.
    static func failed(_ message: String) -> CLIError { CLIError(status: ExitStatus.error, message: message) }
    /// Every command that moves files calls this first: a test run must never reach the real home.
    static func checkMayMove() throws { if let why = Paths.moveProblem() { throw refused(why) } }
    /// Exit 2: nothing changed because the command declined.
    static func refused(_ message: String) -> CLIError { CLIError(status: ExitStatus.refused, message: message) }
}

struct ErrorReport: Encodable {
    struct Body: Encodable {
        var exitCode: Int32
        /// "usage", "refused" or "error".
        var kind: String
        var message: String
    }
    var error: Body
}

enum Failure {
    /// Prints the error the way the contract says and ends the process. With JSON on, a message becomes a JSON object on
    /// stderr; help requests, version and a bare exit code print nothing extra.
    static func exit(_ error: Error, json: Bool) -> Never {
        let status: Int32, message: String
        if let e = error as? CLIError {
            (status, message) = (e.status, e.message)
        } else {
            (status, message) = (Clm.exitCode(for: error).rawValue, Clm.message(for: error))
        }
        let plain = error is ExitCode || error is CleanExit || status == ExitStatus.ok
        guard json, !plain, !message.isEmpty else {
            if let e = error as? CLIError {
                FileHandle.standardError.write(Data("Error: \(e.message)\n".utf8))
                Foundation.exit(e.status)
            }
            Clm.exit(withError: error)
        }
        let kind = status == ExitStatus.usage ? "usage" : status == ExitStatus.refused ? "refused" : "error"
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let body = ErrorReport(error: .init(exitCode: status, kind: kind, message: message))
        FileHandle.standardError.write((try? e.encode(body)) ?? Data())
        FileHandle.standardError.write(Data("\n".utf8))
        Foundation.exit(status)
    }
}

enum CompletionTarget: String, CaseIterable, ExpressibleByArgument {
    case zsh, bash, fish
    var shell: CompletionShell {
        switch self {
        case .zsh: .zsh
        case .bash: .bash
        case .fish: .fish
        }
    }
}

struct Completion: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Print a shell completion script for zsh, bash or fish. Changes nothing.",
        discussion: "Example: clm completion zsh > ~/.zfunc/_clm")
    @Argument(help: "The shell: zsh, bash or fish.") var shell: CompletionTarget

    func run() throws { print(Clm.completionScript(for: shell.shell)) }
}
