import Foundation
import Testing

@testable import BrewKit

/// `depends_on` as Homebrew's API writes it. `cask-needs.json` holds four entries of formulae.brew.sh/api/cask.json as
/// fetched on 2026-12-13, trimmed to these keys.
@Suite struct CaskNeedsTests {
    private let sequoia = MacPlatform(major: 15, appleSilicon: true)

    @Test func casksAndFormulaeAreReadFromHomebrewsAPI() throws {
        let data = try Data(contentsOf: fixtures.appendingPathComponent("cask-needs.json"))
        let needs = Dictionary(uniqueKeysWithValues: try CaskCatalog.parseVersions(data, platform: sequoia).map { ($0.token, $0.needs) })
        #expect(needs["aptible"] == CaskNeeds(formulae: ["libfido2"]))
        #expect(needs["ace-link"] == CaskNeeds(casks: ["docker"]))
        #expect(needs["neovide-app"] == CaskNeeds(formulae: ["neovim"]))
        // Its Linux entries ask for the `dotnet` formula; a Mac reads only its own.
        #expect(needs["godot-mono"] == CaskNeeds(casks: ["dotnet-sdk"]))
    }

    @Test func aVariationThatAddsOneCountsAndAnythingUnknownIsSaid() throws {
        let entries: [[String: Any]] = [
            // Only this Mac's own entry needs the tool; the main entry needs an app.
            [
                "token": "varied", "version": "1", "depends_on": ["cask": ["helper"]],
                "variations": ["arm64_sequoia": ["depends_on": ["formula": "ffmpeg"]]],
            ],
            ["token": "java", "version": "1", "depends_on": ["java": "8", "macos": [">=": ["12"]], "arch": [["type": "arm"]]]],
            ["token": "odd", "version": "1", "depends_on": ["formula": [1], "cask": "one"]],
            ["token": "plain", "version": "1"],
        ]
        let data = try JSONSerialization.data(withJSONObject: entries)
        let needs = Dictionary(uniqueKeysWithValues: try CaskCatalog.parseVersions(data, platform: sequoia).map { ($0.token, $0.needs) })
        #expect(needs["varied"] == CaskNeeds(casks: ["helper"], formulae: ["ffmpeg"]))
        #expect(needs["java"] == CaskNeeds(unknown: ["java"]))
        #expect(needs["odd"] == CaskNeeds(casks: ["one"], unknown: ["formula"]))
        #expect(needs["plain"] == CaskNeeds())
    }
}
