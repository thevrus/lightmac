import ArgumentParser
import CleanKit
import Foundation

/// `clm safety-data`: the rules as the public safety page lists them (`website/src/data/safety.json`). Hidden: it is
/// for the build of the site, not for people.
struct SafetyData: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "safety-data", abstract: "Print every cleaning rule as the safety page lists it.", shouldDisplay: false)

    func run() throws {
        FileHandle.standardOutput.write(Data(try SafetyPage.json(loadRules()).utf8))
    }
}
