import AppKit
import Testing

@testable import ClmApp

/// Every icon offered is shipped, square, and leaves the Dock's margin round its shape.
@MainActor @Test func everyIconToPickIsShipped() throws {
    #expect(AppIconChoice.original.file == nil, "the original is the app's own")
    for choice in AppIconChoice.allCases where choice != .original {
        let file = try #require(choice.file, "\(choice) has its picture in Catalog/app-icons")
        let picture = try #require(NSBitmapImageRep(data: Data(contentsOf: file)), "\(choice) can be read")
        #expect(picture.pixelsWide == 512 && picture.pixelsHigh == 512)
        #expect(picture.colorAt(x: 4, y: 256)?.alphaComponent == 0, "\(choice) has a clear margin")
        #expect(picture.colorAt(x: 256, y: 256)?.alphaComponent == 1)
    }
}

@MainActor @Test func theIconAndColorPickedAreKeptAndUnknownOnesAreTheDefaults() throws {
    let defaults = try #require(UserDefaults(suiteName: testSuite("clmfm-t")))
    let settings = AppSettings(defaults: defaults)
    #expect(settings.appIcon == .original && settings.windowColor == .none)
    settings.appIcon = .blue
    settings.windowColor = .green
    let again = AppSettings(defaults: defaults)
    #expect(again.appIcon == .blue && again.windowColor == .green)
    defaults.set("gone", forKey: AppSettings.appIconKey)
    defaults.set("gone", forKey: AppSettings.windowColorKey)
    let unknown = AppSettings(defaults: defaults)
    #expect(unknown.appIcon == .original && unknown.windowColor == .none)
}
