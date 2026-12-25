// The picture before a System Data line, read from its path alone.
import Testing

@testable import CleanKit
@testable import ClmApp

@Test func aLineOwnedByAnAppAsksForThatApp() {
    let ollama = EntryPicture.of(path: "/h/.ollama/models", name: "Ollama", kind: .aiModels)
    #expect(ollama.ids == ["com.electron.ollama"] && ollama.appName == "Ollama")
    #expect(EntryPicture.of(path: "/h/Library/Developer/Xcode/DerivedData", name: "", kind: .developer).ids == ["com.apple.dt.Xcode"])
    let safari = EntryPicture.of(path: "/h/Library/Caches/com.apple.Safari", name: "com.apple.Safari", kind: .caches)
    #expect(safari.ids == ["com.apple.Safari"] && safari.plain == .file("/h/Library/Caches/com.apple.Safari", isFolder: true))
    // Application Support folders go by the app's own name.
    #expect(EntryPicture.of(path: "/h/Library/Application Support/Slack", name: "Slack", kind: .appSupport).appName == "Slack")
}

@Test func aLineNoAppOwnsGetsASymbolForWhatItIs() {
    #expect(EntryPicture.of(path: "simruntime:x", name: "iOS 26.5 simulator runtime", kind: .developer) == .symbol("iphone"))
    #expect(EntryPicture.of(path: "simruntime:y", name: "watchOS 26.2 simulator runtime", kind: .developer) == .symbol("applewatch"))
    #expect(EntryPicture.of(path: "/h/Library/Developer/…", name: "Other developer files", kind: .developer) == .symbol("ellipsis"))
    #expect(EntryPicture.of(path: "volume:disk3s1", name: "Preboot", kind: .macOS) == .symbol("internaldrive"))
    #expect(!EntryPicture.of(path: "/h/.cache/huggingface/hub", name: "Hugging Face cache", kind: .aiModels).asksForApp)
}

@Test func folderNamesGiveBundleIDsLongestFirst() {
    #expect(EntryPicture.bundleIDs("com.microsoft.VSCode.ShipIt") == ["com.microsoft.VSCode.ShipIt", "com.microsoft.VSCode"])
    #expect(EntryPicture.bundleIDs("group.com.apple.notes") == ["com.apple.notes"])
    #expect(EntryPicture.bundleIDs("UBF8T346G9.com.microsoft.oneauth") == ["com.microsoft.oneauth"])
    #expect(EntryPicture.bundleIDs("Google").isEmpty && EntryPicture.bundleIDs("node-gyp").isEmpty)
}
