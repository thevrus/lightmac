// Whether Homebrew is usable, decided from facts a test sets. Nothing here looks at the real
// /opt/homebrew or /usr/local, and nothing installs.
import Foundation
import Testing

@testable import BrewKit

private let arm = "/opt/homebrew/bin/brew"
private let intel = "/usr/local/bin/brew"

/// Facts for `decide`: which files exist, which may run, which answer, whether the tools are there.
private final class Flag: @unchecked Sendable { var value = false }

private struct Facts: @unchecked Sendable {
    var files: Set<String> = []
    var executable: Set<String>? = nil
    var answers: Set<String>? = nil
    var tools = true
    var toolsAsked: Flag? = nil

    func decide(appleSilicon: Bool) async -> HomebrewState {
        await HomebrewState.decide(
            appleSilicon: appleSilicon,
            exists: { files.contains($0) },
            executable: { (executable ?? files).contains($0) },
            runs: { (answers ?? files).contains($0.brew.path) },
            commandLineTools: {
                toolsAsked?.value = true
                return tools
            })
    }
}

@Test func appleSiliconWithBrewThatRunsIsReadyWithoutAskingForTheTools() async {
    let asked = Flag()
    let s = await Facts(files: [arm], tools: false, toolsAsked: asked).decide(appleSilicon: true)
    #expect(s.status == .ready && s.isUsable && s.homebrew?.brew.path == arm)
    #expect(!asked.value, "casks need no Command Line Tools on Apple silicon")
    #expect(s.problem == nil && s.cliLine == nil)
}

@Test func nothingInstalled() async {
    let s = await Facts().decide(appleSilicon: true)
    #expect(s.status == .notInstalled && !s.isUsable && s.homebrew == nil && s.found == nil)
    #expect(await Facts().decide(appleSilicon: false).status == .notInstalled)
}

@Test func brewThatIsNotExecutableOrDoesNotAnswerIsNotRunnable() async {
    let notExecutable = await Facts(files: [arm], executable: []).decide(appleSilicon: true)
    #expect(notExecutable.status == .notRunnable && notExecutable.found?.brew.path == arm && notExecutable.homebrew == nil)
    let silent = await Facts(files: [arm], answers: []).decide(appleSilicon: true)
    #expect(silent.status == .notRunnable && !silent.isUsable)
    #expect(silent.problem?.contains("/opt/homebrew") == true)
}

@Test func onlyAnIntelCopyOnAppleSiliconWorksAsOnMainWithANote() async {
    let s = await Facts(files: [intel]).decide(appleSilicon: true)
    #expect(s.status == .ready && s.isUsable && s.homebrew?.brew.path == intel)
    #expect(s.problem == nil && s.cliLine == nil)
    #expect(s.note?.contains("/opt/homebrew") == true && s.note?.contains("Intel build") == true)
    // With both, the Apple silicon copy wins, and there is nothing to say.
    let both = await Facts(files: [arm, intel]).decide(appleSilicon: true)
    #expect(both.homebrew?.brew.path == arm && both.note == nil)
}

@Test func aBrokenCopyNeverHidesAWorkingOne() async {
    // Same order as `Homebrew.locate()`: /opt/homebrew first, then /usr/local.
    let notExecutable = await Facts(files: [arm, intel], executable: [intel]).decide(appleSilicon: true)
    #expect(notExecutable.status == .ready && notExecutable.homebrew?.brew.path == intel)
    let silent = await Facts(files: [arm, intel], answers: [intel]).decide(appleSilicon: true)
    #expect(silent.status == .ready && silent.homebrew?.brew.path == intel)
    // A working /opt/homebrew on an Intel Mac is used, as on main.
    #expect(await Facts(files: [arm]).decide(appleSilicon: false).homebrew?.brew.path == arm)
    // Neither runs: the first one found is named.
    let neither = await Facts(files: [arm, intel], answers: []).decide(appleSilicon: true)
    #expect(neither.status == .notRunnable && neither.found?.brew.path == arm)
}

