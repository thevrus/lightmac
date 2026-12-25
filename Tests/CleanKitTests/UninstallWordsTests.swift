import Testing

@testable import CleanKit

/// What goes with an app is named in words a person knows, the same in LightMac and in `clm`.
@Test func leftoversAreNamedByWhatTheyAre() {
    let named: [String: String] = [
        "~/Library/Preferences/app.camdeck.plist": "Settings",
        "~/Library/Application Support/Camdeck": "Saved data",
        "~/Library/HTTPStorages/app.camdeck": "Web data",
        "~/Library/WebKit/app.camdeck": "Web data",
        "~/Library/Caches/app.camdeck": "Caches",
        "~/Library/Logs/Camdeck": "Logs",
        "~/Library/Containers/app.camdeck/Data/Library/Caches": "Containers",
        "~/Library/Group Containers/group.camdeck": "Containers",
        "~/Library/Preferences/ByHost/app.camdeck.0A1B2C3D-0000-1111-2222-333344445555.plist": "Settings",
        "/Library/PrivilegedHelperTools/app.camdeck.helper": "Helper tool",
        "~/somewhere/else": "Other files",
    ]
    for (path, kind) in named { #expect(UninstallWords.kind(of: path) == kind, "\(path)") }
}

/// One wording snapshot; the branches below check what each sentence must say, not its exact words.
@Test func theSentenceSaysWhatTheButtonDoes() {
    #expect(
        UninstallWords.summary(app: "Camdeck", appGoes: true, leftovers: 3, size: "8.8 MB")
            == "Removing Camdeck moves the app and 3 things it left behind to the Trash: 8.8 MB in all. You can undo this.")
}

/// What moves is named with its count and size, and the user is told it can be undone.
@Test(arguments: [0, 1, 2]) func eachCaseNamesWhatMovesItsSizeAndUndo(_ leftovers: Int) {
    let goes = UninstallWords.summary(app: "Camdeck", appGoes: true, leftovers: leftovers, size: "8.6 MB")
    #expect(goes.contains("Camdeck") && goes.contains("the app") && goes.contains("8.6 MB") && goes.contains("undo"), "\(goes)")
    let things = leftovers == 1 ? "1 thing it left behind" : "\(leftovers) things it left behind"
    #expect(goes.contains(things) == (leftovers > 0), "\(goes)")
    #expect(!goes.contains("1 things") && !goes.contains("in the Trash already"), "\(goes)")

    // The app is in the Trash already: the sentence says so and never says the app moves.
    let gone = UninstallWords.summary(app: "Camdeck", appGoes: false, leftovers: leftovers, size: "8.6 MB")
    #expect(gone.contains("Camdeck is in the Trash already") && !gone.contains("the app"), "\(gone)")
    // Something moves only when a leftover is chosen; then its count, size and undo are named.
    #expect(gone.contains("8.6 MB") == (leftovers > 0) && gone.contains("undo") == (leftovers > 0), "\(gone)")
    #expect(gone.contains(things) == (leftovers > 0), "\(gone)")
}

@Test func theButtonNamesTheAppOnlyWhenTheAppGoes() {
    #expect(UninstallWords.button(app: "Camdeck", appGoes: true) == "Move Camdeck to the Trash")
    #expect(UninstallWords.button(app: "Camdeck", appGoes: false) == "Move Its Leftovers to the Trash")
}
