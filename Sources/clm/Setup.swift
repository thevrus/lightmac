import ArgumentParser
import BrewKit
import CleanKit
import Foundation

struct Setup: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: ActionList.summary("setup"))
    @Flag(help: "List the app groups.") var list = false
    @Flag(help: "Print JSON (default when piped).") var json = false

    func run() throws {
        guard let url = GroupsFile.defaultURL() else { throw CLIError.failed(BrewError.groupsMissing.description) }
        let file = try GroupsFile.load(url)
        let state = try Brew.state()
        let installed = state.homebrew?.installedCasks() ?? []

        if wantsJSON(json) { return try printJSON(file.groups) }
        guard list else {
            if let brew = state.homebrew {
                print("Homebrew: \(brew.brew.path) · \(installed.count) casks installed")
            } else if let line = state.cliLine {
                print(line)
            }
            print("Run `clm setup --list` to see the app groups.")
            return
        }

        for p in file.problems { FileHandle.standardError.write(Data("groups problem: \(p)\n".utf8)) }
        for g in file.groups {
            print("\n\(g.title)  (\(g.id))")
            for a in g.apps {
                let mark = a.token == g.pick ? "★" : " "
                let have = installed.contains(a.token) ? "  installed" : ""
                print("  \(mark) \(a.token.padding(toLength: 22, withPad: " ", startingAt: 0)) \(a.pricing.label)\(have)")
            }
        }
        print("\n\(file.groups.count) groups · \(file.groups.reduce(0) { $0 + $1.apps.count }) apps · ★ = our pick")
    }
}

extension Pricing {
    var label: String {
        switch self {
        case .free: "free"
        case .openSource: "open source"
        case .paid: "paid"
        case .unknown: "?"
        }
    }
}
