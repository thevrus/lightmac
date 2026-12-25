// The names Install shows before (or without) Homebrew's list. Reads the shipped catalog and recorded Homebrew data.
import BrewKit
import CleanKit
import Foundation
import Testing

@testable import ClmApp

/// Homebrew cannot be reached.
private struct Offline: AppInstaller {
    var homebrewInstalled: Bool { true }
    func catalog() async throws -> [CatalogApp] { throw URLError(.notConnectedToInternet) }
    func groups() -> [AppGroup] { [] }
    func install(_ tokens: [String], events: @escaping @Sendable (InstallEvent) -> Void) async throws {}
}

private let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

@MainActor @Test func everyAppHasItsRightNameWithoutHomebrewsList() async throws {
    struct Cask: Decodable { var token: String, name: [String] }
    let recorded = try JSONDecoder().decode(
        [Cask].self, from: Data(contentsOf: repo.appendingPathComponent("Tests/BrewKitTests/Fixtures/collections-cask.json")))
    let known = Dictionary(recorded.map { ($0.token, $0.name) }, uniquingKeysWith: { a, _ in a })
    let model = StoreModel(
        services: .fakes(installer: Offline(), collections: try Collections.load(repo.appendingPathComponent("Catalog/collections.json"))))
    await model.load()
    let rows = model.shelves.flatMap(\.rows)
    #expect(rows.count > 80)
    // "VLC" for Homebrew's "VLC media player" is right and "Vlc" is not, so capitals count; spaces do not.
    func plain(_ s: String) -> String { s.replacingOccurrences(of: " ", with: "") }
    for row in rows {
        let names = try #require(known[row.token], "\(row.token)")
        #expect(names.contains { plain($0).contains(plain(row.name)) }, "\(row.token) shows \(row.name), Homebrew says \(names)")
    }
    #expect(model.name("vlc") == "VLC" && model.name("iina") == "IINA" && model.name("github") == "GitHub Desktop")
}
