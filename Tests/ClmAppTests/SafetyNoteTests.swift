import CleanKit
import Testing

@testable import ClmApp

/// The line under Clean says what the safety page's never list says, in the same words.
@Test func theAppsSafetyLineMatchesThePage() {
    let labels = SafetyPage.never.map { $0.label.lowercased() }.joined(separator: " | ")
    #expect(SafetyNote.line.hasPrefix("LightMac never touches your "))
    for word in ["photos", "mail", "passwords", "documents"] {
        #expect(SafetyNote.line.contains(word) && labels.contains(word), "\(word)")
    }
}