@Test func intelMacWithoutTheToolsKeepsAWorkingBrew() async {
    let ready = await Facts(files: [intel], tools: true).decide(appleSilicon: false)
    #expect(ready.status == .ready && ready.homebrew?.brew.path == intel && ready.note == nil)
    let noTools = await Facts(files: [intel], tools: false).decide(appleSilicon: false)
    #expect(noTools.status == .ready && noTools.isUsable, "a brew that runs is never blocked for the tools")
    #expect(noTools.note?.contains("Command Line Tools") == true)
    // The tools block only when there is no brew that runs.
    let none = await Facts(tools: false).decide(appleSilicon: false)
    #expect(none.status == .needsCommandLineTools && !none.isUsable)
    #expect(none.cliLine?.contains("xcode-select --install") == true)
    let broken = await Facts(files: [intel], answers: [], tools: false).decide(appleSilicon: false)
    #expect(broken.status == .needsCommandLineTools)
    #expect(await Facts(files: [intel], answers: [], tools: true).decide(appleSilicon: false).status == .notRunnable)
}

@Test func notRunnableSaysItUsuallyRepairs() async {
    let s = await Facts(files: [arm], answers: []).decide(appleSilicon: true)
    #expect(s.problem == "Homebrew is in /opt/homebrew, but it does not run. Installing it again usually repairs it.")
}

@Test func everyStateThatIsNotReadyHasOneLineForTheCLI() async {
    for status in HomebrewState.Status.allCases {
        let s = HomebrewState(status: status, found: Homebrew(brew: URL(fileURLWithPath: arm)), appleSilicon: true)
        if status == .ready {
            #expect(s.cliLine == nil)
        } else {
            let line = try! #require(s.cliLine)
            #expect(!line.contains("\n") && !line.isEmpty, "\(status)")
        }
    }
}

@Test func theGuideConstantsAreHomebrewsOwn() {
    #expect(
        HomebrewGuide.terminalCommand
            == "/bin/bash -c \"$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\"")
    #expect(HomebrewGuide.installerPage.absoluteString == "https://github.com/Homebrew/brew/releases/latest")
    #expect(HomebrewGuide.commandLineToolsCommand == "xcode-select --install")
    #expect(HomebrewGuide.installerFits(appleSilicon: true))
    #expect(!HomebrewGuide.installerFits(appleSilicon: false))
}

@Test func debugOverridePretendsAStateAndIgnoresUnknownValues() async {
    #if DEBUG
        let missing = await HomebrewSetups.live(environment: ["CLM_DEBUG_HOMEBREW": "notInstalled"]).state()
        #expect(missing.status == .notInstalled && missing.homebrew == nil)
        let tools = await HomebrewSetups.live(environment: ["CLM_DEBUG_HOMEBREW": "needsCommandLineTools"]).state()
        #expect(tools.status == .needsCommandLineTools && tools.homebrew == nil)
    #endif
    #expect(HomebrewSetups.live(environment: ["CLM_DEBUG_HOMEBREW": "nonsense"]) is SystemHomebrewSetup)
    #expect(HomebrewSetups.live(environment: [:]) is SystemHomebrewSetup)
}

/// A pretend `brew` in a temp prefix, run by its absolute path with a PATH that does not hold it.
@Test func runsMeansAnsweringItsOwnPrefixByAbsolutePath() async throws {
    let root = try tempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    func brew(_ name: String, _ script: String) throws -> Homebrew {
        let bin = root.appendingPathComponent("\(name)/bin", isDirectory: true)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let file = bin.appendingPathComponent("brew")
        try Data("#!/bin/sh\n\(script)\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        return Homebrew(brew: file)
    }
    let base = ["PATH": "/nonexistent", "HOME": root.path]
    let good = try brew("good", "[ \"$1\" = --prefix ] && echo \"\(root.path)/good\"")
    #expect(await SystemHomebrewSetup.answersPrefix(good, base: base))
    let wrong = try brew("wrong", "echo /somewhere/else")
    #expect(!(await SystemHomebrewSetup.answersPrefix(wrong, base: base)))
    let failing = try brew("failing", "exit 1")
    #expect(!(await SystemHomebrewSetup.answersPrefix(failing, base: base)))
}

@Test func liveInstallerLooksForBrewAtEachUse() {
    var installer = HomebrewInstaller(homebrew: nil)
    #expect(!installer.homebrewInstalled)
    let found = Homebrew(brew: URL(fileURLWithPath: arm))
    installer.locate = { found }
    #expect(installer.homebrewInstalled && installer.homebrew == found)
}
