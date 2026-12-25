// The plain-word catalog of macOS processes (ported from Spare, MIT): names are trusted only on paths macOS ships.
import Foundation
import Testing

@testable import CleanKit

@Test func aProcessMacOSShipsGetsItsPlainWords() {
    let entry = SystemProcesses.entry(
        name: "WindowServer", path: "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer")
    #expect(entry?.summary == "Draws every window, menu, and pixel on your displays.")
    #expect(SystemProcesses.entry(name: "mds_stores", path: "/System/Library/Frameworks/CoreServices.framework/mds_stores") != nil)
    #expect(SystemProcesses.entry(name: "trustd", path: "/usr/libexec/trustd") != nil)
    #expect(
        SystemProcesses.entry(name: "XProtect", path: "/Library/Apple/System/Library/CoreServices/XProtect.app/Contents/MacOS/XProtect")
            != nil)
}

@Test func aLookAlikeOutsideMacOSStaysUnnamed() {
    #expect(SystemProcesses.entry(name: "WindowServer", path: "/tmp/WindowServer") == nil)
    #expect(SystemProcesses.entry(name: "trustd", path: "/Users/me/Downloads/trustd") == nil)
    #expect(SystemProcesses.entry(name: "launchd", path: "/usr/local/bin/launchd") == nil, "Homebrew's folder is not macOS's")
    #expect(SystemProcesses.entry(name: "WindowServer", path: "/SystemX/WindowServer") == nil, "a prefix, not a folder")
    #expect(SystemProcesses.entry(name: "WindowServer", path: nil) == nil, "no path, no name")
    #expect(SystemProcesses.entry(name: "node", path: "/usr/bin/node") == nil, "a name the catalog does not know")
}

@Test func theKernelIsNamedWithoutAPath() {
    #expect(SystemProcesses.entry(name: "kernel_task", path: nil, pid: 0) != nil)
    #expect(SystemProcesses.entry(name: "kernel_task", path: nil, pid: 4242) == nil)
}

@Test func anActivityRowNamesOnlyAShippedProcess() {
    func row(_ name: String, _ path: String?, pids: [Int32] = [7], bundle: String? = nil) -> ActivityApp {
        ActivityApp(name: name, bundle: bundle, pids: pids, cpu: 0, memoryBytes: 0, path: path)
    }
    #expect(row("coreaudiod", "/usr/sbin/coreaudiod").macOSSummary == "Runs all sound in and out of your Mac.")
    #expect(row("coreaudiod", "/opt/evil/coreaudiod").macOSSummary == nil)
    #expect(row("kernel_task", nil, pids: [0]).macOSSummary != nil)
    #expect(row("Finder", nil, bundle: "/System/Library/CoreServices/Finder.app").macOSSummary == nil, "an app, not in the list")
    #expect(row("loginwindow", nil, bundle: "/System/Library/CoreServices/loginwindow.app").macOSSummary != nil, "bundled part of macOS")
    #expect(
        row("XProtect", nil, bundle: "/Library/Apple/System/Library/CoreServices/XProtect.app").macOSSummary != nil,
        "XProtect lives under /Library/Apple/System")
    #expect(row("loginwindow", nil, bundle: "/Applications/loginwindow.app").macOSSummary == nil, "same name, not where macOS puts it")
}

@Test func twoProcessesOfOneNameFromDifferentPlacesAreNotNamed() {
    let rows = [
        TopRow(pid: 10, cpu: 1, memoryBytes: 1, power: nil, command: "trustd"),
        TopRow(pid: 11, cpu: 1, memoryBytes: 1, power: nil, command: "trustd"),
    ]
    let paths: [Int32: String] = [10: "/usr/libexec/trustd", 11: "/tmp/trustd"]
    let grouped = ActivityGroups.group(rows, network: nil, gpu: nil, path: { paths[$0] }, responsible: { $0 })
    #expect(grouped.apps.count == 1)
    #expect(grouped.apps.first?.macOSSummary == nil)
    #expect(grouped.processes.map(\.path) == ["/usr/libexec/trustd", "/tmp/trustd"])
}
