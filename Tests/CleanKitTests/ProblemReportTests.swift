import Foundation
import Testing

@testable import CleanKit

private let home = "/Users/alice"

/// Journal paths that carry the account name, spaces, an encoded slash, a reverse-DNS id with the
/// account name in it, and the host name. None of it may reach the report.
private func sampleRecord() -> RemovalRecord {
    RemovalRecord(
        id: "clean-1", date: Date(timeIntervalSince1970: 1_733_836_800),
        moved: [
            MovedItem(
                original: "/Users/alice/Library/Caches/com.alice.helper/Cache.db", trashed: "/Users/alice/.Trash/Cache.db",
                bytes: 1_000_000_000),
            MovedItem(
                original: "/Users/alice/Library/Caches/My Private Stuff/a%2Fb%2Fsecret.db", trashed: "/Users/alice/.Trash/secret.db",
                bytes: 500_000_000),
            MovedItem(
                original: "/Users/alice/Library/Logs/alice-mbp.local/app.log", trashed: "/Users/alice/.Trash/app.log", bytes: 2_000),
            MovedItem(
                original: "/Users/alice/Library/Application Support/Tax Return 2025/notes", trashed: "/Users/alice/.Trash/notes",
                bytes: 3_000),
        ],
        refused: [Refusal(path: "/Users/alice/Documents/keep.txt", reason: "protected")])
}

private func sampleReport(note: String = "") -> String {
    ProblemReport.text(
        ProblemReport.Facts(
            version: "1.0", build: "42", operatingSystem: "15.2", osBuild: "24C101", model: "Mac14,5", chip: "Test Chip",
            diskAccess: .denied, lastClean: sampleRecord(), home: home, note: note))
}

@Test func problemReportHasNoPathsNamesOrHostsFromTheJournal() {
    let text = sampleReport()
    for leaked in [
        "alice", "Alice", "/Users", "/", "~", "%2F", "%2f", "com.alice.helper", "alice-mbp", ".local", "My Private Stuff", "Private",
        "Tax Return", "Cache.db", "secret", "app.log", "notes", "keep.txt", ".Trash", "protected",
    ] {
        #expect(!text.contains(leaked), "\(leaked) leaked")
    }
    let link = ProblemReport.issueURL(body: text)
    for leaked in ["alice", "%2FUsers", "com.alice", "Stuff"] {
        #expect(!link.url.contains(leaked), "\(leaked) leaked into the link")
    }
}

@Test func problemReportIsFixedFieldsAndCountsPerCategory() {
    let text = sampleReport()
    #expect(text.contains("App: 1.0 (42)"))
    #expect(text.contains("macOS: 15.2 (24C101)"))
    #expect(text.contains("Mac: Mac14,5 (Test Chip)"))
    #expect(text.contains("Full Disk Access: off"))
    #expect(text.contains("App caches: 2 items, 1.5 GB"))
    #expect(text.contains("Application support: 1 item, 3 KB"))
    #expect(text.contains("Logs: 1 item, 2 KB"))
    #expect(text.contains("Kept: 1"))
    #expect(!text.contains("Log:"))
    #expect(text.hasSuffix("What happened:\n(not filled in)"))
    let link = ProblemReport.issueURL(body: text)
    #expect(link.url.hasPrefix("https://github.com/thevrus/lightmac/issues/new?"))
    #expect(link.url.utf8.count < 8192)
    #expect(!link.truncated)
    #expect(URL(string: link.url) != nil)
}

@Test func problemReportKeepsTheUserNoteAsTyped() {
    let text = sampleReport(note: "  Clean froze at 80%.\nSecond line.  ")
    #expect(text.hasSuffix("What happened:\nClean froze at 80%.\nSecond line."))
}

@Test func githubIssueLinkStaysUnder8KBWithWholePercentEncodings() {
    let body = String(repeating: "é\n", count: 3_000) + String(repeating: "x", count: 20_000)
    let link = ProblemReport.issueURL(body: body, limit: 8192)
    #expect(link.truncated)
    #expect(link.url.utf8.count < 8192)
    #expect(link.url.hasPrefix("https://github.com/thevrus/lightmac/issues/new?title="))
    #expect(link.url.contains("truncated"))
    #expect(percentEncodingsAreWhole(link.url))
    #expect(URL(string: link.url) != nil)
    let short = ProblemReport.issueURL(body: "short note", limit: 8192)
    #expect(!short.truncated)
    #expect(short.url.contains("short%20note"))
}

private func percentEncodingsAreWhole(_ url: String) -> Bool {
    let bytes = Array(url.utf8)
    var i = 0
    func hex(_ b: UInt8) -> Bool {
        (b >= UInt8(ascii: "0") && b <= UInt8(ascii: "9")) || (b >= UInt8(ascii: "A") && b <= UInt8(ascii: "F"))
            || (b >= UInt8(ascii: "a") && b <= UInt8(ascii: "f"))
    }
    while i < bytes.count {
        if bytes[i] == UInt8(ascii: "%") {
            if i + 2 >= bytes.count || !hex(bytes[i + 1]) || !hex(bytes[i + 2]) { return false }
            i += 3
        } else {
            i += 1
        }
    }
    return true
}

/// "On" is said only when a protected folder really opened. No folder to try is not a yes.
@Test func diskAccessIsKnownOnlyFromAFolderThatAnswered() throws {
    let home = NSTemporaryDirectory() + "clmfm-access-\(UUID().uuidString)"
    let fm = FileManager.default
    defer { try? fm.removeItem(atPath: home) }
    try fm.createDirectory(atPath: home, withIntermediateDirectories: true)
    #expect(ProblemReport.diskAccess(home: home) == .unknown)
    #expect(ProblemReport.fullDiskAccess(home: home))

    let mail = home + "/Library/Mail"
    try fm.createDirectory(atPath: mail, withIntermediateDirectories: true)
    #expect(ProblemReport.diskAccess(home: home) == .granted)

    try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: mail)
    defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mail) }
    #expect(ProblemReport.diskAccess(home: home) == .denied)
    #expect(!ProblemReport.fullDiskAccess(home: home))
}

/// The report says only what the probe saw: an unknown is never written as "on".
@Test func reportWritesAccessAsTheProbeSawIt() {
    func line(_ access: ProblemReport.DiskAccess) -> Bool {
        let facts = ProblemReport.Facts(
            version: "1", build: "1", operatingSystem: "15.0", model: "Mac", diskAccess: access, home: home)
        let words = ["granted": "on", "denied": "off", "unknown": "unknown"]["\(access)"]!
        return ProblemReport.text(facts).contains("Full Disk Access: \(words)\n")
    }
    #expect(line(.granted) && line(.denied) && line(.unknown))
}
