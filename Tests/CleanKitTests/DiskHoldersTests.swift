// What keeps a disk from ejecting: who is named, and what is left out.

import Foundation
import Testing

@testable import CleanKit

private func process(
    _ pid: pid_t, _ name: String, _ program: String?, cwd: String? = "/", open: [String] = [], watching: [String] = []
) -> ProcessOpenFiles {
    ProcessOpenFiles(
        pid: pid, name: name, program: program, cwd: cwd,
        files: open.map { OpenFile(path: $0, watchOnly: false, regular: true) }
            + watching.map { OpenFile(path: $0, watchOnly: true, regular: false) })
}

private let terminal = "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal"

@Test func helpersCountUnderTheirAppAndOtherDisksDoNotCount() {
    let chrome = "/Applications/Google Chrome.app/Contents"
    let holders = DiskHolders.make(
        [
            process(1, "Google Chrome", chrome + "/MacOS/Google Chrome", open: ["/Volumes/USB/b"]),
            process(2, "Helper", chrome + "/Frameworks/Helper.app/Contents/MacOS/Helper", open: ["/Volumes/USB/a"]),
            process(3, "Other", "/Applications/Other.app/Contents/MacOS/Other", open: ["/Volumes/USB 2/a", "/Users/me/a"]),
        ], on: "/Volumes/USB", responsible: { _ in nil })
    #expect(
        holders == [DiskHolder(name: "Google Chrome", app: "/Applications/Google Chrome.app", paths: ["/Volumes/USB/a", "/Volumes/USB/b"])])
}

@Test func aShellIsNamedWithItsTerminalAndNeverAsTheAppToQuit() {
    let holders = DiskHolders.make(
        [process(1, "zsh", "/bin/zsh", cwd: "/Volumes/USB")], on: "/Volumes/USB", responsible: { _ in terminal })
    #expect(holders == [DiskHolder(name: "zsh", app: nil, inside: "Terminal", paths: ["/Volumes/USB"])])
}

@Test func aToolGoesWithItsAppWhenTheAppHoldsTheDiskToo() {
    let holders = DiskHolders.make(
        [
            process(1, "zsh", "/bin/zsh", cwd: "/Volumes/USB"),
            process(2, "Terminal", terminal, open: ["/Volumes/USB/x"]),
        ], on: "/Volumes/USB", responsible: { $0 == 1 ? terminal : nil })
    #expect(holders.map(\.app) == ["/System/Applications/Utilities/Terminal.app"])
    #expect(holders.first?.paths == ["/Volumes/USB", "/Volumes/USB/x"])
}

@Test func watchesAndMacOSServicesAreLeftOutButFinderCopyingIsNot() {
    let finder = "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder"
    let service = "/System/Library/Frameworks/CoreServices.framework/mdworker_shared"
    func holders(_ p: ProcessOpenFiles) -> [String] {
        DiskHolders.make([p], on: "/Volumes/USB", responsible: { _ in nil }).map(\.name)
    }
    #expect(holders(process(1, "Finder", finder, watching: ["/Volumes/USB"])) == [])
    #expect(holders(process(1, "Finder", finder, open: ["/Volumes/USB/film.mov"])) == ["Finder"])
    #expect(holders(process(2, "mdworker_shared", service, open: ["/Volumes/USB/a"])) == [])
}

@Test func aRealProcessWorkingInAFolderIsFound() throws {
    let made = FileManager.default.temporaryDirectory.appendingPathComponent("holders-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: made) }
    let folder = try #require(Paths.real(made.path))
    let sleeper = Process()
    sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
    sleeper.arguments = ["30"]
    sleeper.currentDirectoryURL = URL(fileURLWithPath: folder)
    try sleeper.run()
    defer { sleeper.terminate() }
    let holders = try #require(DiskHolders.read(on: folder))
    #expect(holders.contains { $0.name == "sleep" && $0.app == nil && $0.paths == [folder] })
}
