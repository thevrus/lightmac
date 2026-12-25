import Foundation
import Testing

/// What `.harness/hooks/guard-bash.sh` says about a shell command. The hook only reads the text: no command here runs.
private func verdict(_ command: String) throws -> (status: Int32, err: String) {
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let hook = Process(), input = Pipe(), err = Pipe()
    hook.executableURL = repo.appendingPathComponent(".harness/hooks/guard-bash.sh")
    hook.environment = ProcessInfo.processInfo.environment.merging(["CLAUDE_PROJECT_DIR": repo.path]) { $1 }
    hook.standardInput = input
    hook.standardOutput = FileHandle.nullDevice
    hook.standardError = err
    // In this mode the hook has no "ask": what it does not allow, it blocks.
    let call: [String: Any] = [
        "tool_name": "Bash", "cwd": repo.path, "permission_mode": "bypassPermissions", "tool_input": ["command": command],
    ]
    try input.fileHandleForWriting.write(contentsOf: JSONSerialization.data(withJSONObject: call))
    try input.fileHandleForWriting.close()
    try hook.run()
    let said = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    hook.waitUntilExit()
    return (hook.terminationStatus, said)
}

@Test(arguments: [
    "clm clean --yes", "clm clean --plan deep --yes --approved ab12 --json", "clm undo x", "swift run clm clean --yes",
    "swift run -c release --package-path . clm undo x", ".build/debug/clm clean --yes", "CLM_HOME=/tmp/x HOME=/tmp/x clm clean --yes",
    "env -u CLM_HOME clm undo x", "env -u CLM_HOME bash -c 'clm undo x'", "bash -c 'clm clean --yes'",
    "zsh -lc \"cd /tmp && swift run clm undo x\"", "eval 'clm undo x'", "cd /tmp; clm clean --yes", "true && clm undo x",
    "false || clm undo x", "echo x | xargs -n 1 clm undo", "echo 'clm undo x' | sh", "bash <<'EOF'\nclm clean --yes\nEOF",
    "clm clean \\\n  --yes", "out=\"$(clm clean --yes --json)\"", "CLM=.build/debug/clm; $CLM clean --yes",
    "\"$(swift build --show-bin-path)/clm\" undo x", "clm undo x # don't",
])
func anAgentCannotMoveFilesWithClm(_ command: String) throws {
    let v = try verdict(command)
    #expect(v.status == 2 && v.err.contains("clm clean --yes and clm undo move"), "\(v)")
}

@Test(arguments: [
    "clm clean", "clm clean --dry-run --json", "swift run clm clean --plan deep --pick \"$path\"", "bash -c 'clm clean --dry-run'",
    "swift test", "swift test --filter CLISafetyTests", "swift build --product clm", "scripts/scorecard/run.sh",
    "bash scripts/scorecard/run.sh", "clm scan --json; clm history", "grep -rn 'clm undo' docs", "git commit -m 'clm undo: say why'",
    "cat > /tmp/note.md <<'EOF'\nclm undo x\nEOF", "rg 'clm undo' -t sh", "git commit -m \"clm undo: works from /bin/zsh\"",
])
func anAgentCanLookAndTest(_ command: String) throws {
    let v = try verdict(command)
    #expect(v.status == 0, "\(v)")
}
